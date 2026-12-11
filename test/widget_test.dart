import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/main.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  // 12/11 홈 개편: 홈은 프로필 카드 + '우리 가게' 카드(초기 등록 후). 스플래시·로그인은 Firebase가 필요해서
  // 시연 데이터를 넣은 앱 틀(MainShell)을 바로 띄운다.
  testWidgets('홈 화면과 하단 메뉴가 표시된다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final s = AppState()
      ..loadDemo()
      ..setMarketRows([]);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: MainShell())),
    );
    await tester.pump();
    expect(find.text('안녕하세요,'), findsOneWidget);
    expect(find.text('사장님'), findsOneWidget);
    expect(find.text('우리 가게'), findsOneWidget);
    expect(find.text('재고'), findsOneWidget);
  });
}
