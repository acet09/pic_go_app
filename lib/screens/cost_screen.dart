import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart';
import '../models/item.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/market_price.dart';
import 'menu_screens.dart';
import 'settings_screen.dart' show SubPage;

/// "+7%" / "-3%" (0이면 "0%")
String signedPct(double pct) {
  final r = pct.round();
  return '${r > 0 ? '+' : ''}$r%';
}

/// "+105원" / "-40원"
String signedWon(double won) {
  final r = won.roundToDouble();
  return '${r > 0 ? '+' : ''}${fmt(r)}원';
}

/// 메뉴 원가: 명세표에서 읽은 매입 단가 × 레시피 → 메뉴 1개 재료비, 판매가가 있으면 마진율.
/// 단가가 바뀌면 어느 메뉴 원가가 얼마나 변했는지 보여 준다 (명세표를 찍는 이유).
class CostScreen extends StatelessWidget {
  const CostScreen({super.key, this.backLabel = '돌아가기'});
  final String backLabel;

  @override
  Widget build(BuildContext context) => SubPage(backLabel: backLabel, title: '메뉴 원가', children: const [CostBody()]);
}

/// 원가 화면 본문: 단가가 바뀐 품목 · 메뉴별 원가·마진율 · 도매 시세.
/// 원가 화면(CostScreen)과 통계 기록의 '가격·시세' 탭이 같이 쓴다.
class CostBody extends StatelessWidget {
  const CostBody({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final changed = s.costChangedItems;
    final affected = {for (final m in s.costAffectedMenus) m.id};
    // 원가가 바뀐 메뉴를 위로
    final menus = [...s.menus]..sort((a, b) => (affected.contains(b.id) ? 1 : 0) - (affected.contains(a.id) ? 1 : 0));

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SubText('레시피 × 매입 단가로 계산해요. 입고할 때 명세표를 찍으면 단가가 바뀌고, 메뉴 원가도 같이 바뀌어요.'),
      const SizedBox(height: 12),
      if (changed.isEmpty)
        const NoticeBox('최근 30일 동안 단가가 바뀐 품목이 없어요.')
      else ...[
        NoticeBox(
          '단가가 바뀐 품목 ${changed.length}개 · 원가가 바뀐 메뉴 ${affected.length}개',
          type: NoticeType.warn,
        ),
        const SectionTitle('최근 단가가 바뀐 품목'),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
          child: Column(children: [
            for (final (i, x) in changed.indexed) _ChangedItemRow(item: x, showDivider: i < changed.length - 1),
          ]),
        ),
      ],
      const SectionTitle('메뉴별 원가 (1개 기준)'),
      if (menus.isEmpty)
        const AppCard(child: SubText('메뉴가 없어요. 메뉴·레시피를 먼저 등록해 주세요.'))
      else
        for (final m in menus) ...[
          _MenuCostCard(menu: m),
          const SizedBox(height: 10),
        ],
      const SizedBox(height: 4),
      const SubText('마진율은 판매가에서 재료비만 뺀 값이에요 (인건비·임대료 제외).'),
      // 공공 도매 시세가 있는 품목 (농산물). 우리 매입 단가 변동과 견주어 볼 참고 정보
      const MarketPriceCard(),
    ]);
  }
}

/// 단가가 바뀐 품목 한 줄: 생크림  7,000원/L → 7,700원/L  [+10%]
class _ChangedItemRow extends StatelessWidget {
  const _ChangedItemRow({required this.item, required this.showDivider});
  final Item item;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final (old, now) = s.costChangeOf(item)!;
    final pct = (now - old) / old * 100;
    final up = now > old;
    final month = s.monthlyCostImpact(item);
    final used = s.menusUsing([item.id]).map((m) => m.name).join(', ');
    final day = DateTime.tryParse(item.costChangedAt);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: showDivider ? const Border(bottom: BorderSide(color: AppColors.border)) : null),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${item.icon} ${item.name}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
          ),
          AppBadge(signedPct(pct), type: up ? BadgeType.red : BadgeType.green),
        ]),
        const SizedBox(height: 4),
        Text(
          '${s.costText(item, old)} → ${s.costText(item, now)}${day == null ? '' : ' · ${day.month}/${day.day}'}',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        const SizedBox(height: 3),
        Text(
          [
            // 최근 7일 사용량이 그대로 이어진다고 보고 계산한 값
            if (month != null && month.abs() >= 1) '한 달 재료비 약 ${signedWon(month)}',
            used.isEmpty ? '쓰는 메뉴 없음' : '쓰는 메뉴: $used',
          ].join(' · '),
          style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
        ),
        // 같은 품목의 공공 도매 시세 (있을 때만). 가격과 등락만 보여 줌
        if (s.marketOf(item) case final m?) ...[
          const SizedBox(height: 3),
          Text(marketLine(m), style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
        ],
      ]),
    );
  }
}

/// 메뉴 한 개의 원가 카드. 누르면 재료별 금액을 펼침
class _MenuCostCard extends StatefulWidget {
  const _MenuCostCard({required this.menu});
  final SaleMenu menu;

  @override
  State<_MenuCostCard> createState() => _MenuCostCardState();
}

class _MenuCostCardState extends State<_MenuCostCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final m = widget.menu;
    final now = s.menuCost(m);
    final before = s.menuCost(m, before: true);
    final changed = (now - before).abs() >= 0.5;
    final up = now > before;
    final marginNow = s.marginPct(m, now);
    final marginBefore = s.marginPct(m, before);
    final missing = s.menuCostMissing(m);

    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(m.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink))),
          if (changed && before > 0)
            AppBadge('원가 ${signedPct((now - before) / before * 100)}', type: up ? BadgeType.red : BadgeType.green)
          else
            const AppBadge('변동 없음'),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text('${fmt(now.roundToDouble())}원', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: AppColors.ink)),
          const SizedBox(width: 8),
          if (changed)
            Expanded(
              child: Text(
                '이전 ${fmt(before.roundToDouble())}원 (${signedWon(now - before)})',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: up ? AppColors.red : AppColors.teal),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        if (marginNow != null)
          Text(
            '판매가 ${fmt(m.price!)}원 · 마진율 ${changed && marginBefore != null ? '${fmt(marginBefore)}% → ' : ''}${fmt(marginNow)}%',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink),
          )
        else
          InkWell(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MenuEditScreen(menuId: m.id))),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Text('판매가를 넣으면 마진율을 볼 수 있어요 ›', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.blue)),
            ),
          ),
        if (missing.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('단가 기록이 없어 빠진 재료: ${missing.join(', ')}', style: const TextStyle(fontSize: 11.5, color: AppColors.warn)),
        ],
        const SizedBox(height: 8),
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Text('재료별 금액 ${m.recipe.length}개', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
              Icon(_open ? Icons.expand_less : Icons.expand_more, size: 18, color: AppColors.muted),
            ]),
          ),
        ),
        if (_open)
          for (final (i, r) in m.recipe.indexed) _recipeRow(s, r, i < m.recipe.length - 1),
      ]),
    );
  }

  /// 생크림 150ml ........ 1,155원 (+105원)
  Widget _recipeRow(AppState s, RecipeRow r, bool divider) {
    final item = s.itemById(r.itemId);
    final q = item == null ? null : s.toStockUnit(item, r.qty, r.unit);
    final cost = item?.unitCost ?? 0;
    final won = (q ?? 0) * cost;
    final change = item == null ? null : s.costChangeOf(item);
    final diff = change == null || q == null ? 0.0 : q * (change.$2 - change.$1);
    return TxRow(
      left: Text('${item?.name ?? r.itemId} ${fmt(r.qty)}${r.unit}', style: const TextStyle(fontSize: 12.5)),
      right: Text(
        cost <= 0 ? '단가 없음' : '${fmt(won.roundToDouble())}원${diff.abs() >= 0.5 ? ' (${signedWon(diff)})' : ''}',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: diff.abs() < 0.5 ? AppColors.ink : (diff > 0 ? AppColors.red : AppColors.teal),
        ),
      ),
      showDivider: divider,
    );
  }
}
