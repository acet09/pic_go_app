// 명세서로 한 번에 입고 자동 테스트 (12/11)
// 실행: flutter test test/intake_oneshot_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/main.dart';
import 'package:app_picgo/screens/setup_photo.dart';
import 'package:app_picgo/services/auth_service.dart';
import 'package:app_picgo/services/invoice_ocr.dart';
import 'package:app_picgo/state/app_state.dart';

const store = '픽고 샐러드키친';

/// 매장 이름이 있는 빈 앱 상태 (Firestore 없이 메모리에서만)
AppState storeState() => AppState()
  ..setMarketRows([])
  ..setMember(const Member(memberId: 'm1', userId: 'pick', email: '', phone: '', storeName: store));

InvoiceOcrResult invoice(List<OcrItem> items, {String supplier = '(주)한빛식자재', String? recipient = store, String? number}) =>
    InvoiceOcrResult(lineCount: 10, supplier: supplier, recipient: recipient, number: number, date: '2026-12-11', items: items, rawText: '');

List<OcrItem> vegetables() => [
      OcrItem(name: '토마토', qty: 2, unit: '박스', spec: '5kg'),
      OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg'),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('명세서로 한 번에 입고 (앱 상태)', () {
    test('우리 매장 명세서: 새 거래처·새 품목 자동 등록, 받은 수량 = 명세서 수량, [입고 확정]하면 재고에 들어감', () async {
      final s = storeState();
      await s.startIntakeFromOcr(invoice([...vegetables(), OcrItem(name: '품목명 확인 필요', qty: 3, unit: '망', spec: '15kg')]));
      expect(s.tab, AppState.tabIntake);
      expect(s.intakeStep, 1);
      expect([for (final x in s.suppliers) x.name], ['한빛식자재']);
      expect([for (final x in s.items) x.name], ['토마토', '감자']);
      expect(s.intakeNewSupplier?.name, '한빛식자재');
      expect(s.intakeNewItems.length, 2);
      expect(s.items.every((x) => x.qty == 0 && x.supplierId == s.suppliers.single.id), isTrue);
      // 12/12: 받은 양은 재고 단위(g)로 (토마토 5kg × 2 · 감자 10kg × 1). 이름을 못 읽은 줄은 등록하지 않고, 수량·단위도 비워 둠
      expect([for (final l in s.receipt.lines) l.actual], [10000, 10000, 0]);
      expect([for (final l in s.receipt.lines) l.shownUnit], ['kg', 'kg', 'g']);
      expect([for (final l in s.receipt.lines) l.invoiceText], ['5kg · 2박스', '10kg · 1박스', '15kg · 3망']);
      expect(s.receipt.lines[2].itemId, isNull);
      expect(s.receipt.lines[2].showUnit, ''); // 화면에는 '단위'

      // 이름 못 읽은 줄이 남아 있으면 확정 안 됨 → [제외]하면 확정
      expect(s.oneShotBlock, contains('품목명을 못 읽은 줄이 1개'));
      expect(s.approveIntake(), contains('등록되지 않은 품목'));
      s.setLineExcluded(2, true);
      expect(s.approveIntake(), contains('입고 승인 완료'));
      expect(s.intakeStep, 4);
      expect(s.items.firstWhere((x) => x.name == '토마토').qty, 10000); // 5kg × 2박스 = 10000g
      expect(s.items.firstWhere((x) => x.name == '감자').qty, 10000);
      expect(s.intakeHasNew, isFalse); // 확정한 뒤에는 자동 등록한 것도 그대로 둠
      expect(s.suppliers.length, 1);
    });

    test('이름 못 읽은 줄: 품목명·수량을 넣으면 같이 입고', () async {
      final s = storeState();
      await s.startIntakeFromOcr(invoice([OcrItem(name: '품목명 확인 필요', qty: 3, unit: '망', spec: '15kg')]));
      expect(s.items, isEmpty);
      expect(s.registerLineWithName(0, ' '), isNotNull);
      expect(s.registerLineWithName(0, '양파'), isNull);
      expect(s.items.single.name, '양파');
      expect(s.intakeNewItems.single.name, '양파');
      expect(s.items.single.unit, 'g'); // 규격(15kg)의 종류로
      expect(s.oneShotBlock, contains('양파')); // 수량을 아직 안 넣음
      s.setLineShowUnit(0, 'kg');
      s.setLineAmount(0, 45);
      expect(s.receipt.lines[0].expected, 45000); // 명세서 수량을 못 읽은 줄은 받은 양을 명세서 양으로
      expect(s.oneShotBlock, isNull);
      expect(s.approveIntake(), contains('입고 승인 완료'));
      expect(s.items.single.qty, 45000);
    });

    test('다른 가게 명세서: 확인 전에는 아무것도 등록하지 않고, [우리 매장이 맞아요] 뒤에 자동 준비', () async {
      final s = storeState();
      await s.startIntakeFromOcr(invoice(vegetables(), recipient: '다른식당'));
      expect(s.recipientBlock, isNotNull);
      expect(s.suppliers, isEmpty);
      expect(s.items, isEmpty);
      expect([for (final l in s.receipt.lines) l.actual], [0, 0]);
      s.confirmRecipient();
      expect(s.suppliers.single.name, '한빛식자재');
      expect(s.items.length, 2);
      expect([for (final l in s.receipt.lines) l.actual], [10000, 10000]); // 12/12: 재고 단위(g)로
    });

    test('입고 취소: 이번에 새로 등록한 거래처·품목만 지우고, 이미 있던 것과 재고는 그대로', () async {
      final s = storeState();
      s.autoRegisterInvoice(invoice([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], supplier: '새벽농산'));
      await s.startIntakeFromOcr(invoice([...vegetables(), OcrItem(name: '양파', qty: 1, unit: '망', spec: '15kg')]));
      expect([for (final x in s.items) x.name], ['감자', '토마토', '양파']);
      expect(s.intakeNewItems.map((x) => x.name), ['토마토', '양파']);
      s.cancelIntake();
      expect(s.intakeStep, 0);
      expect([for (final x in s.suppliers) x.name], ['새벽농산']);
      expect([for (final x in s.items) x.name], ['감자']);
      expect(s.items.single.qty, 0);
    });

    test('받은 수량 고치기: 덜 오면 받은 만큼, 수량 못 읽은 줄은 넣어야 확정', () async {
      final s = storeState();
      await s.startIntakeFromOcr(invoice([
        OcrItem(name: '토마토', qty: 2, unit: '박스', spec: '5kg'),
        OcrItem(name: '감자', qty: null, unit: '박스', spec: '10kg'),
      ]));
      s.setLineAmount(0, 5); // 5kg(1박스) 덜 옴
      expect(s.receipt.lines[0].diff, -5000);
      expect(s.oneShotBlock, contains('감자'));
      expect(s.receipt.lines[1].actual, 0);
      expect(s.receipt.lines[1].shownUnit, 'kg'); // 수량을 못 읽어도 박스 크기(10kg)로 단위를 고름
      s.setLineAmount(1, 30);
      expect(s.receipt.lines[1].expected, 30000); // 명세서 수량을 못 읽은 줄은 받은 양으로
      expect(s.oneShotBlock, isNull);
      expect(s.approveIntake(), contains('입고 승인 완료'));
      expect(s.items.firstWhere((x) => x.name == '토마토').qty, 5000);
      expect(s.items.firstWhere((x) => x.name == '감자').qty, 30000);
    });

    test('이미 입고한 명세서는 막고, 아무것도 새로 등록하지 않음', () async {
      final s = storeState();
      final r = invoice(vegetables(), number: 'A-001');
      await s.startIntakeFromOcr(r);
      expect(s.approveIntake(), contains('입고 승인 완료'));
      await s.startIntakeFromOcr(r);
      expect(s.duplicateBlock, contains('이미 입고한 명세표'));
      expect(s.intakeHasNew, isFalse);
      expect(s.items.length, 2);
    });

    // 12/12: 받은 양을 재고 단위로 들어도 명세서 금액·단가·부족 기록은 명세서 기준 그대로
    test('재고 단위로 받은 양: 금액·매입 단가는 명세서대로, 부족·품목 기록은 kg으로', () async {
      final s = storeState();
      await s.startIntakeFromOcr(invoice([OcrItem(name: '돼지등심', qty: 3, unit: '팩', spec: '1kg', price: 10000, amount: 30000)]));
      expect(s.receipt.lines.single.shownUnit, 'kg');
      s.setLineAmount(0, 2);
      expect(s.approveIntake(), contains('입고 승인 완료'));
      final rec = s.intakes.first;
      expect(rec.amount, 30000);
      expect(rec.items, ['돼지등심 2kg']);
      expect(rec.shortages, ['돼지등심 1kg 부족']);
      expect(s.items.single.qty, 2000);
      expect(s.items.single.unitCost, 10); // 10,000원 ÷ 1,000g
    });

    test('단위 바꾸기: kg ↔ g는 보여 주는 단위만, 새 품목은 다른 종류로 바꾸면 다시 등록', () async {
      final s = storeState();
      await s.startIntakeFromOcr(invoice([OcrItem(name: '달걀', qty: 2, unit: '판', spec: '30구'), OcrItem(name: '바질', qty: 2, unit: '팩', spec: '')]));
      expect(s.receipt.lines[0].actual, 60);
      expect(s.lineAmountUnits(s.receipt.lines[0]), AppState.amountUnits); // 새 품목은 모두
      s.setLineShowUnit(1, 'g');
      expect(s.items.firstWhere((x) => x.name == '바질').unit, 'g');
      expect(s.receipt.lines[1].actual, 2); // 보이던 숫자 그대로 (2팩 → 2g, 사장님이 고침)
      s.setLineAmount(1, 200);
      s.setLineShowUnit(1, 'kg');
      expect(s.receipt.lines[1].actual, 200);
      expect(s.approveIntake(), contains('입고 승인 완료'));
      expect(s.items.firstWhere((x) => x.name == '달걀').qty, 60);
      expect(s.items.firstWhere((x) => x.name == '바질').qty, 200);
    });

    test('[품목 추가]: 명세서에 없던 품목은 새로 등록(입고 취소하면 지움), 있던 품목은 더하고, 중복 확인에는 안 섞임', () async {
      final s = storeState();
      final r = invoice(vegetables(), number: 'A-002');
      await s.startIntakeFromOcr(r);
      final fp = AppState.receiptFingerprint(s.receipt);
      expect(s.addIntakeManualLine('양배추', 2, '개'), isNull);
      expect(s.addIntakeManualLine('토마토', 1, 'kg'), contains('이미 목록에 있어요'));
      expect(s.addIntakeManualLine(' ', 1, '개'), isNotNull);
      final l = s.receipt.lines.last;
      expect(l.manual, isTrue);
      expect(s.intakeNewItems.map((x) => x.name), ['토마토', '감자', '양배추']);
      expect(AppState.receiptFingerprint(s.receipt), fp);
      s.setLineAmount(s.receipt.lines.length - 1, 3);
      expect(l.diff, 0); // 직접 넣은 줄은 덜 옴·더 옴 없음
      expect(s.approveIntake(), contains('입고 승인 완료'));
      expect(s.items.firstWhere((x) => x.name == '양배추').qty, 3);
      expect(s.intakes.first.mismatchCount, 0);

      // 있던 품목 이름이면 그 품목에 더함 (kg → g)
      await s.startIntakeFromOcr(invoice([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], number: 'A-003'));
      expect(s.addIntakeManualLine('토 마 토', 1.5, 'kg'), isNull);
      expect(s.receipt.lines.last.actual, 1500);
      expect(s.addIntakeManualLine('양배추', 100, 'g'), contains('개 단위 품목'));
      expect(s.addIntakeManualLine('오이', 3, '개'), isNull);
      s.cancelIntake();
      expect(s.items.any((x) => x.name == '오이'), isFalse); // 입고 취소하면 직접 추가한 새 품목도 지움
      expect(s.items.firstWhere((x) => x.name == '토마토').qty, 10000);
    });
  });

  group('명세서로 한 번에 입고 (화면)', () {
    Finder inDialog(String t) => find.descendant(of: find.byType(AlertDialog), matching: find.text(t));

    /// 앱 틀(MainShell)의 탭에는 계속 움직이는 표시가 있어서 pumpAndSettle 대신 몇 프레임만 넘김
    test('품명 고치기: 새 품목은 이름만 바꾸고, 가게에 있는 이름이면 그 품목에 더함', () async {
      final s = storeState();
      await s.startIntakeFromOcr(invoice([OcrItem(name: '레몬착즙원액', qty: 2, unit: '병', spec: '1L')]));
      expect([for (final x in s.items) x.name], ['레몬착즙원액']);
      expect(s.renameIntakeLine(0, ' '), isNotNull);
      expect(s.renameIntakeLine(0, '레몬즙 원액'), isNull);
      expect([for (final x in s.items) x.name], ['레몬즙 원액']); // 새로 만든 품목은 다시 등록 (하나만)
      expect(s.intakeNewItems.single.name, '레몬즙 원액');
      expect(s.receipt.lines.single.actual, 2000); // 받은 양은 그대로 (2L)
      expect(s.receipt.lines.single.invoiceText, '1L · 2병'); // 명세서 글자도 그대로
      expect(s.approveIntake(), contains('입고 승인 완료'));
      expect(s.items.single.qty, 2000);

      // 가게에 이미 있는 이름(띄어쓰기 달라도)으로 고치면 새 품목을 지우고 그 품목에 연결
      final s2 = storeState();
      final egg = s2.addIngredientFromMenu('유정 란', '개').id!;
      await s2.startIntakeFromOcr(invoice([OcrItem(name: '달걀', qty: 30, unit: '개', spec: '')]));
      expect([for (final x in s2.items) x.name], ['유정 란', '달걀']);
      expect(s2.renameIntakeLine(0, '유정란'), isNull);
      expect([for (final x in s2.items) x.id], [egg]);
      expect(s2.intakeNewItems, isEmpty);
      expect(s2.approveIntake(), contains('입고 승인 완료'));
      expect(s2.itemById(egg)!.qty, 30);
    });

    test('품명 고치기: 있던 품목 줄은 이 줄만 다른 품목으로 (있던 품목은 그대로), 목록에 있는 품목 이름은 막음', () async {
      final s = storeState();
      final egg = s.addIngredientFromMenu('달걀', '개').id!;
      await s.startIntakeFromOcr(invoice([OcrItem(name: '달걀', qty: 30, unit: '개', spec: ''), ...vegetables()]));
      expect(s.receipt.lines[0].itemId, egg);
      expect(s.renameIntakeLine(0, '토마토'), contains('이미 목록에 있어요')); // 다른 줄이 쓰는 품목
      expect(s.renameIntakeLine(0, '유정란'), isNull);
      final x = s.itemById(s.receipt.lines[0].itemId!)!;
      expect(x.name, '유정란');
      expect(s.intakeNewItems.map((x) => x.name), contains('유정란'));
      expect(s.itemById(egg)!.name, '달걀'); // 있던 품목은 이름도 재고도 그대로
      s.cancelIntake(); // 입고 취소하면 새로 만든 '유정란'은 지움
      expect([for (final x in s.items) x.name], ['달걀']);
    });

    Future<void> frames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// 12/13: ✕ 대신 받은 양을 0으로 → [−] 자리 휴지통('빼기')
    Future<void> removeRow(WidgetTester tester, Finder stepper) async {
      await tester.tap(find.descendant(of: stepper, matching: find.byType(Text)));
      await frames(tester);
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '0');
      await tester.tap(inDialog('확인'));
      await frames(tester);
      expect(find.descendant(of: stepper, matching: find.byTooltip('줄이기')), findsNothing);
      await tester.tap(find.descendant(of: stepper, matching: find.byTooltip('빼기')));
      await frames(tester);
    }

    Future<AppState> openShell(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 3000);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      final s = storeState();
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: MainShell())));
      await tester.pump();
      return s;
    }

    testWidgets('한 화면: 자동으로 맞춘 받은 수량, [+]로 고치고 [입고 확정]하면 완료', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice(vegetables()));
      await frames(tester);
      expect(find.text('명세서로 한 번에 입고'), findsOneWidget);
      expect(find.text('STEP 2 / 3'), findsOneWidget);
      expect(find.text('명세서를 읽고 자동으로 맞췄어요'), findsOneWidget);
      expect(find.text('새로 등록: 거래처 한빛식자재, 품목 2개'), findsOneWidget);
      // 12/12: 초기 등록 결과 화면과 같은 모양 (거래처 칸 · 재고에 넣을 품목 · 명세서 줄 · 받은 양 kg)
      expect(find.text('거래처'), findsOneWidget);
      expect(find.text('새로 등록'), findsOneWidget);
      expect(find.text('수정'), findsOneWidget);
      expect(find.text('재고에 넣을 품목 2개'), findsOneWidget);
      expect(find.text('새 품목'), findsNWidgets(2));
      expect(find.text('명세서 5kg · 2박스'), findsOneWidget);
      expect(find.text('명세서 10kg · 1박스'), findsOneWidget);
      expect(find.text('kg'), findsNWidgets(2));
      expect(find.descendant(of: find.byType(AmountStepper), matching: find.text('10')), findsNWidgets(2));
      expect(find.text('확인할 것'), findsNothing);
      // [품목 추가]는 [입고 확정] 왼쪽, [입고 취소]는 아래
      expect(tester.getCenter(find.text('품목 추가')).dy, closeTo(tester.getCenter(find.text('입고 확정')).dy, 1));
      expect(tester.getCenter(find.text('입고 취소')).dy, greaterThan(tester.getCenter(find.text('입고 확정')).dy));

      await tester.tap(find.byTooltip('줄이기').first);
      await frames(tester);
      expect(find.text('1kg 덜 옴'), findsOneWidget);
      await tester.tap(find.byTooltip('늘리기').first);
      await tester.tap(find.byTooltip('늘리기').first);
      await frames(tester);
      expect(find.text('1kg 더 옴'), findsOneWidget);
      expect(find.text('확인할 것'), findsOneWidget); // 더 온 품목: 수령/반품
      await tester.tap(find.text('초과분 반품'));
      await frames(tester);

      await tester.ensureVisible(find.text('입고 확정'));
      await tester.tap(find.text('입고 확정'));
      await frames(tester);
      expect(find.text('입고 승인 완료'), findsOneWidget);
      expect(find.text('STEP 3 / 3'), findsOneWidget);
      expect(s.items.firstWhere((x) => x.name == '토마토').qty, 10000); // 더 온 1kg은 반품
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('아래 탭: [계속 보기]면 그대로, 입고 탭을 다시 누르면 묻지 않음, [입고 취소]면 지우고 이동', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice(vegetables()));
      await frames(tester);

      await tester.tap(find.text('재고'));
      await frames(tester);
      expect(find.text('입고를 취소할까요?'), findsOneWidget);
      await tester.tap(inDialog('계속 보기'));
      await frames(tester);
      expect(s.tab, AppState.tabIntake);

      await tester.tap(find.text('입고'));
      await frames(tester);
      expect(find.text('입고를 취소할까요?'), findsNothing);

      await tester.tap(find.text('재고'));
      await frames(tester);
      await tester.tap(inDialog('입고 취소'));
      await frames(tester);
      expect(s.tab, AppState.tabStock);
      expect(s.suppliers, isEmpty);
      expect(s.items, isEmpty);
      expect(s.intakeStep, 0);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('휴대폰 뒤로가기: 먼저 물어보고 [입고 취소]면 촬영 화면으로', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice(vegetables()));
      await frames(tester);

      await tester.binding.handlePopRoute();
      await frames(tester);
      expect(find.text('입고를 취소할까요?'), findsOneWidget);
      await tester.tap(inDialog('계속 보기'));
      await frames(tester);
      expect(find.text('명세서를 읽고 자동으로 맞췄어요'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await frames(tester);
      await tester.tap(inDialog('입고 취소'));
      await frames(tester);
      expect(s.tab, AppState.tabIntake);
      expect(s.intakeStep, 0);
      expect(find.text('입고명세표 촬영'), findsOneWidget);
      expect(s.items, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('화면의 [입고 취소]도 먼저 물어봄', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice(vegetables()));
      await frames(tester);
      await tester.ensureVisible(find.text('입고 취소'));
      await tester.tap(find.text('입고 취소'));
      await frames(tester);
      await tester.tap(inDialog('입고 취소'));
      await frames(tester);
      expect(s.intakeStep, 0);
      expect(s.items, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    Finder nameField(int i) => find.descendant(of: find.byKey(ValueKey('name-$i')), matching: find.byType(TextField));

    testWidgets('이름 못 읽은 줄: 목록에 빈 칸으로 → 품목명을 넣으면 등록, 다른 가게 명세서는 먼저 확인', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice([OcrItem(name: '품목명 확인 필요', qty: 3, unit: '망', spec: '15kg')], recipient: null));
      await frames(tester);
      expect(find.text('우리 매장 명세서가 맞나요?'), findsOneWidget);
      expect(s.items, isEmpty);
      await tester.tap(find.text('우리 매장이 맞아요'));
      await frames(tester);

      // 12/12: [확인할 것]으로 빼지 않고 받은 수량 목록에 품목명·수량·단위를 비운 줄로
      expect(find.text('확인할 것'), findsNothing);
      expect(find.text('못 읽음'), findsOneWidget);
      expect(find.text('직접 넣어 주세요'), findsOneWidget);
      expect(find.text('단위'), findsOneWidget);
      expect(find.text('품목명 확인 필요'), findsNothing);
      await tester.enterText(nameField(0), '양파');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await frames(tester);
      expect(s.items.single.name, '양파');
      expect(find.text('양파'), findsOneWidget);
      expect(find.text('새 품목'), findsOneWidget);
      expect(find.text('못 읽음'), findsNothing);

      // 수량을 안 넣고 확정하면 막음 → 단위를 kg으로, 받은 양 칸을 눌러 45 넣고 확정
      await tester.ensureVisible(find.text('입고 확정'));
      await tester.tap(find.text('입고 확정'));
      await frames(tester);
      expect(s.receiptApproved, isFalse);
      await tester.tap(find.byTooltip('단위 바꾸기'));
      await frames(tester);
      await tester.tap(find.text('kg').last);
      await frames(tester);
      await tester.tap(find.descendant(of: find.byType(AmountStepper), matching: find.text('0')));
      await frames(tester);
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '45');
      await tester.tap(inDialog('확인'));
      await frames(tester);
      expect(find.descendant(of: find.byType(AmountStepper), matching: find.text('45')), findsOneWidget);
      await tester.ensureVisible(find.text('입고 확정'));
      await tester.tap(find.text('입고 확정'));
      await frames(tester);
      expect(s.items.single.qty, 45000);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('단위 칸을 못 읽은 줄: 명세서 2 × 1L로 보이고 받은 양은 2L (ml로 바꿔 볼 수 있음)', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice([OcrItem(name: '올리브오일', qty: 2, unit: '', spec: '1L')]));
      await frames(tester);
      expect(find.text('명세서 2 × 1L'), findsOneWidget);
      expect(find.text('L'), findsOneWidget);
      expect(find.text('단위'), findsNothing);
      expect(find.text('확인할 것'), findsNothing);
      await tester.tap(find.byTooltip('단위 바꾸기'));
      await frames(tester);
      await tester.tap(find.text('ml').last);
      await frames(tester);
      expect(find.descendant(of: find.byType(AmountStepper), matching: find.text('2,000')), findsOneWidget);
      expect(s.items.single.unit, 'ml');
      await tester.ensureVisible(find.text('입고 확정'));
      await tester.tap(find.text('입고 확정'));
      await frames(tester);
      expect(s.items.single.qty, 2000);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('품명 옆 연필: 품명 고치기 창(지금 이름, 명세서 글자) → [바꾸기]하면 목록 이름이 바뀜', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice([OcrItem(name: '레몬착즙원액', qty: 2, unit: '병', spec: '1L')]));
      await frames(tester);
      expect(find.text('레몬착즙원액'), findsOneWidget);
      await tester.tap(find.byTooltip('품명 고치기'));
      await frames(tester);
      expect(find.text('품명 고치기'), findsOneWidget);
      final field = find.byKey(const ValueKey('rename-field'));
      expect(tester.widget<TextField>(field).controller!.text, '레몬착즙원액');
      expect(find.text('명세서에는 ‘레몬착즙원액’로 적혀 있어요'), findsOneWidget);
      await tester.enterText(field, '레몬즙 원액');
      await frames(tester);
      await tester.tap(find.text('바꾸기'));
      await frames(tester);
      expect(find.text('레몬즙 원액'), findsOneWidget);
      expect(find.text('새 품목'), findsOneWidget);
      expect(s.items.single.name, '레몬즙 원액');
      // 품명 글자를 눌러도 같은 창, [취소]면 그대로
      await tester.tap(find.text('레몬즙 원액'));
      await frames(tester);
      await tester.tap(find.text('취소'));
      await frames(tester);
      expect(s.items.single.name, '레몬즙 원액');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('줄마다 [단위▾]로 단위 바꾸기: 새 품목이면 품목 단위도 맞춤', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice([OcrItem(name: '바질', qty: 2, unit: '개', spec: '')]));
      await frames(tester);
      expect(find.text('명세서 2개'), findsOneWidget);
      expect(find.text('개'), findsOneWidget);
      expect(s.items.single.unit, '개');
      await tester.tap(find.byTooltip('단위 바꾸기'));
      await frames(tester);
      await tester.tap(find.text('kg').last);
      await frames(tester);
      expect(find.descendant(of: find.byType(AmountStepper), matching: find.text('2')), findsOneWidget);
      expect(find.text('kg'), findsOneWidget);
      expect(s.items.single.name, '바질');
      expect(s.items.single.unit, 'g'); // 새로 등록한 품목은 다시 등록해서 단위를 맞춤
      expect(s.intakeNewItems.single.name, '바질');
      await tester.ensureVisible(find.text('입고 확정'));
      await tester.tap(find.text('입고 확정'));
      await frames(tester);
      expect(s.items.single.qty, 2000);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('빼기(0에서 휴지통): 아래로 빠지고 [되돌리기], 뺀 새 품목은 확정 때 등록도 취소', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice(vegetables()));
      await frames(tester);
      expect(find.text('새로 등록: 거래처 한빛식자재, 품목 2개'), findsOneWidget);
      await removeRow(tester, find.byType(AmountStepper).last); // 감자
      expect(find.text('감자 · 제외'), findsOneWidget);
      expect(find.text('새로 등록: 거래처 한빛식자재, 품목 1개'), findsOneWidget);
      await tester.tap(find.text('되돌리기'));
      await frames(tester);
      expect(find.text('감자 · 제외'), findsNothing);
      expect(find.text('새로 등록: 거래처 한빛식자재, 품목 2개'), findsOneWidget);

      await removeRow(tester, find.byType(AmountStepper).last);
      expect(find.text('재고에 넣을 품목 1개'), findsOneWidget);
      await tester.ensureVisible(find.text('입고 확정'));
      await tester.tap(find.text('입고 확정'));
      await frames(tester);
      expect(s.receiptApproved, isTrue);
      expect([for (final x in s.items) x.name], ['토마토']); // 제외한 감자는 등록도 안 남음
      expect(s.items.single.qty, 10000);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('[품목 추가]: 창에서 이름·받은 양·단위 → 목록 맨 아래 "직접 추가", [입고 확정]하면 재고에', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice(vegetables()));
      await frames(tester);
      await tester.ensureVisible(find.text('품목 추가'));
      await tester.tap(find.text('품목 추가'));
      await frames(tester);
      await tester.enterText(find.byKey(const ValueKey('add-name')), '양배추');
      await tester.enterText(find.byKey(const ValueKey('add-qty')), '2');
      await tester.tap(inDialog('추가'));
      await frames(tester);
      expect(find.text('재고에 넣을 품목 3개'), findsOneWidget);
      expect(find.text('직접 추가'), findsOneWidget);
      expect(find.text('명세서에 없던 품목'), findsOneWidget);
      expect(tester.getTopLeft(find.text('양배추')).dy, greaterThan(tester.getTopLeft(find.text('감자')).dy));
      await tester.ensureVisible(find.text('입고 확정'));
      await tester.tap(find.text('입고 확정'));
      await frames(tester);
      expect(s.receiptApproved, isTrue);
      expect(s.items.firstWhere((x) => x.name == '양배추').qty, 2);
      await tester.pump(const Duration(seconds: 5));
    });

    // 12/12: [이 수량도 재고에 넣기] 버튼을 없애고 [확인 완료]가 바로 재고에 넣음 (입고 탭을 거치지 않음)
    testWidgets('초기 등록 결과 [확인 완료]: 바로 재고에 넣고, 같은 명세서를 입고 탭에서 다시 읽으면 중복으로 막음', (tester) async {
      final s = await openShell(tester);
      final r = invoice(vegetables());
      openInvoiceAutoResult(MainShell.navKey.currentContext!, r, s.autoRegisterInvoice(r));
      await frames(tester);
      expect(find.text('이 수량도 재고에 넣기 (첫 입고)'), findsNothing);
      await tester.ensureVisible(find.text('확인 완료'));
      await tester.tap(find.text('확인 완료'));
      await frames(tester);
      expect(find.text('명세서 등록을 취소할까요?'), findsNothing);
      expect(find.text('명세서로 한 번에 등록'), findsNothing);
      expect(s.tab, AppState.tabHome); // 입고 탭으로 가지 않음
      expect(s.items.firstWhere((x) => x.name == '토마토').qty, 10000);
      expect(s.items.firstWhere((x) => x.name == '감자').qty, 10000);
      expect(s.intakes.length, 1);

      await s.startIntakeFromOcr(r);
      expect(s.duplicateBlock, isNotNull);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
