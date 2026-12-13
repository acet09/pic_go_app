import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import 'invoice_ocr.dart';
import 'llm_service.dart';

/// 손글씨 명세표 (12/12): 휴대폰 글자 인식(ML Kit)이 품목·수량을 못 읽었을 때 AI(Gemini)가 읽음. 안내 창 없이 바로.
///  1. 사진을 Gemini에 보내 직접 읽음 (최대 [photoTimeout])
///  2. 그래도 못 찾았고 휴대폰이 읽은 글자가 있으면, 남은 시간이 [minLeftForText] 넘을 때만 글자를 정리 (예전 방식)
/// 전체 [budget] 안에 끝냄 (휴대폰 인식 1~2초 + AI 8초 ≈ 10초). 품목·수량을 못 찾으면 null
///
/// [knownNames] 이 가게 품목명 · [storeName] 가게 이름: 흘려 쓴 글씨를 등록 품목명으로 맞추는 힌트
/// 12/13: [orders] 최근 발주 내용 (AI 힌트) · [lineHint] 숫자 맞춰 보기([reconcileAmounts])에 쓸 품목별 발주 수량·평소 단가
/// [photo]·[text]는 테스트에서 바꿔 끼우는 용 (기본은 Gemini)
Future<InvoiceOcrResult?> readInvoiceWithAi(
  String path,
  InvoiceOcrResult r, {
  List<String> knownNames = const [],
  String storeName = '',
  List<String> orders = const [],
  InvoiceLineHint Function(OcrItem o)? lineHint,
  Duration budget = const Duration(milliseconds: 8500),
  Duration photoTimeout = const Duration(seconds: 8),
  Duration minLeftForText = const Duration(milliseconds: 2500),
  Future<String?> Function(Uint8List bytes, String mime, Duration timeout)? photo,
  Future<String?> Function(String text, Duration timeout)? text,
}) async {
  final sw = Stopwatch()..start();
  photo ??= (b, m, t) => LlmService.instance.readInvoicePhoto(b, m, knownNames: knownNames, storeName: storeName, orders: orders, timeout: t);
  text ??= (s, t) => LlmService.instance.structureInvoice(s, timeout: t, fast: true);

  String? answer;
  try {
    final bytes = await File(path).readAsBytes();
    // 너무 큰 사진(7MB 넘음)은 올리는 데만 오래 걸려서 보내지 않음 (앱 카메라 사진은 1~2MB 이하)
    if (bytes.length <= 7 * 1024 * 1024) {
      final t = budget - sw.elapsed;
      answer = await photo(bytes, imageMimeOf(path), t < photoTimeout ? t : photoTimeout);
    }
  } catch (_) {
    answer = null;
  }
  if (kDebugMode) debugPrint('손글씨 AI 사진 읽기 ${sw.elapsedMilliseconds}ms: ${answer?.replaceAll('\n', ' / ') ?? '답 없음'}');
  var items = answer == null ? <OcrItem>[] : parseAiInvoiceLines(answer);

  if (!items.any((o) => o.qty != null) && r.rawText.trim().isNotEmpty) {
    final left = budget - sw.elapsed;
    if (left >= minLeftForText) {
      final t = await text(r.rawText, left);
      final again = t == null ? <OcrItem>[] : parseAiInvoiceLines(t);
      if (again.any((o) => o.qty != null)) {
        items = again;
        answer = null; // 글자 정리 결과에는 거래처 줄이 없음
      }
    }
  }
  // 12/13: 수량 × 단가 = 금액이 되게 숫자 맞춰 보기 (AI 추가 호출 없음)
  items = reconcileAmounts(items, hint: lineHint);
  if (kDebugMode) debugPrint('손글씨 AI 끝 ${sw.elapsedMilliseconds}ms · 품목 ${items.length}개');
  if (!items.any((o) => o.qty != null)) return null;
  final h = answer == null ? null : parseAiInvoiceHeader(answer);
  return r.withItems(items, supplier: h?.supplier, supplierPhone: h?.phone, date: h?.date);
}
