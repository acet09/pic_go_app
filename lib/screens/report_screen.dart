import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'cost_screen.dart' show CostBody;
import 'inventory/inventory_dashboard_page.dart' show DashSegmented, FlowType, InOutRow, StockHistory;
import 'inventory/inventory_dashboard_screen.dart';

/// 통계 기록: 탭 3개로 나눠 본다
/// - 재고 흐름: 요약 · 당일/주간/월간 그래프 (팀원 대시보드 InventoryDashboardScreen, 12/13 입·출고 기록은 판매·입고로)
/// - 판매·입고: 당일/주간/월간 + 입고 요약 · 거래처별 입고 내역 · POS 판매 · 입·출고 기록(검색) · 입고 검수 결과
/// - 가격·시세: 단가가 바뀐 품목 · 메뉴별 원가·마진율 · 공공 도매 시세 (CostBody)
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, this.initialTab = tabFlow});

  static const tabFlow = 0;
  static const tabSales = 1;
  static const tabPrice = 2;
  static const tabLabels = ['재고 흐름', '판매·입고', '가격·시세'];

  /// 처음에 열 탭 (홈 '오늘 판매' → 판매·입고, '메뉴 원가' → 가격·시세)
  final int initialTab;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  late int _tab = widget.initialTab.clamp(0, ReportScreen.tabLabels.length - 1);

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.pageBg,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                BackLink('돌아가기', onTap: () => Navigator.pop(context)),
                const ScreenTitle('통계 기록'),
                const SizedBox(height: 12),
                _ReportTabs(index: _tab, onChanged: (i) => setState(() => _tab = i)),
              ]),
            ),
            // 탭을 옮겨도 그래프의 주간/월간 선택 등이 남도록 세 탭을 모두 살려 둠
            Expanded(
              child: IndexedStack(index: _tab, children: const [
                InventoryDashboardScreen(title: '재고 흐름', showBack: false, showHistory: false),
                ScreenScroll(children: [_SalesIntakeTab()]),
                ScreenScroll(children: [CostBody()]),
              ]),
            ),
          ]),
        ),
      );
}

/// 탭 선택 줄: [재고 흐름][판매·입고][가격·시세]
class _ReportTabs extends StatelessWidget {
  const _ReportTabs({required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          for (final (i, label) in ReportScreen.tabLabels.indexed)
            Expanded(
              child: Material(
                color: i == index ? AppColors.blue : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onChanged(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: i == index ? Colors.white : AppColors.muted),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

enum _Span { day, week, month }

/// '판매·입고' 탭 (12/13 개편): 맨 위 당일/주간/월간 + ‹ › 로 기간을 고르면
/// 입고 요약 · 거래처별 입고 내역 · POS 판매 · 입·출고 기록(검색, 재고 흐름 탭에서 옮겨 옴)이 그 기간 것으로.
/// 입고 검수 결과는 지금처럼 마지막 명세표
class _SalesIntakeTab extends StatefulWidget {
  const _SalesIntakeTab();

  @override
  State<_SalesIntakeTab> createState() => _SalesIntakeTabState();
}

class _SalesIntakeTabState extends State<_SalesIntakeTab> {
  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  static const _histVisible = 6; // 입·출고 기록: 6줄 높이 칸 (넘으면 칸 안에서 밀기)

  late final DateTime _today;
  _Span _span = _Span.day; // 재고 흐름처럼 당일이 처음 (시연 중 POS 주문이 바로 보이게)
  late DateTime _day; // 당일: 고른 날
  late DateTime _weekStart; // 주간: 고른 주의 월요일
  late DateTime _month; // 월간: 고른 달 (1일)
  FlowType? _filter; // 입·출고 기록: null = 전체
  String _query = ''; // 입·출고 기록 검색어 (있으면 기간과 상관없이 전체 기록에서)
  final _search = TextEditingController();
  final _histScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _today = DateTime(n.year, n.month, n.day);
    _day = _today;
    _weekStart = _addDays(_today, 1 - _today.weekday);
    _month = DateTime(_today.year, _today.month);
  }

  @override
  void dispose() {
    _search.dispose();
    _histScroll.dispose();
    super.dispose();
  }

  static DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

  /// 고른 기간 (시작일, 끝날) — 당일: 그날 / 주간: 월~일 / 월간: 1일~말일
  (DateTime, DateTime) get _range => switch (_span) {
        _Span.day => (_day, _day),
        _Span.week => (_weekStart, _addDays(_weekStart, 6)),
        _Span.month => (_month, DateTime(_month.year, _month.month + 1, 0)),
      };

  bool _inRange(DateTime t) {
    final (a, b) = _range;
    final d = DateTime(t.year, t.month, t.day);
    return !d.isBefore(a) && !d.isAfter(b);
  }

  String get _spanWord => switch (_span) { _Span.day => '이날', _Span.week => '이 주', _Span.month => '이 달' };

  /// 기간·필터·검색어를 바꾸면 입·출고 기록은 맨 위부터
  void _change(VoidCallback f) => setState(() {
        f();
        if (_histScroll.hasClients) _histScroll.jumpTo(0);
      });

  void _move(int dir) => _change(() {
        switch (_span) {
          case _Span.day:
            _day = _addDays(_day, dir);
          case _Span.week:
            _weekStart = _addDays(_weekStart, 7 * dir);
          case _Span.month:
            _month = DateTime(_month.year, _month.month + dir);
        }
      });

  /// 기록이 있는 첫날 (그 전으로는 ‹ 로 못 감)
  DateTime _firstDay(AppState s) {
    var first = _today;
    for (final t in [for (final h in s.history) h.time, for (final x in s.intakes) x.time]) {
      final d = DateTime(t.year, t.month, t.day);
      if (d.isBefore(first)) first = d;
    }
    return first;
  }

  Widget _periodCard(AppState s) {
    final (from, to) = _range;
    String md(DateTime d) => '${d.month}월 ${d.day}일';
    final label = switch (_span) {
      _Span.day => '${md(_day)} (${_weekdays[_day.weekday - 1]})${_day == _today ? ' · 오늘' : ''}',
      _Span.week => from.month == to.month ? '${md(from)} ~ ${to.day}일' : '${md(from)} ~ ${md(to)}',
      _Span.month => '${_month.year}년 ${_month.month}월',
    };
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DashSegmented<_Span>(
          value: _span,
          options: const {_Span.day: '당일', _Span.week: '주간', _Span.month: '월간'},
          onChanged: (v) => _change(() => _span = v),
        ),
        const SizedBox(height: 4),
        Row(children: [
          IconButton(
            key: const ValueKey('sales-period-prev'),
            tooltip: '이전',
            onPressed: from.isAfter(_firstDay(s)) ? () => _move(-1) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Text(label,
                key: const ValueKey('sales-period-label'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink)),
          ),
          IconButton(
            key: const ValueKey('sales-period-next'),
            tooltip: '다음',
            onPressed: to.isBefore(_today) ? () => _move(1) : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.receipt;
    // 마지막으로 검수한 명세표의 품목들 (품목 수는 명세표마다 다름)
    // 명세서로 한 번에 입고한 줄은 재고 단위(g)로 들고 있어서 "10kg / 9kg"처럼 (12/12)
    final rows = [
      for (final l in r.activeLines)
        (
          s.itemById(l.itemId ?? '')?.name ?? l.name,
          l.expected,
          l.actual,
          l.stockMode ? '${AppState.lineQtyText(l, l.expected)} / ${AppState.lineQtyText(l, l.actual)}' : '${l.expected} / ${l.actual}${l.unitText}',
        ),
    ];
    // 고른 기간의 입고 기록 (앱을 껐다 켜도 유지)
    final intakes = s.intakes.where((x) => _inRange(x.time)).toList();
    final mismatchIntakes = intakes.where((x) => x.mismatchCount > 0).length;
    final timed = intakes.where((x) => x.seconds > 0).toList();
    final avgSec = timed.isEmpty ? 0 : timed.fold<int>(0, (a, x) => a + x.seconds) ~/ timed.length;
    // 거래처별: (입고 건수, 불일치 건수, 불일치 내용, 덤 받은 품목)
    final bySupplier = <String, (int, int, List<String>, List<String>)>{};
    for (final x in intakes) {
      final key = x.supplier.isEmpty ? '거래처 없음' : x.supplier;
      final cur = bySupplier[key] ?? (0, 0, <String>[], <String>[]);
      bySupplier[key] = (cur.$1 + 1, cur.$2 + (x.mismatchCount > 0 ? 1 : 0), [...cur.$3, ...x.shortages], [...cur.$4, ...x.freeItems]);
    }
    final supplierRows = bySupplier.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    // POS 판매: 고른 기간 (메뉴, 홀, 배달)
    final (from, to) = _range;
    final pos = s.posSalesBetween(from, to);
    final sales = [...pos.rows]..sort((a, b) => (b.$2 + b.$3).compareTo(a.$2 + a.$3));

    // 거래처별로 이 기간에 들어온 품목 (재고이력의 '입고 승인 · 거래처 (번호)' 기록)
    String receivedItems(String supplier) {
      if (supplier == '거래처 없음') return '';
      final sum = <String, double>{};
      for (final h in s.history) {
        if (h.kind == '입고' && h.delta > 0 && h.reason.contains('· $supplier (') && _inRange(h.time)) {
          sum[h.itemId] = (sum[h.itemId] ?? 0) + h.delta;
        }
      }
      final names = [for (final e in sum.entries) '${s.itemById(e.key)?.name ?? e.key} +${fmt(e.value)}${s.itemById(e.key)?.unit ?? ''}'];
      return names.length <= 6 ? names.join(', ') : '${names.take(6).join(', ')} 외 ${names.length - 6}개';
    }

    // 입·출고 기록: 검색어가 없으면 고른 기간, 있으면 전체 기록에서 찾음 (최신순)
    final hist = [
      for (final h in s.history)
        if (h.delta != 0 && (_filter == null || (h.delta > 0) == (_filter == FlowType.inbound)))
          if (s.itemById(h.itemId) case final x?)
            if (_query.isEmpty
                ? _inRange(h.time)
                : historyMatches(_query, date: h.time, name: x.name, note: h.reason, kind: h.kind, inbound: h.delta > 0))
              StockHistory(
                date: h.time,
                type: h.delta > 0 ? FlowType.inbound : FlowType.outbound,
                name: x.name,
                amount: h.delta.abs(),
                left: h.after,
                unitLabel: x.unit,
                note: h.reason,
              ),
    ];
    final spanTrail = Text(_spanWord, style: const TextStyle(fontSize: 12, color: AppColors.muted));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _periodCard(s),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: StatBox(label: '입고 승인', value: StatValue('${intakes.length}', '건'))),
        const SizedBox(width: 9),
        Expanded(child: StatBox(label: '입고 불일치', value: StatValue('$mismatchIntakes', '건'))),
        const SizedBox(width: 9),
        Expanded(child: StatBox(label: 'POS 주문', value: StatValue('${pos.orders}', '건'))),
      ]),

      // 거래처별 입고 내역: 무엇이 들어왔는지 + 불일치 (고른 기간)
      SectionTitle('거래처별 입고 내역', trailing: spanTrail),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (supplierRows.isEmpty)
            const SubText('이 기간에는 입고 기록이 없어요.')
          else
            for (final (i, e) in supplierRows.indexed) ...[
              if (i > 0) const HLine(),
              Row(children: [
                Expanded(child: Text(e.key, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                Text('입고 ${e.value.$1}건 · 불일치 ${e.value.$2}건',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: e.value.$2 > 0 ? AppColors.red : AppColors.teal)),
              ]),
              if (receivedItems(e.key).isNotEmpty) SubText('들어온 품목: ${receivedItems(e.key)}'),
              if (e.value.$3.isNotEmpty) SubText('불일치: ${e.value.$3.take(3).join(', ')}'),
              if (e.value.$4.isNotEmpty) SubText('덤·서비스 ${e.value.$4.length}회: ${e.value.$4.take(3).join(', ')}'),
            ],
          if (timed.isNotEmpty) ...[
            const HLine(),
            SubText('입고 1건 평균 처리 시간: ${avgSec ~/ 60}분 ${avgSec % 60}초 (${timed.length}건 기준)'),
          ],
        ]),
      ),

      // POS 판매 (실시간 차감된 주문 기준, 고른 기간)
      SectionTitle('POS 판매 · $_spanWord'),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: sales.isEmpty
            ? const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: SubText('이 기간에는 POS 주문 기록이 없어요.'))
            : Column(children: [
                for (final (i, (name, hall, del)) in sales.indexed)
                  TxRow(
                    showDivider: i < sales.length - 1,
                    left: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    right: Text('${hall + del}개 (홀 $hall · 배달 $del)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
              ]),
      ),

      // 입·출고 기록 (12/13: 재고 흐름 탭에서 옮겨 옴 + 검색)
      SectionTitle('입·출고 기록',
          trailing: Text('${_query.isEmpty ? _spanWord : '검색'} ${fmt(hist.length)}건', style: const TextStyle(fontSize: 12, color: AppColors.muted))),
      _historyCard(hist),

      // 입고 검수 결과
      const SectionTitle('입고 검수 결과 (마지막 명세표)'),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [_Key('명세표', Color(0xFF9AA9BD)), SizedBox(width: 14), _Key('실물 확인', Color(0xFF3972E9))]),
          if (!s.receiptApproved)
            const Padding(padding: EdgeInsets.only(top: 14), child: SubText('기록 없음'))
          else
            for (final (name, exp, act, label) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  SizedBox(width: 52, child: Text(name, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
                  Expanded(
                    child: Column(children: [
                      _Track(ratio: _ratio(exp, exp, act), color: const Color(0xFF9AA9BD)),
                      const SizedBox(height: 5),
                      _Track(ratio: _ratio(act, exp, act), color: const Color(0xFF3972E9)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF8492A6))),
                ]),
              ),
        ]),
      ),

      ]);
  }

  /// 입·출고 기록 칸: 검색 · 전체/입고/출고 · 표 (6줄 넘으면 6줄 높이 칸 안에서 밀기)
  Widget _historyCard(List<StockHistory> rows) {
    final boxed = rows.length > _histVisible;
    const head = TextStyle(fontSize: 12, color: AppColors.muted);
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          key: const ValueKey('history-search'),
          controller: _search,
          onChanged: (v) => _change(() => _query = v.trim()),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '품목·거래처·메뉴·날짜 (예: 토마토, 12/12)',
            hintStyle: const TextStyle(fontSize: 13),
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: '검색어 지우기',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => _change(() {
                      _search.clear();
                      _query = '';
                    }),
                  ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            enabledBorder:
                OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFD1D5DB))),
          ),
        ),
        if (_query.isNotEmpty)
          const Padding(padding: EdgeInsets.only(top: 6, left: 2), child: SubText('검색어가 있으면 기간과 상관없이 전체 기록에서 찾아요.')),
        const SizedBox(height: 10),
        DashSegmented<FlowType?>(
          value: _filter,
          options: const {null: '전체', FlowType.inbound: '입고', FlowType.outbound: '출고'},
          onChanged: (v) => _change(() => _filter = v),
        ),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: SubText(_query.isEmpty ? '이 기간에는 입·출고 기록이 없어요.' : '찾는 기록이 없어요.'),
          )
        else ...[
          Padding(
            padding: EdgeInsets.only(left: 4, right: boxed ? 14 : 4), // 칸 안 줄은 오른쪽에 스크롤 막대 자리 10
            child: const Row(children: [
              SizedBox(width: 52, child: Text('날짜', style: head)),
              Expanded(child: Text('품목', style: head)),
              SizedBox(width: 76, child: Text('수량', textAlign: TextAlign.right, style: head)),
              SizedBox(width: 64, child: Text('잔량', textAlign: TextAlign.right, style: head)),
            ]),
          ),
          const SizedBox(height: 4),
          if (boxed)
            // 보이지 않는 첫 6줄로 높이를 정하고, 그 위에 스크롤 목록 (줄 높이가 달라도 딱 6줄)
            Stack(children: [
              IgnorePointer(
                child: ExcludeSemantics(
                  child: Opacity(
                    opacity: 0,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Column(children: [for (final h in rows.take(_histVisible)) InOutRow(h)]),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Scrollbar(
                  controller: _histScroll,
                  thumbVisibility: true,
                  child: ListView.builder(
                    key: const ValueKey('sales-history-list'),
                    controller: _histScroll,
                    padding: const EdgeInsets.only(right: 10),
                    itemCount: rows.length,
                    itemBuilder: (_, i) => InOutRow(rows[i]),
                  ),
                ),
              ),
            ])
          else
            for (final h in rows) InOutRow(h),
        ],
      ]),
    );
  }

  static double _ratio(int v, int a, int b) {
    final m = [a, b, 1].reduce((x, y) => x > y ? x : y);
    return v <= 0 ? 0 : v / m;
  }
}

/// 12/13: 입·출고 기록 검색. 날짜(12/12 · 12-12 · 12.12 · 12월 12일 · 12월 · 2026-12-12)와
/// 낱말(품목 · 거래처 · 메뉴 · 주문번호 · 입고/출고 · 판매/폐기 같은 종류 · 사유). 낱말이 여럿이면 모두 들어 있어야 함 (띄어쓰기·대소문자 무시)
@visibleForTesting
bool historyMatches(String query,
    {required DateTime date, required String name, String note = '', String kind = '', required bool inbound}) {
  var q = query.trim();
  if (q.isEmpty) return true;
  final dates = <(int?, int, int?)>[]; // (년, 월, 일)
  q = q.replaceAllMapped(RegExp(r'(\d{4})\s*[./-]\s*(\d{1,2})\s*[./-]\s*(\d{1,2})'), (m) {
    dates.add((int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)));
    return ' ';
  });
  q = q.replaceAllMapped(RegExp(r'(\d{1,2})\s*월\s*(?:(\d{1,2})\s*일?)?'), (m) {
    dates.add((null, int.parse(m[1]!), m[2] == null ? null : int.parse(m[2]!)));
    return ' ';
  });
  q = q.replaceAllMapped(RegExp(r'(?<![\d#])(\d{1,2})\s*[./-]\s*(\d{1,2})(?!\d)'), (m) {
    dates.add((null, int.parse(m[1]!), int.parse(m[2]!)));
    return ' ';
  });
  for (final (y, mo, d) in dates) {
    if ((y != null && date.year != y) || date.month != mo || (d != null && date.day != d)) return false;
  }
  String norm(String v) => v.replaceAll(RegExp(r'\s+'), '').toLowerCase();
  final hay = norm('$name $note $kind ${inbound ? '입고' : '출고'}');
  for (final w in q.split(RegExp(r'\s+'))) {
    if (w.isNotEmpty && !hay.contains(norm(w))) return false;
  }
  return true;
}

class _Key extends StatelessWidget {
  const _Key(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF728096))),
      ]);
}

class _Track extends StatelessWidget {
  const _Track({required this.ratio, required this.color});
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(
          value: ratio.clamp(0.0, 1.0),
          minHeight: 8,
          backgroundColor: const Color(0xFFEDF2F9),
          valueColor: AlwaysStoppedAnimation(color),
        ),
      );
}
