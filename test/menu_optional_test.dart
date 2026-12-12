// 초기 등록에서 메뉴는 선택 + 메뉴 화면에서 목록에 없는 재료 바로 등록 (12/12)
// 실행: flutter test test/menu_optional_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/main.dart';
import 'package:app_picgo/models/business.dart';
import 'package:app_picgo/screens/menu_screens.dart';
import 'package:app_picgo/screens/setup_card.dart';
import 'package:app_picgo/state/app_state.dart';

AppState emptyState() => AppState()..setMarketRows([]);

AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

/// 거래처·품목만 있는 가게 (명세서 한 장으로 등록한 직후와 같음)
AppState noMenuState() => demoState()..menus.clear();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(WidgetTester tester, AppState s, Widget home) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(home: home)));
    await tester.pump();
  }

  group('초기 등록 완료 기준 (앱 상태)', () {
    test('거래처·재고 품목만 있으면 완료, 메뉴는 없어도 됨', () {
      final s = emptyState();
      expect(s.setupDoneCount, 0);
      expect(s.setupComplete, isFalse);
      final r = noMenuState();
      expect(r.menus, isEmpty);
      expect(r.setupDoneCount, AppState.setupRequiredCount);
      expect(r.setupComplete, isTrue);
      expect(r.setupMenusDone, isFalse);
    });
  });

  group('목록에 없는 재료 등록 (앱 상태)', () {
    test('이름·단위만으로 재고 0 품목을 만들고, 품목 관리에서 정보 입력 필요', () {
      final s = noMenuState();
      final n = s.items.length;
      final res = s.addIngredientFromMenu(' 공깃밥 ', '개');
      expect(res.error, isNull);
      expect(res.existed, isFalse);
      final x = s.itemById(res.id!)!;
      expect(s.items.length, n + 1);
      expect(x.name, '공깃밥');
      expect(x.unit, '개');
      expect(x.qty, 0);
      expect(x.safe, 0);
      expect(x.isLow, isFalse); // 안전재고 0이라 부족으로 잡지 않음
      expect(s.missingInfo(x), contains('안전재고'));
    });

    test('같은 이름이 있으면 새로 만들지 않고 그 품목, 빈 이름·이상한 단위는 막음', () {
      final s = noMenuState();
      final n = s.items.length;
      final same = s.addIngredientFromMenu('양 파', 'g');
      expect(same.existed, isTrue);
      expect(same.id, 'onion');
      expect(s.items.length, n);
      expect(s.addIngredientFromMenu('  ', '개').error, '재료 이름을 넣어 주세요.');
      expect(s.addIngredientFromMenu('공깃밥', 'kg').error, '단위를 골라 주세요.');
      expect(s.items.length, n);
    });

    test('저장 안 한 새 재료는 지우고, 레시피에 쓰이거나 재고가 생긴 품목은 남김', () {
      final s = noMenuState();
      final a = s.addIngredientFromMenu('공깃밥', '개').id!;
      final b = s.addIngredientFromMenu('김가루', 'g').id!;
      final c = s.addIngredientFromMenu('참기름', 'ml').id!;
      s.saveMenu(null, '주먹밥', '', [RecipeRow(id: 'r1', itemId: a, qty: 1, unit: '개')]);
      s.itemById(c)!.qty = 500;
      expect(s.discardMenuIngredients([a, b, c, 'tomato']), 1);
      expect(s.itemById(a), isNotNull); // 레시피에 쓰임
      expect(s.itemById(b), isNull);
      expect(s.itemById(c), isNotNull); // 재고가 있음
      expect(s.itemById('tomato'), isNotNull); // 원래 있던 품목 (재고가 있어서 남음)
    });
  });

  group('화면', () {
    // 12/12 홈 단순화: 위 메뉴 안내 줄은 빼고, 가운데 [메뉴] 칸 아래에서 [메뉴 등록]
    testWidgets('홈: 거래처·품목만 끝내면 우리 가게 카드, [메뉴] 칸을 누르면 아래에 [메뉴 등록] → 메뉴 추가', (tester) async {
      final s = noMenuState();
      await pump(tester, s, const MainShell());
      expect(find.text('초기 가게정보 등록'), findsNothing);
      expect(find.text('메뉴를 넣으면 재고가 저절로 빠져요'), findsNothing); // 안내 줄 없음
      expect(find.text('메뉴 등록'), findsNothing);
      expect(find.text('아직 등록한 메뉴가 없어요'), findsNothing);
      await tester.tap(find.text('등록하기 ›'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('메뉴 추가'), findsNothing); // 바로 넘어가지 않고 칸만 고름
      expect(find.text('아직 등록한 메뉴가 없어요'), findsOneWidget);
      expect(find.text('메뉴 등록'), findsOneWidget);
      await tester.tap(find.text('메뉴 등록'));
      await tester.pumpAndSettle();
      expect(find.text('+ 목록에 없는 재료'), findsOneWidget);
    });

    testWidgets('홈: 처음 가게는 초기 등록 0/2', (tester) async {
      await pump(tester, emptyState(), const MainShell());
      expect(find.text('초기 등록 0/2'), findsOneWidget);
      expect(find.text('초기 가게정보 등록'), findsOneWidget);
    });

    testWidgets('초기 등록 카드: 거래처·품목을 끝내면 메뉴 단계에 [직접 등록하기]와 선택 표시', (tester) async {
      await pump(tester, noMenuState(), const Scaffold(body: SingleChildScrollView(child: SetupCard())));
      expect(find.text('선택'), findsOneWidget);
      expect(find.text('직접 등록하기'), findsOneWidget);
      expect(find.text('앞 단계를 먼저 끝내 주세요'), findsNothing);
    });

    testWidgets('메뉴 추가: [+ 목록에 없는 재료]로 공깃밥을 넣고 저장', (tester) async {
      final s = noMenuState();
      await pump(tester, s, const MenuEditScreen());
      await tester.enterText(find.byType(TextField).first, '제육덮밥');
      await tester.tap(find.text('+ 목록에 없는 재료'));
      await tester.pumpAndSettle();
      expect(find.text('새 재료 등록'), findsOneWidget);
      // 빈 이름이면 창에 오류
      await tester.tap(find.text('등록'));
      await tester.pumpAndSettle();
      expect(find.text('재료 이름을 넣어 주세요.'), findsOneWidget);
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '공깃밥');
      await tester.tap(find.text('등록'));
      await tester.pumpAndSettle();
      expect(find.text('새 재료 등록'), findsNothing);
      expect(find.text('새로 등록'), findsOneWidget);
      final rice = s.items.singleWhere((x) => x.name == '공깃밥');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      final m = s.menus.singleWhere((m) => m.name == '제육덮밥');
      expect(m.recipe.map((r) => r.itemId), contains(rice.id));
      expect(m.recipe.singleWhere((r) => r.itemId == rice.id).unit, '개');
      expect(s.itemById(rice.id), isNotNull);
      expect(s.setupMenusDone, isTrue);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('메뉴 추가: 저장하지 않고 나가면 새로 만든 재료를 지움', (tester) async {
      final s = noMenuState();
      final n = s.items.length;
      await pump(
        tester,
        s,
        Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => const MenuEditScreen())),
              child: const Text('열기'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 목록에 없는 재료'));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '김가루');
      await tester.tap(find.text('g'));
      await tester.tap(find.text('등록'));
      await tester.pumpAndSettle();
      expect(s.items.length, n + 1);
      expect(s.items.last.unit, 'g');
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.text('열기'), findsOneWidget);
      expect(s.items.length, n);
      expect(s.items.any((x) => x.name == '김가루'), isFalse);
    });

    testWidgets('메뉴 추가: 이미 있는 이름이면 그 품목으로 넣고 새로 만들지 않음', (tester) async {
      final s = noMenuState();
      final n = s.items.length;
      await pump(tester, s, const MenuEditScreen());
      await tester.tap(find.text('+ 목록에 없는 재료'));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '양파');
      await tester.tap(find.text('등록'));
      await tester.pumpAndSettle();
      expect(s.items.length, n);
      expect(find.text('새로 등록'), findsNothing);
      expect(find.text('‘양파’은(는) 이미 있는 품목이라 그 품목으로 넣었어요.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
