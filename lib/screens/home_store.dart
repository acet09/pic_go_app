import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:provider/provider.dart';

import '../models/business.dart';
import '../models/item.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import 'menu_screens.dart';
import 'restock_screen.dart';
import 'settings_screen.dart' show SuppliersScreen;
import 'usage_screen.dart';

/// 홈 '우리 가게' 카드 (초기 등록을 다 끝낸 뒤 프로필 카드 아래).
/// 위쪽 숫자 3칸(품목·메뉴·거래처)이 탭이고, 고른 탭에 등록한 내용을 버튼 위 빈 곳까지 채워 보여 준다
/// (넘치는 줄은 목록 안에서만 밀어 봄, 12/12). 목록 위 오른쪽에서 정렬을 고름 (탭마다 기억).
/// 12/12 단순화: 홈은 스크롤 없이 한 화면, 탭마다 제 역할 버튼만
/// (품목 = [재고 목록]·[폐기 등록] / 메뉴 = [메뉴 등록] / 거래처 = [발주하기]·[거래처 관리]). 버튼은 카드 맨 아래.
/// 남은 높이를 채우도록 [HomeScreen]이 높이를 정해 줌 (높이가 정해진 곳에만 둘 것)
class HomeStoreCard extends StatefulWidget {
  const HomeStoreCard({super.key});

  /// 홈 매장 카드 '품절 임박' 칩 → 이 카드를 메뉴 탭으로 (12/13, 메뉴별 'n개 가능'이 보이는 곳)
  static final globalKey = GlobalKey<HomeStoreCardState>();

  @override
  State<HomeStoreCard> createState() => HomeStoreCardState();
}

class HomeStoreCardState extends State<HomeStoreCard> {
  int _tab = 0; // 0 품목, 1 메뉴, 2 거래처

  /// 탭 고르기 (홈 매장 카드 칩에서 부름)
  void showTab(int tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final low = s.lowItems.length;
    final soon = s.soonOutMenuCount;
    final expected = s.expectedDeliveries.length;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // 12/12: [등록 완료]·[수정] 뺌 (초기 등록 다시 하기는 설정 › 초기 등록)
        // 12/12: 아래 '오늘 판매 n건 · 재고 자동 차감 n회' 줄 뺌
        const Text('우리 가게', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
        const SizedBox(height: 12),
        Row(children: [
          _CountTab(
            label: '품목',
            icon: Icons.inventory_2_outlined,
            unit: '개',
            count: s.items.length,
            sub: low > 0 ? '부족 $low' : '부족 없음',
            subColor: low > 0 ? AppColors.red : AppColors.muted,
            selected: _tab == 0,
            onTap: () => setState(() => _tab = 0),
          ),
          const SizedBox(width: 8),
          _CountTab(
            label: '메뉴',
            icon: Icons.restaurant_menu_rounded,
            unit: '개',
            count: s.menus.length,
            sub: s.menus.isEmpty ? '등록하기 ›' : (soon > 0 ? '임박 $soon' : '여유 있음'),
            subColor: s.menus.isEmpty ? AppColors.blue : (soon > 0 ? AppColors.warn : AppColors.muted),
            selected: _tab == 1,
            // 메뉴가 없어도 칸을 고름 → 아래에 [메뉴 등록] (12/12)
            onTap: () => setState(() => _tab = 1),
            link: s.menus.isEmpty,
          ),
          const SizedBox(width: 8),
          _CountTab(
            label: '거래처',
            icon: Icons.local_shipping_outlined,
            unit: '곳',
            count: s.suppliers.length,
            sub: expected > 0 ? '입고 $expected' : '입고 없음',
            subColor: expected > 0 ? AppColors.blue : AppColors.muted,
            selected: _tab == 2,
            onTap: () => setState(() => _tab = 2),
          ),
        ]),
        const SizedBox(height: 4),
        Expanded(
          child: switch (_tab) {
            1 => const _MenusTab(),
            2 => const _SuppliersTab(),
            _ => const _ItemsTab(),
          },
        ),
      ]),
    );
  }
}

/// 숫자 탭 한 칸: 아이콘·이름 / 큰 숫자 + 단위 / 상태 한 줄 (12/12: 숫자를 크게, 왼쪽 정렬)
class _CountTab extends StatelessWidget {
  const _CountTab({
    required this.label,
    required this.icon,
    required this.unit,
    required this.count,
    required this.sub,
    required this.subColor,
    required this.selected,
    required this.onTap,
    this.link = false,
  });
  final String label;
  final IconData icon;
  final String unit; // 숫자 뒤 단위 (개·곳)
  final int count;
  final String sub;
  final Color subColor;
  final bool selected;
  final VoidCallback onTap;

  /// 상태 줄이 '등록하기 ›' 같은 안내면 점 없이
  final bool link;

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
            padding: const EdgeInsets.fromLTRB(11, 9, 8, 9),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 4),
                Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
              ]),
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(
                  text: '$count',
                  style: TextStyle(
                      fontSize: 28,
                      height: 1.15,
                      letterSpacing: -0.6,
                      fontWeight: FontWeight.w800,
                      color: selected ? AppColors.quickBlueFg : AppColors.ink),
                  children: [
                    TextSpan(text: ' $unit', style: const TextStyle(fontSize: 12, letterSpacing: 0, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Row(children: [
                if (!link) ...[
                  Container(width: 6, height: 6, decoration: BoxDecoration(color: subColor, shape: BoxShape.circle)),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: link ? AppColors.blue : subColor)),
                ),
              ]),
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

/// 12/12 A안: 한 줄 = 왼쪽(이름 / ● 상태) · 오른쪽(큰 숫자 / 작은 글씨). 상태가 늘 이름 밑 같은 자리라 줄이 가지런함
Widget _statusRow({required String name, required String status, required Color color, required Widget big, required String small}) =>
    Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 3),
          Row(children: [
            Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Flexible(
              child: Text(status,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
            ),
          ]),
        ]),
      ),
      const SizedBox(width: 10),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        big,
        Text(small, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      ]),
    ]);

/// 오른쪽 큰 숫자 + 작은 단위 ("30개", "12,000원")
Widget _bigNumber(String number, String unit, {Color color = AppColors.ink}) => Text.rich(
      TextSpan(text: number, children: [
        TextSpan(text: unit, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.muted)),
      ]),
      style: TextStyle(fontSize: 18, height: 1.15, fontWeight: FontWeight.w800, color: color),
    );

/// 상태 색: 초록 정상 · 주황 곧 떨어짐 · 빨강 부족/못 만듦 · 회색 모름
const _ok = AppColors.teal;

/// 탭 내용: 위에 "품목 11개 · 이름순 ▾", 가운데 빈 곳을 채우는 목록, 카드 맨 아래에 버튼
Widget _tabBody(Widget header, List<Widget> rows, Widget buttons) =>
    Column(children: [header, Expanded(child: _ListMinHeight(child: _FillList(children: rows))), buttons]);

/// 홈이 카드 높이를 미리 잴 때(SliverFillRemaining) 목록은 두 줄 높이로 셈 — 밀어 보는 목록은 미리 잴 수 없어서.
/// 실제로는 버튼 위 남은 곳을 다 씀 (화면이 아주 작으면 두 줄 + 홈 스크롤)
class _ListMinHeight extends SingleChildRenderObjectWidget {
  const _ListMinHeight({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderListMinHeight();
}

class _RenderListMinHeight extends RenderProxyBox {
  static const _h = 110.0;

  @override
  double computeMinIntrinsicHeight(double width) => _h;
  @override
  double computeMaxIntrinsicHeight(double width) => _h;
  @override
  double computeMinIntrinsicWidth(double height) => 0;
  @override
  double computeMaxIntrinsicWidth(double height) => 0;
}

/// 탭마다 고른 정렬 (앱을 켜 둔 동안 기억). 0 품목 · 1 메뉴 · 2 거래처 → 고른 칸 번호
final _sortPick = <int, int>{};

/// 정렬 고르기 (12/12, '급한 순' 같은 우선순위 정렬은 없음 — 상태는 뱃지로 봄)
const _itemSorts = ['이름순', '재고 적은 순', '최근 입고순'];
const _menuSorts = ['이름순', '오늘 판매순']; // 12/12: 마진 높은 순은 뺌
const _supplierSorts = ['이름순', '최근 입고순', '품목 많은 순'];

/// 목록 위 한 줄: 왼쪽 개수, 오른쪽 정렬 고르기
class _ListHeader extends StatelessWidget {
  const _ListHeader({required this.count, required this.tab, required this.options, required this.onPicked});
  final String count;
  final int tab;
  final List<String> options;
  final VoidCallback onPicked;

  @override
  Widget build(BuildContext context) {
    final pick = (_sortPick[tab] ?? 0).clamp(0, options.length - 1);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        Expanded(child: Text(count, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted))),
        PopupMenuButton<int>(
          tooltip: '정렬',
          initialValue: pick,
          position: PopupMenuPosition.under,
          onSelected: (i) {
            _sortPick[tab] = i;
            onPicked();
          },
          itemBuilder: (_) => [
            for (final (i, label) in options.indexed)
              PopupMenuItem(
                value: i,
                height: 40,
                child: Text(label,
                    style: TextStyle(fontSize: 13, fontWeight: i == pick ? FontWeight.w800 : FontWeight.w600, color: i == pick ? AppColors.blue : AppColors.ink)),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(options[pick], style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.blue)),
              const Icon(Icons.arrow_drop_down_rounded, size: 20, color: AppColors.blue),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// 버튼 위 빈 곳을 채우는 목록. 넘치면 목록 안에서만 밀어 보고, 아래가 살짝 흐려짐 (12/12: 남은 개수 문구는 뺌)
class _FillList extends StatefulWidget {
  const _FillList({required this.children});
  final List<Widget> children;

  @override
  State<_FillList> createState() => _FillListState();
}

class _FillListState extends State<_FillList> {
  int _below = 0; // 아래에 가려진 줄 수 (대략)

  bool _onMetrics(ScrollMetrics m) {
    final n = widget.children.length;
    final total = m.maxScrollExtent + m.viewportDimension;
    final below = n == 0 || total <= 0 || m.extentAfter < 1 ? 0 : (m.extentAfter / (total / n)).ceil().clamp(1, n);
    if (below != _below) setState(() => _below = below);
    return false;
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (n) => _onMetrics(n.metrics),
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (n) => _onMetrics(n.metrics),
              child: Stack(children: [
                ListView(padding: EdgeInsets.zero, children: widget.children),
                if (_below > 0)
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 28,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00FFFFFF), Colors.white],
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]);
}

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

/// 품목 탭: 고른 정렬(이름순 · 재고 적은 순 · 최근 입고순)로 빈 곳까지 + [재고 목록]·[폐기 등록]
class _ItemsTab extends StatefulWidget {
  const _ItemsTab();

  @override
  State<_ItemsTab> createState() => _ItemsTabState();
}

class _ItemsTabState extends State<_ItemsTab> {
  static double _ratio(Item x) => x.safe <= 0 ? double.infinity : x.qty / x.safe;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = [...s.items]..sort((a, b) {
        final c = switch (_sortPick[0] ?? 0) {
          1 => _ratio(a).compareTo(_ratio(b)),
          2 => b.lastReceived.compareTo(a.lastReceived),
          _ => 0,
        };
        return c != 0 ? c : a.name.compareTo(b.name);
      });
    return _tabBody(
      _ListHeader(count: '품목 ${list.length}개', tab: 0, options: _itemSorts, onPicked: () => setState(() {})),
      [
        for (final (i, x) in list.indexed)
          _Row(
            last: i == list.length - 1,
            onTap: () => s.openItem(x.id),
            child: _ItemLine(item: x, daysLeft: s.daysLeft(x.id)),
          ),
      ],
      _buttons(
        '재고 목록',
        () {
          s.setFilter('all');
          s.setTab(AppState.tabStock);
        },
        '폐기 등록',
        () => _push(context, const UsageScreen(waste: true)),
      ),
    );
  }
}

class _ItemLine extends StatelessWidget {
  const _ItemLine({required this.item, required this.daysLeft});
  final Item item;
  final double? daysLeft;

  @override
  Widget build(BuildContext context) {
    final x = item;
    final d = daysLeft;
    // 12/12 A안: 상태는 이름 밑 색 점 + 글씨, 지금 재고는 오른쪽에 크게 (부족하면 빨강), 안전재고는 그 아래
    final (status, color) = x.isLow
        ? ('부족', AppColors.red)
        : (d != null && d < 3)
            ? (d < 1 ? '오늘 소진' : '${d.floor()}일 뒤 소진', AppColors.warn)
            : ('정상', _ok);
    return _statusRow(
      name: x.name,
      status: status,
      color: color,
      big: _bigNumber(fmt(x.qty), x.unit, color: x.isLow ? AppColors.red : AppColors.ink),
      small: '안전 ${fmt(x.safe)}${x.unit}',
    );
  }
}

/// 메뉴 탭: 고른 정렬(이름순 · 오늘 판매순). 지금 재고로 만들 수 있는 개수 · 판매 가격 · 오늘 판매 (12/12: 원가·마진·먼저 떨어지는 재료는 뺌)
class _MenusTab extends StatefulWidget {
  const _MenusTab();

  @override
  State<_MenusTab> createState() => _MenusTabState();
}

class _MenusTabState extends State<_MenusTab> {
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final sales = s.todayMenuSales;
    final list = [for (final m in s.menus) (m, s.menuServingsLeft(m))]..sort((a, b) {
        final c = switch (_sortPick[1] ?? 0) {
          1 => s.menuSoldToday(b.$1, sales).compareTo(s.menuSoldToday(a.$1, sales)),
          _ => 0,
        };
        return c != 0 ? c : a.$1.name.compareTo(b.$1.name);
      });
    // 메뉴 탭 버튼은 [메뉴 등록] 하나 (12/12) → 메뉴 추가 화면. 메뉴 줄을 누르면 메뉴·레시피 목록
    final add = Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AppButton(label: '메뉴 등록', full: true, onPressed: () => _push(context, const MenuEditScreen())),
    );
    if (list.isEmpty) {
      // 메뉴가 아직 없음 (메뉴는 초기 등록에서 선택): 안내는 숫자 칸과 버튼 사이 빈 공간의 정가운데
      return Column(children: [
        const Spacer(),
        const Icon(Icons.restaurant_menu_rounded, size: 28, color: AppColors.navInactive),
        const SizedBox(height: 6),
        const Text('아직 등록한 메뉴가 없어요', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
        const SizedBox(height: 2),
        const Text('메뉴를 넣으면 판매할 때 재고가 자동으로 빠져요',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const Spacer(),
        add,
      ]);
    }
    return _tabBody(_ListHeader(count: '메뉴 ${list.length}개', tab: 1, options: _menuSorts, onPicked: () => setState(() {})), [
      for (final (i, (m, left)) in list.indexed)
        _Row(
          last: i == list.length - 1,
          onTap: () => _push(context, const MenuListScreen()),
          child: _MenuLine(menu: m, left: left, sold: s.menuSoldToday(m, sales)),
        ),
    ], add);
  }
}

class _MenuLine extends StatelessWidget {
  const _MenuLine({required this.menu, required this.left, required this.sold});
  final SaleMenu menu;
  final (double, Item)? left;
  final int sold;

  @override
  Widget build(BuildContext context) {
    final n = left?.$1.floor();
    final (status, color) = n == null
        ? ('계산 불가', AppColors.muted)
        : n < 1
            ? ('지금 못 만들어요', AppColors.red)
            : ('$n개 가능', n < 10 ? AppColors.warn : _ok);
    final price = menu.price;
    return _statusRow(
      name: menu.name,
      status: status,
      color: color,
      big: price == null
          ? const Text('가격 없음', style: TextStyle(fontSize: 13, height: 1.5, fontWeight: FontWeight.w700, color: AppColors.muted))
          : _bigNumber(fmt(price), '원'),
      small: '오늘 $sold개 판매',
    );
  }
}

/// 거래처 탭: 고른 정렬(이름순 · 최근 입고순 · 품목 많은 순). 연락처·품목 수·최근 입고·부족 품목, 문자 버튼
class _SuppliersTab extends StatefulWidget {
  const _SuppliersTab();

  @override
  State<_SuppliersTab> createState() => _SuppliersTabState();
}

class _SuppliersTabState extends State<_SuppliersTab> {
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final never = DateTime(1900);
    final shown = [...s.suppliers]..sort((a, b) {
        final c = switch (_sortPick[2] ?? 0) {
          1 => (s.supplierLastIntake(b) ?? never).compareTo(s.supplierLastIntake(a) ?? never),
          2 => s.supplierItemCount(b).compareTo(s.supplierItemCount(a)),
          _ => 0,
        };
        return c != 0 ? c : a.name.compareTo(b.name);
      });
    // 발주는 거래처에게 하는 일이라 거래처 탭에 (12/12, 예전엔 품목 탭)
    return _tabBody(_ListHeader(count: '거래처 ${shown.length}곳', tab: 2, options: _supplierSorts, onPicked: () => setState(() {})), [
      for (final (i, sup) in shown.indexed)
        _Row(
          last: i == shown.length - 1,
          onTap: () => _push(context, const SuppliersScreen()),
          child: _SupplierLine(supplier: sup),
        ),
    ], _buttons(
      '발주하기',
      () => openOrderChooser(context), // [정기 발주] · [긴급 발주] 두 버튼 (12/12)
      '거래처 관리',
      () => _push(context, const SuppliersScreen()),
    ));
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
    // 12/12: 문자 아이콘은 뺌 (발주 문자는 [발주하기] › [긴급 발주]에서)
    final badge = exp == null
        ? const SizedBox.shrink()
        : !exp.confirmed
            ? const AppBadge('확인 전') // 12/13: 긴급 발주 문자를 보내고 거래처 답을 기다리는 중
            : AppBadge(exp.date == AppState.ymd(DateTime.now()) ? '오늘 입고' : '입고 예정', type: BadgeType.blue);
    final lowText = lows.isEmpty
        ? ''
        : ' · 부족: ${lows.take(2).map((x) => x.name).join('·')}${lows.length > 2 ? ' 외 ${lows.length - 2}개' : ''}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _titleLine(sup.name, badge),
      _subLine('${phone.isEmpty ? '전화번호 없음' : phone} · 품목 ${s.supplierItemCount(sup)}개'),
      _subLine('${last == null ? '입고 기록 없음' : '최근 입고 ${last.month}/${last.day}'}$lowText'),
    ]);
  }
}
