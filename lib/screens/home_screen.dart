import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/form_parts.dart' show toast;
import '../widgets/hidden_tap.dart';
import 'account_screen.dart' show AccountScreen;
import 'home_store.dart';
import 'restock_screen.dart';
import 'setup_card.dart';

/// 홈 화면: 매장 카드 + 카드 하나.
/// 초기 등록(① 거래처 → ② 재고 품목, ③ 메뉴는 선택) 전에는 등록 카드, ①②를 끝내면 '우리 가게' 카드(품목·메뉴·거래처).
/// (12/11: 날짜·기온, 주요 업무, 원가, 자주 쓰는 메뉴, 재고 부족 알림, 최근 업무 기록, 관리 및 조회를 뺌)
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final store = !s.storeLoading && s.setupComplete;

    // 12/12: 홈은 스크롤 없이 한 화면. '우리 가게' 카드가 남은 높이를 채우고 버튼은 카드 맨 아래
    // (화면이 작아 다 안 들어가면 그때만 스크롤)
    return Stack(
      children: [
        _scroll(s, store),
        // 숨은 명령 (12/12 시연 2부): 오른쪽 위 보이지 않는 네모를 두 번 누르면 11월 2일부터 쓴 가게 데이터로 바꿈
        // (설정 › 시연 데이터 불러오기와 같은 내용, 확인 창 없이)
        Positioned(
          top: 0,
          right: 0,
          child: HiddenTap(
            key: const ValueKey('hidden-month-demo'),
            onFire: () {
              HapticFeedback.mediumImpact();
              context.read<AppState>().loadDemo();
              toast(context, '11월 2일부터 쓴 기록을 넣었어요');
            },
          ),
        ),
      ],
    );
  }

  Widget _scroll(AppState s, bool store) {
    return CustomScrollView(
      slivers: [
        // 상단 매장 카드: 날짜 + 식당 이름. 누르면 회원정보 수정
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 14),
          sliver: SliverToBoxAdapter(child: _StoreCard()),
        ),
        // 12/12 시연 2부: 매장 카드 아래 '오늘 입고' 띠 · '발주일 전에 떨어져요' 카드 (해당할 때만)
        if (store)
          const SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverToBoxAdapter(child: _HomeNotices()),
          ),
        // 아래 여백은 안쪽에 (SliverPadding 아래 여백은 '남은 높이'에 안 들어가서 그만큼 스크롤이 생김)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: store
                  ? const HomeStoreCard()
                  : Align(
                      alignment: Alignment.topCenter,
                      child: s.storeLoading
                          ? const Padding(padding: EdgeInsets.only(top: 40), child: CircularProgressIndicator())
                          : const SetupCard(),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 홈 상단 매장 카드: 오늘 날짜 + 식당 이름 + 오늘 확인할 것(재고 부족·입고 예정·품절 임박, 초기 등록 전에는 진행 칩). 누르면 회원정보 수정
/// (12/12: 칩 3개를 뺐다가 같은 날 다시 닮)
/// (12/11: 사장님 이름·프로필 사진을 빼고 식당 이름 중심으로 바꿈)
class _StoreCard extends StatelessWidget {
  const _StoreCard();

  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final storeName = (s.member?.storeName ?? '').trim();
    final now = DateTime.now();
    final date = '${now.month}월 ${now.day}일 ${_weekdays[now.weekday - 1]}요일';

    // 오늘 확인할 것: 초기 등록 전에는 진행 칩만, 끝나면 재고 부족·입고 예정·품절 임박 (12/12 뺐다가 사장님 요청으로 다시 닮)
    final chips = <(IconData, String)>[
      if (!s.setupComplete)
        (Icons.flag_rounded, '초기 등록 ${s.setupDoneCount}/${AppState.setupRequiredCount}')
      else ...[
        (Icons.warning_amber_rounded, '재고 부족 ${s.lowItems.length}'),
        (Icons.local_shipping_rounded, '입고 예정 ${s.expectedDeliveries.length}'),
        (Icons.restaurant_menu_rounded, '품절 임박 ${s.soonOutMenuCount}'),
      ],
    ];

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [AppColors.blue, Color(0xFF5B8DFF)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: AppColors.blue.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountScreen())),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  date,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xCCFFFFFF)),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.storefront_rounded, color: Colors.white, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        storeName.isEmpty ? '우리 가게' : storeName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: Colors.white),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: Color(0xCCFFFFFF)),
                  ],
                ),
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (icon, label) in chips)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(icon, size: 14, color: Colors.white),
                              const SizedBox(width: 4),
                              Text(
                                label,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 홈 안내 띠: ① 오늘 입고 예정 (누르면 입고 탭) ② 다음 발주일 전에 떨어질 품목 (누르면 그 거래처 긴급 발주)
class _HomeNotices extends StatelessWidget {
  const _HomeNotices();

  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final today = s.todayDeliveries;
    final warnings = s.runOutWarnings;
    if (today.isEmpty && warnings.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (today.isNotEmpty)
          _NoticeStrip(
            bg: AppColors.warnBg,
            fg: const Color(0xFF8A5A00),
            icon: Icons.local_shipping_rounded,
            title: '오늘 입고 ${today.length}건',
            lines: [for (final e in today) '${e.supplier} · ${e.summary}'],
            action: '검수 ›',
            onTap: () => s.setTab(AppState.tabIntake),
          ),
        for (final (sup, list) in warnings)
          _NoticeStrip(
            bg: AppColors.redBg,
            fg: const Color(0xFFB4383D),
            icon: Icons.warning_amber_rounded,
            title: '발주일 전에 떨어져요',
            lines: [
              [for (final (x, _) in list.take(3)) '${x.name} ${s.depletionDayText(x.id) ?? ''} 소진'].join(' · '),
              '${sup.name} 다음 발주 ${_weekdays[list.first.$2.weekday - 1]} ${list.first.$2.month}/${list.first.$2.day}',
            ],
            action: '긴급 발주 ›',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RestockScreen(supplierId: sup.id, itemIds: [for (final (x, _) in list) x.id], urgent: true),
              ),
            ),
          ),
      ],
    );
  }
}

class _NoticeStrip extends StatelessWidget {
  const _NoticeStrip({
    required this.bg,
    required this.fg,
    required this.icon,
    required this.title,
    required this.lines,
    required this.action,
    required this.onTap,
  });
  final Color bg;
  final Color fg;
  final IconData icon;
  final String title;
  final List<String> lines;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: fg, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: fg),
                      ),
                      for (final l in lines)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            l,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  action,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: fg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
