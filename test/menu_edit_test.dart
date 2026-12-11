// 메뉴 수정 화면: POS 상품명 칸 삭제 (12/11)
// 실행: flutter test test/menu_edit_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/screens/menu_screens.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppState> open(WidgetTester tester, {String? menuId}) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final s = AppState()
      ..loadDemo()
      ..setMarketRows([]);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(home: MenuEditScreen(menuId: menuId))));
    await tester.pump();
    return s;
  }

  testWidgets('POS 상품명 칸이 없다', (tester) async {
    await open(tester, menuId: 'm3');
    expect(find.text('메뉴명'), findsOneWidget);
    expect(find.textContaining('POS 상품명'), findsNothing);
  });

  testWidgets('이름만 저장하면 POS 별칭은 그대로', (tester) async {
    final s = await open(tester, menuId: 'm3');
    final before = s.menuById('m3')!.posAlias;
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(s.menuById('m3')!.posAlias, before);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('메뉴 이름을 바꾸면 옛 이름 대신 새 이름으로 POS 판매가 연결', (tester) async {
    final s = await open(tester, menuId: 'm3'); // 포크커틀렛 (별칭: 포크커틀렛, 포크 커틀렛, 돈가스)
    await tester.enterText(find.widgetWithText(TextField, '포크커틀렛'), '돈카츠');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    final m = s.menuById('m3')!;
    expect(m.name, '돈카츠');
    expect(s.menuForPos('돈카츠')?.id, 'm3');
    expect(s.menuForPos('돈가스')?.id, 'm3'); // 다른 별칭은 남김
    expect(s.menuForPos('포크커틀렛'), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('새 메뉴는 메뉴명으로 POS 판매가 연결', (tester) async {
    final s = await open(tester);
    await tester.enterText(find.byType(TextField).first, '감자수프');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(s.menuForPos('감자 수프')?.name, '감자수프');
    await tester.pump(const Duration(seconds: 5));
  });
}
