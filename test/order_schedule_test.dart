// 거래처 발주 일정 = 요일 + 시간 (12/12)
// 정기 발주 화면(요일 · 시간 바퀴 · 품목)은 order_plan_test.dart
// 거래처 관리 목록에 "발주 매주 …", 알림은 거래처가 정한 요일·시간에
// 실행: flutter test test/order_schedule_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:app_picgo/models/business.dart';
import 'package:app_picgo/screens/settings_screen.dart';
import 'package:app_picgo/services/notify_service.dart';
import 'package:app_picgo/state/app_state.dart';

AppState emptyState() => AppState()..setMarketRows([]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('발주 시간 글자', () {
    test('오전/오후 12시간제', () {
      expect(AppState.orderTimeText(540), '오전 9:00');
      expect(AppState.orderTimeText(0), '오전 12:00');
      expect(AppState.orderTimeText(720), '오후 12:00');
      expect(AppState.orderTimeText(810), '오후 1:30');
      expect(AppState.orderTimeText(1430), '오후 11:50');
    });

    test('일정 한 줄: 요일은 월~일 순서, 요일이 없으면 빈 글자', () {
      expect(AppState.orderScheduleText([4, 1], 540), '매주 월·목 오전 9:00');
      expect(AppState.orderScheduleText([7, 6, 6], 870), '매주 토·일 오후 2:30');
      expect(AppState.orderScheduleText([], 540), '');
    });
  });

  group('거래처 저장', () {
    test('새 거래처: 시간을 안 넘기면 오전 9:00, 넘기면 그 시간', () {
      final s = emptyState();
      expect(s.saveSupplier(null, '한빛식자재', '02-123-4567', '식자재 도매', '', [1, 4]), isNull);
      expect(s.saveSupplier(null, '다온축산', '031-000-0000', '축산물·정육', '', [2], 14 * 60 + 30), isNull);
      expect(s.suppliers.firstWhere((x) => x.name == '한빛식자재').orderMinute, Supplier.defaultOrderMinute);
      expect(s.suppliers.firstWhere((x) => x.name == '다온축산').orderMinute, 870);
    });

    test('수정: 시간을 안 넘기면 그대로, 넘기면 바뀜', () {
      final s = emptyState();
      s.saveSupplier(null, '다온축산', '031-000-0000', '축산물·정육', '', [2], 870);
      final id = s.suppliers.single.id;
      s.saveSupplier(id, '다온축산', '031-000-0000', '축산물·정육');
      expect(s.suppliers.single.orderMinute, 870);
      s.saveSupplier(id, '다온축산', '031-000-0000', '축산물·정육', '', [2], 7 * 60);
      expect(s.suppliers.single.orderMinute, 420);
    });

    test('정기 발주 알림 계획에 거래처의 발주 시간이 들어감', () {
      final s = emptyState();
      s.saveSupplier(null, '다온축산', '031-000-0000', '축산물·정육', '', [2, 5], 15 * 60);
      expect(s.orderDayPlans.single.minute, 900);
      expect(s.orderDayPlans.single.days, [2, 5]);
    });
  });

  group('알림 예약 시각', () {
    late tz.Location seoul;
    setUpAll(() {
      tzdata.initializeTimeZones();
      seoul = tz.getLocation('Asia/Seoul');
    });

    test('오늘이 발주일이고 아직 그 시간 전이면 오늘 그 시간, 지났으면 다음 주', () {
      final now = tz.TZDateTime(seoul, 2026, 12, 14, 10); // 월요일 오전 10시
      final today = NotifyService.nextSlot([1], 14 * 60 + 30, now, shownToday: false)!;
      expect([today.day, today.hour, today.minute], [14, 14, 30]);
      final late = NotifyService.nextSlot([1], 9 * 60, now, shownToday: false)!;
      expect([late.day, late.hour, late.minute], [21, 9, 0]);
      final shown = NotifyService.nextSlot([1], 14 * 60 + 30, now, shownToday: true)!;
      expect(shown.day, 21);
    });

    test('다음 발주 요일 그 시간 (목요일 오전 7:10)', () {
      final now = tz.TZDateTime(seoul, 2026, 12, 14, 10);
      final next = NotifyService.nextSlot([4], 7 * 60 + 10, now, shownToday: false)!;
      expect([next.weekday, next.day, next.hour, next.minute], [4, 17, 7, 10]);
      expect(NotifyService.nextSlot([], 540, now, shownToday: false), isNull);
    });
  });

  group('화면', () {
    Future<void> pump(WidgetTester tester, AppState s, Widget home) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(home: home)));
      await tester.pump();
    }

    testWidgets('거래처 관리 목록: 요일·시간을 함께, 안 정했으면 "발주 일정 없음"', (tester) async {
      final s = emptyState();
      s.saveSupplier(null, '다온축산', '031-000-0000', '식자재 도매', '', [4, 1], 540);
      s.saveSupplier(null, '한빛식자재', '02-123-4567', '식자재 도매');
      await pump(tester, s, const SuppliersScreen());
      expect(find.text('발주 매주 월·목 오전 9:00'), findsOneWidget);
      expect(find.text('발주 일정 없음'), findsOneWidget);
    });
  });
}
