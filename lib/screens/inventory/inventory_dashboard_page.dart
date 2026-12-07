// 재고 관리 대시보드 화면
// - 요약 카드 (전체 품목 / 부족 / 입고 금액 / 빠진 재고)
// - 그래프 기간: 주간(월~일, 달력으로 주 선택) / 월간(1~12월)
// - 요일별·월별 입고 금액 막대, 빠진 재고 누적 막대, 입고 vs 빠진 재고 꺾은선
// - 현재 재고 (검색, 카테고리 필터, 남은 양 막대) — 통계 기록 화면에서는 끄고 재고 목록에서 StockItemCard로 사용
// - 입·출고 기록 표 (전체 / 입고 / 출고)
//
// 외부 패키지 없이 Flutter SDK만 사용합니다.
// 실제 데이터는 InventoryDashboardPage의 items / history / dailyLoader 로 넘기면 됩니다.
// 넘기지 않으면 InventorySampleData(예시 값)를 사용합니다.

import 'dart:math' as math;

import 'package:flutter/material.dart';

// ─────────────────────────────────────────────────────────────
// 데이터 모델
// ─────────────────────────────────────────────────────────────

/// 품목 하나의 현재 재고.
class StockItem {
  const StockItem({
    required this.name,
    required this.category,
    required this.unit,
    required this.inDate,
    required this.current,
    required this.base,
    required this.unitLabel,
  });

  final String name;

  /// 냉장 / 냉동 / 상온 / 기타
  final String category;

  /// 포장 단위 설명 (예: "1,000ml 병", "낱개")
  final String unit;

  /// 명세서 입고일
  final DateTime inDate;

  /// 현재 남은 양
  final double current;

  /// 기준량 (마지막 입고량)
  final double base;

  /// 수량 단위 (ml, g, 개 …)
  final String unitLabel;

  double get used => math.max(0, base - current);

  /// 남은 비율 0~100
  int get percent => base <= 0 ? 0 : ((current / base) * 100).round().clamp(0, 100);
}

enum StockStatus { low, warn, ok }

enum FlowType { inbound, outbound }

/// 입·출고 기록 한 줄.
class StockHistory {
  const StockHistory({
    required this.date,
    required this.type,
    required this.name,
    required this.amount,
    required this.left,
    required this.unitLabel,
  });

  final DateTime date;
  final FlowType type;
  final String name;

  /// 입고·출고 수량 (항상 양수)
  final double amount;

  /// 처리 후 잔량
  final double left;
  final String unitLabel;
}

/// 하루치 금액 (단위: 만원).
class DailyFlow {
  const DailyFlow({
    required this.inbound,
    required this.sales,
    required this.waste,
    required this.broken,
  });

  /// 입고 금액
  final double inbound;

  /// 판매 사용 (POS)
  final double sales;

  /// 폐기
  final double waste;

  /// 파손·추가소모
  final double broken;

  double get outbound => sales + waste + broken;

  DailyFlow operator +(DailyFlow o) => DailyFlow(
        inbound: inbound + o.inbound,
        sales: sales + o.sales,
        waste: waste + o.waste,
        broken: broken + o.broken,
      );

  static const zero = DailyFlow(inbound: 0, sales: 0, waste: 0, broken: 0);
}

/// 날짜 → 그날 금액. 아직 오지 않은 날이나 데이터가 없으면 null.
typedef DailyLoader = DailyFlow? Function(DateTime day);

// ─────────────────────────────────────────────────────────────
// 예시 데이터 (실제 데이터를 연결하면 지워도 됩니다)
// ─────────────────────────────────────────────────────────────

class InventorySampleData {
  InventorySampleData._();

  static final List<StockItem> items = [
    StockItem(name: '레몬즙 원액', category: '냉장', unit: '1,000ml 병', inDate: DateTime(2026, 11, 5), current: 170, base: 1000, unitLabel: 'ml'),
    StockItem(name: '배달 용기', category: '상온', unit: '낱개', inDate: DateTime(2026, 11, 5), current: 3, base: 100, unitLabel: '개'),
    StockItem(name: '달걀', category: '냉장', unit: '낱개', inDate: DateTime(2026, 11, 6), current: 30, base: 60, unitLabel: '개'),
    StockItem(name: '바질', category: '냉장', unit: '100g 팩', inDate: DateTime(2026, 11, 27), current: 546, base: 600, unitLabel: 'g'),
    StockItem(name: '설탕', category: '상온', unit: '1kg 봉', inDate: DateTime(2026, 11, 5), current: 1000, base: 1000, unitLabel: 'g'),
    StockItem(name: '소금', category: '상온', unit: '1kg 봉', inDate: DateTime(2026, 11, 5), current: 1000, base: 1000, unitLabel: 'g'),
  ];

  static final List<StockHistory> history = [
    StockHistory(date: DateTime(2026, 11, 27), type: FlowType.outbound, name: '바질', amount: 54, left: 546, unitLabel: 'g'),
    StockHistory(date: DateTime(2026, 11, 27), type: FlowType.inbound, name: '바질', amount: 600, left: 600, unitLabel: 'g'),
    StockHistory(date: DateTime(2026, 11, 26), type: FlowType.outbound, name: '레몬즙 원액', amount: 230, left: 170, unitLabel: 'ml'),
    StockHistory(date: DateTime(2026, 11, 25), type: FlowType.outbound, name: '배달 용기', amount: 40, left: 3, unitLabel: '개'),
    StockHistory(date: DateTime(2026, 11, 20), type: FlowType.outbound, name: '달걀', amount: 30, left: 30, unitLabel: '개'),
    StockHistory(date: DateTime(2026, 11, 6), type: FlowType.inbound, name: '달걀', amount: 60, left: 60, unitLabel: '개'),
    StockHistory(date: DateTime(2026, 11, 5), type: FlowType.inbound, name: '레몬즙 원액', amount: 1000, left: 1000, unitLabel: 'ml'),
  ];

  static const Map<int, List<double>> _fixed = {
    20261123: [0, 4.6, 0, 0.4],
    20261124: [10.2, 6.1, 0.8, 0.2],
    20261125: [5.1, 5.5, 0.4, 0.6],
    20261126: [0, 6.8, 0.5, 0.3],
    20261127: [7.4, 5.2, 0.3, 0.4],
  };

  static double _rnd(int k) {
    final x = math.sin(k) * 10000;
    return x - x.floorToDouble();
  }

  static double _r1(double v) => (v * 10).round() / 10;

  /// 예시용 하루 금액. today 이후는 null.
  static DailyFlow? daily(DateTime day, DateTime today) {
    if (day.isAfter(today)) return null;
    final k = day.year * 10000 + day.month * 100 + day.day;
    final f = _fixed[k];
    if (f != null) return DailyFlow(inbound: f[0], sales: f[1], waste: f[2], broken: f[3]);
    final a1 = _rnd(k), a2 = _rnd(k + 1), a3 = _rnd(k + 2), a4 = _rnd(k + 3);
    return DailyFlow(
      inbound: a1 < 0.4 ? 0 : _r1(3 + a1 * 8),
      sales: _r1(4 + a2 * 3),
      waste: _r1(a3 * 0.8),
      broken: _r1(0.2 + a4 * 0.4),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// 색상
// ─────────────────────────────────────────────────────────────

class _C {
  static const bg = Color(0xFFF3F5F9);
  static const card = Colors.white;
  static const text = Color(0xFF111827);
  static const sub = Color(0xFF4B5563);
  static const sub2 = Color(0xFF374151);
  static const muted = Color(0xFF9CA3AF);
  static const line = Color(0xFFE5E7EB);
  static const lineSoft = Color(0xFFF0F1F4);
  static const chip = Color(0xFFF3F4F6);
  static const track = Color(0xFFEEF0F4);

  static const blue = Color(0xFF2563EB);
  static const blueText = Color(0xFF1D4ED8);
  static const blueSoft = Color(0xFFDBEAFE);
  static const blueBg = Color(0xFFEFF6FF);
  static const blueDeep = Color(0xFF1E40AF);

  static const orange = Color(0xFFF97316);
  static const orangeLine = Color(0xFFEA580C);
  static const orangeText = Color(0xFFC2410C);
  static const orangeSoft = Color(0xFFFFEDD5);
  static const orangeDeep = Color(0xFF9A3412);

  static const red = Color(0xFFDC2626);
  static const redText = Color(0xFFB91C1C);
  static const redSoft = Color(0xFFFEE2E2);
  static const redBg = Color(0xFFFEF2F2);
  static const redDeep = Color(0xFF991B1B);

  static const green = Color(0xFF059669);
  static const amber = Color(0xFFF59E0B);
}

// ─────────────────────────────────────────────────────────────
// 화면
// ─────────────────────────────────────────────────────────────

enum _Period { week, month }

class InventoryDashboardPage extends StatefulWidget {
  const InventoryDashboardPage({
    super.key,
    this.items,
    this.history,
    this.dailyLoader,
    this.today,
    this.onAddItem,
    this.title = '재고 관리',
    this.showStock = true,
    this.extraSections = const [],
    this.onBack,
  });

  /// 맨 위 제목 (통계 기록 화면에서는 '통계 기록')
  final String title;

  /// 현재 재고 칸 표시 (통계 기록에서는 끔: 현재 재고는 재고 탭 재고 목록으로 옮김)
  final bool showStock;

  /// 입·출고 기록 아래에 붙일 칸들 (거래처별 입고, POS 판매 등)
  final List<Widget> extraSections;

  /// 있으면 맨 위에 '← 돌아가기' 표시
  final VoidCallback? onBack;

  /// 현재 재고 목록. null이면 예시 데이터.
  final List<StockItem>? items;

  /// 입·출고 기록. null이면 예시 데이터.
  final List<StockHistory>? history;

  /// 날짜별 금액. null이면 예시 데이터.
  final DailyLoader? dailyLoader;

  /// 기준 날짜. null이면 오늘.
  final DateTime? today;

  /// "+ 품목 추가" 버튼 (null이면 버튼을 숨김)
  final VoidCallback? onAddItem;

  @override
  State<InventoryDashboardPage> createState() => _InventoryDashboardPageState();
}

class _InventoryDashboardPageState extends State<InventoryDashboardPage> {
  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  static const _categories = ['전체', '냉장', '냉동', '상온', '기타'];

  late final DateTime _today;
  late DateTime _weekStart; // 선택한 주의 월요일
  late DateTime _calMonth; // 달력에 보이는 달 (1일)
  _Period _period = _Period.week;
  String _category = '전체';
  FlowType? _historyFilter; // null = 전체
  String _query = '';

  @override
  void initState() {
    super.initState();
    final t = widget.today ?? DateTime.now();
    _today = DateTime(t.year, t.month, t.day);
    _weekStart = _mondayOf(_today);
    _calMonth = DateTime(_today.year, _today.month);
  }

  // ── 데이터 헬퍼 ──────────────────────────────────────────

  List<StockItem> get _items => widget.items ?? InventorySampleData.items;
  List<StockHistory> get _history => widget.history ?? InventorySampleData.history;

  DailyFlow? _daily(DateTime d) {
    if (d.isAfter(_today)) return null;
    final loader = widget.dailyLoader;
    return loader != null ? loader(d) : InventorySampleData.daily(d, _today);
  }

  static DateTime _mondayOf(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));
  static DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  static String _num(double v) {
    final isInt = v == v.roundToDouble();
    final s = isInt ? v.round().toString() : v.toStringAsFixed(1);
    final parts = s.split('.');
    final intPart = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
    return parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
  }

  static StockStatus _status(StockItem i) {
    final p = i.percent;
    if (p < 30) return StockStatus.low;
    if (p < 60) return StockStatus.warn;
    return StockStatus.ok;
  }

  /// 그래프용 데이터 (주간: 월~일 7칸, 월간: 1~12월 12칸)
  _ChartData _chartData() {
    if (_period == _Period.week) {
      final days = List.generate(7, (i) => _addDays(_weekStart, i));
      return _ChartData(
        labels: _weekdays,
        subs: days.map((d) => '${d.day}일').toList(),
        values: days.map(_daily).toList(),
        decimals: 1,
      );
    }
    final year = _today.year;
    final values = List<DailyFlow?>.filled(12, null);
    for (var d = DateTime(year, 1, 1); !d.isAfter(_today) && d.year == year; d = _addDays(d, 1)) {
      final f = _daily(d);
      if (f == null) continue;
      values[d.month - 1] = (values[d.month - 1] ?? DailyFlow.zero) + f;
    }
    return _ChartData(
      labels: List.generate(12, (i) => '${i + 1}월'),
      subs: List.generate(12, (i) => i + 1 == _today.month ? '진행중' : ''),
      values: values,
      decimals: 0,
    );
  }

  // ── 빌드 ────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final chart = _chartData();
    final isWeek = _period == _Period.week;
    final inTotal = chart.values.fold<double>(0, (s, v) => s + (v?.inbound ?? 0));
    final outTotal = chart.values.fold<double>(0, (s, v) => s + (v?.outbound ?? 0));
    final lowCount = _items.where((i) => _status(i) == StockStatus.low).length;

    return Scaffold(
      backgroundColor: _C.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            _header(),
            const SizedBox(height: 16),
            _kpis(
              total: _items.length,
              low: lowCount,
              inLabel: isWeek ? '선택한 주 입고 금액' : '올해 입고 금액',
              outLabel: isWeek ? '선택한 주 빠진 재고' : '올해 빠진 재고',
              inTotal: isWeek ? inTotal.toStringAsFixed(1) : _num(inTotal.roundToDouble()),
              outTotal: isWeek ? outTotal.toStringAsFixed(1) : _num(outTotal.roundToDouble()),
            ),
            const SizedBox(height: 16),
            _periodCard(isWeek),
            const SizedBox(height: 16),
            _Card(
              title: isWeek ? '요일별 입고 금액' : '월별 입고 금액',
              trailing: '단위 만원',
              child: _BarChart(data: chart),
            ),
            const SizedBox(height: 16),
            _Card(
              title: isWeek ? '요일별 빠진 재고' : '월별 빠진 재고',
              trailing: '금액 기준 · 만원',
              child: _StackedBarChart(data: chart),
            ),
            const SizedBox(height: 16),
            _Card(
              title: '입고 vs 빠진 재고 추이',
              trailing: '단위 만원',
              child: _LineChart(data: chart),
            ),
            if (widget.showStock) ...[
              const SizedBox(height: 16),
              _stockSection(),
            ],
            const SizedBox(height: 16),
            _historySection(),
            for (final w in widget.extraSections) ...[
              const SizedBox(height: 16),
              w,
            ],
            const SizedBox(height: 16),
            if (widget.dailyLoader == null)
              const Text(
                '그래프 금액은 예시 값입니다',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: _C.sub),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final row = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${_today.year}년 ${_today.month}월 ${_today.day}일 기준',
                  style: const TextStyle(fontSize: 13, color: _C.sub)),
              const SizedBox(height: 2),
              Text(widget.title,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: _C.text)),
            ],
          ),
        ),
        if (widget.onAddItem != null)
        SizedBox(
          height: 44,
          child: FilledButton(
            onPressed: widget.onAddItem,
            style: FilledButton.styleFrom(
              backgroundColor: _C.blue,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            child: const Text('+ 품목 추가'),
          ),
        ),
      ],
    );
    if (widget.onBack == null) return row;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      InkWell(
        onTap: widget.onBack,
        child: const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('← 돌아가기', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF718096))),
        ),
      ),
      row,
    ]);
  }

  Widget _kpis({
    required int total,
    required int low,
    required String inLabel,
    required String outLabel,
    required String inTotal,
    required String outTotal,
  }) {
    Widget tile(String label, String value, String unit, Color bg, Color labelColor, Color valueColor) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 13, color: labelColor)),
              const SizedBox(height: 4),
              Text.rich(TextSpan(children: [
                TextSpan(text: value, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: valueColor)),
                TextSpan(text: ' $unit', style: TextStyle(fontSize: 15, color: labelColor)),
              ])),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(children: [
          tile('전체 품목', '$total', '개', _C.card, _C.sub, _C.text),
          const SizedBox(width: 10),
          tile('부족 · 주문 필요', '$low', '개', _C.redBg, _C.redDeep, _C.redText),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          tile(inLabel, inTotal, '만원', _C.card, _C.sub, _C.blueText),
          const SizedBox(width: 10),
          tile(outLabel, outTotal, '만원', _C.card, _C.sub, _C.orangeText),
        ]),
      ],
    );
  }

  // ── 기간 선택 + 달력 ─────────────────────────────────────

  Widget _periodCard(bool isWeek) {
    final we = _addDays(_weekStart, 6);
    final range = isWeek
        ? '${_weekStart.month}월 ${_weekStart.day}일(월) ~ ${we.month}월 ${we.day}일(일)'
        : '${_today.year}년 1월 ~ 12월';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: _C.card, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('그래프 기간', style: TextStyle(fontSize: 12, color: _C.sub)),
                    const SizedBox(height: 2),
                    Text(range, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _C.text)),
                  ],
                ),
              ),
              _Segmented<_Period>(
                width: 144,
                value: _period,
                options: const {_Period.week: '주간', _Period.month: '월간'},
                onChanged: (p) => setState(() => _period = p),
              ),
            ],
          ),
          if (isWeek) ...[
            const SizedBox(height: 10),
            const Divider(height: 1, color: _C.lineSoft),
            const SizedBox(height: 6),
            _calendar(),
          ],
        ],
      ),
    );
  }

  Widget _calendar() {
    final firstMonth = DateTime(_today.year, 1);
    final lastMonth = DateTime(_today.year, _today.month);
    final canPrev = _calMonth.isAfter(firstMonth);
    final canNext = _calMonth.isBefore(lastMonth);

    final monthEnd = DateTime(_calMonth.year, _calMonth.month + 1, 0);
    final weeks = <DateTime>[];
    for (var st = _mondayOf(_calMonth); !st.isAfter(monthEnd); st = _addDays(st, 7)) {
      weeks.add(st);
    }

    const totalWidth = 64.0;
    const headStyle = TextStyle(fontSize: 11, color: _C.sub);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '이전 달',
              onPressed: canPrev ? () => setState(() => _calMonth = DateTime(_calMonth.year, _calMonth.month - 1)) : null,
              icon: const Icon(Icons.chevron_left),
              color: _C.text,
            ),
            Expanded(
              child: Text('${_calMonth.year}년 ${_calMonth.month}월',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _C.text)),
            ),
            IconButton(
              tooltip: '다음 달',
              onPressed: canNext ? () => setState(() => _calMonth = DateTime(_calMonth.year, _calMonth.month + 1)) : null,
              icon: const Icon(Icons.chevron_right),
              color: _C.text,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(children: [
            for (final w in _weekdays) Expanded(child: Text(w, textAlign: TextAlign.center, style: headStyle)),
            const SizedBox(width: totalWidth, child: Text('빠진 재고', textAlign: TextAlign.right, style: headStyle)),
          ]),
        ),
        const SizedBox(height: 4),
        for (final st in weeks) _calendarWeek(st, totalWidth),
        const SizedBox(height: 4),
        const Text('주를 누르면 그 주의 그래프가 나옵니다 · 합계 단위 만원',
            style: TextStyle(fontSize: 11, color: _C.sub)),
      ],
    );
  }

  Widget _calendarWeek(DateTime st, double totalWidth) {
    final open = !st.isAfter(_today);
    final selected = _sameDay(st, _weekStart);
    var total = 0.0;
    final cells = <Widget>[];
    for (var i = 0; i < 7; i++) {
      final d = _addDays(st, i);
      total += _daily(d)?.outbound ?? 0;
      final isToday = _sameDay(d, _today);
      final inMonth = d.month == _calMonth.month;
      final color = isToday
          ? Colors.white
          : (!inMonth || d.isAfter(_today))
              ? _C.muted
              : _C.text;
      cells.add(Expanded(
        child: Center(
          child: Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: isToday ? _C.blue : Colors.transparent, shape: BoxShape.circle),
            child: Text('${d.day}',
                style: TextStyle(fontSize: 13, color: color, fontWeight: isToday ? FontWeight.w800 : FontWeight.w500)),
          ),
        ),
      ));
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? _C.blueBg : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: selected ? _C.blue : Colors.transparent, width: 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: open ? () => setState(() => _weekStart = st) : null,
          child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(children: [
                ...cells,
                SizedBox(
                  width: totalWidth,
                  child: Text(open ? total.toStringAsFixed(1) : '-',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700, color: open ? _C.orangeText : _C.muted)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  // ── 현재 재고 ───────────────────────────────────────────

  Widget _stockSection() {
    final list = _items
        .where((i) => _category == '전체' || i.category == _category)
        .where((i) => _query.isEmpty || i.name.contains(_query))
        .toList()
      ..sort((a, b) => a.percent.compareTo(b.percent));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: _C.card, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                  child: Text('현재 재고', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _C.text))),
              Text('부족한 품목부터 표시', style: TextStyle(fontSize: 12, color: _C.sub)),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            onChanged: (v) => setState(() => _query = v.trim()),
            decoration: InputDecoration(
              hintText: '품목명 검색',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFD1D5DB))),
            ),
          ),
          const SizedBox(height: 14),
          // 분류 버튼: 가로 한 줄, 화면보다 길면 옆으로 밀어서 보기
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, c) in _categories.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  _Pill(
                    label: c,
                    selected: c == _category,
                    onTap: () => setState(() => _category = c),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('해당하는 품목이 없습니다', textAlign: TextAlign.center, style: TextStyle(color: _C.sub)),
            ),
          for (final item in list) ...[
            _StockCard(item: item, status: _status(item), fmt: _num),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }

  // ── 입·출고 기록 ────────────────────────────────────────

  Widget _historySection() {
    final rows = _history.where((h) => _historyFilter == null || h.type == _historyFilter).toList();
    const head = TextStyle(fontSize: 12, color: _C.sub);
    String md(DateTime d) => '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: _C.card, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('입·출고 기록', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _C.text)),
          const SizedBox(height: 12),
          _Segmented<FlowType?>(
            value: _historyFilter,
            options: const {null: '전체', FlowType.inbound: '입고', FlowType.outbound: '출고'},
            onChanged: (v) => setState(() => _historyFilter = v),
          ),
          const SizedBox(height: 12),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              SizedBox(width: 52, child: Text('날짜', style: head)),
              Expanded(child: Text('품목', style: head)),
              SizedBox(width: 76, child: Text('수량', textAlign: TextAlign.right, style: head)),
              SizedBox(width: 64, child: Text('잔량', textAlign: TextAlign.right, style: head)),
            ]),
          ),
          const SizedBox(height: 4),
          for (final h in rows)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: _C.lineSoft))),
              child: Row(children: [
                SizedBox(width: 52, child: Text(md(h.date), style: const TextStyle(fontSize: 13, color: _C.sub))),
                Expanded(
                  child: Row(children: [
                    _Tag(
                      label: h.type == FlowType.inbound ? '입고' : '출고',
                      color: h.type == FlowType.inbound ? _C.blueText : _C.orangeText,
                      bg: h.type == FlowType.inbound ? _C.blueSoft : _C.orangeSoft,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(h.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _C.text)),
                    ),
                  ]),
                ),
                SizedBox(
                  width: 76,
                  child: Text(
                    '${h.type == FlowType.inbound ? '+' : '−'}${_num(h.amount)}${h.unitLabel}',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: h.type == FlowType.inbound ? _C.blueText : _C.orangeText),
                  ),
                ),
                SizedBox(
                  width: 64,
                  child: Text('${_num(h.left)}${h.unitLabel}',
                      textAlign: TextAlign.right, style: const TextStyle(fontSize: 14, color: _C.sub2)),
                ),
              ]),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// 그래프
// ─────────────────────────────────────────────────────────────

class _ChartData {
  const _ChartData({
    required this.labels,
    required this.subs,
    required this.values,
    required this.decimals,
  });

  final List<String> labels;
  final List<String> subs;
  final List<DailyFlow?> values;
  final int decimals;

  int get length => labels.length;
  bool get dense => length > 7;

  String fmt(double v) => v.toStringAsFixed(decimals);

  double maxOf(double Function(DailyFlow) pick) =>
      values.whereType<DailyFlow>().map(pick).fold<double>(0, (a, b) => math.max(a, b));
}

const double _plotHeight = 110;

class _AxisLabels extends StatelessWidget {
  const _AxisLabels({required this.data});
  final _ChartData data;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        for (var i = 0; i < data.length; i++)
          Expanded(
            child: Text(
              data.subs[i].isEmpty ? data.labels[i] : '${data.labels[i]}\n${data.subs[i]}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: data.dense ? 11 : 12, color: _C.sub, height: 1.3),
            ),
          ),
      ]),
    );
  }
}

class _BarChart extends StatelessWidget {
  const _BarChart({required this.data});
  final _ChartData data;

  @override
  Widget build(BuildContext context) {
    final max = data.maxOf((v) => v.inbound);
    final barW = data.dense ? 16.0 : 26.0;
    final valSize = data.dense ? 10.0 : 12.0;

    return Column(children: [
      Container(
        height: 150,
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _C.line))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final v in data.values)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      v == null ? '-' : data.fmt(v.inbound),
                      style: TextStyle(
                        fontSize: valSize,
                        fontWeight: FontWeight.w700,
                        color: (v == null || v.inbound == 0) ? _C.muted : _C.blueText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: barW,
                      height: (v == null || v.inbound == 0 || max == 0) ? 2 : v.inbound / max * _plotHeight,
                      decoration: const BoxDecoration(
                        color: _C.blue,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(6)),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      _AxisLabels(data: data),
    ]);
  }
}

class _StackedBarChart extends StatelessWidget {
  const _StackedBarChart({required this.data});
  final _ChartData data;

  @override
  Widget build(BuildContext context) {
    final max = data.maxOf((v) => v.outbound);
    final barW = data.dense ? 16.0 : 26.0;
    final valSize = data.dense ? 10.0 : 12.0;
    double h(double x) => max == 0 ? 0 : x / max * _plotHeight;

    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 5),
          Text(t, style: const TextStyle(fontSize: 12, color: _C.sub2)),
        ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        height: 150,
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _C.line))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final v in data.values)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      v == null ? '-' : data.fmt(v.outbound),
                      style: TextStyle(
                          fontSize: valSize, fontWeight: FontWeight.w700, color: v == null ? _C.muted : _C.sub2),
                    ),
                    const SizedBox(height: 4),
                    if (v != null)
                      ClipRRect(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                        child: SizedBox(
                          width: barW,
                          child: Column(children: [
                            Container(height: h(v.broken), color: _C.amber),
                            Container(height: h(v.waste), color: _C.red),
                            Container(height: h(v.sales), color: _C.green),
                          ]),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      _AxisLabels(data: data),
      const SizedBox(height: 12),
      Wrap(spacing: 14, runSpacing: 6, children: [
        legend(_C.green, '판매 사용 (POS)'),
        legend(_C.red, '폐기'),
        legend(_C.amber, '파손·추가소모'),
      ]),
    ]);
  }
}

class _LineChart extends StatelessWidget {
  const _LineChart({required this.data});
  final _ChartData data;

  @override
  Widget build(BuildContext context) {
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 16, height: 3, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 5),
          Text(t, style: const TextStyle(fontSize: 12, color: _C.sub2)),
        ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 14, children: [
        legend(_C.blue, '입고 금액'),
        legend(_C.orangeLine, '빠진 재고 금액'),
      ]),
      const SizedBox(height: 10),
      Container(
        height: 160,
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _C.line))),
        child: CustomPaint(
          size: Size.infinite,
          painter: _LinePainter(data),
        ),
      ),
      _AxisLabels(data: data),
    ]);
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.data);
  final _ChartData data;

  @override
  void paint(Canvas canvas, Size size) {
    final n = data.length;
    final maxV = math.max(data.maxOf((v) => v.inbound), data.maxOf((v) => v.outbound));
    if (maxV == 0) return;

    // 가로 보조선
    final grid = Paint()
      ..color = _C.lineSoft
      ..strokeWidth = 1;
    for (final y in [40.0, 85.0, 130.0]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    double x(int i) => size.width / n * (i + 0.5);
    double y(double v) => 130 - v / maxV * 100;

    final inPts = <int, Offset>{};
    final outPts = <int, Offset>{};
    for (var i = 0; i < n; i++) {
      final v = data.values[i];
      if (v == null) continue;
      inPts[i] = Offset(x(i), y(v.inbound));
      outPts[i] = Offset(x(i), y(v.outbound));
    }

    void drawLine(Map<int, Offset> pts, Color color) {
      if (pts.isEmpty) return;
      final path = Path();
      var first = true;
      for (final p in pts.values) {
        if (first) {
          path.moveTo(p.dx, p.dy);
          first = false;
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    void drawDots(Map<int, Offset> pts, Map<int, Offset> other, Color color, Color textColor,
        double Function(DailyFlow) pick) {
      final fill = Paint()..color = Colors.white;
      final ring = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      pts.forEach((i, p) {
        canvas.drawCircle(p, 4, fill);
        canvas.drawCircle(p, 4, ring);
        final tp = TextPainter(
          text: TextSpan(
            text: data.fmt(pick(data.values[i]!)),
            style: TextStyle(fontSize: data.dense ? 10 : 11, fontWeight: FontWeight.w700, color: textColor),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final above = p.dy <= (other[i]?.dy ?? p.dy);
        final ty = above ? p.dy - 8 - tp.height : p.dy + 8;
        tp.paint(canvas, Offset(p.dx - tp.width / 2, ty));
      });
    }

    drawLine(inPts, _C.blue);
    drawLine(outPts, _C.orangeLine);
    drawDots(inPts, outPts, _C.blue, _C.blueText, (v) => v.inbound);
    drawDots(outPts, inPts, _C.orangeLine, _C.orangeText, (v) => v.outbound);
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) => old.data != data;
}

// ─────────────────────────────────────────────────────────────
// 작은 위젯들
// ─────────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.trailing});
  final String title;
  final String? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: _C.card, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
                child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _C.text))),
            if (trailing != null) Text(trailing!, style: const TextStyle(fontSize: 12, color: _C.sub)),
          ]),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// 회색 바탕 위에 흰색으로 선택이 표시되는 탭 버튼
class _Segmented<T> extends StatelessWidget {
  const _Segmented({required this.value, required this.options, required this.onChanged, this.width});
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: _C.chip, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          for (final e in options.entries) ...[
            if (e.key != options.keys.first) const SizedBox(width: 4),
            Expanded(
              child: Material(
                color: e.key == value ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => onChanged(e.key),
                  child: SizedBox(
                    height: 36,
                    child: Center(
                      child: Text(e.value,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: e.key == value ? _C.text : _C.sub)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? _C.text : Colors.white,
      shape: StadiumBorder(side: BorderSide(color: selected ? _C.text : const Color(0xFFD1D5DB))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          // 글자 폭만큼만 (alignment를 쓰면 줄 전체 폭으로 늘어남)
          child: Center(
            widthFactor: 1,
            child: Text(label,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600, color: selected ? Colors.white : _C.sub2)),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color, required this.bg});
  final String label;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

/// 재고 탭 '재고 목록'에서 쓰는 현재 재고 카드 (대시보드의 현재 재고 카드와 같은 모양)
/// [extra]: 카드 아래에 붙일 내용 (정보 입력 필요 등)
class StockItemCard extends StatelessWidget {
  const StockItemCard({super.key, required this.item, this.extra});
  final StockItem item;
  final Widget? extra;

  @override
  Widget build(BuildContext context) => _StockCard(
        item: item,
        status: _InventoryDashboardPageState._status(item),
        fmt: _InventoryDashboardPageState._num,
        extra: extra,
      );
}

class _StockCard extends StatelessWidget {
  const _StockCard({required this.item, required this.status, required this.fmt, this.extra});
  final StockItem item;
  final StockStatus status;
  final String Function(double) fmt;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final (label, barColor, tagColor, tagBg, qtyColor) = switch (status) {
      StockStatus.low => ('부족', _C.red, _C.redText, _C.redSoft, _C.redText),
      StockStatus.warn => ('주의', _C.orange, _C.orangeDeep, _C.orangeSoft, _C.text),
      StockStatus.ok => ('충분', _C.blue, _C.blueDeep, _C.blueSoft, _C.text),
    };
    final d = item.inDate;
    final inDate = '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: _C.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(
                        child: Text(item.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _C.text)),
                      ),
                      const SizedBox(width: 6),
                      _Tag(label: item.category, color: _C.sub2, bg: _C.chip),
                    ]),
                    const SizedBox(height: 2),
                    Text('${item.unit} · 입고 $inDate', style: const TextStyle(fontSize: 12, color: _C.sub)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${fmt(item.current)}${item.unitLabel}',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: qtyColor)),
                  Text('입고 ${fmt(item.base)}${item.unitLabel}', style: const TextStyle(fontSize: 12, color: _C.sub)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: item.percent / 100,
              minHeight: 10,
              backgroundColor: _C.track,
              valueColor: AlwaysStoppedAnimation(barColor),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: tagBg, borderRadius: BorderRadius.circular(6)),
              child: Text('$label · 남은 ${item.percent}%',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tagColor)),
            ),
            const Spacer(),
            Text('빠진 양 ${fmt(item.used)}${item.unitLabel}', style: const TextStyle(fontSize: 12, color: _C.sub)),
          ]),
          if (extra != null) ...[const SizedBox(height: 8), extra!],
        ],
      ),
    );
  }
}
