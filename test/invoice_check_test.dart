// 손글씨 명세표 인식률 높이기 (12/13): ① 최근 발주 내용을 AI 힌트로 ② 수량 × 단가 = 금액 맞춰 보기 (AI 추가 호출 없음)
// 실행: flutter test test/invoice_check_test.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/services/invoice_ai.dart';
import 'package:app_picgo/services/invoice_ocr.dart';
import 'package:app_picgo/services/llm_service.dart';
import 'package:app_picgo/state/app_state.dart';

OcrItem _o(String name, int? qty, int? price, int? amount, {String spec = '', String unit = ''}) =>
    OcrItem(name: name, qty: qty, spec: spec, unit: unit, price: price, amount: amount);

InvoiceLineHint _none(OcrItem o) => (orderedQty: null, usualPrice: null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AI 답의 금액 칸', () {
    test('6번째 칸을 금액으로 읽고, 5칸짜리 답도 그대로 읽음', () {
      final items = parseAiInvoiceLines('''
거래처 | 한빛식자재 | 02-123-4567 | 2026-12-12
양파 | 15kg | 망 | 2 | 23000 | 46,000
대파 | - | 단 | 3 | - | -
마늘 | 1kg | 봉 | 1 | 9000
''');
      expect([for (final o in items) o.name], ['양파', '대파', '마늘']);
      expect([for (final o in items) o.amount], [46000, null, null]);
      expect(items[2].price, 9000);
    });

    test('합계·공급가액·세액 줄은 품목이 아님', () {
      final items = parseAiInvoiceLines('양파 | - | 망 | 2 | 1000 | 2000\n합계 | - | - | - | - | 2000\n공급 가액 | - | - | - | - | 1800\n부가세 | - | - | - | - | 200');
      expect([for (final o in items) o.name], ['양파']);
    });
  });

  group('수량 × 단가 = 금액 맞춰 보기', () {
    OcrItem one(OcrItem o, [InvoiceLineHint Function(OcrItem o)? hint]) => reconcileAmounts([o], hint: hint).single;

    test('단가가 안 적혔으면 금액 ÷ 수량', () {
      final o = one(_o('양파', 2, null, 46000));
      expect((o.qty, o.price, o.amount), (2, 23000, 46000));
      expect(one(_o('양파', 3, null, 10000)).price, 3333);
    });

    test('수량을 못 읽었으면 금액 ÷ 단가 (나누어떨어질 때만)', () {
      expect(one(_o('무', null, 1200, 36000)).qty, 30);
      expect(one(_o('무', null, 1200, 36100)).qty, isNull);
    });

    test('수량이 숫자 한 자리만 틀리면 고침 ("5" → "6")', () {
      final o = one(_o('생크림', 5, 1200, 7200));
      expect((o.qty, o.price), (6, 1200));
    });

    test('단가가 숫자 한 자리만 틀리면 고침 ("1600" → "1500")', () {
      final o = one(_o('바질', 4, 1600, 6000));
      expect((o.qty, o.price), (4, 1500));
    });

    test('"3 × 12,000"인지 "30 × 1,200"인지 모르면 그대로 (사장님 확인)', () {
      final o = one(_o('무', 3, 1200, 36000), _none);
      expect((o.qty, o.price), (3, 1200));
    });

    test('발주 수량이 있으면 그걸로 고름 (무 30개 발주 → 수량 30)', () {
      final o = one(_o('무', 3, 1200, 36000), (o) => (orderedQty: 30, usualPrice: null));
      expect((o.qty, o.price), (30, 1200));
      final p = one(_o('무', 30, 120, 36000), (o) => (orderedQty: 30, usualPrice: null));
      expect((p.qty, p.price), (30, 1200));
    });

    test('발주가 없으면 평소 단가에 가까운 쪽 (평소 1,150원 → 30 × 1,200 / 평소 11,000원 → 3 × 12,000)', () {
      final a = one(_o('무', 3, 1200, 36000), (o) => (orderedQty: null, usualPrice: 1150));
      expect((a.qty, a.price), (30, 1200));
      final b = one(_o('무', 3, 1200, 36000), (o) => (orderedQty: null, usualPrice: 11000));
      expect((b.qty, b.price), (3, 12000));
    });

    test('이미 맞거나, 숫자가 많이 다르거나, 금액이 없거나, 덤이면 그대로', () {
      for (final x in [
        _o('양파', 2, 23000, 46000), // 맞음
        _o('양파', 3, 1000, 12345), // 안 나누어떨어짐
        _o('양파', 2, 1000, 57000), // 수량 57 · 단가 28,500: 둘 다 많이 다름
        _o('양파', 2, 1000, null), // 금액 없음
        _o('덤 깻잎', 1, 0, 0), // 덤
      ]) {
        final o = one(x);
        expect((o.qty, o.price, o.amount), (x.qty, x.price, x.amount), reason: '${x.name} ${x.qty} ${x.price} ${x.amount}');
      }
    });
  });

  group('최근 발주 내용을 AI 힌트로', () {
    test('발주가 없으면 프롬프트는 예전과 같음, 있으면 [최근 발주 내용]과 "애매할 때만 참고"', () {
      expect(LlmService.invoicePhotoPromptFor(const [], '', orders: const []), LlmService.invoicePhotoPrompt);
      final p = LlmService.invoicePhotoPromptFor(const [], '', orders: ['한빛식자재: 완숙토마토 50개, 양파 15kg', ' ']);
      expect(p, contains('[최근 발주 내용]'));
      expect(p, contains('- 한빛식자재: 완숙토마토 50개, 양파 15kg'));
      expect(p, contains('애매할 때만 참고'));
      expect(p, contains('발주와 달라도 적힌 대로'));
      expect(p.split('\n').where((l) => l.trim() == '-'), isEmpty);
      // 너무 길면 800자까지만
      final long = LlmService.invoicePhotoPromptFor(const [], '', orders: List.filled(50, '거래처: ${'품목 10개, ' * 5}'));
      expect(long.length, lessThan(LlmService.invoicePhotoPrompt.length + 1100));
    });

    test('입고 예정의 품목·수량을 명세서 말투로 (g은 kg, 거래처가 읽혔으면 그 거래처만)', () {
      final s = AppState()
        ..loadDemo()
        ..setMarketRows([]);
      s.expectedDeliveries = [];
      final a = s.suppliers.firstWhere((x) => x.id == 'supA');
      final b = s.suppliers.firstWhere((x) => x.id == 'supB');
      s.addOrder(a, [(s.itemById('tomato')!, 50), (s.itemById('onion')!, 15000)]);
      s.addOrder(b, [(s.itemById('pork')!, 3000)]);
      final all = s.aiOrderHints();
      expect(all, hasLength(2));
      expect(all, contains('${a.name}: ${s.itemById('tomato')!.name} 50개, ${s.itemById('onion')!.name} 15kg'));
      expect(all.first, startsWith(b.name)); // 최근 발주가 먼저
      expect(s.aiOrderHints(supplier: '(주) ${a.name}'), ['${a.name}: ${s.itemById('tomato')!.name} 50개, ${s.itemById('onion')!.name} 15kg']);
      expect(s.aiOrderHints(supplier: '모르는상회'), hasLength(2));

      // 숫자 맞춰 보기용: 양파 15,000g 발주 → 15kg 망 1개
      final h = s.invoiceLineHint(_o('양파', 3, 1000, 1000, spec: '15kg', unit: '망'));
      expect(h.orderedQty, 1);
      expect(s.invoiceLineHint(_o('처음 보는 품목', 1, 1000, 1000)).orderedQty, isNull);
    });
  });

  test('사진 읽기 결과에도 숫자 맞춰 보기가 들어감', () async {
    final dir = Directory.systemTemp.createTempSync('picgo_chk_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final jpg = '${dir.path}/invoice.jpg';
    File(jpg).writeAsBytesSync(Uint8List.fromList(List.filled(1000, 7)));
    final r = await readInvoiceWithAi(
      jpg,
      InvoiceOcrResult(lineCount: 0, items: const [], rawText: ''),
      lineHint: (o) => (orderedQty: o.name == '무' ? 30 : null, usualPrice: null),
      photo: (b, m, t) async => '거래처 | 새벽시장 | - | -\n무 | - | 개 | 3 | 1200 | 36000\n양파 | 15kg | 망 | 2 | - | 46000',
      text: (s, t) async => null,
    );
    expect([for (final o in r!.items) (o.name, o.qty, o.price)], [('무', 30, 1200), ('양파', 2, 23000)]);
  });
}
