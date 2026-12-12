// 새 거래처 등록 맨 위 [사진으로 등록] (12/12) — 누르면 입고 탭(입고 검수)으로
// 거래처 관리의 [거래처 추가]에서만 보임. 명세서 화면에서 넘어온 등록·거래처 수정 화면에는 없음
// 실행: flutter test test/supplier_photo_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/screens/settings_screen.dart';
import 'package:app_picgo/state/app_state.dart';

AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(WidgetTester tester, AppState s, Widget home) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: MaterialApp(home: home)));
    await tester.pump();
  }

  testWidgets('거래처 관리 [거래처 추가] → 맨 위에 [사진으로 등록], 아래에 직접 입력칸', (tester) async {
    await pump(tester, demoState(), const SuppliersScreen());
    await tester.ensureVisible(find.text('거래처 추가'));
    await tester.tap(find.text('거래처 추가'));
    await tester.pumpAndSettle();
    expect(find.text('새 거래처 등록'), findsOneWidget);
    expect(find.text('사진으로 등록'), findsOneWidget);
    expect(find.text('명세서 한 장으로 거래처·품목을 한 번에'), findsOneWidget);
    expect(find.text('또는 직접 입력'), findsOneWidget);
    expect(find.text('거래처 이름'), findsOneWidget);
    expect(find.text('등록하기'), findsOneWidget);
    // [사진으로 등록]이 입력칸보다 위
    expect(tester.getTopLeft(find.text('사진으로 등록')).dy, lessThan(tester.getTopLeft(find.text('거래처 이름')).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('명세서 화면에서 넘어온 새 거래처 등록에는 [사진으로 등록] 없음', (tester) async {
    await pump(tester, demoState(), const SupplierEditScreen(initialName: '한빛식자재', backLabel: '입고 검수'));
    expect(find.text('새 거래처 등록'), findsOneWidget);
    expect(find.text('사진으로 등록'), findsNothing);
    expect(find.text('또는 직접 입력'), findsNothing);
  });

  testWidgets('거래처 수정 화면에는 [사진으로 등록] 없음', (tester) async {
    final s = demoState();
    await pump(tester, s, SupplierEditScreen(supplierId: s.suppliers.first.id, photo: true));
    expect(find.text('거래처 수정'), findsOneWidget);
    expect(find.text('사진으로 등록'), findsNothing);
  });

  // 12/12: 따로 등록 화면을 열지 않고 입고 검수(입고 탭 촬영)로 보냄
  testWidgets('[사진으로 등록] → 입고 탭(입고 검수)으로, 아무것도 먼저 등록하지 않음', (tester) async {
    final s = demoState();
    final before = s.suppliers.length;
    await pump(tester, s, const SupplierEditScreen(photo: true));
    await tester.tap(find.text('사진으로 등록'));
    await tester.pump();
    expect(s.tab, AppState.tabIntake);
    expect(find.textContaining('바로 입고 검수로 이어져요'), findsOneWidget);
    expect(s.suppliers.length, before);
    await tester.pump(const Duration(seconds: 5));
  });
}
