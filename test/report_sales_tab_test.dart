// 통계 기록 › 판매·입고 탭 (12/13 개편) 자동 테스트
// - 맨 위 당일/주간/월간 + ‹ › : 입고 요약 · 거래처별 입고 · POS 판매가 고른 기간 것으로
// - 입·출고 기록을 재고 흐름 탭에서 옮겨 옴 + 검색 (품목 · 거래처 · 메뉴 · 날짜). 검색어가 있으면 전체 기록에서
// 실행: flutter test test/report_sales_tab_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/screens/report_screen.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('검색어 맞추기', () {
    final d = DateTime(2026, 12, 12, 14, 30);
    bool m(String q, {String name = '완숙토마토', String note = 'POS 주문 #142233 (홀) · 토마토 샐러드 1', String kind = '판매', bool inbound = false}) =>
        historyMatches(q, date: d, name: name, note: note, kind: kind, inbound: inbound);

    test('품목 · 메뉴 · 주문번호 · 종류 · 입고/출고 (띄어쓰기·대소문자 무시)', () {
      expect(m('토마토'), isTrue);
      expect(m('완숙 토마토'), isTrue);
      expect(m('샐러드'), isTrue);
      expect(m('142233'), isTrue);
      expect(m('#142233'), isTrue);
      expect(m('판매'), isTrue);
      expect(m('출고'), isTrue);
      expect(m('입고'), isFalse);
      expect(m('양파'), isFalse);
      expect(m('pos'), isTrue);
    });

    test('거래처는 사유에서', () {
      expect(m('한빛', name: '양파', note: '입고 승인 · 한빛식자재 (H-1)', kind: '입고', inbound: true), isTrue);
      expect(m('다온', name: '양파', note: '입고 승인 · 한빛식자재 (H-1)', kind: '입고', inbound: true), isFalse);
    });

    test('날짜: 12/12 · 12-12 · 12.12 · 12월 12일 · 12월12일 · 12월 · 2026-12-12', () {
      for (final q in ['12/12', '12-12', '12.12', '12월 12일', '12월12일', '12월', '2026-12-12', '2026.12.12']) {
        expect(m(q), isTrue, reason: q);
      }
      for (final q in ['12/11', '11-12', '11월', '12월 13일', '2025-12-12']) {
        expect(m(q), isFalse, reason: q);
      }
    });

    test('날짜 + 낱말 같이 (모두 맞아야)', () {
      expect(m('12/12 토마토'), isTrue);
      expect(m('토마토 12월 12일'), isTrue);
      expect(m('12/11 토마토'), isFalse);
      expect(m('12/12 양파'), isFalse);
    });

    test('빈 검색어는 모두', () => expect(m('  '), isTrue));
  });

  test('기간별 POS 판매: 고른 날짜 안의 주문만, 주문마다 한 번', () {
    final s = AppState()
      ..loadDemo()
      ..setMarketRows([]);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final month = s.posSalesBetween(DateTime(today.year, today.month), today);
    final all = s.posSalesBetween(DateTime(2000), today);
    expect(all.orders, greaterThanOrEqualTo(month.orders));
    expect(s.posSalesBetween(today.add(const Duration(days: 1)), today.add(const Duration(days: 2))).orders, 0);
    // 직접 센 주문 수와 같음
    final ids = {
      for (final h in s.history)
        if (h.kind == '판매' && h.reason.startsWith('POS 주문 #') && !h.time.isBefore(DateTime(today.year, today.month)))
          '${h.time.year}${h.time.month}${h.time.day}|${h.reason.split(' · ').first}',
    };
    expect(month.orders, ids.length);
  });

  group('판매·입고 탭', () {
    late AppState s;
    Future<void> pump(WidgetTester tester, {Size size = const Size(1080, 9000), double dpr = 2.0}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      s = AppState()
        ..loadDemo()
        ..setMarketRows([]);
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: s,
        child: const MaterialApp(home: ReportScreen(initialTab: ReportScreen.tabSales)),
      ));
      await tester.pump();
    }

    String label(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('sales-period-label'))).data!;

    testWidgets('처음은 당일(오늘) · 주간 · 월간 · ‹ 로 지난달', (tester) async {
      await pump(tester);
      final now = DateTime.now();
      expect(label(tester), endsWith('· 오늘'));
      expect(find.text('POS 판매 · 이날'), findsOneWidget);
      expect(find.text('POS 주문'), findsOneWidget);
      expect(find.text('입·출고 기록'), findsOneWidget);

      await tester.tap(find.text('주간').last);
      await tester.pump();
      expect(label(tester), contains('~'));
      expect(find.text('POS 판매 · 이 주'), findsOneWidget);

      await tester.tap(find.text('월간').last);
      await tester.pump();
      expect(label(tester), '${now.year}년 ${now.month}월');
      expect(find.text('POS 판매 · 이 달'), findsOneWidget);
      final month = s.posSalesBetween(DateTime(now.year, now.month), now);
      expect(find.text('${month.orders} 건', findRichText: true), findsWidgets); // 위 'POS 주문' 칸
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('sales-period-next'))).onPressed, isNull); // 이번 달 뒤로는 못 감

      await tester.tap(find.byKey(const ValueKey('sales-period-prev')));
      await tester.pump();
      final prev = DateTime(now.year, now.month - 1);
      expect(label(tester), '${prev.year}년 ${prev.month}월');
      expect(tester.takeException(), isNull);
    });

    testWidgets('입·출고 기록은 판매·입고 탭에만 (재고 흐름에는 없음)', (tester) async {
      await pump(tester);
      expect(find.text('입·출고 기록'), findsOneWidget);
      await tester.tap(find.text('재고 흐름').first);
      await tester.pump();
      expect(find.text('입·출고 기록'), findsNothing);
      expect(find.text('많이 쓴 품목'), findsOneWidget);
    });

    testWidgets('검색: 품목 이름 → 전체 기록에서 · 지우면 다시 고른 기간', (tester) async {
      await pump(tester);
      final tomatoCount = s.history.where((h) => h.delta != 0 && h.itemId == 'tomato').length;
      expect(tomatoCount, greaterThan(0));

      await tester.enterText(find.byKey(const ValueKey('history-search')), '완숙토마토');
      await tester.pump();
      expect(find.text('검색 $tomatoCount건'), findsOneWidget);
      expect(find.text('검색어가 있으면 기간과 상관없이 전체 기록에서 찾아요.'), findsOneWidget);

      await tester.tap(find.byTooltip('검색어 지우기'));
      await tester.pump();
      expect(find.textContaining('검색 '), findsNothing);
      expect(find.textContaining(RegExp(r'^이날 \d')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('검색: 거래처 이름 · 날짜 · 입고만', (tester) async {
      await pump(tester);
      final inbound = s.history.where((h) => h.delta > 0 && h.reason.contains('한빛식자재')).toList();
      expect(inbound, isNotEmpty);
      await tester.enterText(find.byKey(const ValueKey('history-search')), '한빛');
      await tester.pump();
      await tester.tap(find.text('입고').last);
      await tester.pump();
      final n = s.history.where((h) => h.delta > 0 && s.itemById(h.itemId) != null && h.reason.contains('한빛')).length;
      expect(find.text('검색 $n건'), findsOneWidget);

      final d = inbound.first.time;
      await tester.enterText(find.byKey(const ValueKey('history-search')), '${d.month}/${d.day} 한빛');
      await tester.pump();
      final sameDay = s.history
          .where((h) =>
              h.delta > 0 &&
              s.itemById(h.itemId) != null &&
              h.reason.contains('한빛') &&
              h.time.month == d.month &&
              h.time.day == d.day)
          .length;
      expect(find.text('검색 $sameDay건'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('history-search')), '없는품목이름');
      await tester.pump();
      expect(find.text('찾는 기록이 없어요.'), findsOneWidget);
    });

    testWidgets('휴대폰 폭: 당일 · 주간 · 월간 · 검색에서 넘쳐 깨지는 곳 없음', (tester) async {
      await pump(tester, size: const Size(1080, 2340), dpr: 2.625);
      for (final t in ['주간', '월간', '당일']) {
        await tester.tap(find.text(t).last);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: t);
      }
      await tester.tap(find.text('월간').last);
      await tester.pump();
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -1500));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('history-search')), '토마토');
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
