// 한 거래처에 정기 발주 여러 개 (12/12): 월 유제품 · 금 육류처럼 요일·시간·품목을 묶음마다
// 품목은 그 거래처에서 입고받은 품목만 ('전체 품목' 없음, 예전 '발주 요일'은 입고받은 품목을 모두 고른 묶음으로 옮김)
// 화면: 거래처 관리 › [정기 발주] 탭 (요일별 카드 · 추가 · 고치기 · 지우기), 거래처 수정엔 한 줄만
// 품목마다 수량 (12/12): 처음 값은 평소 발주량, [−]/[+]는 포장 단위. 발주일 알림으로 발주하기를 열면 이 수량이 채워짐
// 실행: flutter test test/order_plan_test.dart
import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/models/business.dart';
import 'package:app_picgo/screens/regular_orders.dart';
import 'package:app_picgo/screens/restock_screen.dart';
import 'package:app_picgo/screens/settings_screen.dart';
import 'package:app_picgo/services/notify_service.dart';
import 'package:app_picgo/services/store_repository.dart';
import 'package:app_picgo/state/app_state.dart';

/// 시연 데이터: 다온축산 supB = 돼지등심·베이컨·달걀(축산물) / 무염버터·파마산 치즈·생크림·우유(유제품)
/// 시연 정기 발주 = 한빛식자재 (이름 없음, 품목 전부) · 다온축산 육류 · 다온축산 유제품
AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

AppState emptyState() => AppState()..setMarketRows([]);

OrderPlan meat() => OrderPlan(id: 'meat', name: '육류', days: [5], minute: 600, itemIds: ['pork', 'bacon', 'egg']);
OrderPlan dairy() => OrderPlan(id: 'dairy', name: '유제품', days: [1], minute: 540, itemIds: ['butter', 'cream']);

Supplier daon(AppState s) => s.suppliers.firstWhere((x) => x.id == 'supB');

/// 다온축산을 육류(금 오전 10:00) · 유제품(월 오전 9:00, 버터·생크림) 두 묶음으로
Supplier splitDaon(AppState s) {
  final b = daon(s);
  expect(s.saveSupplier(b.id, b.name, b.phone, b.businessType, b.bizNumber, null, null, [meat(), dairy()]), isNull);
  return b;
}

/// "2026-11-25" → "최근 입고 11/25"
String receivedText(String ymd) {
  final p = ymd.split('-');
  return '최근 입고 ${int.parse(p[1])}/${int.parse(p[2])}';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('저장 · 불러오기', () {
    test('예전 데이터(요일·시간만) → 불러온 뒤 그 거래처에서 입고받은 품목을 모두 고른 묶음', () {
      final s = demoState();
      final b = daon(s)..orderPlans = [OrderPlan.all(days: [4], minute: 570)];
      expect(b.orderPlans.single.allItems, isTrue);
      expect(s.expandLegacyPlans(), isTrue);
      final p = b.orderPlans.single;
      expect(p.allItems, isFalse);
      expect(p.itemIds, ['pork', 'bacon', 'egg', 'butter', 'parmesan', 'cream', 'milk']);
      expect(p.days, [4]);
      expect(p.minute, 570);
      expect(s.expandLegacyPlans(), isFalse); // 두 번째부터는 바꿀 게 없음
    });

    test('Firestore: 예전 문서("발주요일"·"발주시간"만)는 옮길 표시가 붙은 묶음 1개', () {
      final x = StoreRepository.supplierFromMap('s1', {'거래처명': '다온축산', '발주요일': [5, 2], '발주시간': '10:30'});
      expect(x.orderPlans, hasLength(1));
      expect(x.orderPlans.single.allItems, isTrue);
      expect(x.orderPlans.single.days, [2, 5]);
      expect(x.orderPlans.single.minute, 630);
    });

    test('Firestore: 묶음 이름·요일·시간·품목이 그대로 돌아옴, 예전 칸에는 합친 요일·첫 시간', () {
      final x = Supplier(id: 's1', name: '다온축산', phone: '', businessType: '', orderPlans: [meat(), dairy()]);
      final m = StoreRepository.supplierToMap(x);
      expect(m['발주요일'], [1, 5]);
      expect(m['발주시간'], '10:00');
      expect((m['정기발주'] as List).first, isNot(contains('전체품목')));
      final back = StoreRepository.supplierFromMap('s1', m);
      expect([for (final p in back.orderPlans) p.name], ['육류', '유제품']);
      expect(back.orderPlans.first.days, [5]);
      expect(back.orderPlans.first.minute, 600);
      expect(back.orderPlans.first.itemIds, ['pork', 'bacon', 'egg']);
      expect(back.orderPlans.every((p) => !p.allItems), isTrue);
    });

    test('정기 발주 저장: 다른 거래처 품목은 빼고, 같은 ID면 바꾸고, 요일·품목이 없으면 안내', () {
      final s = demoState();
      final b = daon(s);
      expect(s.saveOrderPlan(b.id, OrderPlan(id: 'x', name: ' 치즈 ', days: [3, 3, 1], itemIds: ['parmesan', 'tomato'])), isNull);
      final p = b.orderPlans.last;
      expect(p.name, '치즈');
      expect(p.days, [1, 3]);
      expect(p.itemIds, ['parmesan']);
      expect(s.saveOrderPlan(b.id, OrderPlan(id: 'x', name: '치즈', days: [2], itemIds: ['parmesan'])), isNull);
      expect(b.orderPlans.where((q) => q.id == 'x').single.days, [2]);
      expect(s.saveOrderPlan(b.id, OrderPlan(id: 'y', itemIds: ['parmesan'])), '요일을 골라 주세요.');
      expect(s.saveOrderPlan(b.id, OrderPlan(id: 'y', days: [1], itemIds: ['tomato'])), '품목을 골라 주세요.');
      s.deleteOrderPlan(b.id, 'x');
      expect(b.orderPlans.any((q) => q.id == 'x'), isFalse);
    });

    test('거래처 저장(예전 방식으로 요일만): 이 거래처 품목을 모두 고른 묶음 1개, 이름·전화만 고치면 묶음 그대로', () {
      final s = demoState();
      final b = splitDaon(s);
      expect(s.saveSupplier(b.id, b.name, '010-1111-2222', b.businessType, b.bizNumber), isNull);
      expect(b.orderPlans, hasLength(2));
      expect(s.saveSupplier(b.id, b.name, b.phone, b.businessType, b.bizNumber, [3]), isNull);
      expect(b.orderPlans.single.allItems, isFalse);
      expect(b.orderPlans.single.itemIds, hasLength(7));
    });

    test('수량: Firestore에 그대로 돌아오고, 저장할 때 묶음에 없는 품목·0 이하는 버림', () {
      final s = demoState();
      final b = daon(s);
      final p = meat()..qty = {'pork': 3000, 'bacon': 1000, 'egg': 0, 'butter': 450};
      expect(s.saveOrderPlan(b.id, p), isNull);
      final saved = b.orderPlans.firstWhere((x) => x.id == 'meat');
      expect(saved.qty, {'pork': 3000.0, 'bacon': 1000.0});

      final back = StoreRepository.supplierFromMap(b.id, StoreRepository.supplierToMap(b));
      expect(back.orderPlans.firstWhere((x) => x.id == 'meat').qty, {'pork': 3000.0, 'bacon': 1000.0});
      // 수량이 없던 문서도 읽힘
      final old = StoreRepository.supplierFromMap('s1', {
        '정기발주': [
          {'ID': 'a', '요일': [1], '시간': '09:00', '품목ID': ['pork']},
        ],
      });
      expect(old.orderPlans.single.qty, isEmpty);
    });

    test('수량 칸 한 칸(포장 단위)과 처음 값', () {
      final s = demoState();
      expect(AppState.orderStep(s.itemById('pork')!), 1000); // 돈가스용 1kg 팩
      expect(AppState.orderStep(s.itemById('egg')!), 30); // 특란 30구 판
      expect(AppState.orderStep(s.itemById('basil')!), 100); // 100g 팩
      expect(AppState.orderStep(s.itemById('tomato')!), 1); // 낱개
      final x = s.itemById('pork')!;
      expect(s.planDefaultQty(x), s.usualOrderQty(x) ?? (s.restockQty(x) > 0 ? s.restockQty(x) : 1000));
      s.orderQtyLog.remove('pork');
      x.qty = x.safe * 3; // 넉넉하면 포장 1개
      expect(s.planDefaultQty(x), 1000);
    });

    test('카드 품목 글자: 수량을 정한 품목은 "돼지등심 3kg"', () {
      final s = demoState();
      final b = daon(s);
      final p = meat()..qty = {'pork': 3000, 'egg': 30};
      expect(AppState.planItemsText(p, s.planItems(b, p)), '돼지등심 3kg · 베이컨 · 달걀 30개');
      expect(AppState.orderQtyText(1500, 'ml'), '1.5L');
      expect(AppState.orderQtyText(450, 'g'), '450g');
    });

    test('어느 정기 발주에도 없는 품목', () {
      final s = demoState();
      final b = splitDaon(s);
      expect([for (final x in s.itemsOutsidePlans(b)) x.id], ['parmesan', 'milk']);
    });
  });

  group('알림 · 발주', () {
    test('정기 발주 알림: 묶음마다 하나, 그 묶음의 부족 품목만 (이름 없는 묶음은 이름 없이)', () {
      final s = demoState()..expectedDeliveries = [];
      splitDaon(s);
      s.itemById('bacon')!.qty = 100; // 안전재고 300 아래
      s.itemById('cream')!.qty = 100; // 안전재고 900 아래
      final plans = [for (final p in s.orderDayPlans) if (p.supplierId == 'supB') p];
      expect([for (final p in plans) p.planName], ['육류', '유제품']);
      expect([for (final p in plans) p.planId], ['meat', 'dairy']);
      expect(plans.first.days, [5]);
      expect(plans.first.minute, 600);
      expect(plans.first.itemIds, ['bacon']);
      expect(plans.last.itemIds, ['cream']);
      expect(s.orderDayPlans.firstWhere((p) => p.supplierId == 'supA').planName, '');
    });

    test('알림 → 발주하기 연결: 묶음ID가 붙고, 예전 알림(묶음ID 없음)도 열림', () {
      final link = NotifyService.parsePayload(NotifyService.payload('supB', ['pork', 'egg'], planId: 'meat'))!;
      expect(link.supplierId, 'supB');
      expect(link.itemIds, ['pork', 'egg']);
      expect(link.planId, 'meat');
      expect(NotifyService.parsePayload('restock|supB|0|pork')!.planId, '');
    });

    test('다음 발주일: 품목이 든 묶음의 요일 (베이컨 → 금, 생크림 → 월)', () {
      final s = demoState();
      final b = splitDaon(s);
      final sat = DateTime(2026, 12, 12); // 토요일
      expect(s.nextOrderDate(b, sat, ['bacon'])!.day, 18);
      expect(s.nextOrderDate(b, sat, ['cream'])!.day, 14);
      expect(s.nextOrderDate(b, sat, ['milk']), isNull); // 어느 묶음에도 없음
      expect(s.nextOrderDate(b, sat)!.day, 14);
      // 12/12 밤: 시연 데이터에 오늘 입고 예정(베이컨 1kg)이 없어져 '발주일보다 빨리 떨어짐' 문구가 붙음 → 요일만 확인
      expect(s.lowStockAlertText(b, [s.itemById('bacon')!], sat).body, contains('다온축산 다음 발주일 금요일'));
    });

    test('거래처 목록 한 줄: 이름 없는 묶음 1개면 "매주 …", 아니면 묶음마다', () {
      final s = demoState();
      final b = splitDaon(s);
      expect(AppState.orderPlansText(b), '금 오전 10:00 육류 · 월 오전 9:00 유제품');
      final a = Supplier(id: 'a', name: 'n', phone: '', businessType: '', orderPlans: [OrderPlan(id: 'p', days: [4, 1])]);
      expect(AppState.orderPlansText(a), '매주 월·목 오전 9:00');
      expect(AppState.orderPlansText(Supplier(id: 'b', name: 'n', phone: '', businessType: '')), '');
    });

    test('입고 예정: 품목이 다른 발주는 따로 쌓이고, 같은 품목 발주는 바뀜', () {
      final s = demoState()..expectedDeliveries = [];
      final b = splitDaon(s);
      s.addOrder(b, [(s.itemById('bacon')!, 1000)]);
      s.addOrder(b, [(s.itemById('cream')!, 2000)]);
      expect(s.expectedDeliveries, hasLength(2));
      s.addOrder(b, [(s.itemById('bacon')!, 2000), (s.itemById('pork')!, 1000)]);
      expect(s.expectedDeliveries, hasLength(2));
      expect(s.incomingQty('bacon'), 2000);
      expect(s.incomingQty('cream'), 2000);
    });

    test('[주문대로 입고]로 승인하면 그 발주만 입고 예정에서 빠짐', () {
      final s = demoState()..expectedDeliveries = [];
      final b = splitDaon(s);
      s.addOrder(b, [(s.itemById('bacon')!, 1000)]);
      s.addOrder(b, [(s.itemById('cream')!, 2000)]);
      final cream = s.expectedDeliveries.firstWhere((e) => e.lines.single.itemId == 'cream');
      expect(s.startExpectedIntake(cream), isNull);
      expect(s.approveIntake(), contains('입고 승인 완료'));
      expect([for (final e in s.expectedDeliveries) e.lines.single.itemId], ['bacon']);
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

    Finder inSheet(Finder f) => find.descendant(of: find.byType(OrderPlanSheet), matching: f);

    Future<void> tapIn(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('거래처 관리 › [정기 발주] 탭: 요일별로 거래처 · 묶음 · 시간 · 품목', (tester) async {
      final s = demoState();
      await pump(tester, s, const SuppliersScreen());
      expect(find.text('한빛식자재'), findsOneWidget); // 거래처 탭
      await tapIn(tester, find.text('정기 발주'));
      expect(find.text('육류'), findsOneWidget);
      expect(find.text('유제품'), findsOneWidget);
      expect(find.text('오전 10:00 · 돼지등심 · 베이컨 · 달걀'), findsOneWidget);
      expect(find.text('오전 9:00 · 무염버터 · 파마산 치즈 · 생크림 외'), findsOneWidget);
      expect(find.text('다온축산'), findsNWidgets(2));
      expect(find.text('한빛식자재'), findsNWidgets(2)); // 오늘 · 3일 뒤
      expect(find.text('정기 발주 추가'), findsOneWidget);
    });

    testWidgets('추가: 거래처 고르기 → 이름 · 요일 · 시간 · 종류 전체 (입고받은 품목만, 전체 품목 없음)', (tester) async {
      final s = demoState();
      await pump(tester, s, const SuppliersScreen(initialTab: 1));
      await tapIn(tester, find.text('정기 발주 추가'));
      expect(find.text('어느 거래처의 정기 발주인가요?'), findsOneWidget);
      await tapIn(tester, find.text('입고받은 품목 7개'));

      expect(inSheet(find.text('품목 · 수량 · 다온축산에서 입고받은 품목 7개')), findsOneWidget);
      expect(inSheet(find.textContaining('품목 전체')), findsNothing);
      expect(inSheet(find.text('완숙토마토')), findsNothing); // 다른 거래처 품목은 안 나옴
      // 12/12: 품목은 이름만 (다른 묶음·평소·최근 입고 작은 글씨 없음)
      expect(inSheet(find.textContaining('들어 있음', findRichText: true)), findsNothing);
      expect(inSheet(find.textContaining(receivedText(s.itemById('pork')!.lastReceived))), findsNothing);
      expect(inSheet(find.textContaining('평소 ')), findsNothing);

      await tester.enterText(inSheet(find.byType(TextField)).first, '주말 고기');
      await tapIn(tester, inSheet(find.text('토')));
      await tapIn(tester, inSheet(find.text('축산물 전체')));
      await tapIn(tester, inSheet(find.text('오전 9:00')));
      tester.widget<CupertinoPicker>(find.byType(CupertinoPicker).at(1)).scrollController!.jumpToItem(7); // 8시
      await tester.pumpAndSettle();
      await tester.tap(find.text('확인').last);
      await tester.pumpAndSettle();
      expect(inSheet(find.text('오전 8:00')), findsOneWidget);
      await tapIn(tester, inSheet(find.text('확인')));

      final p = daon(s).orderPlans.last;
      expect(p.name, '주말 고기');
      expect(p.days, [6]);
      expect(p.minute, 480);
      expect(p.itemIds, ['pork', 'bacon', 'egg']);
      expect(p.qty.keys, ['pork', 'bacon', 'egg']); // 수량 칸 처음 값이 그대로 저장
      expect(find.text('주말 고기'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('카드를 누르면 고치기: 우유를 빼면 "정기 발주에 없는 품목", 이름을 지우면 품목 종류로', (tester) async {
      final s = demoState();
      await pump(tester, s, const SuppliersScreen(initialTab: 1));
      await tapIn(tester, find.text('유제품'));
      expect(inSheet(find.text('정기 발주 · 유제품')), findsOneWidget);
      await tapIn(tester, inSheet(find.text('우유')));
      await tester.enterText(inSheet(find.byType(TextField)).first, '');
      await tapIn(tester, inSheet(find.text('확인')));
      final p = daon(s).orderPlans.last;
      expect(p.itemIds, isNot(contains('milk')));
      expect(p.name, '유제품'); // 이름 칸을 비우면 가장 많이 고른 품목 종류
      expect(find.text('다온축산 · 정기 발주에 없는 품목 1개: 우유 (발주하기에서 직접)'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('이름 없는 정기 발주: 창 제목은 "정기 발주" 하나만, 품목은 이름만', (tester) async {
      final s = demoState();
      await pump(tester, s, const SuppliersScreen(initialTab: 1));
      await tapIn(tester, find.text('한빛식자재').first);
      expect(inSheet(find.text('정기 발주')), findsOneWidget);
      expect(inSheet(find.textContaining('정기 발주 · ')), findsNothing);
      expect(inSheet(find.text('완숙토마토')), findsOneWidget);
      expect(inSheet(find.textContaining(receivedText(s.itemById('tomato')!.lastReceived))), findsNothing);
    });

    testWidgets('수량: 고른 품목에만 칸, [+]는 포장 단위, 직접 입력, 비우면 안내, 카드에 수량', (tester) async {
      final s = demoState();
      await pump(tester, s, const SuppliersScreen(initialTab: 1));
      await tapIn(tester, find.text('육류'));
      expect(inSheet(find.byKey(const ValueKey('qty-pork'))), findsOneWidget);
      expect(inSheet(find.byKey(const ValueKey('qty-butter'))), findsNothing); // 안 고른 품목은 칸 없음

      final pork = tester.widget<TextField>(find.byKey(const ValueKey('qty-pork'))).controller!;
      pork.text = '2400';
      await tapIn(tester, find.byKey(const ValueKey('qty-plus-pork')));
      expect(pork.text, '3000'); // 1kg 팩 칸에 맞춰 올림
      await tapIn(tester, find.byKey(const ValueKey('qty-minus-pork')));
      await tapIn(tester, find.byKey(const ValueKey('qty-minus-pork')));
      expect(pork.text, '1000'); // 한 칸 아래로는 안 내려감
      await tapIn(tester, find.byKey(const ValueKey('qty-plus-pork')));
      await tapIn(tester, find.byKey(const ValueKey('qty-plus-pork')));

      await tester.enterText(find.byKey(const ValueKey('qty-egg')), '');
      await tapIn(tester, inSheet(find.text('확인')));
      expect(inSheet(find.text('달걀 수량을 넣어 주세요.')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('qty-egg')), '60');
      await tapIn(tester, inSheet(find.text('베이컨'))); // 베이컨 빼기 → 칸도 사라짐
      expect(inSheet(find.byKey(const ValueKey('qty-bacon'))), findsNothing);
      await tapIn(tester, inSheet(find.text('확인')));

      final p = daon(s).orderPlans.firstWhere((x) => x.name == '육류');
      expect(p.itemIds, ['pork', 'egg']);
      expect(p.qty, {'pork': 3000.0, 'egg': 60.0});
      expect(find.text('오전 10:00 · 돼지등심 3kg · 달걀 60개'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('정기 발주일 알림으로 연 발주하기: 그 묶음에서 정한 수량이 채워짐', (tester) async {
      final s = demoState();
      final b = daon(s);
      final meatPlan = b.orderPlans.firstWhere((x) => x.name == '육류');
      meatPlan.qty = {'bacon': 2000};
      s.itemById('bacon')!.qty = 100; // 안전재고 300보다 적게
      await pump(tester, s, RestockScreen(supplierId: b.id, itemIds: const ['bacon'], planId: meatPlan.id));
      expect(find.text('정기 발주'), findsWidgets); // [정기 발주] 탭
      expect(find.widgetWithText(TextField, '2000'), findsOneWidget);
      expect(find.textContaining('정기 발주에서 정한 양'), findsNothing); // 12/12 밤: 설명 글 없음
      expect(find.textContaining('- 베이컨 2,000g'), findsOneWidget); // 문자 초안에도
    });

    testWidgets('지우기: [이 정기 발주 삭제] → 한 번 더 묻고 지움', (tester) async {
      final s = demoState();
      await pump(tester, s, const SuppliersScreen(initialTab: 1));
      await tapIn(tester, find.text('육류'));
      await tapIn(tester, inSheet(find.text('이 정기 발주 삭제')));
      expect(find.text('다온축산 육류 정기 발주를 지울까요?'), findsOneWidget);
      await tapIn(tester, find.text('확인'));
      expect([for (final p in daon(s).orderPlans) p.name], ['유제품']);
      expect(find.text('육류'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('입고받은 품목이 없는 거래처: 안내만, 확인하면 못 만든다고 알려 줌', (tester) async {
      final s = emptyState();
      s.saveSupplier(null, '새벽농산', '', '농산물');
      await pump(tester, s, const SuppliersScreen(initialTab: 1));
      expect(find.text('아직 정기 발주가 없어요'), findsOneWidget);
      await tapIn(tester, find.text('정기 발주 추가')); // 거래처가 하나면 바로 창
      expect(inSheet(find.textContaining('아직 입고받은 품목이 없어요')), findsOneWidget);
      await tapIn(tester, inSheet(find.text('목')));
      await tapIn(tester, inSheet(find.text('확인')));
      expect(inSheet(find.text('새벽농산에서 입고받은 품목이 생기면 정할 수 있어요.')), findsOneWidget);
      expect(s.suppliers.single.orderPlans, isEmpty);
    });

    testWidgets('거래처 수정: 정기 발주는 한 줄만, 누르면 그 거래처 정기 발주 페이지', (tester) async {
      final s = demoState();
      splitDaon(s);
      await pump(tester, s, const SupplierEditScreen(supplierId: 'supB'));
      expect(find.text('금 오전 10:00 육류 · 월 오전 9:00 유제품'), findsOneWidget);
      expect(find.byType(OrderPlanSheet), findsNothing);
      await tapIn(tester, find.text('금 오전 10:00 육류 · 월 오전 9:00 유제품'));
      expect(find.text('다온축산 정기 발주'), findsOneWidget);
      expect(find.text('육류'), findsOneWidget);
      expect(find.text('한빛식자재'), findsNothing);
      expect(find.text('정기 발주에 없는 품목 2개: 파마산 치즈 · 우유 (발주하기에서 직접)'), findsOneWidget);
    });

    testWidgets('새 거래처 등록에는 정기 발주 줄이 없음', (tester) async {
      await pump(tester, emptyState(), const SupplierEditScreen());
      expect(find.text('정기 발주'), findsNothing);
    });

    testWidgets('거래처 탭 목록: 묶음이 여럿이면 요일·시간·이름을 차례로', (tester) async {
      final s = demoState();
      splitDaon(s);
      await pump(tester, s, const SuppliersScreen());
      expect(find.text('금 오전 10:00 육류 · 월 오전 9:00 유제품'), findsOneWidget);
    });
  });
}
