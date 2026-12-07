import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import '../widgets/profile_icons.dart';
import '../widgets/today_weather.dart';
import 'account_screen.dart' show ProfilePhotoScreen;
import 'cost_screen.dart';
import 'quick_menu.dart';
import 'report_screen.dart';
import 'restock_screen.dart';
import 'settings_screen.dart';
import 'setup_card.dart';
import 'stock_screen.dart' show timeText;

/// 홈 화면 (HTML의 home())
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final low = s.lowItems;
    final waiting = s.expectedDeliveries;
    final todayOrders = s.todayPosOrders;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 오늘 날짜 · 현재 기온 (휴대폰 위치 기준)
          const TodayWeather(),
          const SizedBox(height: 12),
          // 상단 프로필 카드: 사진/아이콘 + OOO 사장님 + 업체명. 누르면 프로필 사진/아이콘 고르기 (회원정보는 설정에서)
          _ProfileCard(
            ownerName: s.member?.ownerName ?? '',
            storeName: s.member?.storeName ?? '',
            icon: s.member?.profileIcon ?? 'store',
            imagePath: s.profileImagePath,
          ),

          // 초기 등록 안내: ① 거래처 → ② 바코드 → ③ 메뉴 (다 끝나면 사라짐)
          if (!s.storeLoading && !s.setupComplete) ...[
            const SizedBox(height: 14),
            const SetupCard(),
          ],

          // 주요 업무 카드
          const SectionTitle('주요 업무'),
          // 아직 입고 처리하지 않은 명세표 (오늘 들어올 거래처)
          if (waiting.isNotEmpty) ...[
            _WaitingCard(
              count: waiting.length,
              names: waiting.map((e) => e.supplier).join(', '),
              onTap: () => s.setTab(AppState.tabIntake),
            ),
            const SizedBox(height: 11),
          ],
          Row(
            children: [
              Expanded(
                child: _QuickCard(
                  icon: 'scan',
                  title: '입고 검수',
                  subtitle: waiting.isEmpty ? '명세표 촬영 · 실물 확인' : '입고 대기 ${waiting.length}건',
                  bg: AppColors.quickBlueBg, fg: AppColors.quickBlueFg,
                  onTap: () => s.setTab(AppState.tabIntake),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: _QuickCard(
                  icon: 'file',
                  title: '오늘 판매',
                  subtitle: 'POS 주문 $todayOrders건 · 실시간 차감',
                  bg: AppColors.quickGreenBg, fg: AppColors.quickGreenFg,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportScreen(initialTab: ReportScreen.tabSales))),
                ),
              ),
            ],
          ),
          // 메뉴 원가: 명세표 단가 × 레시피. 단가가 바뀌면 어느 메뉴 원가가 변했는지 알려 줌
          if (s.menus.isNotEmpty) ...[
            const SizedBox(height: 11),
            const _CostCard(),
          ],

          // 자주 쓰는 메뉴
          SectionTitle(
            '자주 쓰는 메뉴',
            trailing: InkWell(
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QuickMenuEditScreen())),
              child: const Text('편집', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.blue)),
            ),
          ),
          const QuickMenuGrid(),

          // 재고 부족 알림
          SectionTitle(
            '재고 부족 알림',
            trailing: InkWell(
              onTap: s.openLowStock, // 재고 탭을 '부족 품목' 화면으로 연다
              child: const Text('전체 보기', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.blue)),
            ),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
            child: low.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 13),
                    child: Text('부족한 품목이 없습니다.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  )
                : Column(
                    children: [
                      for (final (i, x) in low.take(3).indexed)
                        // 바질 현재 100g ............ 부족
                        _LowRow(
                          name: x.name,
                          current: '현재 ${fmt(x.qty)}${x.unit}',
                          showDivider: i < low.take(3).length - 1,
                          onTap: () => s.openItem(x.id),
                        ),
                      // 부족 → 발주 한 번 → 입고 예정 → [주문대로 입고]
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 10),
                        child: AppButton(
                          label: '부족 품목 발주하기',
                          full: true,
                          dense: true,
                          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RestockScreen())),
                        ),
                      ),
                    ],
                  ),
          ),

          // 최근 업무 기록
          const SectionTitle('최근 업무 기록'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
            // 실제 재고 변동 기록 최근 3건 (POS 주문 차감·입고·폐기 등)
            child: s.history.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 13),
                    child: Text('업무 기록이 없습니다.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  )
                : Column(
                    children: [
                      for (final (i, h) in s.history.where((h) => h.kind != '단가').take(3).indexed)
                        ListRow(
                          title: '${s.itemById(h.itemId)?.name ?? h.itemId} · ${h.reason}',
                          subtitle: timeText(h.time),
                          trailing: Text(
                            '${h.delta >= 0 ? '+' : ''}${fmt(h.delta)}${s.itemById(h.itemId)?.unit ?? ''}',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: h.delta >= 0 ? AppColors.teal : AppColors.red),
                          ),
                          showDivider: i < s.history.where((h) => h.kind != '단가').take(3).length - 1,
                        ),
                    ],
                  ),
          ),

          // 관리 및 조회
          const SectionTitle('관리 및 조회'),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: '통계 기록',
                  secondary: true,
                  full: true,
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const ReportScreen())),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: AppButton(
                  label: '설정',
                  secondary: true,
                  full: true,
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen())),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 메뉴 원가 카드 (누르면 원가 화면).
/// 최근 단가가 바뀌었으면 노란 카드로 "어느 메뉴 원가가 얼마나 변했는지", 아니면 흰 카드로 평균 마진율
class _CostCard extends StatelessWidget {
  const _CostCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final changed = s.costChangedItems;
    final affected = s.costAffectedMenus;
    final alert = changed.isNotEmpty && affected.isNotEmpty;

    String title;
    String subtitle;
    if (alert) {
      // 원가가 가장 많이 변한 메뉴 하나를 대표로
      final top = [...affected]..sort((a, b) => (s.menuCost(b) - s.menuCost(b, before: true)).abs().compareTo((s.menuCost(a) - s.menuCost(a, before: true)).abs()));
      final m = top.first;
      final diff = s.menuCost(m) - s.menuCost(m, before: true);
      final (old, now) = s.costChangeOf(changed.first)!;
      title = '단가 변동 · 메뉴 ${affected.length}개 원가가 바뀌었어요';
      subtitle = '${changed.first.name} ${signedPct((now - old) / old * 100)}${changed.length > 1 ? ' 외 ${changed.length - 1}개' : ''} → ${m.name} 원가 ${signedWon(diff)}';
    } else {
      final margins = [for (final m in s.menus) s.marginPct(m, s.menuCost(m))].whereType<double>().toList();
      title = '메뉴 원가';
      subtitle = margins.isEmpty
          ? '메뉴 ${s.menus.length}개 · 레시피 × 매입 단가'
          : '메뉴 ${s.menus.length}개 · 평균 마진율 ${fmt(margins.reduce((a, b) => a + b) / margins.length)}%';
    }
    final fg = alert ? AppColors.warn : AppColors.blue;
    return Material(
      color: alert ? AppColors.warnBg : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: alert ? const Color(0xFFFFE4B0) : AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportScreen(initialTab: ReportScreen.tabPrice))),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Icon(Icons.payments_rounded, color: fg, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
                const SizedBox(height: 2),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            Icon(Icons.chevron_right, color: fg),
          ]),
        ),
      ),
    );
  }
}

/// 아직 입고 처리하지 않은 명세표 안내 (누르면 입고 탭)
class _WaitingCard extends StatelessWidget {
  const _WaitingCard({required this.count, required this.names, required this.onTap});
  final int count;
  final String names;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.warnBg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              const Icon(Icons.local_shipping_rounded, color: AppColors.warn, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('아직 입고 처리 안 된 명세표 $count건', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
                  const SizedBox(height: 2),
                  Text(names, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              const Icon(Icons.chevron_right, color: AppColors.warn),
            ]),
          ),
        ),
      );
}

/// 파란/초록 바로가기 카드 (.quick-card): 아이콘 · 제목 · 설명 · 화살표
class _QuickCard extends StatelessWidget {
  const _QuickCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.bg,
    required this.fg,
    required this.onTap,
  });
  final String icon;
  final String title;
  final String subtitle;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: bg,
        borderRadius: BorderRadius.circular(17),
        child: InkWell(
          borderRadius: BorderRadius.circular(17),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                      child: AppIcon(icon, size: 19, color: fg),
                    ),
                    const Spacer(),
                    AppIcon('arrow', size: 18, color: fg),
                  ],
                ),
                const SizedBox(height: 14),
                Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: fg)),
                const SizedBox(height: 3),
                Text(subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: fg.withValues(alpha: 0.75))),
              ],
            ),
          ),
        ),
      );
}

/// 홈 상단 프로필 카드 (사진/아이콘 + 사장님 이름 + 업체명). 누르면 회원정보 수정
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.ownerName, required this.storeName, required this.icon, this.imagePath});
  final String ownerName;
  final String storeName;
  final String icon;
  final String? imagePath;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: Ink(
          // 파란 그라데이션 카드 (연한 배경 위에서 눈에 띄게)
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColors.blue, Color(0xFF5B8DFF)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [BoxShadow(color: AppColors.blue.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6))],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfilePhotoScreen())),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
              child: Row(
                children: [
                  ProfileAvatar(icon: icon, imagePath: imagePath, size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('안녕하세요,', style: TextStyle(fontSize: 12, color: Color(0xDDFFFFFF))),
                        const SizedBox(height: 2),
                        Text(ownerName.trim().isEmpty ? '사장님' : '${ownerName.trim()} 사장님',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: Colors.white)),
                        if (storeName.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(storeName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: Color(0xDDFFFFFF))),
                        ],
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white),
                ],
              ),
            ),
          ),
        ),
      );
}

/// 재고 부족 알림 한 줄: 이름(굵게) + 현재 수량(연한 회색) ......... 부족(빨강)
class _LowRow extends StatelessWidget {
  const _LowRow({required this.name, required this.current, required this.onTap, this.showDivider = true});
  final String name;
  final String current;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: showDivider ? const Border(bottom: BorderSide(color: AppColors.border)) : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(current, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ),
              const Text('부족', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.red)),
            ],
          ),
        ),
      );
}

