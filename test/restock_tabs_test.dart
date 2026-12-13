// 발주하기 → [정기 발주](거래처 관리 › 정기 발주 탭) · [긴급 발주] (12/12, 두 버튼은 test/home_simple_test.dart)
// 긴급: 다음 정기 발주일 전에 떨어지는 품목 · 어느 정기 발주에도 없는 부족 품목 · 정기 발주 날까지 버티는 부족 품목
//       (12/12 밤: 안전재고보다 적으면 모두 [부족] · 체크) — 문자 맨 앞 [긴급], 나머지 품목은 체크 없이
//       — 모자란 품목이 없어도 골라서 문자를 쓸 수 있음
// 품목 줄 (12/12): 이름만(모자라면 [부족]) · 체크한 품목만 [−] 수량 [+]
// 12/12 밤: 목록 위·아래 설명 글 없음 · 분류 머리줄 "농산물 2/5" — 네모 = 분류 전체 체크, 나머지 = 접기·펴기
//           (처음엔 체크된 품목이 있는 분류만 펼침)
// 실행: flutter test test/restock_tabs_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/models/business.dart';
import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/screens/restock_screen.dart';
import 'package:app_picgo/state/app_state.dart';
import 'package:app_picgo/widgets/common.dart' show fmt;

AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

Supplier sup(AppState s, String id) => s.suppliers.firstWhere((x) => x.id == id);

/// 시연 2부: 토마토 샐러드 10개 판매 → 토마토(발주일 전에 떨어짐) · 바질(발주일까지 버팀) 부족
void sellTomatoSalads(AppState s) {
  final m = s.menus.firstWhere((m) => m.name == '토마토 샐러드');
  for (final r in m.recipe) {
    final it = s.itemById(r.itemId)!;
    final used = s.toStockUnit(it, r.qty, r.unit)! * 10;
    it.qty -= used;
    s.history.insert(0, HistoryEntry(itemId: it.id, delta: -used, after: it.qty, reason: 'POS 주문 #단체', time: DateTime.now(), kind: '판매'));
  }
}

String weekday(DateTime d) => '${AppState.weekdayNames[d.weekday - 1]}요일';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('품목 고르기', () {
    test('긴급: 발주일 전 소진 → 정기 발주에 없음 → 기다려도 됨 순서', () {
      final s = demoState();
      final a = sup(s, 'supA');
      sellTomatoSalads(s);
      s.itemById('garlic')!.qty = 100; // 안전재고 300 아래
      final plan = a.orderPlans.single.copy()..itemIds.remove('garlic');
      expect(s.saveOrderPlan(a.id, plan), isNull);

      final list = s.urgentOrderItems(a);
      expect([for (final e in list) '${e.item.id}:${e.kind}'], ['tomato:runout', 'garlic:outside', 'basil:wait']);
      expect(list.last.next, s.nextOrderDate(a, null, ['basil']));
    });

    test('긴급: 이미 발주해서 입고 예정으로 채워지는 품목은 빠짐', () {
      final s = demoState();
      final a = sup(s, 'supA');
      sellTomatoSalads(s);
      s.addOrder(a, [(s.itemById('tomato')!, 50)]);
      expect([for (final e in s.urgentOrderItems(a)) e.item.id], ['basil']);
    });

    test('정기 발주 칩: 다음 발주일이 빠른 순', () {
      final s = demoState();
      final list = s.upcomingPlans();
      final dates = [for (final e in list) e.$3];
      expect(dates, [...dates]..sort());
      expect(list.length, 3); // 한빛 · 다온 육류 · 다온 유제품
    });
  });

  group('화면', () {
    Future<void> pump(WidgetTester tester, AppState s, Widget page) async {
      tester.view.physicalSize = const Size(1080, 8000);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: MaterialApp(home: page),
        ),
      );
      await tester.pump();
    }

    String message(WidgetTester tester) =>
        tester.widgetList<TextField>(find.byType(TextField)).map((f) => f.controller!.text).firstWhere((t) => t.contains('입고 요청'));

    testWidgets('홈 빨간 카드 [긴급 발주 ›]: 긴급 탭 · 넘어온 토마토 + 정기 발주까지 버티는 바질도 [부족] · 체크 · [긴급] 문자', (tester) async {
      final s = demoState();
      final a = sup(s, 'supA');
      sellTomatoSalads(s);
      expect([for (final e in s.urgentOrderItems(a)) '${e.item.id}:${e.kind}'], ['tomato:runout', 'basil:wait']);
      await pump(tester, s, RestockScreen(supplierId: a.id, itemIds: const ['tomato'], urgent: true));
      expect(find.text('거래처'), findsOneWidget); // 긴급 탭은 거래처 고르기
      // 이름만: 안전재고보다 적은 토마토 · 바질 둘 다 [부족] · 재고·이유 글자 없음
      expect(find.text('부족'), findsNWidgets(2));
      expect(find.textContaining('체크했어요'), findsNothing); // 12/12 밤: 설명 글 없음
      expect(find.textContaining('소진 · 발주일'), findsNothing);
      expect(find.textContaining('에 시켜도 돼요'), findsNothing);
      expect(find.textContaining('재고 '), findsNothing);
      // 체크한 품목만 수량 칸 (부족하지 않은 양파는 체크 없음)
      expect(find.byKey(const ValueKey('qty-tomato')), findsOneWidget);
      expect(find.byKey(const ValueKey('qty-basil')), findsOneWidget);
      expect(find.byKey(const ValueKey('qty-onion')), findsNothing);
      final msg = message(tester);
      expect(msg, contains('긴급입고 요청드립니다.')); // 12/13: 긴급 발주 새 양식
      expect(msg, endsWith('발주 가능한지요?'));
      expect(msg, contains('- 완숙토마토'));
      expect(msg, contains('- 바질'));
      expect(msg, isNot(contains('- 양파')));
    });

    testWidgets('그냥 열면: 긴급 발주 화면 · 급한 품목은 체크, 나머지 품목은 체크 없이 · 분류 접기·펴기 · 분류 전체 선택', (tester) async {
      final s = demoState();
      sellTomatoSalads(s);
      await pump(tester, s, const RestockScreen());
      expect(find.text('긴급 발주'), findsOneWidget);
      expect(find.text('거래처'), findsOneWidget);
      expect(find.text('정기 발주'), findsNothing); // 위 탭 없음
      final veg = [
        for (final x in s.items)
          if (x.supplierId == 'supA' && x.category == '농산물') x,
      ];
      // 농산물: 토마토 · 바질이 체크돼 있어 펼친 채로 "농산물 2/5"
      expect(find.text('농산물'), findsOneWidget);
      expect(find.text('2/${veg.length}'), findsOneWidget);
      expect(find.text('양파'), findsOneWidget);
      // 체크된 품목이 없는 가공식품은 접힌 채로 → 눌러서 펴고, 다시 눌러 접기
      final sauce = s.items.firstWhere((x) => x.supplierId == 'supA' && x.category == '가공식품').name;
      expect(find.text(sauce), findsNothing);
      await tester.tap(find.byKey(const ValueKey('group-가공식품')));
      await tester.pump();
      expect(find.text(sauce), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('group-가공식품')));
      await tester.pump();
      expect(find.text(sauce), findsNothing);
      // 농산물도 접으면 품목 줄이 사라지고, 체크는 그대로
      await tester.tap(find.byKey(const ValueKey('group-농산물')));
      await tester.pump();
      expect(find.text('양파'), findsNothing);
      expect(find.text('2/${veg.length}'), findsOneWidget);
      expect(message(tester), contains('- 완숙토마토'));
      await tester.tap(find.byKey(const ValueKey('group-농산물')));
      await tester.pump();
      expect(find.text('양파'), findsOneWidget);
      final msg = message(tester);
      expect(msg, contains('긴급입고 요청드립니다.')); // 12/13: 긴급 발주 새 양식
      expect(msg, endsWith('발주 가능한지요?'));
      expect(msg, contains('- 완숙토마토'));
      expect(msg, isNot(contains('- 양파')));

      // 다른 품목도 체크하면 문자에 들어감
      final onion = find.ancestor(of: find.text('양파'), matching: find.byType(InkWell)).first;
      await tester.tap(find.descendant(of: onion, matching: find.byType(Checkbox)));
      await tester.pump();
      expect(message(tester), contains('- 양파'));

      // [−]/[+]는 포장 단위만큼, 바뀐 수량이 문자에 바로 들어감
      final q = tester.widget<TextField>(find.byKey(const ValueKey('qty-onion'))).controller!;
      final before = double.parse(q.text);
      await tester.tap(find.byKey(const ValueKey('qty-plus-onion')));
      await tester.pump();
      final step = AppState.orderStep(s.itemById('onion')!);
      expect(double.parse(q.text), ((before / step).floor() + 1) * step);
      expect(message(tester), contains('- 양파 ${fmt(double.parse(q.text))}g'));

      // 농산물 머리줄의 네모: 한 번 누르면 농산물이 모두 체크, 한 번 더 누르면 모두 해제
      await tester.tap(find.byKey(const ValueKey('group-check-농산물')));
      await tester.pump();
      for (final x in veg) {
        expect(find.byKey(ValueKey('qty-${x.id}')), findsOneWidget, reason: x.name);
      }
      expect(find.text('${veg.length}/${veg.length}'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('group-check-농산물')));
      await tester.pump();
      for (final x in veg) {
        expect(find.byKey(ValueKey('qty-${x.id}')), findsNothing, reason: x.name);
      }
    });

    testWidgets('모자란 품목이 없어도: 품목이 전부 나오고, 체크하거나 문자를 직접 쓰면 보낼 수 있음', (tester) async {
      final s = demoState();
      for (final x in s.items) {
        x.qty = x.safe * 3;
      }
      await pump(tester, s, const RestockScreen());
      expect(find.textContaining('모자란 품목은 없어요'), findsNothing); // 12/12 밤: 설명 글 없음
      expect(find.text('지금 급하게 시킬 품목이 없어요.'), findsNothing);
      expect(find.text('문자 내용'), findsOneWidget);
      expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).every((c) => c.value == false), isTrue);
      // 체크된 품목이 없으면 분류가 모두 접힌 채 (분류마다 네모 하나) → 모두 펴면 품목마다 하나 더
      final sup0 = s.suppliers.first;
      final cats = {for (final x in s.items) if (x.supplierId == sup0.id) x.category.trim().isEmpty ? '기타' : x.category.trim()};
      expect(find.byType(Checkbox), findsNWidgets(cats.length));
      for (final c in cats) {
        await tester.tap(find.byKey(ValueKey('group-$c')));
        await tester.pump();
      }
      expect(find.byType(Checkbox), findsNWidgets(s.supplierItemCount(sup0) + cats.length));
      expect(find.text('부족'), findsNothing);

      // 아무것도 안 고르고 문자도 안 썼으면 안내
      await tester.tap(find.text('발주 문자 보내기'));
      await tester.pump();
      expect(find.text('발주할 품목을 체크하거나 문자 내용을 직접 써 주세요.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));

      // 하나 체크하면 문자에 들어가고, [문자 없이 발주 기록만]으로 입고 예정에 남음
      final before = s.expectedDeliveries.length;
      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(message(tester), contains('\n- '));
      await tester.tap(find.text('문자 없이 발주 기록만 (전화 주문)'));
      await tester.pump();
      expect(s.expectedDeliveries.length, before + 1);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('정기 발주일 알림으로 열면: 그 정기 발주 품목 · 정한 수량 ([긴급] 없음)', (tester) async {
      final s = demoState();
      final b = sup(s, 'supB');
      final meat = b.orderPlans.firstWhere((p) => p.name == '육류').copy()..qty = {'bacon': 2000};
      expect(s.saveOrderPlan(b.id, meat), isNull);
      s.itemById('bacon')!.qty = 100;
      s.expectedDeliveries.clear();
      await pump(tester, s, RestockScreen(supplierId: b.id, itemIds: meat.itemIds, planId: meat.id));
      expect(find.text('정기 발주'), findsOneWidget);
      expect(find.text('다온축산 육류 정기 발주'), findsOneWidget);
      expect(find.text('거래처'), findsNothing);
      expect(find.widgetWithText(TextField, '2000'), findsOneWidget);
      expect(message(tester), isNot(contains('긴급입고')));
      expect(message(tester), contains('- 베이컨 2,000g'));
    });

    testWidgets('품목이 없는 거래처: 문자에 바로 쓰라고 안내 · 문자 칸은 있음', (tester) async {
      final s = AppState()..setMarketRows([]);
      s.saveSupplier(null, '새벽농산', '', '농산물');
      await pump(tester, s, const RestockScreen());
      expect(find.text('이 거래처에서 받는 품목이 아직 없어요. 문자에 바로 써 주세요.'), findsOneWidget);
      expect(find.text('문자 내용'), findsOneWidget);
      expect(find.text('발주 문자 보내기'), findsOneWidget);
    });
  });
}
