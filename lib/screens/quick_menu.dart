import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'item_add_screen.dart';
import 'market_screen.dart';
import 'menu_screens.dart';
import 'report_screen.dart';
import 'restock_screen.dart';
import 'usage_screen.dart';
import 'settings_screen.dart';

/// 자주 쓰는 메뉴로 고를 수 있는 항목 (동그란 아이콘 + 이름)
class QuickMenu {
  const QuickMenu(this.id, this.label, this.icon, this.open);
  final String id;
  final String label;
  final IconData icon;
  final void Function(BuildContext context, AppState s) open;
}

void _push(BuildContext context, Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

/// 탭으로 이동: 설정 같은 새 화면 위에서 눌러도 보이도록 열린 화면을 닫고 이동
void _toTab(BuildContext context, void Function() go) {
  Navigator.of(context).popUntil((r) => r.isFirst);
  go();
}

// 'POS 상품명(연동)'은 자주 쓰는 메뉴에서 뺌 (설정 → POS 상품명 연결은 그대로)
// '입고 검수'·'마감 정산'은 하단 메뉴와 홈 주요 업무에, '부족 품목'은 홈 재고 부족 알림에 있으므로 자주 쓰는 메뉴에서 뺌
final List<QuickMenu> allQuickMenus = [
  QuickMenu('stock', '재고 목록', Icons.inventory_2_rounded, (c, s) => _toTab(c, () {
        s.setTab(AppState.tabStock);
        s.setFilter('all');
      })),
  // 재고 대시보드 + 통계·처리 이력을 합친 '통계 기록' (홈 관리 및 조회 · 오늘 판매 카드와 같은 화면)
  QuickMenu('dashboard', '통계 기록', Icons.insights_rounded, (c, s) => _push(c, const ReportScreen())),
  QuickMenu('ai', 'AI 비서', Icons.smart_toy_rounded, (c, s) => _toTab(c, () => s.setTab(AppState.tabAi))),
  QuickMenu('suppliers', '거래처 관리', Icons.local_shipping_rounded, (c, s) => _push(c, const SuppliersScreen())),
  QuickMenu('items', '품목 추가', Icons.add_box_rounded, (c, s) => _push(c, const ItemAddScreen(backLabel: '홈'))),
  QuickMenu('recipe', '메뉴·레시피', Icons.restaurant_menu_rounded, (c, s) => _push(c, const MenuListScreen())),
  QuickMenu('usage', '폐기·추가 소모', Icons.delete_sweep_rounded, (c, s) => _push(c, const UsageScreen())),
  QuickMenu('restock', '발주하기', Icons.sms_rounded, (c, s) => openOrderChooser(c)), // [정기 발주] · [긴급 발주] (12/12)
  // 명세표 단가 × 레시피 → 메뉴 원가·마진율
  QuickMenu('cost', '메뉴 원가', Icons.payments_rounded, (c, s) => _push(c, const ReportScreen(initialTab: ReportScreen.tabPrice))),
  // 우리 품목의 공공 도매 시세 (가격과 등락만)
  QuickMenu('market', '도매 시세', Icons.trending_up_rounded, (c, s) => _push(c, const MarketScreen())),
];

QuickMenu? quickMenuById(String id) {
  for (final m in allQuickMenus) {
    if (m.id == id) return m;
  }
  return null;
}

/// 홈에 들어가는 자주 쓰는 메뉴 버튼 묶음 (3칸씩)
class QuickMenuGrid extends StatelessWidget {
  const QuickMenuGrid({super.key, this.all = false});

  /// true면 고를 수 있는 메뉴 전부 (설정 화면 바로가기), false면 자주 쓰는 메뉴만 (홈)
  final bool all;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final menus = all ? allQuickMenus : [for (final id in s.favorites) quickMenuById(id)].whereType<QuickMenu>().toList();
    if (menus.isEmpty) {
      return const AppCard(child: SubText('메뉴 없음'));
    }
    final rows = <List<QuickMenu>>[];
    for (var i = 0; i < menus.length; i += 3) {
      rows.add(menus.sublist(i, i + 3 > menus.length ? menus.length : i + 3));
    }
    return Column(children: [
      for (final (r, row) in rows.indexed) ...[
        if (r > 0) const SizedBox(height: 8),
        Row(children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: i < row.length ? _QuickButton(menu: row[i]) : const SizedBox()),
          ],
        ]),
      ],
    ]);
  }
}

/// 동그란 아이콘 (자주 쓰는 메뉴 버튼 · 편집 목록에서 같이 사용)
class QuickMenuIcon extends StatelessWidget {
  const QuickMenuIcon(this.icon, {super.key, this.size = 44});
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(color: AppColors.blueLight, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Icon(icon, size: size * 0.52, color: AppColors.blue),
      );
}

/// 홈의 자주 쓰는 메뉴 버튼: 동그란 아이콘 + 아래 이름
class _QuickButton extends StatelessWidget {
  const _QuickButton({required this.menu});
  final QuickMenu menu;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => menu.open(context, context.read<AppState>()),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                QuickMenuIcon(menu.icon),
                const SizedBox(height: 8),
                Text(menu.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ink)),
              ],
            ),
          ),
        ),
      );
}

/// 자주 쓰는 메뉴 편집: [아이콘] 이름 ......... ☑
class QuickMenuEditScreen extends StatelessWidget {
  const QuickMenuEditScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return SubPage(backLabel: '홈', title: '자주 쓰는 메뉴', children: [
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final m in allQuickMenus)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => s.toggleFavorite(m.id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 2, 6),
                child: Row(children: [
                  QuickMenuIcon(m.icon, size: 34),
                  const SizedBox(width: 12),
                  Expanded(child: Text(m.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
                  const SizedBox(width: 20),
                  Checkbox(
                    value: s.favorites.contains(m.id),
                    onChanged: (_) => s.toggleFavorite(m.id),
                    activeColor: AppColors.blue,
                  ),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}
