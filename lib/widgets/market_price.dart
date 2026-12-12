import 'dart:math' show max, min;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/daily_price.dart';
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

// ---------------- 일별 시세 흐름 (발주 화면) ----------------

const _upFg = Color(0xFFD44952);
const _downFg = Color(0xFF14835D);
const _flatFg = Color(0xFFA9B3C2);

/// 발주 품목 옆 배지: "▲ 3일 +13%" / "▼ 3일 -12%". 3일 연속 오르거나 내린 게 아니면 그리지 않음
class TrendBadge extends StatelessWidget {
  const TrendBadge(this.trend, {super.key});
  final PriceTrend? trend;

  @override
  Widget build(BuildContext context) {
    final t = trend;
    if (t == null || t.streak == 0) return const SizedBox.shrink();
    final up = t.streak > 0;
    final pct = t.streakPct;
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(color: up ? AppColors.redBg : AppColors.tealBg, borderRadius: BorderRadius.circular(8)),
      child: Text(
        '${up ? '▲' : '▼'} 3일${pct == null ? '' : ' ${marketPctText(pct)}'}',
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: up ? _upFg : _downFg),
      ),
    );
  }
}

/// 발주 화면 '시세 흐름 (참고)': 우리 품목의 최근 5일 1kg 시세 흐름선과 3일 연속·전날·1주 전 등락.
/// 일별 시세가 아직 없으면(서비스 신청 전·연결 실패) 예전 '도매 시세' 카드를 대신 보여 준다.
/// 가격과 오르내림만 보여 준다 (주문량 권유 없음: 판단은 사장님).
class PriceTrendCard extends StatefulWidget {
  const PriceTrendCard({super.key, this.itemIds, this.emptyText, this.firstItemId});

  /// 이 품목만 보여 줌 (발주 화면: 고른 거래처 품목). null이면 우리 매장 품목 모두
  final Set<String>? itemIds;

  /// [itemIds] 중 시세가 있는 품목이 없을 때 안내 (예: "다온축산 품목은 도매 시세가 없어요")
  final String? emptyText;

  /// 이 품목을 맨 위에 (12/12 밤: 발주 화면에서 품목의 시세 글자 ▲14%를 눌러 왔을 때)
  final String? firstItemId;

  @override
  State<PriceTrendCard> createState() => _PriceTrendCardState();
}

class _PriceTrendCardState extends State<PriceTrendCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().loadMarket();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final all = s.trendItems;
    if (all.isEmpty) return const MarketPriceCard();
    final ids = widget.itemIds;
    final picked = ids == null ? all : [for (final e in all) if (ids.contains(e.$1.id)) e];
    final first = widget.firstItemId;
    final list = [
      for (final e in picked) if (e.$1.id == first) e,
      for (final e in picked) if (e.$1.id != first) e,
    ];
    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SubText(widget.emptyText ?? '이 품목들은 도매 시세가 없어요.'),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(
        '시세 흐름 (참고)',
        trailing: InkWell(
          onTap: s.marketLoading ? null : () => s.loadMarket(force: true),
          child: Text(s.marketLoading ? '받는 중…' : '새로고침', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.blue)),
        ),
      ),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        child: Column(children: [
          for (final (i, (x, t)) in list.indexed) _TrendRow(itemName: x.name, trend: t, showDivider: i < list.length - 1),
        ]),
      ),
      const SizedBox(height: 8),
      const SubText('가락시장 정산가 평균 · 한국농수산식품유통공사\n도매시장 가격이라 거래처 납품가와는 달라요. 오르내림을 참고하세요.'),
    ]);
  }
}

/// 양파                       1,436원 / kg
/// 가락 · 12/10 · 거래 182톤
/// ─── 흐름선 (최근 5일) ───
/// [3일 연속 상승] [전날보다 +4%] [1주 전 +9%]
class _TrendRow extends StatelessWidget {
  const _TrendRow({required this.itemName, required this.trend, required this.showDivider});
  final String itemName;
  final PriceTrend trend;
  final bool showDivider;

  static String _kgText(double kg) =>
      kg >= 1000 ? '${kg >= 10000 ? fmt((kg / 1000).roundToDouble()) : (kg / 1000).toStringAsFixed(1)}톤' : '${fmt(kg.roundToDouble())}kg';

  @override
  Widget build(BuildContext context) {
    final t = trend;
    final d = t.lastDate;
    final same = itemName.replaceAll(' ', '') == t.name;
    final day = t.dayPct;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: showDivider ? const Border(bottom: BorderSide(color: AppColors.border)) : null),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(itemName, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink))),
          Text('${fmt(t.last.perKg.roundToDouble())}원', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const Text(' / kg', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        const SizedBox(height: 3),
        Text(
          '${same ? '' : '${t.name} · '}가락 · ${d.month}/${d.day} · 거래 ${_kgText(t.last.kg)}',
          style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
        ),
        const SizedBox(height: 6),
        SizedBox(height: 46, width: double.infinity, child: CustomPaint(painter: _SparkPainter(t.recent, t.streak))),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (t.streak > 0) const _TagChip('3일 연속 상승', 1),
          if (t.streak < 0) const _TagChip('3일 연속 하락', -1),
          if (t.streak == 0 && day != null && day.abs() < 1) const _TagChip('큰 변화 없음', 0),
          _PctChip('전날보다', day),
          if (t.weekPct != null) _PctChip('1주 전', t.weekPct),
        ]),
      ]),
    );
  }
}

/// 글자만 있는 칩 (오름 빨강 · 내림 초록 · 그대로 회색)
class _TagChip extends StatelessWidget {
  const _TagChip(this.text, this.tone);
  final String text;
  final int tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone == 0
        ? (const Color(0xFFF0F2F5), const Color(0xFF667487))
        : tone > 0
            ? (AppColors.redBg, _upFg)
            : (AppColors.tealBg, _downFg);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg)),
    );
  }
}

/// 최근 며칠 1kg 시세 흐름선. 3일 연속이면 마지막 3구간을 빨강(오름)·초록(내림)으로, 아래에 날짜
class _SparkPainter extends CustomPainter {
  _SparkPainter(this.points, this.streak);
  final List<(DateTime, DayPrice)> points;
  final int streak;

  @override
  void paint(Canvas canvas, Size size) {
    final n = points.length;
    if (n == 0) return;
    const padX = 16.0, top = 4.0, labelH = 16.0;
    final h = size.height - labelH - top - 4;
    final vals = [for (final p in points) p.$2.perKg];
    final lo = vals.reduce(min), hi = vals.reduce(max);
    double x(int i) => n == 1 ? size.width / 2 : padX + (size.width - padX * 2) * i / (n - 1);
    double y(int i) => hi - lo < 1e-9 ? top + h / 2 : top + h - (vals[i] - lo) / (hi - lo) * h;
    Color color(int i) => streak != 0 && i >= n - 3 ? (streak > 0 ? _upFg : _downFg) : _flatFg;
    for (var i = 1; i < n; i++) {
      final paint = Paint()
        ..color = color(i)
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(x(i - 1), y(i - 1)), Offset(x(i), y(i)), paint);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawCircle(Offset(x(i), y(i)), i == n - 1 ? 3.4 : 2.6, Paint()..color = color(i));
      final d = points[i].$1;
      final tp = TextPainter(
        text: TextSpan(text: '${d.month}/${d.day}', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x(i) - tp.width / 2, size.height - tp.height));
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.points != points || old.streak != streak;
}
