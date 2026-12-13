import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/business.dart';
import '../models/item.dart';

/// 매장 설정 데이터 묶음 (거래처, 품목, 메뉴·레시피·POS 상품명, 자주 쓰는 메뉴)
class StoreData {
  const StoreData({
    required this.items,
    required this.suppliers,
    required this.menus,
    required this.favorites,
    this.optionRules = const {},
    this.processedOrders = const {},
    this.deliveryPackItemId = '',
    this.deliveryPackBasis = 'menu',
    this.expected = const [],
    this.dailySummary = const {},
    this.orderQtyLog = const {},
  });
  /// 품목ID → 최근 발주 수량 (오래된 것 → 최근, 최대 10개)
  final Map<String, List<double>> orderQtyLog;
  /// 재고 대시보드 그래프용 지난 날짜 금액 요약(만원): 'yyyymmdd' → [입고, 판매, 폐기, 파손·추가소모] (시연 데이터)
  final Map<String, List<double>> dailySummary;
  /// 입고 예정 명세표 (아직 입고 처리 전)
  final List<ExpectedDelivery> expected;
  /// 배달 1건마다 차감할 포장 용기 품목ID ('' = 차감 안 함)
  final String deliveryPackItemId;

  /// 'menu' = 배달 메뉴 1개당 1개, 'order' = 배달 주문 1건당 1개
  final String deliveryPackBasis;
  final Map<String, String> optionRules; // 옵션명 → 차감하지 않을 품목ID
  final Set<String> processedOrders; // 이미 재고에 반영한 '주문기준일자|주문번호'
  final List<Item> items;
  final List<Supplier> suppliers;
  final List<SaleMenu> menus;
  final List<String> favorites;
}

/// 로그인한 회원의 매장 데이터를 Firestore에 저장·불러오기.
///
/// 위치 (ERD v0.6 기준, 모든 데이터는 회원ID 아래에 묶임)
///   users/{회원ID}/거래처/{거래처ID}
///   users/{회원ID}/품목/{품목ID}      ← 현재재고·거래처ID도 함께 저장 (ERD '재고' 테이블은 다음 단계에서 분리)
///   users/{회원ID}/메뉴/{메뉴ID}      ← POS상품명, 레시피(재료 목록) 포함
///   (12/11 바코드 기능 삭제: 예전 users/{회원ID}/바코드 문서는 불러올 때 한 번 정리하고 지움)
///   users/{회원ID}/옵션규칙/{옵션명}  ← 제외품목ID ("양파 빼기" → 양파는 차감하지 않음)
///   users/{회원ID}/주문/{주문ID}      ← 웹 POS 주문 (상태: 접수 → 처리됨 / 재고부족)
///   users/{회원ID} 문서의 '자주쓰는메뉴', '처리된주문', '발주수량기록' 필드
class StoreRepository {
  StoreRepository(this.uid);
  final String uid;

  FirebaseFirestore get _db => FirebaseFirestore.instance;
  DocumentReference<Map<String, dynamic>> get _user => _db.collection('users').doc(uid);
  CollectionReference<Map<String, dynamic>> get _suppliers => _user.collection('거래처');
  CollectionReference<Map<String, dynamic>> get _items => _user.collection('품목');
  CollectionReference<Map<String, dynamic>> get _menus => _user.collection('메뉴');
  /// 예전 바코드 컬렉션 (12/11 기능 삭제). 남은 문서를 정리할 때만 씀
  CollectionReference<Map<String, dynamic>> get _oldBarcodes => _user.collection('바코드');
  CollectionReference<Map<String, dynamic>> get _optionRules => _user.collection('옵션규칙');
  CollectionReference<Map<String, dynamic>> get _history => _user.collection('재고이력');
  CollectionReference<Map<String, dynamic>> get _intakes => _user.collection('입고기록');
  CollectionReference<Map<String, dynamic>> get _restocks => _user.collection('재입고요청');
  CollectionReference<Map<String, dynamic>> get _settles => _user.collection('마감이력'); // 예전 토스 마감 기록 (초기화 때 지우기만)
  // 12/13: 시연 데이터의 지난 재고이력을 [demoPackSize]건씩 묶은 문서 (한 건씩 쓰면 Firebase 하루 쓰기 한도 2만 건을 금방 씀)
  CollectionReference<Map<String, dynamic>> get _demoPacks => _user.collection('시연기록');
  CollectionReference<Map<String, dynamic>> get _orders => _user.collection('주문');

  /// 옵션명을 문서 이름으로 쓸 수 있게 ('/' 는 문서 경로 구분자라 바꿈)
  static String _optionDocId(String name) => name.replaceAll('/', '∕');

  /// 불러오기. 처음 로그인한 회원이면 [defaults](예시 데이터)를 저장하고 그대로 돌려준다.
  Future<StoreData> loadOrSeed(StoreData defaults) async {
    final results = await Future.wait([_user.get(), _suppliers.get(), _items.get(), _menus.get(), _oldBarcodes.get(), _optionRules.get()]);
    final userDoc = results[0] as DocumentSnapshot<Map<String, dynamic>>;
    final seeded = userDoc.data()?['매장데이터생성'] == true;
    if (!seeded) {
      await replaceAll(defaults);
      return defaults;
    }
    final favorites = (userDoc.data()?['자주쓰는메뉴'] as List?)?.cast<String>();
    final items = [for (final d in (results[2] as QuerySnapshot<Map<String, dynamic>>).docs) _itemFrom(d)];
    // 12/11 바코드 기능 삭제: 예전 바코드에 붙어 있던 거래처를 품목으로 한 번만 옮기고, 바코드 문서는 지운다
    final oldBarcodes = (results[4] as QuerySnapshot<Map<String, dynamic>>).docs;
    if (oldBarcodes.isNotEmpty) {
      final supOf = <String, String>{};
      for (final d in oldBarcodes) {
        final itemId = (d.data()['품목ID'] ?? '') as String;
        final supId = (d.data()['거래처ID'] ?? '') as String;
        if (itemId.isNotEmpty && supId.isNotEmpty) supOf.putIfAbsent(itemId, () => supId);
      }
      final batch = _db.batch();
      for (final x in items) {
        final sup = supOf[x.id];
        if (x.supplierId.isEmpty && sup != null) {
          x.supplierId = sup;
          batch.set(_items.doc(x.id), {'거래처ID': sup}, SetOptions(merge: true));
        }
      }
      for (final d in oldBarcodes) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }
    var optionRules = {
      for (final d in (results[5] as QuerySnapshot<Map<String, dynamic>>).docs)
        ((d.data()['옵션명'] ?? d.id) as String): (d.data()['제외품목ID'] ?? '') as String,
    };
    if (userDoc.data()?['옵션규칙기본생성'] != true) {
      final batch = _db.batch();
      final add = {for (final e in defaults.optionRules.entries) if (!optionRules.containsKey(e.key)) e.key: e.value};
      add.forEach((name, itemId) => batch.set(_optionRules.doc(_optionDocId(name)), {'옵션명': name, '제외품목ID': itemId}));
      batch.set(_user, {'옵션규칙기본생성': true}, SetOptions(merge: true));
      await batch.commit();
      optionRules = {...optionRules, ...add};
    }
    final processed = ((userDoc.data()?['처리된주문'] as List?) ?? const []).whereType<String>().toSet();
    return StoreData(
      optionRules: optionRules,
      processedOrders: processed,
      suppliers: [for (final d in (results[1] as QuerySnapshot<Map<String, dynamic>>).docs) _supplierFrom(d)],
      items: items,
      menus: [for (final d in (results[3] as QuerySnapshot<Map<String, dynamic>>).docs) _menuFrom(d)],
      favorites: favorites ?? defaults.favorites,
      // 예전 회원: 설정이 없으면 'container' 품목이 있을 때만 그 품목을 배달 용기로
      deliveryPackItemId: (userDoc.data()?['배달용기품목ID'] as String?) ??
          ((results[2] as QuerySnapshot<Map<String, dynamic>>).docs.any((d) => d.id == 'container') ? 'container' : ''),
      deliveryPackBasis: (userDoc.data()?['배달용기기준'] as String?) ?? 'menu',
      expected: [
        for (final m in (userDoc.data()?['입고예정'] as List?) ?? const [])
          if (ExpectedDelivery.fromMap(m) case final e?) e,
      ],
      dailySummary: {
        for (final MapEntry(:key, :value) in ((userDoc.data()?['대시보드일별금액'] as Map?) ?? const {}).entries)
          if (value is List && value.length == 4) '$key': [for (final v in value) v is num ? v.toDouble() : 0.0],
      },
      orderQtyLog: {
        for (final MapEntry(:key, :value) in ((userDoc.data()?['발주수량기록'] as Map?) ?? const {}).entries)
          if (value is List) '$key': [for (final v in value) if (v is num) v.toDouble()],
      },
    );
  }

  /// 기록 컬렉션(재고이력·입고기록·재입고요청·마감이력) 모두 지우기 — 문서가 많을 수 있어 400개씩 나눠 지움
  Future<void> clearRecords() async {
    for (final col in [_history, _intakes, _restocks, _settles, _demoPacks]) {
      final docs = (await col.get()).docs;
      for (var i = 0; i < docs.length; i += 400) {
        final batch = _db.batch();
        for (final d in docs.skip(i).take(400)) {
          batch.delete(d.reference);
        }
        await batch.commit();
      }
    }
  }

  /// 전체 덮어쓰기 (처음 생성, 데이터 초기화). 재고이력·입고기록도 비움
  Future<void> replaceAll(StoreData data) async {
    await clearRecords();
    final old = await Future.wait([_suppliers.get(), _items.get(), _menus.get(), _oldBarcodes.get(), _optionRules.get()]);
    final batch = _db.batch();
    for (final snap in old) {
      for (final d in snap.docs) {
        batch.delete(d.reference);
      }
    }
    for (final s in data.suppliers) {
      batch.set(_suppliers.doc(s.id), supplierToMap(s));
    }
    for (final x in data.items) {
      batch.set(_items.doc(x.id), _itemTo(x));
    }
    for (final m in data.menus) {
      batch.set(_menus.doc(m.id), _menuTo(m));
    }
    data.optionRules.forEach((name, itemId) => batch.set(_optionRules.doc(_optionDocId(name)), {'옵션명': name, '제외품목ID': itemId}));
    batch.set(
      _user,
      {
        '매장데이터생성': true,
        '옵션규칙기본생성': true,
        '자주쓰는메뉴': data.favorites,
        '처리된주문': data.processedOrders.toList(),
        '배달용기품목ID': data.deliveryPackItemId,
        '배달용기기준': data.deliveryPackBasis,
        '입고예정': [for (final e in data.expected) e.toMap()],
      },
      SetOptions(merge: true),
    );
    // 날짜 요약·발주 수량 기록은 통째로 바꿈 (merge로 쓰면 예전 값이 남음)
    batch.update(_user, {'대시보드일별금액': data.dailySummary, '발주수량기록': data.orderQtyLog});
    await batch.commit();
  }

  /// 재고 대시보드 날짜 요약 저장 (회원 문서의 '대시보드일별금액', 통째로 바꿈)
  Future<void> saveDailySummary(Map<String, List<double>> map) => _user.update({'대시보드일별금액': map});

  Future<void> upsertSuppliers(Iterable<Supplier> list) async {
    final batch = _db.batch();
    for (final s in list) {
      batch.set(_suppliers.doc(s.id), supplierToMap(s));
    }
    await batch.commit();
  }

  Future<void> deleteSupplier(String id) => _suppliers.doc(id).delete();

  Future<void> upsertItems(Iterable<Item> list) async {
    final batch = _db.batch();
    for (final x in list) {
      batch.set(_items.doc(x.id), _itemTo(x));
    }
    await batch.commit();
  }

  Future<void> deleteItem(String id) => _items.doc(id).delete();

  Future<void> deleteItems(Iterable<String> ids) async {
    final batch = _db.batch();
    for (final id in ids) {
      batch.delete(_items.doc(id));
    }
    await batch.commit();
  }

  Future<void> upsertMenus(Iterable<SaleMenu> list) async {
    final batch = _db.batch();
    for (final m in list) {
      batch.set(_menus.doc(m.id), _menuTo(m));
    }
    await batch.commit();
  }

  Future<void> deleteMenu(String id) => _menus.doc(id).delete();

  Future<void> setOptionRule(String option, String itemId) =>
      _optionRules.doc(_optionDocId(option)).set({'옵션명': option, '제외품목ID': itemId});

  /// 정산 승인한 주문번호를 추가 (같은 엑셀을 다시 올려도 두 번 차감하지 않게)
  Future<void> addProcessedOrders(Iterable<String> keys) =>
      _user.set({'처리된주문': FieldValue.arrayUnion(keys.toList())}, SetOptions(merge: true));

  // ---------------- 웹 POS 주문 ----------------

  /// 아직 처리하지 않은('접수') 주문을 실시간으로 (오래된 주문부터)
  Stream<List<PosOrder>> watchNewOrders() => _orders.where('상태', isEqualTo: '접수').snapshots().map((q) {
        final list = [for (final d in q.docs) _orderFrom(d)];
        list.sort((a, b) => a.time.compareTo(b.time));
        return list;
      });

  static PosOrder _orderFrom(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    return PosOrder(
      id: d.id,
      no: (m['주문번호'] ?? d.id).toString(),
      channel: (m['채널'] ?? '홀') as String,
      lines: [
        for (final x in (m['품목'] as List?) ?? const [])
          if (x is Map) PosOrderLine.fromMap(x), // 12/13: 재료변경도 읽음
      ],
      time: (m['주문일시'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  /// 주문 처리: 아직 '접수'일 때만 재고 차감·재고이력·주문 상태 변경을 한 번에 (휴대폰 두 대가 같은 주문을 두 번 빼지 않게)
  /// 처리했으면 true, 이미 다른 기기가 처리했으면 false
  Future<bool> completeOrder(String orderId, {required Map<String, double> deduct, required List<HistoryEntry> history, required List<String> lines}) =>
      _db.runTransaction((tx) async {
        final ref = _orders.doc(orderId);
        final snap = await tx.get(ref);
        if (snap.data()?['상태'] != '접수') return false;
        deduct.forEach((itemId, q) => tx.update(_items.doc(itemId), {'현재재고': FieldValue.increment(-q)}));
        // 12/13: 차감 품목마다 한 장씩 쓰던 재고이력을 한 장으로 묶음 (주문 1건 쓰기 2D+1 → D+2번)
        for (final d in historyDocs(history)) {
          tx.set(_history.doc(), d);
        }
        tx.update(ref, {'상태': '처리됨', '처리일시': FieldValue.serverTimestamp(), '차감내역': lines});
        return true;
      });

  /// 재고 부족 등으로 처리하지 못한 주문 (재고는 그대로)
  Future<void> rejectOrder(String orderId, String reason) => _db.runTransaction((tx) async {
        final ref = _orders.doc(orderId);
        final snap = await tx.get(ref);
        if (snap.data()?['상태'] != '접수') return;
        tx.update(ref, {'상태': '재고부족', '처리일시': FieldValue.serverTimestamp(), '메모': reason});
      });

  // ---------------- 기록 (재고이력 · 입고기록 · 재입고요청) ----------------

  /// 시연 데이터의 지난 기록을 한꺼번에 저장 (400개씩 나눠 저장)
  /// 12/13: 재고이력은 [demoPackSize]건씩 묶어 '시연기록' 문서에 (1,700여 건 → 문서 5개). 입고기록은 그대로 한 건씩
  Future<void> addRecords({
    List<HistoryEntry> history = const [],
    List<IntakeRecord> intakes = const [],
  }) async {
    final writes = <(DocumentReference<Map<String, dynamic>>, Map<String, dynamic>)>[
      for (final (i, pack) in packHistory(history).indexed) (_demoPacks.doc('재고이력_$i'), pack),
      for (final r in intakes) (_intakes.doc(), _intakeTo(r)),
    ];
    for (var i = 0; i < writes.length; i += 400) {
      final batch = _db.batch();
      for (final (ref, data) in writes.skip(i).take(400)) {
        batch.set(ref, data);
      }
      await batch.commit();
    }
  }

  Future<void> addHistory(HistoryEntry h) => _history.doc().set(_historyTo(h));

  /// 12/13: 한 번에 생긴 재고이력 여러 건(입고 승인 한 번 등)을 문서 하나로 저장 (쓰기 1번)
  Future<void> addHistoryAll(List<HistoryEntry> list) async {
    if (list.isEmpty) return;
    final batch = _db.batch();
    for (final d in historyDocs(list)) {
      batch.set(_history.doc(), d);
    }
    await batch.commit();
  }

  /// 12/13: 재고이력 → 저장할 문서들. 1건이면 예전과 같은 한 건 문서, 여러 건이면 [demoPackSize]건씩 묶은 문서
  /// (맨 위 '일시' = 묶음 안의 가장 늦은 시각이라 최신순 읽기에 그대로 걸림)
  @visibleForTesting
  static List<Map<String, dynamic>> historyDocs(List<HistoryEntry> list) {
    if (list.length == 1) return [_historyTo(list.first)];
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < list.length; i += demoPackSize) {
      final part = list.skip(i).take(demoPackSize).toList();
      final latest = part.map((h) => h.time).reduce((a, b) => a.isAfter(b) ? a : b);
      out.add({'일시': Timestamp.fromDate(latest), '건수': part.length, '기록': [for (final h in part) _historyTo(h)]});
    }
    return out;
  }

  /// 재고이력 문서 하나 → 기록들 (묶음 문서면 여러 건, 예전 한 건 문서면 한 건)
  @visibleForTesting
  static List<HistoryEntry> historyFromDoc(Map<String, dynamic> m) => m['기록'] is List ? unpackHistory(m) : [_historyFrom(m)];

  static Map<String, dynamic> _historyTo(HistoryEntry h) => {
        '품목ID': h.itemId,
        '변동수량': h.delta,
        '변동후재고': h.after,
        '사유': h.reason,
        '구분': h.kind,
        '일시': Timestamp.fromDate(h.time),
      };

  static HistoryEntry _historyFrom(Map m) => HistoryEntry(
        itemId: (m['품목ID'] ?? '') as String,
        delta: _num(m['변동수량']),
        after: _num(m['변동후재고']),
        reason: (m['사유'] ?? '') as String,
        kind: (m['구분'] ?? '') as String,
        time: (m['일시'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );

  /// 시연 기록 묶음 한 문서의 크기 (400건 ≈ 100KB, 문서 한도 1MB보다 한참 작음)
  static const demoPackSize = 400;

  /// 12/13: 재고이력 여러 건 → '시연기록' 문서 내용들 ([demoPackSize]건씩)
  @visibleForTesting
  static List<Map<String, dynamic>> packHistory(List<HistoryEntry> list) => [
        for (var i = 0; i < list.length; i += demoPackSize)
          {
            '종류': '재고이력',
            '기록': [for (final h in list.skip(i).take(demoPackSize)) _historyTo(h)],
          },
      ];

  /// '시연기록' 문서 하나 → 재고이력 목록
  @visibleForTesting
  static List<HistoryEntry> unpackHistory(Map<String, dynamic>? m) {
    final raw = m?['기록'];
    return [
      for (final x in raw is List ? raw : const [])
        if (x is Map) _historyFrom(x),
    ];
  }

  /// 최근 재고 변동 [limit]건 (최신순). 12/13: 시연 기록 묶음도 함께 읽어 날짜순으로 합침
  Future<List<HistoryEntry>> loadHistory({int limit = 600}) async {
    final res = await Future.wait<Object>([_savedHistory(limit), _demoPacks.get()]);
    final packs = res[1] as QuerySnapshot<Map<String, dynamic>>;
    return mergeHistory(res[0] as List<HistoryEntry>, [for (final d in packs.docs) ...unpackHistory(d.data())], limit);
  }

  /// 앱을 켤 때 처음 읽는 재고이력 문서 수. 12/13: 묶음 문서에는 여러 건이 들어 있어 보통 이만큼만 읽어도 [limit]건이 참
  static const historyFirstPage = 60;

  /// '재고이력' 문서를 최신순으로 [limit]건이 찰 때까지만 읽음 (예전: 문서 600개를 늘 읽음).
  /// 모자라면 남은 건수만큼만 더 읽으니 예전 한 건 문서만 있어도 읽는 문서 수는 예전과 같음
  Future<List<HistoryEntry>> _savedHistory(int limit) async {
    final out = <HistoryEntry>[];
    var packed = false;
    DocumentSnapshot<Map<String, dynamic>>? last;
    var page = historyFirstPage < limit ? historyFirstPage : limit;
    while (page > 0) {
      var q = _history.orderBy('일시', descending: true).limit(page);
      if (last != null) q = q.startAfterDocument(last);
      final docs = (await q.get()).docs;
      for (final d in docs) {
        final data = d.data();
        packed |= data['기록'] is List;
        out.addAll(historyFromDoc(data));
      }
      if (docs.length < page || out.length >= limit) break;
      last = docs.last;
      page = limit - out.length;
    }
    if (packed) out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  /// 따로 저장한 재고이력과 시연 기록 묶음을 합쳐 최신순 [limit]건
  @visibleForTesting
  static List<HistoryEntry> mergeHistory(List<HistoryEntry> saved, List<HistoryEntry> packed, int limit) {
    if (packed.isEmpty) return saved.length > limit ? saved.sublist(0, limit) : saved; // 묶음이 없으면 예전과 같음
    final all = [...saved, ...packed]..sort((a, b) => b.time.compareTo(a.time));
    return all.length > limit ? all.sublist(0, limit) : all;
  }

  Future<void> addIntake(IntakeRecord r) => _intakes.doc().set(_intakeTo(r));

  static Map<String, dynamic> _intakeTo(IntakeRecord r) => {
        '명세표번호': r.invoiceNo,
        '거래처명': r.supplier,
        '입고일': r.date,
        '품목수': r.lineCount,
        '불일치수': r.mismatchCount,
        '불일치내용': r.shortages,
        '처리시간초': r.seconds,
        '덤품목': r.freeItems,
        '명세표지문': r.fingerprint,
        '입고품목': r.items,
        '금액': r.amount,
        '승인일시': Timestamp.fromDate(r.time),
      };

  Future<List<IntakeRecord>> loadIntakes({int limit = 100}) async {
    final q = await _intakes.orderBy('승인일시', descending: true).limit(limit).get();
    return [
      for (final d in q.docs)
        IntakeRecord(
          invoiceNo: (d.data()['명세표번호'] ?? '') as String,
          supplier: (d.data()['거래처명'] ?? '') as String,
          date: (d.data()['입고일'] ?? '') as String,
          lineCount: _num(d.data()['품목수']).toInt(),
          mismatchCount: _num(d.data()['불일치수']).toInt(),
          shortages: ((d.data()['불일치내용'] as List?) ?? const []).whereType<String>().toList(),
          seconds: _num(d.data()['처리시간초']).toInt(),
          freeItems: ((d.data()['덤품목'] as List?) ?? const []).whereType<String>().toList(),
          fingerprint: (d.data()['명세표지문'] ?? '') as String,
          items: ((d.data()['입고품목'] as List?) ?? const []).whereType<String>().toList(),
          amount: _num(d.data()['금액']).toInt(),
          time: (d.data()['승인일시'] as Timestamp?)?.toDate() ?? DateTime.now(),
        ),
    ];
  }

  Future<void> addRestock(RestockRequest r) => _restocks.doc().set({
        '거래처명': r.supplier,
        '전화번호': r.phone,
        '요청품목': r.lines,
        '문자내용': r.message,
        '요청일시': Timestamp.fromDate(r.time),
      });

  /// 입고 예정 명세표 저장 (회원 문서의 '입고예정')
  Future<void> saveExpected(List<ExpectedDelivery> list) =>
      _user.set({'입고예정': [for (final e in list) e.toMap()]}, SetOptions(merge: true));

  /// 배달 포장 용기 설정 저장
  Future<void> saveDeliveryPack(String itemId, String basis) =>
      _user.set({'배달용기품목ID': itemId, '배달용기기준': basis}, SetOptions(merge: true));

  Future<void> saveFavorites(List<String> favorites) =>
      _user.set({'자주쓰는메뉴': favorites}, SetOptions(merge: true));

  /// 품목별 최근 발주 수량 저장 (회원 문서의 '발주수량기록': 품목ID → 수량 목록)
  Future<void> saveOrderQtyLog(Map<String, List<double>> map) =>
      _user.set({'발주수량기록': map}, SetOptions(merge: true));

  // ---------------- 앱 모델 ↔ Firestore 문서 (필드 이름은 ERD 컬럼명 기준) ----------------

  static String _hhmm(int minute) => '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

  /// 거래처 → Firestore 문서. 정기 발주 묶음은 '정기발주'에, 예전 앱이 읽을 수 있게 '발주요일'(합친 요일)·'발주시간'(첫 묶음)도 같이 씀
  @visibleForTesting
  static Map<String, dynamic> supplierToMap(Supplier s) => {
        '거래처ID': s.id,
        '거래처명': s.name,
        '전화번호': s.phone,
        '사업분류': s.businessType,
        '사업자등록번호': s.bizNumber,
        '발주요일': s.orderDays,
        '발주시간': _hhmm(s.orderMinute),
        '정기발주': [
          for (final p in s.orderPlans)
            {
              'ID': p.id,
              '이름': p.name,
              '요일': p.days,
              '시간': _hhmm(p.minute),
              '품목ID': p.itemIds,
              '수량': {for (final id in p.itemIds) if ((p.qty[id] ?? 0) > 0) id: p.qty[id]},
              if (p.allItems) '전체품목': true,
            },
        ],
      };

  /// "09:00" → 540 (없거나 잘못된 값이면 오전 9:00)
  static int _orderMinuteFrom(Object? v) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch('${v ?? ''}'.trim());
    if (m == null) return Supplier.defaultOrderMinute;
    final h = int.parse(m.group(1)!), mm = int.parse(m.group(2)!);
    return h < 24 && mm < 60 ? h * 60 + mm : Supplier.defaultOrderMinute;
  }

  static List<int> _daysFrom(Object? v) => [
        for (final d in (v is List ? v : const []))
          if (d is num && d >= 1 && d <= 7) d.toInt(),
      ]..sort();

  /// Firestore 문서 → 거래처. '정기발주'가 없는 예전 문서는 '발주요일'·'발주시간'을 '전체 품목' 묶음 1개로 옮김
  @visibleForTesting
  static Supplier supplierFromMap(String id, Map<String, dynamic> m) {
    final plans = m['정기발주'];
    return Supplier(
      id: id,
      name: (m['거래처명'] ?? '') as String,
      phone: (m['전화번호'] ?? '') as String,
      businessType: (m['사업분류'] ?? '') as String,
      bizNumber: (m['사업자등록번호'] ?? '') as String,
      orderDays: _daysFrom(m['발주요일']),
      orderMinute: _orderMinuteFrom(m['발주시간']),
      orderPlans: plans is! List
          ? null
          : [
              for (final (i, p) in plans.indexed)
                if (p is Map)
                  OrderPlan(
                    id: '${p['ID'] ?? 'plan$i'}',
                    name: '${p['이름'] ?? ''}',
                    days: _daysFrom(p['요일']),
                    minute: _orderMinuteFrom(p['시간']),
                    itemIds: [for (final x in (p['품목ID'] is List ? p['품목ID'] as List : const [])) '$x'],
                    qty: {
                      if (p['수량'] is Map)
                        for (final MapEntry(:key, :value) in (p['수량'] as Map).entries)
                          if (value is num && value > 0) '$key': value.toDouble(),
                    },
                    allItems: p['전체품목'] == true,
                  ),
            ],
    );
  }

  static Supplier _supplierFrom(QueryDocumentSnapshot<Map<String, dynamic>> d) => supplierFromMap(d.id, d.data());

  static Map<String, dynamic> _itemTo(Item x) => {
        '품목ID': x.id,
        '품목명': x.name,
        '아이콘': x.icon,
        '기본단위': x.unit,
        '현재재고': x.qty,
        '안전재고': x.safe,
        '보관구분': x.storage,
        '최근입고일': x.lastReceived,
        '개당무게g': x.unitWeightG,
        '환산출처': x.weightSource,
        '정보확인필요': x.needsReview,
        '규격': x.description,
        '분류': x.category,
        '단가원': x.unitCost,
        '이전단가원': x.prevCost,
        '단가변경일': x.costChangedAt,
        '거래처ID': x.supplierId,
      };

  static double _num(Object? v, [double fallback = 0]) => v is num ? v.toDouble() : fallback;

  static Item _itemFrom(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    return Item(
      id: d.id,
      name: (m['품목명'] ?? '') as String,
      icon: (m['아이콘'] ?? '📦') as String,
      unit: (m['기본단위'] ?? '개') as String,
      qty: _num(m['현재재고']),
      safe: _num(m['안전재고']),
      storage: (m['보관구분'] ?? '상온') as String,
      lastReceived: (m['최근입고일'] ?? '') as String,
      unitWeightG: m['개당무게g'] is num ? (m['개당무게g'] as num).toDouble() : null,
      description: (m['규격'] ?? '') as String,
      category: (m['분류'] ?? '') as String,
      weightSource: (m['환산출처'] ?? '') as String,
      needsReview: m['정보확인필요'] == true,
      unitCost: m['단가원'] is num ? (m['단가원'] as num).toDouble() : null,
      prevCost: m['이전단가원'] is num ? (m['이전단가원'] as num).toDouble() : null,
      costChangedAt: (m['단가변경일'] ?? '') as String,
      supplierId: (m['거래처ID'] ?? '') as String,
    );
  }

  static Map<String, dynamic> _menuTo(SaleMenu m) => {
        '메뉴ID': m.id,
        '메뉴명': m.name,
        'POS상품명': m.posAlias,
        '판매가': m.price,
        // ERD '레시피' 테이블(메뉴ID × 품목ID)을 메뉴 문서 안의 목록으로 저장
        '레시피': [
          for (final r in m.recipe) {'레시피ID': r.id, '품목ID': r.itemId, '사용량': r.qty, '단위': r.unit},
        ],
      };

  static SaleMenu _menuFrom(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    final rows = (m['레시피'] as List?) ?? const [];
    return SaleMenu(
      id: d.id,
      name: (m['메뉴명'] ?? '') as String,
      posAlias: (m['POS상품명'] ?? '') as String,
      price: m['판매가'] is num ? (m['판매가'] as num).round() : null,
      recipe: [
        for (final r in rows.whereType<Map>())
          RecipeRow(
            id: (r['레시피ID'] ?? '') as String,
            itemId: (r['품목ID'] ?? '') as String,
            qty: _num(r['사용량']),
            unit: (r['단위'] ?? '개') as String,
          ),
      ],
    );
  }
}
