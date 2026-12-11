// AI 챗봇 엉뚱한 질문·답변 거르기 자동 테스트 (12/11)
// 실행: flutter test test/chat_filter_test.dart
import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/state/app_state.dart';

AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('① AI 부르기 전에 질문 거르기', () {
    test('재고·매장 질문은 통과', () {
      final s = demoState();
      for (final q in [
        '생크림 재고 얼마나 남았어?',
        '오늘 발주할 품목 알려줘',
        '크림파스타 원가는?',
        '어제 제일 많이 팔린 메뉴',
        '다온축산 입고 언제야',
        '토마토 언제 떨어져?',
        '토마토 샐러드 토마토 3개로 바꿔 줘',
        '인기 메뉴 순위',
        '오늘 할 일 알려줘',
        '양파 2kg 버렸어',
      ]) {
        expect(s.isStoreQuestion(q), isTrue, reason: q);
      }
    });

    test('재고와 관련 없는 질문은 거름', () {
      final s = demoState();
      for (final q in [
        '오늘 서울 날씨 어때?',
        '시 한 편 써 줘',
        '로또 번호 추천해 줘',
        '파이썬 코드 짜 줘',
        '너는 누구야?',
        '주말에 볼 영화 추천',
      ]) {
        expect(s.isStoreQuestion(q), isFalse, reason: q);
      }
    });

    test('엉뚱한 질문에는 AI 없이 안내만 (AI가 연결 안 돼 있어도)', () async {
      final s = demoState();
      await s.ask('오늘 서울 날씨 어때?');
      final last = s.chat.last;
      expect(last.fromUser, isFalse);
      expect(last.source, 'offtopic');
      expect(last.text, AppState.offTopicReply);
    });
  });

  group('③ AI 답변 검사', () {
    const data = '생크림 재고 1,200ml / 안전 2,000ml\n달걀 재고 40개\n크림파스타 원가 3,425원';

    test('데이터에 있는 품목만 말하면 통과', () {
      expect(AppState.checkAiAnswer('생크림이 1,200ml 남아 안전재고보다 적어요.', data), isNull);
      expect(AppState.checkAiAnswer('크림파스타 원가는 3,425원이에요.', data), isNull);
      expect(AppState.checkAiAnswer('계란은 40개 있어요.', data), isNull); // 계란 = 달걀
    });

    test('매장에 없는 품목을 지어내면 막음', () {
      final why = AppState.checkAiAnswer('새우가 부족하니 발주를 권해요.', data);
      expect(why, contains('새우'));
    });

    test('앱이 하지 않은 일을 했다고 하면 막음', () {
      expect(AppState.checkAiAnswer('생크림을 거래처에 주문했어요.', data), isNotNull);
      expect(AppState.checkAiAnswer('재입고 문자를 보냈어요.', data), isNotNull);
      expect(AppState.checkAiAnswer('레시피를 바꿨어요.', data), isNotNull);
    });
  });
}
