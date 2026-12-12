// 명세서 글자 → 품목 줄 나누기 (기기 OCR 결과를 그대로 넣어 확인)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/services/invoice_ocr.dart';

/// 에뮬레이터 실행 콘솔의 'OCR줄 x왼-오른 y가운데: 글자' 그대로 (한빛식자재 견본 명세서, 2026-12-11)
/// 양파(국산) 15kg 줄의 이름이 'gIH)'로, 단위 '망'은 아예 못 읽힘
const _hanbitDevice = '''
x29-190 y107: 명세표 번호 2026-1127-01
x28-136 y134: 2026년 11월 27일
x29-192 y167: 픽고 샐러드키친 귀하
x27-137 y203: 아래와 같이 공급합니다.
x27-165 y233: 합계금액 \\118,050
x81-166 y331: 품목 및 규격
x30-128 y375: 완숙토마토
x39-162 y415: gIH) 15kg
x39-163 y455: 바질(생잎) 100g
x40-144 y534: 올리브오일 1L
x39-156 y572: 스파게티면 1kg
x41-76 y774: 미수금
x205-372 y54: 거래명세표
x234-410 y148: 사업자번호 123-45-67890
x181-205 y774: 합계
x252-271 y181: 상호
x245-276 y214: 소재지
x250-272 y244: 업태
x240-284 y276: 전화번호
x194-238 y732: 소계
x238-254 y453: 팩
x235-256 y528: 병병 봉
x298-383 y180: (주)한빛식자재
x225-310 y331: 단위 수량
x238-306 y374: 개 20
x297-444 y214: 서울특별시 O0구 OO로 123
x292-300 y414: 1
x305-334 y244: 도소매
x372-410 y114: 공급자
x291-300 y535: 2
x304-372 y276: 02-000-0000
x291-300 y572: 3
x350-379 y333: 단가
x411-443 y182: 대표자
x31-546 y495: 레몬착즙원액 1,000ml 병 2 6,000 12,000 1,200
x464-494 y182: 김한빛
x463-533 y245: 농산물식자재
x415-476 y333: 공급가액
x347-481 y376: 1,500 30,000
x337-481 y416: 18,000 18,000
x346-481 y456: 4,500 9,000
x31-361 y809: 픽고 앱 시연 OCR 시험용 가상 문서 입니다. 상호 등록번호주소는 실제와 무관합니다.
x508-537 y333: 세액
x337-545 y535: 15,000 30,000 3,000
x348-546 y575: 4,500 13,500 1,350
x358-495 y774: 118,050 인수자
x413-546 y735: 112,500 5,550
''';

List<(String, Rect)> _lines(String log) => [
      for (final m in RegExp(r'^x(\d+)-(\d+) y(\d+): (.+)$', multiLine: true).allMatches(log))
        (
          m.group(4)!.trim(),
          Rect.fromLTRB(double.parse(m.group(1)!), double.parse(m.group(3)!) - 9, double.parse(m.group(2)!), double.parse(m.group(3)!) + 9),
        ),
    ];

/// 기기처럼 낱말 단위 위치도 만들기: 줄의 가로 폭을 글자 수 비율로 나눔 ("18,000 18,000" → 낱말 두 개)
List<(String, Rect)> _words(List<(String, Rect)> lines) {
  final out = <(String, Rect)>[];
  for (final (text, box) in lines) {
    final parts = text.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final total = text.replaceAll(RegExp(r'\s+'), '').length + parts.length - 1;
    var x = box.left;
    for (final p in parts) {
      final w = box.width * p.length / total;
      out.add((p, Rect.fromLTRB(x, box.top, x + w, box.bottom)));
      x += w + box.width / total;
    }
  }
  return out;
}

void main() {
  group('명세서 품목 줄', () {
    test('이름을 못 읽은 줄도 버리지 않고 "품목명 확인 필요"로 남김 (수량·금액은 그대로)', () {
      final lines = _lines(_hanbitDevice);
      final r = parseInvoiceLines(lines, const [], _words(lines));
      expect(r.items.map((e) => e.name).toList(), ['완숙토마토', '품목명 확인 필요', '바질(생잎)', '레몬착즙원액', '올리브오일', '스파게티면']);
      final onion = r.items[1];
      expect(onion.qty, 1);
      expect(onion.spec, '15kg');
      expect(onion.price, 18000);
      expect(onion.amount, 18000);
    });

    test('표 안의 수량·금액 없는 글자 조각은 품목으로 넣지 않음', () {
      Rect at(double l, double cy, double r) => Rect.fromLTRB(l, cy - 9, r, cy + 9);
      final r = parseInvoiceLines([
        ('품목 및 규격', at(80, 100, 170)),
        ('단위', at(230, 100, 250)),
        ('수량', at(280, 100, 310)),
        ('단가', at(350, 100, 380)),
        ('공급가액', at(415, 100, 475)),
        ('완숙토마토', at(30, 140, 130)),
        ('개', at(238, 140, 250)),
        ('20', at(290, 140, 306)),
        ('1,500', at(350, 140, 380)),
        ('30,000', at(440, 140, 480)),
        ('※ cold', at(40, 180, 120)), // 수량·금액 없는 줄
        ('ABC', at(40, 220, 100)), // 깨진 글자만 있고 같은 줄에 아무것도 없음
        ('소계', at(190, 300, 240)),
      ]);
      expect(r.items.map((e) => e.name).toList(), ['완숙토마토']);
    });

    // 12/12 에뮬레이터: 다온축산 명세서의 '생크림 1,000ml'을 '1,00Oml'(영어 O)로 읽어 품목 이름이 '생크림 1,00Oml', 단위 개로 등록됨
    test('규격 숫자의 0을 영어 O로 읽어도 이름과 규격을 나눔', () {
      Rect at(double l, double cy, double r) => Rect.fromLTRB(l, cy - 9, r, cy + 9);
      final r = parseInvoiceLines([
        ('품목 및 규격', at(80, 100, 170)),
        ('단위', at(230, 100, 250)),
        ('수량', at(280, 100, 310)),
        ('단가', at(350, 100, 380)),
        ('공급가액', at(415, 100, 475)),
        ('생크림 1,00Oml', at(30, 140, 150)),
        ('팩', at(238, 140, 250)),
        ('2', at(292, 140, 300)),
        ('7,000', at(350, 140, 380)),
        ('14,000', at(440, 140, 480)),
        ('소계', at(190, 300, 240)),
      ]);
      final cream = r.items.single;
      expect(cream.name, '생크림');
      expect(cream.spec, '1,000ml');
      expect(cream.qty, 2);
      expect(cream.baseUnit, (unit: 'ml', perPack: 1000.0));
    });

    test('0을 O로 읽은 규격 바로잡기: 숫자로 시작해 단위로 끝나는 부분만', () {
      expect(fixOcrZero('생크림 1,00Oml'), '생크림 1,000ml');
      expect(fixOcrZero('스파게티면 1O0g'), '스파게티면 100g');
      expect(fixOcrZero('달걀 3O구'), '달걀 30구');
      expect(fixOcrZero('Olive Oil 1L'), 'Olive Oil 1L'); // 이름 속 O는 그대로
      expect(fixOcrZero('Coco 2O'), 'Coco 2O'); // 단위가 없으면 그대로
      expect(specFromName('생크림 1,00Oml'), '1,000ml');
      expect(baseUnitOf('팩', '1,00Oml'), (unit: 'ml', perPack: 1000.0));
    });
  });
}
