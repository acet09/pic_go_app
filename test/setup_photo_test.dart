// 초기 가게정보 등록 카드 + [촬영으로 등록] 자동 테스트 (12/11)
// 실행: flutter test test/setup_photo_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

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
      expect(find.text('앞 단계를 먼저 끝내 주세요'), findsNWidgets(2));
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
      expect(find.text('등록한 재고 품목 2개 · 현재 재고 0으로 시작'), findsOneWidget);
      expect(find.text('확인이 필요해서 등록 안 한 줄 1개'), findsOneWidget);

      // 잘못 읽힌 품목 지우기
      await tester.tap(find.byTooltip('삭제').first);
      await tester.pumpAndSettle();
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
      expect(find.text('이미 있는 품목 1개(완숙토마토)는 건너뛰었어요.'), findsOneWidget);
      expect(find.text('5kg · 1박스 · 이미 있는 ‘완숙토마토’와 비슷해요'), findsOneWidget);
      await tester.tap(find.text('따로 등록'));
      await tester.pumpAndSettle();
      expect(s.items.last.name, '토마토');
      expect(s.items.last.supplierId, 'supA');
      expect(find.text('품목 1개를 등록했어요'), findsOneWidget);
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

    testWidgets('자동 등록 결과: [확인 완료]는 등록한 채로 닫힘', (tester) async {
      final s = emptyState();
      await openResult(tester, s, ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], supplier: '새벽농산'));
      await tester.tap(find.text('확인 완료'));
      await tester.pumpAndSettle();
      expect(find.text('명세서 등록을 취소할까요?'), findsNothing);
      expect(find.text('열기'), findsOneWidget);
      expect(s.suppliers.length, 1);
      expect(s.items.length, 1);
    });
  });
}
