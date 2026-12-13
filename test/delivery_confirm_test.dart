import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/state/app_state.dart';
import 'package:app_picgo/widgets/delivery_confirm_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

// 12/13: 긴급 발주 문자 → '거래처 확인 전' → 답장 받고 [확인됨] + 입고일 → '오늘 입고'·'입고 예정'. 입고 예정마다 정기·긴급 구분
void main() {
  AppState demo() {
    final s = AppState()..loadDemo();
    s.expectedDeliveries = [];
    return s;
  }

  test('저장할 때 종류·확인 여부·보낸 시각이 남고, 예전 저장분은 확인된 것으로 읽힘', () {
    const e = ExpectedDelivery(supplierId: 'supA', supplier: '한빛식자재', date: '2026-12-14', kind: '긴급', confirmed: false, sentAt: '16:40');
    final back = ExpectedDelivery.fromMap(e.toMap())!;
    expect((back.kind, back.confirmed, back.sentAt), ('긴급', false, '16:40'));

    const p = ExpectedDelivery(supplierId: 'supB', supplier: '다온축산', kind: '정기', planName: '월 채소');
    expect(ExpectedDelivery.fromMap(p.toMap())!.planName, '월 채소');

    final old = ExpectedDelivery.fromMap({'거래처명': '한빛식자재', '예정일': '2026-12-13'})!;
    expect((old.kind, old.confirmed), ('', true));
  });

  test('긴급 발주 문자는 확인 전이라 오늘 입고에 안 뜨고, [확인됨]을 누르면 고른 날짜로', () {
    final s = demo();
    final sup = s.suppliers.firstWhere((x) => x.id == 'supA');
    s.addOrder(sup, [(s.itemById('tomato')!, 50), (s.itemById('onion')!, 15000)], kind: '긴급', confirmed: false);
    expect(s.unconfirmedDeliveries, hasLength(1));
    expect(s.todayDeliveries, isEmpty);
    expect(s.unconfirmedDeliveries.single.sentAt, matches(RegExp(r'^\d\d:\d\d$')));
    expect(s.deliveryLinesText(s.unconfirmedDeliveries.single), contains('15kg'));

    final today = DateUtils.dateOnly(DateTime.now());
    s.confirmDelivery(s.unconfirmedDeliveries.single, today.add(const Duration(days: 1)));
    expect(s.unconfirmedDeliveries, isEmpty);
    expect(s.todayDeliveries, isEmpty); // 내일 입고
    expect(s.expectedDeliveries.single.date, AppState.ymd(today.add(const Duration(days: 1))));

    s.confirmDelivery(s.expectedDeliveries.single, today);
    expect(s.todayDeliveries, hasLength(1));
    expect(s.todayDeliveries.single.kind, '긴급');
  });

  test('정기 발주·전화 주문은 바로 입고 예정', () {
    final s = demo();
    final sup = s.suppliers.firstWhere((x) => x.id == 'supB');
    s.addOrder(sup, [(s.itemById('pork')!, 3000)], kind: '정기', planName: '금 육류');
    expect(s.unconfirmedDeliveries, isEmpty);
    expect(s.todayDeliveries.single.planName, '금 육류');
  });

  test('발주 종류 글자', () {
    String t(String kind, [String plan = '']) => AppState.deliveryKindText(ExpectedDelivery(supplierId: '', supplier: 'x', kind: kind, planName: plan));
    expect(t('긴급'), '긴급');
    expect(t('정기', '월 채소'), '정기 · 월 채소');
    expect(t('정기', '정기 발주'), '정기');
    expect(t(''), '');
  });

  testWidgets('확인 창: [내일] 고르고 [확인됨] → 내일 입고 예정', (tester) async {
    final s = demo();
    final sup = s.suppliers.firstWhere((x) => x.id == 'supA');
    s.addOrder(sup, [(s.itemById('tomato')!, 50)], kind: '긴급', confirmed: false);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(builder: (c) => TextButton(onPressed: () => showDeliveryConfirmSheet(c, s.unconfirmedDeliveries.single), child: const Text('열기'))),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('한빛식자재 발주 확인'), findsOneWidget);
    expect(find.text('긴급'), findsOneWidget);
    await tester.tap(find.textContaining('내일'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('확인됨 ·'));
    await tester.pumpAndSettle();
    final tomorrow = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 1));
    expect(s.unconfirmedDeliveries, isEmpty);
    expect(s.expectedDeliveries.single.date, AppState.ymd(tomorrow));
  });
}
