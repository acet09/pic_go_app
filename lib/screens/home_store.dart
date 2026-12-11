import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/business.dart';
import '../models/item.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import 'menu_screens.dart';
import 'report_screen.dart';
import 'restock_screen.dart';
import 'settings_screen.dart' show SuppliersScreen;
import 'setup_card.dart' show SetupPage;

/// 홈 '우리 가게' 카드 (초기 등록을 다 끝낸 뒤 프로필 카드 아래).
/// 위쪽 숫자 3칸(품목·메뉴·거래처)이 탭이고, 고른 탭에 등록한 내용을 급한 것부터 보여 준다.
class HomeStoreCard extends StatefulWidget {
  const HomeStoreCard({super.key});

  @override
  State<HomeStoreCard> createState() => _HomeStoreCardState();
}

class _HomeStoreCardState extends State<HomeStoreCard> {
  int _tab = 0; // 0 품목, 1 메뉴, 2 거래처

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final low = s.lowItems.length;
    final soon = s.soonOutMenuCount;
    final expected = s.expectedDeliveries.length;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Text('우리 가게', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
          ),
          const AppBadge('등록 완료', type: BadgeType.green),
          const SizedBox(width: 10),
          InkWell(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SetupPage())),
            child: const Text('수정', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.blue)),
          ),
        ]),
        const SizedBox(height: 3),
        // 등록 덕분에 앱이 오늘 대신 한 일
        Text('오늘 판매 ${s.todayPosOrders}건 · 재고 자동 차감 ${s.todayAutoDeducts}회',
            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 12),
        Row(children: [
          _CountTab(
            label: '품목',
            count: s.items.length,
            sub: low > 0 ? '부족 $low' : '부족 없음',
            subColor: low > 0 ? AppColors.red : AppColors.muted,
            selected: _tab == 0,
            onTap: () => setState(() => _tab = 0),
          ),
          const SizedBox(width: 8),
          _CountTab(
            label: '메뉴',
            count: s.menus.length,
            sub: soon > 0 ? '임박 $soon' : '여유 있음',
            subColor: soon > 0 ? AppColors.warn : AppColors.muted,
            selected: _tab == 1,
            onTap: () => setState(() => _tab = 1),
          ),
          const SizedBox(width: 8),
          _CountTab(
            label: '거래처',
            count: s.suppliers.length,
            sub: expected > 0 ? '입고 $expected' : '입고 없음',
            subColor: expected > 0 ? AppColors.blue : AppColors.muted,
            selected: _tab == 2,
            onTap: () => setState(() => _tab = 2),
          ),
        ]),
        const SizedBox(height: 4),
        switch (_tab) {
          1 => const _MenusTab(),
          2 => const _SuppliersTab(),
          _ => const _ItemsTab(),
        },
      ]),
    );
  }
}

/// 숫자 탭 한 칸: 이름 · 큰 숫자 · 상태 한 줄
class _CountTab extends StatelessWidget {
  const _CountTab({
    required this.label,
    required this.count,
    required this.sub,
    required this.subColor,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final int count;
  final String sub;
  final Color subColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.quickBlueFg : AppColors.muted;
    return Expanded(
      child: Material(
        color: selected ? AppColors.quickBlueBg : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? AppColors.blue : AppColors.border, width: selected ? 1.5 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
              Text('$count',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: selected ? AppColors.quickBlueFg : AppColors.ink)),
              Text(sub, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: subColor)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 한 줄 목록 칸 (아래 구분선, 누르면 [onTap])
class _Row extends StatelessWidget {
  const _Row({required this.child, required this.onTap, required this.last});
  final Widget child;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: AppColors.divider))),
          child: child,
        ),
      );
}

/// 이름(굵게) ......... 뱃지
Widget _titleLine(String title, Widget badge) => Row(children: [
      Expanded(
        child: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
      ),
      const SizedBox(width: 6),
      badge,
    ]);

Widget _subLine(String text) => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
    );

/// 아래 버튼 두 개 (왼쪽 파란 버튼, 오른쪽 회색 버튼)
Widget _buttons(String primary, VoidCallback onPrimary, String secondary, VoidCallback onSecondary) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        Expanded(child: AppButton(label: primary, full: true, dense: true, onPressed: onPrimary)),
        const SizedBox(width: 8),
        Expanded(child: AppButton(label: secondary, secondary: true, full: true, dense: true, onPressed: onSecondary)),
      ]),
    );

void _push(BuildContext context, Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

/// 받침 있는 글자 뒤엔 '이', 없으면 '가' (생크림이 / 빵가루가)
String _iGa(String word) {
  if (word.isEmpty) return '가';
  final c = word.codeUnitAt(word.length - 1);
  if (c < 0xAC00 || c > 0xD7A3) return '가';
  return (c - 0xAC00) % 28 == 0 ? '가' : '이';
}

/// 품목 탭: 급한 순서(부족 → 곧 소진 → 정상)로 6개
class _ItemsTab extends StatelessWidget {
  const _ItemsTab();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = s.itemsByUrgency.take(6).toList();
    final low = s.lowItems.length;
    return Column(children: [
      for (final (i, x) in list.indexed)
        _Row(
          last: i == list.length - 1,
          onTap: () => s.openItem(x.id),
          child: _ItemLine(item: x, daysLeft: s.daysLeft(x.id)),
        ),
      _buttons(
        low > 0 ? '부족 $low개 발주' : '발주하기',
        () => _push(context, const RestockScreen()),
        '전체 ${s.items.length}개 보기',
        () {
          s.setFilter('all');
          s.setTab(AppState.tabStock);
        },
      ),
    ]);
  }
}

class _ItemLine extends StatelessWidget {
  const _ItemLine({required this.item, required this.daysLeft});
  final Item item;
  final double? daysLeft;

  @override
  Widget build(BuildContext context) {
    final x = item;
    final ratio = x.safe <= 0 ? 1.0 : x.qty / x.safe;
    final d = daysLeft;
    final badge = x.isLow
        ? const AppBadge('부족', type: BadgeType.red)
        : (d != null && d < 3)
            ? AppBadge(d < 1 ? '오늘 소진' : '${d.floor()}일 뒤 소진', type: BadgeType.yellow)
            : const AppBadge('정상', type: BadgeType.green);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _titleLine(x.name, badge),
      _subLine('${fmt(x.qty)}${x.unit} / 안전 ${fmt(x.safe)}${x.unit}'),
      if (x.isLow)
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: CounterBar(ratio: ratio, color: ratio < 0.5 ? AppColors.red : AppColors.barWarn),
        ),
    ]);
  }
}

/// 메뉴 탭: 지금 재고로 적게 만들 수 있는 메뉴부터. 가격·원가·마진, 오늘 판매, 먼저 떨어지는 재료
class _MenusTab extends StatelessWidget {
  const _MenusTab();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final sales = s.todayMenuSales;
    final list = [for (final m in s.menus) (m, s.menuServingsLeft(m))]
      ..sort((a, b) => (a.$2?.$1 ?? 1e9).compareTo(b.$2?.$1 ?? 1e9));
    return Column(children: [
      for (final (i, (m, left)) in list.indexed)
        _Row(
          last: i == list.length - 1,
          onTap: () => _push(context, const MenuListScreen()),
          child: _MenuLine(menu: m, left: left, sold: s.menuSoldToday(m, sales)),
        ),
      _buttons(
        '원가 자세히',
        () => _push(context, const ReportScreen(initialTab: ReportScreen.tabPrice)),
        '메뉴·레시피',
        () => _push(context, const MenuListScreen()),
      ),
    ]);
  }
}

class _MenuLine extends StatelessWidget {
  const _MenuLine({required this.menu, required this.left, required this.sold});
  final SaleMenu menu;
  final (double, Item)? left;
  final int sold;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final cost = s.menuCost(menu);
    final margin = s.marginPct(menu, cost);
    final n = left?.$1.floor();
    final badge = n == null
        ? const AppBadge('계산 불가', type: BadgeType.gray)
        : n < 1
            ? const AppBadge('지금 못 만들어요', type: BadgeType.red)
            : AppBadge('$n개 가능', type: n < 10 ? BadgeType.yellow : BadgeType.green);
    final price = [
      if (menu.price != null) '${fmt(menu.price!)}원',
      '원가 ${fmt(cost.roundToDouble())}원',
      if (margin != null) '마진 ${margin.round()}%',
    ].join(' · ');
    final first = left?.$2.name;
    final note = (n != null && n < 10 && first != null)
        ? '$first${_iGa(first)} 먼저 떨어져요'
        : '재료 ${menu.recipe.length}가지';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _titleLine(menu.name, badge),
      _subLine(price),
      _subLine('오늘 $sold개 판매 · $note'),
    ]);
  }
}

/// 거래처 탭: 입고 예정이 있는 거래처부터. 연락처·품목 수·최근 입고·부족 품목, 문자 버튼
class _SuppliersTab extends StatelessWidget {
  const _SuppliersTab();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = [...s.suppliers]
      ..sort((a, b) => (s.supplierExpected(a) == null ? 1 : 0).compareTo(s.supplierExpected(b) == null ? 1 : 0));
    final shown = list.take(5).toList();
    return Column(children: [
      for (final (i, sup) in shown.indexed)
        _Row(
          last: i == shown.length - 1,
          onTap: () => _push(context, const SuppliersScreen()),
          child: _SupplierLine(supplier: sup),
        ),
      _buttons(
        '입고하러 가기',
        () => s.setTab(AppState.tabIntake),
        '거래처 관리',
        () => _push(context, const SuppliersScreen()),
      ),
    ]);
  }
}

class _SupplierLine extends StatelessWidget {
  const _SupplierLine({required this.supplier});
  final Supplier supplier;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final sup = supplier;
    final exp = s.supplierExpected(sup);
    final last = s.supplierLastIntake(sup);
    final lows = s.supplierLowItems(sup);
    final phone = sup.phone.trim();
    final badge = exp == null
        ? const SizedBox.shrink()
        : AppBadge(exp.date == AppState.ymd(DateTime.now()) ? '오늘 입고' : '입고 예정', type: BadgeType.blue);
    final lowText = lows.isEmpty
        ? ''
        : ' · 부족: ${lows.take(2).map((x) => x.name).join('·')}${lows.length > 2 ? ' 외 ${lows.length - 2}개' : ''}';
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _titleLine(sup.name, badge),
          _subLine('${phone.isEmpty ? '전화번호 없음' : phone} · 품목 ${s.supplierItemCount(sup)}개'),
          _subLine('${last == null ? '입고 기록 없음' : '최근 입고 ${last.month}/${last.day}'}$lowText'),
        ]),
      ),
      if (phone.isNotEmpty)
        IconButton(
          tooltip: '${sup.name}에 문자',
          icon: const Icon(Icons.sms_rounded, color: AppColors.blue, size: 21),
          onPressed: () => launchUrl(Uri(scheme: 'sms', path: phone)),
        ),
    ]);
  }
}
