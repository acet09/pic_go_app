import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/main.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  testWidgets('홈 화면과 하단 메뉴가 표시된다', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(create: (_) => AppState(), child: const PicGoApp()),
    );
    expect(find.text('안녕하세요, 사장님!'), findsOneWidget);
    expect(find.text('재고'), findsOneWidget);
  });
}
