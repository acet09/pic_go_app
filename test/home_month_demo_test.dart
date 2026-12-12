// 숨은 명령 (12/12 시연 2부): 홈 오른쪽 위 보이지 않는 네모를 두 번 누르면 11월 2일부터 쓴 가게 데이터로 바꿈
// (설정 › 시연 데이터 불러오기와 같은 내용, 확인 창 없이. 1부에서 넣은 입고 기록은 지워짐)
// 실행: flutter test test/home_month_demo_test.dart
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/screens/account_screen.dart';
import 'package:app_picgo/screens/home_screen.dart';
import 'package:app_picgo/state/app_state.dart';
import 'package:app_picgo/widgets/hidden_tap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 1부가 끝난 가게처럼: 시연 품목 중 다온축산 5품목만, 기록 없음
  AppState part1Store() {
    final s = AppState()
      ..loadDemo()
      ..setMarketRows([]);
    const keep = {'pork', 'bacon', 'egg', 'butter', 'cream'};
    s.items.removeWhere((x) => !keep.contains(x.id));
    s.history.clear();
    s.intakes.clear();
    s.expectedDeliveries.clear();
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: const MaterialApp(home: Scaffold(body: HomeScreen())),
    ));
    await tester.pump();
  }

  /// 오른쪽 위 숨은 네모를 [times]번 누름 (2번 = 더블 탭)
  Future<void> press(WidgetTester tester, {int times = 2}) async {
    final box = find.byKey(const ValueKey('hidden-month-demo'));
    for (var i = 0; i < times; i++) {
      await tester.tap(box);
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.pump(const Duration(milliseconds: 400)); // 더블 탭 대기 시간이 지나도록
  }

  testWidgets('오른쪽 위 네모를 두 번 누르면 한 달 기록이 든 시연 가게로 바뀜', (tester) async {
    final demo = AppState()..loadDemo();
    final s = part1Store();
    expect(s.items.length, 5);
    expect(s.history, isEmpty);
    await open(tester, s);
    // 네모는 화면 오른쪽 위 구석, 보이는 것 없음
    final box = find.byKey(const ValueKey('hidden-month-demo'));
    expect(tester.getTopRight(box), tester.getTopRight(find.byType(HomeScreen)));
    expect(find.descendant(of: box, matching: find.byType(Text)), findsNothing);

    await press(tester);
    expect(find.text('11월 2일부터 쓴 기록을 넣었어요'), findsOneWidget);
    expect(s.items.length, demo.items.length);
    expect(s.suppliers.length, demo.suppliers.length);
    expect(s.menus.length, demo.menus.length);
    expect(s.history.length, demo.history.length);
    expect(s.history.length, greaterThan(1000));
    expect(s.intakes.length, demo.intakes.length);
    expect(s.expectedDeliveries, isEmpty); // 12/12 밤: 입고는 1부에서 보여 줘서 2부엔 입고 예정 없음
    expect(s.dailySummary, isEmpty); // 12/13: 11월 2일 전 금액 요약은 없음
    // 홈 칩이 한 달 쓴 가게 숫자로
    expect(find.byKey(const ValueKey('home-chip-expected')), findsNothing); // 12/13: 0인 칩은 숨김
    expect(find.textContaining('오늘 입고'), findsNothing);
    expect(find.text('품절 임박 ${s.soonOutMenuCount}'), findsOneWidget);
    expect(find.byType(AccountScreen), findsNothing);
    await tester.pump(const Duration(seconds: 5)); // 토스트가 사라질 때까지
  });

  testWidgets('한 번만 누르거나 파란 카드를 오래·짧게 눌러도 아무 일 없음 (12/13: 카드 눌러 계정 화면 가던 것 뺌)', (tester) async {
    final s = part1Store();
    await open(tester, s);
    await press(tester, times: 1);
    // 예전 숨은 명령(파란 카드 5초 누르기)은 없어짐
    final g = await tester.startGesture(tester.getCenter(find.textContaining('요일').first));
    await tester.pump(const Duration(seconds: 6));
    await g.moveBy(const Offset(0, 60)); // 떼면서 탭으로 안 잡히게
    await g.up();
    await tester.pump();
    expect(s.items.length, 5);
    expect(s.history, isEmpty);
    expect(find.text('11월 2일부터 쓴 기록을 넣었어요'), findsNothing);
    expect(find.byType(AccountScreen), findsNothing);

    // 카드를 짧게 눌러도 그대로 (회원정보 수정은 설정 › 개인정보 수정)
    await tester.tap(find.textContaining('요일').first);
    await tester.pumpAndSettle();
    expect(s.items.length, 5);
    expect(find.byType(AccountScreen), findsNothing);
  });

  testWidgets('네모는 평소 투명, 손가락이 닿아 있거나 마우스가 올라가 있는 동안만 연한 회색', (tester) async {
    final s = part1Store();
    await open(tester, s);
    final box = find.byKey(const ValueKey('hidden-month-demo'));
    Color? color() =>
        (tester.widget<Container>(find.descendant(of: box, matching: find.byType(Container))).decoration as BoxDecoration).color;
    expect(color(), const Color(0x00000000));

    // 손가락: 누르고 있는 동안만 회색
    final g = await tester.startGesture(tester.getCenter(box));
    await tester.pump();
    expect(color(), HiddenTap.shown);
    await g.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(color(), const Color(0x00000000));
    expect(s.items.length, 5); // 한 번 누른 건 아무 일 없음

    // 마우스: 올라가 있는 동안만 회색
    final m = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await m.addPointer(location: const Offset(10, 300));
    addTearDown(m.removePointer);
    await tester.pump();
    await m.moveTo(tester.getCenter(box));
    await tester.pump();
    expect(color(), HiddenTap.shown);
    await m.moveTo(const Offset(10, 300));
    await tester.pump();
    expect(color(), const Color(0x00000000));
  });
}
