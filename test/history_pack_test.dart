import 'package:app_picgo/models/item.dart';
import 'package:app_picgo/services/store_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

// 12/13: Firebase 무료 한도 아끼기 — 한 번에 생긴 재고이력(POS 주문 1건·입고 승인 1번)은 문서 하나로 묶어 저장
void main() {
  HistoryEntry h(String id, int minute, {double delta = -1}) =>
      HistoryEntry(itemId: id, delta: delta, after: 5, reason: 'POS 주문 #1 (매장) · 토마토 샐러드 1', time: DateTime(2026, 12, 13, 12, minute), kind: '판매');

  test('1건은 예전과 같은 한 건 문서 (묶지 않음)', () {
    final docs = StoreRepository.historyDocs([h('a', 1)]);
    expect(docs, hasLength(1));
    expect(docs.single['품목ID'], 'a');
    expect(docs.single.containsKey('기록'), isFalse);
    expect(StoreRepository.historyDocs(const []), isEmpty);
  });

  test('주문 1건의 차감 18건 → 문서 1개, 맨 위 일시는 가장 늦은 시각', () {
    final list = [for (var i = 0; i < 18; i++) h('item$i', i % 5)];
    final docs = StoreRepository.historyDocs(list);
    expect(docs, hasLength(1));
    expect(docs.single['건수'], 18);
    expect((docs.single['일시'] as Timestamp).toDate(), DateTime(2026, 12, 13, 12, 4));
    expect(docs.single['기록'], hasLength(18));
  });

  test('아주 많으면 400건씩 나눔 (문서 한도 1MB 안쪽)', () {
    final docs = StoreRepository.historyDocs([for (var i = 0; i < 900; i++) h('x$i', 0)]);
    expect([for (final d in docs) d['건수']], [400, 400, 100]);
  });

  test('묶음 문서와 예전 한 건 문서 모두 그대로 다시 읽힘', () {
    final list = [h('a', 1, delta: -2.5), h('b', 2, delta: -0.25)];
    final back = StoreRepository.historyFromDoc(StoreRepository.historyDocs(list).single);
    expect(back.map((e) => (e.itemId, e.delta, e.time)), [for (final e in list) (e.itemId, e.delta, e.time)]);

    final old = StoreRepository.historyFromDoc(StoreRepository.historyDocs([h('c', 3)]).single);
    expect(old.single.itemId, 'c');
    expect(old.single.time, DateTime(2026, 12, 13, 12, 3));
  });

  test('묶음 때문에 limit보다 많이 읽혀도 limit건까지만', () {
    final saved = [for (var i = 0; i < 10; i++) h('s$i', 59 - i)];
    expect(StoreRepository.mergeHistory(saved, const [], 4).map((e) => e.itemId), ['s0', 's1', 's2', 's3']);
  });
}
