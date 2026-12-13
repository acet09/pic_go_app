// 12/13: 긴급 발주 뒤 거래처 답장 문자 → 수락이면 자동으로 [확인됨] (AI가 안 되면 글자 규칙으로 판정)
import 'package:app_picgo/services/sms_service.dart';
import 'package:app_picgo/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 13, 18, 0);

  test('글자 규칙 판정: 수락 · 거절 · 모름', () {
    for (final t in ['네, 오늘 오후 2시 납품 가능합니다', '넵 보내드릴게요', '가능합니다', '알겠습니다 내일 갑니다', 'ok']) {
      expect(AppState.replyVerdictByRule(t), 'accept', reason: t);
    }
    for (final t in ['오늘은 불가능합니다', '죄송합니다 토마토 품절이에요', '오늘은 어렵습니다', '안됩니다']) {
      expect(AppState.replyVerdictByRule(t), 'decline', reason: t);
    }
    for (final t in ['확인해보고 연락드릴게요', '몇 시까지 필요하세요?', '잠시만요', '광고 문자입니다']) {
      expect(AppState.replyVerdictByRule(t), 'unknown', reason: t);
    }
  });

  test('답장에 적힌 입고일', () {
    expect(AppState.replyDate('네 오늘 2시 가능합니다', now), DateTime(2026, 12, 13));
    expect(AppState.replyDate('내일 오전에 갑니다', now), DateTime(2026, 12, 14));
    expect(AppState.replyDate('모레 보내드릴게요', now), DateTime(2026, 12, 15));
    expect(AppState.replyDate('12/16 납품 가능', now), DateTime(2026, 12, 16));
    expect(AppState.replyDate('1월 5일에 됩니다', now), DateTime(2027, 1, 5));
    expect(AppState.replyDate('가능합니다', now), isNull);
  });

  test('AI 판정 글 읽기', () {
    expect(AppState.parseAiReplyVerdict('ACCEPT|2026-12-14', now), ('accept', DateTime(2026, 12, 14)));
    expect(AppState.parseAiReplyVerdict('ACCEPT|-', now), ('accept', null));
    expect(AppState.parseAiReplyVerdict('ACCEPT|2020-01-01', now), ('accept', null)); // 지난 날짜는 버림
    expect(AppState.parseAiReplyVerdict('DECLINE', now), ('decline', null));
    expect(AppState.parseAiReplyVerdict('unknown', now), ('unknown', null));
    expect(AppState.parseAiReplyVerdict('네 가능해요', now), isNull);
    expect(AppState.parseAiReplyVerdict(null, now), isNull);
  });

  test('전화번호 맞추기', () {
    expect(SmsService.normalizePhone('+82 10-1234-5678'), '01012345678');
    expect(SmsService.normalizePhone('010-1234-5678'), '01012345678');
  });

  group('답장이 오면', () {
    late AppState s;
    late String phone;
    setUp(() {
      s = AppState()..loadDemo();
      final sup = s.suppliers.firstWhere((x) => x.id == 'supA');
      phone = sup.phone;
      s.addOrder(sup, [(s.itemById('tomato')!, 50)], kind: '긴급', confirmed: false);
      expect(s.unconfirmedDeliveries, hasLength(1));
    });

    test('수락 + 내일 → 자동 확인 · 내일 입고 예정', () async {
      await s.handleSupplierReply('+82${phone.replaceAll('-', '').substring(1)}', '네 내일 오전에 보내드릴게요', now: now);
      expect(s.unconfirmedDeliveries, isEmpty);
      final e = s.expectedDeliveries.last;
      expect((e.confirmed, e.date), (true, '2026-12-14'));
      expect(s.orderNotice.value, contains('12/14 입고로 자동 처리했어요.'));
    });

    test('수락인데 날짜 말이 없으면 오늘 입고', () async {
      await s.handleSupplierReply(phone, '네 가능합니다', now: now);
      expect(s.expectedDeliveries.last.date, '2026-12-13');
      expect(s.orderNotice.value, contains('오늘 입고로 자동 처리했어요.'));
    });

    test('거절 · 애매한 답은 그대로 두고 알리기만', () async {
      await s.handleSupplierReply(phone, '죄송합니다 오늘은 품절입니다', now: now);
      expect(s.unconfirmedDeliveries, hasLength(1));
      expect(s.orderNotice.value, contains('발주가 어렵다고 답했어요.'));
      await s.handleSupplierReply(phone, '확인해보고 연락드릴게요', now: now);
      expect(s.unconfirmedDeliveries, hasLength(1));
      expect(s.orderNotice.value, contains('답장이 왔어요. 확인해 주세요.'));
    });

    test('다른 번호에서 온 문자는 무시', () async {
      await s.handleSupplierReply('010-9999-8888', '네 가능합니다', now: now);
      expect(s.unconfirmedDeliveries, hasLength(1));
    });
  });
}
