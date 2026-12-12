import 'business.dart';
import 'item.dart';

/// 시연 데이터의 지난 운영 기록 (최신순). '이미 앱을 쓰고 있는 가게'처럼 보이게 함
class DemoRecords {
  DemoRecords(this.history, this.intakes, [this.orderQtyLog = const {}]);
  final List<HistoryEntry> history;
  final List<IntakeRecord> intakes;

  /// 품목별 지난 발주(입고) 수량 (오래된 것 → 최근, 최근 10번) — 발주 화면 '평소 발주량'용
  final Map<String, List<double>> orderQtyLog;
}

/// 시연 매장이 앱을 쓰기 시작한 날 (12/13: '최근 한 달' 대신 '11월 2일부터 쓴 가게'로 고정)
final demoStartDate = DateTime(2026, 11, 2);

/// 시연 기록 기간(일): [demoStartDate]부터 [today] 전날까지 (최소 10일 — 최근 9일 입고량을 정해 둬서)
int demoRecordDaysAt(DateTime today) {
  final days = (DateTime(today.year, today.month, today.day).difference(demoStartDate).inHours / 24).round();
  return days < 10 ? 10 : days;
}

/// [demoStartDate](11월 2일)부터 어제까지의 POS 판매 · 입고 · 폐기 기록을 만든다.
/// 판매는 하루에 홀·배달 묶음 주문 2건으로 남김 (사유 'POS 주문 #MMDD홀 (홀) · 메뉴 n · …' — 앱의 POS 주문 기록과 같은 형식)
///
/// - 기록은 11월 2일부터 어제까지. 마지막 날은 [now](기본: 지금) 기준이라 언제 불러와도 어제까지 채워진다.
/// - [items]의 현재 재고가 마지막 기록의 '변동 후 재고'가 되도록 거꾸로 맞춘다.
/// - 입고는 3일마다: A 한빛식자재 3·6·9…일 전, B 다온축산 2·5·8…일 전.
///   최근 9일은 정해 둔 양(_deliveryQty), 그보다 앞은 다음 입고 전까지 쓴 양만큼 (재고가 음수로 안 가게)
/// - [items]의 최근입고일(lastReceived)도 마지막 입고 날짜로 바꾼다.
/// - 최근 9일 입고한 양은 품목별 '지난 발주 수량'(orderQtyLog)으로도 돌려줌
DemoRecords buildDemoRecords({
  required List<Item> items,
  required List<SaleMenu> menus,
  required List<Supplier> suppliers,
  required Map<String, String> supplierOfItem, // 품목ID → 거래처ID
  String deliveryPackItemId = '',
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  DateTime at(int daysAgo, int h, int m) => DateTime(today.year, today.month, today.day - daysAgo, h, m);
  String ymd(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
  String mmdd(DateTime d) => '${_two(d.month)}${_two(d.day)}';
  Item? item(String id) {
    for (final x in items) {
      if (x.id == id) return x;
    }
    return null;
  }

  // 메뉴별 하루 판매 (홀, 배달) — 10일 전 → 1일 전 순서. 더 앞의 날은 이 10일을 되풀이
  const sales = <String, List<(int, int)>>{
    '토마토 샐러드': [(5, 2), (6, 1), (4, 2), (7, 3), (5, 1), (6, 2), (8, 3), (5, 2), (6, 1), (7, 2)],
    '크림파스타': [(7, 3), (8, 2), (6, 3), (9, 4), (7, 2), (8, 3), (10, 4), (7, 3), (8, 2), (9, 3)],
    '포크커틀렛': [(8, 4), (9, 3), (7, 4), (10, 5), (9, 3), (8, 4), (12, 6), (9, 4), (10, 3), (11, 5)],
  };
  int saleIndex(int daysAgo) => ((10 - daysAgo) % 10 + 10) % 10;

  /// [daysAgo]일 전 홀(또는 배달) 묶음: 품목별 사용량 · 메뉴 글자 · 그릇 수
  (Map<String, double>, List<String>, int) batch(int daysAgo, bool hallBatch) {
    final used = <String, double>{};
    final parts = <String>[];
    var count = 0;
    for (final m in menus) {
      final day = sales[m.name];
      if (day == null) continue;
      final n = hallBatch ? day[saleIndex(daysAgo)].$1 : day[saleIndex(daysAgo)].$2;
      if (n <= 0) continue;
      count += n;
      parts.add('${m.name} $n');
      for (final r in m.recipe) {
        used[r.itemId] = (used[r.itemId] ?? 0) + r.qty * n;
      }
    }
    if (!hallBatch && count > 0 && deliveryPackItemId.isNotEmpty && item(deliveryPackItemId) != null) {
      used[deliveryPackItemId] = (used[deliveryPackItemId] ?? 0) + count;
    }
    return (used, parts, count);
  }

  /// [daysAgo]일 전 하루 사용량 (홀 + 배달)
  Map<String, double> usedOn(int daysAgo) {
    final out = <String, double>{};
    for (final hall in const [true, false]) {
      for (final e in batch(daysAgo, hall).$1.entries) {
        out[e.key] = (out[e.key] ?? 0) + e.value;
      }
    }
    return out;
  }

  // 오래된 입고(10일보다 앞)의 양: 다음 입고 전까지(3일) 쓴 양을 반올림 — 반올림 오차는 다음 입고로 넘김
  final carry = <String, double>{};
  double olderDeliveryQty(Item x, int daysAgo) {
    var need = carry[x.id] ?? 0;
    for (var d = daysAgo; d > daysAgo - 3; d--) {
      need += usedOn(d)[x.id] ?? 0;
    }
    final step = x.unit == '개' ? 1.0 : (need >= 1000 ? 100.0 : 10.0);
    final q = (need / step).round() * step;
    carry[x.id] = need - q;
    return q < 0 ? 0 : q;
  }

  final orderLog = <String, List<double>>{};

  // ---- 1) 일어난 순서대로 사건 만들기 (변동 후 재고는 나중에 채움) ----
  final events = <_Ev>[];
  final intakesOut = <IntakeRecord>[];

  final days = demoRecordDaysAt(today);
  for (var i = 0; i < days; i++) {
    final daysAgo = days - i;
    // 입고 (오전): 한빛 3일마다(3·6·9…), 다온 3일마다(2·5·8…)
    for (final (supId, rest, hh) in [('supA', 0, 10), ('supB', 2, 11)]) {
      if (daysAgo % 3 != rest) continue;
      final when = at(daysAgo, hh, 20);
      final sup = suppliers.where((s) => s.id == supId).map((s) => s.name).firstOrNull ?? supId;
      final no = supId == 'supA' ? '2026-${mmdd(when)}-05' : 'DO-${mmdd(when)}-05';
      final lines = <String>[];
      for (final x in items) {
        if (supplierOfItem[x.id] != supId) continue;
        final q = daysAgo <= 9 ? _deliveryQty(x.id, daysAgo) : olderDeliveryQty(x, daysAgo);
        if (q <= 0) continue;
        events.add(_Ev(x.id, q, '입고 승인 · $sup ($no)', '입고', when));
        lines.add(x.id);
        x.lastReceived = ymd(when);
        if (daysAgo <= 9) (orderLog[x.id] ??= []).add(q); // 평소 발주량은 최근 정해 둔 입고량으로 (자동 계산한 예전 양은 들쭉날쭉)
      }
      if (lines.isEmpty) continue;
      // 5일 전 다온축산 입고: 생크림 1팩 미입고 (거래처별 불일치 통계용)
      final short = supId == 'supB' && daysAgo == 5;
      if (short) {
        final cream = events.lastWhere((e) => e.itemId == 'cream' && e.time == when);
        cream.delta -= 1000;
        events.add(_Ev('cream', 0, '미입고 1팩 · $sup ($no)', '미입고', when));
      }
      intakesOut.add(IntakeRecord(
        invoiceNo: no,
        supplier: sup,
        date: ymd(when),
        lineCount: lines.length,
        mismatchCount: short ? 1 : 0,
        shortages: short ? ['생크림 1팩 부족'] : const [],
        seconds: 75 + (daysAgo * 13) % 60,
        time: when.add(const Duration(minutes: 2)),
      ));
    }

    // POS 판매 (밤): 홀 묶음 · 배달 묶음 (재료마다 재고이력 1줄)
    for (final hallBatch in const [true, false]) {
      final when = at(daysAgo, 21, hallBatch ? 30 : 40);
      final (used, parts, _) = batch(daysAgo, hallBatch);
      final ch = hallBatch ? '홀' : '배달';
      final reason = 'POS 주문 #${mmdd(when)}$ch ($ch) · ${parts.join(' · ')}';
      for (final e in used.entries) {
        events.add(_Ev(e.key, -_round(e.value), reason, '판매', when));
      }
    }

    // 폐기·추가 소모 (재고 분석 '빠진 재고'용)
    if (daysAgo == 4) events.add(_Ev('basil', -10, '폐기 · 변질·상함', '폐기', at(daysAgo, 15, 10)));
    if (daysAgo == 2) events.add(_Ev('egg', -1, '추가 소모 · 조리 실수', '추가소모', at(daysAgo, 13, 5)));
  }

  // ---- 2) 현재 재고에서 거꾸로 '변동 후 재고' 채우기 ----
  events.sort((a, b) => a.time.compareTo(b.time));
  final running = {for (final x in items) x.id: x.qty};
  for (final e in events.reversed) {
    final cur = running[e.itemId];
    if (cur == null) continue;
    e.after = cur;
    running[e.itemId] = _round(cur - e.delta);
  }

  final history = [
    for (final e in events.where((x) => running.containsKey(x.itemId)))
      HistoryEntry(itemId: e.itemId, delta: e.delta, after: e.after, reason: e.reason, time: e.time, kind: e.kind),
  ];
  final intakes = intakesOut..sort((a, b) => b.time.compareTo(a.time));
  return DemoRecords(history.reversed.toList(), intakes, {
    for (final e in orderLog.entries) e.key: e.value.length > 10 ? e.value.sublist(e.value.length - 10) : e.value,
  });
}

/// [daysAgo]일 전 입고에서 받는 양 (품목 기본단위, 없으면 0)
/// 재고가 중간에 0 아래로 내려가지 않고 지금 재고로 끝나도록 맞춘 값
/// A 한빛식자재: 9·6·3일 전 / B 다온축산: 8·5·2일 전 (5일 전 생크림은 6팩 주문 중 1팩 미입고)
double _deliveryQty(String id, int daysAgo) {
  const plan = <String, Map<int, double>>{
    'tomato': {9: 50, 6: 50, 3: 50},
    'onion': {9: 15000},
    'basil': {9: 100, 6: 100},
    'garlic': {9: 1000, 6: 1000},
    'cabbage': {9: 4000, 6: 3000},
    'lemon': {3: 1000},
    'olive': {9: 1000, 6: 1000, 3: 2000},
    'pasta': {9: 4000, 6: 4000, 3: 4000},
    'flour': {9: 2000, 6: 1000},
    'crumbs': {9: 2000, 6: 2000},
    'cutsauce': {9: 2000, 6: 2000, 3: 2000},
    'pork': {8: 6000, 5: 6000, 2: 6000},
    'bacon': {8: 1000, 5: 1000, 2: 1000},
    'egg': {5: 30, 2: 30},
    'butter': {8: 900, 5: 900},
    'parmesan': {8: 1135},
    'cream': {8: 5000, 5: 6000, 2: 3000},
    'milk': {8: 4000, 5: 4000, 2: 4000},
  };
  return plan[id]?[daysAgo] ?? 0;
}

class _Ev {
  _Ev(this.itemId, this.delta, this.reason, this.kind, this.time);
  final String itemId;
  double delta;
  final String reason;
  final String kind;
  final DateTime time;
  double after = 0;
}

double _round(double v) => (v * 10000).round() / 10000;
String _two(int v) => v.toString().padLeft(2, '0');

/// 재고 대시보드 그래프용 '지난 운영 금액' 요약 (만원): 'yyyymmdd' → [입고, 판매 사용, 폐기, 파손·추가소모]
///
/// 자세한 기록(최근 10일, [buildDemoRecords])보다 앞선 날, 올해 1월 1일부터 만든다.
/// (12/13: 시연 매장은 11월 2일부터 쓴 가게라 [AppState.loadDemo]에서는 안 씀 — 1월부터 그래프가 차면 이야기가 어긋남)
/// 재고이력을 1년치 쌓으면 문서가 수천 개라 하루 금액만 회원 문서 하나에 저장한다.
/// - 기준값: 최근 10일 기록 × 품목 매입 단가의 하루 평균
/// - 요일(금·토 많음, 월 적음) · 달(연말·가을 많음, 1~2월 적음) · 날마다 ±12% 흔들림 (날짜로 고정된 값이라 다시 불러와도 같음)
/// - 입고는 3일마다 A·B 거래처가 번갈아(사흘 중 이틀), 폐기·파손은 가끔
Map<String, List<double>> buildDemoDailySummary({
  required List<HistoryEntry> recent,
  required Map<String, double> unitCost, // 품목ID → 기본단위 1당 원
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final firstDetail = DateTime(today.year, today.month, today.day - 10); // 자세한 기록이 시작되는 날
  // 최근 기록의 하루 평균 (만원)
  var sales = 0.0, inbound = 0.0;
  for (final h in recent) {
    final won = h.delta.abs() * (unitCost[h.itemId] ?? 0) / 10000;
    if (h.kind == '판매') sales += won;
    if (h.kind == '입고' && h.delta > 0) inbound += won;
  }
  final daySales = sales > 0 ? sales / 10 : 25.0;
  final dayIn = inbound > 0 ? inbound / 10 : daySales * 1.05;

  const weekday = [0.82, 0.9, 0.95, 1.0, 1.25, 1.35, 1.1]; // 월~일
  const month = [0.78, 0.82, 0.9, 0.95, 1.02, 1.0, 0.94, 0.9, 1.0, 1.06, 1.1, 1.22]; // 1~12월
  double r2(double v) => (v * 100).round() / 100;
  final out = <String, List<double>>{};
  for (var d = DateTime(today.year, 1, 1); d.isBefore(firstDetail); d = DateTime(d.year, d.month, d.day + 1)) {
    final key = d.year * 10000 + d.month * 100 + d.day;
    final rnd = _DemoRandom(key);
    final m = month[d.month - 1];
    final s = daySales * weekday[d.weekday - 1] * m * (0.88 + rnd.next() * 0.24);
    // 입고: 사흘 중 하루는 A(채소·공산품), 하루는 B(육류·유제품), 하루는 없음
    final slot = d.difference(DateTime(today.year, 1, 1)).inDays % 3;
    final inb = switch (slot) {
      0 => dayIn * 1.7 * m * (0.85 + rnd.next() * 0.3),
      1 => dayIn * 1.3 * m * (0.85 + rnd.next() * 0.3),
      _ => 0.0,
    };
    final waste = rnd.next() < 0.35 ? s * (0.05 + rnd.next() * 0.06) : 0.0;
    final broken = rnd.next() < 0.22 ? s * (0.02 + rnd.next() * 0.04) : 0.0;
    out['$key'] = [r2(inb), r2(s), r2(waste), r2(broken)];
  }
  return out;
}

/// 날짜로 정해지는 간단한 난수 (같은 날짜 → 같은 값)
class _DemoRandom {
  _DemoRandom(int seed) : _x = (seed * 2654435761) & 0x7fffffff;
  int _x;
  double next() {
    _x = (_x * 1103515245 + 12345) & 0x7fffffff;
    return _x / 0x7fffffff;
  }
}
