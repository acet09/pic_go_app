import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 문자 바로 보내기 결과
enum SmsResult {
  sent, // 보냄
  pending, // 보냈는데 전송 결과가 늦게 옴 (문자 앱에서 확인)
  denied, // 문자 권한을 허용하지 않음
  failed, // 못 보냄 (유심 없음·비행기 모드 등)
  unsupported, // 안드로이드가 아님 (아이폰·웹)
}

/// 12/13: 발주 문자를 문자 앱을 열지 않고 앱 안에서 바로 보냄 (안드로이드만, 처음 한 번 문자 권한 허용 창).
/// 실제 보내기는 android/.../MainActivity.kt의 picgo/sms. 보내지 못하면 부르는 쪽이 예전처럼 문자 앱을 염.
/// 전화번호·문자 내용은 로그에 남기지 않음
class SmsService {
  SmsService._();

  static const _channel = MethodChannel('picgo/sms');

  /// 바로 보낼 수 있는 기기인지 (안드로이드 앱)
  static bool get canSendDirect => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 안드로이드 쪽 결과 글자 → [SmsResult]
  @visibleForTesting
  static SmsResult resultOf(String? r) => switch (r) {
        'sent' => SmsResult.sent,
        'pending' => SmsResult.pending,
        'denied' => SmsResult.denied,
        _ => SmsResult.failed,
      };

  /// "+82 10-1234-5678" · "010-1234-5678" → "01012345678"
  static String normalizePhone(String raw) {
    final d = raw.replaceAll(RegExp(r'[^0-9]'), '');
    return d.startsWith('82') && d.length >= 11 ? '0${d.substring(2)}' : d;
  }

  static void Function(String phone, String body)? _onReply;
  static bool _handlerSet = false;

  /// 12/13: 긴급 발주 뒤 거래처 답장 문자 받기. [phones](답을 기다리는 거래처 번호)에서 온 문자만 [onReply]로 넘어옴.
  /// 빈 목록이면 받기를 끔. 처음 한 번 문자 받기 권한 허용 창. 받을 수 있게 됐으면 true (앱이 켜져 있는 동안만 받음)
  /// [names]: 거래처 이름 → 번호 (채팅+ 알림에 번호 대신 연락처 이름이 뜰 때 맞추기용)
  static Future<bool> watchReplies(List<String> phones, void Function(String phone, String body) onReply,
      {Map<String, String> names = const {}}) async {
    if (!canSendDirect) return false;
    _onReply = onReply;
    try {
      if (!_handlerSet) {
        _handlerSet = true;
        _channel.setMethodCallHandler((call) async {
          if (call.method != 'received') return;
          final m = call.arguments;
          if (m is Map) _onReply?.call('${m['phone'] ?? ''}', '${m['body'] ?? ''}');
        });
      }
      final r = await _channel.invokeMethod<String>('watch', {'phones': phones, 'names': names});
      debugPrint('거래처 답장 문자 받기: $r (${phones.length}곳)');
      return r == 'on';
    } on MissingPluginException {
      return false; // 테스트·예전 빌드
    } catch (e) {
      debugPrint('거래처 답장 문자 받기 실패: ${e.runtimeType}');
      return false;
    }
  }

  /// 채팅+(RCS) 답장을 받는 데 필요한 '알림 접근'이 설정에서 켜져 있는지
  static Future<bool> hasNotificationAccess() async {
    if (!canSendDirect) return false;
    try {
      return await _channel.invokeMethod<bool>('notifAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 설정의 '알림 접근' 화면을 엶 (사용자가 직접 켬)
  static Future<void> openNotificationAccess() async {
    if (!canSendDirect) return;
    try {
      await _channel.invokeMethod<bool>('openNotifAccess');
    } catch (_) {}
  }

  static Future<SmsResult> send(String phone, String body) async {
    if (!canSendDirect) return SmsResult.unsupported;
    try {
      final r = resultOf(await _channel.invokeMethod<String>('send', {'phone': phone, 'body': body}));
      debugPrint('문자 바로 보내기 결과: ${r.name}');
      return r;
    } on MissingPluginException {
      debugPrint('문자 바로 보내기: 안드로이드 쪽 코드 없음 (앱을 다시 설치해야 함)');
      return SmsResult.unsupported; // 테스트·예전 빌드
    } catch (e) {
      debugPrint('문자 바로 보내기 실패: ${e.runtimeType}');
      return SmsResult.failed;
    }
  }
}
