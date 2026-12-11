import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/main.dart';
import 'package:app_picgo/screens/setup_photo.dart';
import 'package:app_picgo/services/invoice_ocr.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  // 12/11 홈 개편: 홈은 프로필 카드 + '우리 가게' 카드(초기 등록 후). 스플래시·로그인은 Firebase가 필요해서
  // 시연 데이터를 넣은 앱 틀(MainShell)을 바로 띄운다.
  testWidgets('홈 화면과 하단 메뉴가 표시된다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final s = AppState()
      ..loadDemo()
      ..setMarketRows([]);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: MainShell())),
    );
    await tester.pump();
    expect(find.text('안녕하세요,'), findsOneWidget);
    expect(find.text('사장님'), findsOneWidget);
    expect(find.text('우리 가게'), findsOneWidget);
    expect(find.text('재고'), findsOneWidget);
  });

  // 명세서 자동 등록 결과 화면에서 아래 탭을 누르면 등록을 취소할지 먼저 물어본다
  testWidgets('명세서 등록 결과에서 아래 탭: [계속 보기]면 그대로, [등록 취소]면 지우고 탭 이동', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final s = AppState()..setMarketRows([]);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: MainShell())));
    await tester.pump();
    final r = InvoiceOcrResult(
        lineCount: 10, supplier: '(주)한빛식자재', items: [OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], rawText: '');
    final res = s.autoRegisterInvoice(r);
    openInvoiceAutoResult(MainShell.navKey.currentContext!, r, res);
    await tester.pumpAndSettle();
    expect(find.text('명세서로 한 번에 등록'), findsOneWidget);
    Finder inDialog(String t) => find.descendant(of: find.byType(AlertDialog), matching: find.text(t));

    await tester.tap(find.text('재고'));
    await tester.pumpAndSettle();
    expect(find.text('명세서 등록을 취소할까요?'), findsOneWidget);
    await tester.tap(inDialog('계속 보기'));
    await tester.pumpAndSettle();
    expect(find.text('명세서로 한 번에 등록'), findsOneWidget);
    expect(s.tab, AppState.tabHome);

    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    expect(find.text('명세서 등록을 취소할까요?'), findsOneWidget);
    await tester.tap(inDialog('계속 보기'));
    await tester.pumpAndSettle();
    expect(find.text('명세서로 한 번에 등록'), findsOneWidget);

    await tester.tap(find.text('재고'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog('등록 취소'));
    // 재고 탭에는 계속 움직이는 표시가 있어서 pumpAndSettle 대신 몇 프레임만 넘김
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('명세서로 한 번에 등록'), findsNothing);
    expect(s.tab, AppState.tabStock);
    expect(s.suppliers, isEmpty);
    expect(s.items, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('명세서 등록 결과에서 휴대폰 뒤로가기도 먼저 물어봄 (앱 틀 안)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final s = AppState()..setMarketRows([]);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: MainShell())));
    await tester.pump();
    final r = InvoiceOcrResult(lineCount: 10, supplier: '새벽농산', items: [OcrItem(name: '감자', qty: 1, unit: '박스')], rawText: '');
    openInvoiceAutoResult(MainShell.navKey.currentContext!, r, s.autoRegisterInvoice(r));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('명세서 등록을 취소할까요?'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('계속 보기')));
    await tester.pumpAndSettle();
    expect(find.text('명세서로 한 번에 등록'), findsOneWidget);
    expect(s.items.length, 1);
  });
}
