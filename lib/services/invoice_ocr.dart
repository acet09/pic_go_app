import 'dart:math' show log;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode, visibleForTesting;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// 명세표에서 찾은 품목 한 줄
class OcrItem {
  OcrItem({required this.name, required this.qty, this.spec = '', this.unit = '', this.price, this.amount});
  final String name; // 명세표에 적힌 품목명
  final int? qty; // 수량 (못 읽으면 null)
  final String spec; // 규격 (예: 15kg, 100g, 1,000ml)
  final String unit; // 명세표 단위 (예: 병, 망, 팩)
  final int? price; // 단가 (못 읽으면 null)
  final int? amount; // 금액 (못 읽으면 null)

  /// 덤·서비스 (0원): 단가나 금액이 0이거나, 품목명에 덤·서비스·증정·무상이 들어감
  bool get isFree => price == 0 || amount == 0 || RegExp(r'덤|서비스|증정|무상|무료').hasMatch(name);

  /// 규격을 앱 기본단위로: "15kg" → (g, 15000), "1,000ml" → (ml, 1000), "1L" → (ml, 1000), 없으면 (개, 1)
  ({String unit, double perPack}) get baseUnit {
    final spec = fixOcrZero(this.spec);
    final m = RegExp(r'([\d,.]+)\s*(kg|g|ml|l)', caseSensitive: false).firstMatch(spec.replaceAll(' ', ''));
    if (m == null) {
      // "30구", "30개", "10개입" → 1단위에 개 몇 개. 규격 없이 단위가 '판'이면 달걀 한 판 = 30개
      final c = RegExp(r'([\d,]+)\s*(구|개입|개|입)').firstMatch(spec.replaceAll(' ', ''));
      if (c != null) return (unit: '개', perPack: double.tryParse(c.group(1)!.replaceAll(',', '')) ?? 1);
      if (unit == '판') return (unit: '개', perPack: 30);
      return (unit: '개', perPack: 1);
    }
    final n = double.tryParse(m.group(1)!.replaceAll(',', '')) ?? 1;
    return switch (m.group(2)!.toLowerCase()) {
      'kg' => (unit: 'g', perPack: n * 1000),
      'g' => (unit: 'g', perPack: n),
      'l' => (unit: 'ml', perPack: n * 1000),
      _ => (unit: 'ml', perPack: n),
    };
  }
}

/// 글자 인식이 규격 숫자의 0을 영어 O로 읽은 것 바로잡기 ("생크림 1,00Oml" → "생크림 1,000ml", "1O0g" → "100g").
/// 숫자로 시작해 단위(kg·g·ml·L·구·개입·개·입)로 끝나는 부분만 고침 (품목 이름 속 영어 O는 그대로) (12/12)
String fixOcrZero(String s) => s.replaceAllMapped(
      RegExp(r'\d[\d,.Oo]*(?=\s*(?:kg|ml|g|l|구|개입|개|입)(?![A-Za-z]))', caseSensitive: false),
      (m) => m[0]!.replaceAll(RegExp('[Oo]'), '0'),
    );

/// 규격 칸이 없는 명세표("품목 및 규격" 한 칸)용: 품목명 끝의 규격을 꺼냄 ("바질 100g" → "100g", "달걀(특란) 30구" → "30구")
String specFromName(String name) {
  final m = RegExp(r'([\d,.]+\s*(?:kg|g|ml|l|L|구|개입))\s*$', caseSensitive: false).firstMatch(fixOcrZero(name.trim()));
  return m == null ? '' : m.group(1)!.replaceAll(' ', '');
}

/// 명세표 단위 + 규격 → (기본단위, 1단위에 기본단위 몇)
({String unit, double perPack}) baseUnitOf(String unit, String spec) {
  switch (unit.toLowerCase()) {
    case 'kg':
      return (unit: 'g', perPack: 1000);
    case 'g':
      return (unit: 'g', perPack: 1);
    case 'l':
      return (unit: 'ml', perPack: 1000);
    case 'ml':
      return (unit: 'ml', perPack: 1);
  }
  return OcrItem(name: '', qty: null, spec: spec, unit: unit).baseUnit;
}

/// 거래명세표 사진을 읽은 결과
class InvoiceOcrResult {
  InvoiceOcrResult(
      {required this.lineCount, this.supplier, this.supplierBiz, this.supplierPhone, this.recipient, this.date, this.number, required this.items, required this.rawText});
  final int lineCount;
  final String? supplier; // 공급자 상호
  final String? supplierBiz; // 공급자 등록번호 (000-00-00000)
  final String? supplierPhone; // 공급자 전화번호 (02-123-4567, 010-1234-5678). 팩스 번호는 뺌
  final String? recipient; // 공급받는자 상호 ("○○ 귀하")
  final String? date; // yyyy-MM-dd
  final String? number; // 명세표 번호
  final List<OcrItem> items;
  final String rawText;

  /// 품목만 바꾼 결과 (AI가 다시 읽은 품목으로 교체할 때).
  /// AI가 읽은 거래처·전화·날짜는 휴대폰이 못 읽은 칸에만 채움 (인쇄된 글자를 읽은 쪽이 더 정확)
  InvoiceOcrResult withItems(List<OcrItem> list, {String? supplier, String? supplierPhone, String? date}) => InvoiceOcrResult(
        lineCount: lineCount > list.length ? lineCount : list.length,
        supplier: this.supplier ?? supplier,
        supplierBiz: supplierBiz,
        supplierPhone: this.supplierPhone ?? supplierPhone,
        recipient: recipient,
        date: this.date ?? date,
        number: number,
        items: list,
        rawText: rawText,
      );
}

/// AI(Gemini)가 돌려준 "품목명 | 규격 | 단위 | 수량 | 단가 | 금액" 줄들을 품목으로 (손글씨 명세표용)
/// 12/13: 금액 칸(6번째)도 읽음 (없으면 null) · 합계·공급가액 같은 줄은 품목이 아님
List<OcrItem> parseAiInvoiceLines(String text) {
  final out = <OcrItem>[];
  var first = true;
  for (final raw in text.split('\n')) {
    // 번호 매김("1. " "2) " "- ")만 지움: "700 목걸이 명찰"의 700은 품목명이라 남김
    final line = raw.replaceFirst(RegExp(r'^\s*(?:[-*•]\s+|\d{1,2}[.)]\s+)'), '').trim();
    if (!line.contains('|')) continue;
    final c = line.split('|').map((e) => e.trim()).toList();
    final head = _isAiHeader(c, first: first);
    first = false;
    // 한 글자 품목(무·파·쌀·귤)도 받음 · 첫 줄(거래처 | 상호 | 전화 | 날짜)은 '거래처' 글자를 빼먹어도 거름
    if (head || !RegExp(r'[가-힣]|[A-Za-z]{2,}').hasMatch(c[0]) || c[0].contains('품목') || _aiTotalRow.hasMatch(c[0].replaceAll(' ', ''))) continue;
    int? numOf(int i) => i < c.length ? int.tryParse(c[i].replaceAll(RegExp(r'[^0-9]'), '')) : null;
    final qty = numOf(3);
    out.add(OcrItem(
      name: c[0],
      spec: c.length > 1 && c[1] != '-' ? c[1] : '',
      unit: c.length > 2 && c[2] != '-' ? c[2] : '',
      qty: qty != null && qty <= 100000 ? qty : null,
      price: c.length > 4 && c[4].replaceAll(RegExp(r'[^0-9]'), '').isNotEmpty ? numOf(4) : null,
      amount: c.length > 5 && c[5].replaceAll(RegExp(r'[^0-9]'), '').isNotEmpty ? numOf(5) : null,
    ));
    if (out.length >= 40) break;
  }
  return out;
}

final _aiTotalRow = RegExp(r'^(합계|총합계|총계|총액|합계금액|소계|공급가액|세액|부가세)$');

/// 숫자 맞춰 보기 때 쓰는 이 가게 정보: 이 품목의 최근 발주 수량(명세서 단위)·평소 단가(명세서 단위 1개, 원)
typedef InvoiceLineHint = ({int? orderedQty, double? usualPrice});

/// 12/13: 손글씨 명세표 숫자 맞춰 보기 (AI를 더 부르지 않음). 수량 × 단가 = 금액이 되게 고침
///  - 단가가 안 적혔으면 단가 = 금액 ÷ 수량
///  - 수량을 못 읽었으면 수량 = 금액 ÷ 단가 (나누어떨어질 때)
///  - 셋이 안 맞으면 숫자 한 자리만 다른 쪽("3"↔"30", "5"↔"6")을 고침. 수량·단가 둘 다 그럴듯하면
///    ("3 × 12,000" ↔ "30 × 1,200") [hint]의 발주 수량 → 평소 단가로 고르고, 모르면 그대로 (사장님 확인)
///  - 금액이 없거나 덤(0원)이거나 안 나누어떨어지면 그대로
List<OcrItem> reconcileAmounts(List<OcrItem> items, {InvoiceLineHint Function(OcrItem o)? hint}) =>
    [for (final o in items) _reconcile(o, hint)];

OcrItem _reconcile(OcrItem o, InvoiceLineHint Function(OcrItem o)? hint) {
  final a = o.amount, p = o.price, q = o.qty;
  if (a == null || a <= 0 || p == 0) return o;
  OcrItem fixed(int? qty, int? price) => OcrItem(name: o.name, qty: qty, spec: o.spec, unit: o.unit, price: price, amount: a);
  if (p == null) return q != null && q > 0 ? fixed(q, (a / q).round()) : o;
  final q2 = a % p == 0 && a ~/ p <= 100000 ? a ~/ p : null; // 금액·단가가 말하는 수량
  if (q2 != null && q2 == q) return o; // 이미 맞음
  if (q == null) return q2 == null ? o : fixed(q2, p);
  final p2 = q > 0 && a % q == 0 ? a ~/ q : null; // 금액·수량이 말하는 단가
  final qtyOff = q2 != null && _oneDigitOff('$q', '$q2');
  final priceOff = p2 != null && _oneDigitOff('$p', '$p2');
  if (qtyOff && !priceOff) return fixed(q2, p);
  if (priceOff && !qtyOff) return fixed(q, p2);
  if (!qtyOff) return o;
  final h = hint?.call(o);
  if (h?.orderedQty == q2) return fixed(q2, p);
  if (h?.orderedQty == q) return fixed(q, p2);
  final u = h?.usualPrice;
  if (u == null || u <= 0) return o;
  double off(int v) => log(v / u).abs();
  return off(p) <= off(p2!) ? fixed(q2, p) : fixed(q, p2);
}

/// 숫자 글자 하나만 다름 (한 글자 넣기·빼기·바꾸기): "3"↔"30", "5"↔"6", "120"↔"12"
bool _oneDigitOff(String x, String y) {
  if (x == y || (x.length - y.length).abs() > 1) return false;
  var i = 0, j = 0, edits = 0;
  while (i < x.length && j < y.length) {
    if (x[i] == y[j]) {
      i++;
      j++;
      continue;
    }
    if (++edits > 1) return false;
    if (x.length >= y.length) i++;
    if (y.length >= x.length) j++;
  }
  return edits + (x.length - i) + (y.length - j) <= 1;
}

final _aiDate = RegExp(r'^\d{4}-\d{2}-\d{2}$'), _aiPhone = RegExp(r'^\d{2,4}-\d{3,4}-\d{4}$');

/// AI 답의 첫 줄 "거래처 | 상호 | 전화 | 날짜"인지. AI가 '거래처' 글자를 빼먹고
/// "새벽시장 | 새벽시장 | 031-… | 2026-12-10"처럼 쓸 때가 있어서(12/12 측정 12장 중 8장), [first] 줄이 4칸 + 전화·날짜 모양이면 머리줄로 봄
/// (단가 칸이 빠진 품목 줄을 머리줄로 잘못 보지 않게 모양 검사는 첫 줄만)
bool _isAiHeader(List<String> c, {bool first = false}) {
  if (c.isNotEmpty && c[0].replaceAll(RegExp(r'[\s:*]'), '') == '거래처') return true;
  return first &&
      c.length == 4 && (_aiDate.hasMatch(c[3]) || _aiPhone.hasMatch(c[2]) || (c[2] == '-' && c[3] == '-'));
}

/// AI(Gemini)가 사진에서 읽은 첫 줄 "거래처 | 상호 | 전화 | 날짜" (모르는 칸은 -)
({String? supplier, String? phone, String? date}) parseAiInvoiceHeader(String text) {
  var first = true;
  for (final raw in text.split('\n')) {
    if (!raw.contains('|')) continue;
    final c = raw.split('|').map((e) => e.trim()).toList();
    final head = _isAiHeader(c, first: first);
    first = false;
    if (c.length < 2 || !head) continue;
    String? at(int i) => i < c.length && c[i].isNotEmpty && c[i] != '-' ? c[i] : null;
    final phone = at(2);
    final date = at(3);
    return (
      supplier: at(1),
      phone: phone != null && _aiPhone.hasMatch(phone) ? phone : null,
      date: date != null && _aiDate.hasMatch(date) ? date : null,
    );
  }
  return (supplier: null, phone: null, date: null);
}

/// 사진 파일 확장자 → Gemini에 보낼 형식
String imageMimeOf(String path) => switch (path.split('.').last.toLowerCase()) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      _ => 'image/jpeg',
    };

class _Line {
  _Line(this.text, this.box);
  final String text;
  final Rect box;
  String get compact => text.replaceAll(RegExp(r'\s+'), '');
  double get cy => box.center.dy;
  double get cx => box.center.dx;
}

/// 사진 파일 → ML Kit 한글 글자 인식 → 거래명세표 칸 찾기 (기기 안에서 처리, 인터넷 불필요)
///
/// [knownNames] 앱에 등록된 품목명. 이 이름이 들어간 줄을 품목 줄로 본다.
Future<InvoiceOcrResult> readInvoice(String imagePath, List<String> knownNames) async {
  final recognizer = TextRecognizer(script: TextRecognitionScript.korean);
  try {
    final result = await recognizer.processImage(InputImage.fromFilePath(imagePath));
    final lines = <_Line>[
      for (final b in result.blocks)
        for (final l in b.lines) _Line(l.text.trim(), l.boundingBox),
    ]..removeWhere((l) => l.text.isEmpty);
    // 낱말 단위 (선 없는 표에서는 ML Kit가 옆 칸까지 한 줄로 묶음: "개 20 1,500 30,000" → 낱말마다 위치로 칸을 찾음)
    final words = <_Line>[
      for (final b in result.blocks)
        for (final l in b.lines)
          for (final e in l.elements) _Line(e.text.trim(), e.boundingBox),
    ]..removeWhere((w) => w.text.isEmpty);
    if (kDebugMode) {
      // 인식이 틀릴 때 원인 확인용: 글자 덩어리와 위치 (실행 콘솔에 'OCR줄'로 나옴)
      for (final l in lines) {
        debugPrint('OCR줄 x${l.box.left.round()}-${l.box.right.round()} y${l.cy.round()}: ${l.text}');
      }
    }
    return _parse(lines, result.text, knownNames, words: words);
  } finally {
    await recognizer.close();
  }
}

/// 테스트용: 사진 없이 (글자, 위치) 줄 목록으로 명세표 읽기
@visibleForTesting
InvoiceOcrResult parseInvoiceLines(List<(String, Rect)> lines, [List<String> knownNames = const [], List<(String, Rect)> words = const []]) =>
    _parse([for (final (t, b) in lines) _Line(t, b)], lines.map((e) => e.$1).join('\n'), knownNames,
        words: [for (final (t, b) in words) _Line(t, b)]);

InvoiceOcrResult _parse(List<_Line> lines, String rawText, List<String> knownNames, {List<_Line> words = const []}) {
  final all = rawText.replaceAll('\n', ' ');

  // 거래일자: "2026년 11월 13일", "2026-11-13", "2026.11.13", "26.11.13", "11월 13일"(올해)
  String? date;
  String two(String v) => v.padLeft(2, '0');
  bool okMd(String m, String d) {
    final mm = int.tryParse(m) ?? 0, dd = int.tryParse(d) ?? 0;
    return mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31;
  }
  for (final re in [
    RegExp(r'(20\d{2})\s*년\s*(\d{1,2})\s*월\s*(\d{1,2})\s*일'),
    RegExp(r'(20\d{2})\s*[-./]\s*(\d{1,2})\s*[-./]\s*(\d{1,2})'),
    RegExp(r'(?<![\d-])(\d{2})\s*[./]\s*(\d{1,2})\s*[./]\s*(\d{1,2})(?![\d-])'),
  ]) {
    for (final m in re.allMatches(all)) {
      if (!okMd(m.group(2)!, m.group(3)!)) continue;
      final y = m.group(1)!.length == 2 ? '20${m.group(1)}' : m.group(1)!;
      date = '$y-${two(m.group(2)!)}-${two(m.group(3)!)}';
      break;
    }
    if (date != null) break;
  }
  if (date == null) {
    final m = RegExp(r'(\d{1,2})\s*월\s*(\d{1,2})\s*일').firstMatch(all);
    if (m != null && okMd(m.group(1)!, m.group(2)!)) date = '${DateTime.now().year}-${two(m.group(1)!)}-${two(m.group(2)!)}';
  }

  // 명세표 번호: "No. 2026-1113-01", "명세서번호: 1234", "전표번호 A-12" (등록번호·전화번호는 제외)
  String? no;
  for (final m in RegExp(r'(No\.?|NO\.?|번\s*호)\s*[:：]?\s*([0-9A-Za-z][0-9A-Za-z\-]{2,})').allMatches(all)) {
    final before = all.substring(m.start < 5 ? 0 : m.start - 5, m.start).replaceAll(' ', '');
    if (RegExp(r'등록|사업자|록|전화|팩스|FAX|핸드|휴대|계좌').hasMatch(before)) continue;
    final v = m.group(2)!;
    if (RegExp(r'^\d{3}-\d{2}-\d{5}$').hasMatch(v)) continue; // 사업자등록번호
    no = v;
    break;
  }

  // 공급자 상호: '공급자' 칸에 가까운 "상호"(또는 "상호(법인명)") 칸. 오른쪽 글자가 상호
  final supAnchor = _firstWhere(lines, (l) => l.compact.contains('공급자') && !l.compact.contains('공급받는자'));
  final recvAnchor = _firstWhere(lines, (l) => l.compact.contains('공급받는자'));
  double dist(_Line a, _Line b) => (a.cx - b.cx).abs() + (a.cy - b.cy).abs();
  final labels = lines.where((l) => l.compact.startsWith('상호')).toList();
  _Line? label;
  if (labels.isNotEmpty) {
    if (supAnchor != null) {
      final mine = labels.where((l) => recvAnchor == null || dist(l, supAnchor) <= dist(l, recvAnchor)).toList()
        ..sort((a, b) => dist(a, supAnchor).compareTo(dist(b, supAnchor)));
      label = mine.isNotEmpty ? mine.first : labels.first;
    } else if (recvAnchor != null) {
      final notRecv = labels.toList()..sort((a, b) => dist(b, recvAnchor).compareTo(dist(a, recvAnchor)));
      label = notRecv.first;
    } else {
      label = labels.first;
    }
  }
  String clean(String v) => v
      .replaceAll(RegExp(r'^\s*상\s*호'), '')
      .replaceAll(RegExp(r'\(?\s*법\s*인\s*명\s*\)?'), '')
      .replaceAll(RegExp(r'^[\s:：]+'), '')
      .replaceAll(RegExp(r'\(인\)|성\s*명.*$|대\s*표.*$'), '')
      .trim();
  String? supplier;
  final lab = label;
  if (lab != null) {
    final rest = clean(lab.text);
    if (rest.replaceAll(' ', '').length >= 2) {
      supplier = rest;
    } else {
      final right = _sameRow(lines, lab)
          .where((l) => l.cx > lab.cx && l != lab && clean(l.text).replaceAll(' ', '').length >= 2)
          .toList()
        ..sort((a, b) => a.cx.compareTo(b.cx));
      if (right.isNotEmpty) supplier = clean(right.first.text);
    }
  }
  supplier ??= _firstWhere(lines, (l) => (l.text.contains('(주)') || l.text.contains('㈜')) && !l.compact.contains('귀하'))?.text;
  supplier = supplier == null ? null : clean(supplier);
  if (supplier != null && supplier.isEmpty) supplier = null;

  // 공급자 등록번호(사업자등록번호): 공급자 상호 칸에 가장 가까운 "123-45-67890"
  final bizRe = RegExp(r'(\d{3})\s*-\s*(\d{2})\s*-\s*(\d{5})');
  final bizLines = lines.where((l) => bizRe.hasMatch(l.text)).toList();
  final anchor = lab ?? supAnchor;
  if (anchor != null) bizLines.sort((a, b) => dist(a, anchor).compareTo(dist(b, anchor)));
  final bizMatch = bizLines.isNotEmpty ? bizRe.firstMatch(bizLines.first.text) : bizRe.firstMatch(all);
  final supplierBiz = bizMatch == null ? null : '${bizMatch.group(1)}-${bizMatch.group(2)}-${bizMatch.group(3)}';

  // 공급자 전화번호: 공급자 상호 칸에 가장 가까운 번호. 공급받는자(우리 매장) 칸 쪽 번호와 팩스 번호는 뺌
  final phoneCands = <(_Line, String)>[];
  for (final l in lines) {
    if (l.compact.contains('귀하') || l.compact.contains('귀중')) continue;
    final p = _phoneIn(l.text);
    if (p == null) continue;
    // 번호만 따로 읽힌 칸: 같은 줄 바로 왼쪽 칸이 '팩스'로 끝나면 팩스 번호
    final left = _sameRow(lines, l).where((x) => x != l && x.cx < l.cx).toList()..sort((a, b) => b.cx.compareTo(a.cx));
    if (left.isNotEmpty && _skipBeforePhone.hasMatch(left.first.text.replaceAll(RegExp(r'^.*\d'), ''))) continue;
    phoneCands.add((l, p));
  }
  _Line? recvLab; // 공급받는자 칸의 상호 칸
  if (recvAnchor != null) {
    recvLab = (labels.where((l) => l != lab).toList()..sort((a, b) => dist(a, recvAnchor).compareTo(dist(b, recvAnchor)))).firstOrNull;
  }
  final (mineRef, theirRef) = lab != null && recvLab != null ? (lab, recvLab) : (lab ?? supAnchor, recvAnchor);
  var phones = phoneCands;
  if (mineRef != null && theirRef != null) phones = phones.where((c) => dist(c.$1, mineRef) <= dist(c.$1, theirRef)).toList();
  if (mineRef != null) phones.sort((a, b) => dist(a.$1, mineRef).compareTo(dist(b.$1, mineRef)));
  final supplierPhone = phones.firstOrNull?.$2;

  // 공급받는자(우리 매장) 상호: "픽고 샐러드키친 귀하" / "귀하"만 따로 읽히면 같은 줄 왼쪽 글자
  String? recipient;
  final to = _firstWhere(lines, (l) => l.compact.contains('귀하') || l.compact.contains('귀중'));
  if (to != null) {
    final before = to.text.split(RegExp(r'귀\s*[하중]')).first.trim();
    if (before.replaceAll(' ', '').length >= 2) {
      recipient = before;
    } else {
      final left = _sameRow(lines, to).where((l) => l.cx < to.cx && l != to).toList()
        ..sort((a, b) => b.cx.compareTo(a.cx));
      if (left.isNotEmpty) recipient = left.first.text.trim();
    }
  }

  // "귀하"가 없으면 '공급받는자' 칸의 상호를 받는 업체로
  final recv = recvAnchor;
  if (recipient == null && recv != null) {
    final theirs = labels.where((l) => l != lab).toList()..sort((a, b) => dist(a, recv).compareTo(dist(b, recv)));
    if (theirs.isNotEmpty) {
      final t = theirs.first;
      final rest = clean(t.text);
      if (rest.replaceAll(' ', '').length >= 2) {
        recipient = rest;
      } else {
        final right = _sameRow(lines, t).where((l) => l.cx > t.cx && l != t && clean(l.text).replaceAll(' ', '').length >= 2).toList()
          ..sort((a, b) => a.cx.compareTo(b.cx));
        if (right.isNotEmpty) recipient = clean(right.first.text);
      }
    }
  }

  // 표 머리글 위치 (품목·품명 · 규격 · 단위 · 수량) — 명세표마다 이름이 조금씩 달라 여러 이름을 찾음
  bool head(_Line l, String w) => l.compact == w || l.compact.startsWith(w);
  bool headAny(_Line l, List<String> ws) => l.compact.length <= 8 && ws.any((w) => head(l, w));
  const nameWords = ['품목', '품명', '상품명', '제품명', '품목명', '내역', '적요'];
  final nameHeader = _firstWhere(lines, (l) => headAny(l, nameWords)) ?? _firstWhere(words, (w) => nameWords.contains(w.compact));
  // 표 머리글 낱말: 선 없는 표는 "단위 수량 단가"처럼 한 줄로 읽혀서 낱말로 찾아야 함 (품목 머리글과 같은 높이만)
  _Line? headWord(List<String> ws) => _firstWhere(
      words, (w) => ws.contains(w.compact) && (nameHeader == null || (w.cy - nameHeader.cy).abs() < nameHeader.box.height * 1.5));
  final specHeader = headWord(const ['규격', '사양']) ?? _firstWhere(lines, (l) => headAny(l, const ['규격', '사양']));
  final unitHeader = headWord(const ['단위']) ?? _firstWhere(lines, (l) => l.compact == '단위' || head(l, '단위'));
  final qtyHeader = headWord(const ['수량', '입고수량', '출고수량']) ??
      _firstWhere(lines, (l) => l.compact.length <= 8 && (head(l, '수량') || l.compact.contains('입고수량') || l.compact.contains('출고수량')));
  final priceHeader = headWord(const ['단가']) ?? _firstWhere(lines, (l) => head(l, '단가'));
  final amountHeader = headWord(const ['공급가액', '공급가', '금액']) ??
      _firstWhere(
          lines,
          (l) => l.compact == '금액' || (nameHeader != null && l.compact.startsWith('공급가') && (l.cy - nameHeader.cy).abs() < nameHeader.box.height));
  // 사진 기울기: 머리글 왼쪽(품목)과 오른쪽(금액·단가) 높이 차이 → 같은 행을 찾을 때 보정
  final slopeRef = amountHeader ?? priceHeader ?? qtyHeader;
  final slope = nameHeader != null && slopeRef != null && (slopeRef.cx - nameHeader.cx).abs() > 50
      ? ((slopeRef.cy - nameHeader.cy) / (slopeRef.cx - nameHeader.cx)).clamp(-0.2, 0.2).toDouble()
      : 0.0;
  final cells = words.isNotEmpty ? words : lines;

  // 같은 줄에서 머리글 x 위치와 가장 가까운 글자
  _Line? cellUnder(_Line? header, Iterable<_Line> row, bool Function(_Line) ok) {
    if (header == null) return null;
    final cands = row.where(ok).toList()..sort((a, b) => (a.cx - header.cx).abs().compareTo((b.cx - header.cx).abs()));
    if (cands.isEmpty || (cands.first.cx - header.cx).abs() > header.box.width * 2.5) return null;
    return cands.first;
  }

  final names = knownNames.map((n) => n.replaceAll(RegExp(r'\s+'), '')).where((n) => n.isNotEmpty).toList();
  bool isKnown(String text) => names.any((n) => invoiceNameMatches(text, n));

  // 한 품목 줄에서 수량·규격·단위 읽기
  OcrItem readRow(_Line l, String name, [String inlineSpec = '', _RowTail? inline]) {
    name = fixOcrZero(name); // "생크림 1,00Oml" → "생크림 1,000ml"
    final row = _sameRow(cells, l, slope).where((x) => x != l && !(x.cx >= l.box.left && x.cx <= l.box.right && (x.cy - l.cy).abs() < l.box.height)).toList();
    int? qty = _intOf(cellUnder(qtyHeader, row, (x) => _intOf(x.text) != null)?.text ?? '') ?? inline?.qty;
    if (qty == null) {
      // 머리글을 못 찾으면: 품목명 오른쪽(단위 칸 이후)에서 처음 나오는 작은 정수
      final right = row.where((x) => x.cx > l.cx && (unitHeader == null || x.cx >= unitHeader.cx - 1)).toList()
        ..sort((a, b) => a.cx.compareTo(b.cx));
      for (final x in right) {
        final n = _intOf(x.text);
        if (n != null) {
          qty = n;
          break;
        }
      }
    }
    if (qty == null) {
      // 한 줄로 합쳐 읽힌 경우: "1 완숙토마토 개 개 4 1,500 6,000" → 품목명 뒤 첫 정수
      final tokens = l.text.split(RegExp(r'\s+'));
      final at = tokens.indexWhere((t) => t.contains(name) || name.contains(t));
      for (final t in tokens.skip(at < 0 ? 0 : at + 1)) {
        final n = _intOf(t);
        if (n != null) {
          qty = n;
          break;
        }
      }
    }
    final specRe = RegExp(r'^[\d][\d,.]*\s*(kg|g|ml|L|l|구|개입|입)$', caseSensitive: false);
    bool isSpec(_Line x) => specRe.hasMatch(fixOcrZero(x.compact)); // 규격 칸의 0을 O로 읽어도 규격으로
    final spec = fixOcrZero(cellUnder(specHeader, row, isSpec)?.text ??
        row.where((x) => x.cx > l.cx && isSpec(x)).map((x) => x.text).firstOrNull ??
        inlineSpec);
    final unit = cellUnder(unitHeader, row, (x) => _unitWords.contains(x.compact))?.compact ?? inline?.unit ?? '';
    final price = _moneyOf(cellUnder(priceHeader, row, (x) => _moneyOf(x.text) != null)?.text ?? '') ?? inline?.price;
    final amount = _moneyOf(cellUnder(amountHeader, row, (x) => _moneyOf(x.text) != null)?.text ?? '') ?? inline?.amount;
    // 한 자리 수량은 가장 잘 틀림: 못 읽었으면 공급가액 ÷ 단가로 채움 (나누어떨어질 때만)
    if (qty == null && price != null && amount != null && price > 0 && amount % price == 0 && amount ~/ price <= 9999) qty = amount ~/ price;
    return OcrItem(name: name, qty: qty, spec: spec, unit: unit, price: price, amount: amount);
  }

  final items = <OcrItem>[];
  final used = <_Line>{};

  // ① 표 영역(품목 머리글 아래 ~ 총수량/소계/합계 위)의 품목 칸을 모두 읽기 → 신규 품목도 잡힘
  if (nameHeader != null) {
    final end = _firstWhere(
        lines,
        (l) =>
            l.cy > nameHeader.box.bottom &&
            (l.compact.contains('소계') || l.compact.contains('총수량') || l.compact.contains('합계') || l.compact.startsWith('공급가액')));
    final bottom = end?.cy ?? double.infinity;
    // 품목 칸(또는 그 왼쪽 일자·번호 칸)에서 시작하는 줄만: 단위·수량 칸의 글자 조각('봉'을 '아피'로 읽은 것 등)은 품목이 아님
    final cands = lines
        .where((l) => l.cy > nameHeader.box.bottom && l.cy < bottom - 2)
        .where((l) => l.box.left < nameHeader.box.right)
        .where((l) => RegExp(r'[가-힣]{2,}').hasMatch(l.compact) && _intOf(l.text) == null)
        .where((l) => !const {'면세', '과세', '영세'}.contains(l.compact))
        .toList()
      ..sort((a, b) => a.cy.compareTo(b.cy));
    final found = <(double, OcrItem)>[]; // (세로 위치, 품목) — 명세표 순서대로 넣기 위해
    for (final l in cands) {
      used.add(l);
      // 앞의 번호("1 ")·일자("11/27 ") 지우기, 뒤에 붙어 읽힌 단위·수량·금액("병 2 6,000 …") 떼어 내기
      final tail = _splitRowTail(_stripRowHead(l.text));
      var name = fixOcrZero(tail.name); // 규격의 0을 O로 읽어도 이름·규격을 나눔 ("생크림 1,00Oml")
      // "완숙토마토 5kg"처럼 품명 칸에 규격이 붙어 있으면 나눔
      var inlineSpec = '';
      final sm = RegExp(r'^(.*?[가-힣A-Za-z)])\s*(\d[\d,.]*\s*(?:kg|g|ml|L|l|구|개입))$', caseSensitive: false).firstMatch(name);
      if (sm != null) {
        name = sm.group(1)!.trim();
        inlineSpec = sm.group(2)!;
      }
      found.add((l.cy, readRow(l, stripTableMarks(name), inlineSpec, tail)));
    }
    // 품목명을 못 읽은 줄: 버리지 않고 '품목명 확인 필요'로 넣어 사장님이 이름을 적게 함 (품목이 말없이 빠지지 않게)
    //  - 규격만 읽힌 줄 ("양파 15kg" → "15kg")
    //  - 이름이 깨져 읽힌 줄 ("양파(국산) 15kg" → "gIH) 15kg"): 같은 행에 수량과 금액이 있을 때만 (표 안 메모·글자 조각은 뺌)
    final specOnly = RegExp(r'^\d[\d,.]*(kg|g|ml|l|구|개입)$', caseSensitive: false);
    final specTail = RegExp(r'(\d[\d,.]*\s*(?:kg|g|ml|l|구|개입))$', caseSensitive: false);
    final unread = lines
        .where((l) => !used.contains(l) && l.cy > nameHeader.box.bottom && l.cy < bottom - 2 && l.box.left < nameHeader.box.right)
        .where((l) => _intOf(l.text) == null && _moneyOf(l.text) == null) // 번호·금액 칸 숫자는 품목 아님
        .toList()
      ..sort((a, b) => a.cy.compareTo(b.cy));
    for (final l in unread) {
      if (found.any((f) => (f.$1 - l.cy).abs() < l.box.height * 0.6)) continue; // 이미 이름이 있는 행
      final OcrItem item;
      if (specOnly.hasMatch(l.compact)) {
        item = readRow(l, '품목명 확인 필요', l.compact);
      } else {
        if (!RegExp(r'[가-힣A-Za-z]').hasMatch(l.compact)) continue;
        item = readRow(l, '품목명 확인 필요', specTail.firstMatch(l.text.trim())?.group(1)?.replaceAll(' ', '') ?? '');
        if (item.qty == null || (item.price == null && item.amount == null)) continue;
      }
      used.add(l);
      found.add((l.cy, item));
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    items.addAll(found.map((f) => f.$2));
  }

  // ② 표 머리글을 못 찾았거나 놓친 경우: 등록된 품목 이름이 들어간 줄
  for (final l in lines) {
    if (used.contains(l) || !isKnown(l.compact)) continue;
    if (items.any((o) => invoiceNameMatches(l.text, o.name))) continue;
    used.add(l);
    final words = l.text.split(RegExp(r'\s+'));
    final tail = _splitRowTail(_stripRowHead(l.text));
    final name = words.length > 2 ? tail.name.split(RegExp(r'\s+')).firstWhere(isKnown, orElse: () => tail.name) : tail.name;
    items.add(readRow(l, stripTableMarks(name), specFromName(tail.name), tail));
  }
  return InvoiceOcrResult(
    lineCount: lines.length,
    supplier: _nullIfEmpty(stripTableMarks(supplier)),
    supplierBiz: supplierBiz,
    supplierPhone: supplierPhone,
    recipient: _nullIfEmpty(stripTableMarks(recipient)),
    date: date,
    number: no,
    items: items,
    rawText: rawText,
  );
}

String? _nullIfEmpty(String? s) => s == null || s.isEmpty ? null : s;

/// 전화번호 모양: "02-123-4567", "031)123-4567", "010 1234 5678", "01012345678", "1588-1234"
/// (사업자번호 123-45-67890, 계좌번호처럼 뒤에 숫자가 더 붙은 것은 안 맞음)
final _phoneRes = [
  RegExp(r'(?<![\d-])(0\d{1,2})\s*[-.)\s]\s*(\d{3,4})\s*[-.\s]\s*(\d{4})(?![\d-])'),
  RegExp(r'(?<![\d-])(01[016789])(\d{3,4})(\d{4})(?![\d-])'),
  RegExp(r'(?<![\d-])(1[5-9]\d{2})\s*-\s*(\d{4})(?![\d-])'),
];

/// 번호 바로 앞에 이 글자가 있으면 전화번호가 아님 (팩스·계좌)
final _skipBeforePhone = RegExp(r'팩\s*스|FAX|Fax|fax|F\s*[.:：]|계\s*좌|은\s*행');

/// 한 줄에서 전화번호 찾기 (팩스·계좌 번호는 건너뜀): "전화 02-111-2222 팩스 02-111-3333" → "02-111-2222"
String? _phoneIn(String text) {
  final found = <(int, int, String)>[
    for (final re in _phoneRes)
      for (final m in re.allMatches(text)) (m.start, m.end, [for (var i = 1; i <= m.groupCount; i++) m.group(i)!].join('-')),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  var from = 0;
  for (final (start, end, phone) in found) {
    if (start < from) continue;
    final before = text.substring(from, start);
    from = end;
    if (_skipBeforePhone.hasMatch(before)) continue;
    return phone;
  }
  return null;
}

/// 명세표에 자주 쓰는 단위 (단위 칸에서 이 글자만 단위로 인정)
const _unitWords = {
  '개', '병', '팩', '망', '봉', '판', '통', '캔', '단', '포', '장', '근', '롤', '박스', '상자', '봉지', '묶음', '마리', '세트', '바구니', //
  'kg', 'KG', 'Kg', 'g', 'L', 'l', 'ml', 'ML', 'EA', 'ea', 'BOX', 'box', 'Box',
};

/// 줄 앞의 번호·일자 지우기: "1 완숙토마토" / "11/27 완숙토마토" / "11.27 완숙토마토" → "완숙토마토"
String _stripRowHead(String text) => text
    .trim()
    .replaceAll(RegExp(r'^\d{1,2}\s*[/.\-]\s*\d{1,2}\s+'), '')
    .replaceAll(RegExp(r'^\d+[.)]?\s+'), '')
    .trim();

/// 한 줄로 합쳐 읽힌 품목 줄 나누기: "레몬착즙원액 1,000ml 병 2 6,000 12,000 1,200"
/// → 이름 "레몬착즙원액 1,000ml" / 단위 병 / 수량 2 / 단가 6,000 / 금액 12,000
class _RowTail {
  const _RowTail(this.name, {this.unit, this.qty, this.price, this.amount});
  final String name;
  final String? unit;
  final int? qty;
  final int? price;
  final int? amount;
}

_RowTail _splitRowTail(String text) {
  final t = text.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  // 이름 다음에 처음 나오는 '단위' 또는 '순수 숫자(1, 6,000)'부터는 다른 칸 (규격 "1,000ml"·"30구"는 숫자가 아니라 이름에 남김)
  var cut = -1;
  for (var i = 1; i < t.length; i++) {
    if (_unitWords.contains(t[i]) || _moneyOf(t[i]) != null) {
      cut = i;
      break;
    }
  }
  if (cut < 0) return _RowTail(text.trim());
  final rest = t.sublist(cut);
  String? unit;
  if (_unitWords.contains(rest.first)) unit = rest.removeAt(0);
  final nums = [for (final x in rest) _moneyOf(x)].whereType<int>().toList();
  int? qty;
  if (nums.isNotEmpty && nums.first <= 9999 && _intOf(rest.firstWhere((x) => _moneyOf(x) != null)) != null) qty = nums.removeAt(0);
  return _RowTail(
    t.sublist(0, cut).join(' '),
    unit: unit,
    qty: qty,
    price: nums.isNotEmpty ? nums[0] : null,
    amount: nums.length > 1 ? nums[1] : null,
  );
}

/// 표 테두리를 글자로 잘못 읽은 것 지우기: "|픽고 샐러드키친" → "픽고 샐러드키친", "l완숙토마토" → "완숙토마토"
String stripTableMarks(String? s) {
  if (s == null) return '';
  return s
      .replaceAll(RegExp(r'^[\s|｜│┃¦‖!:\[\]]+'), '')
      .replaceAll(RegExp(r'[\s|｜│┃¦\[\]]+$'), '')
      .replaceAll(RegExp(r'^[Il1ㅣᅵ丨ǀ](?=\s*[가-힣])'), '') // 세로줄이 I·l·1·ㅣ로 읽힌 경우 (뒤가 한글일 때만)
      .trim();
}

/// "완숙토마토" → "토마토", "레몬즙 원액" → "레몬즙" 처럼 앞뒤 수식어를 뺀 핵심 이름
String _core(String n) {
  for (final w in ['완숙', '국산', '특']) {
    if (n.startsWith(w) && n.length > w.length + 1) return n.substring(w.length);
  }
  if (n.endsWith('원액') && n.length > 3) return n.substring(0, n.length - 2);
  return n;
}

/// 업체명 비교용: 공백·(주)·주식회사·기호를 빼고 비교 ("(주) 픽고 샐러드키친" == "픽고샐러드키친")
String normalizeStoreName(String s) => s
    .replaceAll(RegExp(r'\(주\)|㈜|주식회사|\(유\)|유한회사|귀하|귀중'), '')
    .replaceAll(RegExp(r'[\s\.\,\-·()]'), '')
    .toLowerCase();

/// 같은 줄(세로 위치가 겹침)에 있는 글자들
Iterable<_Line> _sameRow(List<_Line> lines, _Line base, [double slope = 0]) {
  final tol = base.box.height * 0.6;
  return lines.where((x) => (x.cy - slope * (x.cx - base.cx) - base.cy).abs() <= tol);
}

/// "4", "12" 같은 순수 정수만 (1,500 같은 금액과 15kg 같은 규격은 제외)
int? _intOf(String s) {
  final t = s.trim();
  if (!RegExp(r'^\d{1,4}$').hasMatch(t)) return null;
  return int.parse(t);
}

/// "1,500", "0", "12000", "₩3,000" 같은 금액 (못 읽으면 null)
int? _moneyOf(String s) {
  final t = s.replaceAll(RegExp(r'[\s₩원]'), '');
  if (!RegExp(r'^\d{1,3}(,\d{3})+$|^\d{1,9}$').hasMatch(t)) return null;
  return int.tryParse(t.replaceAll(',', ''));
}

_Line? _firstWhere(List<_Line> lines, bool Function(_Line) test) {
  for (final l in lines) {
    if (test(l)) return l;
  }
  return null;
}

/// 명세표 품목명이 앱 품목명과 같은 품목인지 ("레몬착즙원액" ↔ "레몬즙 원액"처럼 조금 달라도)
bool invoiceNameMatches(String ocrName, String itemName) {
  final o = ocrName.replaceAll(RegExp(r'\s+|\(.*?\)'), '');
  final n = itemName.replaceAll(RegExp(r'\s+'), '');
  if (o.isEmpty || n.isEmpty) return false;
  if (o.contains(n) || (o.length >= 2 && n.contains(o))) return true;
  final core = _core(n);
  if (core.length >= 2 && o.contains(core)) return true;
  // 글자 순서가 거의 같으면 같은 품목 ("레몬착즙원액" ↔ "레몬즙원액")
  final short = o.length < n.length ? o : n;
  return short.length >= 3 && _lcs(o, n) >= short.length * 0.8;
}

/// 가장 긴 공통 부분 수열 길이
int _lcs(String a, String b) {
  final dp = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      dp[i][j] = a[i - 1] == b[j - 1] ? dp[i - 1][j - 1] + 1 : (dp[i - 1][j] > dp[i][j - 1] ? dp[i - 1][j] : dp[i][j - 1]);
    }
  }
  return dp[a.length][b.length];
}
