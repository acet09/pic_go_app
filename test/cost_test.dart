// 메뉴 원가·마진율 자동 테스트 (12/6 원가 화면)
// 실행: flutter test test/cost_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/models/business.dart';
import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/screens/cost_screen.dart';
import 'package:app_picgo/screens/home_screen.dart';
import 'package:app_picgo/screens/intake_screen.dart';
import 'package:app_picgo/screens/menu_screens.dart';
import 'package:app_picgo/state/app_state.dart';

/// 시연 데이터를 불러온 앱 상태 (Firestore 없이 메모리에서만)
/// 시세는 빈 값으로 넣어 테스트 중에 서버를 부르지 않게 한다 (시세 테스트는 market_test.dart)
/// 12/12 밤: 시연 데이터에서 '오늘 다온축산 입고 예정'이 빠져서, [주문대로 입고] 단가 테스트용으로 여기서 넣음
AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([])
  ..expectedDeliveries = [daonToday()];

/// 오늘 들어올 다온축산 명세표 (예전 시연 데이터와 같은 내용)
ExpectedDelivery daonToday() {
  final d = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return ExpectedDelivery(
    supplierId: 'supB',
    supplier: '다온축산',
    invoiceNo: '2026-1127-21',
    date: '${d.year}-${two(d.month)}-${two(d.day)}',
    summary: '돼지등심 외 4품목',
    lines: const [
      ExpectedLine('pork', 3000),
      ExpectedLine('bacon', 1000),
      ExpectedLine('egg', 30),
      ExpectedLine('butter', 900),
      ExpectedLine('cream', 2000),
    ],
  );
}

/// 다온축산 [주문대로 입고]를 시작하고, 명세표에서 읽은 것처럼 단가를 붙인 뒤 승인
String approveWithPrices(AppState s, Map<String, double> baseCosts) {
  final e = s.expectedDeliveries.firstWhere((x) => x.supplier == '다온축산');
  expect(s.startExpectedIntake(e), isNull);
  for (final l in s.receipt.lines) {
    final c = baseCosts[l.itemId];
    if (c != null) l.baseCost = c;
  }
  return s.approveIntake();
}

SaleMenu menu(AppState s, String name) => s.menus.firstWhere((m) => m.name == name);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('원가 계산', () {
    test('시연 데이터: 메뉴 원가 = 레시피 × 매입 단가', () {
      final s = demoState();
      // 크림파스타: 면450 + 생크림1050 + 우유375 + 베이컨450 + 양파60 + 마늘135 + 올리브오일225 + 버터283.5 + 파마산396
      expect(s.menuCost(menu(s, '크림파스타')), closeTo(3424.5, 0.01));
      // 토마토 샐러드: 토마토3000 + 양파60 + 바질135 + 올리브오일225 + 레몬즙90
      expect(s.menuCost(menu(s, '토마토 샐러드')), closeTo(3510, 0.01));
      // 포크커틀렛: 등심1950 + 달걀163.35 + 밀가루30 + 빵가루120 + 소스240 + 양배추75
      expect(s.menuCost(menu(s, '포크커틀렛')), closeTo(2578.35, 0.01));
      for (final m in s.menus) {
        expect(s.menuCostMissing(m), isEmpty, reason: '${m.name}: 단가 없는 재료가 있으면 안 됨');
      }
    });

    test('시연 데이터: 판매가와 마진율', () {
      final s = demoState();
      final m = menu(s, '크림파스타');
      expect(m.price, 13000);
      expect(s.marginPct(m, s.menuCost(m)), closeTo(73.66, 0.01));
    });

    test('처음에는 단가 변동이 없다', () {
      final s = demoState();
      expect(s.costChangedItems, isEmpty);
      expect(s.costAffectedMenus, isEmpty);
      final m = menu(s, '크림파스타');
      expect(s.menuCost(m, before: true), s.menuCost(m));
    });
  });

  group('명세표 단가 인상 → 메뉴 원가 변화', () {
    test('생크림 7,000 → 7,700원/L 이면 크림파스타 원가만 오른다', () {
      final s = demoState();
      final msg = approveWithPrices(s, {'cream': 7.7});
      expect(msg, contains('입고 승인 완료'));
      expect(msg, contains('단가 변동 1개'));

      final cream = s.itemById('cream')!;
      expect(cream.unitCost, closeTo(7.7, 1e-9));
      expect(cream.prevCost, closeTo(7.0, 1e-9));
      expect(cream.costChangedAt, AppState.ymd(DateTime.now()));

      expect(s.costChangedItems.map((x) => x.id), ['cream']);
      expect(s.costAffectedMenus.map((m) => m.name), ['크림파스타']);
      expect(s.intakeCostChanged.map((x) => x.id), ['cream']);

      final pasta = menu(s, '크림파스타');
      expect(s.menuCost(pasta, before: true), closeTo(3424.5, 0.01));
      expect(s.menuCost(pasta), closeTo(3529.5, 0.01)); // +105원
      expect(s.marginPct(pasta, s.menuCost(pasta)), closeTo(72.85, 0.01));

      // 생크림을 안 쓰는 메뉴는 그대로
      for (final name in ['토마토 샐러드', '포크커틀렛']) {
        final m = menu(s, name);
        expect(s.menuCost(m, before: true), s.menuCost(m), reason: name);
      }

      // 한 달 재료비 영향: 사용 기록이 있으면 인상이므로 0보다 큼
      final month = s.monthlyCostImpact(cream);
      if (month != null) expect(month, greaterThan(0));
    });

    test('단가가 같으면 변동으로 치지 않는다', () {
      final s = demoState();
      approveWithPrices(s, {'cream': 7.0, 'pork': 13.0});
      expect(s.costChangedItems, isEmpty);
      expect(s.itemById('cream')!.prevCost, isNull);
    });

    test('1% 미만 차이는 변동으로 치지 않는다', () {
      final s = demoState();
      approveWithPrices(s, {'cream': 7.05});
      expect(s.costChangedItems, isEmpty);
    });

    test('명세표를 안 찍으면(단가 없음) 매입 단가는 그대로', () {
      final s = demoState();
      approveWithPrices(s, {});
      expect(s.itemById('cream')!.unitCost, 7);
      expect(s.costChangedItems, isEmpty);
    });

    test('여러 품목 인상: 돼지등심 +10%, 달걀 +20%', () {
      final s = demoState();
      approveWithPrices(s, {'pork': 14.3, 'egg': 392.04});
      expect(s.costChangedItems.map((x) => x.id).toSet(), {'pork', 'egg'});
      expect(s.costAffectedMenus.map((m) => m.name), ['포크커틀렛']);
      final m = menu(s, '포크커틀렛');
      // 등심 150g × 1.3 + 달걀 0.5개 × 65.34
      expect(s.menuCost(m) - s.menuCost(m, before: true), closeTo(195 + 32.67, 0.01));
    });

    test('단가 인하도 잡는다', () {
      final s = demoState();
      approveWithPrices(s, {'cream': 6.3});
      final pasta = menu(s, '크림파스타');
      expect(s.menuCost(pasta), lessThan(s.menuCost(pasta, before: true)));
    });

    test('30일이 지난 변동은 보여 주지 않는다', () {
      final s = demoState();
      approveWithPrices(s, {'cream': 7.7});
      s.itemById('cream')!.costChangedAt = AppState.ymd(DateTime.now().subtract(const Duration(days: 40)));
      expect(s.costChangedItems, isEmpty);
      final pasta = menu(s, '크림파스타');
      expect(s.menuCost(pasta, before: true), s.menuCost(pasta));
    });
  });

  group('판매가 (선택 입력)', () {
    test('판매가를 비우면 마진율은 없고 원가만', () {
      final s = demoState();
      final m = menu(s, '크림파스타');
      expect(s.saveMenu(m.id, m.name, m.posAlias, m.copy().recipe), isNull);
      expect(m.price, isNull);
      expect(s.marginPct(m, s.menuCost(m)), isNull);
      expect(s.menuCost(m), closeTo(3424.5, 0.01));
    });

    test('판매가를 넣으면 저장되고, 0 이하는 없는 것으로', () {
      final s = demoState();
      final m = menu(s, '크림파스타');
      expect(s.saveMenu(m.id, m.name, m.posAlias, m.copy().recipe, 15000), isNull);
      expect(m.price, 15000);
      expect(s.saveMenu(m.id, m.name, m.posAlias, m.copy().recipe, 0), isNull);
      expect(m.price, isNull);
    });

    test('메뉴 복사본에도 판매가가 들어간다', () {
      final s = demoState();
      expect(menu(s, '크림파스타').copy().price, 13000);
    });

    test('단가를 모르는 재료는 빠진 재료로 알려 준다', () {
      final s = demoState();
      s.itemById('cream')!.unitCost = null;
      final m = menu(s, '크림파스타');
      expect(s.menuCostMissing(m), ['생크림']);
      expect(s.menuCost(m), closeTo(3424.5 - 1050, 0.01));
    });
  });

  group('화면', () {
    Future<void> pump(WidgetTester tester, AppState s, Widget page) async {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(home: page)));
      await tester.pump();
    }

    testWidgets('원가 화면: 변동 없을 때', (tester) async {
      final s = demoState();
      await pump(tester, s, const CostScreen());
      expect(find.text('메뉴 원가'), findsOneWidget);
      expect(find.text('최근 30일 동안 단가가 바뀐 품목이 없어요.'), findsOneWidget);
      expect(find.text('3,425원'), findsOneWidget); // 크림파스타 (3,424.5 반올림)
      expect(find.text('판매가 13,000원 · 마진율 73.7%'), findsOneWidget);
      expect(find.text('변동 없음'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('원가 화면: 생크림 인상 뒤', (tester) async {
      final s = demoState();
      approveWithPrices(s, {'cream': 7.7});
      await pump(tester, s, const CostScreen());
      expect(find.text('단가가 바뀐 품목 1개 · 원가가 바뀐 메뉴 1개'), findsOneWidget);
      expect(find.textContaining('7,000원/L → 7,700원/L'), findsOneWidget);
      expect(find.text('+10%'), findsOneWidget);
      expect(find.text('3,530원'), findsOneWidget);
      expect(find.text('이전 3,425원 (+105원)'), findsOneWidget);
      expect(find.text('원가 +3%'), findsOneWidget);
      expect(find.text('판매가 13,000원 · 마진율 73.7% → 72.9%'), findsOneWidget);
      expect(find.text('변동 없음'), findsNWidgets(2));

      // 재료별 금액 펼치기
      await tester.tap(find.text('재료별 금액 9개'));
      await tester.pump();
      expect(find.text('생크림 150ml'), findsOneWidget);
      expect(find.text('1,155원 (+105원)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('원가 화면: 판매가 없는 메뉴는 안내 문구', (tester) async {
      final s = demoState();
      menu(s, '크림파스타').price = null;
      await pump(tester, s, const CostScreen());
      expect(find.text('판매가를 넣으면 마진율을 볼 수 있어요 ›'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('메뉴 수정: 판매가 칸이 있고 저장된다', (tester) async {
      final s = demoState();
      final m = menu(s, '크림파스타');
      await pump(tester, s, MenuEditScreen(menuId: m.id));
      expect(find.text('판매가 (원, 선택)'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '13000'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, '13000'), '14,500');
      await tester.tap(find.text('저장'));
      await tester.pump();
      expect(m.price, 14500);
      expect(m.recipe.length, 9);
      await tester.pump(const Duration(seconds: 5)); // 토스트가 사라질 때까지
    });

    testWidgets('메뉴 수정: 판매가를 지우고 저장하면 없음으로', (tester) async {
      final s = demoState();
      final m = menu(s, '크림파스타');
      await pump(tester, s, MenuEditScreen(menuId: m.id));
      await tester.enterText(find.widgetWithText(TextFormField, '13000'), '');
      await tester.tap(find.text('저장'));
      await tester.pump();
      expect(m.price, isNull);
      await tester.pump(const Duration(seconds: 5));
    });

    // 12/12: 홈 '우리 가게' [메뉴] 탭은 만들 수 있는 개수 · 판매 가격 · 오늘 판매만. 원가·마진은 메뉴 원가 화면에서
    testWidgets('홈: 메뉴 탭에는 판매 가격만 (원가·마진 없음)', (tester) async {
      final s = demoState();
      await pump(tester, s, const Scaffold(body: HomeScreen()));
      await tester.tap(find.text('메뉴'));
      await tester.pump();
      expect(find.text('13,000원', findRichText: true), findsWidgets); // 크림파스타
      expect(find.textContaining('원가'), findsNothing);
      expect(find.textContaining('마진'), findsNothing);
    });

    testWidgets('생크림 인상 뒤 메뉴 원가가 바뀐다', (tester) async {
      final s = demoState();
      final pasta = menu(s, '크림파스타');
      expect(s.menuCost(pasta).round(), 3425);
      approveWithPrices(s, {'cream': 7.7});
      expect(s.menuCost(pasta).round(), 3530); // +105원
    });

    testWidgets('입고 완료 화면: 원가 변화 안내와 [메뉴 원가 보기]', (tester) async {
      final s = demoState();
      approveWithPrices(s, {'cream': 7.7});
      await pump(tester, s, const Scaffold(body: IntakeScreen()));
      expect(find.text('입고 승인 완료'), findsOneWidget);
      expect(find.textContaining('· 생크림 +10%'), findsOneWidget);
      expect(find.textContaining('→ 크림파스타 원가 3,425원 → 3,530원'), findsOneWidget);
      await tester.tap(find.text('메뉴 원가 보기'));
      await tester.pumpAndSettle();
      expect(find.text('최근 단가가 바뀐 품목'), findsOneWidget);
    });

    testWidgets('입고 완료 화면: 단가가 그대로면 안내 없음', (tester) async {
      final s = demoState();
      approveWithPrices(s, {'cream': 7.0});
      await pump(tester, s, const Scaffold(body: IntakeScreen()));
      expect(find.text('입고 승인 완료'), findsOneWidget);
      expect(find.text('메뉴 원가 보기'), findsNothing);
    });

    testWidgets('메뉴 목록: 원가가 같이 보인다', (tester) async {
      final s = demoState();
      await pump(tester, s, const MenuListScreen());
      expect(find.textContaining('원가 3,425원'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
