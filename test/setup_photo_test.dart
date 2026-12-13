// 초기 가게정보 등록 카드 + [촬영으로 등록] 자동 테스트 (12/11)
// 실행: flutter test test/setup_photo_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/screens/settings_screen.dart';
import 'package:app_picgo/screens/setup_card.dart';
import 'package:app_picgo/screens/setup_photo.dart';
import 'package:app_picgo/services/invoice_ocr.dart';
import 'package:app_picgo/state/app_state.dart';

AppState emptyState() => AppState()..setMarketRows([]);

AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

InvoiceOcrResult ocr(List<OcrItem> items, {String? supplier, String? biz, String? phone}) =>
    InvoiceOcrResult(lineCount: 10, supplier: supplier, supplierBiz: biz, supplierPhone: phone, items: items, rawText: '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('명세서 품목 → 등록할 이름·규격', () {
    test('괄호와 끝의 규격을 뺀 이름', () {
      final egg = OcrItem(name: '달걀(특란) 30구', qty: 2, unit: '판');
      expect(AppState.invoiceItemName(egg), '달걀');
      expect(AppState.invoiceItemSpec(egg), '30구');
      final basil = OcrItem(name: '바질 100g', qty: 3, unit: '팩');
      expect(AppState.invoiceItemName(basil), '바질');
      expect(AppState.invoiceItemSpec(basil), '100g');
      final onion = OcrItem(name: '양파', qty: 1, unit: '망', spec: '15kg');
      expect(AppState.invoiceItemName(onion), '양파');
      expect(AppState.invoiceItemSpec(onion), '15kg');
      // 12/12: 규격의 0을 영어 O로 읽은 이름 ("생크림 1,00Oml" → 생크림 / 1,000ml)
      final cream = OcrItem(name: '생크림 1,00Oml', qty: 2, unit: '팩');
      expect(AppState.invoiceItemName(cream), '생크림');
      expect(AppState.invoiceItemSpec(cream), '1,000ml');
    });

    test('0을 O로 읽은 명세서로 등록해도 이름은 생크림, 단위는 ml', () {
      final s = emptyState();
      s.autoRegisterInvoice(ocr([OcrItem(name: '생크림 1,00Oml', qty: 2, unit: '팩', price: 7000)], supplier: '다온축산'));
      final cream = s.items.single;
      expect(cream.name, '생크림');
      expect(cream.unit, 'ml');
    });

    test('공급자 상호 정리', () {
      expect(AppState.cleanSupplierName('(주)한빛식자재'), '한빛식자재');
      expect(AppState.cleanSupplierName('|다온축산'), '다온축산');
    });
  });

  group('명세서 공급자 전화번호', () {
    Rect at(double x, double y, [double w = 180]) => Rect.fromLTWH(x, y, w, 20);

    test('공급자 칸 전화번호만 (받는 쪽 번호·팩스 번호는 뺌)', () {
      final r = parseInvoiceLines([
        ('거 래 명 세 서', at(200, 10, 200)),
        ('공급받는자', at(10, 100, 50)),
        ('상호 픽고 샐러드키친', at(70, 100)),
        ('전화 010-9999-8888', at(70, 130)),
        ('공급자', at(300, 100, 50)),
        ('등록번호 123-45-67890', at(360, 70)),
        ('상호 (주)한빛식자재', at(360, 100)),
        ('전화 02-123-4567 팩스 02-123-4568', at(360, 130, 220)),
      ]);
      expect(r.supplier, contains('한빛식자재'));
      expect(r.supplierBiz, '123-45-67890');
      expect(r.supplierPhone, '02-123-4567');
    });

    test('번호가 따로 읽힌 칸: 왼쪽이 팩스면 건너뛰고 TEL 번호', () {
      final r = parseInvoiceLines([
        ('공급자', at(300, 100, 50)),
        ('상호 다온축산', at(360, 100)),
        ('팩스', at(360, 130, 40)),
        ('02-555-6666', at(410, 130, 120)),
        ('TEL', at(360, 160, 40)),
        ('031-777-8888', at(410, 160, 120)),
      ]);
      expect(r.supplierPhone, '031-777-8888');
    });

    test('붙여 쓴 휴대폰 번호도 읽고, 번호가 없으면 비움', () {
      final r = parseInvoiceLines([
        ('상호 새벽농산', at(360, 100)),
        ('H.P 01012345678', at(360, 130)),
      ]);
      expect(r.supplierPhone, '010-1234-5678');
      final none = parseInvoiceLines([
        ('상호 새벽농산', at(360, 100)),
        ('등록번호 123-45-67890', at(360, 130)),
        ('2026-12-11', at(360, 160)),
      ]);
      expect(none.supplierPhone, isNull);
    });
  });

  group('명세서 한 장으로 자동 등록', () {
    test('새 거래처(이름·사업자번호·전화번호)와 새 품목을 바로 등록, 이름 못 읽은 줄은 남김', () {
      final s = emptyState();
      final res = s.autoRegisterInvoice(ocr([
        OcrItem(name: '토마토', qty: 2, unit: '박스', spec: '5kg'),
        OcrItem(name: '달걀(특란) 30구', qty: 2, unit: '판'),
        OcrItem(name: '품목명 확인 필요', qty: 3, unit: '팩', spec: '15kg'),
      ], supplier: '(주)한빛식자재', biz: '123-45-67890', phone: '02-123-4567'));
      final sup = s.suppliers.single;
      expect(sup.name, '한빛식자재');
      expect(sup.bizNumber, '123-45-67890');
      expect(sup.phone, '02-123-4567');
      expect(sup.businessType, '식자재 도매');
      expect(res.supplierId, sup.id);
      expect(res.supplierAdded, isTrue);
      expect([for (final x in s.items) x.name], ['토마토', '달걀']);
      expect(s.items.every((x) => x.supplierId == sup.id && x.qty == 0 && x.needsReview), isTrue);
      expect(res.itemIds.length, 2);
      expect(res.unreadable.single.spec, '15kg');
      expect(s.setupSuppliersDone && s.setupItemsDone, isTrue); // ① ② 한 번에 완료
    });

    test('이미 있는 거래처는 그대로 쓰고, 같은 품목은 건너뛰고, 비슷한 품목은 남김', () {
      final s = demoState();
      final suppliers = s.suppliers.length;
      final items = s.items.length;
      final res = s.autoRegisterInvoice(ocr([
        OcrItem(name: '완숙토마토', qty: 2, unit: '박스'),
        OcrItem(name: '토마토', qty: 1, unit: '박스', spec: '5kg'),
        OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg'),
      ], supplier: '한빛식자재'));
      expect(s.suppliers.length, suppliers);
      expect(res.supplierId, 'supA');
      expect(res.supplierAdded, isFalse);
      expect(s.items.length, items + 1);
      expect(s.items.last.name, '감자');
      expect(s.items.last.supplierId, 'supA');
      expect([for (final x in res.skipped) x.name], ['완숙토마토']);
      expect(res.similar.single.$2.name, '완숙토마토');
    });

    test('등록 취소: 이번에 새로 등록한 거래처·품목만 지움', () {
      final s = emptyState();
      final res = s.autoRegisterInvoice(ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], supplier: '새벽농산'));
      expect(s.suppliers.length, 1);
      s.cancelInvoiceAutoRegister(res.itemIds, addedSupplierId: res.supplierId);
      expect(s.suppliers, isEmpty);
      expect(s.items, isEmpty);

      final d = demoState();
      final suppliers = d.suppliers.length;
      final items = d.items.length;
      final res2 = d.autoRegisterInvoice(ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], supplier: '한빛식자재'));
      d.cancelInvoiceAutoRegister(res2.itemIds, addedSupplierId: res2.supplierAdded ? res2.supplierId : null);
      expect(d.suppliers.length, suppliers); // 원래 있던 거래처는 그대로
      expect(d.items.length, items);
    });

    test('거래처 이름을 못 읽으면 거래처 없이 품목만 등록하고, 나중에 등록한 거래처에 연결', () {
      final s = emptyState();
      final res = s.autoRegisterInvoice(ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')]));
      expect(s.suppliers, isEmpty);
      expect(res.supplierId, isNull);
      expect(res.supplierError, isNotNull);
      expect(s.items.single.supplierId, '');
      s.saveSupplier(null, '새벽농산', '', '농산물');
      s.linkItemsToSupplier(res.itemIds, s.suppliers.single.id);
      expect(s.items.single.supplierId, s.suppliers.single.id);
    });
  });

  group('명세서 품목 한 번에 등록', () {
    test('현재 재고 0, 단위·안전재고·거래처 자동, 같은 이름은 한 번만', () {
      final s = emptyState();
      s.saveSupplier(null, '한빛식자재', '010-1111-2222', '식자재 도매');
      final sup = s.suppliers.single;
      final n = s.registerInvoiceItems([
        OcrItem(name: '토마토', qty: 2, unit: '박스', spec: '5kg'),
        OcrItem(name: '달걀(특란) 30구', qty: 2, unit: '판'),
        OcrItem(name: '토마토', qty: 1, unit: '박스', spec: '5kg'), // 같은 품목 두 줄
      ], sup.id);
      expect(n, 2);
      expect(s.items.length, 2);
      final tomato = s.items.firstWhere((x) => x.name == '토마토');
      expect(tomato.qty, 0);
      expect(tomato.unit, 'g');
      expect(tomato.safe, 3000); // 2박스 × 5,000g × 30%
      expect(tomato.supplierId, sup.id);
      expect(tomato.needsReview, isTrue);
      final egg = s.items.firstWhere((x) => x.name == '달걀');
      expect(egg.unit, '개');
      expect(egg.safe, 18); // 2판 × 30개 × 30%
    });

    test('이미 있는 품목은 건너뛴다', () {
      final s = demoState();
      final before = s.items.length;
      final known = OcrItem(name: '완숙토마토', qty: 1, unit: '박스');
      expect(s.registeredItemFor(known), isNotNull);
      expect(s.registerInvoiceItems([known], ''), 0);
      expect(s.items.length, before);
    });

    test('[따로 등록]: 비슷한 품목이 있어도 등록, 같은 이름은 건너뜀', () {
      final s = demoState();
      final tomato = OcrItem(name: '토마토', qty: 1, unit: '박스', spec: '5kg');
      expect(s.registeredItemFor(tomato)?.name, '완숙토마토');
      expect(s.registerInvoiceItems([tomato], ''), 0);
      expect(s.registerInvoiceItems([tomato], '', force: true), 1);
      expect(s.registerInvoiceItems([OcrItem(name: '양파', qty: 1, unit: '망')], '', force: true), 0);
    });

    test('거래처 찾기: 사업자번호가 같거나 이름이 같으면 같은 거래처', () {
      final s = emptyState();
      s.saveSupplier(null, '한빛식자재', '', '식자재 도매', '123-45-67890');
      expect(s.matchSupplier('1234567890', ''), isNotNull);
      expect(s.matchSupplier('', '(주)한빛식자재'), isNotNull);
      expect(s.matchSupplier('', '다온축산'), isNull);
    });
  });

  group('화면', () {
    Future<void> pump(WidgetTester tester, AppState s, Widget home) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(home: home)));
      await tester.pump();
    }

    testWidgets('새 거래처 등록: 명세서에서 읽은 전화번호가 미리 채워져 저장됨', (tester) async {
      final s = emptyState();
      await pump(tester, s, const SupplierEditScreen(initialName: '한빛식자재', initialPhone: '02-123-4567', backLabel: '홈'));
      expect(find.text('02-123-4567'), findsOneWidget);
      await tester.tap(find.text('선택해 주세요'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('식자재 도매').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('등록하기'));
      await tester.pumpAndSettle();
      expect(s.suppliers.single.phone, '02-123-4567');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('초기 등록 카드: 제목, 지금 단계에 [직접 등록하기]·[촬영으로 등록], [등록하기 ›] 없음', (tester) async {
      await pump(tester, emptyState(), const Scaffold(body: SingleChildScrollView(child: SetupCard())));
      expect(find.text('초기 가게정보 등록'), findsOneWidget);
      expect(find.text('직접 등록하기'), findsOneWidget);
      expect(find.text('촬영으로 등록'), findsOneWidget);
      expect(find.text('등록하기 ›'), findsNothing);
      expect(find.text('예시로 채우기'), findsNothing);
      // 12/12: 메뉴는 선택 단계라 잠겨 있어도 '앞 단계를…' 대신 안내 문구 + '선택' 표시
      expect(find.text('앞 단계를 먼저 끝내 주세요'), findsOneWidget);
      expect(find.text('선택'), findsOneWidget);
      expect(find.text('나중에 해도 돼요 · 넣으면 판매할 때 재고가 자동으로 빠져요'), findsOneWidget);
    });

    testWidgets('초기 등록 카드: 메뉴 단계는 [직접 등록하기]만', (tester) async {
      final s = demoState()..menus.clear();
      await pump(tester, s, const Scaffold(body: SingleChildScrollView(child: SetupCard())));
      expect(find.text('메뉴'), findsOneWidget);
      expect(find.text('직접 등록하기'), findsOneWidget);
      expect(find.text('촬영으로 등록'), findsNothing);
      expect(find.text('수정 ›'), findsNWidgets(2));
    });

    testWidgets('초기 등록 카드: 끝낸 재고 품목 [수정]은 재고 탭(재고 관리)으로', (tester) async {
      final s = demoState()..menus.clear();
      await pump(tester, s, const Scaffold(body: SingleChildScrollView(child: SetupCard())));
      await tester.tap(find.text('재고 품목'));
      await tester.pump();
      expect(s.tab, AppState.tabStock);
      expect(s.stockFilter, 'all');
      expect(find.text('품목 추가'), findsNothing); // 품목 추가 화면이 열리지 않음
    });

    /// 12/13: ✕ 대신 받은 양을 0으로 → [−] 자리 휴지통('빼기')
    Future<void> removeRow(WidgetTester tester, Finder stepper) async {
      await tester.tap(find.descendant(of: stepper, matching: find.byType(Text)));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '0');
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('확인')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: stepper, matching: find.byTooltip('빼기')));
      await tester.pumpAndSettle();
    }

    Future<void> openResult(WidgetTester tester, AppState s, InvoiceOcrResult r) async {
      final res = s.autoRegisterInvoice(r);
      await pump(
        tester,
        s,
        Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(onPressed: () => openInvoiceAutoResult(ctx, r, res), child: const Text('열기')),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    testWidgets('자동 등록 결과: 등록한 거래처·품목, 품목 삭제, 이름 넣고 등록', (tester) async {
      final s = emptyState();
      await openResult(
        tester,
        s,
        ocr([
          OcrItem(name: '토마토', qty: 2, unit: '박스', spec: '5kg'),
          OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg'),
          OcrItem(name: '품목명 확인 필요', qty: 3, unit: '망', spec: '15kg'),
        ], supplier: '(주)한빛식자재', biz: '123-45-67890', phone: '02-123-4567'),
      );
      expect(find.text('명세서로 한 번에 등록'), findsOneWidget);
      expect(find.text('거래처 1곳, 품목 2개를 등록했어요'), findsOneWidget);
      expect(find.text('새로 등록'), findsOneWidget);
      expect(find.text('한빛식자재'), findsOneWidget);
      expect(find.text('123-45-67890 · 02-123-4567 · 식자재 도매'), findsOneWidget);
      expect(find.text('재고에 넣을 품목 2개'), findsOneWidget);
      expect(find.text('명세서 5kg · 2박스'), findsOneWidget);
      expect(find.text('확인이 필요해서 등록 안 한 줄 1개'), findsOneWidget);

      // 잘못 읽힌 품목 지우기 (받은 양 0 → 휴지통)
      await removeRow(tester, find.byType(AmountStepper).first);
      expect([for (final x in s.items) x.name], ['감자']);
      expect(find.text('거래처 1곳, 품목 1개를 등록했어요'), findsOneWidget);

      // 이름을 못 읽은 줄: 이름 넣고 등록
      await tester.tap(find.text('이름 넣고 등록'));
      await tester.pumpAndSettle();
      expect(find.text('명세서에서 읽은 내용: 15kg · 3망'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '양파');
      await tester.tap(find.text('등록'));
      await tester.pumpAndSettle();
      final onion = s.items.firstWhere((x) => x.name == '양파');
      expect(onion.supplierId, s.suppliers.single.id);
      expect(onion.unit, 'g');
      expect(find.textContaining('확인이 필요해서'), findsNothing);
      expect(find.text('거래처 1곳, 품목 2개를 등록했어요'), findsOneWidget);

      await tester.tap(find.text('확인 완료'));
      await tester.pumpAndSettle();
      expect(find.text('열기'), findsOneWidget);
      // 이름을 넣고 등록한 줄도 명세서 수량이 재고로 들어감
      expect(s.items.firstWhere((x) => x.name == '감자').qty, 10000);
      expect(onion.qty, 45000);
      await tester.pump(const Duration(seconds: 5)); // 토스트가 사라질 때까지
    });

    testWidgets('자동 등록 결과: 이름·단위 둘 다 못 읽은 줄은 "1 × 15kg"으로 보임', (tester) async {
      final s = emptyState();
      await openResult(
        tester,
        s,
        ocr([
          OcrItem(name: '토마토', qty: 2, unit: '박스', spec: '5kg'),
          OcrItem(name: '품목명 확인 필요', qty: 1, unit: '', spec: '15kg'),
        ], supplier: '(주)한빛식자재'),
      );
      expect(find.text('1 × 15kg · 이름을 못 읽었어요'), findsOneWidget);
      await tester.tap(find.text('이름 넣고 등록'));
      await tester.pumpAndSettle();
      expect(find.text('명세서에서 읽은 내용: 1 × 15kg'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('자동 등록 결과: 이미 있는 거래처, 비슷한 품목은 [따로 등록]', (tester) async {
      final s = demoState();
      await openResult(
        tester,
        s,
        ocr([
          OcrItem(name: '완숙토마토', qty: 2, unit: '박스'),
          OcrItem(name: '토마토', qty: 1, unit: '박스', spec: '5kg'),
        ], supplier: '(주)한빛식자재'),
      );
      expect(find.text('새로 등록한 것이 없어요'), findsOneWidget);
      expect(find.text('이미 등록됨'), findsOneWidget);
      // 이름이 같은 있던 품목도 재고에 넣을 품목에 '있던 품목'으로 나옴
      expect(find.text('재고에 넣을 품목 1개'), findsOneWidget);
      expect(find.text('있던 품목'), findsOneWidget);
      expect(find.text('5kg · 1박스 · 이미 있는 ‘완숙토마토’와 비슷해요'), findsOneWidget);
      await tester.tap(find.text('따로 등록'));
      await tester.pumpAndSettle();
      expect(s.items.last.name, '토마토');
      expect(s.items.last.supplierId, 'supA');
      expect(find.text('품목 1개를 등록했어요'), findsOneWidget);
      expect(find.text('재고에 넣을 품목 2개'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('자동 등록 결과: 거래처 이름을 못 읽으면 [거래처 등록] → 등록한 거래처에 품목 연결', (tester) async {
      final s = emptyState();
      await openResult(tester, s, ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], phone: '010-2222-3333'));
      expect(find.text('명세서에서 거래처 이름을 읽지 못했어요.'), findsWidgets);
      await tester.tap(find.text('거래처 등록'));
      await tester.pumpAndSettle();
      expect(find.text('새 거래처 등록'), findsOneWidget);
      expect(find.text('010-2222-3333'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '새벽농산');
      await tester.tap(find.text('선택해 주세요'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('농산물').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('등록하기'));
      await tester.pumpAndSettle();
      expect(find.text('명세서로 한 번에 등록'), findsOneWidget);
      expect(find.text('새벽농산'), findsOneWidget);
      expect(s.items.single.supplierId, s.suppliers.single.id);
      await tester.pump(const Duration(seconds: 5));
    });
    Finder inDialog(String text) => find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

    testWidgets('자동 등록 결과: [등록 취소] → [계속 보기]면 그대로, ‹ 홈 → [등록 취소]면 모두 지우고 닫힘', (tester) async {
      final s = emptyState();
      await openResult(
        tester,
        s,
        ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg'), OcrItem(name: '토마토', qty: 2, unit: '박스', spec: '5kg')],
            supplier: '(주)한빛식자재'),
      );
      expect(s.suppliers.length, 1);
      expect(s.items.length, 2);

      await tester.tap(find.text('등록 취소'));
      await tester.pumpAndSettle();
      expect(find.text('명세서 등록을 취소할까요?'), findsOneWidget);
      expect(find.text('이번에 등록한 거래처 1곳(한빛식자재)과 품목 2개를 지워요. 이미 있던 거래처·품목은 그대로예요.'), findsOneWidget);
      await tester.tap(inDialog('계속 보기'));
      await tester.pumpAndSettle();
      expect(find.text('명세서로 한 번에 등록'), findsOneWidget);
      expect(s.items.length, 2);

      await tester.tap(find.text('← 홈'));
      await tester.pumpAndSettle();
      expect(find.text('명세서 등록을 취소할까요?'), findsOneWidget);
      await tester.tap(inDialog('등록 취소'));
      await tester.pumpAndSettle();
      expect(s.suppliers, isEmpty);
      expect(s.items, isEmpty);
      expect(find.text('열기'), findsOneWidget); // 결과 화면이 닫힘
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('자동 등록 결과: 휴대폰 뒤로가기도 먼저 물어봄', (tester) async {
      final s = emptyState();
      await openResult(tester, s, ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], supplier: '새벽농산'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('명세서 등록을 취소할까요?'), findsOneWidget);
      await tester.tap(inDialog('등록 취소'));
      await tester.pumpAndSettle();
      expect(s.suppliers, isEmpty);
      expect(s.items, isEmpty);
      expect(find.text('열기'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('자동 등록 결과: 새로 등록한 것이 없으면 뒤로가기로 바로 닫힘', (tester) async {
      final s = demoState();
      final items = s.items.length;
      await openResult(tester, s, ocr([OcrItem(name: '완숙토마토', qty: 2, unit: '박스')], supplier: '한빛식자재'));
      expect(find.text('새로 등록한 것이 없어요'), findsOneWidget);
      await tester.tap(find.text('← 홈'));
      await tester.pumpAndSettle();
      expect(find.text('명세서 등록을 취소할까요?'), findsNothing);
      expect(find.text('열기'), findsOneWidget);
      expect(s.items.length, items);
    });

    testWidgets('자동 등록 결과: [확인 완료]는 등록한 채로 닫히고 명세서 수량이 바로 재고에', (tester) async {
      final s = emptyState();
      await openResult(tester, s, ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], supplier: '새벽농산'));
      expect(find.text('이 수량도 재고에 넣기 (첫 입고)'), findsNothing);
      expect(find.text('누르면 위 수량이 바로 재고에 들어가요'), findsNothing); // 12/12: 안내 문구 뺌
      await tester.tap(find.text('확인 완료'));
      await tester.pumpAndSettle();
      expect(find.text('명세서 등록을 취소할까요?'), findsNothing);
      expect(find.text('열기'), findsOneWidget);
      expect(s.suppliers.length, 1);
      expect(s.items.single.qty, 10000);
      expect(s.intakes.single.supplier, '새벽농산');
      expect(find.text('품목 1개를 재고에 넣었어요.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    // 12/12: [확인 완료] 옆 [품목 추가]로 명세서에 없던 품목을 직접
    testWidgets('자동 등록 결과: [품목 추가] → 새 품목은 목록 맨 아래 "직접 추가", [확인 완료]하면 재고에', (tester) async {
      final s = emptyState();
      await openResult(tester, s, ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], supplier: '새벽농산'));
      expect(find.text('품목 추가'), findsOneWidget);
      // [품목 추가]가 [확인 완료] 왼쪽 같은 줄
      expect(tester.getCenter(find.text('품목 추가')).dy, closeTo(tester.getCenter(find.text('확인 완료')).dy, 1));
      expect(tester.getCenter(find.text('품목 추가')).dx, lessThan(tester.getCenter(find.text('확인 완료')).dx));
      await tester.ensureVisible(find.text('품목 추가'));
      await tester.tap(find.text('품목 추가'));
      await tester.pumpAndSettle();
      // 이름 없이 [추가]는 막음
      await tester.tap(find.text('추가'));
      await tester.pumpAndSettle();
      expect(find.text('품목명을 넣어 주세요.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('add-name')), '양배추');
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byTooltip('늘리기')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('추가'));
      await tester.pumpAndSettle();
      expect(find.text('재고에 넣을 품목 2개'), findsOneWidget);
      expect(find.text('직접 추가'), findsOneWidget);
      expect(find.text('명세서에 없던 품목'), findsOneWidget);
      expect(tester.getTopLeft(find.text('양배추')).dy, greaterThan(tester.getTopLeft(find.text('감자')).dy));
      await tester.ensureVisible(find.text('확인 완료'));
      await tester.tap(find.text('확인 완료'));
      await tester.pumpAndSettle();
      expect(s.items.firstWhere((x) => x.name == '양배추').qty, 2);
      expect(s.items.firstWhere((x) => x.name == '감자').qty, 10000);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('자동 등록 결과: [품목 추가]에 있던 품목 이름이면 새로 만들지 않고 그 품목에 더함, [등록 취소]면 직접 추가한 새 품목도 지움', (tester) async {
      final s = demoState();
      final onion = s.items.firstWhere((x) => x.name == '양파');
      final before = onion.qty;
      final count = s.items.length;
      await openResult(tester, s, ocr([OcrItem(name: '콜라비', qty: 2, unit: '개')], supplier: '새벽농산'));
      Future<void> add(String name, {String? unit}) async {
        await tester.ensureVisible(find.text('품목 추가'));
        await tester.tap(find.text('품목 추가'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const ValueKey('add-name')), name);
        if (unit != null) {
          await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byTooltip('단위 바꾸기')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(unit).last);
          await tester.pumpAndSettle();
        }
        await tester.enterText(find.byKey(const ValueKey('add-qty')), '2');
        await tester.tap(find.text('추가'));
        await tester.pumpAndSettle();
      }

      await add('양 파', unit: 'kg');
      expect(find.text('있던 품목에 더해요'), findsOneWidget);
      expect(s.items.length, count + 1); // 콜라비만 새로
      await add('비트');
      expect(s.items.length, count + 2);
      await tester.ensureVisible(find.text('등록 취소'));
      await tester.tap(find.text('등록 취소'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('등록 취소')));
      await tester.pumpAndSettle();
      expect(s.items.length, count); // 콜라비·비트 지움
      expect(onion.qty, before);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('자동 등록 결과: 받은 양 [+][−]·직접 넣기·단위 바꾸기 후 [확인 완료]', (tester) async {
      final s = emptyState();
      await openResult(
        tester,
        s,
        ocr([
          OcrItem(name: '돼지등심', qty: 3, unit: '팩', spec: '1kg'),
          OcrItem(name: '무염버터', qty: 2, unit: '개', spec: '450g'),
          OcrItem(name: '생크림', qty: 4, unit: ''),
        ], supplier: '다온축산'),
      );
      Finder rowOf(String name) =>
          find.ancestor(of: find.text(name), matching: find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && w.padding == const EdgeInsets.symmetric(vertical: 7)));
      Finder inRow(String name, Finder f) => find.descendant(of: rowOf(name), matching: f);

      // 명세서 수량으로 미리 채움: 1kg × 3 → 3kg, 450g × 2 → 900g, 낱개 × 4 → 4개
      expect(inRow('돼지등심', find.text('3')), findsOneWidget);
      expect(inRow('돼지등심', find.text('kg')), findsOneWidget);
      expect(inRow('무염버터', find.text('900')), findsOneWidget);
      expect(inRow('생크림', find.text('4')), findsOneWidget);
      expect(inRow('생크림', find.text('개')), findsOneWidget);

      // [+] 한 번: 3kg → 4kg, 버터 [−] 한 번: 900g → 800g
      await tester.tap(inRow('돼지등심', find.byTooltip('늘리기')));
      await tester.tap(inRow('무염버터', find.byTooltip('줄이기')));
      await tester.pumpAndSettle();
      expect(inRow('돼지등심', find.text('4')), findsOneWidget);
      expect(inRow('무염버터', find.text('800')), findsOneWidget);

      // 숫자를 눌러 직접: 생크림 6개
      await tester.tap(inRow('생크림', find.text('4')));
      await tester.pumpAndSettle();
      expect(find.text('생크림 받은 양'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '6');
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(inRow('생크림', find.text('6')), findsOneWidget);

      // 단위 바꾸기: 버터 g → 개 (명세서 수량 2개)
      await tester.tap(inRow('무염버터', find.text('g')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('개').last);
      await tester.pumpAndSettle();
      expect(inRow('무염버터', find.text('2')), findsOneWidget);

      await tester.tap(find.text('확인 완료'));
      await tester.pumpAndSettle();
      Item item(String name) => s.items.firstWhere((x) => x.name == name);
      expect(item('돼지등심').qty, 4000);
      expect(item('돼지등심').unit, 'g');
      expect(item('돼지등심').safe, 1200); // 받은 양 4,000g의 30%
      expect(item('무염버터').unit, '개');
      expect(item('무염버터').qty, 2);
      expect(item('무염버터').safe, 1);
      expect(item('생크림').qty, 6);
      expect(s.history.where((h) => h.kind == '입고').length, 3);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('자동 등록 결과: 있던 품목 빼기는 이번 재고에서만 빼고 품목은 그대로', (tester) async {
      final s = demoState();
      final items = s.items.length;
      final onion = s.items.firstWhere((x) => x.name == '양파');
      final before = onion.qty;
      await openResult(tester, s, ocr([OcrItem(name: '양파', qty: 1, unit: '망', spec: '15kg')], supplier: '한빛식자재'));
      expect(find.text('있던 품목'), findsOneWidget);
      expect(find.byTooltip('빼기'), findsNothing); // 0이 아니면 휴지통 없음
      await removeRow(tester, find.byType(AmountStepper));
      expect(find.text('재고에 넣을 품목 없음'), findsOneWidget);
      expect(s.items.length, items);
      await tester.tap(find.text('확인 완료'));
      await tester.pumpAndSettle();
      expect(onion.qty, before);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('자동 등록 결과: 찍은 명세서 [크게 보기]', (tester) async {
      final s = emptyState();
      final r = ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], supplier: '새벽농산');
      final res = s.autoRegisterInvoice(r);
      await pump(
        tester,
        s,
        Scaffold(
          body: Builder(
            builder: (ctx) =>
                TextButton(onPressed: () => openInvoiceAutoResult(ctx, r, res, photo: 'no_such_photo.jpg'), child: const Text('열기')),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('찍은 명세서'), findsOneWidget);
      await tester.tap(find.text('크게 보기 ›'));
      await tester.pumpAndSettle();
      expect(find.text('두 손가락으로 벌려서 확대'), findsOneWidget);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(find.text('명세서로 한 번에 등록'), findsOneWidget);
    });
  });

  group('[확인 완료] 재고 넣기 (앱 상태)', () {
    test('받은 양 기본값: 1kg × 3 → 3kg, 450g × 2 → 900g, 낱개 × 4 → 4개, 못 읽으면 0', () {
      final s = emptyState();
      s.autoRegisterInvoice(ocr([
        OcrItem(name: '돼지등심', qty: 3, unit: '팩', spec: '1kg'),
        OcrItem(name: '무염버터', qty: 2, unit: '개', spec: '450g'),
        OcrItem(name: '생크림', qty: 4, unit: ''),
        OcrItem(name: '우유', qty: null, unit: '팩', spec: '1L'),
      ], supplier: '다온축산'));
      final rows = [
        OcrItem(name: '돼지등심', qty: 3, unit: '팩', spec: '1kg'),
        OcrItem(name: '무염버터', qty: 2, unit: '개', spec: '450g'),
        OcrItem(name: '생크림', qty: 4, unit: ''),
        OcrItem(name: '우유', qty: null, unit: '팩', spec: '1L'),
      ];
      expect([for (final (i, x) in s.items.indexed) s.invoiceDefaultAmount(rows[i], x)],
          [(3.0, 'kg'), (900.0, 'g'), (4.0, '개'), (0.0, 'ml')]);
    });

    test('재고에 넣고 입고 기록을 남김, 같은 명세서는 두 번 넣지 않음', () {
      final s = emptyState();
      final r = InvoiceOcrResult(
          lineCount: 10,
          supplier: '다온축산',
          date: '2026-12-12',
          items: [OcrItem(name: '베이컨', qty: 2, unit: '팩', spec: '1kg', price: 12000)],
          rawText: '');
      final res = s.autoRegisterInvoice(r);
      final id = res.itemIds.single;
      final out = s.applyInvoiceStock(r, res.supplierId, {id: (2.0, 'kg')}, newIds: {id}, rows: res.rows);
      expect(out.count, 1);
      final bacon = s.items.single;
      expect(bacon.qty, 2000);
      expect(bacon.lastReceived, '2026-12-12');
      expect(bacon.unitCost, 12); // 1kg 12,000원 → 1g 12원
      expect(s.intakes.single.date, '2026-12-12');
      expect(s.history.first.kind, '입고');

      final again = s.applyInvoiceStock(r, res.supplierId, {id: (2.0, 'kg')}, newIds: {id}, rows: res.rows);
      expect(again.error, contains('이미 입고한 명세서'));
      expect(bacon.qty, 2000);
    });

    test('있던 품목은 단위 종류를 바꾸지 않음 (g 품목에 개로 넣으면 건너뜀), 같은 종류는 환산', () {
      final s = demoState();
      final onion = s.items.firstWhere((x) => x.name == '양파'); // 시연 데이터: g 단위, 9,000g
      expect(onion.unit, 'g');
      final before = onion.qty;
      final r = ocr([OcrItem(name: '양파', qty: 1, unit: '망', spec: '15kg')], supplier: '한빛식자재');
      expect(AppState.amountUnitsFor(onion, isNew: false), ['g', 'kg']);
      expect(s.invoiceDefaultAmount(r.items.single, onion), (15.0, 'kg'));
      expect(s.applyInvoiceStock(r, 'supA', {onion.id: (3.0, '개')}).count, 0);
      expect(onion.unit, 'g');
      expect(s.applyInvoiceStock(r, 'supA', {onion.id: (1.5, 'kg')}).count, 1);
      expect(onion.qty, before + 1500);
    });
  });
}
