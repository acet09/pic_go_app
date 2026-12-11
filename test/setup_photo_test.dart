// 초기 가게정보 등록 카드 + [촬영으로 등록] 자동 테스트 (12/11)
// 실행: flutter test test/setup_photo_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/models/business.dart';
import 'package:app_picgo/screens/setup_card.dart';
import 'package:app_picgo/screens/setup_photo.dart';
import 'package:app_picgo/services/invoice_ocr.dart';
import 'package:app_picgo/state/app_state.dart';

AppState emptyState() => AppState()..setMarketRows([]);

AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

InvoiceOcrResult ocr(List<OcrItem> items, {String? supplier, String? biz}) =>
    InvoiceOcrResult(lineCount: 10, supplier: supplier, supplierBiz: biz, items: items, rawText: '');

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

    test('거래처 촬영에서 이어서 등록할 품목: 아직 없는 품목 줄만', () {
      final s = demoState();
      final r = ocr([
        OcrItem(name: '완숙토마토', qty: 2, unit: '박스'),
        OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg'),
      ]);
      expect([for (final o in newItemRows(s, r)) o.name], ['감자']);
      expect(newItemRows(s, ocr([OcrItem(name: '완숙토마토', qty: 2, unit: '박스')])), isEmpty);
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

    testWidgets('명세서로 품목 등록: 있는 품목은 등록됨, 고른 품목만 등록', (tester) async {
      final s = demoState();
      final before = s.items.length;
      final r = ocr([
        OcrItem(name: '완숙토마토', qty: 2, unit: '박스', spec: '5kg'),
        OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg'),
        OcrItem(name: '새우(냉동)', qty: 3, unit: '팩', spec: '500g'),
      ], supplier: '(주)한빛식자재');
      await pump(
        tester,
        s,
        Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => InvoiceItemsRegisterScreen(result: r))),
              child: const Text('열기'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('명세서로 품목 등록'), findsOneWidget);
      expect(find.text('읽은 품목 3개 · 등록할 품목을 고르세요'), findsOneWidget);
      expect(find.text('등록됨'), findsOneWidget);
      expect(find.text('선택한 2개 등록'), findsOneWidget);

      // 새우는 빼고 감자만
      await tester.tap(find.text('새우'));
      await tester.pump();
      expect(find.text('선택한 1개 등록'), findsOneWidget);
      await tester.tap(find.text('선택한 1개 등록'));
      await tester.pumpAndSettle();
      expect(s.items.length, before + 1);
      final potato = s.items.firstWhere((x) => x.name == '감자');
      expect(potato.qty, 0);
      expect(potato.supplierId, s.suppliers.firstWhere((Supplier x) => x.name == '한빛식자재').id);
      await tester.pump(const Duration(seconds: 5)); // 토스트가 사라질 때까지
    });

    testWidgets('거래처 촬영에서 이어서 열면: 방금 등록한 거래처가 미리 골라져 있고 품목에 연결', (tester) async {
      final s = emptyState();
      s.saveSupplier(null, '새벽농산', '010-0000-0000', '농산물');
      final sup = s.suppliers.single;
      final r = ocr([OcrItem(name: '감자', qty: 1, unit: '박스', spec: '10kg')], supplier: '(주)다른이름');
      await pump(
        tester,
        s,
        Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => Navigator.push(
                  ctx, MaterialPageRoute(builder: (_) => InvoiceItemsRegisterScreen(result: r, supplierId: sup.id))),
              child: const Text('열기'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text('새벽농산'), findsOneWidget); // 거래처 칸
      await tester.tap(find.text('선택한 1개 등록'));
      await tester.pumpAndSettle();
      expect(s.items.single.name, '감자');
      expect(s.items.single.supplierId, sup.id);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
