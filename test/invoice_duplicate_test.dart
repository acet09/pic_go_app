// 같은 명세서 다시 넣기 막기 (12/12)
// 사진으로 등록: 읽자마자 이미 입고한 명세서인지 보고, 같으면 [이미 입고한 명세서예요] 창만 띄우고 아무것도 등록하지 않음.
// 같은 명세서 = 같은 거래처 + (번호가 같거나, 날짜와 품목·수량이 같음). 품목 이름의 작은 읽기 차이(O/0·괄호·띄어쓰기·쉼표)는 무시
// 실행: flutter test test/invoice_duplicate_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/screens/setup_photo.dart';
import 'package:app_picgo/services/auth_service.dart';
import 'package:app_picgo/services/invoice_ocr.dart';
import 'package:app_picgo/state/app_state.dart';

const store = '픽고 샐러드키친';

AppState emptyState() => AppState()
  ..setMarketRows([])
  ..setMember(const Member(memberId: 'm1', userId: 'pick', email: '', phone: '', storeName: store));

/// 에뮬레이터의 다온축산 명세서 (명세표 번호 2026-1127-21, 2026년 11월 27일)
InvoiceOcrResult daon({String? number, String? date, String cream = '생크림(동물성) 1,000ml', String supplier = '(주)다온축산'}) =>
    InvoiceOcrResult(
      lineCount: 20,
      supplier: supplier,
      supplierBiz: '234-56-78901',
      supplierPhone: '031-000-0000',
      recipient: store,
      date: date,
      number: number,
      items: [
        OcrItem(name: '돼지등심(돈가스용) 1kg', qty: 3, unit: '팩', price: 13000),
        OcrItem(name: '베이컨(슬라이스) 1kg', qty: 1, unit: '팩', price: 15000),
        OcrItem(name: '달걀(특란) 30구', qty: 1, unit: '판', price: 9800),
        OcrItem(name: '무염버터 450g', qty: 2, unit: '개', price: 8500),
        OcrItem(name: cream, qty: 2, unit: '팩', price: 7000),
      ],
      rawText: '',
    );

/// 처음 사진으로 등록 → [확인 완료] (명세서 수량 그대로 재고에)
void registerOnce(AppState s, InvoiceOcrResult r) {
  final res = s.autoRegisterInvoice(r);
  final amounts = {for (final id in res.itemIds) id: (1.0, s.itemById(id)!.unit)};
  final out = s.applyInvoiceStock(r, res.supplierId, amounts, newIds: res.itemIds.toSet(), rows: res.rows);
  expect(out.error, isNull);
}

double stockSum(AppState s) => s.items.fold<double>(0, (a, x) => a + x.qty);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('명세서 요약 비교: 작은 읽기 차이는 무시', () {
    test('O/0 · 괄호 · 띄어쓰기 · 쉼표 · 3.0/3 · 순서가 달라도 같은 명세서', () {
      expect(AppState.sameFingerprint('생크림(동물성)1,00Oml|2|팩', '생크림(동물성)1,000ml|2|팩'), isTrue);
      expect(AppState.sameFingerprint('돼지등심(돈가스용)1kg|3|팩', '돼지등심 1kg|3.0|팩'), isTrue);
      expect(AppState.sameFingerprint('생크림1000ml|2|팩', '생크림1,000ml|2|팩'), isTrue);
      expect(AppState.sameFingerprint('바질|2|팩;토마토|4|박스', '토마토|4|박스;바질|2|팩'), isTrue);
    });

    test('수량·단위·품목이 다르면 다른 명세서, 빈 요약은 같다고 보지 않음', () {
      expect(AppState.sameFingerprint('바질|2|팩', '바질|3|팩'), isFalse);
      expect(AppState.sameFingerprint('바질|2|팩', '바질|2|박스'), isFalse);
      expect(AppState.sameFingerprint('바질|2|팩', '바질|2|팩;토마토|1|박스'), isFalse);
      expect(AppState.sameFingerprint('', ''), isFalse);
    });

    test('영어 글자가 든 이름의 O는 그대로 (규격 숫자 안의 O만 0으로)', () {
      expect(AppState.sameFingerprint('OB맥주500ml|1|병', 'OB맥주5OOml|1|병'), isTrue);
      expect(AppState.sameFingerprint('OB맥주500ml|1|병', '0B맥주500ml|1|병'), isFalse);
    });
  });

  group('사진으로 읽은 명세서가 이미 입고한 명세서인지', () {
    test('번호가 같으면 같은 명세서 (이름 차이와 상관없이)', () {
      final s = emptyState();
      registerOnce(s, daon(number: '2026-1127-21', date: '2026-11-27', cream: '생크림(동물성) 1,00Oml'));
      final dup = s.invoiceDuplicate(daon(number: '2026-1127-21', date: '2026-11-27'));
      expect(dup, isNotNull);
      expect(dup!.supplier, '다온축산');
      expect(dup.invoiceNo, '2026-1127-21');
    });

    test('번호를 못 읽어도 날짜와 품목·수량이 같으면 같은 명세서 (12/12 에뮬레이터: 1,00Oml → 1,000ml)', () {
      final s = emptyState();
      registerOnce(s, daon(date: '2026-11-27', cream: '생크림(동물성) 1,00Oml'));
      final before = stockSum(s);
      final r = daon(date: '2026-11-27');
      expect(s.invoiceDuplicate(r), isNotNull);
      // [확인 완료]도 같은 기준으로 막음: 재고가 두 번 들어가지 않음
      final res = s.autoRegisterInvoice(r);
      final ids = [...res.itemIds, for (final x in res.skipped) x.id];
      final out = s.applyInvoiceStock(r, res.supplierId, {for (final id in ids) id: (1.0, s.itemById(id)!.unit)}, rows: res.rows);
      expect(out.error, contains('이미 입고한 명세서'));
      expect(stockSum(s), before);
    });

    test('거래처 이름을 바꿔 저장했어도 사업자번호가 같으면 같은 거래처로 봄', () {
      final s = emptyState();
      registerOnce(s, daon(number: '2026-1127-21', date: '2026-11-27'));
      final sup = s.suppliers.single;
      expect(s.saveSupplier(sup.id, '다온축산 본점', sup.phone, sup.businessType, sup.bizNumber, sup.orderDays), isNull);
      // 입고 기록에는 예전 이름('다온축산')이 남아 있음 → 명세서에서 읽은 이름으로도 맞춤
      expect(s.invoiceDuplicate(daon(number: '2026-1127-21', date: '2026-11-27')), isNotNull);
    });

    test('다른 명세서: 번호가 다르거나, 날짜가 다르거나, 수량이 다르면 막지 않음', () {
      final s = emptyState();
      registerOnce(s, daon(number: '2026-1127-21', date: '2026-11-27'));
      expect(s.invoiceDuplicate(daon(number: '2026-1204-03', date: '2026-12-04')), isNull);
      expect(s.invoiceDuplicate(daon(date: '2026-12-04')), isNull);
      final more = daon(date: '2026-11-27');
      final changed = InvoiceOcrResult(
          lineCount: more.lineCount,
          supplier: more.supplier,
          supplierBiz: more.supplierBiz,
          date: more.date,
          items: [for (final o in more.items) OcrItem(name: o.name, qty: (o.qty ?? 0) + 1, unit: o.unit)],
          rawText: '');
      expect(s.invoiceDuplicate(changed), isNull);
    });

    test('다른 거래처의 같은 번호는 막지 않음', () {
      final s = emptyState();
      registerOnce(s, daon(number: '2026-1127-21', date: '2026-11-27'));
      final other = InvoiceOcrResult(
          lineCount: 10,
          supplier: '(주)한빛식자재',
          supplierBiz: '123-45-67890',
          number: '2026-1127-21',
          date: '2026-11-27',
          items: [OcrItem(name: '양파', qty: 1, unit: '망', spec: '15kg')],
          rawText: '');
      expect(s.invoiceDuplicate(other), isNull);
    });

    test('번호도 날짜도 못 읽으면 같은 명세서로 보지 않음 (같은 주문을 다시 한 것일 수 있음)', () {
      final s = emptyState();
      registerOnce(s, daon());
      expect(s.invoiceDuplicate(daon()), isNull);
    });

    test('입고 탭에서도 이름의 작은 읽기 차이는 무시하고 중복으로 막음', () async {
      final s = emptyState();
      registerOnce(s, daon(date: '2026-11-27', cream: '생크림(동물성) 1,00Oml'));
      await s.startIntakeFromOcr(daon(date: '2026-11-27'));
      expect(s.duplicateBlock, contains('이미 입고한 명세표'));
    });
  });

  group('이미 입고한 명세서 창', () {
    Future<void> pumpDialog(WidgetTester tester, IntakeRecord rec, String? number) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: emptyState(),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(context: context, builder: (_) => DuplicateInvoiceDialog(record: rec, number: number)),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    IntakeRecord rec({String invoiceNo = '2026-1127-21'}) => IntakeRecord(
          invoiceNo: invoiceNo,
          supplier: '다온축산',
          date: '2026-11-27',
          lineCount: 5,
          mismatchCount: 0,
          shortages: const [],
          seconds: 0,
          time: DateTime(2026, 12, 12, 14, 52),
        );

    testWidgets('거래처 · 명세서 날짜·번호 · 재고에 넣은 때 · [확인]으로 닫힘', (tester) async {
      await pumpDialog(tester, rec(), '2026-1127-21');
      expect(find.text('이미 입고한 명세서예요'), findsOneWidget);
      expect(find.text('다온축산'), findsOneWidget);
      expect(find.text('11/27 · 번호 2026-1127-21'), findsOneWidget);
      expect(find.text('12/12 14:52'), findsOneWidget);
      expect(find.textContaining('같은 명세서는 두 번 넣지 않아요.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(find.text('이미 입고한 명세서예요'), findsNothing);
    });

    testWidgets('번호를 못 읽었고 앱이 붙인 번호(R-…)면 날짜만', (tester) async {
      await pumpDialog(tester, rec(invoiceNo: 'R-20261212-1452'), null);
      expect(find.text('11/27'), findsOneWidget);
      expect(find.textContaining('R-2026'), findsNothing);
    });
  });
}
