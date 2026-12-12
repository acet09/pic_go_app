// 홈 상단 매장 카드 (12/13)
// - 카드 자체를 눌러도 이동 없음 (회원정보 수정은 설정 › 개인정보 수정), › 표시 없음
// - 재고 부족 · 입고 예정 · 품절 임박 칩은 0이 아닐 때만 (모양·가로 배치는 그대로)
// - 칩을 누르면 이미 있는 화면으로: 재고 부족 → 재고 탭 부족 품목 / 입고 예정 → 입고 탭 / 품절 임박 → '우리 가게' 메뉴 탭
// 실행: flutter test test/home_chips_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/main.dart';
import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/screens/account_screen.dart';
import 'package:app_picgo/state/app_state.dart';

AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

/// 토마토를 바닥내고 오늘 입고 예정 1건을 넣은 시연 가게 → 칩 3개 모두
AppState busyState() {
  final s = demoState();
  s.itemById('tomato')!.qty = 0;
  s.expectedDeliveries = [
    ExpectedDelivery(
      supplierId: 'supA',
      supplier: '한빛식자재',
      invoiceNo: 'T-1',
      date: AppState.ymd(DateTime.now()),
      summary: '완숙토마토',
      lines: const [ExpectedLine('tomato', 50)],
    ),
  ];
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpPhone(WidgetTester tester, AppState s) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: MainShell())));
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder chip(String id) => find.byKey(ValueKey('home-chip-$id'));

  testWidgets('0인 칩은 숨김: 시연 처음엔 품절 임박만, › 없음, 카드를 눌러도 그대로', (tester) async {
    final s = demoState();
    expect(s.lowItems, isEmpty);
    expect(s.expectedDeliveries, isEmpty);
    expect(s.soonOutMenuCount, greaterThan(0));
    await pumpPhone(tester, s);
    expect(chip('low'), findsNothing);
    expect(chip('expected'), findsNothing);
    expect(chip('soon'), findsOneWidget);
    expect(find.text('품절 임박 ${s.soonOutMenuCount}'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);

    await tester.tap(find.textContaining('요일').first);
    await settle(tester);
    expect(find.byType(AccountScreen), findsNothing);
    expect(s.tab, AppState.tabHome);
  });

  testWidgets('셋 다 있으면 3개 · 재고 부족 → 재고 탭 부족 품목', (tester) async {
    final s = busyState();
    await pumpPhone(tester, s);
    expect(find.text('재고 부족 ${s.lowItems.length}'), findsOneWidget);
    expect(find.text('입고 예정 1'), findsOneWidget);
    expect(chip('soon'), findsOneWidget);
    // 순서는 재고 부족 → 입고 예정 → 품절 임박 (가로 배치는 예전 그대로. 테스트 글꼴은 글자가 넓어 줄이 넘어갈 수 있어 위치는 안 봄)
    expect(tester.getTopLeft(chip('low')).dx, lessThan(tester.getTopLeft(chip('expected')).dx));

    await tester.tap(chip('low'));
    await settle(tester);
    expect(s.tab, AppState.tabStock);
    expect(s.stockFilter, 'low');
    expect(find.text('부족 품목'), findsOneWidget);
  });

  testWidgets('입고 예정 → 입고 탭', (tester) async {
    final s = busyState();
    await pumpPhone(tester, s);
    await tester.tap(chip('expected'));
    await settle(tester);
    expect(s.tab, AppState.tabIntake);
    expect(find.text('입고 예정 1건'), findsOneWidget);
  });

  testWidgets("품절 임박 → '우리 가게' 카드가 메뉴 탭으로 (메뉴별 n개 가능)", (tester) async {
    final s = demoState();
    await pumpPhone(tester, s);
    expect(find.text('재고 목록'), findsOneWidget); // 처음은 품목 탭
    expect(find.textContaining('개 가능'), findsNothing);
    await tester.tap(chip('soon'));
    await settle(tester);
    expect(s.tab, AppState.tabHome);
    expect(find.text('메뉴 등록'), findsOneWidget);
    expect(find.textContaining('개 가능'), findsWidgets);
  });
}
