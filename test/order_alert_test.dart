// 정기 발주일 알림 · 재고 부족 알림 (거래처별 발주 요일)
import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/models/business.dart';
import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/services/notify_service.dart';
import 'package:app_picgo/state/app_state.dart';

/// 시연 데이터를 불러온 앱 상태 (Firestore 없이 메모리에서만)
AppState demoState() => AppState()
  ..loadDemo()
  ..setMarketRows([]);

/// 크림파스타 n개를 팔면 '새로' 안전재고 아래로 떨어지는 품목
List<String> newlyLowAfterPasta(AppState s, int n) {
  final m = s.menus.firstWhere((m) => m.name == '크림파스타');
  final need = <String, double>{};
  for (final r in m.recipe) {
    final it = s.itemById(r.itemId)!;
    need[it.id] = (need[it.id] ?? 0) + s.toStockUnit(it, r.qty, r.unit)! * n;
  }
  return [
    for (final e in need.entries)
      if (!s.itemById(e.key)!.isLow && s.itemById(e.key)!.qty - e.value < s.itemById(e.key)!.safe) e.key,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('정기 발주', () {
    test('시연 거래처: 오늘은 발주일 없음 (한빛식자재 3일 뒤, 다온축산 2일 뒤), 오늘 입고 예정 없음', () {
      final s = demoState();
      final now = DateTime.now();
      final a = s.suppliers.firstWhere((x) => x.id == 'supA');
      final b = s.suppliers.firstWhere((x) => x.id == 'supB');
      expect(a.orderDays, isNot(contains(now.weekday)));
      expect(b.orderDays, isNot(contains(now.weekday)));
      expect(b.orderDays, hasLength(2));
      expect(s.nextOrderDate(a, now), DateTime(now.year, now.month, now.day + 3));
      expect(s.todayDeliveries, isEmpty); // 12/12 밤: 입고는 시연 1부에서
    });

    test('정기 발주 목록: 그 거래처의 안전재고 아래 품목, 입고 예정분이 있으면 뺌', () {
      final s = demoState();
      final a = s.suppliers.firstWhere((x) => x.id == 'supA');
      // 시연 처음엔 두 거래처 모두 부족한 품목이 없음
      expect(s.lowItems, isEmpty);
      expect(s.orderDayPlans.firstWhere((p) => p.supplierId == 'supA').itemIds, isEmpty);
      expect(s.orderDayPlans.firstWhere((p) => p.supplierId == 'supB').itemIds, isEmpty);
      // 토마토·바질·양배추·밀가루가 줄면 목록에 (거래처 품목 순서)
      for (final (id, q) in [('tomato', 16.0), ('basil', 130.0), ('cabbage', 1500.0), ('flour', 800.0)]) {
        s.itemById(id)!.qty = q;
      }
      expect([for (final x in s.regularOrderItems(a)) x.id], ['tomato', 'basil', 'cabbage', 'flour']);
      final plan = s.orderDayPlans.firstWhere((p) => p.supplierId == 'supA');
      expect(plan.itemText, '완숙토마토 · 바질 · 양배추 외');
      // 입고 예정분이 있으면 빠짐
      s.addOrder(a, [(s.itemById('basil')!, 200)]);
      expect([for (final x in s.regularOrderItems(a)) x.id], ['tomato', 'cabbage', 'flour']);
    });

    test('품목 이름: 3개까지는 그대로, 넘으면 뒤에 외', () {
      expect(AppState.itemNamesText(['빵가루']), '빵가루');
      expect(AppState.itemNamesText(['빵가루', '양파', '스파게티면']), '빵가루 · 양파 · 스파게티면');
      expect(AppState.itemNamesText(['빵가루', '양파', '스파게티면', '밀가루']), '빵가루 · 양파 · 스파게티면 외');
    });

    test('다음 발주일: 오늘이 발주일이면 오늘, 아니면 다음 요일', () {
      final s = AppState();
      final sup = Supplier(id: 'x', name: '한빛식자재', phone: '', businessType: '', orderDays: [1, 4]); // 월·목
      expect(s.nextOrderDate(sup, DateTime(2026, 12, 12)), DateTime(2026, 12, 14)); // 토 → 월
      expect(s.nextOrderDate(sup, DateTime(2026, 12, 14)), DateTime(2026, 12, 14)); // 월 → 오늘
      expect(s.nextOrderDate(sup, DateTime(2026, 12, 15)), DateTime(2026, 12, 17)); // 화 → 목
      expect(s.nextOrderDate(Supplier(id: 'y', name: 'n', phone: '', businessType: ''), DateTime(2026, 12, 12)), isNull);
    });

    test('거래처 저장: 발주 요일은 겹치지 않게 정렬, 안 넘기면 그대로', () {
      final s = demoState();
      final b = s.suppliers.firstWhere((x) => x.id == 'supB');
      expect(s.saveSupplier(b.id, b.name, b.phone, b.businessType, b.bizNumber, [5, 2, 5, 9]), isNull);
      expect(b.orderDays, [2, 5]);
      expect(s.saveSupplier(b.id, b.name, '010-1111-2222', b.businessType, b.bizNumber), isNull);
      expect(b.orderDays, [2, 5]);
    });
  });

  group('재고 부족 알림', () {
    test('문구: 품목 이름 + 다음 발주일, 버튼은 [긴급 발주] [요일에]', () {
      final s = demoState()..history.clear(); // 사용 기록이 없으면 소진 예상 없이 발주일만
      final low = [s.itemById('cream')!, s.itemById('milk')!, s.itemById('bacon')!];
      final b = Supplier(id: 'supB', name: '다온축산', phone: '', businessType: '', orderDays: [2, 5]); // 화·금
      final a = s.lowStockAlertText(b, low, DateTime(2026, 12, 12)); // 토요일
      expect(a.title, '재고 부족: 생크림 · 우유 · 베이컨');
      expect(a.body, '다온축산 다음 발주일: 화요일');
      expect(a.later, '화요일에');
      final t = s.lowStockAlertText(b, low, DateTime(2026, 12, 15)); // 화요일 = 발주일
      expect(t.body, '다온축산 발주일: 오늘');
      expect(t.later, '정기 발주 때');
    });

    test('시연 2부: 토마토 샐러드 단체 주문 뒤 토마토는 한빛식자재 발주일 전에 떨어짐 → 두 줄 문구 · 홈 경고', () {
      final s = demoState();
      final a = s.suppliers.firstWhere((x) => x.id == 'supA');
      final m = s.menus.firstWhere((m) => m.name == '토마토 샐러드');
      // 토마토 샐러드 10개 → 토마토 20개 · 바질 30g 사용 (POS 판매 기록처럼 남김)
      for (final r in m.recipe) {
        final it = s.itemById(r.itemId)!;
        final used = s.toStockUnit(it, r.qty, r.unit)! * 10;
        it.qty -= used;
        s.history.insert(0, HistoryEntry(itemId: it.id, delta: -used, after: it.qty, reason: 'POS 주문 #단체', time: DateTime.now(), kind: '판매'));
      }
      final low = s.lowItems;
      expect([for (final x in low) x.id], unorderedEquals(['tomato', 'basil']));
      final next = s.nextOrderDate(a)!;
      final day = '${AppState.weekdayNames[next.weekday - 1]}요일';
      final t = s.lowStockAlertText(a, low);
      expect(t.title, '재고 부족: 완숙토마토 · 바질');
      expect(t.body, '완숙토마토 오늘 소진 예상\n한빛식자재 다음 발주일 $day보다 빨라요');
      expect(t.later, '$day에');
      // 홈 '발주일 전에 떨어져요': 토마토만 (바질은 발주일까지 버팀)
      expect([for (final (sup, list) in s.runOutWarnings) '${sup.id}:${list.map((e) => e.$1.id).join(',')}'], ['supA:tomato']);
      // 긴급 발주하면 입고 예정이 생겨서 경고가 사라짐
      s.addOrder(a, [(s.itemById('tomato')!, 50)]);
      expect(s.runOutWarnings, isEmpty);
    });

    test('문구: 발주 요일이 없거나 거래처가 없으면 [발주하기] 하나', () {
      final s = demoState();
      final low = [s.itemById('cream')!];
      final none = s.lowStockAlertText(Supplier(id: 'z', name: '다온축산', phone: '', businessType: ''), low);
      expect(none.body, '다온축산');
      expect(none.later, isNull);
      expect(s.lowStockAlertText(null, low).body, '거래처 미지정');
    });

    test('시연: 크림파스타 2개까지는 알림 없음, 3개면 생크림·우유·베이컨이 함께 (모두 다온축산)', () {
      final s = demoState();
      expect(newlyLowAfterPasta(s, 2), isEmpty);
      final three = newlyLowAfterPasta(s, 3);
      expect(three, unorderedEquals(['cream', 'milk', 'bacon']));
      expect({for (final id in three) s.supplierOfItem(id)?.id}, {'supB'});
    });

    test('문자 초안: 긴급이면 맨 앞에 [긴급]', () {
      final s = demoState();
      final b = s.suppliers.firstWhere((x) => x.id == 'supB');
      final lines = [(s.itemById('cream')!, 2000.0)];
      // 12/13: 긴급 발주 양식 (가게 이름 → 긴급입고 요청 → 품목 → 발주 가능한지요?)
      final urgent = s.restockMessage(b, lines, urgent: true);
      expect(urgent, startsWith('안녕하세요 픽고'));
      expect(urgent, contains('입니다.\n긴급입고 요청드립니다.\n- '));
      expect(urgent, endsWith('발주 가능한지요?'));
      expect(s.restockMessage(b, lines), startsWith('안녕하세요 다온축산'));
    });
  });

  test('알림에 담는 발주 화면 정보: 그대로 되돌림', () {
    final p = NotifyService.payload('supB', ['cream', 'milk'], urgent: true);
    final link = NotifyService.parsePayload(p)!;
    expect(link.supplierId, 'supB');
    expect(link.itemIds, ['cream', 'milk']);
    expect(link.urgent, isTrue);
    expect(NotifyService.parsePayload('다른 알림'), isNull);
  });

  test('시세를 다시 받을 때: 3시간 안이라도 품목이 새로 생기면 (첫 입고 뒤 발주 화면 ▲▼%)', () {
    final now = DateTime(2026, 12, 13, 15);
    final recent = now.subtract(const Duration(minutes: 10));
    bool need({bool force = false, DateTime? tried, String? names, String items = '양파|완숙토마토'}) =>
        AppState.needMarketLoad(force: force, triedAt: tried, trendNames: names, itemNames: items, now: now);
    expect(need(), isTrue); // 처음
    expect(need(tried: recent, names: '양파|완숙토마토'), isFalse); // 10분 전에 같은 품목으로 받음
    expect(need(tried: recent, names: ''), isTrue); // 빈 매장일 때 받았고 지금은 품목이 있음
    expect(need(tried: recent, names: '양파'), isTrue); // 품목이 새로 생김
    expect(need(tried: now.subtract(const Duration(hours: 3)), names: '양파|완숙토마토'), isTrue); // 3시간 지남
    expect(need(force: true, tried: recent, names: '양파|완숙토마토'), isTrue); // 다시 불러오기 버튼
    expect(need(tried: recent), isFalse); // 시세 흐름을 아직 안 받은 테스트·시연 값은 그대로 (setMarketRows)
  });

  test('발주를 기록하면 지울 알림: 그 거래처의 재고 부족·정기 발주일 알림만', () {
    final low = NotifyService.payload('supA', ['tomato', 'basil'], urgent: true); // 재고 부족 알림
    final day = NotifyService.payload('supA', ['onion'], planId: 'veg'); // 정기 발주일 알림 (묶음)
    expect(NotifyService.isSupplierNotice(low, 'supA'), isTrue);
    expect(NotifyService.isSupplierNotice(day, 'supA'), isTrue);
    expect(NotifyService.isSupplierNotice(NotifyService.payload('supB', ['cream']), 'supA'), isFalse); // 다른 거래처는 그대로
    expect(NotifyService.isSupplierNotice(null, 'supA'), isFalse);
    expect(NotifyService.isSupplierNotice('다른 알림', 'supA'), isFalse);
    expect(NotifyService.isSupplierNotice(NotifyService.payload('', ['x']), ''), isFalse); // 거래처 없는 발주는 지우지 않음
  });

  test('시연 기록: 재고를 바꿔도 지난 재고가 0 아래로 내려가지 않음', () {
    final s = demoState();
    for (final h in s.history) {
      expect(h.after, greaterThanOrEqualTo(0), reason: '${h.itemId} ${h.time} ${h.reason}');
    }
  });
}
