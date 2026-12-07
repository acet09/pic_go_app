import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// 휴대폰 상단 알림 (재고 부족 안내).
/// Android에서만 동작. 앱이 켜져 있거나 백그라운드에 있을 때 뜬다.
/// (앱을 완전히 종료하면 POS 주문을 받을 수 없어서 알림도 오지 않음 → 서버 푸시는 향후 과제)
class NotifyService {
  NotifyService._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static int _nextId = 100;

  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 처음 한 번: 알림 준비 + 알림 권한 요청 (Android 13 이상은 허용 창이 뜸)
  static Future<void> init() async {
    if (!_supported || _ready) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      );
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      _ready = true;
    } catch (e) {
      debugPrint('알림 준비 실패: $e');
    }
  }

  /// 안전재고 아래로 떨어진 품목 안내. 발주는 홈 '재고 부족 알림'에서 한다.
  static Future<void> lowStock(String title, String body) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: _nextId++,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'low_stock',
            '재고 부족 알림',
            channelDescription: '판매로 안전재고 아래로 떨어진 품목을 알려 줘요',
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(body),
          ),
        ),
      );
    } catch (e) {
      debugPrint('알림 실패: $e');
    }
  }
}
