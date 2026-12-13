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
