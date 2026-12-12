// 홈 '우리 가게' 카드 단순화 (12/12): 스크롤 없이 한 화면, 숫자 칸 크게, 탭마다 제 역할 버튼만
// 품목 = [재고 목록]·[폐기 등록] / 메뉴 = [메뉴 등록] / 거래처 = [발주하기]·[거래처 관리]
// 실행: flutter test test/home_simple_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/main.dart';
import 'package:app_picgo/screens/home_screen.dart';
import 'package:app_picgo/screens/restock_screen.dart';
import 'package:app_picgo/screens/settings_screen.dart' show SuppliersScreen;
import 'package:app_picgo/screens/usage_screen.dart';
import 'package:app_picgo/state/app_state.dart';
import 'package:app_picgo/widgets/common.dart' show fmt;

AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 시연 폰과 같은 화면 (411 × 891dp)
  Future<void> pumpPhone(WidgetTester tester, AppState s) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: MainShell())));
    await tester.pump();
  }

  // MainShell의 AI 탭은 테스트에서 '모델 고르는 중' 막대가 계속 움직여서 pumpAndSettle 대신 시간만큼 넘김
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder homeScroll() => find.descendant(of: find.byType(HomeScreen), matching: find.byType(Scrollable)).first;
  double maxScroll(WidgetTester tester) => tester.state<ScrollableState>(homeScroll()).position.maxScrollExtent;

  testWidgets('목록은 버튼 위 빈 곳까지 채우고, 넘치면 목록 안에서만 밀어 봄', (tester) async {
    final s = demoState();
    await pumpPhone(tester, s);
    expect(find.text('품목 ${s.items.length}개'), findsOneWidget);
    expect(find.textContaining('안전 ').evaluate().length, greaterThan(4)); // 예전엔 4줄까지
    expect(find.textContaining('밀어 올리면'), findsNothing); // 남은 개수 문구는 뺌 (12/12)
    expect(maxScroll(tester), 0); // 홈 화면 자체는 그대로 한 화면
  });

  testWidgets('정렬: 이름순(처음) → 재고 적은 순, 탭을 옮겼다 와도 기억', (tester) async {
    final s = demoState();
    double ratio(x) => x.qty / x.safe;
    final byName = [...s.items]..sort((a, b) => a.name.compareTo(b.name));
    final byRatio = [...s.items]..sort((a, b) => ratio(a).compareTo(ratio(b)));
    await pumpPhone(tester, s);
    double y(String name) => tester.getTopLeft(find.text(name).first).dy;
    expect(find.text('이름순'), findsOneWidget);
    expect(find.text('급한 순'), findsNothing);
    expect(y(byName[0].name), lessThan(y(byName[1].name)));

    await tester.tap(find.text('이름순'));
    await settle(tester);
    expect(find.text('최근 입고순'), findsOneWidget);
    await tester.tap(find.text('재고 적은 순'));
    await settle(tester);
    expect(find.text('재고 적은 순'), findsOneWidget);
    expect(y(byRatio[0].name), lessThan(y(byRatio[1].name)));

    await tester.tap(find.text('거래처'));
    await settle(tester);
    expect(find.text('이름순'), findsOneWidget); // 거래처 탭은 따로
    await tester.tap(find.text('품목'));
    await settle(tester);
    expect(find.text('재고 적은 순'), findsOneWidget);

    // 다른 테스트를 위해 되돌림
    await tester.tap(find.text('재고 적은 순'));
    await settle(tester);
    await tester.tap(find.text('이름순').last);
    await settle(tester);
  });

  testWidgets('세 탭 모두 스크롤 없이 한 화면에 들어감', (tester) async {
    await pumpPhone(tester, demoState());
    expect(maxScroll(tester), 0);
    for (final tab in ['메뉴', '거래처', '품목']) {
      await tester.tap(find.text(tab));
      await settle(tester);
      expect(maxScroll(tester), 0, reason: '$tab 탭');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('숫자 칸: 큰 숫자 + 개·곳, 위 메뉴 안내 줄 없음', (tester) async {
    final s = demoState();
    await pumpPhone(tester, s);
    expect(find.text('${s.items.length} 개'), findsOneWidget);
    expect(find.text('${s.menus.length} 개'), findsOneWidget);
    expect(find.text('${s.suppliers.length} 곳'), findsOneWidget);
    expect(find.text('메뉴를 넣으면 재고가 저절로 빠져요'), findsNothing);
  });

  testWidgets('품목 탭: [재고 목록]은 재고 탭, [폐기 등록]은 폐기를 고른 채로', (tester) async {
    final s = demoState();
    await pumpPhone(tester, s);
    expect(find.text('발주하기'), findsNothing); // 발주는 거래처 탭으로 옮김
    expect(find.textContaining('보기'), findsNothing); // 예전 [전체 n개 보기]
    await tester.tap(find.text('폐기 등록'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(UsageScreen), findsOneWidget);
    expect(find.text('폐기 기록하기'), findsOneWidget);
    Navigator.of(tester.element(find.byType(UsageScreen))).pop();
    await settle(tester);
    await tester.tap(find.text('재고 목록'));
    await settle(tester);
    expect(s.tab, AppState.tabStock);
    expect(s.stockFilter, 'all');
  });

  testWidgets('메뉴 탭: 버튼은 [메뉴 등록] 하나', (tester) async {
    await pumpPhone(tester, demoState());
    await tester.tap(find.text('메뉴'));
    await settle(tester);
    expect(find.text('메뉴 등록'), findsOneWidget);
    expect(find.text('원가 자세히'), findsNothing);
    expect(find.text('메뉴·레시피'), findsNothing);
  });

  testWidgets('거래처 탭: [발주하기]는 [정기 발주]·[긴급 발주] 두 버튼 → 긴급 발주 화면', (tester) async {
    await pumpPhone(tester, demoState());
    await tester.tap(find.text('거래처'));
    await settle(tester);
    expect(find.text('입고하러 가기'), findsNothing);
    expect(find.text('거래처 관리'), findsOneWidget);
    await tester.tap(find.text('발주하기'));
    await settle(tester);
    expect(find.text('정기 발주'), findsOneWidget);
    expect(find.text('긴급 발주'), findsOneWidget);
    expect(find.byType(RestockScreen), findsNothing);
    await tester.tap(find.text('긴급 발주'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(RestockScreen), findsOneWidget);
    expect(find.byType(SuppliersScreen), findsNothing);
  });

  testWidgets('품목 줄: 재고 숫자는 크게 따로, 안전재고는 그 아래 · 거래처 줄에 문자 아이콘 없음', (tester) async {
    final s = demoState();
    final first = ([...s.items]..sort((a, b) => a.name.compareTo(b.name))).first; // 이름순 맨 위
    await pumpPhone(tester, s);
    expect(find.text('안전 ${fmt(first.safe)}${first.unit}'), findsOneWidget);
    expect(find.textContaining(' / 안전 '), findsNothing);
    await tester.tap(find.text('거래처'));
    await settle(tester);
    expect(find.byIcon(Icons.sms_rounded), findsNothing);
  });

  testWidgets('메뉴 줄: 만들 수 있는 개수 · 가격 · 오늘 판매만 (원가·마진·먼저 떨어지는 재료 없음)', (tester) async {
    final s = demoState();
    await pumpPhone(tester, s);
    await tester.tap(find.text('메뉴'));
    await settle(tester);
    expect(find.textContaining('개 가능').evaluate().isNotEmpty || find.text('지금 못 만들어요').evaluate().isNotEmpty, isTrue);
    expect(find.textContaining('오늘 '), findsWidgets);
    expect(find.textContaining('원가'), findsNothing);
    expect(find.textContaining('마진'), findsNothing);
    expect(find.textContaining('먼저 떨어져요'), findsNothing);
    await tester.tap(find.text('이름순'));
    await settle(tester);
    expect(find.text('오늘 판매순'), findsOneWidget);
    expect(find.text('마진 높은 순'), findsNothing);
    await tester.tapAt(const Offset(5, 5)); // 메뉴 닫기
    await settle(tester);
  });

  testWidgets('[발주하기] › [정기 발주]는 거래처 관리의 정기 발주 탭', (tester) async {
    await pumpPhone(tester, demoState());
    await tester.tap(find.text('거래처'));
    await settle(tester);
    await tester.tap(find.text('발주하기'));
    await settle(tester);
    await tester.tap(find.text('정기 발주'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(RestockScreen), findsNothing);
    expect(tester.widget<SuppliersScreen>(find.byType(SuppliersScreen)).initialTab, 1);
  });
}
