// 공공 도매 시세 자동 테스트 (12/6)
// 실행: flutter test test/market_test.dart
// test/fixtures/market_recent_20261206.json = 2026-12-06에 실제로 받은 API 응답 (조사일 12/1)
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/models/market.dart';
import 'package:app_picgo/screens/cost_screen.dart';
import 'package:app_picgo/screens/market_screen.dart';
import 'package:app_picgo/screens/report_screen.dart';
import 'package:app_picgo/screens/restock_screen.dart';
import 'package:app_picgo/state/app_state.dart';
import 'package:app_picgo/widgets/market_price.dart';

final _now = DateTime(2026, 12, 6);

List<MarketPrice> fixtureRows() =>
    parseMarketRows(jsonDecode(File('test/fixtures/market_recent_20261206.json').readAsStringSync()), now: _now);

AppState demoWithMarket() => AppState()
  ..loadDemo()
  ..setMarketRows(fixtureRows(), fetchedAt: _now);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('응답 읽기', () {
    test('오래된 조사분(2011년·2022년 등)은 버리고 최근 30일만 남긴다', () {
      final rows = fixtureRows();
      expect(rows.length, greaterThan(200));
      for (final r in rows) {
        expect(_now.difference(r.date).inDays, lessThanOrEqualTo(30), reason: '${r.itemName} ${r.date}');
      }
      // 축산물은 2022년 이전 자료뿐이라 모두 빠짐
      expect(rows.where((r) => r.itemName == '쇠고기' || r.itemName == '우유'), isEmpty);
    });

    test('잘못된 응답은 빈 목록', () {
      expect(parseMarketRows(null), isEmpty);
      expect(parseMarketRows({'OpenAPI_ServiceResponse': {}}), isEmpty);
      expect(parseMarketRows({'response': {'body': {'items': ''}}}), isEmpty);
    });

    test('한 줄뿐인 응답(객체)도 읽는다', () {
      final rows = parseMarketRows({
        'response': {
          'body': {
            'items': {
              'item': {
                'exmn_ymd': '20261201', 'exmn_dd_prc': '21540', 'item_cd': '245', 'item_nm': '양파', 'vrty_cd': '00', 'vrty_nm': '양파',
                'grd_cd': '04', 'grd_nm': '상품', 'se_cd': '02', 'se_nm': '중도매', 'unit': 'kg', 'unit_sz': '15',
                'ww1_bfr_prc': '20680', 'mm1_bfr_prc': null, 'yy1_bfr_prc': '18040',
              }
            }
          }
        }
      }, now: _now);
      expect(rows.length, 1);
      expect(rows.first.unitText, '15kg');
      expect(rows.first.monthPct, isNull); // 한 달 전 가격이 없으면 등락률도 없음
      expect(rows.first.weekPct, closeTo(4.16, 0.01));
    });
  });

  group('우리 품목과 연결', () {
    final rows = fixtureRows();

    test('양파: 중도매 상품 15kg, 1주 +4%, 1개월 +13%', () {
      final m = matchMarket('양파', '농산물', rows)!;
      expect(m.itemName, '양파');
      expect(m.seName, '중도매');
      expect(m.gradeName, '상품');
      expect(m.unitText, '15kg');
      expect(m.price, 21540);
      expect(m.weekPct!.round(), 4);
      expect(m.monthPct!.round(), 13);
      expect(m.yearPct!.round(), 19);
      expect(m.dateText, '12/1');
    });

    test('완숙토마토 → 토마토 (방울토마토 아님), 1개월 -18%', () {
      final m = matchMarket('완숙토마토', '농산물', rows)!;
      expect(m.itemName, '토마토');
      expect(m.price, 15900);
      expect(m.unitText, '5kg');
      expect(m.monthPct!.round(), -18);
    });

    test('양배추 → 양배추 (배추 아님)', () {
      final m = matchMarket('양배추', '농산물', rows)!;
      expect(m.itemName, '양배추');
      expect(m.price, 7454);
      expect(m.monthPct!.round(), -29);
    });

    test('마늘 → 깐마늘(국산), 항상 같은 줄(대서 상품)', () {
      final m = matchMarket('마늘', '농산물', rows)!;
      expect(m.itemName, '깐마늘(국산)');
      expect(m.kindName, '깐마늘(대서)');
      expect(m.price, 183000);
      expect(matchMarket('마늘', '농산물', rows.reversed.toList())!.price, 183000);
    });

    test('가공품·유제품·시세 없는 품목은 연결하지 않는다', () {
      expect(matchMarket('레몬즙 원액', '가공식품', rows), isNull); // 레몬 시세가 있어도 원물이 아님
      expect(matchMarket('우유', '유제품', rows), isNull);
      expect(matchMarket('돼지등심', '축산물', rows), isNull);
      expect(matchMarket('달걀', '축산물', rows), isNull);
      expect(matchMarket('바질', '농산물', rows), isNull);
      expect(matchMarket('', '농산물', rows), isNull);
    });

    test('시연 데이터 22개 중 시세가 붙는 것은 토마토·양파·마늘·양배추', () {
      final s = demoWithMarket();
      expect(s.marketItems.map((e) => e.$1.id).toSet(), {'tomato', 'onion', 'garlic', 'cabbage'});
    });
  });

  group('화면 (정보만 보여 주고 권유하지 않는다)', () {
    Future<void> pump(WidgetTester tester, AppState s, Widget page) async {
      tester.view.physicalSize = const Size(1080, 8000);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(home: page)));
      await tester.pump();
    }

    void expectNoAdvice() {
      for (final word in ['권장', '추천드', '넉넉히', '미리 주문', '오를 것', '내릴 것', '예상']) {
        expect(find.textContaining(word), findsNothing, reason: '시세 영역에 "$word" 같은 권유·예측 문구가 있으면 안 됨');
      }
    }

    testWidgets('시세 카드: 가격과 1주·1개월·1년 전 대비 등락', (tester) async {
      final s = demoWithMarket();
      await pump(tester, s, const Scaffold(body: SingleChildScrollView(child: MarketPriceCard())));
      expect(find.text('도매 시세 (참고)'), findsOneWidget);
      expect(find.text('21,540원'), findsOneWidget); // 양파
      expect(find.text(' / 15kg'), findsOneWidget);
      expect(find.text('1주 전 +4%'), findsOneWidget);
      expect(find.text('1달 전 +13%'), findsOneWidget);
      expect(find.textContaining('1년 전'), findsNothing); // 12/14: 어제 · 1주 전 · 1달 전만
      expect(find.textContaining('어제 '), findsWidgets);
      expect(find.text('1달 전 -18%'), findsOneWidget); // 토마토
      expect(find.text('1달 전 -29%'), findsOneWidget); // 양배추
      expect(find.textContaining('한국농수산식품유통공사'), findsNothing); // 12/14: 맨 아래 조사일·출처 문구를 뺌
      expect(find.textContaining('거래처 납품가와는 달라요'), findsNothing);
      expectNoAdvice();
      expect(tester.takeException(), isNull);
    });

    testWidgets('시세가 없으면 카드를 그리지 않는다', (tester) async {
      final s = AppState()
        ..loadDemo()
        ..setMarketRows([]);
      await pump(tester, s, const Scaffold(body: MarketPriceCard()));
      expect(find.text('도매 시세 (참고)'), findsNothing);
    });

    testWidgets('발주 화면: 시세 카드도 품목 이름 옆 글자도 없음 (12/13 사용자 요청으로 ▲▼% 뺌)', (tester) async {
      final s = demoWithMarket();
      await pump(tester, s, const RestockScreen());
      expect(find.text('긴급 발주'), findsOneWidget);
      expect(find.text('도매 시세 (참고)'), findsNothing);
      expect(find.text('21,540원'), findsNothing);
      if (find.text('양파').evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('group-농산물'))); // 체크된 품목이 없으면 접혀 있음
        await tester.pump();
      }
      // 예전에 보이던 토마토 −9% · 양파 +4% · 마늘 +1% · 양배추 −5%
      for (final t in ['▼9%', '▲4%', '▲1%', '▼5%']) {
        expect(find.text(t), findsNothing, reason: t);
      }
      expect(find.textContaining('한국농수산식품유통공사'), findsNothing); // 출처 줄은 도매 시세 화면에만
      expectNoAdvice();
      expect(tester.takeException(), isNull);
    });

    testWidgets('발주 화면: 품목 줄에는 시세 문장을 넣지 않는다 (12/11 시안: ▲/▼ 배지만, test/daily_price_test.dart)', (tester) async {
      final s = demoWithMarket();
      s.itemById('onion')!.qty = 1000; // 안전재고 5,000g보다 적게
      await pump(tester, s, const RestockScreen());
      expect(find.textContaining('1주 전보다 +4%'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('발주 화면: 시세가 있어도 품목 줄에 ▲▼% 없음 (12/13 사용자 요청으로 뺌)', (tester) async {
      final s = demoWithMarket();
      for (final x in s.items) {
        x.qty = x.safe * 3;
      }
      await pump(tester, s, const RestockScreen());
      // 급한 품목이 없으면 첫 거래처(한빛식자재) 품목이 체크 없이 → 농산물 시세
      expect(s.suppliers.first.name, '한빛식자재');
      expect(find.textContaining('모자란 품목은 없어요'), findsNothing); // 12/12 밤: 설명 글 없음
      await tester.tap(find.byKey(const ValueKey('group-농산물'))); // 부족 품목이 없으면 접혀 있음
      await tester.pump();
      expect(find.text('양파'), findsOneWidget);
      expect(find.text('▲4%'), findsNothing); // 양파 시세는 도매 시세 화면에서만
      expect(find.textContaining('%'), findsNothing);
      expect(find.text('도매 시세 (참고)'), findsNothing);
    });

    testWidgets('도매 시세 화면: 우리 품목 4개의 시세만 따로 본다', (tester) async {
      final s = demoWithMarket();
      await pump(tester, s, const MarketScreen());
      expect(find.text('도매 시세'), findsOneWidget);
      expect(find.text('도매 시세 (참고)'), findsOneWidget);
      for (final name in ['완숙토마토', '양파', '마늘', '양배추']) {
        expect(find.textContaining(name), findsWidgets, reason: name);
      }
      expect(find.text('21,540원'), findsOneWidget);
      expectNoAdvice();
      expect(tester.takeException(), isNull);
    });

    testWidgets('도매 시세 화면: 해당 품목이 없으면 안내', (tester) async {
      final s = AppState()
        ..loadDemo()
        ..setMarketRows([]);
      await pump(tester, s, const MarketScreen());
      expect(find.textContaining('시세가 있는 품목이 없어요'), findsOneWidget);
    });

    testWidgets('통계 기록: 탭 3개, 처음에는 재고 흐름', (tester) async {
      final s = demoWithMarket();
      await pump(tester, s, const ReportScreen());
      expect(find.text('통계 기록'), findsOneWidget);
      expect(find.text('판매·입고'), findsOneWidget);
      expect(find.text('가격·시세'), findsOneWidget);
      expect(find.text('재고 흐름'), findsNWidgets(2)); // 탭 이름 + 대시보드 제목
      expect(find.text('← 돌아가기'), findsOneWidget); // 돌아가기는 탭 위에 하나만
      // 다른 탭 내용은 아직 안 보임
      expect(find.text('도매 시세 (참고)'), findsNothing);
      expect(find.text('거래처별 입고 내역'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('통계 기록: 가격·시세 탭을 누르면 원가와 도매 시세가 바로 보인다', (tester) async {
      final s = demoWithMarket();
      await pump(tester, s, const ReportScreen());
      await tester.tap(find.text('가격·시세'));
      await tester.pump();
      expect(find.text('메뉴별 원가 (1개 기준)'), findsOneWidget);
      expect(find.text('도매 시세 (참고)'), findsOneWidget);
      expect(find.text('21,540원'), findsOneWidget);
      expect(find.text('거래처별 입고 내역'), findsNothing);
      expectNoAdvice();

      await tester.tap(find.text('판매·입고'));
      await tester.pump();
      expect(find.text('거래처별 입고 내역'), findsOneWidget);
      expect(find.textContaining('POS 판매'), findsOneWidget);
      expect(find.text('입고 검수 결과 (마지막 명세표)'), findsOneWidget);
      expect(find.text('도매 시세 (참고)'), findsNothing);

      await tester.tap(find.text('재고 흐름').first);
      await tester.pump();
      expect(find.text('거래처별 입고 내역'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('통계 기록: 처음 열 탭을 정할 수 있다', (tester) async {
      final s = demoWithMarket();
      await pump(tester, s, const ReportScreen(initialTab: ReportScreen.tabPrice));
      expect(find.text('도매 시세 (참고)'), findsOneWidget);
      expect(find.text('거래처별 입고 내역'), findsNothing);
    });

    testWidgets('통계 기록: 판매·입고 탭으로 열기', (tester) async {
      final s = demoWithMarket();
      await pump(tester, s, const ReportScreen(initialTab: ReportScreen.tabSales));
      expect(find.text('거래처별 입고 내역'), findsOneWidget);
      expect(find.text('도매 시세 (참고)'), findsNothing);
    });

    testWidgets('원가 화면: 시세 카드가 보인다', (tester) async {
      final s = demoWithMarket();
      await pump(tester, s, const CostScreen());
      expect(find.text('메뉴 원가'), findsOneWidget);
      expect(find.text('도매 시세 (참고)'), findsOneWidget);
      expectNoAdvice();
      expect(tester.takeException(), isNull);
    });
  });
}
