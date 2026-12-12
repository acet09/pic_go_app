import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/main.dart';
import 'package:app_picgo/screens/setup_photo.dart';
import 'package:app_picgo/services/invoice_ocr.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  // 12/11 홈 개편: 홈은 상단 매장 카드 + '우리 가게' 카드(초기 등록 후). 스플래시·로그인은 Firebase가 필요해서
  // 시연 데이터를 넣은 앱 틀(MainShell)을 바로 띄운다.
  // 상단 카드는 현건 12/11 디자인: 사장님 인사·프로필 사진 대신 날짜 + 식당 이름 + 오늘 확인할 것 3개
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
    expect(s.setupComplete, isTrue);
    // 예전 프로필 카드 인사말은 없어짐
    expect(find.text('안녕하세요,'), findsNothing);
    expect(find.text('사장님'), findsNothing);
    // 상단 매장 카드: 회원 정보가 없으면 식당 이름 자리에 '우리 가게' + 아래 '우리 가게' 카드 제목 = 2곳
    expect(find.text('우리 가게'), findsNWidgets(2));
    // 상단 카드: 초기 등록이 끝났으면 오늘 확인할 것 칩 — 0이 아닌 것만 (12/13, 시연 처음엔 품절 임박만)
    expect(s.lowItems, isEmpty);
    expect(s.expectedDeliveries, isEmpty);
    expect(find.byKey(const ValueKey('home-chip-low')), findsNothing);
    expect(find.byKey(const ValueKey('home-chip-expected')), findsNothing);
    expect(find.text('품절 임박 ${s.soonOutMenuCount}'), findsOneWidget);
    expect(find.textContaining('초기 등록'), findsNothing);
    expect(find.text('재고'), findsOneWidget); // 하단 탭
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
