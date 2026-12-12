// 시연 데이터: 11월 2일부터 어제까지 운영 기록 (12/13 시연 2부 '11월 2일부터 쓴 가게')
import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/models/demo_records.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('시연 기록은 11월 2일부터 어제까지, 중간에 재고가 음수로 내려가는 날이 없음', () {
    final s = AppState()
      ..setMarketRows([])
      ..loadDemo();
    final now = DateTime.now();
    final oldest = s.history.map((h) => h.time).reduce((a, b) => a.isBefore(b) ? a : b);
    final newest = s.history.map((h) => h.time).reduce((a, b) => a.isAfter(b) ? a : b);
    expect(DateTime(oldest.year, oldest.month, oldest.day), DateTime(2026, 11, 2));
    expect(newest.isBefore(DateTime(now.year, now.month, now.day)), isTrue); // 오늘 기록은 없음 (시연 중에 생김)
    final negative = [for (final h in s.history) if (h.after < 0) '${h.itemId} ${h.time} ${h.after}'];
    expect(negative, isEmpty);
    // 입고는 사흘 중 이틀 (한빛 3·6·9…일 전, 다온 2·5·8…일 전)
    final days = demoRecordDaysAt(now);
    expect(s.intakes.length, [for (var d = 1; d <= days; d++) if (d % 3 != 1) d].length);
    expect(s.dailySummary, isEmpty); // 11월 2일 전 금액 요약 없음
  });

  test('시연 처음: 부족 품목 없음, 오늘 입고 예정 없음 (12/12 밤: 입고는 1부에서), 평소 발주량 채워짐', () {
    final s = AppState()
      ..setMarketRows([])
      ..loadDemo();
    expect(s.lowItems, isEmpty);
    expect(s.runOutWarnings, isEmpty);
    expect(s.todayDeliveries, isEmpty);
    expect(s.expectedDeliveries, isEmpty);
    expect(s.usualOrderQty(s.itemById('basil')!), 100);
  });
}
