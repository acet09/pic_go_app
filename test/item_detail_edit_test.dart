// 재고 관리 › 품목 상세 (12/12 밤)
// - 품목 설정에 [품목명] 칸: 바꾸면 메뉴 레시피 · 정기 발주 · 발주 문자에도 새 이름 (모두 품목ID로 이어져 있음)
//   같은 이름(띄어쓰기 무시)이나 빈 이름이면 아무것도 저장하지 않음
// - 재고 변동 이력: 5줄 높이 상자 · 안에서 밀면 10줄씩 더 (5줄 이하면 상자 없이 그대로)
// 실행: flutter test test/item_detail_edit_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/screens/stock_screen.dart';
import 'package:app_picgo/state/app_state.dart';
import 'package:app_picgo/widgets/common.dart' show fmt;
import 'package:app_picgo/widgets/form_parts.dart' show TxRow;

AppState demo() => AppState()
  ..setMarketRows([])
  ..loadDemo();

Future<void> pump(WidgetTester tester, AppState s, Item item) async {
  tester.view.physicalSize = const Size(1080, 8000);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: s,
      child: MaterialApp(
        home: Scaffold(body: ItemDetail(item: item)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('품목 이름 바꾸기', () {
    test('메뉴 레시피는 품목ID로 이어져 새 이름이 그대로 · 같은 이름 · 빈 이름은 안 됨', () {
      final s = demo();
      final basil = s.itemById('basil')!;
      expect(s.renameItem(basil, '  스위트   바질 '), isNull);
      expect(basil.name, '스위트 바질'); // 앞뒤 · 겹친 띄어쓰기 정리
      final menu = s.menus.firstWhere((m) => m.name == '토마토 샐러드');
      expect([for (final r in menu.recipe) s.itemById(r.itemId)!.name], contains('스위트 바질'));

      expect(s.renameItem(basil, '완숙 토마토'), '같은 이름의 품목이 있습니다.'); // 띄어쓰기만 다른 다른 품목
      expect(s.renameItem(basil, '   '), '품목명을 입력하세요.');
      expect(basil.name, '스위트 바질');
      expect(s.renameItem(basil, '스위트바질'), isNull); // 자기 이름은 띄어쓰기만 바꿔도 됨
      expect(basil.name, '스위트바질');
    });

    testWidgets('[품목명] 고치고 [저장] → 제목까지 바뀜 / 같은 이름이면 다른 설정도 저장 안 함', (tester) async {
      final s = demo();
      final basil = s.itemById('basil')!;
      await pump(tester, s, basil);
      expect(find.text('바꾸면 메뉴 레시피 · 발주 문자에도 새 이름으로 나와요'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, '바질'), '스위트 바질');
      await tester.enterText(find.widgetWithText(TextField, fmt(basil.safe).replaceAll(',', '')), '200');
      await tester.tap(find.text('저장'));
      await tester.pump();
      expect(basil.name, '스위트 바질');
      expect(basil.safe, 200);
      expect(find.text('스위트 바질'), findsNWidgets(2)); // 제목 + 칸
      expect(find.text('저장되었습니다.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));

      await tester.enterText(find.widgetWithText(TextField, '스위트 바질'), '양파');
      await tester.enterText(find.widgetWithText(TextField, '200'), '300');
      await tester.tap(find.text('저장'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('같은 이름의 품목이 있습니다.'), findsOneWidget);
      expect(basil.name, '스위트 바질');
      expect(basil.safe, 200);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });
  });

  group('재고 변동 이력', () {
    testWidgets('5줄 높이 상자 · 안에서 밀어 올리면 10줄씩 더 · 끝까지', (tester) async {
      final s = demo();
      final tomato = s.itemById('tomato')!;
      final total = s.history.where((h) => h.itemId == 'tomato').length;
      expect(total, greaterThan(20));
      await pump(tester, s, tomato);
      expect(find.text('${fmt(total.toDouble())}건'), findsOneWidget);

      final list = find.byKey(const ValueKey('item-history-list'));
      expect(list, findsOneWidget);
      int count() => (tester.widget<ListView>(list).childrenDelegate as SliverChildBuilderDelegate).childCount!;
      // 상자 안에 다 들어온 줄은 5개
      int fullyVisible() {
        final box = tester.getRect(list);
        return find.descendant(of: list, matching: find.byType(TxRow)).evaluate().where((e) {
          final rb = e.renderObject! as RenderBox;
          final top = rb.localToGlobal(Offset.zero).dy;
          return top >= box.top - 0.5 && top + rb.size.height <= box.bottom + 0.5;
        }).length;
      }

      expect(fullyVisible(), 5);
      expect(count(), 10);

      // 밀어 올릴 때마다 끝에 가까워지면 10줄씩 더 → 결국 전부
      for (var i = 0; i < 40 && count() < total; i++) {
        await tester.drag(list, const Offset(0, -400));
        await tester.pump();
      }
      expect(count(), total);
      expect(fullyVisible(), lessThanOrEqualTo(6));
      expect(tester.takeException(), isNull);
    });

    testWidgets('5줄 이하면 상자 없이 그대로', (tester) async {
      final s = demo();
      final basil = s.itemById('basil')!;
      s.history.removeWhere((h) => h.itemId == 'basil');
      for (var i = 0; i < 3; i++) {
        s.history.add(
          HistoryEntry(itemId: 'basil', delta: -3, after: 100.0 - i * 3, reason: '테스트 $i', time: DateTime(2026, 12, 12, 9, i), kind: '판매'),
        );
      }
      await pump(tester, s, basil);
      expect(find.byKey(const ValueKey('item-history-list')), findsNothing);
      expect(find.text('3건'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        expect(find.text('테스트 $i'), findsOneWidget);
      }
    });
  });
}
