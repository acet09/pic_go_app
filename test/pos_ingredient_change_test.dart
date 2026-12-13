// 웹 POS 주문 재료 추가·빼기 (12/13) 자동 테스트: 주문 HTML이 보낸 '재료변경'만큼 재고를 더·덜 뺌
// 재료 조절 화면은 주문 HTML 몫. 앱은 주문 줄의 재료변경을 읽어 차감량에 반영하는 틀만
// 실행: flutter test test/pos_ingredient_change_test.dart
import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/models/business.dart';
import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/state/app_state.dart';

void main() {
  late AppState s;
  late SaleMenu salad; // 토마토 샐러드: 완숙토마토 2개 · 양파 50g · 바질 3g · 올리브오일 15ml · 레몬즙 15ml
  setUp(() {
    s = AppState()..loadDemo();
    salad = s.menus.firstWhere((m) => m.name == '토마토 샐러드');
  });

  group('주문 줄 읽기 (Firestore 품목 한 줄)', () {
    test('재료변경이 없으면 예전 주문과 같음', () {
      final l = PosOrderLine.fromMap({'메뉴ID': 'm1', '메뉴명': '토마토 샐러드', '수량': 2});
      expect(l.menuId, 'm1');
      expect(l.qty, 2);
      expect(l.changes, isEmpty);
    });

    test('재료변경: 품목ID · 품목명 · 증감(숫자·글자) · 단위', () {
      final l = PosOrderLine.fromMap({
        '메뉴ID': 'm1',
        '메뉴명': '토마토 샐러드',
        '수량': 1,
        '재료변경': [
          {'품목ID': 'tomato', '품목명': '완숙토마토', '증감': 1, '단위': '개'},
          {'품목명': '양파', '증감': '-50', '단위': ' g '},
          '이상한 값',
        ],
      });
      expect(l.changes, hasLength(2));
      expect(l.changes[0].itemId, 'tomato');
      expect(l.changes[0].delta, 1);
      expect(l.changes[1].itemId, '');
      expect(l.changes[1].itemName, '양파');
      expect(l.changes[1].delta, -50);
      expect(l.changes[1].unit, 'g');
    });
  });

  test('재료를 바꾼 메뉴도 판매 개수에 셈 (사유 "토마토 샐러드 1 (완숙토마토 +1개, 양파 빼기)")', () {
    int saladHall() => s.posSales().$2.where((r) => r.$1 == '토마토 샐러드').fold(0, (a, r) => a + r.$2);
    final todayBefore = s.todayMenuSales;
    s.history.insert(
        0,
        HistoryEntry(
            itemId: 'tomato',
            delta: -7,
            after: 10,
            reason: 'POS 주문 #1 (홀) · 토마토 샐러드 1 (완숙토마토 +1개, 양파 빼기) · 토마토 샐러드 2 · 크림파스타 1',
            time: DateTime.now(),
            kind: '판매'));
    final today = s.todayMenuSales;
    expect((today['토마토 샐러드'] ?? 0) - (todayBefore['토마토 샐러드'] ?? 0), 3);
    expect((today['크림파스타'] ?? 0) - (todayBefore['크림파스타'] ?? 0), 1);
    expect(s.posSales().$1, startsWith('오늘')); // 판매·입고 탭 POS 판매도 같은 방식으로 셈
    expect(saladHall(), greaterThanOrEqualTo(3));
  });

  group('메뉴 1개당 차감량', () {
    test('재료변경이 없으면 레시피 그대로', () {
      final problems = <String>[];
      final r = s.posLineNeed(salad, const [], problems);
      expect(problems, isEmpty);
      expect(r.need['tomato'], 2);
      expect(r.need['onion'], 50);
      expect(r.note, '');
    });

    test('토마토 +1개 · 양파 빼기 → 토마토 3개, 양파는 안 뺌', () {
      final problems = <String>[];
      final r = s.posLineNeed(
          salad,
          const [
            PosIngredientChange(itemId: 'tomato', itemName: '완숙토마토', delta: 1, unit: '개'),
            PosIngredientChange(itemId: 'onion', itemName: '양파', delta: -50, unit: 'g'),
          ],
          problems);
      expect(problems, isEmpty);
      expect(r.need['tomato'], 3);
      expect(r.need.containsKey('onion'), isFalse); // 이력에 −0g으로 안 남음
      expect(r.need['basil'], 3); // 안 바꾼 재료는 그대로
      expect(r.note, '완숙토마토 +1개, 양파 빼기');
    });

    test('토마토 1개 덜 · 레시피보다 많이 빼도 0 아래로 안 내려감', () {
      final problems = <String>[];
      final one = s.posLineNeed(salad, const [PosIngredientChange(itemId: 'tomato', delta: -1, unit: '개')], problems);
      expect(one.need['tomato'], 1);
      expect(one.note, '완숙토마토 −1개');
      final all = s.posLineNeed(salad, const [PosIngredientChange(itemId: 'tomato', delta: -5)], problems);
      expect(all.need.containsKey('tomato'), isFalse);
      expect(all.note, '완숙토마토 빼기');
      expect(problems, isEmpty);
    });

    test('단위가 비면 레시피 단위 · 다른 단위는 환산 (토마토 200g = 1개)', () {
      final problems = <String>[];
      final r = s.posLineNeed(
          salad,
          const [
            PosIngredientChange(itemId: 'onion', delta: 25),
            PosIngredientChange(itemId: 'tomato', delta: 200, unit: 'g'),
          ],
          problems);
      expect(problems, isEmpty);
      expect(r.need['onion'], 75);
      expect(r.need['tomato'], 3);
    });

    test('품목ID가 없으면 이름으로 찾음 (띄어쓰기 무시) · 레시피에 없는 재료는 추가 재료', () {
      final extra = s.items.firstWhere((x) => !salad.recipe.any((r) => r.itemId == x.id));
      final problems = <String>[];
      final r = s.posLineNeed(
          salad,
          [
            const PosIngredientChange(itemName: '완숙 토마토', delta: 1, unit: '개'),
            PosIngredientChange(itemId: extra.id, delta: 2, unit: extra.unit),
          ],
          problems);
      expect(problems, isEmpty);
      expect(r.need['tomato'], 3);
      expect(r.need[extra.id], 2);
      expect(r.note, contains('${extra.name} +2${extra.unit}'));
    });

    test('레시피에 없는 재료를 빼 달라고 하면 그냥 둠 · 0은 무시', () {
      final extra = s.items.firstWhere((x) => !salad.recipe.any((r) => r.itemId == x.id));
      final problems = <String>[];
      final r = s.posLineNeed(
          salad,
          [
            PosIngredientChange(itemId: extra.id, delta: -1, unit: extra.unit),
            const PosIngredientChange(itemId: 'tomato', delta: 0, unit: '개'),
          ],
          problems);
      expect(problems, isEmpty);
      expect(r.need.containsKey(extra.id), isFalse);
      expect(r.need['tomato'], 2);
      expect(r.note, '');
    });

    test('모르는 품목 · 환산 안 되는 단위는 문제로 → 주문을 돌려보냄', () {
      final problems = <String>[];
      s.posLineNeed(
          salad,
          const [
            PosIngredientChange(itemId: 'nope', itemName: '트러플', delta: 1, unit: '개'),
            PosIngredientChange(itemId: 'onion', delta: 1, unit: 'ml'),
          ],
          problems);
      expect(problems, hasLength(2));
      expect(problems[0], contains('트러플'));
      expect(problems[1], contains('환산 불가'));
    });
  });
}
