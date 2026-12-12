// 숨은 명령 (12/12 시연용): 메뉴 추가에서 제목 오른쪽 보이지 않는 네모를 두 번 누르면 토마토 샐러드(이름 · 판매가 · 재료 5개)로 채움
// 실행: flutter test test/menu_demo_fill_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/screens/menu_screens.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> open(WidgetTester tester, AppState s) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: MenuEditScreen())));
    await tester.pump();
  }

  /// 제목 오른쪽 숨은 네모를 [times]번 누름 (2번 = 더블 탭)
  Future<void> press(WidgetTester tester, {int times = 2}) async {
    final box = find.byKey(const ValueKey('hidden-menu-demo'));
    for (var i = 0; i < times; i++) {
      await tester.tap(box);
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.pump(const Duration(milliseconds: 400)); // 더블 탭 대기 시간이 지나도록
  }

  String nameText(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField).first).controller!.text;

  /// 시연 가게에서 토마토 샐러드 메뉴만 뺀 상태 (새로 저장해 보려고)
  AppState demoWithoutSalad() {
    final s = AppState()
      ..loadDemo()
      ..setMarketRows([]);
    s.menus.removeWhere((m) => m.name == '토마토 샐러드');
    return s;
  }

  testWidgets('두 번 누르면 이름 · 판매가 · 재료 5개 (가게에 있는 품목으로) → [저장]', (tester) async {
    final s = demoWithoutSalad();
    final before = s.items.length;
    await open(tester, s);
    await press(tester);
    expect(nameText(tester), '토마토 샐러드');
    expect(find.widgetWithText(TextFormField, '9000'), findsOneWidget);
    expect(find.text('토마토 샐러드 레시피를 채웠어요'), findsOneWidget);
    expect(s.items.length, before); // 새 품목 안 만듦

    await tester.tap(find.text('저장'));
    await tester.pump();
    final m = s.menus.firstWhere((m) => m.name == '토마토 샐러드');
    expect(m.price, 9000);
    expect([for (final r in m.recipe) '${r.itemId} ${r.qty} ${r.unit}'],
        ['tomato 2.0 개', 'onion 50.0 g', 'basil 3.0 g', 'olive 15.0 ml', 'lemon 15.0 ml']);
    await tester.pump(const Duration(seconds: 5)); // 토스트가 사라질 때까지
  });

  testWidgets('한 번만 누르면 아무 일 없음 · 네모는 보이지 않고 제목 줄 높이도 그대로', (tester) async {
    final s = demoWithoutSalad();
    await open(tester, s);
    final box = find.byKey(const ValueKey('hidden-menu-demo'));
    expect(find.descendant(of: box, matching: find.byType(Text)), findsNothing);
    expect(tester.getSize(box).height, lessThanOrEqualTo(tester.getSize(find.text('메뉴 추가')).height));
    await press(tester, times: 1);
    expect(nameText(tester), '');
    // 메뉴명 칸을 오래 눌러도(예전 숨은 명령) 아무 일 없음
    final g = await tester.startGesture(tester.getCenter(find.byType(TextField).first));
    await tester.pump(const Duration(seconds: 6));
    await g.up();
    await tester.pump();
    expect(nameText(tester), '');
    expect(find.text('토마토 샐러드 레시피를 채웠어요'), findsNothing);
  });

  testWidgets('품목이 없는 가게: 재료 5개를 재고 0 새 품목으로 넣고, 저장 안 하고 나가면 지움', (tester) async {
    final s = AppState()..setMarketRows([]);
    s.items.clear();
    await open(tester, s);
    await press(tester);
    expect([for (final x in s.items) x.name], ['완숙토마토', '양파', '바질', '올리브오일', '레몬착즙원액']);
    expect(s.items.every((x) => x.qty == 0), isTrue);

    await tester.pumpWidget(const SizedBox()); // 화면 닫기 (저장 안 함)
    await tester.pump();
    expect(s.items, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('품목이 없는 가게: 채운 그대로 저장하면 메뉴와 재료가 남음', (tester) async {
    final s = AppState()..setMarketRows([]);
    s.items.clear();
    await open(tester, s);
    await press(tester);
    await tester.tap(find.text('저장'));
    await tester.pump();
    expect(s.menus.where((m) => m.name == '토마토 샐러드').single.recipe.length, 5);
    expect(s.items.length, 5);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('가게 품목이 레몬착즙원액이면 그 품목을 레몬 재료로 씀 (띄어쓰기 달라도)', (tester) async {
    final s = demoWithoutSalad();
    s.items.removeWhere((x) => x.id == 'lemon');
    final lemon = s.addIngredientFromMenu('레몬 착즙 원액', 'ml').id!;
    final before = s.items.length;
    await open(tester, s);
    await press(tester);
    expect(s.items.length, before); // 새 품목 안 만듦
    await tester.tap(find.text('저장'));
    await tester.pump();
    final m = s.menus.firstWhere((m) => m.name == '토마토 샐러드');
    expect(m.recipe.last.itemId, lemon);
    expect('${m.recipe.last.qty} ${m.recipe.last.unit}', '15.0 ml');
    await tester.pump(const Duration(seconds: 5));
  });
}
