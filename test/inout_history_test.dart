// 통계 기록(재고 대시보드) › 입·출고 기록 표 (12/13)
// - 6줄 높이 칸 · 안에서 끝 가까이 밀면 20줄씩 더 (6줄 이하면 칸 없이 그대로)
// - 제목 오른쪽에 지금 탭(전체·입고·출고)의 건수, 탭을 바꾸면 맨 위부터 (12/13: 고른 기간 것만 · 처음은 당일)
// 실행: flutter test test/inout_history_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/screens/inventory/inventory_dashboard_page.dart';

List<StockHistory> sample(int n) => [
      for (var i = 0; i < n; i++)
        StockHistory(
          date: DateTime(2026, 12, 13, 22).subtract(Duration(minutes: i * 10)), // 모두 오늘 (당일 화면)
          type: i.isEven ? FlowType.outbound : FlowType.inbound,
          name: '품목$i',
          amount: 10 + i.toDouble(),
          left: 500,
          unitLabel: 'g',
        ),
    ];

Future<void> pump(WidgetTester tester, List<StockHistory> history) async {
  tester.view.physicalSize = const Size(420, 5000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: InventoryDashboardPage(items: const [], history: history, today: DateTime(2026, 12, 13), showStock: false),
  ));
  await tester.pump();
}

void main() {
  final list = find.byKey(const ValueKey('inout-history-list'));

  testWidgets('6줄 높이 칸 · 안에서 밀면 20줄씩 더 · 끝까지', (tester) async {
    await pump(tester, sample(50));
    expect(find.text('이날 50건'), findsOneWidget);
    expect(list, findsOneWidget);
    int count() => (tester.widget<ListView>(list).childrenDelegate as SliverChildBuilderDelegate).childCount!;
    int fullyVisible() {
      final box = tester.getRect(list);
      return find.descendant(of: list, matching: find.byType(InOutRow)).evaluate().where((e) {
        final rb = e.renderObject! as RenderBox;
        final top = rb.localToGlobal(Offset.zero).dy;
        return top >= box.top - 0.5 && top + rb.size.height <= box.bottom + 0.5;
      }).length;
    }

    expect(fullyVisible(), 6);
    expect(count(), 20);

    for (var i = 0; i < 30 && count() < 50; i++) {
      await tester.drag(list, const Offset(0, -300));
      await tester.pump();
    }
    expect(count(), 50);
    expect(fullyVisible(), lessThanOrEqualTo(7));
    expect(tester.takeException(), isNull);
  });

  testWidgets('입고 탭: 건수가 바뀌고 맨 위부터 다시 20줄', (tester) async {
    await pump(tester, sample(50));
    for (var i = 0; i < 4; i++) {
      await tester.drag(list, const Offset(0, -300));
      await tester.pump();
    }
    final seg = find.ancestor(
      of: find.text('출고'),
      matching: find.byWidgetPredicate((w) => w.runtimeType.toString().startsWith('_Segmented<FlowType')),
    );
    await tester.tap(find.descendant(of: seg.first, matching: find.text('입고')));
    await tester.pump();
    expect(find.text('이날 25건'), findsOneWidget);
    expect((tester.widget<ListView>(list).childrenDelegate as SliverChildBuilderDelegate).childCount, 20);
    expect(tester.widget<ListView>(list).controller!.offset, 0);
    expect(find.descendant(of: list, matching: find.text('품목1')), findsOneWidget); // 입고 중 가장 최근
  });

  testWidgets('6줄 이하면 칸 없이 그대로', (tester) async {
    await pump(tester, sample(4));
    expect(find.text('이날 4건'), findsOneWidget);
    expect(list, findsNothing);
    expect(find.byType(InOutRow), findsNWidgets(4));
  });
}
