// 통계 기록 › 재고 흐름: 당일 / 주간 / 월간 (12/13 개편)
// - 처음은 당일(오늘). ‹ › 로 날·주·달 넘기기, 기록이 있는 첫날 전·오늘 뒤로는 못 감
// - 금액 두 칸(입고 금액 · 빠진 재고)에 바로 앞 기간 같은 길이와 비교
// - 당일: 빠진 재고 구성 · 많이 쓴 품목 / 주간: 요일별 그래프 3개 / 월간: 주차별 막대 · 일별 추이 · 많이 쓴 품목
// - 입·출고 기록도 고른 기간 것만 ('이날 n건' · '이 주 n건' · '이 달 n건')
// 실행: flutter test test/dashboard_period_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/screens/inventory/inventory_dashboard_page.dart';
import 'package:app_picgo/screens/inventory/inventory_dashboard_screen.dart';
import 'package:app_picgo/state/app_state.dart';

final today = DateTime(2026, 12, 13); // 일요일
final first = DateTime(2026, 11, 2); // 기록이 시작된 날 (월요일)

/// 11/2부터 매일 양파 100g 판매(0.5만원), 오늘은 돼지등심 300g 판매(1.2만원) · 양파 1kg 입고(3만원)
List<StockHistory> history() => [
      StockHistory(date: DateTime(2026, 12, 13, 11), type: FlowType.inbound, name: '양파', amount: 1000, left: 1500, unitLabel: 'g', won: 3),
      StockHistory(date: DateTime(2026, 12, 13, 12), type: FlowType.outbound, name: '돼지등심', amount: 300, left: 900, unitLabel: 'g', won: 1.2),
      for (var d = DateTime(2026, 12, 13); !d.isBefore(first); d = DateTime(d.year, d.month, d.day - 1))
        StockHistory(date: d.add(const Duration(hours: 21)), type: FlowType.outbound, name: '양파', amount: 100, left: 500, unitLabel: 'g', won: 0.5),
    ];

/// 하루 금액(만원): 매일 판매 1.0, 오늘만 입고 3.0 · 폐기 0.5. 11/2 전은 기록 없음
DailyFlow? daily(DateTime d) {
  if (d.isBefore(first) || d.isAfter(today)) return null;
  final isToday = d == today;
  return DailyFlow(inbound: isToday ? 3 : 0, sales: 1, waste: isToday ? 0.5 : 0, broken: 0);
}

Future<void> pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: InventoryDashboardPage(items: const [], history: history(), dailyLoader: daily, today: today, showStock: false),
  ));
  await tester.pump();
}

String label(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('period-label'))).data!;
bool enabled(WidgetTester tester, String key) => tester.widget<IconButton>(find.byKey(ValueKey(key))).onPressed != null;
Future<void> tapText(WidgetTester tester, String t) async {
  await tester.tap(find.text(t).first);
  await tester.pump();
}

void main() {
  testWidgets('처음은 당일(오늘): 금액 비교 · 빠진 재고 구성 · 많이 쓴 품목 · 이날 기록만', (tester) async {
    await pump(tester);
    expect(label(tester), '12월 13일 (일) · 오늘');
    expect(enabled(tester, 'period-next'), isFalse); // 오늘 뒤로는 못 감
    expect(enabled(tester, 'period-prev'), isTrue);
    expect(find.text('어제보다 ▲50%'), findsOneWidget); // 빠진 재고 1.5 vs 1.0
    expect(find.text('비교할 지난 기록 없음'), findsOneWidget); // 어제 입고 0
    expect(find.text('빠진 재고 구성'), findsOneWidget);
    expect(find.text('판매 사용 (POS)'), findsOneWidget);
    expect(find.text('많이 쓴 품목'), findsOneWidget);
    // 금액 큰 순: 돼지등심(1.2) → 양파(0.5)
    expect(tester.getTopLeft(find.byKey(const ValueKey('top-돼지등심'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('top-양파'))).dy));
    expect(find.text('이날 3건'), findsOneWidget);
    expect(find.text('요일별 입고 금액'), findsNothing);
  });

  testWidgets('‹ 누르면 전날 · › 다시 오늘', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('period-prev')));
    await tester.pump();
    expect(label(tester), '12월 12일 (토)');
    expect(find.text('전날보다 ±0%'), findsOneWidget); // 빠진 재고 1.0 vs 1.0
    expect(find.text('이날 1건'), findsOneWidget);
    expect(enabled(tester, 'period-next'), isTrue);
    await tester.tap(find.byKey(const ValueKey('period-next')));
    await tester.pump();
    expect(label(tester), '12월 13일 (일) · 오늘');
  });

  testWidgets('주간: 요일별 그래프 3개 · 지난주와 비교 · 이 주 기록만', (tester) async {
    await pump(tester);
    await tapText(tester, '주간');
    // 12/13: 주간은 ‹ 날짜 › 줄 없이 달력에서만 고름 (달력 ‹ 달 ›과 겹쳐 헷갈림)
    expect(find.byKey(const ValueKey('period-label')), findsNothing);
    expect(find.text('2026년 12월'), findsOneWidget); // 달력 머리
    expect(find.text('요일별 입고 금액'), findsOneWidget);
    expect(find.text('요일별 빠진 재고'), findsOneWidget);
    expect(find.text('입고 vs 빠진 재고 추이'), findsOneWidget);
    expect(find.text('지난주보다 ▲7%'), findsOneWidget); // 7.5 vs 7.0
    expect(find.text('이 주 9건'), findsOneWidget);
    expect(find.text('빠진 재고 구성'), findsNothing);
  });

  testWidgets('월간: 주차별 막대 · 일별 추이 · 11월 같은 기간과 비교 · 11월 전으로는 못 감', (tester) async {
    await pump(tester);
    await tapText(tester, '월간');
    expect(label(tester), '2026년 12월');
    expect(find.text('주차별 입고 · 빠진 재고'), findsOneWidget);
    expect(find.text('일별 추이'), findsOneWidget);
    expect(find.text('많이 쓴 품목'), findsOneWidget);
    // 12월 1일은 화요일 → 1주 1~6일 · 2주 7~13일 · … · 5주 28~31일 (주 이름 아래 날짜)
    for (final w in ['1주\n1~6일', '2주\n7~13일', '3주\n14~20일', '4주\n21~27일', '5주\n28~31일']) {
      expect(find.text(w), findsOneWidget);
    }
    expect(find.text('11월 같은 기간보다 ▲13%'), findsOneWidget); // 12/1~13 13.5 vs 11/1~13 12.0
    expect(find.text('이 달 15건'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('period-prev')));
    await tester.pump();
    expect(label(tester), '2026년 11월');
    expect(enabled(tester, 'period-prev'), isFalse); // 11월 2일 전엔 기록 없음
    expect(find.text('이 달 29건'), findsOneWidget); // 11/2~11/30
    expect(tester.takeException(), isNull);
  });

  testWidgets('시연 데이터 · 휴대폰 폭: 당일 → 주간 → 월간 → 11월(6주)까지 넘쳐 깨지는 곳 없음', (tester) async {
    final s = AppState()
      ..setMarketRows([])
      ..loadDemo();
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: const MaterialApp(home: InventoryDashboardScreen(title: '재고 흐름', showBack: false)),
    ));
    await tester.pump();
    expect(find.text('많이 쓴 품목'), findsOneWidget);
    for (final t in ['주간', '월간']) {
      await tester.tap(find.text(t).first);
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byKey(const ValueKey('period-prev')));
    await tester.pump();
    expect(find.byKey(const ValueKey('period-label')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('period-label'))).data, endsWith('11월'));
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
