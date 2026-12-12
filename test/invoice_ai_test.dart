// 손글씨 명세표 (12/12): 휴대폰 글자 인식이 품목·수량을 못 읽으면 사진을 AI(Gemini)가 직접 읽음. 안내 창 없이, 10초 안
// 실행: flutter test test/invoice_ai_test.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/services/invoice_ai.dart';
import 'package:app_picgo/services/invoice_ocr.dart';
import 'package:app_picgo/services/llm_service.dart';

const _answer = '''
거래처 | 한빛식자재 | 02-123-4567 | 2026-12-12
양파 | 15kg | 망 | 2 | 23000
대파 | - | 단 | 3 | -
덤 깻잎 | - | 봉 | 1 | 0
''';

InvoiceOcrResult _weak({String? supplier, String raw = ''}) =>
    InvoiceOcrResult(lineCount: 0, supplier: supplier, items: const [], rawText: raw);

void main() {
  late Directory dir;
  late String jpg;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('picgo_ai_');
    jpg = '${dir.path}/invoice.jpg';
    File(jpg).writeAsBytesSync(Uint8List.fromList(List.filled(1000, 7)));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('AI 답 읽기', () {
    test('첫 줄 거래처 | 상호 | 전화 | 날짜', () {
      final h = parseAiInvoiceHeader(_answer);
      expect(h.supplier, '한빛식자재');
      expect(h.phone, '02-123-4567');
      expect(h.date, '2026-12-12');
    });

    test('모르는 칸(-)·이상한 날짜·전화는 비움', () {
      final h = parseAiInvoiceHeader('거래처 | - | 몰라요 | 12월 12일\n양파 | - | 망 | 2 | -');
      expect(h.supplier, isNull);
      expect(h.phone, isNull);
      expect(h.date, isNull);
      expect(parseAiInvoiceHeader('양파 | - | 망 | 2 | -').supplier, isNull);
    });

    test('거래처 줄은 품목에 안 들어감', () {
      final items = parseAiInvoiceLines(_answer);
      expect([for (final o in items) o.name], ['양파', '대파', '덤 깻잎']);
      expect(items[0].qty, 2);
      expect(items[0].spec, '15kg');
      expect(items[0].price, 23000);
      expect(items[1].price, isNull);
      expect(items[2].isFree, isTrue);
    });

    // 12/12 측정에서 실제로 나온 답 모양: '거래처' 글자 빠진 첫 줄 · 한 글자 품목 · 숫자로 시작하는 품목명 · 번호 매김
    test('AI 답 모양이 조금 달라도 품목만 정확히', () {
      const answer = '''
새벽시장 | 새벽시장 | 031-317-3225 | 2026-12-10
1. 무 | - | 개 | 30 | 1200
2) 700 목걸이 명찰 | - | 개 | 4000 | 300
- 양배추 | - | 망 | 2 | -
''';
      final items = parseAiInvoiceLines(answer);
      expect([for (final o in items) o.name], ['무', '700 목걸이 명찰', '양배추']);
      expect([for (final o in items) o.qty], [30, 4000, 2]);
      final h = parseAiInvoiceHeader(answer);
      expect(h.supplier, '새벽시장');
      expect(h.phone, '031-317-3225');
      expect(h.date, '2026-12-10');
      // 읽은 게 없는 첫 줄(- | - | - | -)도 품목 아님
      expect(parseAiInvoiceLines('- | - | - | -\n베이컨 | - | - | - | -').map((o) => o.name), ['베이컨']);
    });

    test('사진 읽기 프롬프트: 연도 없는 날짜는 오늘 기준', () {
      final p = LlmService.invoicePhotoPromptFor(const [], '', today: DateTime(2026, 1, 3));
      expect(p, contains('오늘은 2026-01-03'));
    });

    test('사진 읽기 프롬프트: 이 가게 품목명·가게 이름을 함께 알려 줌 (흘려 쓴 글씨 맞추기)', () {
      final p = LlmService.invoicePhotoPromptFor(['완숙토마토', '양파', '양파', ' '], '토마토 샐러드');
      expect(p, startsWith(LlmService.invoicePhotoPrompt));
      expect(p, contains('[이 가게 품목명]\n완숙토마토, 양파'));
      expect(p, contains('"토마토 샐러드"은 물건을 받는 우리 가게 이름'));
      expect(LlmService.invoicePhotoPromptFor(const [], ''), LlmService.invoicePhotoPrompt);
      // 품목이 아주 많아도 2,000자 안
      final many = [for (var i = 0; i < 1000; i++) '품목$i'];
      expect(LlmService.invoicePhotoPromptFor(many, '').length, lessThan(LlmService.invoicePhotoPrompt.length + 2300));
    });

    test('사진 형식', () {
      expect(imageMimeOf('a/b.jpg'), 'image/jpeg');
      expect(imageMimeOf('a/b.PNG'), 'image/png');
      expect(imageMimeOf('a/b.heic'), 'image/heic');
    });

    test('AI가 읽은 거래처·날짜는 휴대폰이 못 읽은 칸에만', () {
      final r = InvoiceOcrResult(lineCount: 1, supplier: '다온축산', items: const [], rawText: '');
      final x = r.withItems(parseAiInvoiceLines(_answer), supplier: '한빛식자재', supplierPhone: '02-123-4567', date: '2026-12-12');
      expect(x.supplier, '다온축산');
      expect(x.supplierPhone, '02-123-4567');
      expect(x.date, '2026-12-12');
      expect(x.lineCount, 3);
    });
  });

  group('사진으로 읽기 (Gemini 대신 가짜)', () {
    test('사진을 보내 품목·거래처를 받음 (글자 정리는 안 부름)', () async {
      String? sentMime;
      var textCalls = 0;
      final r = await readInvoiceWithAi(
        jpg,
        _weak(raw: '양파 2'),
        photo: (b, m, t) async {
          sentMime = m;
          expect(b.length, 1000);
          expect(t, lessThanOrEqualTo(const Duration(seconds: 8)));
          return _answer;
        },
        text: (s, t) async {
          textCalls++;
          return null;
        },
      );
      expect(sentMime, 'image/jpeg');
      expect(textCalls, 0);
      expect(r, isNotNull);
      expect(r!.items.length, 3);
      expect(r.supplier, '한빛식자재');
      expect(r.lineCount, 3); // 휴대폰이 0줄 읽었어도 '못 읽음'으로 안 봄
    });

    test('사진으로 못 읽으면, 시간이 남았을 때만 읽은 글자를 정리', () async {
      final r = await readInvoiceWithAi(
        jpg,
        _weak(raw: '양파 15kg 망 2'),
        photo: (b, m, t) async => null,
        text: (s, t) async => '양파 | 15kg | 망 | 2 | -',
      );
      expect(r!.items.single.name, '양파');
      expect(r.supplier, isNull);
    });

    test('사진 읽기가 시간을 다 쓰면 글자 정리는 건너뛰고 실패 (전체 시간 안)', () async {
      var textCalls = 0;
      final sw = Stopwatch()..start();
      final r = await readInvoiceWithAi(
        jpg,
        _weak(raw: '양파 2'),
        budget: const Duration(milliseconds: 400),
        photoTimeout: const Duration(milliseconds: 300),
        minLeftForText: const Duration(milliseconds: 200),
        photo: (b, m, t) async {
          await Future<void>.delayed(t); // 시간 초과
          return null;
        },
        text: (s, t) async {
          textCalls++;
          return '양파 | - | 망 | 2 | -';
        },
      );
      expect(r, isNull);
      expect(textCalls, 0);
      expect(sw.elapsed, lessThan(const Duration(milliseconds: 600)));
    });

    test('수량을 하나도 못 읽으면 실패', () async {
      final r = await readInvoiceWithAi(
        jpg,
        _weak(),
        photo: (b, m, t) async => '거래처 | 한빛식자재 | - | -\n양파 | - | 망 | - | -',
        text: (s, t) async => null,
      );
      expect(r, isNull);
    });

    test('사진 파일이 없어도 멈추지 않음', () async {
      final r = await readInvoiceWithAi(
        '${dir.path}/none.jpg',
        _weak(raw: '양파 2'),
        photo: (b, m, t) async => _answer,
        text: (s, t) async => '양파 | - | 망 | 2 | -',
      );
      expect(r!.items.single.name, '양파');
    });
  });
}
