import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// 거래처 한 곳(정기 발주 묶음 하나)의 정기 발주일 알림 내용 (AppState가 만들어 넘김)
class OrderDayPlan {
  const OrderDayPlan(
      {required this.supplierId,
      this.planId = '',
      this.planName = '',
      required this.supplierName,
      required this.days,
      this.minute = NotifyService.alertHour * 60,
      required this.itemIds,
      required this.itemText});
  final String supplierId;

  /// 정기 발주 묶음 (12/12: 한 거래처에 월 채소·금 육류). '전체 품목' 하나뿐인 거래처는 빈 칸 (예전과 같은 알림 번호·제목)
  final String planId;
  final String planName; // "채소" → 제목 "금일 다온축산 채소 발주일"
  final String supplierName;
  final List<int> days; // 1=월 … 7=일
  final int minute; // 발주 시간: 자정부터 몇 분 (540 = 오전 9:00). 거래처마다 정함 (12/12)
  final List<String> itemIds; // 발주할 품목 (안전재고 아래, 입고 예정분 뺌)
  final String itemText; // "빵가루 · 양파 · 스파게티면 외"
}

/// 알림을 눌러 열 발주 화면 정보
/// 알림을 눌렀을 때 열 발주 화면: 거래처 · 품목 · 긴급 여부 · 정기 발주 묶음ID (묶음에서 정한 수량을 채움, 없으면 '')
typedef RestockLink = ({String supplierId, List<String> itemIds, bool urgent, String planId});

/// 휴대폰 상단 알림: 정기 발주일 알림 + 재고 부족 알림.
/// Android에서만 동작. 재고 부족 알림은 앱이 켜져 있을 때 POS 주문을 처리하면서 뜨고,
/// 정기 발주일 알림은 휴대폰에 미리 예약해 두므로 앱이 꺼져 있어도 거래처가 정한 발주 요일·시간에 뜬다 (기본 오전 9시).
class NotifyService {
  NotifyService._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static int _nextId = 100;
  static tz.Location? _seoul;

  /// 발주 시간을 정하지 않은 거래처의 알림 시각 (오전 9시). 거래처마다 [OrderDayPlan.minute]로 바꿀 수 있음
  static const alertHour = 9;

  /// 알림(또는 [발주하기]·[긴급 발주])을 눌러 앱이 열렸을 때 열 발주 화면. MainShell이 보고 연 뒤 null로 돌림
  static final opened = ValueNotifier<RestockLink?>(null);

  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static const _channelLow = AndroidNotificationDetails(
    'low_stock',
    '재고 부족 알림',
    channelDescription: '판매로 안전재고 아래로 떨어진 품목을 알려 줘요',
    importance: Importance.high,
    priority: Priority.high,
  );

  /// 처음 한 번: 알림 준비 + 알림 권한 요청 (Android 13 이상은 허용 창이 뜸)
  static Future<void> init() async {
    if (!_supported || _ready) return;
    try {
      tzdata.initializeTimeZones();
      _seoul = tz.getLocation('Asia/Seoul');
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
        onDidReceiveNotificationResponse: _onResponse,
      );
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      _ready = true;
      // 앱이 꺼져 있을 때 알림을 눌러서 켜진 경우
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        final r = launch!.notificationResponse;
        if (r != null) _onResponse(r);
      }
    } catch (e) {
      debugPrint('알림 준비 실패: $e');
    }
  }

  static void _onResponse(NotificationResponse r) {
    if (r.actionId == 'later') return; // [금요일에] 등: 알림만 닫음 (다음 정기 발주 목록에 들어 있음)
    final link = parsePayload(r.payload);
    if (link == null) return;
    // 알림 본문을 누르면 그냥 발주 화면, [긴급 발주] 버튼을 눌렀을 때만 긴급 문자
    opened.value = (supplierId: link.supplierId, itemIds: link.itemIds, urgent: link.urgent && r.actionId == 'order', planId: link.planId);
  }

  /// 알림에 담는 발주 화면 정보: "restock|거래처ID|1(긴급)|품목ID,품목ID"
  /// 'restock|거래처|긴급|품목,품목[|묶음ID]' (묶음ID는 정기 발주일 알림만, 12/12)
  static String payload(String supplierId, List<String> itemIds, {bool urgent = false, String planId = ''}) =>
      'restock|$supplierId|${urgent ? 1 : 0}|${itemIds.join(',')}${planId.isEmpty ? '' : '|$planId'}';

  static RestockLink? parsePayload(String? p) {
    final parts = (p ?? '').split('|');
    if ((parts.length != 4 && parts.length != 5) || parts[0] != 'restock') return null;
    return (
      supplierId: parts[1],
      itemIds: [for (final x in parts[3].split(',')) if (x.isNotEmpty) x],
      urgent: parts[2] == '1',
      planId: parts.length == 5 ? parts[4] : '',
    );
  }

  /// 재고 부족 알림 (거래처 1곳 기준으로 묶어서 1번).
  /// laterLabel이 있으면 [긴급 발주] [금요일에] 두 버튼, 없으면 [발주하기] 하나
  static Future<void> lowStock({required String title, required String body, required String payload, String? laterLabel}) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: _nextId++,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channelLow.channelId,
            _channelLow.channelName,
            channelDescription: _channelLow.channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            // 내용이 두 줄("완숙토마토 오늘 소진 예상" / "한빛식자재 다음 발주일 목요일보다 빨라요")이면 펼쳤을 때 다 보이게
            styleInformation: BigTextStyleInformation(body),
            actions: [
              AndroidNotificationAction('order', laterLabel == null ? '발주하기' : '긴급 발주', showsUserInterface: true),
              if (laterLabel != null) AndroidNotificationAction('later', laterLabel),
            ],
          ),
        ),
      );
    } catch (e) {
      debugPrint('알림 실패: $e');
    }
  }

  /// 이 알림이 [supplierId] 거래처의 재고 부족·정기 발주일 알림인지 (알림에 담긴 발주 화면 정보로 판단)
  @visibleForTesting
  static bool isSupplierNotice(String? payload, String supplierId) =>
      supplierId.isNotEmpty && parsePayload(payload)?.supplierId == supplierId;

  /// 발주를 기록했을 때 (12/13): 그 거래처의 재고 부족 알림과 정기 발주일 알림을 상단 알림창에서 지움. 다른 거래처 알림은 그대로.
  /// 알림 번호가 아니라 알림에 담긴 거래처로 찾으므로, 앱을 다시 켠 뒤에도 남아 있던 알림까지 지움
  static Future<void> clearSupplier(String supplierId) async {
    if (!_ready || supplierId.isEmpty) return;
    try {
      for (final n in await _plugin.getActiveNotifications()) {
        final id = n.id;
        if (id != null && isSupplierNotice(n.payload, supplierId)) await _plugin.cancel(id: id, tag: n.tag);
      }
    } catch (e) {
      debugPrint('알림 지우기 실패: $e');
    }
  }

  // ---------------- 정기 발주일 알림 ----------------
  static NotificationDetails get _orderDayDetails => const NotificationDetails(
        android: AndroidNotificationDetails(
          'order_day',
          '정기 발주일 알림',
          channelDescription: '거래처가 정한 발주 요일·시간에 발주할 품목을 알려 줘요',
          importance: Importance.high,
          priority: Priority.high,
          actions: [AndroidNotificationAction('order', '발주하기', showsUserInterface: true)],
        ),
      );

  /// 같은 거래처는 늘 같은 번호 (예약 알림을 덮어쓰기 위해). 예약분과 '지금 보냄'분은 번호를 나눔
  static int _baseId(String uid, String supplierId) {
    var h = 0;
    for (final c in '$uid/$supplierId'.codeUnits) {
      h = (h * 31 + c) & 0x3fffffff;
    }
    return 10000 + (h % 50000) * 2; // 짝수: 예약분, +1: 지금 보냄
  }

  static String _day(DateTime d) => '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

  /// 다음 발주일 알림 시각 ([minute] = 자정부터 몇 분). 오늘이 발주일이고 아직 그 시간 전(그리고 오늘 안 보냄)이면 오늘 그 시간
  @visibleForTesting
  static tz.TZDateTime? nextSlot(List<int> days, int minute, tz.TZDateTime now, {required bool shownToday}) {
    if (days.isEmpty) return null;
    for (var i = 0; i <= 7; i++) {
      final d = tz.TZDateTime(now.location, now.year, now.month, now.day + i, minute ~/ 60, minute % 60);
      if (!days.contains(d.weekday)) continue;
      if (i == 0 && (shownToday || !d.isAfter(now))) continue;
      return d;
    }
    return null;
  }

  /// 거래처별 발주일 알림을 지금 재고에 맞춰 다시 예약한다 (재고·거래처가 바뀔 때마다 MainShell이 부름).
  /// - 오늘이 발주일이고 발주 시간이 지났는데 아직 안 보냈으면 지금 보냄 (부족 품목이 있을 때만)
  /// - 다음 발주일 발주 시간 알림을 예약 (부족 품목이 없으면 예약 취소)
  /// uid가 null이면(로그아웃) 예약을 모두 지움
  static Future<void> syncOrderDays(String? uid, List<OrderDayPlan> plans) async {
    if (!_ready || _seoul == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = tz.TZDateTime.now(_seoul!);
      final today = _day(now);
      final keep = <String>{};
      // 예약해 둔 시각이 지났으면 그날 알림은 이미 뜬 것 → '그날 보냄'으로 적고 예약 기록은 지움
      for (final key in prefs.getKeys().where((x) => x.startsWith('od_sched_')).toList()) {
        final sched = prefs.getInt(key);
        if (sched == null || sched > now.millisecondsSinceEpoch) continue;
        final k = key.substring('od_sched_'.length);
        await prefs.setString('od_shown_$k', _day(tz.TZDateTime.fromMillisecondsSinceEpoch(_seoul!, sched)));
        await prefs.remove(key);
        await prefs.remove('od_sig_$k');
        await prefs.remove('od_id_$k');
      }
      for (final p in uid == null ? const <OrderDayPlan>[] : plans) {
        final k = p.planId.isEmpty ? '${uid}_${p.supplierId}' : '${uid}_${p.supplierId}_${p.planId}';
        final id = _baseId(uid!, p.planId.isEmpty ? p.supplierId : '${p.supplierId}#${p.planId}');
        var shownToday = prefs.getString('od_shown_$k') == today;
        final title = p.planName.isEmpty ? '금일 ${p.supplierName} 발주일' : '금일 ${p.supplierName} ${p.planName} 발주일';
        final pay = payload(p.supplierId, p.itemIds, planId: p.planId);
        if (!shownToday && p.days.contains(now.weekday) && now.hour * 60 + now.minute >= p.minute && p.itemIds.isNotEmpty) {
          await _plugin.show(id: id + 1, title: title, body: p.itemText, payload: pay, notificationDetails: _orderDayDetails);
          await prefs.setString('od_shown_$k', today);
          shownToday = true;
        }
        final slot = p.itemIds.isEmpty ? null : nextSlot(p.days, p.minute, now, shownToday: shownToday);
        if (slot == null) continue; // 아래에서 예약 취소
        keep.add(k);
        final sig = '${slot.millisecondsSinceEpoch}|$title|${p.itemText}|$pay';
        if (prefs.getString('od_sig_$k') == sig) continue; // 바뀐 게 없음
        // 같은 번호로 다시 예약하면 이전 예약을 덮어씀 (이미 떠 있는 알림은 건드리지 않음)
        await _plugin.zonedSchedule(
          id: id,
          scheduledDate: slot,
          title: title,
          body: p.itemText,
          payload: pay,
          notificationDetails: _orderDayDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
        await prefs.setInt('od_sched_$k', slot.millisecondsSinceEpoch);
        await prefs.setString('od_sig_$k', sig);
        await prefs.setInt('od_id_$k', id);
      }
      // 더는 필요 없는 예약 취소 (요일을 지웠거나, 부족 품목이 없거나, 로그아웃)
      for (final key in prefs.getKeys().where((x) => x.startsWith('od_sched_')).toList()) {
        final k = key.substring('od_sched_'.length);
        if (keep.contains(k)) continue;
        final id = prefs.getInt('od_id_$k');
        if (id != null) await _plugin.cancel(id: id);
        await prefs.remove(key);
        await prefs.remove('od_sig_$k');
        await prefs.remove('od_id_$k');
      }
    } catch (e) {
      debugPrint('발주일 알림 예약 실패: $e');
    }
  }

  /// 시연 데이터를 다시 불러왔을 때: 오늘 발주일 알림을 다시 보낼 수 있게 '오늘 보냄' 기록을 지움
  static Future<void> resetOrderDayShown(String uid) async {
    if (!_supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((x) => x.startsWith('od_shown_${uid}_')).toList()) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }
}
