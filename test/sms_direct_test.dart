// 발주 문자 바로 보내기 (12/13) 자동 테스트: 문자 앱을 열지 않고 앱 안에서 보내면 입고 예정에 저장
// 실제 발송은 안드로이드 MainActivity의 picgo/sms (여기서는 그 자리를 흉내 냄). 실제 문자는 유심 있는 폰에서 확인
// 실행: flutter test test/sms_direct_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:app_picgo/screens/restock_screen.dart';
import 'package:app_picgo/services/sms_service.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('picgo/sms');

  test('안드로이드 결과 글자 → 결과', () {
    expect(SmsService.resultOf('sent'), SmsResult.sent);
    expect(SmsService.resultOf('pending'), SmsResult.pending);
    expect(SmsService.resultOf('denied'), SmsResult.denied);
    expect(SmsService.resultOf('failed'), SmsResult.failed);
    expect(SmsService.resultOf(null), SmsResult.failed);
  });

  group('발주 화면 [발주 문자 보내기]', () {
    final calls = <Map>[];
    late String reply;
    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add({'method': call.method, ...?(call.arguments as Map?)});
        return reply;
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    /// 시연 가게에서 토마토가 모자라게 → 긴급 발주 화면 (한빛식자재, 토마토 체크)
    Future<AppState> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 8000);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      final s = AppState()
        ..loadDemo()
        ..setMarketRows([]);
      s.itemById('tomato')!.qty = 1;
      await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const MaterialApp(home: RestockScreen(supplierId: 'supA'))));
      await tester.pump();
      return s;
    }

    testWidgets('보내지면 문자 앱 없이 바로 입고 예정에 저장 · 전화번호는 숫자만', (tester) async {
      reply = 'sent';
      final s = await open(tester);
      final before = s.expectedDeliveries.length;
      final body = tester.widgetList<TextField>(find.byType(TextField)).map((f) => f.controller!.text).firstWhere((t) => t.contains('입고 요청'));
      await tester.tap(find.text('발주 문자 보내기'));
      await tester.pump();
      await tester.pump();
      expect(calls, hasLength(1));
      expect(calls.single['method'], 'send');
      expect(calls.single['phone'], '01046167155');
      expect(calls.single['body'], body);
      expect(s.expectedDeliveries.length, before + 1);
      // 12/13: 긴급 발주는 거래처 답장 전까지 '확인 전' (홈에서 [확인됨])
      expect(find.textContaining('한빛식자재에 긴급 발주 문자를 보냈어요.'), findsOneWidget);
      expect((s.expectedDeliveries.last.kind, s.expectedDeliveries.last.confirmed), ('긴급', false));
      expect(find.textContaining('문자 앱'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('전송 결과가 늦으면: 저장하고 문자 앱에서 확인하라고 안내 (두 번 보내지 않게)', (tester) async {
      reply = 'pending';
      final s = await open(tester);
      final before = s.expectedDeliveries.length;
      await tester.tap(find.text('발주 문자 보내기'));
      await tester.pump();
      await tester.pump();
      expect(s.expectedDeliveries.length, before + 1);
      expect(find.textContaining('전송 확인이 늦어요'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
