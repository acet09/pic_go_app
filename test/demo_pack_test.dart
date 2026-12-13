import 'dart:convert';

import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/services/store_repository.dart';
import 'package:app_picgo/state/app_state.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

// 12/13: 시연 데이터의 지난 재고이력을 한 건씩이 아니라 400건씩 묶어 저장 (Firebase 하루 쓰기 한도 2만 건 아끼기)
void main() {
  HistoryEntry h(String id, int day, {String reason = '판매'}) =>
      HistoryEntry(itemId: id, delta: -1.5, after: 10.25, reason: reason, time: DateTime(2026, 11, day, 12), kind: '판매');

  test('시연 데이터 기록은 문서 몇 개로 묶이고, 다시 풀면 그대로', () {
    final s = AppState()..loadDemo();
    final list = s.history.toList();
    expect(list.length, greaterThan(1000));

    final packs = StoreRepository.packHistory(list);
    expect(packs.length, (list.length / StoreRepository.demoPackSize).ceil());
    // 시연 데이터 한 번 불러올 때 기록 저장 수: 묶음 + 입고기록 (예전에는 1,700건 넘게)
    expect(packs.length + s.intakes.length, lessThan(50));

    final back = [for (final p in packs) ...StoreRepository.unpackHistory(p)];
    expect(back.length, list.length);
    for (var i = 0; i < list.length; i++) {
      expect(back[i].itemId, list[i].itemId);
      expect(back[i].delta, list[i].delta);
      expect(back[i].after, list[i].after);
      expect(back[i].reason, list[i].reason);
      expect(back[i].kind, list[i].kind);
      expect(back[i].time, list[i].time);
    }

    // 문서 한 개 크기가 Firestore 한도(1MB)보다 한참 작음
    for (final p in packs) {
      final json = jsonEncode(p, toEncodable: (v) => v is Timestamp ? v.millisecondsSinceEpoch : v.toString());
      expect(utf8.encode(json).length, lessThan(300 * 1024));
    }
  });

  test('빈 기록은 묶음 문서를 만들지 않음', () {
    expect(StoreRepository.packHistory(const []), isEmpty);
    expect(StoreRepository.unpackHistory(null), isEmpty);
    expect(StoreRepository.unpackHistory({'기록': 'x'}), isEmpty);
  });

  test('묶음이 없으면 따로 저장한 기록을 그대로, 있으면 최신순으로 합쳐 limit건', () {
    final saved = [h('a', 20), h('b', 3)];
    expect(StoreRepository.mergeHistory(saved, const [], 600), same(saved));

    final merged = StoreRepository.mergeHistory(saved, [h('p1', 10), h('p2', 25), h('p3', 1)], 600);
    expect(merged.map((e) => e.itemId), ['p2', 'a', 'p1', 'b', 'p3']);

    final cut = StoreRepository.mergeHistory(saved, [h('p1', 10), h('p2', 25), h('p3', 1)], 3);
    expect(cut.map((e) => e.itemId), ['p2', 'a', 'p1']);
  });
}
