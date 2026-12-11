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
      expect([for (final l in s.receipt.lines) l.actual], [2, 1, 3]);
      expect(s.receipt.lines[2].itemId, isNull); // 이름을 못 읽은 줄은 등록하지 않음

      // 이름 못 읽은 줄이 남아 있으면 확정 안 됨 → [제외]하면 확정
      expect(s.approveIntake(), contains('등록되지 않은 품목'));
      s.setLineExcluded(2, true);
      expect(s.approveIntake(), contains('입고 승인 완료'));
      expect(s.intakeStep, 4);
      expect(s.items.firstWhere((x) => x.name == '토마토').qty, 10000); // 5kg × 2박스 = 10000g
      expect(s.items.firstWhere((x) => x.name == '감자').qty, 10000);
      expect(s.intakeHasNew, isFalse); // 확정한 뒤에는 자동 등록한 것도 그대로 둠
      expect(s.suppliers.length, 1);
    });

    test('이름 못 읽은 줄: [이름 넣기]로 등록하면 같이 입고', () async {
      final s = storeState();
      await s.startIntakeFromOcr(invoice([OcrItem(name: '품목명 확인 필요', qty: 3, unit: '망', spec: '15kg')]));
      expect(s.items, isEmpty);
      expect(s.registerLineWithName(0, ' '), isNotNull);
      expect(s.registerLineWithName(0, '양파'), isNull);
      expect(s.items.single.name, '양파');
      expect(s.intakeNewItems.single.name, '양파');
      expect(s.approveIntake(), contains('입고 승인 완료'));
      expect(s.items.single.qty, 45000); // 15kg × 3망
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
      expect([for (final l in s.receipt.lines) l.actual], [2, 1]);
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
      s.setLineReceived(0, 1); // 1박스 덜 옴
      expect(s.oneShotBlock, contains('감자'));
      expect(s.receipt.lines[1].actual, 0);
      s.setLineReceived(1, 3);
      expect(s.receipt.lines[1].expected, 3); // 명세서 수량을 못 읽은 줄은 받은 수량으로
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
  });

  group('명세서로 한 번에 입고 (화면)', () {
    Finder inDialog(String t) => find.descendant(of: find.byType(AlertDialog), matching: find.text(t));

    /// 앱 틀(MainShell)의 탭에는 계속 움직이는 표시가 있어서 pumpAndSettle 대신 몇 프레임만 넘김
    Future<void> frames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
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
      expect(find.text('새 품목'), findsNWidgets(2));
      expect(find.text('명세서 2박스 · 재고 +10,000g'), findsOneWidget);
      expect(find.text('확인할 것'), findsNothing);

      await tester.tap(find.byTooltip('하나 빼기').first);
      await frames(tester);
      expect(find.text('1박스 덜 옴'), findsOneWidget);
      await tester.tap(find.byTooltip('하나 더하기').first);
      await tester.tap(find.byTooltip('하나 더하기').first);
      await frames(tester);
      expect(find.text('1박스 더 옴'), findsOneWidget);
      expect(find.text('확인할 것'), findsOneWidget); // 더 온 품목: 수령/반품
      await tester.tap(find.text('초과분 반품'));
      await frames(tester);

      await tester.ensureVisible(find.text('입고 확정 (재고에 반영)'));
      await tester.tap(find.text('입고 확정 (재고에 반영)'));
      await frames(tester);
      expect(find.text('입고 승인 완료'), findsOneWidget);
      expect(find.text('STEP 3 / 3'), findsOneWidget);
      expect(s.items.firstWhere((x) => x.name == '토마토').qty, 10000); // 더 온 1박스는 반품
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

    testWidgets('이름 못 읽은 줄: [이름 넣기]로 등록, 다른 가게 명세서는 먼저 확인', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice([OcrItem(name: '품목명 확인 필요', qty: 3, unit: '망', spec: '15kg')], recipient: null));
      await frames(tester);
      expect(find.text('우리 매장 명세서가 맞나요?'), findsOneWidget);
      expect(s.items, isEmpty);
      await tester.tap(find.text('우리 매장이 맞아요'));
      await frames(tester);

      expect(find.text('확인할 것'), findsOneWidget);
      expect(find.text('품목명 확인 필요'), findsOneWidget);
      await tester.tap(find.text('이름 넣기'));
      await frames(tester);
      expect(find.text('명세서에서 읽은 내용: 15kg · 3망'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '양파');
      await tester.tap(find.text('등록'));
      await frames(tester);
      expect(s.items.single.name, '양파');
      expect(find.text('확인할 것'), findsNothing);
      expect(find.text('양파'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('단위 칸을 못 읽은 줄: "2 × 1L"로 보이고 [확인할 것]에서 단위를 고름', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice([OcrItem(name: '올리브오일', qty: 2, unit: '', spec: '1L')]));
      await frames(tester);
      expect(find.text('명세서 2 × 1L · 재고 +2,000ml'), findsOneWidget);
      expect(find.text('명세서에서 단위를 못 읽었어요 (규격 1L). 단위를 골라 주세요.'), findsOneWidget);
      await tester.tap(find.text('선택'));
      await frames(tester);
      await tester.tap(find.text('병').last);
      await frames(tester);
      expect(find.text('명세서 2병 · 재고 +2,000ml'), findsOneWidget);
      expect(find.text('확인할 것'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('이름·단위 둘 다 못 읽은 줄: "1 × 15kg"으로 보이고, 이름을 넣으면 단위를 고르게 함', (tester) async {
      final s = await openShell(tester);
      await s.startIntakeFromOcr(invoice([OcrItem(name: '품목명 확인 필요', qty: 1, unit: '', spec: '15kg', price: 18000, amount: 18000)]));
      await frames(tester);
      expect(find.text('1 × 15kg · 이름을 못 읽었어요'), findsOneWidget);
      await tester.tap(find.text('이름 넣기'));
      await frames(tester);
      expect(find.text('명세서에서 읽은 내용: 1 × 15kg'), findsOneWidget); // 기본 단위 g가 붙지 않음 ("15kg · 1g" 아님)
      await tester.enterText(find.byType(TextField), '양파');
      await tester.tap(find.text('등록'));
      await frames(tester);
      expect(s.items.single.name, '양파');
      expect(find.text('명세서 1 × 15kg · 재고 +15,000g'), findsOneWidget);
      expect(find.text('명세서에서 단위를 못 읽었어요 (규격 15kg). 단위를 골라 주세요.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('초기 등록 결과 [이 수량도 재고에 넣기 (첫 입고)]: 등록은 그대로 두고 입고 한 화면으로', (tester) async {
      final s = await openShell(tester);
      final r = invoice(vegetables());
      openInvoiceAutoResult(MainShell.navKey.currentContext!, r, s.autoRegisterInvoice(r));
      await frames(tester);
      await tester.ensureVisible(find.text('이 수량도 재고에 넣기 (첫 입고)'));
      await tester.tap(find.text('이 수량도 재고에 넣기 (첫 입고)'));
      await frames(tester);
      expect(find.text('명세서 등록을 취소할까요?'), findsNothing);
      expect(find.text('명세서로 한 번에 등록'), findsNothing);
      expect(s.tab, AppState.tabIntake);
      expect(find.text('명세서를 읽고 자동으로 맞췄어요'), findsOneWidget);
      expect(find.text('이미 등록됨'), findsOneWidget);
      expect(s.intakeHasNew, isFalse); // 초기 등록에서 등록한 것이라 입고를 취소해도 지우지 않음
      expect(s.items.every((x) => x.qty == 0), isTrue);

      await tester.ensureVisible(find.text('입고 확정 (재고에 반영)'));
      await tester.tap(find.text('입고 확정 (재고에 반영)'));
      await frames(tester);
      expect(s.items.firstWhere((x) => x.name == '토마토').qty, 10000);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
