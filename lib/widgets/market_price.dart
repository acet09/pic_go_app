import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/market.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'common.dart';
import 'form_parts.dart';

/// "+13%" / "-18%" / "0%"
String marketPctText(double pct) {
  final r = pct.round();
  return '${r > 0 ? '+' : ''}$r%';
}

/// 한 줄 요약: "도매 시세 21,540원/15kg · 1주 전보다 +4% · 1개월 전보다 +13% (12/1 조사)"
String marketLine(MarketPrice m) {
  final parts = [
    '${m.seName == '중도매' ? '도매' : m.seName} 시세 ${fmt(m.price.roundToDouble())}원/${m.unitText}',
    if (m.weekPct != null) '1주 전보다 ${marketPctText(m.weekPct!)}',
    if (m.monthPct != null) '1개월 전보다 ${marketPctText(m.monthPct!)}',
  ];
  return '${parts.join(' · ')} (${m.dateText} 조사)';
}

/// 우리 매장 품목 중 공공 도매 시세가 있는 것만 모아 보여 주는 카드.
/// 가격과 1주·1개월·1년 전 대비 등락만 보여 준다 (예측·주문량 권유 없음: 판단은 사장님).
/// 시세가 있는 품목이 하나도 없으면 아무것도 그리지 않는다.
class MarketPriceCard extends StatefulWidget {
  const MarketPriceCard({super.key});

  @override
  State<MarketPriceCard> createState() => _MarketPriceCardState();
}

class _MarketPriceCardState extends State<MarketPriceCard> {
  @override
  void initState() {
    super.initState();
    // 화면이 열릴 때 한 번 (3시간 안에 받아 둔 값이 있으면 다시 받지 않음)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().loadMarket();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = s.marketItems;
    if (list.isEmpty) {
      // 받는 중이거나 실패했을 때만 한 줄 안내, 해당 품목이 없으면 숨김
      if (s.marketLoading) return const Padding(padding: EdgeInsets.only(top: 12), child: SubText('도매 시세 불러오는 중…'));
      if (s.marketRows.isEmpty && s.marketError != null) {
        return Padding(padding: const EdgeInsets.only(top: 12), child: SubText('도매 시세를 불러오지 못했어요. (${s.marketError})'));
      }
      return const SizedBox.shrink();
    }
    final latest = list.map((e) => e.$2.date).reduce((a, b) => a.isAfter(b) ? a : b);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(
        '도매 시세 (참고)',
        trailing: InkWell(
          onTap: s.marketLoading ? null : () => s.loadMarket(force: true),
          child: Text(s.marketLoading ? '받는 중…' : '새로고침', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.blue)),
        ),
      ),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        child: Column(children: [
          for (final (i, (x, m)) in list.indexed) _MarketRow(itemName: '${x.icon} ${x.name}', price: m, showDivider: i < list.length - 1),
        ]),
      ),
      const SizedBox(height: 8),
      SubText(
        '${latest.month}/${latest.day} 조사 · 한국농수산식품유통공사(공공데이터포털)'
        '${s.marketFromCache ? ' · 저장해 둔 값' : ''}\n'
        '도매시장 가격이라 거래처 납품가와는 달라요. 오르내림을 참고하세요.',
      ),
    ]);
  }
}

/// 🧅 양파                      21,540원 / 15kg
/// 양파 상품 · 중도매
/// [1주 전 +4%] [1개월 전 +13%] [1년 전 +19%]
class _MarketRow extends StatelessWidget {
  const _MarketRow({required this.itemName, required this.price, required this.showDivider});
  final String itemName;
  final MarketPrice price;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final m = price;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: showDivider ? const Border(bottom: BorderSide(color: AppColors.border)) : null),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(itemName, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink))),
          Text('${fmt(m.price.roundToDouble())}원', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
          Text(' / ${m.unitText}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        const SizedBox(height: 3),
        Text('${m.label} · ${m.seName} · ${m.dateText} 조사', style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
        const SizedBox(height: 7),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _PctChip('1주 전', m.weekPct),
          _PctChip('1개월 전', m.monthPct),
          _PctChip('1년 전', m.yearPct),
        ]),
      ]),
    );
  }
}

/// 등락 표시: 오르면 빨강, 내리면 초록, 그대로·자료 없음은 회색
class _PctChip extends StatelessWidget {
  const _PctChip(this.label, this.pct);
  final String label;
  final double? pct;

  @override
  Widget build(BuildContext context) {
    final r = pct?.round();
    final (bg, fg) = r == null || r == 0
        ? (const Color(0xFFF0F2F5), const Color(0xFF667487))
        : r > 0
            ? (AppColors.redBg, const Color(0xFFD44952))
            : (AppColors.tealBg, const Color(0xFF14835D));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(
        '$label ${pct == null ? '자료 없음' : marketPctText(pct!)}',
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg),
      ),
    );
  }
}
