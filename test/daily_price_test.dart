// 일별 시세 흐름·평소 발주량 자동 테스트 (12/11)
// 실행: flutter test test/daily_price_test.dart
// 서버 호출 없음: 하루치 요약·흐름 계산과 발주 화면 표시만 확인한다.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/models/daily_price.dart';
import 'package:app_picgo/screens/restock_screen.dart';
import 'package:app_picgo/state/app_state.dart';

/// 날짜별 1kg 시세 → 흐름 ('양파': 3일 연속 상승, '토마토': 3일 연속 하락, '마늘': 오르내림)
Map<String, PriceTrend> fixtureTrends() {
  const dates = ['2026-12-03', '2026-12-04', '2026-12-07', '2026-12-08', '2026-12-09', '2026-12-10'];
  const onion = <double>[1320, 1280, 1270, 1290, 1380, 1436];
  const tomato = <double>[3450, 3410, 3380, 3200, 3050, 2960];
  const garlic = <double>[9100, 9150, 9180, 9120, 9160, 9170];
  return buildTrends({
    for (var i = 0; i < dates.length; i++)
      dates[i]: {
        '양파': DayPrice(onion[i], 182000),
        '토마토': DayPrice(tomato[i], 64000),
        '마늘': DayPrice(garlic[i], 21000),
      },
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('하루치 요약', () {
    test('kg 기록만 1kg 평균가로, 거래 무게로 가중 평균', () {
      final day = summarizeDay([
        // 양파 15kg × 10망 = 150kg, 1kg 1,400원
        {'gds_mclsf_nm': '양파', 'gds_sclsf_nm': '양파(일반)', 'unit_qty': '15', 'unit_nm': 'kg', 'avgprc': '21000', 'totprc': '210000'},
        // 양파 20kg × 10망 = 200kg, 1kg 1,500원
        {'gds_mclsf_nm': '양파', 'gds_sclsf_nm': '양파(일반)', 'unit_qty': '20', 'unit_nm': 'kg', 'avgprc': '30000', 'totprc': '300000'},
        // 개 단위는 무게로 못 바꿔서 뺌
        {'gds_mclsf_nm': '양파', 'gds_sclsf_nm': '양파(일반)', 'unit_qty': '1', 'unit_nm': '개', 'avgprc': '99999', 'totprc': '99999'},
        // 500g 봉지 = 0.5kg, 1kg 9,000원
        {'gds_mclsf_nm': '마늘', 'gds_sclsf_nm': '깐마늘(국산)', 'unit_qty': '500', 'unit_nm': 'g', 'avgprc': '4500', 'totprc': '45000'},
      ]);
      expect(day['양파']!.perKg, closeTo((1400 * 150 + 1500 * 200) / 350, 0.01));
      expect(day['양파']!.kg, closeTo(350, 0.01));
      expect(day['깐마늘']!.perKg, closeTo(9000, 0.01)); // 소분류 이름(괄호 뺌)
      expect(day['마늘']!.perKg, closeTo(9000, 0.01)); // 중분류 이름도
      expect(day['마늘']!.kg, closeTo(5, 0.01));
    });

    test('수입산(소분류 "수입" 또는 산지코드 80)은 국산 값에서 빼고 "#전체"에만', () {
      final day = summarizeDay([
        // 국산 마늘 1kg 7,000원 × 10kg
        {'gds_mclsf_nm': '마늘', 'gds_sclsf_nm': '깐마늘 대서', 'plor_cd': '370000', 'unit_qty': '10', 'unit_nm': 'kg', 'avgprc': '70000', 'totprc': '70000'},
        // 수입 마늘쫑 1kg 3,000원 × 10kg (12/10 가락처럼 섞이면 값이 크게 내려감)
        {'gds_mclsf_nm': '마늘', 'gds_sclsf_nm': '마늘쫑(수입)', 'plor_cd': '800000', 'unit_qty': '10', 'unit_nm': 'kg', 'avgprc': '30000', 'totprc': '30000'},
        // 소분류에 '수입'이 없어도 산지가 외국(80)이면 수입
        {'gds_mclsf_nm': '레몬', 'gds_sclsf_nm': '레몬(일반)', 'plor_cd': '800000', 'unit_qty': '10', 'unit_nm': 'kg', 'avgprc': '20000', 'totprc': '20000'},
        // '기타'는 여러 품목에 같은 이름이라 빼고 중분류 이름만
        {'gds_mclsf_nm': '팽이버섯', 'gds_sclsf_nm': '기타', 'plor_cd': '470000', 'unit_qty': '5', 'unit_nm': 'kg', 'avgprc': '10000', 'totprc': '10000'},
      ]);
      expect(day['마늘']!.perKg, closeTo(7000, 0.01));
      expect(day['마늘$allTag']!.perKg, closeTo(5000, 0.01));
      expect(day['깐마늘대서']!.perKg, closeTo(7000, 0.01));
      expect(day.containsKey('마늘쫑'), isFalse);
      expect(day.containsKey('레몬'), isFalse);
      expect(day['레몬$allTag']!.perKg, closeTo(2000, 0.01));
      expect(day.containsKey('기타'), isFalse);
      expect(day['팽이버섯']!.perKg, closeTo(2000, 0.01));
    });

    test('국산 거래가 드문 품목(레몬)은 수입 포함 값으로 흐름을 본다', () {
      Map<String, DayPrice> d(double all, [double? dom]) => {'레몬$allTag': DayPrice(all, 1), if (dom != null) '레몬': DayPrice(dom, 1)};
      final t = buildTrends({
        '2026-12-07': d(1900, 3300),
        '2026-12-08': d(2700),
        '2026-12-09': d(1700),
        '2026-12-10': d(2500, 3350),
      });
      expect(t['레몬']!.days.length, 4); // 국산 2일뿐 → 수입 포함 4일
      expect(t['레몬']!.last.perKg, 2500);
      expect(t.keys.any((k) => k.contains(allTag)), isFalse); // 결과 이름에는 꼬리표 없음
    });
  });

  group('흐름 계산', () {
    test('3일 연속 상승·하락과 등락률', () {
      final t = fixtureTrends();
      final onion = t['양파']!;
      expect(onion.streak, 1);
      expect(onion.streakPct!.round(), 13); // 1,270 → 1,436
      expect(onion.dayPct!.round(), 4); // 1,380 → 1,436
      expect(onion.weekPct!.round(), 9); // 12/3 1,320 → 12/10 1,436
      expect(onion.recent.length, 5);
      final tomato = t['토마토']!;
      expect(tomato.streak, -1);
      expect(tomato.streakPct!.round(), -12); // 3,380 → 2,960
      expect(t['마늘']!.streak, 0);
    });

    test('3일이 안 되거나 하루라도 거꾸로면 연속 아님', () {
      final short = buildTrends({
        '2026-12-08': {'양파': const DayPrice(1000, 1)},
        '2026-12-09': {'양파': const DayPrice(1100, 1)},
        '2026-12-10': {'양파': const DayPrice(1200, 1)},
      });
      expect(short['양파']!.streak, 0);
      final broken = buildTrends({
        '2026-12-07': {'양파': const DayPrice(1000, 1)},
        '2026-12-08': {'양파': const DayPrice(1100, 1)},
        '2026-12-09': {'양파': const DayPrice(1050, 1)},
        '2026-12-10': {'양파': const DayPrice(1200, 1)},
      });
      expect(broken['양파']!.streak, 0);
    });

    test('품목 이름 연결: 가장 긴 이름, 가공품은 연결 안 함, 한 글자는 똑같을 때만', () {
      const names = ['토마토', '완숙토마토', '양파', '파', '마늘'];
      expect(matchPriceName('완숙토마토', '농산물', names), '완숙토마토');
      expect(matchPriceName('깐마늘', '농산물', names), '마늘');
      expect(matchPriceName('양파', '농산물', names), '양파');
      expect(matchPriceName('양파 소스', '가공식품', names), isNull);
      expect(matchPriceName('대파', '농산물', ['파']), isNull);
      expect(matchPriceName('파', '농산물', ['파']), '파');
    });
  });

  group('평소 발주량', () {
    test('최근 발주 중 가장 많이 쓴 수량, 같으면 최근 것', () {
      final s = AppState()
        ..setMarketRows([])
        ..loadDemo();
      final onion = s.itemById('onion')!;
      // 시연 데이터는 지난 입고량으로 평소 발주량을 채움 (토마토 50개, 양파 15kg)
      expect(s.usualOrderQty(s.itemById('tomato')!), 50);
      expect(s.usualOrderQty(onion), 15000);
      s.orderQtyLog.clear();
      expect(s.usualOrderQty(onion), isNull);
      s.addOrder(null, [(onion, 15000)]);
      s.addOrder(null, [(onion, 20000)]);
      s.addOrder(null, [(onion, 15000)]);
      expect(s.usualOrderQty(onion), 15000);
      s.addOrder(null, [(onion, 20000)]);
      expect(s.usualOrderQty(onion), 20000); // 2:2 → 최근 것
      for (var i = 0; i < 12; i++) {
        s.addOrder(null, [(onion, 7000)]);
      }
      expect(s.orderQtyLog['onion']!.length, 10); // 최근 10번만
      expect(s.usualOrderQty(onion), 7000);
    });
  });

  group('발주 화면', () {
    Future<void> pump(WidgetTester tester, AppState s) async {
      tester.view.physicalSize = const Size(1080, 8000);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: RestockScreen())));
      await tester.pump();
    }

    AppState demo() => AppState()
      ..setMarketRows([])
      ..loadDemo()
      ..setPriceTrends(fixtureTrends());

    testWidgets('시세는 품목 이름 옆 글자로 (12/12 밤, 1주 전 대비) · 아래 시세 흐름 카드는 없음', (tester) async {
      final s = demo();
      s.itemById('onion')!.qty = 1000; // 안전재고보다 적게
      s.itemById('tomato')!.qty = 5;
      await pump(tester, s);
      // 이름 옆: 양파 1,320 → 1,436 (+9%) · 토마토 3,450 → 2,960 (−14%) · 마늘 9,100 → 9,170 (+1%)
      Finder rowOf(String name) => find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;
      expect(find.descendant(of: rowOf('양파'), matching: find.text('▲9%')), findsOneWidget);
      expect(find.descendant(of: rowOf('완숙토마토'), matching: find.text('▼14%')), findsOneWidget);
      expect(find.descendant(of: rowOf('마늘'), matching: find.text('▲1%')), findsOneWidget);
      // 시세가 없는 품목(바질)은 글자 없음
      expect(find.descendant(of: rowOf('바질'), matching: find.textContaining('%')), findsNothing);
      // 12/12 밤: ▲▼ 설명 · 출처 줄 없음 (출처는 도매 시세 화면에)
      expect(find.textContaining('▲▼는'), findsNothing);
      expect(find.textContaining('한국농수산식품유통공사'), findsNothing);
      // 예전 카드 · 흐름선 · 배지는 없음
      expect(find.text('시세 흐름 (참고)'), findsNothing);
      expect(find.text('도매 시세 (참고)'), findsNothing);
      expect(find.text('1,436원'), findsNothing);
      expect(find.text('3일 연속 상승'), findsNothing);
      expect(find.text('1주 전 +9%'), findsNothing);
      expect(find.textContaining('경매'), findsNothing);
      for (final word in ['권장', '추천드', '넉넉히', '미리 주문', '오를 것', '내릴 것', '예상']) {
        expect(find.textContaining(word), findsNothing, reason: '"$word" 같은 권유·예측 문구가 있으면 안 됨');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('시세 글자 ▲9%를 누르면 도매 시세 화면 · 그 품목의 시세 흐름 그래프가 맨 위 (줄 체크는 그대로)', (tester) async {
      final s = demo();
      s.itemById('onion')!.qty = 1000;
      s.itemById('tomato')!.qty = 5;
      await pump(tester, s);
      final onionChecked = find.byKey(const ValueKey('qty-onion'));
      expect(onionChecked, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pct-onion')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('도매 시세'), findsOneWidget);
      expect(find.text('시세 흐름 (참고)'), findsOneWidget);
      expect(find.text('1,436원'), findsOneWidget); // 양파 시세 줄
      // 양파가 토마토 · 마늘보다 위
      double y(String t) => tester.getTopLeft(find.text(t).first).dy;
      expect(y('양파'), lessThan(y('완숙토마토')));
      expect(y('양파'), lessThan(y('마늘')));
      expect(find.textContaining('한국농수산식품유통공사'), findsWidgets); // 출처는 여기
      // 뒤로 가면 발주 화면 그대로 (양파 체크도 그대로)
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(onionChecked, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('시세를 아직 못 받았으면 글자 · 출처 줄 · ▲▼ 설명 모두 없음', (tester) async {
      final s = AppState()
        ..setMarketRows([])
        ..loadDemo();
      s.itemById('tomato')!.qty = 5;
      await pump(tester, s);
      expect(find.textContaining('%'), findsNothing);
      expect(find.textContaining('시세'), findsNothing);
      expect(find.text('완숙토마토'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('수량 기본값 = 평소 발주량', (tester) async {
      final s = demo();
      final onion = s.itemById('onion')!..qty = 1000;
      s.addOrder(null, [(onion, 7000)]);
      s.addOrder(null, [(onion, 7000)]);
      s.expectedDeliveries.clear(); // 받은 셈 치고 (입고 예정이 남아 있으면 발주 목록에서 빠짐)
      await pump(tester, s);
      expect(find.widgetWithText(TextField, '7000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
