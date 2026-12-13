import 'dart:async';
import 'package:flutter/foundation.dart';

import '../models/business.dart';
import '../models/daily_price.dart';
import '../models/demo_records.dart';
import '../models/item.dart';
import '../models/market.dart';
import '../services/auth_service.dart' show Member;
import '../services/daily_price_service.dart';
import '../services/market_price_service.dart';
import '../services/invoice_ai.dart';
import '../services/invoice_ocr.dart';
import '../services/llm_service.dart';
import '../services/sms_service.dart';
import '../services/notify_service.dart';
import '../services/photo_store.dart';
import '../services/store_repository.dart';
import '../widgets/common.dart' show fmt;

/// HTML의 data + view + actions{} 를 한 곳에 모은 앱 상태.
/// 값을 바꾼 뒤 notifyListeners()를 부르면 HTML의 render()처럼 화면이 다시 그려진다.
/// 메서드가 String을 돌려주면 화면 아래 알림(토스트)으로 보여준다.
class AppState extends ChangeNotifier {
  static const tabHome = 0;
  static const tabIntake = 1;
  static const tabStock = 2;
  static const tabAi = 3;

  AppState() {
    _loadPhotos();
  }

  // ---------------- 데이터 ----------------
  int tab = tabHome;
  List<Item> items = [];
  final List<HistoryEntry> history = [];

  /// 최근 입고 기록 (거래처별 불일치 통계 · 처리 시간)
  final List<IntakeRecord> intakes = [];

  /// 명세표 분석을 시작한 시각 (입고 1건 처리 시간 측정용)
  DateTime? intakeStartedAt;

  /// 방금 승인한 입고의 처리 시간(초)
  int? lastIntakeSeconds;

  /// 명세표 없이 입고 (영수증·시장 구매 등 직접 입력)
  bool manualIntake = false;

  /// 입고 예정(발주)에서 [주문대로 입고]로 시작했는지
  bool fromExpected = false;

  /// 주문대로 입고: 명세표에 청구됐는데 주문에 없는 품목 ("식물성 휘핑크림 14,000원")
  List<String> extraCharges = [];

  /// 명세표 가격 읽는 중
  bool priceBusy = false;

  /// 검수 대기: 명세표 사진만 찍어 두고 나중에 검수할 입고 (폰에 저장)
  List<PendingIntake> pendingIntakes = [];

  /// 입고 예정 명세표: 오늘 받을 거래처 명세표 중 아직 입고 처리하지 않은 것 (승인하면 그 거래처 것이 빠짐)
  List<ExpectedDelivery> expectedDeliveries = [];

  /// 재고 대시보드 그래프용 지난 날짜 금액 요약(만원, 시연 데이터): 'yyyymmdd' → [입고, 판매, 폐기, 파손·추가소모]
  Map<String, List<double>> dailySummary = {};

  /// 배달 포장 용기: 차감할 품목ID ('' = 차감 안 함), 기준 'menu'(메뉴 1개당) / 'order'(주문 1건당)
  String deliveryPackItemId = '';
  String deliveryPackBasis = 'menu';
  Receipt receipt = Receipt();
  bool receiptApproved = false;
  final List<ChatMessage> chat = [];
  List<Supplier> suppliers = [];

  /// 시연 거래처: A 한빛식자재(농산물·식자재) · B 다온축산(축산·유제품). 시연 명세표 PDF(명세표_v3)와 같은 사업자번호
  /// 전화는 12/14 시연에서 발주 문자가 실제로 가는지 보려고 둘 다 같은 번호 (시연 명세서 명세서_1214와 같음)
  static List<Supplier> defaultSuppliers() => [
        Supplier(id: 'supA', name: '한빛식자재', phone: '010-4616-7155', businessType: '식자재 도매', bizNumber: '123-45-67890'),
        Supplier(id: 'supB', name: '다온축산', phone: '010-4616-7155', businessType: '축산물·유제품 도매', bizNumber: '234-56-78901'),
      ];
  List<SaleMenu> menus = [];

  /// 시연 메뉴 3개 (1인분 기준). 소금·후추·설탕·튀김 기름·공깃밥은 차감하지 않음
  static List<SaleMenu> defaultMenus() => [
        // 토마토 샐러드: 완숙토마토 2개 + 양파 1/4개, 올리브오일·레몬즙 1.5스푼씩 (1스푼 = 10ml)
        SaleMenu(id: 'm1', name: '토마토 샐러드', posAlias: '토마토 샐러드, 토마토샐러드', price: 9000, recipe: [
          RecipeRow(id: 'r1', itemId: 'tomato', qty: 2, unit: '개'),
          RecipeRow(id: 'r2', itemId: 'onion', qty: 50, unit: 'g'), // 양파 1/4개
          RecipeRow(id: 'r3', itemId: 'basil', qty: 3, unit: 'g'), // 잎 5~6장
          RecipeRow(id: 'r4', itemId: 'olive', qty: 15, unit: 'ml'), // 1.5스푼
          RecipeRow(id: 'r5', itemId: 'lemon', qty: 15, unit: 'ml'), // 1.5스푼
        ]),
        // 크림파스타(베이컨): 면 100g, 생크림:우유 = 1:1
        SaleMenu(id: 'm2', name: '크림파스타', posAlias: '크림파스타, 크림 파스타', price: 13000, recipe: [
          RecipeRow(id: 'r6', itemId: 'pasta', qty: 100, unit: 'g'),
          RecipeRow(id: 'r7', itemId: 'cream', qty: 150, unit: 'ml'),
          RecipeRow(id: 'r8', itemId: 'milk', qty: 150, unit: 'ml'),
          RecipeRow(id: 'r9', itemId: 'bacon', qty: 30, unit: 'g'), // 2줄 정도
          RecipeRow(id: 'r10', itemId: 'onion', qty: 50, unit: 'g'),
          RecipeRow(id: 'r11', itemId: 'garlic', qty: 15, unit: 'g'), // 3알 정도
          RecipeRow(id: 'r12', itemId: 'olive', qty: 15, unit: 'ml'),
          RecipeRow(id: 'r13', itemId: 'butter', qty: 15, unit: 'g'),
          RecipeRow(id: 'r14', itemId: 'parmesan', qty: 10, unit: 'g'),
        ]),
        // 포크커틀렛(경양식 돈가스): 등심 150g, 튀김옷(밀가루→달걀→빵가루), 소스, 양배추 샐러드
        SaleMenu(id: 'm3', name: '포크커틀렛', posAlias: '포크커틀렛, 포크 커틀렛, 돈가스', price: 11000, recipe: [
          RecipeRow(id: 'r15', itemId: 'pork', qty: 150, unit: 'g'),
          RecipeRow(id: 'r16', itemId: 'egg', qty: 0.5, unit: '개'),
          RecipeRow(id: 'r17', itemId: 'flour', qty: 20, unit: 'g'),
          RecipeRow(id: 'r18', itemId: 'crumbs', qty: 40, unit: 'g'),
          RecipeRow(id: 'r19', itemId: 'cutsauce', qty: 60, unit: 'ml'),
          RecipeRow(id: 'r20', itemId: 'cabbage', qty: 50, unit: 'g'),
        ]),
      ];

  // ---------------- 판매 설정 (옵션 규칙 · 배달 용기) ----------------
  /// 옵션명 → 차감하지 않을 품목ID ('' = 재고에 영향 없음)
  Map<String, String> optionRules = {};

  /// 옵션 처리 방법 저장 (itemId '' = 재고에 영향 없음)
  void setOptionRule(String option, String itemId) {
    optionRules[option] = itemId;
    _save((r) => r.setOptionRule(option, itemId));
    notifyListeners();
  }

  /// 배달 포장 용기 설정 저장
  void setDeliveryPack(String itemId, String basis) {
    deliveryPackItemId = itemId;
    deliveryPackBasis = basis == 'order' ? 'order' : 'menu';
    _save((r) => r.saveDeliveryPack(deliveryPackItemId, deliveryPackBasis));
    notifyListeners();
  }

  /// POS 상품명으로 연결된 메뉴 찾기 (메뉴마다 별칭 여러 개, 띄어쓰기는 무시)
  SaleMenu? menuForPos(String posName) {
    String key(String v) => v.replaceAll(RegExp(r'\s+'), '');
    final p = key(posName);
    for (final m in menus) {
      if (m.aliases.any((a) => key(a) == p)) return m;
    }
    return null;
  }

  SaleMenu? menuById(String id) {
    for (final m in menus) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// 홈의 자주 쓰는 메뉴 (순서대로 표시)
  static const defaultFavorites = ['suppliers', 'recipe', 'items', 'ai'];
  List<String> favorites = [...defaultFavorites];

  /// 품목별 최근 발주 수량 (오래된 것 → 최근, 최대 10개). 발주 화면 기본 수량에 씀
  Map<String, List<double>> orderQtyLog = {};

  // ---------------- 로그인한 회원 (ERD 회원) ----------------
  Member? member;

  /// 홈 프로필 카드 사진 (폰에 저장, 없으면 아이콘)
  String? profileImagePath;

  /// 프로필 사진 저장/지우기 ([sourcePath] null = 지우고 아이콘 사용)
  Future<String?> setProfilePhoto(String? sourcePath) async {
    final uid = storeUid;
    if (uid == null || kIsWeb) return '로그인 후 사용할 수 있어요.';
    try {
      profileImagePath = await PhotoStore.saveProfile(uid, sourcePath);
      notifyListeners();
      return null;
    } catch (e) {
      return '프로필 사진을 저장하지 못했어요. ($e)';
    }
  }

  void setMember(Member? m) {
    member = m;
    notifyListeners();
  }

  // ---------------- 회원별 매장 데이터 (Firestore) ----------------
  StoreRepository? _repo;

  /// 지금 불러와 있는 매장 데이터의 회원ID. 다른 회원으로 로그인하면 다시 불러온다.
  String? storeUid;
  bool storeLoading = false;
  String? storeError;

  /// 새 회원·데이터 초기화: 빈 매장 (품목·거래처·메뉴·옵션 없음)
  StoreData _emptyStore() => StoreData(
        items: [],
        suppliers: [],
        menus: [],
        favorites: [...defaultFavorites],
        optionRules: {},
        deliveryPackItemId: '',
        deliveryPackBasis: 'menu',
      );

  /// 발표·시연용 예시 데이터 (설정 > 시연 데이터 불러오기)
  StoreData _demoStore() => _demoStoreOf(seedItems());

  StoreData _demoStoreOf(List<Item> items) => StoreData(
        items: items,
        suppliers: _demoSuppliers(items),
        menus: defaultMenus(),
        favorites: [...defaultFavorites],
        optionRules: defaultOptionRules(),
        deliveryPackItemId: 'container',
        deliveryPackBasis: 'menu',
        // 12/12 밤: 오늘 들어올 명세표(다온축산 입고 예정)는 뺌 — 입고는 시연 1부에서 다 보여 줬으므로
        // 2부 홈에 '오늘 입고 1건'·'입고 예정 1'이 남지 않게. 다온축산은 2일 전에 받았고 한빛식자재는 3일 전에 받음
        expected: const [],
      );

  /// 시연용 정기 발주: 한빛식자재는 3일 뒤 · 6일 뒤(품목 전부), 다온축산은 2일 뒤 육류 · 5일 뒤 유제품 (오늘은 발주일 없음)
  /// → 시연 2부 (12/12 밤: 입고 장면은 1부에서 보여 줘서 뺌): ① 토마토 샐러드 단체 주문으로 토마토·바질 부족,
  ///   토마토는 한빛 발주일 전에 떨어짐 ② 한빛식자재 긴급 발주
  List<Supplier> _demoSuppliers(List<Item> items) {
    int wd(int plus) => (DateTime.now().weekday - 1 + plus) % 7 + 1;
    List<String> ids(String sup, [String? category]) => [
          for (final x in items)
            if (x.supplierId == sup && (category == null || x.category == category)) x.id,
        ];
    final list = defaultSuppliers();
    for (final x in list) {
      x.orderPlans = switch (x.id) {
        'supA' => [
            OrderPlan(id: 'demoA', days: [wd(3), wd(6)]..sort(), itemIds: ids('supA')),
          ],
        'supB' => [
            OrderPlan(id: 'demoB1', name: '육류', days: [wd(2)], minute: 10 * 60, itemIds: ids('supB', '축산물')),
            OrderPlan(id: 'demoB2', name: '유제품', days: [wd(5)], itemIds: ids('supB', '유제품')),
          ],
        _ => <OrderPlan>[],
      };
    }
    return list;
  }

  /// 예전 정기 발주(요일·시간만, '전체 품목')를 그 거래처에서 입고받은 품목을 모두 고른 보통 묶음으로 바꿈. 바꾼 게 있으면 true
  @visibleForTesting
  bool expandLegacyPlans() {
    var changed = false;
    for (final sup in suppliers) {
      for (final p in sup.orderPlans) {
        if (!p.allItems) continue;
        p
          ..allItems = false
          ..itemIds = [
            for (final x in items)
              if (x.supplierId == sup.id) x.id,
          ];
        changed = true;
      }
    }
    return changed;
  }

  /// 로그인한 회원의 매장 데이터를 불러온다. 처음 로그인이면 예시 데이터를 만들어 저장한다.
  Future<void> loadStore(String uid) async {
    if (storeLoading) return;
    storeLoading = true;
    storeError = null;
    notifyListeners();
    try {
      final repo = StoreRepository(uid);
      final data = await repo.loadOrSeed(_emptyStore());
      _resetAll();
      items = data.items;
      suppliers = data.suppliers;
      menus = data.menus;
      favorites = data.favorites;
      orderQtyLog = {for (final e in data.orderQtyLog.entries) e.key: [...e.value]};
      optionRules = {...data.optionRules};
      expectedDeliveries = [...data.expected];
      dailySummary = data.dailySummary;
      deliveryPackItemId = data.deliveryPackItemId;
      deliveryPackBasis = data.deliveryPackBasis;
      _repo = repo;
      storeUid = uid;
      if (expandLegacyPlans()) _save((r) => r.upsertSuppliers(suppliers)); // 예전 '전체 품목' 정기 발주 → 입고받은 품목 고른 묶음
      unawaited(loadMarket()); // 공공 도매 시세 (실패해도 앱은 그대로 동작)
      // 재고 변동 이력·입고 기록·마감 기록 (실패해도 매장 데이터는 그대로 사용)
      try {
        final loaded = await Future.wait([repo.loadHistory(), repo.loadIntakes()]);
        history.addAll(loaded[0] as List<HistoryEntry>);
        intakes.addAll(loaded[1] as List<IntakeRecord>);
      } catch (e) {
        debugPrint('이력 불러오기 실패: $e');
      }
      // 다른 회원이 찍어 둔 입고 사진이 남아 있으면 지움 (새 가입·계정 변경). 그다음 검수 대기 목록
      if (!kIsWeb) {
        try {
          await PhotoStore.claimFor(uid);
          photos = await PhotoStore.loadAll();
          profileImagePath = await PhotoStore.loadProfile(uid);
          final saved = await PhotoStore.loadPending();
          pendingIntakes = [
            for (final j in saved)
              if (PendingIntake.fromJson(j) case final p? when photos.containsKey(p.slot)) p,
          ];
        } catch (_) {}
      }
      // 웹 POS 주문 받기 시작 (매장 데이터를 다 불러온 뒤)
      _listenOrders(repo);
    } catch (_) {
      storeError = '매장 정보를 불러오지 못했어요. 인터넷 연결을 확인해 주세요.';
    }
    storeLoading = false;
    notifyListeners();
  }

  /// 로그아웃: 이전 회원의 데이터를 화면에서 지운다.
  void clearStore() {
    _orderSub?.cancel();
    _orderSub = null;
    _repo = null;
    storeUid = null;
    profileImagePath = null;
    storeError = null;
    _resetAll();
    notifyListeners();
  }

  // ---------------- 웹 POS 주문 (실시간 차감) ----------------
  StreamSubscription<List<PosOrder>>? _orderSub;

  /// 순서대로 하나씩 처리 (같은 품목을 동시에 빼지 않게)
  Future<void> _orderChain = Future.value();
  final Set<String> _ordersQueued = {};

  /// 방금 처리한 POS 주문 알림 문구 (MainShell이 화면 아래 알림으로 보여 줌)
  final orderNotice = ValueNotifier<String?>(null);

  /// 오늘 처리한 POS 주문 수
  int get todayPosOrders {
    final now = DateTime.now();
    return {
      for (final h in history)
        if (h.kind == '판매' && h.reason.startsWith('POS 주문 #') && h.time.year == now.year && h.time.month == now.month && h.time.day == now.day)
          h.reason.split(' ')[2],
    }.length;
  }

  void _listenOrders(StoreRepository repo) {
    _orderSub?.cancel();
    _orderSub = repo.watchNewOrders().listen((orders) {
      for (final o in orders) {
        if (!_ordersQueued.add(o.id)) continue;
        _orderChain = _orderChain.then((_) async {
          try {
            await _processOrder(repo, o);
          } catch (e) {
            debugPrint('POS 주문 처리 오류: $e');
            _ordersQueued.remove(o.id); // 인터넷 문제 등: 다음 변경 때 다시 시도
          }
        });
      }
    }, onError: (Object e) => debugPrint('POS 주문 받기 오류: $e'));
  }

  /// 12/13: 웹 POS 주문 한 줄의 메뉴 1개당 차감량 (재고 단위). [changes] = 손님 요청 재료 증감 (주문 HTML이 보냄)
  /// 레시피 양 + 증감 (0 아래로는 안 내려감 = 빼기) · 레시피에 없는 재료를 +로 보내면 추가 재료.
  /// 품목은 ID → 이름(띄어쓰기 무시) 순으로 찾음. 문제는 [problems]에 넣음 (주문을 '재고부족'으로 돌려보냄)
  /// note: "완숙토마토 +1개, 양파 빼기" (바꾼 게 없으면 ''. 사유의 ' · '는 메뉴 나눔이라 쉼표로)
  @visibleForTesting
  ({Map<String, double> need, String note}) posLineNeed(SaleMenu m, List<PosIngredientChange> changes, List<String> problems) {
    final need = <String, double>{};
    final units = <String, String>{}; // 품목ID → 레시피 단위 (증감 단위가 비었을 때)
    for (final r in m.recipe) {
      final item = itemById(r.itemId);
      if (item == null) {
        problems.add('${m.name}: 레시피 품목이 없어요');
        continue;
      }
      final q = toStockUnit(item, r.qty, r.unit);
      if (q == null) {
        problems.add('${item.name}: ${r.unit} → ${item.unit} 환산 불가');
        continue;
      }
      need[item.id] = (need[item.id] ?? 0) + q;
      units[item.id] ??= r.unit;
    }
    final notes = <String>[];
    for (final c in changes) {
      if (c.delta == 0 || c.delta.isNaN) continue;
      String key(String v) => v.replaceAll(RegExp(r'\s+'), '');
      final item = itemById(c.itemId) ?? (c.itemName.trim().isEmpty ? null : items.where((x) => key(x.name) == key(c.itemName)).firstOrNull);
      if (item == null) {
        problems.add("${m.name}: 재료변경 품목 '${c.itemName.isEmpty ? c.itemId : c.itemName}'을(를) 찾지 못했어요");
        continue;
      }
      if (c.delta < 0 && !need.containsKey(item.id)) continue; // 레시피에 없는 재료를 빼 달라고 하면 그냥 둠
      final unit = c.unit.isEmpty ? (units[item.id] ?? item.unit) : c.unit;
      final q = toStockUnit(item, c.delta.abs(), unit);
      if (q == null) {
        problems.add('${item.name}: $unit → ${item.unit} 환산 불가');
        continue;
      }
      final v = (need[item.id] ?? 0) + (c.delta < 0 ? -q : q);
      need[item.id] = v < 1e-9 ? 0 : v;
      notes.add(c.delta < 0 && v < 1e-9 ? '${item.name} 빼기' : '${item.name} ${c.delta > 0 ? '+' : '−'}${fmt(c.delta.abs())}$unit');
    }
    if (changes.isNotEmpty) need.removeWhere((_, v) => v <= 0); // 뺀 재료는 이력에 −0으로 안 남게
    return (need: need, note: notes.join(', '));
  }

  /// 주문 1건: 메뉴 레시피 × 수량 (+ 배달 용기) 만큼 재고 차감. 재고가 모자라면 차감하지 않고 '재고부족'
  Future<void> _processOrder(StoreRepository repo, PosOrder o) async {
    if (_repo != repo) return; // 로그아웃·계정 변경
    final lines = <(SaleMenu, int, List<PosIngredientChange>)>[];
    final problems = <String>[];
    for (final l in o.lines) {
      if (l.qty <= 0) continue;
      final menu = menus.where((m) => m.id == l.menuId).firstOrNull ?? menuForPos(l.menuName);
      if (menu == null) {
        problems.add("메뉴 '${l.menuName}'을(를) 찾지 못했어요");
        continue;
      }
      lines.add((menu, l.qty, l.changes));
    }
    final need = <String, double>{};
    final titles = <String>[]; // "토마토 샐러드 1 (완숙토마토 +1개, 양파 빼기)"
    for (final (m, n, changes) in lines) {
      final one = posLineNeed(m, changes, problems); // 12/13: 메뉴 1개당 (재료변경 반영)
      one.need.forEach((k, v) => need[k] = (need[k] ?? 0) + v * n);
      titles.add('${m.name} $n${one.note.isEmpty ? '' : ' (${one.note})'}');
    }
    final menuCount = lines.fold<int>(0, (a, e) => a + e.$2);
    if (o.channel == '배달' && deliveryPackItemId.isNotEmpty && itemById(deliveryPackItemId) != null) {
      need[deliveryPackItemId] = (need[deliveryPackItemId] ?? 0) + (deliveryPackBasis == 'order' ? 1 : menuCount);
    }
    for (final e in need.entries) {
      final it = itemById(e.key)!;
      if (it.qty + 1e-9 < e.value) problems.add('${it.name} 부족 (필요 ${fmt(e.value)}${it.unit}, 재고 ${fmt(it.qty)}${it.unit})');
    }
    final title = titles.join(' · ');
    if (lines.isEmpty || problems.isNotEmpty) {
      final reason = problems.isEmpty ? '주문 품목이 없어요' : problems.join(' / ');
      await repo.rejectOrder(o.id, reason);
      orderNotice.value = '주문을 처리하지 못했습니다.\n#${o.no} · $reason';
      return;
    }
    double r4(double v) => (v * 10000).round() / 10000;
    final now = DateTime.now();
    final deduct = {for (final e in need.entries) e.key: r4(e.value)};
    final hist = [
      for (final e in deduct.entries)
        HistoryEntry(
          itemId: e.key,
          delta: -e.value,
          after: r4(itemById(e.key)!.qty - e.value),
          reason: 'POS 주문 #${o.no} (${o.channel}) · $title',
          time: now,
          kind: '판매',
        ),
    ];
    final lineText = [
      for (final e in deduct.entries) '${itemById(e.key)!.name} −${fmt(e.value)}${itemById(e.key)!.unit}',
    ];
    final done = await repo.completeOrder(o.id, deduct: deduct, history: hist, lines: lineText);
    if (!done || _repo != repo) return; // 다른 기기가 먼저 처리했거나 계정이 바뀜
    final wasLow = {for (final k in deduct.keys) k: itemById(k)?.isLow ?? true}; // 차감 전 부족 여부
    for (final e in deduct.entries) {
      final it = itemById(e.key);
      if (it != null) it.qty = r4(it.qty - e.value);
    }
    for (final h in hist) {
      history.insert(0, h);
    }
    if (history.length > 600) history.removeRange(600, history.length);
    // 이번 판매로 안전재고 아래로 '새로' 떨어진 품목만 알림 (이미 부족했던 품목은 반복 알림 안 함)
    final newlyLow = [
      for (final k in deduct.keys)
        if (wasLow[k] == false && (itemById(k)?.isLow ?? false)) itemById(k)!,
    ];
    final lowText = newlyLow.map((x) => x.name).join(', ');
    orderNotice.value = '주문이 완료되었습니다.\n#${o.no} · ${o.channel} · $title'
        '${newlyLow.isEmpty ? '' : '\n재고 부족: $lowText → 홈에서 발주하세요'}';
    _alertLowStock(newlyLow);
    notifyListeners();
  }

  /// 바뀐 내용을 Firestore에 저장 (인터넷이 끊겨도 폰에 쌓아 두었다가 연결되면 올라감)
  void _save(Future<void> Function(StoreRepository r) write) {
    final repo = _repo;
    if (repo == null) return;
    write(repo).catchError((Object e) => debugPrint('매장 데이터 저장 실패: $e'));
  }

  // ---------------- 입고 사진 ----------------
  /// 사진 칸(invoice = 명세표, line_N = 명세표 N번째 품목 실물) → 저장된 파일 경로
  Map<String, String> photos = {};

  /// 입고 사진 모두 지우기 (데이터 초기화·시연 데이터 불러오기)
  void _clearPhotos() {
    photos = {};
    if (!kIsWeb) _photosCleared = PhotoStore.clearAll().catchError((_) {});
  }

  /// 마지막 사진 지우기가 끝나는 때 (시연 견본 사진은 지우기가 끝난 뒤 연결해야 함께 지워지지 않음)
  Future<void> _photosCleared = Future.value();

  /// 시연 명세서 보관함 견본 사진 (앱에 든 이미지, 거래처별 1장. 공개 저장소에 들어가므로 실제 전화번호 없음)
  static const demoArchiveHanbit = 'assets/samples/archive_hanbit.jpg', demoArchiveDaon = 'assets/samples/archive_daon.jpg';

  /// 시연 데이터의 지난 입고 기록에 명세서 보관함 견본 사진을 연결 (12/13). 파일 2장만 풀어 두므로 가볍고, 실패해도 사진만 없음
  Future<void> _linkDemoArchive(List<IntakeRecord> recs) async {
    try {
      await _photosCleared;
      final linked = await PhotoStore.linkAssets({
        for (final r in recs) archiveSlot(r): r.supplier == '다온축산' ? demoArchiveDaon : demoArchiveHanbit,
      });
      if (linked.isEmpty) return;
      photos = {...photos, ...linked};
      notifyListeners();
    } catch (e) {
      debugPrint('시연 명세서 사진 연결 실패: $e');
    }
  }

  /// 지금 진행 중인 입고가 있는지 (명세표를 찍었거나 인식했거나 직접 입력 중, 아직 승인 전)
  bool get intakeInProgress => !receiptApproved && (photos['invoice'] != null || invoiceOcr != null || manualIntake);

  /// 홈 '검수 대기': 보관해 둔 명세표 + 지금 진행 중인 입고
  int get pendingIntakeCount => pendingIntakes.length + (intakeInProgress ? 1 : 0);

  Future<void> _savePending() => PhotoStore.savePending([for (final p in pendingIntakes) p.toJson()]);

  /// 이번 입고 작업 상태를 처음으로 (사진은 그대로)
  void _clearIntakeWork() {
    receipt = Receipt();
    receiptApproved = false;
    invoiceOcr = null;
    invoiceByAi = false;
    ocrMissing = [];
    ocrFilledByApp = [];
    ocrFailed = false;
    recipientConfirmed = false;
    supplierAutoAdded = false;
    intakeAddedSupplierId = null;
    intakeAddedItemIds = [];
    manualIntake = false;
    fromExpected = false;
    extraCharges = [];
    intakeStartedAt = null;
    lastIntakeSeconds = null;
    intakeStep = 0;
  }

  /// 지난 입고의 실물·AI·영수증 사진 지우기 ([withInvoice]면 명세표 사진도)
  void _removeWorkPhotos({bool withInvoice = false}) {
    final keys = [
      for (final k in photos.keys)
        if ((withInvoice && k == 'invoice') || k.startsWith('line_') || k == 'ai' || k == 'receipt') k,
    ];
    if (keys.isEmpty) return;
    photos = {...photos}..removeWhere((k, _) => keys.contains(k));
    if (!kIsWeb) {
      for (final k in keys) {
        PhotoStore.remove(k).catchError((_) {});
      }
    }
  }

  /// [새 입고 시작]: 승인을 마친 뒤 다음 명세표로
  void startNewIntake() {
    _clearIntakeWork();
    _removeWorkPhotos(withInvoice: true);
    tab = tabIntake;
    notifyListeners();
  }

  /// [나중에 검수]: 지금 명세표 사진을 검수 대기로 보관하고 입고 화면을 비움
  Future<String> holdIntake() async {
    if (kIsWeb) return '이 기기에서는 검수 대기를 쓸 수 없어요.';
    if (photos['invoice'] == null) return '먼저 입고명세표를 촬영해 주세요.';
    if (receiptApproved) return '이미 승인한 명세표예요.';
    final id = 'p${DateTime.now().millisecondsSinceEpoch}';
    final slot = 'pending_$id';
    try {
      final path = await PhotoStore.moveSlot('invoice', slot);
      if (path == null) return '명세표 사진을 찾지 못했어요.';
      final memo = receipt.supplier.isNotEmpty ? receipt.supplier : (invoiceOcr?.supplier ?? '');
      pendingIntakes.insert(0, PendingIntake(id: id, slot: slot, savedAt: DateTime.now(), memo: memo));
      await _savePending();
      photos = {...photos}..remove('invoice');
      photos[slot] = path;
    } catch (e) {
      return '검수 대기에 보관하지 못했어요. ($e)';
    }
    _clearIntakeWork();
    _removeWorkPhotos();
    notifyListeners();
    return '검수 대기에 보관했어요. 입고 화면의 [이어서 검수]로 언제든 다시 할 수 있어요.';
  }

  /// [이어서 검수]: 보관한 명세표를 꺼내 바로 분석 (지금 진행 중인 입고는 버림)
  Future<String?> resumeIntake(String id) async {
    if (ocrBusy) return null;
    final p = pendingIntakes.where((x) => x.id == id).firstOrNull;
    if (p == null) return '검수 대기 항목을 찾지 못했어요.';
    _clearIntakeWork();
    _removeWorkPhotos(); // 지금 명세표 사진은 아래 moveSlot이 새 사진으로 바꾸면서 지움
    String? path;
    try {
      path = await PhotoStore.moveSlot(p.slot, 'invoice');
    } catch (_) {}
    pendingIntakes.removeWhere((x) => x.id == id);
    await _savePending();
    photos = {...photos}..remove(p.slot);
    tab = tabIntake;
    if (path == null) {
      notifyListeners();
      return '사진 파일이 없어 검수 대기에서 지웠어요.';
    }
    photos['invoice'] = path;
    notifyListeners();
    return analyzeInvoice();
  }

  /// 검수 대기 항목 지우기
  Future<void> deletePending(String id) async {
    final p = pendingIntakes.where((x) => x.id == id).firstOrNull;
    if (p == null) return;
    pendingIntakes.removeWhere((x) => x.id == id);
    photos = {...photos}..remove(p.slot);
    notifyListeners();
    try {
      await PhotoStore.remove(p.slot);
      await _savePending();
    } catch (_) {}
  }

  // ---------------- 명세표 없이 입고 (영수증·직접 입력) ----------------
  /// 명세표가 없는 입고를 시작: 품목·수량을 직접 넣고 실물 확인 → 승인
  void startManualIntake() {
    _clearIntakeWork();
    _removeWorkPhotos();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    manualIntake = true;
    receipt.date = '${now.year}-${two(now.month)}-${two(now.day)}';
    receipt.id = 'R-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
    intakeStartedAt = now;
    intakeStep = 1;
    notifyListeners();
  }

  /// 직접 입고에 품목 한 줄 추가 (수량은 품목 기본단위). 성공하면 null
  String? addManualLine(String itemId, String qtyText, {bool free = false}) {
    final item = itemById(itemId);
    if (item == null) return '품목을 골라 주세요.';
    final n = int.tryParse(qtyText.trim().replaceAll(',', ''));
    if (n == null || n <= 0 || n > 100000) return '수량을 1 이상의 정수로 입력해 주세요.';
    if (receipt.lines.any((l) => l.itemId == itemId)) return '이미 추가한 품목이에요. 아래에서 수량을 고치세요.';
    receipt.lines.add(ReceiptLine(name: item.name, baseUnit: item.unit, itemId: item.id, expected: n, actual: n, free: free)..perPack = 1);
    notifyListeners();
    return null;
  }

  void removeLine(int i) {
    if (i < 0 || i >= receipt.lines.length) return;
    receipt.lines.removeAt(i);
    notifyListeners();
  }

  // ---------------- 발주 → 입고 예정 → 주문대로 입고 ----------------
  /// 발주(문자·전화)를 입고 예정으로 저장. 같은 거래처의 입고 예정 중 같은 품목이 든 것은 이번 발주로 바꿈
  /// 12/13: [kind] '긴급'·'정기', [planName] 정기 발주 이름, [confirmed] false면 '거래처 확인 전' (긴급 문자: 답장 받고 [확인됨])
  void addOrder(Supplier? sup, List<(Item, double)> lines, {String kind = '', String planName = '', bool confirmed = true}) {
    if (lines.isEmpty) return;
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final name = sup?.name ?? '직접 구매';
    final e = ExpectedDelivery(
      supplierId: sup?.id ?? '',
      supplier: name,
      invoiceNo: '발주-${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}',
      date: ymd(now),
      summary: lines.length == 1 ? lines.first.$1.name : '${lines.first.$1.name} 외 ${lines.length - 1}품목',
      lines: [for (final (x, q) in lines) ExpectedLine(x.id, q.round())],
      kind: kind,
      planName: planName,
      confirmed: confirmed,
      sentAt: '${two(now.hour)}:${two(now.minute)}',
    );
    // 같은 거래처 입고 예정 중 같은 품목이 든 것만 이번 발주로 바꿈 (12/12: 월 채소·금 육류처럼 품목이 다른 발주는 따로 쌓임)
    final key = normalizeStoreName(name);
    final ids = {for (final l in e.lines) l.itemId};
    expectedDeliveries = [
      for (final x in expectedDeliveries)
        if (!(((sup != null && x.supplierId == sup.id) || normalizeStoreName(x.supplier) == key) &&
            (x.lines.isEmpty || x.lines.any((l) => ids.contains(l.itemId)))))
          x,
      e,
    ];
    final list = expectedDeliveries;
    _save((r) => r.saveExpected(list));
    _rememberOrderQty(lines);
    // 발주했으니 이 거래처의 재고 부족·발주일 알림은 상단 알림창에서 지움 (12/13, 일부 품목만 발주해도 지움: 남은 부족은 홈 칩·카드가 보여 줌)
    if (sup != null) unawaited(NotifyService.clearSupplier(sup.id));
    notifyListeners();
  }

  /// 발주한 수량을 품목별로 기억 (최근 10번)
  void _rememberOrderQty(List<(Item, double)> lines) {
    for (final (x, q) in lines) {
      if (q <= 0) continue;
      final log = [...?orderQtyLog[x.id], q];
      orderQtyLog[x.id] = log.length > 10 ? log.sublist(log.length - 10) : log;
    }
    final map = {for (final e in orderQtyLog.entries) e.key: [...e.value]};
    _save((r) => r.saveOrderQtyLog(map));
  }

  /// 평소 발주 수량: 최근 10번 중 가장 많이 쓴 수량 (같으면 최근 것). 기록이 없으면 null
  double? usualOrderQty(Item x) {
    final log = orderQtyLog[x.id];
    if (log == null || log.isEmpty) return null;
    final count = <double, int>{};
    for (final q in log) {
      count[q] = (count[q] ?? 0) + 1;
    }
    double? best;
    var bestN = 0;
    for (final q in log.reversed) {
      if (count[q]! > bestN) {
        best = q;
        bestN = count[q]!;
      }
    }
    return best;
  }

  /// [주문대로 입고]: 발주한 품목·수량을 채워 받은 수량 확인 화면으로. 문제가 있으면 안내 문구
  String? startExpectedIntake(ExpectedDelivery e) {
    final lines = [
      for (final l in e.lines)
        if (itemById(l.itemId) != null && l.qty > 0) l,
    ];
    if (lines.isEmpty) return '이 입고 예정에는 품목 정보가 없어요. 명세표를 촬영해 주세요.';
    startManualIntake();
    _removeWorkPhotos(withInvoice: true);
    fromExpected = true;
    receipt.supplier = e.supplier;
    if (e.invoiceNo.isNotEmpty) receipt.id = e.invoiceNo;
    for (final l in lines) {
      final item = itemById(l.itemId)!;
      receipt.lines.add(ReceiptLine(name: item.name, baseUnit: item.unit, itemId: item.id, expected: l.qty, actual: l.qty)..perPack = 1);
    }
    tab = tabIntake;
    notifyListeners();
    return null;
  }

  /// 주문대로 입고: 명세표 사진에서 품목별 단가만 읽어 이번 입고 줄에 붙임 (재고 수량은 바꾸지 않음).
  /// 발주 문자에는 금액이 없으므로 매입 가격은 명세표에서만 얻는다.
  Future<String> readInvoicePrices() async {
    final path = photos['invoice'];
    if (path == null) return '명세표 사진을 먼저 찍어 주세요.';
    if (priceBusy) return '명세표를 읽는 중이에요.';
    priceBusy = true;
    notifyListeners();
    try {
      final r = await readInvoice(path, [for (final x in items) x.name]);
      var matched = 0;
      final extra = <String>[];
      for (final l in receipt.lines) {
        l.baseCost = null;
        l.priceNote = '';
      }
      for (final o in r.items) {
        final price = o.price;
        final line = receipt.lines
            .where((l) => l.itemId != null && itemById(l.itemId!) != null && invoiceNameMatches(o.name, itemById(l.itemId!)!.name))
            .firstOrNull;
        if (line == null) {
          if (!o.isFree && ((price ?? 0) > 0 || (o.amount ?? 0) > 0)) extra.add('${o.name}${o.amount == null ? '' : ' ${fmt(o.amount!)}원'}');
          continue;
        }
        if (o.isFree || price == null || price <= 0) continue;
        final item = itemById(line.itemId!)!;
        final b = baseUnitOf(o.unit, o.spec.isNotEmpty ? o.spec : specFromName(o.name));
        final per = toStockUnit(item, b.perPack, b.unit) ?? (item.unit == b.unit ? b.perPack : null);
        if (per == null || per <= 0) continue;
        line.baseCost = price / per;
        line.priceNote = '${fmt(price)}원/${o.unit.isEmpty ? b.unit : o.unit}';
        matched++;
      }
      extraCharges = extra;
      if (matched == 0) return '명세표에서 단가를 찾지 못했어요. 밝은 곳에서 다시 찍어 주세요.';
      final n = priceChanges.length;
      return '단가 $matched개를 읽었어요.${n == 0 ? ' 지난번과 같아요.' : ' 단가가 바뀐 품목 $n개'}${extra.isEmpty ? '' : ' · 주문에 없는 청구 ${extra.length}개'}';
    } catch (e) {
      debugPrint('단가 읽기 오류: $e');
      return '명세표를 읽지 못했어요. 다시 찍어 주세요.';
    } finally {
      priceBusy = false;
      notifyListeners();
    }
  }

  // ---------------- 매입 단가 (시세 파악) ----------------
  /// 이번 입고 줄의 매입 단가 (품목 기본단위 1당 원). 덤이거나 단가를 모르면 null
  double? lineCost(ReceiptLine l) {
    if (l.free) return null;
    if (l.baseCost != null && l.baseCost! > 0) return l.baseCost;
    final p = l.unitPrice;
    final per = l.stockMode ? l.packStock : l.perPack; // 재고 단위로 바꾼 줄은 명세서 1단위 = 재고 몇을 따로 둠
    if (p == null || p <= 0 || per == null || per <= 0) return null;
    return p / per;
  }

  /// 사람이 읽는 단가: g → 원/kg, ml → 원/L, 그 밖 → 원/개
  String costText(Item item, double cost) => switch (item.unit) {
        'g' => '${fmt((cost * 1000).roundToDouble())}원/kg',
        'ml' => '${fmt((cost * 1000).roundToDouble())}원/L',
        _ => '${fmt(cost.roundToDouble())}원/${item.unit}',
      };

  /// 이번 입고에서 매입 단가가 1% 이상 바뀐 품목: (줄, 품목, 이전 단가, 이번 단가)
  List<(ReceiptLine, Item, double, double)> get priceChanges {
    final out = <(ReceiptLine, Item, double, double)>[];
    for (final l in receipt.activeLines) {
      final item = l.itemId == null ? null : itemById(l.itemId!);
      final now = lineCost(l);
      final old = item?.unitCost;
      if (item == null || now == null || old == null || old <= 0) continue;
      if ((now - old).abs() / old >= 0.01) out.add((l, item, old, now));
    }
    return out;
  }

  String priceChangeText((ReceiptLine, Item, double, double) c) {
    final (_, item, old, now) = c;
    final pct = ((now - old) / old * 100).round();
    return '${item.name} ${costText(item, old)} → ${costText(item, now)} (${pct > 0 ? '+' : ''}$pct%)';
  }

  // ---------------- 메뉴 원가 (레시피 × 매입 단가) ----------------
  /// 최근 30일 안에 매입 단가가 1% 이상 바뀐 품목이면 (이전 단가, 지금 단가), 아니면 null
  (double, double)? costChangeOf(Item x) {
    final old = x.prevCost;
    final now = x.unitCost;
    if (old == null || old <= 0 || now == null || now <= 0) return null;
    if ((now - old).abs() / old < 0.01) return null;
    final day = DateTime.tryParse(x.costChangedAt);
    if (day == null || DateTime.now().difference(day).inDays > 30) return null;
    return (old, now);
  }

  /// 최근 단가가 바뀐 품목 (최근에 바뀐 것부터)
  List<Item> get costChangedItems =>
      items.where((x) => costChangeOf(x) != null).toList()..sort((a, b) => b.costChangedAt.compareTo(a.costChangedAt));

  /// 메뉴 1개 재료비(원). [before]가 true면 최근 단가 변동이 있기 전 단가로 계산.
  /// 매입 단가를 모르는 재료는 0원으로 치므로 [menuCostMissing]을 같이 보여 줄 것
  double menuCost(SaleMenu m, {bool before = false}) {
    var sum = 0.0;
    for (final r in m.recipe) {
      final item = itemById(r.itemId);
      if (item == null) continue;
      final q = toStockUnit(item, r.qty, r.unit);
      if (q == null) continue;
      final change = before ? costChangeOf(item) : null;
      sum += q * (change?.$1 ?? item.unitCost ?? 0);
    }
    return sum;
  }

  /// 매입 단가를 몰라 원가 계산에서 빠진 재료 이름
  List<String> menuCostMissing(SaleMenu m) => [
        for (final r in m.recipe)
          if ((itemById(r.itemId)?.unitCost ?? 0) <= 0) itemById(r.itemId)?.name ?? r.itemId,
      ];

  /// 마진율(%) = (판매가 - 재료비) ÷ 판매가. 판매가가 없으면 null (재료비만 본 값, 인건비·임대료 제외)
  double? marginPct(SaleMenu m, double cost) {
    final p = m.price;
    if (p == null || p <= 0) return null;
    return (p - cost) / p * 100;
  }

  /// 이 품목들을 재료로 쓰는 메뉴
  List<SaleMenu> menusUsing(Iterable<String> itemIds) {
    final ids = itemIds.toSet();
    return menus.where((m) => m.recipe.any((r) => ids.contains(r.itemId))).toList();
  }

  /// 최근 단가 변동으로 원가가 바뀐 메뉴
  List<SaleMenu> get costAffectedMenus => menusUsing(costChangedItems.map((x) => x.id));

  /// 단가 변동으로 한 달에 더(덜) 드는 재료비(원): 단가 차이 × 최근 7일 하루 평균 사용량 × 30. 사용 기록이 없으면 null
  double? monthlyCostImpact(Item x) {
    final c = costChangeOf(x);
    final use = dailyUse(x.id);
    if (c == null || use == null) return null;
    return (c.$2 - c.$1) * use * 30;
  }

  /// 이번 입고 승인으로 단가가 바뀐 품목 (승인 완료 화면 안내용)
  List<Item> get intakeCostChanged {
    final today = ymd(DateTime.now());
    final ids = {for (final l in receipt.activeLines) if (l.itemId != null) l.itemId!};
    return costChangedItems.where((x) => ids.contains(x.id) && x.costChangedAt == today).toList();
  }

  // ---------------- 공공 도매 시세 (정보 제공만, 판단은 사장님) ----------------
  /// 최근 조사된 도매·소매 시세 (한국농수산식품유통공사, 공공데이터포털)
  List<MarketPrice> marketRows = [];

  /// 시세를 마지막으로 받은 시각 (폰에 저장해 둔 값을 쓰면 그 값을 받은 시각)
  DateTime? marketFetchedAt;
  bool marketLoading = false;

  /// 서버에서 못 받아 저장해 둔 값을 보여 주는 중
  bool marketFromCache = false;

  /// 마지막 시도 실패 사유 (성공이면 null)
  String? marketError;

  /// 마지막으로 시세를 불러오려 한 시각 (화면이 열릴 때마다 다시 부르지 않도록)
  DateTime? _marketTriedAt;

  /// 일별 시세 흐름 (가락시장 정산 시세, 시세 품목 이름 → 며칠 치)
  Map<String, PriceTrend> priceTrends = {};

  /// 일별 시세 마지막 실패 사유 (성공이면 null)
  String? trendError;

  /// 마지막으로 시세 흐름을 받을 때의 품목 이름들 (아직 안 받았으면 null)
  String? _trendNames;

  /// 지금 품목 이름들 (시세 흐름은 품목 이름으로 찾아 받음)
  String get _itemNamesSig => ([for (final x in items) x.name]..sort()).join('|');

  /// 시세를 다시 받을지: 직접 누름 · 처음 · 3시간 지남 · 시세 흐름을 받은 뒤 품목 이름이 바뀜.
  /// 12/13: 빈 매장으로 켜서 시세를 받은 뒤 첫 입고로 품목을 등록하면, 3시간 동안 그 품목 시세를 안 받아서 발주 화면 ▲▼%가 안 보였음
  @visibleForTesting
  static bool needMarketLoad({required bool force, DateTime? triedAt, String? trendNames, required String itemNames, required DateTime now}) =>
      force || triedAt == null || now.difference(triedAt) >= const Duration(hours: 3) || (trendNames != null && trendNames != itemNames);

  /// 시세 불러오기. 3시간 안에 받아 둔 값이 있으면 다시 받지 않음 ([force]면 바로 다시, 품목이 새로 생겼으면 다시)
  Future<void> loadMarket({bool force = false}) async {
    if (marketLoading) return;
    if (!needMarketLoad(force: force, triedAt: _marketTriedAt, trendNames: _trendNames, itemNames: _itemNamesSig, now: DateTime.now())) return;
    _marketTriedAt = DateTime.now();
    marketLoading = true;
    notifyListeners();
    final trends = _loadTrends();
    try {
      final r = await MarketPriceService.load();
      // 실패했는데 저장된 값도 없으면, 화면에 있던 값은 그대로 둠
      if (r.rows.isNotEmpty) {
        marketRows = r.rows;
        marketFetchedAt = r.fetchedAt;
        marketFromCache = r.fromCache;
      }
      marketError = r.error;
    } catch (e) {
      marketError = '시세 확인 실패';
      debugPrint('시세 불러오기 오류: $e');
    } finally {
      await trends;
      marketLoading = false;
      notifyListeners();
    }
  }

  /// 일별 시세 흐름 불러오기 (실패해도 앱은 그대로, 받아 둔 값이 있으면 그 값)
  Future<void> _loadTrends() async {
    _trendNames = _itemNamesSig;
    try {
      final r = await DailyPriceService.load([for (final x in items) (x.name, x.category)]);
      if (r.trends.isNotEmpty) priceTrends = r.trends;
      trendError = r.error;
    } catch (e) {
      trendError = '시세 흐름 확인 실패';
      debugPrint('시세 흐름 불러오기 오류: $e');
    }
  }

  /// 테스트·시연용: 시세 흐름을 직접 넣음 (서버 호출 없음)
  void setPriceTrends(Map<String, PriceTrend> trends) {
    priceTrends = trends;
    trendError = null;
    notifyListeners();
  }

  /// 이 품목의 시세 흐름 (없으면 null).
  /// 가장 최근 거래일에도 값이 있고 4일 이상 이어진 이름을 먼저 찾는다
  /// (12/11 실제 값: '완숙토마토' 소분류는 하루 4톤뿐이고 빠지는 날이 있어 '3일 +38%'처럼 튐 → '토마토' 전체 150톤으로).
  PriceTrend? trendOf(Item x) {
    if (priceTrends.isEmpty) return null;
    final latest = priceTrends.values.map((t) => t.lastDate).reduce((a, b) => a.isAfter(b) ? a : b);
    final steady = [
      for (final e in priceTrends.entries)
        if (e.value.days.length >= 4 && !e.value.lastDate.isBefore(latest)) e.key,
    ];
    final any = [for (final e in priceTrends.entries) if (e.value.days.length >= 2) e.key];
    final hit = matchPriceName(x.name, x.category, steady) ?? matchPriceName(x.name, x.category, any);
    return hit == null ? null : priceTrends[hit];
  }

  /// 시세 흐름이 있는 우리 매장 품목 (3일 연속 오름·내림 먼저)
  List<(Item, PriceTrend)> get trendItems {
    final list = [
      for (final x in items)
        if (trendOf(x) case final t?) (x, t),
    ];
    return [...list.where((e) => e.$2.streak != 0), ...list.where((e) => e.$2.streak == 0)];
  }

  /// 테스트·시연용: 받아 둔 시세를 직접 넣음 (서버 호출 없음)
  void setMarketRows(List<MarketPrice> rows, {DateTime? fetchedAt}) {
    marketRows = rows;
    marketFetchedAt = fetchedAt ?? DateTime.now();
    _marketTriedAt = DateTime.now();
    marketFromCache = false;
    marketError = null;
    notifyListeners();
  }

  /// 이 품목의 도매 시세 (농산물 등 공공 시세가 있는 품목만, 없으면 null)
  MarketPrice? marketOf(Item x) => matchMarket(x.name, x.category, marketRows);

  /// 시세가 있는 우리 매장 품목
  List<(Item, MarketPrice)> get marketItems => [
        for (final x in items)
          if (marketOf(x) case final m?) (x, m),
      ];

  void setManualSupplier(String name) {
    receipt.supplier = name;
    notifyListeners();
  }

  Future<void> _loadPhotos() async {
    if (kIsWeb) return;
    try {
      photos = await PhotoStore.loadAll();
      notifyListeners();
    } catch (_) {
      // 불러오기 실패 시 사진 없이 시작
    }
  }

  /// 카메라가 찍은 임시 파일을 [slot] 칸에 저장. 돌려주는 문자열은 토스트로 보여 준다.
  Future<String?> savePhoto(String slot, String sourcePath) async {
    try {
      final path = await PhotoStore.save(slot, sourcePath);
      photos = {...photos, slot: path};
      if (slot == 'invoice') {
        // 새 명세표 사진: 이전 인식 결과는 버림
        invoiceOcr = null;
        ocrFailed = false;
        ocrMissing = [];
      }
      notifyListeners();
      return '사진을 저장했어요.';
    } catch (e) {
      return '사진을 저장하지 못했어요. ($e)';
    }
  }

  // ---------------- 화면 상태 ----------------
  int intakeStep = 0;
  String? selectedItemId;
  String stockFilter = 'all'; // all, 냉장, 냉동, 상온, 기타, low(부족), need(정보 입력 필요)
  String stockSort = 'name'; // name, qty
  bool qtyDesc = true;
  String stockSearch = '';

  // ---------------- 공통 ----------------
  List<Item> get lowItems => items.where((x) => x.isLow).toList();

  Item? itemById(String id) {
    for (final x in items) {
      if (x.id == id) return x;
    }
    return null;
  }

  void setTab(int i) {
    // 하단 메뉴로 재고 탭에 오면 항상 전체 품목 (부족 품목 보기는 홈 '전체 보기'로만)
    if (i == tabStock) stockFilter = 'all';
    tab = i;
    selectedItemId = null;
    notifyListeners();
  }

  /// 뒤로가기: 처리했으면 true, 앱을 닫아도 되면 false
  bool handleBack() {
    if (tab == tabStock && selectedItemId != null) {
      selectedItemId = null;
    } else if (tab == tabStock && stockFilter == 'low') {
      // 부족 품목은 홈 '재고 부족 알림'에서 들어오므로 뒤로가기 → 홈
      stockFilter = 'all';
      tab = tabHome;
    } else if (tab == tabStock && stockFilter == 'need') {
      stockFilter = 'all';
    } else if (tab == tabIntake && intakeStep > 0 && intakeStep < 4) {
      intakeStep--;
    } else if (tab != tabHome) {
      tab = tabHome;
    } else {
      return false;
    }
    notifyListeners();
    return true;
  }

  // ---------------- 자주 쓰는 메뉴 ----------------
  void toggleFavorite(String id) {
    if (favorites.contains(id)) {
      favorites.remove(id);
    } else {
      favorites.add(id);
    }
    _save((r) => r.saveFavorites(favorites));
    notifyListeners();
  }

  /// 날짜 → "2026-11-22"
  static String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// 품목의 최근 입고 실제 처리일 (앱에서 [입고 승인]을 누른 날). 기록이 없으면 null
  String? lastProcessed(String itemId) {
    for (final h in history) {
      if (h.itemId == itemId && h.delta > 0 && (h.kind == '입고' || HistoryEntry.kindOf(h.reason) == '입고')) return ymd(h.time);
    }
    return null;
  }

  /// 재고 탭을 부족 품목만 보이게 열기
  void openLowStock() {
    tab = tabStock;
    selectedItemId = null;
    stockFilter = 'low';
    notifyListeners();
  }

  /// 재고 변동 기록: 화면용 목록에 넣고 Firestore 재고이력에도 저장 (앱을 껐다 켜도 남음)
  void log(String id, double delta, String reason, {String? kind}) {
    final item = itemById(id);
    if (item == null) return;
    final h = HistoryEntry(itemId: id, delta: delta, after: item.qty, reason: reason, time: DateTime.now(), kind: kind ?? HistoryEntry.kindOf(reason));
    history.insert(0, h);
    if (history.length > 600) history.removeRange(600, history.length);
    _queueHistory(h);
  }

  /// 12/13: 한 번에 생긴 재고이력(입고 승인 한 번에 품목마다 2~3건 등)을 모았다가 Firestore 문서 하나로 저장 (쓰기 횟수 절약)
  final List<HistoryEntry> _historyOut = [];

  void _queueHistory(HistoryEntry h) {
    _historyOut.add(h);
    if (_historyOut.length > 1) return; // 이미 저장 예약됨 (지금 하던 일이 끝나면 한꺼번에)
    scheduleMicrotask(() {
      final list = [..._historyOut];
      _historyOut.clear();
      _save((r) => r.addHistoryAll(list));
    });
  }

  // ---------------- 추가 소모 · 폐기 (정산 후 수동 입력) ----------------
  static const usageReasons = {
    'waste': ['유통기한 경과', '변질·상함', '파손', '기타'],
    'extra': ['조리 실수', '재조리', '시식·직원식', '기타'],
  };

  /// 추가 소모·폐기 기록. [kind]: 'waste'(폐기) / 'extra'(추가 소모). 성공하면 null, 문제 있으면 이유
  String? recordUsage({required String itemId, required String kind, required String qtyText, required String reason, String memo = ''}) {
    final item = itemById(itemId);
    if (item == null) return '품목을 선택해 주세요.';
    final n = double.tryParse(qtyText.trim().replaceAll(',', ''));
    if (n == null || n <= 0) return '수량을 0보다 크게 입력해 주세요.';
    if (n > item.qty + 1e-9) return '현재 재고(${fmt(item.qty)}${item.unit})보다 많이 뺄 수 없어요.';
    if (reason.trim().isEmpty) return '사유를 골라 주세요.';
    item.qty = ((item.qty - n) * 10000).round() / 10000;
    final label = kind == 'waste' ? '폐기' : '추가 소모';
    final why = [reason.trim(), if (memo.trim().isNotEmpty) memo.trim()].join(' · ');
    log(item.id, -n, '$label · $why', kind: kind == 'waste' ? '폐기' : '추가소모');
    _save((r) => r.upsertItems([item]));
    notifyListeners();
    return null;
  }

  /// 오늘 입력한 추가 소모·폐기 기록
  List<HistoryEntry> get todayUsage {
    final now = DateTime.now();
    return history
        .where((h) => (h.kind == '폐기' || h.kind == '추가소모') && h.time.year == now.year && h.time.month == now.month && h.time.day == now.day)
        .toList();
  }

  // ---------------- 소진 예상 ----------------
  /// 최근 7일 하루 평균 사용량 (판매·폐기·추가 소모 기준). 기록이 없으면 null
  double? dailyUse(String itemId) {
    final since = DateTime.now().subtract(const Duration(days: 7));
    final uses = history.where((h) =>
        h.itemId == itemId && h.delta < 0 && h.time.isAfter(since) && (h.kind == '판매' || h.kind == '폐기' || h.kind == '추가소모'));
    if (uses.isEmpty) return null;
    final total = uses.fold<double>(0, (a, h) => a - h.delta);
    final first = uses.map((h) => h.time).reduce((a, b) => a.isBefore(b) ? a : b);
    final days = DateTime.now().difference(first).inHours / 24;
    return total / (days < 1 ? 1 : days); // 하루 안에 쓴 양은 하루치로 봄
  }

  /// 지금 재고로 며칠 버티는지 (사용 기록이 없으면 null)
  double? daysLeft(String itemId) {
    final item = itemById(itemId);
    final use = dailyUse(itemId);
    if (item == null || use == null || use <= 0) return null;
    return item.qty / use;
  }

  /// 소진 예상 문구: "약 3일 후 (11/24)"
  String? depletionText(String itemId) {
    final d = daysLeft(itemId);
    if (d == null) return null;
    if (d < 1) return '오늘 안에 소진 예상';
    final date = DateTime.now().add(Duration(hours: (d * 24).round()));
    return '약 ${d.floor()}일 후 (${date.month}/${date.day}) 소진 예상';
  }

  /// 소진이 빠른 순서 (사용 기록이 있는 품목만)
  List<(Item, double)> get depletionRanking {
    final list = [
      for (final x in items)
        if (daysLeft(x.id) != null) (x, daysLeft(x.id)!),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return list;
  }

  // ---------------- 재입고 요청 (문자 초안) ----------------
  /// 품목의 거래처: 품목에 저장된 거래처ID → 최근 입고 기록의 거래처 순으로 찾음
  Supplier? supplierOfItem(String itemId) {
    final sid = itemById(itemId)?.supplierId ?? '';
    if (sid.isNotEmpty) {
      for (final x in suppliers) {
        if (x.id == sid) return x;
      }
    }
    for (final h in history) {
      if (h.itemId == itemId && h.kind == '입고') {
        for (final x in suppliers) {
          if (h.reason.contains(x.name)) return x;
        }
      }
    }
    return null;
  }

  // ---------------- 정기 발주 요일 · 재고 부족 알림 ----------------
  static const weekdayNames = ['월', '화', '수', '목', '금', '토', '일'];

  /// 아직 안 들어온 입고 예정 수량 (품목 단위)
  double incomingQty(String itemId) {
    var sum = 0.0;
    for (final e in expectedDeliveries) {
      for (final l in e.lines) {
        if (l.itemId == itemId) sum += l.qty;
      }
    }
    return sum;
  }

  /// 정기 발주 묶음의 품목 (이 거래처에서 입고받은 품목 중 묶음에 든 것. 예전 데이터 표시가 남아 있으면 거래처 품목 모두)
  List<Item> planItems(Supplier sup, OrderPlan plan) => [
        for (final x in items)
          if (x.supplierId == sup.id && (plan.allItems || plan.itemIds.contains(x.id))) x,
      ];

  /// 정기 발주 수량 칸 [−]/[+] 한 번에 움직이는 양: 품목 설명의 포장 단위 ("1kg 팩" → 1,000g, "특란 30구 판" → 30개).
  /// 모르면 g·ml은 100, 개는 1 (12/12)
  static double orderStep(Item x) {
    final b = OcrItem(name: '', qty: null, spec: x.description, unit: '').baseUnit;
    if (b.unit == x.unit && b.perPack > 1) return b.perPack;
    return x.unit == 'g' || x.unit == 'ml' ? 100 : 1;
  }

  /// 정기 발주 수량 칸 처음 값: 평소 발주량 → 없으면 안전재고 2배까지 채우는 양 → 그것도 0이면 포장 1개
  double planDefaultQty(Item x) {
    final usual = usualOrderQty(x);
    if (usual != null && usual > 0) return usual;
    final need = restockQty(x);
    return need > 0 ? need : orderStep(x);
  }

  /// 수량 짧게: 3000g → "3kg", 1500ml → "1.5L", 30개 → "30개"
  static String orderQtyText(double q, String unit) => switch (unit) {
        'g' when q >= 1000 => '${fmt(q / 1000)}kg',
        'ml' when q >= 1000 => '${fmt(q / 1000)}L',
        _ => '${fmt(q)}$unit',
      };

  /// 정기 발주 카드 품목 글자: "돼지등심 3kg · 베이컨 1kg · 달걀 30개 외" (수량을 안 정한 품목은 이름만)
  static String planItemsText(OrderPlan plan, List<Item> list) =>
      itemNamesText([for (final x in list) plan.qty[x.id] == null ? x.name : '${x.name} ${orderQtyText(plan.qty[x.id]!, x.unit)}']);

  /// 정기 발주 목록: 그 거래처(또는 묶음) 품목 중 안전재고 아래인 것 (오고 있는 입고 예정분을 더해도 모자란 것만 → 이중 발주 방지)
  List<Item> regularOrderItems(Supplier sup, [OrderPlan? plan]) => [
        for (final x in plan == null ? items.where((x) => x.supplierId == sup.id) : planItems(sup, plan))
          if (x.qty + incomingQty(x.id) < x.safe) x,
      ];

  /// 다음 정기 발주일 (오늘 포함). 요일을 안 정했으면 null.
  /// [itemIds]를 넘기면 그 품목이 든 정기 발주 묶음의 요일만 봄 (베이컨 → 금요일 육류)
  DateTime? nextOrderDate(Supplier sup, [DateTime? from, Iterable<String>? itemIds]) {
    final ids = itemIds?.toSet();
    final days = <int>{
      for (final p in sup.orderPlans)
        if (ids == null || p.allItems || p.itemIds.any(ids.contains)) ...p.days,
    };
    if (days.isEmpty) return null;
    final d0 = from ?? DateTime.now();
    for (var i = 0; i < 7; i++) {
      final d = DateTime(d0.year, d0.month, d0.day + i);
      if (days.contains(d.weekday)) return d;
    }
    return null;
  }

  /// 정기 발주 묶음 이름 (빈 칸이면 '정기 발주')
  static String orderPlanName(OrderPlan p) => p.name.trim().isNotEmpty ? p.name.trim() : '정기 발주';

  /// 요일 글자: [1, 4] → "월·목"
  static String orderDaysText(List<int> days) =>
      ({...days.where((d) => d >= 1 && d <= 7)}.toList()..sort()).map((d) => weekdayNames[d - 1]).join('·');

  /// 거래처 관리 목록 한 줄: 이름 없는 묶음 하나면 "매주 월·목 오전 9:00", 아니면 "월 오전 9:00 채소 · 금 오전 10:00 육류"
  static String orderPlansText(Supplier sup) {
    final plans = [
      for (final p in sup.orderPlans)
        if (p.days.isNotEmpty) p,
    ];
    if (plans.isEmpty) return '';
    if (plans.length == 1 && plans.single.name.trim().isEmpty) {
      return orderScheduleText(plans.single.days, plans.single.minute);
    }
    return plans.map((p) => '${orderDaysText(p.days)} ${orderTimeText(p.minute)} ${orderPlanName(p)}').join(' · ');
  }

  /// 발주 시간 글자: 540 → "오전 9:00", 750 → "오후 12:30", 0 → "오전 12:00"
  static String orderTimeText(int minute) {
    final h = minute ~/ 60, m = minute % 60;
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '${h < 12 ? '오전' : '오후'} $h12:${m.toString().padLeft(2, '0')}';
  }

  /// 발주 일정 한 줄: "매주 월·목 오전 9:00" (요일을 안 정했으면 빈 글자)
  static String orderScheduleText(List<int> days, int minute) {
    const names = ['월', '화', '수', '목', '금', '토', '일'];
    final ds = ({...days.where((d) => d >= 1 && d <= 7)}.toList()..sort());
    if (ds.isEmpty) return '';
    return '매주 ${ds.map((d) => names[d - 1]).join('·')} ${orderTimeText(minute)}';
  }

  /// 품목 이름 3개까지, 더 있으면 뒤에 '외' ("빵가루 · 양파 · 스파게티면 외")
  static String itemNamesText(List<String> names) => names.length <= 3 ? names.join(' · ') : '${names.take(3).join(' · ')} 외';

  /// 정기 발주일 알림 예약용 (요일을 정한 묶음만, 거래처 × 묶음마다 하나). MainShell이 재고가 바뀔 때마다 NotifyService에 넘김.
  /// 이름 없는 묶음은 "금일 다온축산 발주일", 이름이 있으면 "금일 다온축산 육류 발주일"
  List<OrderDayPlan> get orderDayPlans {
    final out = <OrderDayPlan>[];
    for (final sup in suppliers) {
      for (final p in sup.orderPlans) {
        if (p.days.isEmpty) continue;
        final list = regularOrderItems(sup, p);
        out.add(
          OrderDayPlan(
            supplierId: sup.id,
            planId: p.id,
            planName: p.name.trim(),
            supplierName: sup.name,
            days: [...p.days],
            minute: p.minute,
            itemIds: [for (final x in list) x.id],
            itemText: itemNamesText([for (final x in list) x.name]),
          ),
        );
      }
    }
    return out;
  }

  /// 소진 예상 짧은 글자: "오늘" · "내일" · "모레" · "3일 뒤" (사용 기록이 없으면 null)
  String? depletionDayText(String itemId) {
    final d = daysLeft(itemId);
    if (d == null) return null;
    final n = d.floor();
    return switch (n) {
      0 => '오늘',
      1 => '내일',
      2 => '모레',
      _ => '$n일 뒤',
    };
  }

  /// 다음 정기 발주일보다 먼저 떨어질 것으로 보이는 품목과 그 품목의 다음 발주일 (소진이 빠른 순).
  /// 이미 발주해서 입고 예정이 있는 품목, 발주 요일이 없는 품목, 사용 기록이 없는 품목은 뺌
  List<(Item, DateTime)> runOutBeforeOrder(Supplier sup, Iterable<Item> list, [DateTime? now]) {
    final today = now ?? DateTime.now();
    final d0 = DateTime(today.year, today.month, today.day);
    final out = <(Item, DateTime)>[];
    for (final x in list) {
      if (incomingQty(x.id) > 0) continue;
      final next = nextOrderDate(sup, today, [x.id]);
      final left = daysLeft(x.id);
      if (next == null || left == null) continue;
      final daysTo = DateTime(next.year, next.month, next.day).difference(d0).inDays;
      if (left < daysTo) out.add((x, next));
    }
    out.sort((a, b) => daysLeft(a.$1.id)!.compareTo(daysLeft(b.$1.id)!));
    return out;
  }

  /// 홈 '발주일 전에 떨어져요' 카드: 안전재고 아래이면서 다음 발주일 전에 떨어질 품목, 거래처별
  List<(Supplier, List<(Item, DateTime)>)> get runOutWarnings {
    final out = <(Supplier, List<(Item, DateTime)>)>[];
    for (final sup in suppliers) {
      final list = runOutBeforeOrder(sup, lowItems.where((x) => x.supplierId == sup.id));
      if (list.isNotEmpty) out.add((sup, list));
    }
    return out;
  }

  /// 발주하기 [긴급 발주] 탭 품목 (12/12): 그 거래처 품목 중 안전재고 아래(입고 예정분을 더해도)인 것을 이유와 함께.
  /// kind: 'runout' = 다음 정기 발주일 전에 떨어짐 · 'outside' = 어느 정기 발주에도 없음 → 이 둘은 처음부터 체크
  ///       'wait' = 정기 발주 날 시켜도 됨 (next = 그 발주일) → 체크 안 함
  /// 순서: 떨어지는 날이 빠른 것 → 정기 발주에 없는 것 → 기다려도 되는 것
  List<({Item item, String kind, DateTime? next})> urgentOrderItems(Supplier sup, [DateTime? now]) {
    final today = now ?? DateTime.now();
    final low = [
      for (final x in items)
        if (x.supplierId == sup.id && x.qty + incomingQty(x.id) < x.safe) x,
    ];
    final runout = runOutBeforeOrder(sup, low, today);
    final early = {for (final (x, _) in runout) x.id};
    final inPlan = {
      for (final p in sup.orderPlans)
        if (p.days.isNotEmpty) ...(p.allItems ? low.map((x) => x.id) : p.itemIds),
    };
    return [
      for (final (x, d) in runout) (item: x, kind: 'runout', next: d),
      for (final x in low)
        if (!early.contains(x.id) && !inPlan.contains(x.id)) (item: x, kind: 'outside', next: null),
      for (final x in low)
        if (!early.contains(x.id) && inPlan.contains(x.id)) (item: x, kind: 'wait', next: nextOrderDate(sup, today, [x.id])),
    ];
  }

  /// 발주하기 [정기 발주] 탭 고르기 칩: 요일을 정한 묶음 전부, 다음 발주일이 빠른 순 (같으면 시간 순)
  List<(Supplier, OrderPlan, DateTime)> upcomingPlans([DateTime? now]) {
    final today = now ?? DateTime.now();
    final d0 = DateTime(today.year, today.month, today.day);
    final out = <(Supplier, OrderPlan, DateTime)>[];
    for (final sup in suppliers) {
      for (final p in sup.orderPlans) {
        for (var i = 0; i < 7 && p.days.isNotEmpty; i++) {
          final d = DateTime(d0.year, d0.month, d0.day + i);
          if (p.days.contains(d.weekday)) {
            out.add((sup, p, d));
            break;
          }
        }
      }
    }
    out.sort((a, b) {
      final c = a.$3.compareTo(b.$3);
      return c != 0 ? c : a.$2.minute.compareTo(b.$2.minute);
    });
    return out;
  }

  /// 오늘 들어올 입고 예정 (홈 '오늘 입고' 안내). 12/13: 거래처 확인 전 발주는 빼고
  List<ExpectedDelivery> get todayDeliveries {
    final today = ymd(DateTime.now());
    return [
      for (final e in expectedDeliveries)
        if (e.confirmed && e.date == today) e,
    ];
  }

  /// 12/13: 문자는 보냈지만 거래처 답을 아직 못 받은 발주 (홈 '거래처 확인 전')
  List<ExpectedDelivery> get unconfirmedDeliveries => [for (final e in expectedDeliveries) if (!e.confirmed) e];

  /// 12/13: 거래처 답장을 받고 [확인됨] → 고른 입고일로 입고 예정이 됨
  void confirmDelivery(ExpectedDelivery e, DateTime date) {
    final i = expectedDeliveries.indexOf(e);
    if (i < 0) return;
    expectedDeliveries = [...expectedDeliveries]..[i] = e.copyWith(confirmed: true, date: ymd(date));
    final list = expectedDeliveries;
    _save((r) => r.saveExpected(list));
    notifyListeners();
  }

  // ---------------- 12/13: 거래처 답장 문자 → 자동 [확인됨] ----------------
  String _replyWatchKey = '';

  /// 답을 기다리는 발주(확인 전)의 거래처 번호를 안드로이드에 알려 그 번호의 답장 문자만 받음. 바뀌었을 때만 다시 알림
  void syncReplyWatch() {
    final phones = <String>{
      for (final e in unconfirmedDeliveries) SmsService.normalizePhone(_supplierPhone(e)),
    }.where((p) => p.length >= 9).toList()
      ..sort();
    final key = phones.join(',');
    if (key == _replyWatchKey) return;
    _replyWatchKey = key;
    final names = <String, String>{
      for (final e in unconfirmedDeliveries)
        if (_supplierPhone(e).isNotEmpty) e.supplier: _supplierPhone(e),
    };
    unawaited(SmsService.watchReplies(phones, (phone, body) => unawaited(handleSupplierReply(phone, body)), names: names));
    // 채팅+(RCS) 답장은 '알림 접근'이 켜져 있어야 받음 → 꺼져 있으면 앱을 켠 동안 한 번만 안내
    if (phones.isNotEmpty && !_notifAccessTold) {
      unawaited(SmsService.hasNotificationAccess().then((ok) {
        if (ok || _notifAccessTold || !SmsService.canSendDirect || _replyWatchKey.isEmpty) return;
        _notifAccessTold = true;
        if (replyAccessHint) orderNotice.value = "채팅+로 온 거래처 답장도 자동으로 받으려면\n설정 > 알림 > 알림 접근에서 '픽고'를 켜 주세요.";
      }));
    }
  }

  bool _notifAccessTold = false;

  /// 알림 접근 안내를 띄울지 (테스트에서는 끔)
  @visibleForTesting
  static bool replyAccessHint = true;
  String _lastReplyKey = '';
  DateTime _lastReplyAt = DateTime(2000);

  String _supplierPhone(ExpectedDelivery e) {
    for (final s in suppliers) {
      if (s.id == e.supplierId) return s.phone;
    }
    return '';
  }

  static final _replyDecline = RegExp(r'안\s*됩|안\s*돼|안\s*되|불가|어렵|어려|품절|없어요|없습니다|힘들|못\s*보내|못\s*갑|못\s*해|죄송|마감');
  static final _replyHold = RegExp(r'확인해\s*보|알아\s*보|연락\s*드|연락\s*줄|잠시|잠깐|기다|나중|다시|\?|될지|모르');
  static final _replyAccept = RegExp(r'네|넵|넹|예|가능|됩니다|돼요|되요|보내|드릴게|드리겠|알겠|접수|출발|갑니다|갈게|배송|납품|ok|ㅇㅋ|오케이', caseSensitive: false);

  /// 답장 글만으로 판정 (AI를 못 쓸 때): 'accept' 수락 · 'decline' 거절 · 'unknown' 모름
  @visibleForTesting
  static String replyVerdictByRule(String body) {
    if (_replyDecline.hasMatch(body)) return 'decline';
    if (_replyHold.hasMatch(body)) return 'unknown';
    return _replyAccept.hasMatch(body) ? 'accept' : 'unknown';
  }

  /// 답장에 적힌 입고일 ("내일 오전" · "12/15" · "12월 15일"). 없으면 null
  @visibleForTesting
  static DateTime? replyDate(String body, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final m = RegExp(r'(\d{1,2})\s*[월/.]\s*(\d{1,2})').firstMatch(body);
    if (m != null) {
      final mo = int.parse(m.group(1)!), d = int.parse(m.group(2)!);
      if (mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
        var date = DateTime(today.year, mo, d);
        if (date.isBefore(today)) date = DateTime(today.year + 1, mo, d);
        return date;
      }
    }
    if (body.contains('모레')) return today.add(const Duration(days: 2));
    if (RegExp(r'내일|명일|낼').hasMatch(body)) return today.add(const Duration(days: 1));
    if (RegExp(r'오늘|금일|지금|바로|곧').hasMatch(body)) return today;
    return null;
  }

  /// AI 판정 글("ACCEPT|2026-12-14") → (판정, 입고일). 형식이 아니면 null
  @visibleForTesting
  static (String, DateTime?)? parseAiReplyVerdict(String? out, DateTime now) {
    final t = (out ?? '').trim().toUpperCase();
    if (t.startsWith('DECLINE')) return ('decline', null);
    if (t.startsWith('UNKNOWN')) return ('unknown', null);
    if (!t.startsWith('ACCEPT')) return null;
    final m = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(t);
    if (m == null) return ('accept', null);
    final d = DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
    final today = DateTime(now.year, now.month, now.day);
    // 지난 날짜나 너무 먼 날짜는 믿지 않음
    return ('accept', d.isBefore(today) || d.difference(today).inDays > 60 ? null : d);
  }

  /// 거래처 번호에서 답장 문자가 옴: 제미나이가 수락·거절을 판정(안 되면 글자 규칙으로)하고,
  /// 수락이면 그 발주를 자동으로 [확인됨] → "오늘 입고 / 입고 예정"으로 넘김. 거절·모름이면 그대로 두고 알리기만 함
  Future<void> handleSupplierReply(String phone, String body, {DateTime? now}) async {
    final from = SmsService.normalizePhone(phone);
    final text = body.trim();
    if (from.isEmpty || text.isEmpty) return;
    final waiting = [for (final e in unconfirmedDeliveries) if (SmsService.normalizePhone(_supplierPhone(e)) == from) e];
    if (waiting.isEmpty) return;
    // 같은 답장이 문자 신호와 알림 양쪽으로 들어오거나 알림이 다시 떠도 한 번만 처리
    final key = '$from|$text';
    final seen = DateTime.now();
    if (key == _lastReplyKey && seen.difference(_lastReplyAt).inSeconds < 20) return;
    _lastReplyKey = key;
    _lastReplyAt = seen;
    final target = waiting.last; // 같은 번호로 여러 건이면 가장 나중에 보낸 발주
    final at = now ?? DateTime.now();
    (String, DateTime?)? ai;
    final llm = LlmService.instance;
    if (llm.isReady) {
      try {
        ai = parseAiReplyVerdict(await llm.judgeSupplierReply(text, '${ymd(at)}(${'월화수목금토일'[at.weekday - 1]}요일)'), at);
      } catch (_) {
        ai = null;
      }
    }
    final verdict = ai?.$1 ?? replyVerdictByRule(text);
    debugPrint('거래처 답장 판정: $verdict (${ai == null ? '글자 규칙' : 'AI'})'); // 번호·내용은 남기지 않음
    final short = text.replaceAll(RegExp(r'\s+'), ' ');
    final quote = '"${short.length > 40 ? '${short.substring(0, 40)}…' : short}"';
    if (verdict != 'accept') {
      orderNotice.value = verdict == 'decline'
          ? '${target.supplier}에서 발주가 어렵다고 답했어요.\n$quote'
          : '${target.supplier} 답장이 왔어요. 확인해 주세요.\n$quote';
      return;
    }
    // 답을 기다리는 사이 사장님이 직접 눌렀으면 건드리지 않음
    if (!unconfirmedDeliveries.contains(target)) return;
    final today = DateTime(at.year, at.month, at.day);
    final date = ai?.$2 ?? replyDate(text, at) ?? today;
    confirmDelivery(target, date);
    orderNotice.value = '${target.supplier} 답장 $quote\n${date == today ? '오늘' : '${date.month}/${date.day}'} 입고로 자동 처리했어요.';
  }

  /// 12/13: 입고 예정 앞에 붙는 발주 종류 글자 ("긴급" · "정기 · 월 채소"). 예전 저장분은 ''
  static String deliveryKindText(ExpectedDelivery e) => switch (e.kind) {
        '긴급' => '긴급',
        '정기' => e.planName.isEmpty || e.planName == '정기 발주' ? '정기' : '정기 · ${e.planName}',
        _ => '',
      };

  /// 12/13: 입고 예정 품목 글자 "완숙토마토 15kg · 양파 10kg · 생크림 6개" (거래처 확인 창)
  String deliveryLinesText(ExpectedDelivery e) => [
        for (final l in e.lines)
          if (itemById(l.itemId) case final x?) '${x.name} ${orderQtyText(l.qty.toDouble(), x.unit)}',
      ].join(' · ');

  /// 재고 부족 알림 문구: 제목 "재고 부족: 생크림 · 우유 · 베이컨", 내용 "다온축산 다음 발주일: 금요일".
  /// 발주일 전에 떨어질 품목이 있으면 내용을 두 줄로: "완숙토마토 오늘 소진 예상\n한빛식자재 다음 발주일 목요일보다 빨라요"
  /// later = 두 번째 버튼 글자 ("금요일에"). 발주 요일이 없거나 거래처가 없으면 null → [발주하기] 버튼 하나
  ({String title, String body, String? later}) lowStockAlertText(Supplier? sup, List<Item> low, [DateTime? now]) {
    final title = '재고 부족: ${itemNamesText([for (final x in low) x.name])}';
    if (sup == null) return (title: title, body: '거래처 미지정', later: null);
    final today = now ?? DateTime.now();
    final next = nextOrderDate(sup, today, [for (final x in low) x.id]);
    if (next == null) return (title: title, body: sup.name, later: null);
    if (next.year == today.year && next.month == today.month && next.day == today.day) {
      return (title: title, body: '${sup.name} 발주일: 오늘', later: '정기 발주 때');
    }
    final day = '${weekdayNames[next.weekday - 1]}요일';
    final early = runOutBeforeOrder(sup, low, today);
    if (early.isNotEmpty) {
      final (x, d) = early.first;
      final more = early.length > 1 ? ' 외 ${early.length - 1}' : '';
      return (
        title: title,
        body: '${x.name}$more ${depletionDayText(x.id)} 소진 예상\n${sup.name} 다음 발주일 ${weekdayNames[d.weekday - 1]}요일보다 빨라요',
        later: '$day에',
      );
    }
    return (title: title, body: '${sup.name} 다음 발주일: $day', later: '$day에');
  }

  /// 판매로 안전재고 아래로 '새로' 떨어진 품목을 거래처별로 묶어 상단 알림 (거래처 1곳당 1번)
  void _alertLowStock(List<Item> low) {
    final groups = <String, List<Item>>{};
    for (final x in low) {
      (groups[supplierOfItem(x.id)?.id ?? ''] ??= []).add(x);
    }
    for (final list in groups.values) {
      final sup = supplierOfItem(list.first.id);
      final a = lowStockAlertText(sup, list);
      NotifyService.lowStock(
        title: a.title,
        body: a.body,
        laterLabel: a.later,
        payload: NotifyService.payload(sup?.id ?? '', [for (final x in list) x.id], urgent: a.later != null),
      );
    }
  }

  /// 재입고 추천 수량: 안전재고의 2배까지 채우는 양 (품목 단위)
  double restockQty(Item x) {
    final need = x.safe * 2 - x.qty;
    return need <= 0 ? 0 : need.ceilToDouble();
  }

  /// 문자 초안. 12/13: 긴급 발주는 "안녕하세요 픽고 (가게)입니다. / 긴급입고 요청드립니다. / - 품목 / 발주 가능한지요?"
  /// (거래처가 답장하면 사장님이 [확인됨]을 누르는 흐름이라 되는지 묻는 말로 끝남)
  String restockMessage(Supplier? sup, List<(Item, double)> lines, {bool urgent = false}) {
    final store = member?.storeName ?? '';
    if (urgent) {
      // 가게 이름이 이미 "픽고…"로 시작하면 "픽고"를 두 번 쓰지 않음
      final who = store.isEmpty ? '픽고' : (store.startsWith('픽고') ? store : '픽고 $store');
      final u = StringBuffer('안녕하세요 $who입니다.\n긴급입고 요청드립니다.\n');
      for (final (x, q) in lines) {
        u.writeln('- ${x.name} ${fmt(q)}${x.unit}');
      }
      u.write('발주 가능한지요?');
      return u.toString();
    }
    final b = StringBuffer(
      '${urgent ? '[긴급] ' : ''}안녕하세요${sup == null ? '' : ' ${sup.name}'}, ${store.isEmpty ? '' : '$store입니다. '}재입고 요청드립니다.\n',
    );
    for (final (x, q) in lines) {
      b.writeln('- ${x.name} ${fmt(q)}${x.unit}');
    }
    b.write('가능한 입고일 알려 주세요. 감사합니다.');
    return b.toString();
  }

  /// 재입고 요청 기록 저장 (문자 앱을 연 뒤)
  void saveRestock(Supplier? sup, List<(Item, double)> lines, String message) {
    final req = RestockRequest(
      supplier: sup?.name ?? '',
      phone: sup?.phone ?? '',
      lines: [for (final (x, q) in lines) '${x.name} ${fmt(q)}${x.unit}'],
      message: message,
      time: DateTime.now(),
    );
    _save((r) => r.addRestock(req));
  }

  // ---------------- 입고 검수 ----------------
  /// 수량 입력이 바뀔 때 (화면을 다시 그리지 않아 입력 중 커서가 튀지 않음)
  /// [key]: 'e:줄번호' = 명세표 수량, 'a:줄번호' = 실물 수량
  void setReceiptQty(String key, String text) {
    final n = int.tryParse(text.trim()) ?? -1;
    final parts = key.split(':');
    final i = int.tryParse(parts.length == 2 ? parts[1] : '');
    if (i == null || i < 0 || i >= receipt.lines.length) return;
    if (parts[0] == 'e') {
      receipt.lines[i].expected = n;
    } else {
      receipt.lines[i].actual = n;
    }
  }

  /// 이름에 [keyword]가 들어간 명세표 줄
  ReceiptLine? receiptLineFor(String keyword) {
    for (final l in receipt.lines) {
      final n = l.itemId == null ? l.name : (itemById(l.itemId!)?.name ?? l.name);
      if (n.contains(keyword) || l.name.contains(keyword)) return l;
    }
    return null;
  }

  /// 명세표 1단위를 연결된 품목 재고단위로 (15kg 망 → 15000g, 30구 판 → 30개). 환산 불가면 null
  double? _perPackOf(ReceiptLine l) {
    final item = l.itemId == null ? null : itemById(l.itemId!);
    if (item == null) return null;
    return toStockUnit(item, l.basePerPack, l.baseUnit) ?? (item.unit == l.baseUnit ? l.basePerPack : null);
  }

  /// 명세표 줄을 등록된 품목과 다시 연결 (품목을 새로 추가한 뒤 호출)
  void rematchReceiptLines() {
    for (final l in receipt.lines) {
      if (l.itemId == null || itemById(l.itemId!) == null) {
        l.itemId = items.where((x) => invoiceNameMatches(l.name, x.name)).firstOrNull?.id;
      }
      l.perPack = _perPackOf(l);
      if (oneShotIntake) _toStockMode(l);
    }
    notifyListeners();
  }

  /// 명세표 단위 고르기 목록 (지금 단위가 목록에 없으면 앞에 붙음)
  static const lineUnits = ['개', '판', '망', '팩', '병', '봉', '박스', 'kg', 'g', 'L', 'ml'];

  /// 2단계: 명세표 품목의 단위 바꾸기 → 규격과 함께 다시 환산 (예: 바질 100g · 팩 → 1팩 = 100g)
  void setLineUnit(int i, String unit) {
    if (i < 0 || i >= receipt.lines.length) return;
    final l = receipt.lines[i];
    // 받은 양을 재고 단위로 들고 있는 줄은 보여 줄 단위만 (12/12)
    if (l.stockMode) return setLineShowUnit(i, unit);
    l.unitLabel = unit;
    final b = baseUnitOf(unit, l.spec.isNotEmpty ? l.spec : specFromName(l.name));
    l.baseUnit = b.unit;
    l.basePerPack = b.perPack;
    l.perPack = _perPackOf(l);
    // 이번 명세서로 새로 등록한 품목(아직 재고 0, 이 줄에만 씀)이면 재고 단위도 맞춤: 같은 이름으로 다시 등록 (12/12: 받은 수량 줄에서 단위 바꾸기)
    final item = l.itemId == null ? null : itemById(l.itemId!);
    if (item != null &&
        intakeAddedItemIds.contains(item.id) &&
        item.qty == 0 &&
        units.contains(b.unit) &&
        item.unit != b.unit &&
        !receipt.lines.any((o) => !identical(o, l) && o.itemId == item.id) &&
        deleteItems([item.id]) == 1) {
      intakeAddedItemIds = [
        for (final id in intakeAddedItemIds)
          if (id != item.id) id,
      ];
      l.itemId = null;
      _registerLine(i, false, item.name, true);
    }
    if (oneShotIntake) _toStockMode(l); // 이제 재고 단위로 바꿀 수 있으면 받은 양 칸도 재고 단위로
    notifyListeners();
  }

  /// 원탭 확인: 한 줄을 명세표 수량대로
  void confirmLine(int i) {
    if (i < 0 || i >= receipt.lines.length) return;
    receipt.lines[i].actual = receipt.lines[i].expected;
    notifyListeners();
  }

  /// 원탭 확인: 모든 품목을 명세표 수량대로
  void confirmAllLines() {
    for (final l in receipt.activeLines) {
      l.actual = l.expected;
    }
    notifyListeners();
  }

  /// 재고에 넣지 않을 품목 (덤·사용 안 하는 품목) 표시/해제
  void setLineExcluded(int i, bool v) {
    if (i < 0 || i >= receipt.lines.length) return;
    receipt.lines[i].excluded = v;
    notifyListeners();
  }

  /// 덤·서비스(0원) 표시/해제
  void setLineFree(int i, bool v) {
    if (i < 0 || i >= receipt.lines.length) return;
    receipt.lines[i].free = v;
    notifyListeners();
  }

  // ---------------- 명세표 품목 → 새 품목 원버튼 등록 ----------------
  /// 품목명으로 분류·보관·아이콘 추정 (등록 후 품목 관리에서 고칠 수 있음)
  static ({String category, String storage, String icon}) guessItemInfo(String name) {
    bool has(List<String> ws) => ws.any(name.contains);
    if (has(['달걀', '계란', '특란', '대란', '왕란'])) return (category: '축산물', storage: '냉장', icon: '🥚');
    if (has(['토마토'])) return (category: '농산물', storage: '냉장', icon: '🍅');
    if (has(['양파'])) return (category: '농산물', storage: '상온', icon: '🧅');
    if (has(['감자'])) return (category: '농산물', storage: '상온', icon: '🥔');
    if (has(['당근'])) return (category: '농산물', storage: '냉장', icon: '🥕');
    if (has(['바질', '상추', '양상추', '루꼴라', '시금치', '깻잎', '허브', '채소'])) return (category: '농산물', storage: '냉장', icon: '🌿');
    if (has(['레몬'])) return (category: '가공식품', storage: '냉장', icon: '🍋');
    if (has(['오일', '올리브'])) return (category: '가공식품', storage: '상온', icon: '🫒');
    if (has(['치즈'])) return (category: '축산물', storage: '냉장', icon: '🧀');
    if (has(['우유', '크림'])) return (category: '축산물', storage: '냉장', icon: '🥛');
    if (has(['소고기', '돼지', '삼겹', '고기', '정육', '베이컨', '햄'])) return (category: '축산물', storage: '냉장', icon: '🥩');
    if (has(['닭', '치킨'])) return (category: '축산물', storage: '냉장', icon: '🍗');
    if (has(['새우', '연어', '참치', '오징어', '생선'])) return (category: '수산물', storage: '냉동', icon: '🐟');
    if (has(['설탕', '소금', '후추', '간장', '식초', '소스', '시럽'])) return (category: '가공식품', storage: '상온', icon: '🧂');
    if (has(['용기', '포장', '봉투', '컵', '뚜껑', '젓가락', '냅킨'])) return (category: '소모품', storage: '상온', icon: '📦');
    if (has(['냉동'])) return (category: '가공식품', storage: '냉동', icon: '🧊');
    return (category: '기타', storage: '상온', icon: '📦');
  }

  /// 미등록 명세표 줄을 바로 품목으로 등록 (이름·단위·규격·분류·보관 자동, 현재 재고 0).
  /// 이번 입고 수량은 [입고 승인] 때 재고에 들어감 (예: 달걀 1판 30구 → 승인하면 30개)
  /// [name]: 이름을 못 읽은 줄에 사장님이 넣은 이름. [track]: 명세서로 한 번에 입고에서 자동 등록 (입고 취소하면 지움)
  String? registerLineAsItem(int i, {bool notify = true, String? name, bool track = false}) => _registerLine(i, notify, (name ?? '').trim(), track);

  String? _registerLine(int i, bool notify, String typed, bool track) {
    if (i < 0 || i >= receipt.lines.length) return null;
    final l = receipt.lines[i];
    if (l.itemId != null && itemById(l.itemId!) != null) return null;
    final name = typed.isNotEmpty ? typed : lineItemName(l);
    if (!invoiceNameReadable(name)) return '품목명이 비어 있어요.';
    // 같은 이름 품목이 이미 있으면 그 품목에 연결만
    final same = items.where((x) => x.name.replaceAll(' ', '') == name.replaceAll(' ', '')).firstOrNull;
    if (same == null) {
      final info = guessItemInfo(name);
      final unit = units.contains(l.baseUnit) ? l.baseUnit : '개';
      // 안전재고: 이번 입고량(기본단위)의 30% (나중에 품목 설정에서 고칠 수 있음)
      final base = (l.expected > 0 ? l.expected : 1) * l.basePerPack;
      final safe = unit == '개' ? (base * 0.3).ceilToDouble() : ((base * 0.3) / 10).ceil() * 10.0;
      final item = Item(
        id: _newItemId(),
        name: name,
        icon: info.icon,
        unit: unit,
        qty: 0,
        safe: safe,
        storage: info.storage,
        lastReceived: '',
        unitWeightG: null,
        description: l.stockMode ? (l.spec.isEmpty ? '낱개' : l.spec) : (l.specText.isEmpty ? '낱개' : l.specText),
        category: info.category,
        needsReview: true, // 자동으로 채운 값 → 품목 관리에서 '정보 입력 필요'로 표시
        supplierId: invoiceSupplier?.id ?? '',
      );
      items.add(item);
      _save((r) => r.upsertItems([item]));
      l.itemId = item.id;
      if (track) intakeAddedItemIds = [...intakeAddedItemIds, item.id];
    } else {
      l.itemId = same.id;
    }
    l.perPack = _perPackOf(l);
    if (notify) notifyListeners();
    return null;
  }

  /// 새 품목 번호: 시각(마이크로초)으로 만들되, 같은 순간에 여러 개를 등록해도 겹치지 않게
  String _newItemId() {
    var n = DateTime.now().microsecondsSinceEpoch;
    while (items.any((x) => x.id == 'item$n')) {
      n++;
    }
    return 'item$n';
  }

  /// 명세표 줄 → 등록할 품목 이름 ("달걀(특란) 30구" → "달걀")
  static String lineItemName(ReceiptLine l) => invoiceItemName(OcrItem(name: l.name, qty: null));

  // ---------------- 명세서로 한 번에 입고 (12/11) ----------------
  /// 이번 입고에서 자동으로 새로 등록한 거래처·품목 ([입고 취소]하면 지움, [입고 확정]하면 그대로)
  String? intakeAddedSupplierId;
  List<String> intakeAddedItemIds = [];

  /// 명세표로 입고 중 (명세표 없이 입고·주문대로 입고가 아님)
  bool get oneShotIntake => invoiceOcr != null && !manualIntake && !receiptApproved;

  /// 이번 입고에서 새로 등록한 거래처 (아직 있으면)
  Supplier? get intakeNewSupplier =>
      intakeAddedSupplierId == null ? null : suppliers.where((x) => x.id == intakeAddedSupplierId).firstOrNull;

  /// 이번 입고에서 새로 등록한 품목 (아직 있으면)
  List<Item> get intakeNewItems => [for (final id in intakeAddedItemIds) ...items.where((x) => x.id == id)];

  bool get intakeHasNew => intakeNewSupplier != null || intakeNewItems.isNotEmpty;

  /// 명세표를 읽은 뒤 자동 준비: 거래처 등록·연결, 이름을 읽은 새 품목 등록, 받은 수량 = 명세표 수량.
  /// 다른 가게 명세표(받는 업체 불일치)·이미 입고한 명세표면 아무것도 하지 않음 (화면에서 먼저 막음)
  void prepareOneShotIntake() {
    if (!oneShotIntake || duplicateBlock != null || recipientBlock != null) return;
    autoAddInvoiceSupplier();
    for (final (i, l) in receipt.lines.indexed) {
      if (l.excluded || (l.itemId != null && itemById(l.itemId!) != null)) continue;
      if (!invoiceNameReadable(lineItemName(l))) {
        // 이름을 못 읽은 줄 (12/12): 같이 읽은 수량·단위도 믿기 어려워서 비워 둠 → 받은 수량 목록에서 품목명·수량·단위를 사장님이 넣음.
        // 받은 양은 규격의 종류(무게·부피·개수)로 들고, 보여 줄 단위는 비워 둠 ('단위')
        final base = unitFamily(baseUnitOf('', l.spec).unit);
        l
          ..qtyUnread = true
          ..expected = 0
          ..actual = 0
          ..unitLabel = base
          ..baseUnit = base
          ..basePerPack = 1
          ..showUnit = ''
          ..stockMode = true;
        l.perPack = _perPackOf(l);
        continue;
      }
      registerLineAsItem(i, notify: false, track: true);
    }
    for (final l in receipt.lines) {
      if (!l.qtyUnread && l.actual == 0) l.actual = l.expected;
      _toStockMode(l);
    }
    notifyListeners();
  }

  /// 명세서로 한 번에 입고 (12/12): 품목과 연결되고 재고 단위로 바꿀 수 있는 줄은 받은 양을 재고 단위 종류(개·g·ml)로.
  /// 예: 1kg × 3팩 → 3,000g (보여 줄 때 3kg), 30구 × 2판 → 60개. 바꿀 수 없는 줄(개당 무게 모름)은 그대로 두고 '확인할 것'에서 맞춤
  void _toStockMode(ReceiptLine l) {
    if (l.stockMode) return;
    final item = l.itemId == null ? null : itemById(l.itemId!);
    final per = l.perPack;
    if (item == null || per == null) return;
    final base = unitFamily(item.unit);
    final toBase = per * unitFactor(item.unit); // 명세서 1단위 = 개·g·ml 몇
    l
      ..packStock = per
      ..expected = (l.expected * toBase).round()
      ..actual = (l.actual * toBase).round()
      ..unitLabel = base
      ..baseUnit = base
      ..basePerPack = 1
      ..stockMode = true;
    l.perPack = _perPackOf(l);
    // 수량을 못 읽은 줄(0)은 명세서 1단위 크기로 단위를 고름 (10kg 박스 → kg)
    l.showUnit = niceAmount((l.expected > 0 ? l.expected : toBase).toDouble(), base).$2;
  }

  /// 재고 단위로 들고 있는 줄을 연결한 품목의 단위 종류에 맞춤 (못 읽은 줄에 이름을 넣어 있던 품목과 연결됐을 때).
  /// 개당 무게로 바꿀 수 있으면 바꾸고, 못 바꾸면 보이던 숫자를 그 품목 단위로
  void _fitStockLine(ReceiptLine l) {
    if (!l.stockMode) return _toStockMode(l);
    final item = l.itemId == null ? null : itemById(l.itemId!);
    if (item == null) return;
    final base = unitFamily(item.unit);
    if (l.baseUnit != base) {
      final per = toStockUnit(item, 1, l.baseUnit);
      final k = per == null ? null : per * unitFactor(item.unit);
      final shown = unitFactor(l.shownUnit);
      int conv(int n) => k == null ? (n / shown).round() : (n * k).round();
      l
        ..expected = conv(l.expected)
        ..actual = conv(l.actual)
        ..unitLabel = base
        ..baseUnit = base
        ..showUnit = k == null ? base : '';
    }
    l.perPack = _perPackOf(l);
    if (l.showUnit.isEmpty || unitFamily(l.showUnit) != base) {
      l.showUnit = niceAmount((l.expected > l.actual ? l.expected : l.actual).toDouble(), base).$2;
    }
  }

  /// 이번에 새로 등록한 품목이고 이 줄에만 씀(재고 0) → 단위 종류를 바꿔도 됨 (같은 이름으로 다시 등록)
  bool _reunitable(ReceiptLine l, Item item) =>
      intakeAddedItemIds.contains(item.id) && item.qty == 0 && !receipt.lines.any((o) => !identical(o, l) && o.itemId == item.id);

  /// 받은 양 줄에서 고를 수 있는 단위: 품목이 아직 없거나(못 읽은 줄) 이번에 새로 등록한 품목이면 모두(개·g·kg·ml·L), 그 밖은 같은 종류만
  List<String> lineAmountUnits(ReceiptLine l) {
    final item = l.itemId == null ? null : itemById(l.itemId!);
    if (!l.stockMode) return [l.unitText];
    if (item == null || _reunitable(l, item)) return amountUnits;
    return [
      for (final u in amountUnits)
        if (unitFamily(u) == unitFamily(item.unit)) u,
    ];
  }

  /// 받은 양 단위 바꾸기 (12/12): 같은 종류면 보여 주는 단위만 (3,000g ↔ 3kg).
  /// 다른 종류면(새 품목·못 읽은 줄만) 받은 양을 다시 맞춤: 명세서 규격과 같은 종류면 명세서 양, '개'면 명세서 수량, 아니면 보이던 숫자 그대로.
  /// 새로 등록한 품목은 같은 이름으로 다시 등록해서 재고 단위도 맞춤
  void setLineShowUnit(int i, String unit) {
    if (i < 0 || i >= receipt.lines.length || !amountUnits.contains(unit)) return;
    final l = receipt.lines[i];
    if (!l.stockMode) return;
    final fam = unitFamily(unit);
    if (fam == l.baseUnit) {
      l.showUnit = unit;
      notifyListeners();
      return;
    }
    final item = l.itemId == null ? null : itemById(l.itemId!);
    if (item != null && !_reunitable(l, item)) return;
    final q = l.manual || l.qtyUnread ? null : l.ocrQty; // 못 읽은 줄은 비워 둔 그대로 (명세서 양으로 채우지 않음)
    final b = baseUnitOf(l.ocrUnit, l.spec);
    final exp = q == null ? null : (unitFamily(b.unit) == fam ? (q * b.perPack).round() : (fam == '개' ? q : null));
    if (exp != null) {
      // 받은 양은 명세서와 같은 비율로 (덜 왔으면 덜 온 만큼)
      l.actual = l.expected > 0 ? (l.actual / l.expected * exp).round() : exp;
      l.expected = exp;
      l.packStock = q! > 0 ? exp / q : null;
    } else {
      l.actual = (l.actual / unitFactor(l.shownUnit) * unitFactor(unit)).round();
      l.expected = l.actual;
      l.packStock = null;
    }
    l
      ..unitLabel = fam
      ..baseUnit = fam
      ..basePerPack = 1
      ..showUnit = unit;
    if (item != null && deleteItems([item.id]) == 1) {
      intakeAddedItemIds = [
        for (final id in intakeAddedItemIds)
          if (id != item.id) id,
      ];
      l.itemId = null;
      _registerLine(i, false, item.name, true);
    }
    l.perPack = _perPackOf(l);
    notifyListeners();
  }

  /// 받은 양 바꾸기 (12/12, [−][+]·직접 넣기): [v]는 보이는 단위(kg·g·개…)의 양.
  /// 명세서 수량을 못 읽은 줄·직접 추가한 줄은 명세서 양도 같이 (덜 옴·더 옴 없음)
  void setLineAmount(int i, double v) {
    if (i < 0 || i >= receipt.lines.length || v.isNaN || v < 0) return;
    final l = receipt.lines[i];
    final n = l.stockMode ? (v * unitFactor(l.shownUnit)).round() : v.round();
    if (n > (l.stockMode ? stockLineMax : 100000)) return;
    l.actual = n;
    if (l.qtyUnread || l.manual) l.expected = n;
    notifyListeners();
  }

  /// 재고 단위 줄의 받은 양 한도 (g·ml이라 수가 큼: 100t)
  static const stockLineMax = 100000000;

  /// [품목 추가] (12/12): 명세서에 없던 품목을 받은 양과 함께 목록 맨 아래에 넣음. 성공하면 null.
  /// 같은 이름 품목이 있으면 그 품목에 더함(단위 종류가 다르면 개당 무게로 바꾸고, 못 바꾸면 안내). 없으면 새로 등록 ([입고 취소]하면 지움)
  String? addIntakeManualLine(String name, double qty, String unit) {
    name = name.trim();
    if (!invoiceNameReadable(name)) return '품목명을 넣어 주세요.';
    if (qty.isNaN || qty <= 0 || !amountUnits.contains(unit)) return '받은 양을 0보다 크게 넣어 주세요.';
    final same = _sameNameItem(name);
    if (same != null && receipt.lines.any((l) => !l.excluded && l.itemId == same.id)) {
      return '‘${same.name}’은(는) 이미 목록에 있어요. 그 줄에서 수량을 고쳐 주세요.';
    }
    var base = unitFamily(unit);
    var amount = qty * unitFactor(unit);
    var show = unit;
    if (same != null && unitFamily(same.unit) != base) {
      final conv = toStockUnit(same, qty, unit);
      if (conv == null) return '‘${same.name}’은(는) ${same.unit} 단위 품목이에요. 단위를 맞춰 주세요.';
      base = unitFamily(same.unit);
      amount = conv * unitFactor(same.unit);
      show = same.unit;
    }
    final n = amount.round();
    if (n <= 0 || n > stockLineMax) return '받은 양을 확인해 주세요.';
    final l = ReceiptLine(name: name, unitLabel: base, baseUnit: base, expected: n, actual: n)
      ..stockMode = true
      ..manual = true
      ..showUnit = show;
    receipt.lines.add(l);
    final err = _registerLine(receipt.lines.length - 1, false, name, true);
    if (err != null) {
      receipt.lines.removeLast();
      return err;
    }
    l.perPack = _perPackOf(l);
    notifyListeners();
    return null;
  }

  /// 받은 양 글자: 재고 단위 줄은 "3kg"·"1,500g"·"60개", 그 밖은 "2박스"
  static String lineQtyText(ReceiptLine l, num n) {
    if (!l.stockMode) return '$n${l.unitText}';
    final (v, u) = niceAmount(n.toDouble(), l.baseUnit);
    return '${fmt(v)}$u';
  }

  /// 이름을 못 읽은 줄: 사장님이 넣은 이름으로 품목 등록 (입고 취소하면 지움)
  String? registerLineWithName(int i, String name) {
    if (!invoiceNameReadable(name.trim())) return '품목 이름을 넣어 주세요.';
    final err = registerLineAsItem(i, notify: false, name: name, track: true);
    if (err == null) _fitStockLine(receipt.lines[i]);
    notifyListeners();
    return err;
  }

  /// 명세서로 한 번에 입고에서 품명 고치기 (12/12): 이 줄이 들어갈 품목을 [name]으로 바꿈.
  /// 가게에 같은 이름 품목이 있으면 그 품목에 연결, 없으면 새 품목으로 등록 (입고 취소하면 지움).
  /// 이번에 새로 만든 품목(재고 0, 이 줄에만 씀)은 지우고 다시 등록. 있던 품목은 그대로 둠 (이 줄만 바뀜)
  String? renameIntakeLine(int i, String name) {
    if (i < 0 || i >= receipt.lines.length) return null;
    name = name.trim();
    if (!invoiceNameReadable(name)) return '품목 이름을 넣어 주세요.';
    final l = receipt.lines[i];
    String key(String v) => v.replaceAll(RegExp(r'\s+'), '');
    final old = l.itemId == null ? null : itemById(l.itemId!);
    if (old != null && key(old.name) == key(name)) return null; // 그대로
    final same = _sameNameItem(name);
    if (same != null && receipt.lines.any((o) => !identical(o, l) && !o.excluded && o.itemId == same.id)) {
      return '‘${same.name}’은(는) 이미 목록에 있어요. 그 줄에서 수량을 고쳐 주세요.';
    }
    if (old != null && _reunitable(l, old) && deleteItems([old.id]) == 1) {
      intakeAddedItemIds = [
        for (final id in intakeAddedItemIds)
          if (id != old.id) id,
      ];
    }
    l.itemId = null;
    final err = registerLineAsItem(i, notify: false, name: name, track: true);
    if (err == null) _fitStockLine(l);
    notifyListeners();
    return err;
  }

  /// [입고 확정] 전에 막을 것: 품목명을 안 넣은 줄 · 명세서 수량을 못 읽은 줄에 받은 수량을 안 넣음
  String? get oneShotBlock {
    final active = receipt.activeLines;
    final unnamed = active.where((l) => l.itemId == null || itemById(l.itemId!) == null).length;
    if (unnamed > 0) return '품목명을 못 읽은 줄이 $unnamed개 있어요. 품목명을 넣거나 ✕를 눌러 빼 주세요.';
    final zero = [
      for (final l in active)
        if (l.qtyUnread && l.actual <= 0) itemById(l.itemId!)?.name ?? l.name,
    ];
    if (zero.isEmpty) return null;
    return '수량을 못 읽은 품목이 있어요: ${zero.join(', ')}. 받은 양을 넣거나 ✕를 눌러 빼 주세요.';
  }

  /// 받은 수량 바꾸기 ([−][+]). 명세서 수량을 못 읽은 줄은 명세서 수량도 같이
  void setLineReceived(int i, int n) {
    if (i < 0 || i >= receipt.lines.length || n < 0 || n > 100000) return;
    final l = receipt.lines[i];
    l.actual = n;
    if (l.qtyUnread) l.expected = n;
    notifyListeners();
  }

  /// 초기 등록 [이 수량도 재고에 넣기]: 이미 읽은 명세서로 입고를 시작 (다시 찍지 않음).
  /// [photoPath]: 찍은 명세서 사진 (입고 화면에 보여 줌, 없으면 사진 없이)
  Future<String> startIntakeFromOcr(InvoiceOcrResult r, {String? photoPath}) async {
    if (r.items.isEmpty) return '명세서에서 품목을 찾지 못했어요.';
    _removeWorkPhotos(withInvoice: true); // 지난 입고의 명세표 사진이 남지 않게
    if (photoPath != null && !kIsWeb) {
      try {
        photos = {...photos, 'invoice': await PhotoStore.save('invoice', photoPath)};
      } catch (_) {
        // 사진을 못 남겨도 입고는 진행
      }
    }
    _resetForInvoice();
    intakeStartedAt = DateTime.now();
    final msg = _loadInvoiceResult(r);
    intakeStep = 1;
    tab = tabIntake;
    notifyListeners();
    return msg;
  }

  // ---------------- 초기 등록: 명세서 촬영으로 품목 등록 ----------------
  static final _tailSpec = RegExp(r'\s*([\d,.]+\s*(?:kg|g|ml|l|L|구|개입))\s*$', caseSensitive: false);

  /// 명세표 품목 줄 → 등록할 품목 이름 ("달걀(특란) 30구" → "달걀", "바질 100g" → "바질")
  static String invoiceItemName(OcrItem o) => fixOcrZero(o.name).replaceAll(RegExp(r'\(.*?\)'), '').replaceFirst(_tailSpec, '').trim();

  /// 명세표 품목 줄의 규격 (규격 칸이 없으면 품목명 끝에서 꺼냄)
  static String invoiceItemSpec(OcrItem o) => o.spec.isNotEmpty ? o.spec : specFromName(o.name);

  /// 이미 등록된 품목인지 (같은 이름이거나 명세표 이름이 품목 이름과 맞음)
  Item? registeredItemFor(OcrItem o) {
    final name = invoiceItemName(o).replaceAll(' ', '');
    return items.where((x) => x.name.replaceAll(' ', '') == name || invoiceNameMatches(o.name, x.name)).firstOrNull;
  }

  /// 명세표에서 고른 품목 줄을 한 번에 새 품목으로 등록 (현재 재고 0, 단위·분류·보관 자동, 품목 관리에서 '정보 입력 필요').
  /// 이미 있는 품목·같은 이름 줄은 건너뜀. 등록한 개수를 돌려줌
  int registerInvoiceItems(List<OcrItem> rows, String supplierId, {bool force = false}) {
    final added = <Item>[];
    for (final o in rows) {
      final name = invoiceItemName(o);
      if (!invoiceNameReadable(name)) continue;
      // force: 비슷한 품목이 있어도 사장님이 [따로 등록]을 고름 (같은 이름만 건너뜀)
      if (force ? _sameNameItem(name) != null : registeredItemFor(o) != null) continue;
      added.add(_addInvoiceItem(o, name, supplierId, added.length));
    }
    if (added.isNotEmpty) {
      _save((r) => r.upsertItems(added));
      notifyListeners();
    }
    return added.length;
  }

  /// 품목 이름을 제대로 읽었는지 (못 읽은 줄은 '품목명 확인 필요'로 들어옴)
  static bool invoiceNameReadable(String name) => name.isNotEmpty && !name.contains('확인 필요');

  Item? _sameNameItem(String name) {
    final key = name.replaceAll(RegExp(r'\s+'), '');
    return items.where((x) => x.name.replaceAll(RegExp(r'\s+'), '') == key).firstOrNull;
  }

  /// 명세표 한 줄 → 새 품목 (현재 재고 0, 안전재고는 명세표 수량의 30%). items에 넣기만 하고 저장은 부른 쪽에서
  Item _addInvoiceItem(OcrItem o, String name, String supplierId, int seq) {
    final spec = invoiceItemSpec(o);
    final base = baseUnitOf(o.unit, spec);
    final unit = units.contains(base.unit) ? base.unit : '개';
    final safe = _invoiceAutoSafe(o, unit);
    final info = guessItemInfo(name);
    final item = Item(
      id: 'item${DateTime.now().microsecondsSinceEpoch + seq}',
      name: name,
      icon: info.icon,
      unit: unit,
      qty: 0,
      safe: safe,
      storage: info.storage,
      lastReceived: '',
      unitWeightG: null,
      description: spec.isEmpty ? '낱개' : spec,
      category: info.category,
      needsReview: true,
      supplierId: supplierId,
    );
    items.add(item); // 다음 줄이 같은 이름이면 건너뜀
    return item;
  }

  /// 안전재고 자동값: 받은 양(기본단위)의 30% (개는 올림, g·ml은 10 단위로 올림). 나중에 품목 설정에서 고칠 수 있음
  static double autoSafe(double amount, String unit) => unit == '개' ? (amount * 0.3).ceilToDouble() : ((amount * 0.3) / 10).ceil() * 10.0;

  /// 명세표 한 줄로 새 품목을 만들 때의 안전재고 (수량을 못 읽으면 1단위로 계산)
  static double _invoiceAutoSafe(OcrItem o, String unit) {
    final base = baseUnitOf(o.unit, invoiceItemSpec(o));
    return autoSafe(((o.qty ?? 0) > 0 ? o.qty! : 1) * base.perPack, unit);
  }

  /// 초기 등록 [촬영으로 등록]: 명세서 한 장으로 거래처와 재고 품목을 확인 없이 바로 등록.
  /// - 거래처: 등록된 거래처(사업자번호·이름)가 있으면 그대로 쓰고, 없으면 읽은 상호·사업자번호·전화번호로 새로 등록 (사업 분류는 '식자재 도매')
  /// - 품목: 이름을 읽은 새 품목만 등록. 이름을 못 읽은 줄·이미 있는 품목과 비슷한 줄은 등록하지 않고 결과에 돌려줌
  InvoiceAutoResult autoRegisterInvoice(InvoiceOcrResult r) {
    final name = cleanSupplierName(r.supplier ?? '');
    final biz = (r.supplierBiz ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    var sup = matchSupplier(biz, name);
    final supplierKnown = sup != null;
    String? supplierError;
    if (sup == null) {
      if (name.isEmpty) {
        supplierError = '명세서에서 거래처 이름을 읽지 못했어요.';
      } else {
        final before = {for (final x in suppliers) x.id};
        supplierError = saveSupplier(null, name, r.supplierPhone ?? '', '식자재 도매', biz.length == 10 ? biz : '');
        if (supplierError == null) sup = suppliers.where((x) => !before.contains(x.id)).lastOrNull;
      }
    }
    final supplierId = sup?.id ?? '';
    final added = <Item>[];
    final skipped = <Item>[];
    final unreadable = <OcrItem>[];
    final similar = <(OcrItem, Item)>[];
    final rows = <String, OcrItem>{};
    for (final o in r.items) {
      final n = invoiceItemName(o);
      if (!invoiceNameReadable(n)) {
        unreadable.add(o);
        continue;
      }
      final same = _sameNameItem(n);
      if (same != null) {
        if (!added.contains(same) && !skipped.contains(same)) {
          skipped.add(same);
          rows[same.id] = o;
        }
        continue;
      }
      final like = registeredItemFor(o);
      if (like != null) {
        similar.add((o, like));
        continue;
      }
      final item = _addInvoiceItem(o, n, supplierId, added.length);
      added.add(item);
      rows[item.id] = o;
    }
    if (added.isNotEmpty) {
      _save((r) => r.upsertItems(added));
      notifyListeners();
    }
    return InvoiceAutoResult(
      supplierId: sup?.id,
      supplierAdded: sup != null && !supplierKnown,
      supplierError: supplierError,
      itemIds: [for (final x in added) x.id],
      skipped: skipped,
      unreadable: unreadable,
      similar: similar,
      rows: rows,
    );
  }

  /// 명세서 자동 등록 취소: 이번에 새로 등록한 품목과 거래처(새로 등록한 경우만)를 지움. 원래 있던 것은 그대로
  void cancelInvoiceAutoRegister(Iterable<String> itemIds, {String? addedSupplierId}) {
    deleteItems(itemIds);
    if (addedSupplierId != null && suppliers.any((x) => x.id == addedSupplierId)) deleteSupplier(addedSupplierId);
  }

  // ---------------- 초기 등록: [확인 완료]로 명세서 수량을 바로 재고에 (12/12) ----------------
  /// 받은 양을 고를 때 쓰는 단위 (화면에서 고름). 재고에는 개·g·ml(또는 품목이 kg이면 kg)로 들어감
  static const amountUnits = ['개', 'g', 'kg', 'ml', 'L'];

  /// 단위 종류: 개 / 무게(g) / 부피(ml)
  static String unitFamily(String u) => switch (u) {
        'g' || 'kg' => 'g',
        'ml' || 'L' || 'l' => 'ml',
        _ => '개',
      };

  /// 같은 종류 안에서 기본단위 몇 (kg·L = 1000)
  static double unitFactor(String u) => switch (u) {
        'kg' || 'L' || 'l' => 1000,
        _ => 1,
      };

  /// 보기 좋은 단위로: 3,000g → 3kg, 1,500ml → 1.5L, 900g → 900g
  static (double, String) niceAmount(double total, String unit) {
    final big = switch (unit) {
      'g' => 'kg',
      'ml' => 'L',
      _ => '',
    };
    if (big.isNotEmpty && total >= 1000 && (total / 100).roundToDouble() == total / 100) return (total / 1000, big);
    return (total, unit);
  }

  /// 이 품목에 고를 수 있는 단위: 새로 등록한 품목은 모두, 있던 품목은 같은 종류만 (재고가 이미 그 단위라서)
  static List<String> amountUnitsFor(Item item, {required bool isNew}) => isNew
      ? amountUnits
      : [
          for (final u in amountUnits)
            if (unitFamily(u) == unitFamily(item.unit)) u,
        ];

  /// 명세서 줄 → 재고에 넣을 받은 양의 기본값 (화면 단위). 예: 1kg × 3 → (3, kg), 450g × 2 → (900, g), 낱개 × 4 → (4, 개).
  /// 수량을 못 읽으면 0. 있던 품목은 그 품목의 단위 종류로 바꿈 (바꿀 수 없으면 명세서 수량을 그 품목 단위로)
  (double, String) invoiceDefaultAmount(OcrItem o, Item item) {
    final b = baseUnitOf(o.unit, invoiceItemSpec(o));
    final total = (o.qty ?? 0) * b.perPack;
    if (unitFamily(b.unit) == unitFamily(item.unit)) return niceAmount(total, b.unit);
    final conv = toStockUnit(item, total, b.unit);
    if (conv != null) return niceAmount(conv * unitFactor(item.unit), unitFamily(item.unit));
    return ((o.qty ?? 0).toDouble(), item.unit);
  }

  /// 명세서 품목·수량 요약 (입고 탭의 중복 확인과 같은 모양: "바질|2|팩;완숙토마토|4|박스")
  static String invoiceFingerprint(InvoiceOcrResult r) {
    final rows = [
      for (final o in r.items)
        '${o.name.replaceAll(RegExp(r'\s+'), '')}|${o.qty ?? 0}|${o.unit.isNotEmpty ? o.unit : baseUnitOf(o.unit, invoiceItemSpec(o)).unit}',
    ]..sort();
    return rows.join(';');
  }

  /// 사진으로 읽은 명세서가 이미 입고한 명세서인지 (12/12): 같은 거래처 + (번호가 같거나, 날짜와 품목·수량이 같음).
  /// 거래처는 명세서에서 읽은 이름이나 등록된 거래처(사업자번호·이름으로 찾음, [supplierId])로 맞춤.
  /// 사진으로 등록할 때 읽자마자 먼저 보고, 같으면 아무것도 등록하지 않음
  IntakeRecord? invoiceDuplicate(InvoiceOcrResult r, {String? supplierId}) {
    final read = cleanSupplierName(r.supplier ?? '');
    final names = <String>{
      normalizeStoreName(read),
      for (final x in suppliers)
        if (x.id == supplierId) normalizeStoreName(x.name),
      if (matchSupplier(r.supplierBiz ?? '', read) case final sup?) normalizeStoreName(sup.name),
    }..remove('');
    if (names.isEmpty) return null;
    final no = r.number?.trim() ?? '';
    final fp = invoiceFingerprint(r);
    for (final x in intakes) {
      if (!names.contains(normalizeStoreName(x.supplier))) continue;
      if (no.isNotEmpty && x.invoiceNo.trim() == no) return x;
      if (r.date != null && x.date == r.date && sameFingerprint(x.fingerprint, fp)) return x;
    }
    return null;
  }

  /// 같은 명세서인지 볼 때 품목 이름의 작은 읽기 차이는 무시 (12/12):
  /// 괄호 속 글자·띄어쓰기·쉼표를 빼고 규격의 영어 O는 0으로 ("생크림(동물성) 1,00Oml" = "생크림 1,000ml")
  static String _fingerprintName(String name) =>
      fixOcrZero(name.replaceAll(RegExp(r'\([^)]*\)'), '').replaceAll(RegExp(r'\s+'), '')).replaceAll(',', '').toLowerCase();

  static String _fingerprintQty(String q) {
    final d = double.tryParse(q.replaceAll(',', '').trim());
    if (d == null) return q.trim();
    return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
  }

  /// 명세서 요약을 비교하기 좋게 다듬기 ("돼지등심(돈가스용)1kg|3.0|팩;…" → "돼지등심1kg|3|팩;…", 이름순). 예전에 저장한 요약에도 씀
  static String normalizeFingerprint(String fp) {
    final rows = <String>[];
    for (final row in fp.split(';')) {
      if (row.trim().isEmpty) continue;
      final p = row.split('|');
      rows.add(
        '${_fingerprintName(p[0])}|${p.length > 1 ? _fingerprintQty(p[1]) : ''}|${p.length > 2 ? p.sublist(2).join('|').trim() : ''}',
      );
    }
    rows.sort();
    return rows.join(';');
  }

  /// 두 명세서 요약이 같은 명세서인지 (작은 읽기 차이는 무시)
  static bool sameFingerprint(String a, String b) =>
      a.trim().isNotEmpty && b.trim().isNotEmpty && normalizeFingerprint(a) == normalizeFingerprint(b);

  /// 명세서로 한 번에 등록 [확인 완료]: 고른 품목에 받은 양을 재고로 넣고 입고 기록을 남김 (입고 탭을 거치지 않음).
  /// [amounts]: 품목ID → (받은 양, 단위). 0 이하는 건너뜀. [newIds]: 이번에 새로 등록한 품목 (단위 종류를 바꿀 수 있음).
  /// [rows]: 품목ID → 명세서 줄 (안전재고·단가 계산용). 같은 명세서를 이미 입고했으면 재고를 더하지 않고 문구를 돌려줌
  /// [photo]: 찍은 명세서 사진 (있으면 명세서 보관함에 남김)
  ({int count, String? error}) applyInvoiceStock(
    InvoiceOcrResult r,
    String? supplierId,
    Map<String, (double, String)> amounts, {
    Set<String> newIds = const {},
    Map<String, OcrItem> rows = const {},
    String? photo,
  }) {
    final sup = suppliers.where((x) => x.id == supplierId).firstOrNull;
    final read = cleanSupplierName(r.supplier ?? '');
    final supName = sup?.name ?? (read.isEmpty ? '직접 구매' : read);
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final date = r.date ?? ymd(now);
    final no = r.number ?? 'R-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
    final fp = invoiceFingerprint(r);
    final dup = invoiceDuplicate(r, supplierId: supplierId);
    if (dup != null) return (count: 0, error: '이미 입고한 명세서예요 (${dup.date}). 재고는 더하지 않았어요.');

    final changed = <Item>[];
    for (final MapEntry(key: id, value: (n, unit)) in amounts.entries) {
      var item = itemById(id);
      if (item == null || n <= 0 || n.isNaN) continue;
      final isNew = newIds.contains(id);
      final o = rows[id];
      if (unitFamily(unit) != unitFamily(item.unit)) {
        if (!isNew) continue; // 있던 품목은 재고 단위를 바꾸지 않음
        item = _replaceItemUnit(item, unitFamily(unit))..safe = 0; // 안전재고는 아래에서 받은 양으로 다시 계산
      }
      var qty = n * unitFactor(unit) / unitFactor(item.unit);
      if (item.unit == '개') qty = (qty * 10).round() / 10;
      // 새 품목의 안전재고: 자동값 그대로면 바뀐 받은 양의 30%로 다시 (사장님이 고친 값은 그대로)
      if (isNew && (item.safe == 0 || (o != null && item.safe == _invoiceAutoSafe(o, item.unit)))) {
        item.safe = autoSafe(qty * unitFactor(item.unit), unitFamily(item.unit)) / unitFactor(item.unit);
      }
      // 매입 단가: 명세서 1단위 단가 ÷ 1단위에 든 양 (단가를 아직 모를 때만, 덤 0원 제외)
      if (o != null && (o.price ?? 0) > 0 && !o.isFree && item.unitCost == null) {
        final b = baseUnitOf(o.unit, invoiceItemSpec(o));
        final per = toStockUnit(item, b.perPack, b.unit);
        if (per != null && per > 0) item.unitCost = o.price! / per;
      }
      if (sup != null && item.supplierId.isEmpty) item.supplierId = sup.id;
      item.qty += qty;
      item.lastReceived = date;
      changed.add(item);
      log(item.id, qty, '입고 승인(첫 등록 명세서) · $supName ($no)', kind: '입고');
    }
    if (changed.isEmpty) return (count: 0, error: null);
    _save((repo) => repo.upsertItems(changed));
    final rec = IntakeRecord(
      invoiceNo: no,
      supplier: supName,
      date: date,
      lineCount: changed.length,
      mismatchCount: 0,
      shortages: const [],
      fingerprint: fp,
      seconds: 0,
      time: now,
      items: [for (final x in changed) '${x.name} ${fmt(amounts[x.id]!.$1)}${amounts[x.id]!.$2}'],
      amount: invoiceAmount([for (final o in r.items) (o.amount ?? (o.price ?? 0) * (o.qty ?? 0), o.isFree)]),
    );
    intakes.insert(0, rec);
    _save((repo) => repo.addIntake(rec));
    if (photo != null) _archivePhoto(rec, photo, copy: true);
    notifyListeners();
    return (count: changed.length, error: null);
  }

  /// 품목의 재고 단위만 바꾼 새 품목으로 바꿔 끼움 (새로 등록한 품목에서만 씀: 재고 0일 때)
  Item _replaceItemUnit(Item x, String unit) {
    final y = Item(
      id: x.id,
      name: x.name,
      icon: x.icon,
      unit: unit,
      qty: x.qty,
      safe: x.safe,
      storage: x.storage,
      lastReceived: x.lastReceived,
      unitWeightG: x.unitWeightG,
      description: x.description,
      category: x.category,
      weightSource: x.weightSource,
      needsReview: x.needsReview,
      unitCost: null, // 단위가 바뀌면 단가도 다시
      prevCost: x.prevCost,
      costChangedAt: x.costChangedAt,
      supplierId: x.supplierId,
    );
    final i = items.indexWhere((e) => e.id == x.id);
    if (i >= 0) items[i] = y;
    return y;
  }

  /// 거래처 없이 등록한 품목들을 나중에 등록한 거래처에 연결 (거래처가 비어 있는 품목만)
  void linkItemsToSupplier(Iterable<String> itemIds, String supplierId) {
    final ids = itemIds.toSet();
    final changed = [for (final x in items) if (ids.contains(x.id) && x.supplierId.isEmpty) x..supplierId = supplierId];
    if (changed.isEmpty) return;
    _save((r) => r.upsertItems(changed));
    notifyListeners();
  }

  /// 미등록 줄 전부 한 번에 등록. 등록한 개수를 돌려줌
  int registerAllUnknownLines() {
    var n = 0;
    for (final (i, l) in receipt.lines.indexed) {
      if (l.excluded || (l.itemId != null && itemById(l.itemId!) != null)) continue;
      if (registerLineAsItem(i, notify: false) == null) n++;
    }
    notifyListeners();
    return n;
  }

  /// 개당 무게 자동 계산이 가능한 줄: 규격이 무게(g)인데 우리 품목은 '개' 단위
  bool canAutoWeight(ReceiptLine l) {
    final item = l.itemId == null ? null : itemById(l.itemId!);
    return item != null && item.unit == '개' && l.baseUnit == 'g' && l.basePerPack > 0;
  }

  /// 명세표 1단위(박스·망)에 든 개수를 넣으면 개당 무게 = 규격 무게 ÷ 개수. 성공하면 null
  String? setPiecesPerPack(int i, String text) {
    if (i < 0 || i >= receipt.lines.length) return null;
    final l = receipt.lines[i];
    if (!canAutoWeight(l)) return '이 품목은 개당 무게를 계산할 수 없어요.';
    final n = double.tryParse(text.trim().replaceAll(',', ''));
    if (n == null || n <= 0 || n > 10000) return '1${l.unitText}에 든 개수를 0보다 크게 입력해 주세요.';
    final spec = l.spec.isNotEmpty ? l.spec : '${fmt(l.basePerPack)}g';
    _applyAutoWeight(l, n, '명세표 $spec ÷ ${fmt(n)}개');
    return null;
  }

  void _applyAutoWeight(ReceiptLine l, double pieces, String source) {
    final item = itemById(l.itemId!);
    if (item == null || pieces <= 0) return;
    item.unitWeightG = ((l.basePerPack / pieces) * 10).round() / 10;
    item.weightSource = source;
    _save((r) => r.upsertItems([item]));
    for (final x in receipt.lines) {
      x.perPack = _perPackOf(x);
      if (oneShotIntake) _toStockMode(x);
    }
    notifyListeners();
  }

  /// 품목 연결 문제가 있으면 안내 문구 (미등록 품목·단위 환산 불가)
  String? get receiptLineBlock => _lineBlock();

  /// 2단계용: 개당 무게를 3단계(개수 입력)에서 계산할 수 있는 줄은 통과
  String? get receiptLineBlockStep1 => _lineBlock(allowAutoWeight: true);

  String? _lineBlock({bool allowAutoWeight = false}) {
    final active = receipt.activeLines;
    if (receipt.lines.isEmpty) return manualIntake ? '입고할 품목을 추가해 주세요.' : '명세표 품목이 없어요. 명세표를 다시 분석해 주세요.';
    if (active.isEmpty) return '재고에 넣을 품목이 없어요. 제외를 하나 이상 풀어 주세요.';
    final unknown = active.where((l) => l.itemId == null).map((l) => l.name).toList();
    if (unknown.isNotEmpty) return '등록되지 않은 품목이 있어요: ${unknown.join(', ')}. [품목 추가] 또는 [제외]를 눌러 주세요.';
    final noConv = active.where((l) => l.perPack == null && !(allowAutoWeight && canAutoWeight(l))).map((l) => l.name).toList();
    if (noConv.isNotEmpty) return '단위를 환산할 수 없어요: ${noConv.join(', ')}. 1박스(망)에 든 개수를 넣어 개당 무게를 계산하거나, 품목의 개당 무게를 확인해 주세요.';
    return null;
  }

  /// 입력을 마쳤을 때 결과 문구(일치/부족 등)를 다시 계산해서 그림
  void refresh() => notifyListeners();

  String? _validateReceipt() {
    for (final l in receipt.lines) {
      final max = l.stockMode ? stockLineMax : 100000; // 재고 단위 줄은 g·ml이라 수가 큼
      if (l.expected < 0 || l.actual < 0 || l.expected > max || l.actual > max) return '수량은 0 이상의 정수로 입력하세요.';
    }
    return null;
  }

  // ---------------- 입고명세표 OCR ----------------
  /// 마지막으로 읽은 명세표 결과 (2단계 화면에 표시)
  InvoiceOcrResult? invoiceOcr;
  bool ocrBusy = false;

  /// 분석 중 화면에 보여 줄 단계 문구 ('' = 기본 문구)
  String ocrStage = '';

  /// 이번 명세표 품목을 AI(Gemini)가 정리했는지 (손글씨 명세표)
  bool invoiceByAi = false;

  /// 명세표에서 읽지 못해 앱이 대신 채운 칸 ("입고일: 오늘 날짜") — 2단계에 표시
  List<String> ocrFilledByApp = [];

  /// 명세표에서 찾지 못한 품목 이름 (2단계에서 직접 입력 안내)
  List<String> ocrMissing = [];

  /// 명세표의 받는 업체명("○○ 귀하") — 읽지 못하면 null
  String? get invoiceRecipient => invoiceOcr?.recipient == null ? null : stripTableMarks(invoiceOcr!.recipient); // 표 테두리 글자 제거

  /// 받는 업체명이 우리 매장 업체명과 같음 (명세표·회원정보 둘 다 있고 같을 때만 true)
  bool get recipientMatched {
    final to = invoiceRecipient, mine = member?.storeName;
    if (to == null || to.isEmpty || mine == null || mine.isEmpty) return false;
    return normalizeStoreName(to) == normalizeStoreName(mine);
  }

  /// 명세표에 받는 업체명이 없거나 읽지 못함 (미기재)
  bool get recipientMissing => invoiceOcr != null && (invoiceRecipient == null || invoiceRecipient!.trim().isEmpty);

  /// 받는 업체 확인이 필요함: 업체명이 다르거나(오타 포함) 미기재
  bool get recipientMismatch => invoiceOcr != null && !recipientMatched;

  /// 업체명이 달라도 사장님이 "우리 매장 명세표가 맞다"고 확인했는지
  bool recipientConfirmed = false;

  void confirmRecipient() {
    recipientConfirmed = true;
    autoAddInvoiceSupplier();
    prepareOneShotIntake(); // 우리 매장 명세표가 맞으면 새 품목 등록·받은 수량 채우기
    notifyListeners();
  }

  /// 이번 명세표에서 거래처를 자동으로 새로 등록했는지 (확인 카드에 '새로 저장' 표시)
  bool supplierAutoAdded = false;

  /// 처음 보는 거래처면 명세표의 상호·사업자번호로 자동 등록 (사용자가 등록 화면에 들어가지 않아도 됨).
  /// 우리 매장 명세표가 맞다고 확인된 뒤에만 (다른 가게 명세표로 거래처가 생기지 않게)
  void autoAddInvoiceSupplier() {
    if (invoiceOcr == null || !supplierUnregistered) return;
    if (!(recipientMatched || recipientConfirmed)) return;
    if (invoiceSupplierName.isEmpty) return;
    final before = {for (final x in suppliers) x.id};
    if (approveInvoiceSupplier() == null) {
      supplierAutoAdded = true;
      intakeAddedSupplierId = suppliers.where((x) => !before.contains(x.id)).lastOrNull?.id; // 입고 취소하면 지움
    }
  }

  /// 명세표 거래처(공급자)와 일치하는 등록 거래처. 사업자등록번호가 같으면 우선, 아니면 이름으로 비교
  Supplier? get invoiceSupplier {
    final ocr = invoiceOcr;
    if (ocr == null) return null;
    return matchSupplier(ocr.supplierBiz ?? '', receipt.supplier.isNotEmpty ? receipt.supplier : (ocr.supplier ?? ''));
  }

  /// 등록 거래처 찾기: 사업자등록번호가 같으면 우선, 아니면 이름으로 비교 ("(주)한빛식자재" == "한빛식자재")
  Supplier? matchSupplier(String bizNumber, String supplierName) {
    String digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');
    final biz = digits(bizNumber);
    if (biz.length == 10) {
      for (final x in suppliers) {
        if (digits(x.bizNumber) == biz) return x;
      }
    }
    final name = normalizeStoreName(supplierName);
    if (name.isEmpty) return null;
    for (final x in suppliers) {
      final n = normalizeStoreName(x.name);
      if (n.isNotEmpty && (n == name || name.contains(n) || n.contains(name))) return x;
    }
    return null;
  }

  /// 명세표 공급자 상호 → 거래처 이름 ("(주)한빛식자재" → "한빛식자재")
  static String cleanSupplierName(String n) => stripTableMarks(n.replaceAll(RegExp(r'\(주\)|㈜|주식회사'), ''));

  /// 명세표를 읽었는데 거래처가 등록되어 있지 않음
  bool get supplierUnregistered => invoiceOcr != null && invoiceSupplier == null;

  /// 명세표에서 읽은 거래처명 (등록 화면에 미리 채울 값)
  String get invoiceSupplierName {
    final n = receipt.supplier.isNotEmpty ? receipt.supplier : (invoiceOcr?.supplier ?? '');
    return cleanSupplierName(n);
  }

  /// 명세표 거래처 [승인]: 명세표에서 읽은 이름·사업자번호로 거래처 자동 등록. 실패하면 오류 문구
  String? approveInvoiceSupplier() {
    final name = invoiceSupplierName;
    if (name.isEmpty) return '거래처명을 읽지 못했어요. [수정]을 눌러 직접 등록해 주세요.';
    final biz = (invoiceOcr?.supplierBiz ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final err = saveSupplier(null, name, invoiceOcr?.supplierPhone ?? '', '식자재 도매', biz.length == 10 ? biz : '');
    if (err != null) return err;
    receipt.supplier = name;
    notifyListeners();
    return null;
  }

  /// 거래처 [수정]으로 새로 등록한 거래처를 이번 명세표에 연결
  void linkInvoiceSupplier(Set<String> beforeIds) {
    final added = suppliers.where((x) => !beforeIds.contains(x.id)).toList();
    if (added.isEmpty) return;
    receipt.supplier = added.last.name;
    if (oneShotIntake) {
      // 명세서로 한 번에 입고: 입고 취소하면 같이 지우고, 이번에 등록한 품목을 이 거래처에 연결
      intakeAddedSupplierId = added.last.id;
      linkItemsToSupplier(intakeAddedItemIds, added.last.id);
    }
    notifyListeners();
  }

  /// 거래처가 등록되지 않았으면 안내 문구, 아니면 null
  String? get supplierBlock {
    if (invoiceOcr == null) return null;
    if (invoiceSupplierName.isEmpty) return '명세표에서 거래처명을 읽지 못했어요. 거래처명을 입력해 주세요.';
    if (invoiceSupplier == null) return '거래처 ‘$invoiceSupplierName’을(를) 저장하지 못했어요. 거래처의 [수정]을 눌러 주세요.';
    return null;
  }

  /// 명세표 품목·수량 요약: "바질|2|팩;완숙토마토|4|박스" (이름순)
  static String receiptFingerprint(Receipt r) {
    // 읽은 그대로의 글자로 (받은 양을 재고 단위로 바꾸거나 고쳐도 같은 명세서면 같게). [품목 추가]한 줄은 빼고
    final rows = [
      for (final l in r.lines)
        if (!l.manual) l.fpKey.isNotEmpty ? l.fpKey : fingerprintRow(l),
    ]..sort();
    return rows.join(';');
  }

  static String fingerprintRow(ReceiptLine l) => '${l.name.replaceAll(RegExp(r'\s+'), '')}|${l.expected}|${l.unitText}';

  /// 이미 승인한 명세표와 같은지: 같은 거래처 + (명세표에서 읽은 번호가 같거나, 명세표에서 읽은 날짜·품목·수량이 모두 같음)
  IntakeRecord? get duplicateIntake {
    if (invoiceOcr == null || manualIntake || receiptApproved) return null;
    final sup = normalizeStoreName(invoiceSupplier?.name ?? invoiceSupplierName);
    final numberRead = receipt.id.trim().isNotEmpty && !ocrFilledByApp.any((x) => x.startsWith('명세표 번호'));
    final dateRead = receipt.date.trim().isNotEmpty && !ocrFilledByApp.any((x) => x.startsWith('입고일'));
    final fp = receiptFingerprint(receipt);
    for (final x in intakes) {
      if (normalizeStoreName(x.supplier) != sup) continue;
      if (numberRead && x.invoiceNo.trim() == receipt.id.trim()) return x;
      if (dateRead && x.date == receipt.date && sameFingerprint(x.fingerprint, fp)) return x;
    }
    return null;
  }

  /// 중복 명세표면 막는 문구, 아니면 null
  String? get duplicateBlock {
    final d = duplicateIntake;
    if (d == null) return null;
    final t = d.time;
    return '이미 입고한 명세표예요. (${t.month}/${t.day} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} 승인'
        '${d.invoiceNo.isEmpty ? '' : ' · 번호 ${d.invoiceNo}'})';
  }

  /// 입고 등록 취소: 읽은 명세표 결과를 버리고 1단계로 (사진은 남겨 둠).
  /// 이번 입고에서 자동으로 새로 등록한 거래처·품목도 지움 (원래 있던 것은 그대로)
  void cancelIntake() {
    if (!receiptApproved) {
      deleteItems(intakeAddedItemIds);
      final sup = intakeNewSupplier;
      if (sup != null) deleteSupplier(sup.id);
    }
    intakeAddedSupplierId = null;
    intakeAddedItemIds = [];
    supplierAutoAdded = false;
    receipt = Receipt();
    invoiceOcr = null;
    invoiceByAi = false;
    manualIntake = false;
    ocrMissing = [];
    recipientConfirmed = false;
    intakeStep = 0;
    notifyListeners();
  }

  /// 업체명 불일치를 확인하지 않았으면 안내 문구, 아니면 null
  String? get recipientBlock {
    if (!recipientMismatch || recipientConfirmed) return null;
    return recipientMissing
        ? '명세표에 받는 업체명이 없어요(미기재). 우리 매장 명세표가 맞는지 확인 후 승인해 주세요.'
        : '명세표의 받는 업체명(${invoiceRecipient ?? ''})이 우리 매장(${member?.storeName ?? ''})과 달라요. 확인 후 승인해 주세요.';
  }

  /// 손글씨 명세표를 AI가 읽을 때 알려 줄 품목명: 등록한 품목, 아직 없으면(초기 등록) 자주 쓰는 식자재 이름
  List<String> get aiItemHints => items.isNotEmpty ? [for (final x in items) x.name] : [for (final x in seedItems()) x.name];

  /// 12/13: 손글씨 명세표를 AI가 읽을 때 알려 줄 최근 발주 내용 (입고 예정). "한빛식자재: 완숙토마토 50개, 양파 15kg"
  /// 휴대폰이 읽은 거래처([supplier])가 입고 예정 거래처와 같으면 그 거래처 것만, 아니면 최근 발주 3건까지
  List<String> aiOrderHints({String? supplier}) {
    final list = [for (final e in expectedDeliveries.reversed) if (e.lines.isNotEmpty) e];
    final key = normalizeStoreName(supplier ?? '');
    final same = key.isEmpty ? const <ExpectedDelivery>[] : [for (final e in list) if (normalizeStoreName(e.supplier) == key) e];
    return [
      for (final e in (same.isNotEmpty ? same : list).take(3))
        if (e.lines.any((l) => itemById(l.itemId) != null))
          '${e.supplier}: ${[for (final l in e.lines) if (itemById(l.itemId) case final x?) '${x.name} ${orderQtyText(l.qty.toDouble(), x.unit)}'].join(', ')}',
    ];
  }

  /// 12/13: 손글씨 명세표 숫자 맞춰 보기용 품목 정보 ([reconcileAmounts]).
  /// 최근 발주 수량(재고 단위 → 명세서 단위로)·평소 단가(기본단위 단가 × 명세서 1단위 양). 모르면 null
  InvoiceLineHint invoiceLineHint(OcrItem o) {
    final item = registeredItemFor(o);
    if (item == null) return (orderedQty: null, usualPrice: null);
    final b = baseUnitOf(o.unit, invoiceItemSpec(o));
    final per = b.unit == item.unit && b.perPack > 0 ? b.perPack : null;
    int? ordered;
    for (final e in expectedDeliveries.reversed) {
      final l = e.lines.where((l) => l.itemId == item.id).firstOrNull;
      if (l == null) continue;
      final n = per == null ? null : l.qty / per;
      if (n != null && n >= 1 && (n - n.round()).abs() < 1e-6) ordered = n.round();
      break;
    }
    final cost = item.unitCost;
    return (orderedQty: ordered, usualPrice: cost != null && per != null ? cost * per : null);
  }

  /// 마지막 인식이 실패했는지 (1단계에 다시 시도 안내)
  bool ocrFailed = false;

  static const ocrFailMessage = '입고명세표 인식이 실패했습니다.';

  /// 1단계 [명세표 분석]: 사진의 글자를 읽어 거래처·날짜·번호·수량을 채우고 2단계로
  Future<String?> analyzeInvoice() async {
    final path = photos['invoice'];
    if (path == null) return '먼저 입고명세표를 촬영해 주세요.';
    if (ocrBusy) return null;
    ocrBusy = true;
    _resetForInvoice();
    intakeStartedAt = DateTime.now(); // 입고 1건 처리 시간: 명세표 분석 시작부터
    notifyListeners();
    String? msg;
    try {
      var r = await readInvoice(path, [for (final x in items) x.name]);
      bool weak(InvoiceOcrResult x) => x.lineCount == 0 || x.items.isEmpty || x.items.every((o) => o.qty == null);
      if (weak(r) && LlmService.instance.isReady) {
        // 손글씨·흐린 명세표 (12/12): 사진을 AI(Gemini)가 직접 읽음, 안 되면 읽은 글자를 정리. 10초 안 (사장님 확인 필수)
        ocrStage = 'AI가 손글씨 명세표를 정리하는 중…';
        notifyListeners();
        final ai = await readInvoiceWithAi(path, r,
            knownNames: aiItemHints, storeName: member?.storeName ?? '', orders: aiOrderHints(supplier: r.supplier), lineHint: invoiceLineHint);
        if (ai != null) {
          r = ai;
          invoiceByAi = true;
        }
        ocrStage = '';
      }
      if (weak(r)) {
        // 글자를 못 읽었거나, 품목 줄을 못 찾았거나, 수량을 하나도 못 읽음 → 1단계에 머물며 다시 찍기 유도
        ocrFailed = true;
        ocrBusy = false;
        intakeStep = 0;
        notifyListeners();
        return ocrFailMessage;
      }
      msg = _loadInvoiceResult(r);
    } catch (e) {
      debugPrint('명세표 OCR 오류: $e');
      ocrStage = '';
      ocrFailed = true;
      ocrBusy = false;
      intakeStep = 0;
      notifyListeners();
      return ocrFailMessage;
    }
    ocrBusy = false;
    intakeStep = 1;
    notifyListeners();
    return msg;
  }

  /// 새 명세표로 시작: 이전 명세표 값이 남지 않게 비움 (사진은 그대로)
  void _resetForInvoice() {
    ocrFailed = false;
    lastIntakeSeconds = null;
    receipt = Receipt();
    receiptApproved = false;
    manualIntake = false;
    fromExpected = false;
    extraCharges = [];
    invoiceOcr = null;
    invoiceByAi = false;
    ocrMissing = [];
    recipientConfirmed = false;
    supplierAutoAdded = false;
    intakeAddedSupplierId = null;
    intakeAddedItemIds = [];
    ocrStage = '';
  }

  /// 읽은 명세표 → 입고 품목·거래처·날짜·번호 채우고 자동 준비 (명세서로 한 번에 입고). 결과 문구를 돌려줌
  String _loadInvoiceResult(InvoiceOcrResult r) {
    invoiceOcr = r;
    final rc = receipt;
    final sup = r.supplier;
    if (sup != null && sup.isNotEmpty) {
      // 등록된 거래처 이름이 들어 있으면 그 이름으로 ("(주)한빛식자재" → "한빛식자재")
      rc.supplier = sup;
      final known = invoiceSupplier; // 등록 거래처와 일치하면 그 이름으로 ("(주)한빛식자재" → "한빛식자재")
      if (known != null) rc.supplier = known.name;
    }
    // 입고일·번호를 못 읽으면 오늘 날짜·자동 번호로 채우고 표시 (사장님이 실물과 비교)
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    ocrFilledByApp = [];
    if (r.date != null) {
      rc.date = r.date!;
    } else {
      rc.date = '${now.year}-${two(now.month)}-${two(now.day)}';
      ocrFilledByApp.add('입고일 → 오늘 날짜');
    }
    if (r.number != null) {
      rc.id = r.number!;
    } else {
      rc.id = 'R-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
      ocrFilledByApp.add('명세표 번호 → 자동 번호');
    }
    // 명세표 품목 줄 → 입고 품목 (등록된 품목과 이름으로 연결)
    rc.lines = [
      for (final o in r.items)
        // 규격 칸이 없는 명세표("품목 및 규격")는 품목명 끝에서 규격을 꺼냄 → 개당·g 환산 가능
        for (final spec in [o.spec.isNotEmpty ? o.spec : specFromName(o.name)])
        ReceiptLine(
          name: o.name,
          spec: spec,
          unitLabel: o.unit,
          baseUnit: baseUnitOf(o.unit, spec).unit,
          basePerPack: baseUnitOf(o.unit, spec).perPack,
          itemId: items.where((x) => invoiceNameMatches(o.name, x.name)).firstOrNull?.id,
          expected: o.qty ?? 0,
          unitPrice: o.price,
          free: o.isFree,
        ),
    ];
    for (final (i, l) in rc.lines.indexed) {
      final o = r.items[i];
      l.perPack = _perPackOf(l);
      l.qtyUnread = o.qty == null;
      // 읽은 그대로 남김: 재고 단위로 바꾼 뒤에도 '명세서 1kg · 3팩'·중복 확인·금액에 씀 (12/12)
      l
        ..ocrQty = o.qty
        ..ocrUnit = o.unit
        ..fpKey = fingerprintRow(l)
        ..invoiceText = o.unit.isEmpty && l.spec.isNotEmpty && o.qty != null
            ? '${o.qty} × ${l.spec}'
            : [if (l.spec.isNotEmpty) l.spec, if (o.qty != null) '${o.qty}${o.unit}'].join(' · ');
    }
    ocrMissing = [for (final o in r.items) if (o.qty == null) o.name];
    supplierAutoAdded = false;
    // 거래처 등록·새 품목 등록·받은 수량 채우기 (다른 가게·이미 입고한 명세표면 화면에서 먼저 막음)
    prepareOneShotIntake();
    if (invoiceByAi) return 'AI가 손글씨 명세표를 정리했어요. 품목 ${r.items.length}개 · 꼭 확인해 주세요.';
    if (duplicateBlock != null || recipientBlock != null) return '명세표를 읽었어요. 먼저 확인할 것이 있어요.';
    return '명세표를 읽고 자동으로 맞췄어요. 받은 수량을 확인해 주세요.';
  }

  String? intakeNext() {
    if (receiptApproved && intakeStep == 3) return '이미 승인한 명세표입니다.';
    if (intakeStep == 0 && photos['invoice'] == null) return '먼저 입고명세표를 촬영해 주세요.';
    // 명세표 인식에 성공하지 않으면 OCR 확인(2단계) 이후로 넘어갈 수 없음
    if (invoiceOcr == null && !receiptApproved && !manualIntake) {
      return ocrFailed ? ocrFailMessage : '먼저 [명세표 분석]을 눌러 주세요.';
    }
    // 순서: ① 우리 매장 명세표인지 ② 등록된 거래처인지
    final err = _validateReceipt() ??
        duplicateBlock ??
        recipientBlock ??
        supplierBlock ??
        (intakeStep == 1 ? receiptLineBlockStep1 : intakeStep >= 2 ? receiptLineBlock : null);
    if (err != null) return err;
    intakeStep = intakeStep < 4 ? intakeStep + 1 : 4;
    notifyListeners();
    return null;
  }

  void intakePrev() {
    if (intakeStep > 0) intakeStep--;
    notifyListeners();
  }

  void setExcess(String e) {
    receipt.excess = e;
    notifyListeners();
  }

  String approveIntake() {
    if (receiptApproved) {
      intakeStep = 4;
      notifyListeners();
      return '이미 승인된 명세표입니다.';
    }
    if (invoiceOcr == null && !manualIntake) return '먼저 입고명세표를 인식해 주세요.';
    final err = _validateReceipt() ?? duplicateBlock ?? recipientBlock ?? supplierBlock ?? receiptLineBlock;
    if (err != null) return err;
    final r = receipt;
    final named = invoiceSupplier?.name ?? r.supplier.trim();
    final sup = named.isEmpty ? '직접 구매' : named;
    final priceChanged = priceChanges.length;
    final invSup = invoiceSupplier;
    final changes = <String, double>{};
    for (final l in r.activeLines) {
      final item = itemById(l.itemId!)!;
      // 거래처가 비어 있는 품목은 이 명세표의 거래처로 연결 (재입고 문자·홈 거래처 카드에 씀)
      if (item.supplierId.isEmpty && invSup != null) item.supplierId = invSup.id;
      var qty = r.acceptedOf(l) * l.perPack!;
      // 매입 단가: 명세표 1단위 단가 ÷ 1단위에 든 양 (재고 대시보드 금액 계산용, 덤 0원은 제외)
      // 명세표에서 읽은 단가가 있으면 매입 단가를 바꾸고 '단가' 기록을 남김 (품목 상세 단가 기록·시세 파악용)
      final cost = lineCost(l);
      if (cost != null) {
        final old = item.unitCost ?? 0;
        // 1% 이상 바뀌었으면 바뀌기 전 단가를 남겨 둠 (메뉴 원가가 얼마나 변했는지 계산용)
        if (old > 0 && (cost - old).abs() / old >= 0.01) {
          item.prevCost = old;
          item.costChangedAt = ymd(DateTime.now());
        }
        item.unitCost = cost;
        final pct = old <= 0 ? 0 : ((cost - old) / old * 100).round();
        log(item.id, 0, '단가 ${costText(item, cost)}${pct == 0 ? '' : ' (이전 ${costText(item, old)}, ${pct > 0 ? '+' : ''}$pct%)'} · $sup (${r.id})', kind: '단가');
      }
      if (item.unit == '개') qty = qty.roundToDouble(); // 개당 무게로 환산한 값은 정수 개로
      item.qty += qty;
      if (qty > 0) item.lastReceived = r.date;
      changes[item.id] = (changes[item.id] ?? 0) + qty;
      log(item.id, qty, '입고 승인${l.free ? '(덤·서비스 0원)' : ''}${manualIntake ? (fromExpected ? '(발주 입고)' : '(명세표 없음)') : ''} · $sup (${r.id})', kind: '입고');
      // 미입고(부족)는 거래처별 이력으로 남김
      if (l.diff < 0) log(item.id, 0, '미입고 ${lineQtyText(l, -l.diff)} · $sup (${r.id})');
      if (l.diff > 0 && r.excess == 'return') log(item.id, 0, '초과분 반품 ${lineQtyText(l, l.diff)} · $sup (${r.id})');
    }
    _save((repo) => repo.upsertItems(changes.keys.map(itemById).whereType<Item>()));
    // 입고 기록: 거래처별 불일치 통계·처리 시간
    final secs = intakeStartedAt == null ? 0 : DateTime.now().difference(intakeStartedAt!).inSeconds;
    lastIntakeSeconds = secs;
    final rec = IntakeRecord(
      invoiceNo: r.id,
      supplier: sup,
      date: r.date,
      lineCount: r.activeLines.length,
      mismatchCount: r.mismatchCount,
      shortages: [
        for (final l in r.activeLines)
          if (l.diff != 0) '${itemById(l.itemId!)?.name ?? l.name} ${lineQtyText(l, l.diff.abs())} ${l.diff < 0 ? '부족' : '초과'}',
      ],
      freeItems: [for (final l in r.freeLines) '${itemById(l.itemId!)?.name ?? l.name} ${lineQtyText(l, r.acceptedOf(l))}'],
      fingerprint: manualIntake ? '' : receiptFingerprint(r),
      seconds: secs,
      time: DateTime.now(),
      items: [for (final l in r.activeLines) '${itemById(l.itemId!)?.name ?? l.name} ${lineAmountText(l, r.acceptedOf(l))}'],
      amount: invoiceAmount([for (final l in r.activeLines) ((l.unitPrice ?? 0) * l.invoiceQty, l.free)]),
    );
    intakes.insert(0, rec);
    _save((repo) => repo.addIntake(rec));
    final invoicePhoto = photos['invoice'];
    if (invoicePhoto != null) _archivePhoto(rec, invoicePhoto);
    _completeExpected(invoiceSupplier, sup, [
      for (final l in r.lines)
        if (l.itemId != null) l.itemId!,
    ]);
    receiptApproved = true;
    // 입고 확정: 자동 등록한 거래처·품목은 그대로 둠. 단, 제외한 줄에만 있던 새 품목은 등록도 취소 (12/12)
    deleteItems([
      for (final id in intakeAddedItemIds)
        if (!r.lines.any((l) => !l.excluded && l.itemId == id)) id,
    ]);
    intakeAddedSupplierId = null;
    intakeAddedItemIds = [];
    intakeStep = 4;
    notifyListeners();
    return '입고 승인 완료 (처리 시간 ${secs ~/ 60}분 ${secs % 60}초)${priceChanged == 0 ? '' : ' · 단가 변동 $priceChanged개'}';
  }

  // ---------------- 명세서 보관함 (12/12) ----------------
  /// 입고 기록의 명세서 사진 칸 이름 (승인 시각 밀리초). 사진은 이 휴대폰에만 있음 (Firestore에는 입고 기록만)
  static String archiveSlot(IntakeRecord r) => 'archive_${r.time.millisecondsSinceEpoch}';

  /// 입고 기록의 명세서 사진 (없거나 다른 휴대폰에서 찍었으면 null)
  String? archivePhoto(IntakeRecord r) => photos[archiveSlot(r)];

  /// 명세서 줄 수량 글자: "2병", 단위를 못 읽었으면 "2 × 1L"
  static String lineAmountText(ReceiptLine l, num n) => l.stockMode
      ? lineQtyText(l, n)
      : l.unitLabel.isEmpty && l.basePerPack != 1
          ? '${fmt(n)} × ${l.spec.isNotEmpty ? l.spec : '${fmt(l.basePerPack)}${l.baseUnit}'}'
          : '${fmt(n)}${l.unitText}';

  /// 명세서 금액 합계 (덤·서비스 빼고): (금액, 덤인지) 목록
  static int invoiceAmount(Iterable<(int, bool)> lines) => lines.fold(0, (a, x) => x.$2 || x.$1 <= 0 ? a : a + x.$1);

  /// 명세서 사진을 보관함 칸으로: 입고 탭 사진은 칸만 옮기고(새 입고 때 지워지지 않게), 초기 등록 사진은 앱 폴더로 복사
  void _archivePhoto(IntakeRecord rec, String path, {bool copy = false}) {
    final slot = archiveSlot(rec);
    photos = {...photos, slot: path};
    if (kIsWeb) return;
    final Future<String?> job = copy ? PhotoStore.save(slot, path) : PhotoStore.moveSlot('invoice', slot);
    job.then((p) {
      if (p != null && p != path) {
        photos = {...photos, slot: p};
        notifyListeners();
      }
    }).catchError((Object e) {
      debugPrint('명세서 보관 실패: $e');
    });
  }

  // ---------------- 입고 예정 명세표 ----------------
  /// 이 거래처의 입고 예정 명세표를 처리 완료로 (입고 예정 목록에서 뺌).
  /// 같은 거래처에 입고 예정이 여러 건이면 이번에 받은 품목([itemIds])이 가장 많이 겹치는 건 (12/12: 월 채소·금 육류)
  void _completeExpected(Supplier? sup, String supName, [List<String> itemIds = const []]) {
    final key = normalizeStoreName(sup?.name ?? supName);
    var i = -1, best = -1;
    for (final (j, e) in expectedDeliveries.indexed) {
      if (!((sup != null && e.supplierId == sup.id) || normalizeStoreName(e.supplier) == key)) continue;
      final hit = e.lines.where((l) => itemIds.contains(l.itemId)).length;
      if (hit > best) (i, best) = (j, hit);
    }
    if (i < 0) return;
    expectedDeliveries = [...expectedDeliveries]..removeAt(i);
    final list = expectedDeliveries;
    _save((r) => r.saveExpected(list));
  }

  String supplierName(String id) {
    for (final x in suppliers) {
      if (x.id == id) return x.name;
    }
    return '';
  }

  /// 이번 명세표(제외하지 않은 줄)에 있는 품목인지
  bool onInvoice(String itemId) => receipt.activeLines.any((l) => l.itemId == itemId);

  // ---------------- 재고 ----------------
  List<Item> get visibleItems {
    final list = items.where((x) {
      final passFilter = stockFilter == 'low'
          ? x.isLow
          : stockFilter == 'need'
              ? !isItemComplete(x)
          : stockFilter == 'all'
              ? true
              : x.storage == stockFilter;
      return passFilter && (stockSearch.isEmpty || x.name.contains(stockSearch));
    }).toList();
    list.sort((a, b) {
      if (stockSort == 'qty') {
        final c = qtyDesc ? b.qty.compareTo(a.qty) : a.qty.compareTo(b.qty);
        if (c != 0) return c;
      }
      return a.name.compareTo(b.name);
    });
    return list;
  }

  void openItem(String id) {
    tab = tabStock;
    selectedItemId = id;
    notifyListeners();
  }

  void closeItem() {
    selectedItemId = null;
    notifyListeners();
  }

  void setFilter(String f) {
    stockFilter = f;
    notifyListeners();
  }

  void setSearch(String s) {
    stockSearch = s.trim();
    notifyListeners();
  }

  void sortByName() {
    stockSort = 'name';
    notifyListeners();
  }

  void sortByQty() {
    qtyDesc = stockSort == 'qty' ? !qtyDesc : true;
    stockSort = 'qty';
    notifyListeners();
  }

  /// 품목 필수 정보 중 빠진 것 (비어 있으면 등록 완료)
  /// 안전재고(부족 알림) · 분류 · 보관 구분 · 레시피를 g/ml로 쓰는 '개' 품목의 개당 무게 · 자동 등록 확인
  List<String> missingInfo(Item x) {
    final out = <String>[];
    if (x.needsReview) out.add('자동 등록 확인');
    if (x.safe <= 0) out.add('안전재고');
    if (x.category.trim().isEmpty) out.add('분류');
    if (!storages.contains(x.storage)) out.add('보관 구분');
    if (x.unit == '개' && (x.unitWeightG ?? 0) <= 0) {
      final needsWeight = menus.any((m) => m.recipe.any((r) => r.itemId == x.id && r.unit != '개'));
      if (needsWeight) out.add('개당 무게');
    }
    return out;
  }

  bool isItemComplete(Item x) => missingInfo(x).isEmpty;

  /// 빠진 정보마다 무엇이 문제이고 어떻게 채우는지 (재고 목록·품목 상세 안내용)
  List<String> missingDetail(Item x) {
    final out = <String>[];
    for (final m in missingInfo(x)) {
      out.add(switch (m) {
        '자동 등록 확인' => '자동 등록 확인: 명세표에서 자동으로 만든 품목이에요. 아래 품목 설정을 확인하고 [저장]',
        '안전재고' => '안전재고: 0${x.unit}로 되어 있어요. 이 수량보다 적으면 부족으로 알려 줘요',
        '분류' => '분류: 비어 있어요 (농산물·축산물·가공식품 등)',
        '보관 구분' => '보관 구분: 상온·냉장·냉동·기타 중 하나를 골라 주세요',
        '개당 무게' => '개당 무게: ${[for (final mn in menus) if (mn.recipe.any((r) => r.itemId == x.id && r.unit != '개')) mn.name].join(', ')} 레시피가 g·ml로 써서 1개 무게(g)가 필요해요',
        _ => m,
      });
    }
    return out;
  }

  /// 이 이름으로 바꿀 수 있는지 (바꾸지는 않음): 비었거나 다른 품목과 이름이 같으면(띄어쓰기 무시) 오류 문구
  String? itemNameError(Item item, String name) {
    final key = name.replaceAll(RegExp(r'\s+'), '');
    if (key.isEmpty) return '품목명을 입력하세요.';
    if (items.any((x) => x.id != item.id && x.name.replaceAll(' ', '') == key)) return '같은 이름의 품목이 있습니다.';
    return null;
  }

  /// 품목 이름 바꾸기 (재고 관리 › 품목 설정, 12/12 밤). 문제가 있으면 오류 문구, 바꿨거나 그대로면 null.
  /// 메뉴 레시피 · 정기 발주 · 입고 예정 · 발주 문자는 품목ID로 이어져 있어 새 이름이 그대로 나옴.
  /// 지난 재고 변동 이력 · 명세서 보관함 글자는 그때 이름 그대로 둠.
  String? renameItem(Item item, String name) {
    final err = itemNameError(item, name);
    if (err != null) return err;
    name = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name == item.name) return null;
    item.name = name;
    _save((r) => r.upsertItems([item]));
    notifyListeners();
    return null;
  }

  String saveItemConfig(Item item, String safeText, String storage, String weightText, {String? category, String? supplierId}) {
    final safe = double.tryParse(safeText.trim());
    if (safe == null || safe < 0 || !storages.contains(storage)) return '보관 구분과 안전재고를 확인하세요.';
    double? weight;
    if (item.unit == '개' && weightText.trim().isNotEmpty) {
      weight = double.tryParse(weightText.trim());
      if (weight == null || weight < 0) return '개당 평균 무게를 확인하세요.';
    }
    item.safe = safe;
    item.storage = storage;
    if (category != null && category.trim().isNotEmpty) item.category = category.trim();
    if (supplierId != null) item.supplierId = supplierId; // '' = 거래처 미지정
    item.needsReview = false; // 사장님이 확인하고 저장함
    if (item.unit == '개') {
      final w = (weight == null || weight == 0) ? null : weight;
      if (w != item.unitWeightG) item.weightSource = w == null ? '' : '직접 입력';
      item.unitWeightG = w;
    }
    _save((r) => r.upsertItems([item]));
    notifyListeners();
    return '저장되었습니다.';
  }

  /// 입고·정산 예시에 쓰이는 기본 품목 (지우면 입고 검수·마감 정산 화면이 동작하지 않음)
  static const protectedItemIds = <String>{}; // 예전: 시연 기본 품목 삭제 금지

  /// 품목 추가. 문제가 있으면 오류 문구, 성공하면 null
  String? addItem({
    required String name,
    required String icon,
    required String category,
    required String unit,
    required String description,
    required String storage,
    required String safeText,
    required String qtyText,
    required String weightText,
    String supplierId = '',
  }) {
    name = name.trim();
    if (name.isEmpty) return '품목명을 입력하세요.';
    if (items.any((x) => x.name == name)) return '같은 이름의 품목이 있습니다.';
    final safe = double.tryParse(safeText.trim().isEmpty ? '0' : safeText.trim());
    final qty = double.tryParse(qtyText.trim().isEmpty ? '0' : qtyText.trim());
    if (safe == null || safe < 0) return '안전재고를 확인하세요.';
    if (qty == null || qty < 0) return '현재 재고를 확인하세요.';
    if (unit == '개' && qty != qty.roundToDouble()) return '개 단위 품목은 정수 수량으로 입력하세요.';
    double? weight;
    if (unit == '개' && weightText.trim().isNotEmpty) {
      weight = double.tryParse(weightText.trim());
      if (weight == null || weight < 0) return '개당 평균 무게를 확인하세요.';
    }
    final item = Item(
      id: 'item${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      icon: icon.trim().isEmpty ? '📦' : icon.trim(),
      unit: unit,
      qty: qty,
      safe: safe,
      storage: storage,
      lastReceived: '',
      unitWeightG: (weight == null || weight == 0) ? null : weight,
      description: description.trim().isEmpty ? '낱개' : description.trim(),
      category: category,
      weightSource: (weight == null || weight == 0) ? '' : '직접 입력',
      supplierId: supplierId,
    );
    items.add(item);
    _save((r) => r.upsertItems([item]));
    notifyListeners();
    return null;
  }

  /// 레시피에 쓰이는 품목ID 모음
  Set<String> get recipeItemIds => {for (final m in menus) for (final r in m.recipe) r.itemId};

  /// 지울 수 있는 품목인지 (기본 품목이 아니고 레시피에도 안 쓰임)
  bool canDeleteItem(String id) => !protectedItemIds.contains(id) && !recipeItemIds.contains(id);

  /// 여러 품목 한꺼번에 삭제. 지울 수 없는 품목은 건너뛰고, 지운 개수를 돌려준다.
  int deleteItems(Iterable<String> ids) {
    final targets = ids.where(canDeleteItem).toSet();
    if (targets.isEmpty) return 0;
    items.removeWhere((x) => targets.contains(x.id));
    history.removeWhere((h) => targets.contains(h.itemId));
    if (targets.contains(selectedItemId)) selectedItemId = null;
    _save((r) => r.deleteItems(targets));
    notifyListeners();
    return targets.length;
  }

  /// 품목 삭제. 지울 수 없으면 이유 문구, 성공하면 null
  String? deleteItem(String id) {
    if (protectedItemIds.contains(id)) return '입고·정산 예시에 쓰이는 기본 품목이라 삭제할 수 없어요.';
    for (final m in menus) {
      if (m.recipe.any((r) => r.itemId == id)) return '‘${m.name}’ 레시피에 쓰이고 있어요. 레시피에서 먼저 빼 주세요.';
    }
    items.removeWhere((x) => x.id == id);
    history.removeWhere((h) => h.itemId == id);
    if (selectedItemId == id) selectedItemId = null;
    _save((r) => r.deleteItem(id));
    notifyListeners();
    return null;
  }

  /// 관리자 보정. 성공하면 ok=true
  ({bool ok, String message}) applyAdjust(Item item, String mode, String qtyText, String reasonText, String pin) {
    if (pin != '1234') return (ok: false, message: 'PIN이 일치하지 않습니다.');
    final reason = reasonText.trim();
    if (reason.isEmpty) return (ok: false, message: '보정 사유를 입력하세요.');
    final n = double.tryParse(qtyText.trim());
    if (n == null || n < 0 || ((mode == 'add' || mode == 'subtract') && n <= 0)) {
      return (ok: false, message: '올바른 보정 수량을 입력하세요.');
    }
    final newAmount = mode == 'add'
        ? item.qty + n
        : mode == 'subtract'
            ? item.qty - n
            : n;
    if (newAmount < 0) return (ok: false, message: '재고는 음수가 될 수 없습니다.');
    if (item.unit == '개' && newAmount != newAmount.roundToDouble()) {
      return (ok: false, message: '개 단위 품목은 정수 수량으로 입력하세요.');
    }
    final before = item.qty;
    item.qty = newAmount;
    log(item.id, newAmount - before, '관리자 보정: $reason (${fmt(before)} → ${fmt(newAmount)}${item.unit})');
    _save((r) => r.upsertItems([item]));
    notifyListeners();
    return (ok: true, message: '보정되었습니다.');
  }

  // ---------------- 마감 정산 ----------------
  /// 레시피 단위를 재고 단위로 환산. 불가능하면 null
  double? toStockUnit(Item x, double qty, String unit) {
    if (qty.isNaN || qty < 0) return null;
    if (unit == x.unit) return qty;
    if (unit == 'kg' && x.unit == 'g') return qty * 1000;
    if (unit == 'g' && x.unit == 'kg') return qty / 1000;
    final w = x.unitWeightG ?? 0;
    if (x.unit == '개' && (unit == 'g' || unit == 'kg')) {
      final g = unit == 'kg' ? qty * 1000 : qty;
      return w > 0 ? g / w : null;
    }
    if (unit == '개' && (x.unit == 'g' || x.unit == 'kg')) {
      final g = qty * w;
      return w > 0 ? (x.unit == 'kg' ? g / 1000 : g) : null;
    }
    return null;
  }

  // ---------------- AI 챗봇 ----------------
  /// 답변 기다리는 중 (전송 버튼 막기)
  bool chatBusy = false;

  /// 질문 → AI(Gemini)가 [매장 데이터]를 근거로 답변. AI가 연결되지 않으면 이유만 안내.
  Future<void> ask(String question) async {
    final q = question.trim();
    if (q.isEmpty || chatBusy) return;
    chat.add(ChatMessage(fromUser: true, text: q));
    // ① 엉뚱한 질문은 AI에 보내지 않고 안내만 (매장 데이터도 밖으로 나가지 않음)
    if (!isStoreQuestion(q)) {
      _addAnswer(const ChatMessage(fromUser: false, text: offTopicReply, source: 'offtopic'));
      return;
    }
    // AI가 연결되지 않았으면 답변하지 않고 이유만 짧게 안내 (데이터·고정 답변 없음)
    final llm = LlmService.instance;
    if (!llm.isReady) {
      final why = switch (llm.status) {
        LlmStatus.checking => 'AI(Gemini)에 연결하는 중이에요. 잠시 후 다시 질문해 주세요.',
        LlmStatus.error => llm.errorMessage ?? 'AI에 연결하지 못했어요. 위에서 [다시 연결]을 눌러 주세요.',
        LlmStatus.ready => 'AI가 연결되지 않았어요.',
      };
      chat.add(ChatMessage(fromUser: false, text: why, source: 'offline'));
      if (chat.length > 22) chat.removeRange(0, chat.length - 22);
      notifyListeners();
      return;
    }
    // ③ 레시피·옵션 조정: 앱이 요청을 해석해 변경안을 보여 주고, 사장님이 [적용]을 눌러야 저장
    final change = _parseChange(q);
    if (change != null) {
      final (prop, problem) = change;
      chat.add(ChatMessage(
        fromUser: false,
        text: prop == null ? problem! : '${prop.summary}\n이대로 바꿀까요? [적용]을 누르면 저장돼요.',
        action: prop == null ? null : 'proposal',
        proposal: prop,
        source: 'data',
      ));
      if (chat.length > 22) chat.removeRange(0, chat.length - 22);
      notifyListeners();
      return;
    }
    // 재고 수량 · 판매 순위 · 재입고: 앱이 DB에서 값을 먼저 확인하고, AI는 그 값만으로 답함
    final intent = _chatIntent(q);
    final facts = intent == null ? null : _chatFacts(intent, q);
    if (facts != null && facts.missing != null) {
      // 필요한 데이터가 없으면 AI에게 넘기지 않고 무엇이 없는지만 안내 (지어낸 답 방지)
      _addAnswer(ChatMessage(fromUser: false, text: facts.missing!, source: 'nodata'));
      return;
    }
    final wantsRestock = intent == 'restock' || q.contains('재입고') || q.contains('문자') || q.contains('주문');
    chatBusy = true;
    chat.add(const ChatMessage(fromUser: false, text: '답변을 만드는 중이에요…', source: 'ai'));
    notifyListeners();
    String? out;
    try {
      out = facts == null ? await llm.answer(q, llmStoreData()) : await llm.answerFacts(q, facts.facts, facts.guide);
    } catch (_) {
      out = null;
    }
    chat.removeLast(); // '만드는 중' 말풍선 지우기
    chatBusy = false;
    final answer = (out ?? '').trim();
    final grounding = facts?.facts ?? llmStoreData();
    final String source;
    final String text;
    final problem = answer.isEmpty ? null : checkAiAnswer(answer, grounding);
    // 등록 안 된 이름을 콕 집어 물은 재고 질문 ("김치찌개 재고")
    final cq = _normalizeQuestion(q);
    final named = intent == 'stock' && _itemIn(cq) == null && _menuIn(cq) == null ? chatSubject(q) : '';
    if (answer.contains('UNREGISTERED')) {
      source = 'nodata';
      text = unregisteredReply(named);
    } else if (answer.isEmpty) {
      source = 'fail';
      text = 'AI 답변을 만들지 못했어요. 다시 질문해 주세요.';
    } else if (answer.contains('OFF_TOPIC')) {
      // ② AI가 재고·매장과 관련 없는 질문이라고 판정
      source = 'offtopic';
      text = offTopicReply;
    } else if (!_grounded(answer, grounding)) {
      // ③ AI가 데이터에 없는 숫자를 말하면 보여 주지 않음
      source = 'unverified';
      text = 'AI 답변에 매장 데이터에 없는 숫자가 있어 보여 드리지 않았어요.${facts == null ? ' 다시 질문해 주세요.' : ' 아래 매장 데이터를 확인해 주세요.'}';
    } else if (problem != null) {
      // ③ 앱이 하지 않은 일을 했다고 하거나, 매장에 없는 품목을 말하면 보여 주지 않음
      source = 'unverified';
      text = problem;
    } else {
      source = 'ai';
      text = answer;
    }
    _addAnswer(ChatMessage(
      fromUser: false,
      text: text,
      action: wantsRestock && lowItems.isNotEmpty ? 'restock' : null,
      source: source,
      // 이름을 콕 집어 물었는데 AI 답이 없거나 걸러졌으면 전체 품목 목록을 붙이지 않음
      detail: source == 'nodata' || (named.isNotEmpty && source != 'ai') ? null : facts?.detail,
    ));
  }

  // ---------------- 챗봇 엉뚱한 질문·답변 거르기 ----------------
  static const offTopicReply = '픽고 AI는 우리 가게 재고·입고·발주·판매·메뉴 원가 질문에만 답해요.\n'
      '예: "생크림 재고 얼마나 남았어?", "오늘 발주할 품목 알려줘", "크림파스타 원가는?"';

  /// 재고·매장 관련 단어 (띄어쓰기를 뺀 질문에서 찾음)
  static final _storeWords = RegExp(
      r'재고|입고|출고|발주|주문|거래처|납품|명세|단가|가격|원가|마진|시세|메뉴|레시피|재료|식자재|판매|매출|팔|폐기|버렸|버린|유통기한|'
      r'소진|부족|안전재고|보관|냉장|냉동|상온|품목|수량|개수|몇개|남았|남은|사용량|소모|배달|용기|POS|포스|정산|마감|가게|매장|'
      r'할일|해야|박스|kg|키로|그램|리터|옵션|비용|지출|얼마',
      caseSensitive: false);

  /// 우리 가게 재고·매장과 관련 있는 질문인지 (관련 단어 또는 등록한 품목·메뉴·거래처 이름이 들어 있음)
  bool isStoreQuestion(String q) {
    final c = _normalizeQuestion(q);
    if (_storeWords.hasMatch(c) || _chatIntent(q) != null || _itemIn(c) != null) return true;
    final names = [for (final m in menus) m.name, for (final x in suppliers) x.name];
    return names.any((n) {
      final k = n.replaceAll(RegExp(r'\s+'), '');
      return k.length >= 2 && c.contains(k);
    });
  }

  /// 앱이 하지 않은 일을 했다고 말하는 표현 (문자·주문·저장은 사장님이 버튼을 눌러야 함)
  static final _actionClaims = RegExp(r'보냈|발송했|주문했|발주했|주문완료|발주완료|저장했|바꿨|바꾸었|변경했|적용했|등록했|삭제했|처리했');

  /// 흔한 식재료 이름: AI 답에 나왔는데 매장 데이터에 없으면 지어낸 품목으로 봄
  static const _foodWords = [
    '토마토', '양파', '감자', '고구마', '당근', '바질', '상추', '양상추', '루꼴라', '시금치', '깻잎', '레몬', '라임', '올리브',
    '치즈', '우유', '생크림', '버터', '달걀', '계란', '소고기', '돼지고기', '삼겹살', '목살', '닭고기', '닭가슴살', '새우', '연어',
    '참치', '오징어', '고등어', '조개', '홍합', '설탕', '소금', '후추', '간장', '된장', '고추장', '식초', '마늘', '생강', '양배추',
    '배추', '파스타', '스파게티', '밀가루', '빵가루', '베이컨', '소시지', '김치', '두부', '버섯', '고추', '대파', '쪽파', '오이',
    '애호박', '가지', '브로콜리', '파프리카', '옥수수', '아보카도', '딸기', '바나나', '사과', '오렌지', '케첩', '마요네즈',
    '식용유', '참기름', '들기름', '어묵',
  ];
  static const _sameFood = {'계란': '달걀', '달걀': '계란'};

  /// AI 답 검사: 문제가 있으면 보여 주지 않을 이유, 괜찮으면 null.
  /// (숫자 검사는 [_grounded]) 앱이 하지 않은 일을 했다고 함 / 매장 데이터에 없는 식재료 이름
  static String? checkAiAnswer(String answer, String grounding) {
    final a = answer.replaceAll(RegExp(r'\s+'), '');
    if (_actionClaims.hasMatch(a)) {
      return 'AI 답변에 앱이 하지 않은 일(주문·문자·저장 등)이 들어 있어 보여 드리지 않았어요. 다시 질문해 주세요.';
    }
    final g = grounding.replaceAll(RegExp(r'\s+'), '');
    for (final w in _foodWords) {
      if (!a.contains(w) || g.contains(w)) continue;
      final same = _sameFood[w];
      if (same != null && g.contains(same)) continue;
      return 'AI 답변에 매장에 없는 품목(‘$w’)이 들어 있어 보여 드리지 않았어요. 다시 질문해 주세요.';
    }
    return null;
  }

  void _addAnswer(ChatMessage m) {
    chat.add(m);
    if (chat.length > 22) chat.removeRange(0, chat.length - 22);
    notifyListeners();
  }

  static final _restockWords = RegExp(r'재입고|부족|모자라|떨어진|떨어질|떨어져|주문해야|주문할|발주|채워야|사야|살거|살것|바닥');
  static final _salesWords = RegExp(r'팔린|팔려|팔리|팔렸|팔았|판매|인기|매출|많이나간|많이나가|잘나간|잘나가|베스트|1등|일등|순위|배달|홀');
  static final _stockWords = RegExp(r'재고|수량|몇개|남았|남은|품목|현황|얼마나있|보유');

  // 12/13: "김치찌개 재고"처럼 등록 안 된 이름을 물으면 전체 품목을 늘어놓지 않고 "등록되지 않은 품목"이라고만 답함
  static final _subjectFiller = RegExp(
      r'알려주세요|보여주세요|알려줘|보여줘|말해줘|해주세요|주세요|해줘|얼마나|어떻게|있나요|있는지|인가요|되나요|현재|지금|오늘|전체|전부|모든|모두|우리|가게|매장|식당|확인|얼마|어때|어떤|무엇|있어|있나|있니|목록|리스트|상태|상황|재료|식자재|개수|갯수|개야|개나|가지|종류|조회|요약|정리|체크|충분|많이|뭐가|알려|보여');

  /// 재고 질문에서 "재고·몇 개·알려줘" 같은 말을 빼고 남은 이름 ("김치찌개 재고" → "김치찌개"). 없으면 ''
  @visibleForTesting
  static String chatSubject(String q) {
    final out = <String>[];
    for (final word in q.split(RegExp(r'\s+'))) {
      var t = _normalizeQuestion(word)
          .replaceAll(RegExp(r'[^0-9A-Za-z가-힣]'), '')
          .replaceAll(_stockWords, '')
          .replaceAll(_subjectFiller, '');
      final m = RegExp(r'^(.{2,})(은|는|을|를|의)$').firstMatch(t);
      if (m != null) t = m.group(1)!;
      if (t.length >= 2) out.add(t);
    }
    return out.join(' ');
  }

  /// "'김치찌개'는 등록되지 않은 품목이라 …" (받침에 따라 은/는)
  @visibleForTesting
  static String unregisteredReply(String name) {
    if (name.isEmpty) return '등록되지 않은 품목이라 재고를 조회할 수 없어요. 재고 탭에 등록된 품목만 알려 드려요.';
    final last = name.codeUnitAt(name.length - 1);
    final hasFinal = last >= 0xAC00 && last <= 0xD7A3 && (last - 0xAC00) % 28 != 0;
    return "'$name'${hasFinal ? '은' : '는'} 등록되지 않은 품목이라 재고를 조회할 수 없어요. 재고 탭에 등록된 품목만 알려 드려요.";
  }

  /// 질문에 들어간 판매 메뉴 (긴 이름 우선)
  SaleMenu? _menuIn(String compact) {
    SaleMenu? best;
    var len = 0;
    for (final m in menus) {
      final n = m.name.replaceAll(RegExp(r'\s+'), '');
      if (n.length >= 2 && n.length > len && compact.contains(n)) {
        best = m;
        len = n.length;
      }
    }
    return best;
  }

  /// 오타·줄임말을 같은 뜻으로 ("재구" → 재고, "재입" → 재입고, "재구매" → 재입고)
  static String _normalizeQuestion(String q) => q
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('재구매', '재입고')
      .replaceAll('재구', '재고')
      .replaceAll(RegExp(r'재입(?!고)'), '재입고');

  /// 핵심 질문 종류: 'restock' 재입고 필요 재료 / 'sales' 많이 팔린 메뉴 / 'stock' 재고 수량. 그 밖이면 null
  /// 질문에 등록 품목 이름이 있으면 그 이름을 빼고 판단 ("배달용기 재고"가 판매 질문으로 잡히지 않게)
  String? _chatIntent(String q) {
    final c = _normalizeQuestion(q);
    final item = _itemIn(c);
    var rest = c;
    if (item != null) {
      final full = item.name.replaceAll(RegExp(r'\s+'), '');
      rest = rest.replaceAll(full, '').replaceAll(_coreName(full), '');
    }
    if (_restockWords.hasMatch(rest)) return 'restock';
    if (_salesWords.hasMatch(rest)) return 'sales';
    if (item != null || _stockWords.hasMatch(rest)) return 'stock';
    return null;
  }

  /// 질문 종류별로 DB에서 확인한 값. missing이 있으면 답에 필요한 데이터가 없는 것
  ({String facts, String detail, String guide, String? missing}) _chatFacts(String intent, String q) {
    if ((intent == 'stock' || intent == 'restock') && items.isEmpty) {
      return (facts: '', detail: '', guide: '', missing: '등록된 품목이 없어 재고를 알려 드릴 수 없어요. 재고 탭에서 품목을 추가하거나 입고 검수로 먼저 등록해 주세요.');
    }
    String line(Item x) =>
        '${x.name}: 현재 ${fmt(x.qty)}${x.unit}, 안전재고 ${fmt(x.safe)}${x.unit}, ${x.isLow ? '부족' : '충분'}';

    if (intent == 'stock') {
      final c = _normalizeQuestion(q);
      final one = _itemIn(c);
      // 메뉴 이름으로 물으면 ("토마토 샐러드 재고") 그 메뉴에 들어가는 재료만
      final menu = _menuIn(c);
      if (menu != null && (one == null || !c.contains(one.name.replaceAll(RegExp(r'\s+'), '')))) {
        final used = [for (final r in menu.recipe) itemById(r.itemId)].whereType<Item>().toList();
        if (used.isEmpty) {
          return (facts: '', detail: '', guide: '', missing: "'${menu.name}' 메뉴에 등록된 재료가 없어 재고를 알려 드릴 수 없어요.");
        }
        final f = '메뉴: ${menu.name}\n${[for (final x in used) '· ${line(x)}'].join('\n')}';
        return (facts: f, detail: f, guide: '이 메뉴에 들어가는 재료 중 부족한 재료(이름)가 있는지 1~2문장으로 답해. 재료를 하나씩 나열하지 마.', missing: null);
      }
      if (one != null) {
        final f = [
          line(one),
          '명세서 입고일: ${one.lastReceived.isEmpty ? '기록 없음' : one.lastReceived}',
          '실제 처리일: ${lastProcessed(one.id) ?? '기록 없음'}',
          if (depletionText(one.id) != null) '소진 예상: ${depletionText(one.id)}',
        ].join('\n');
        return (facts: f, detail: f, guide: '이 품목의 현재 재고와 안전재고, 부족 여부를 1~2문장으로 답해.', missing: null);
      }
      final low = lowItems;
      final list = [for (final x in items) '· ${line(x)}'].join('\n');
      final f = '등록 품목 수: ${items.length}개\n'
          '부족 품목 수: ${low.length}개${low.isEmpty ? '' : ' (${low.map((x) => x.name).join(', ')})'}\n$list';
      return (
        facts: f,
        detail: list,
        guide: chatSubject(q).isEmpty
            ? '등록 품목 수와 부족 품목(이름)을 2문장으로 요약해. 품목별 수량은 화면에 따로 표시되니 하나씩 나열하지 마.'
            : '질문이 특정 품목이나 음식 하나의 재고를 묻는데 그 이름이 [확인된 데이터]에 없으면, 다른 말 없이 UNREGISTERED 한 단어만 써. '
                '전체 재고를 묻는 질문일 때만 등록 품목 수와 부족 품목(이름)을 2문장으로 요약해.',
        missing: null,
      );
    }

    if (intent == 'sales') {
      final (date, rows) = posSales();
      if (rows.isEmpty) {
        return (
          facts: '', detail: '', guide: '',
          missing: '최근 7일 POS 주문 기록이 없어 판매 순위를 알 수 없어요. POS에서 주문이 들어오면 알려 드릴게요.',
        );
      }
      final byTotal = [...rows]..sort((a, b) => (b.$2 + b.$3).compareTo(a.$2 + a.$3));
      final byHall = [...rows]..sort((a, b) => b.$2.compareTo(a.$2));
      final byDel = [...rows]..sort((a, b) => b.$3.compareTo(a.$3));
      final hallSum = rows.fold<int>(0, (s, r) => s + r.$2);
      final delSum = rows.fold<int>(0, (s, r) => s + r.$3);
      final t = byTotal.first, h = byHall.first, d = byDel.first;
      final f = [
        '판매 기준: $date',
        '전체 판매 1위: ${t.$1} 합계 ${t.$2 + t.$3}개 (홀 ${t.$2}개, 배달 ${t.$3}개)',
        hallSum == 0 ? '홀 판매: 없음' : '홀 판매 1위: ${h.$1} ${h.$2}개 (홀 전체 $hallSum개)',
        delSum == 0 ? '배달 판매: 없음' : '배달 판매 1위: ${d.$1} ${d.$3}개 (배달 전체 $delSum개)',
      ].join('\n');
      final detail = [
        '판매 기준 $date',
        for (final (i, r) in byTotal.take(5).indexed) '${i + 1}. ${r.$1} ${r.$2 + r.$3}개 (홀 ${r.$2} · 배달 ${r.$3})',
      ].join('\n');
      return (facts: f, detail: detail, guide: '전체 1위, 홀 1위, 배달 1위를 2~3문장으로 답해.', missing: null);
    }

    // restock
    final low = lowItems;
    if (low.isEmpty) {
      final f = '안전재고보다 적은 품목: 없음 (등록 품목 ${items.length}개 모두 충분)';
      return (facts: f, detail: '', guide: '재입고가 필요한 재료가 없다고 1문장으로 답해.', missing: null);
    }
    final rows = [
      for (final x in low)
        '· ${x.name}: 현재 ${fmt(x.qty)}${x.unit}, 안전재고 ${fmt(x.safe)}${x.unit}, 부족분 ${fmt(x.safe - x.qty)}${x.unit}, '
            '거래처 ${supplierOfItem(x.id)?.name ?? '미지정'}${depletionText(x.id) == null ? '' : ', ${depletionText(x.id)}'}',
    ].join('\n');
    final f = '재입고 필요 품목 수: ${low.length}개\n$rows';
    return (
      facts: f,
      detail: rows,
      guide: '재입고가 필요한 재료 이름과 부족분을 2~3문장으로 답하고, 마지막에 "아래 [재입고 문자 만들기]를 눌러 주세요"라고 덧붙여.',
      missing: null,
    );
  }

  /// POS 주문으로 판매된 메뉴별 수량: (기준, [(메뉴, 홀, 배달)])
  /// 오늘 주문이 있으면 오늘, 없으면 최근 7일. 재고이력의 사유 'POS 주문 #번호 (홀|배달) · 메뉴 2 · 메뉴 1'에서 셈 (주문마다 한 번)
  (String, List<(String, int, int)>) posSales() {
    final now = DateTime.now();
    bool isToday(DateTime t) => t.year == now.year && t.month == now.month && t.day == now.day;
    final pos = history.where((h) => h.kind == '판매' && h.reason.startsWith('POS 주문 #'));
    final today = pos.where((h) => isToday(h.time)).toList();
    final use = today.isNotEmpty ? today : pos.where((h) => h.time.isAfter(now.subtract(const Duration(days: 7)))).toList();
    final seen = <String>{};
    final m = <String, (int, int)>{};
    for (final h in use) {
      final parts = h.reason.split(' · ');
      if (!seen.add('${ymd(h.time)}|${parts.first}')) continue; // 같은 주문의 다른 재료 기록은 건너뜀
      final hall = parts.first.contains('(홀)');
      for (final p in parts.skip(1)) {
        final mm = RegExp(r'^(.+?)\s+(\d+)(?:\s+\(.*\))?$').firstMatch(p.trim()); // 12/13: "메뉴 1 (재료변경)"도
        if (mm == null) continue;
        final n = int.parse(mm.group(2)!);
        final cur = m[mm.group(1)!] ?? (0, 0);
        m[mm.group(1)!] = hall ? (cur.$1 + n, cur.$2) : (cur.$1, cur.$2 + n);
      }
    }
    final label = today.isNotEmpty ? '오늘 (${now.month}/${now.day})' : '최근 7일';
    return (label, [for (final e in m.entries) (e.key, e.value.$1, e.value.$2)]);
  }

  /// 12/13: 고른 기간(날짜 [from] ~ [to], 끝날 포함)의 POS 주문 수 · 메뉴별 판매 (메뉴, 홀, 배달) — 통계 기록 판매·입고 탭
  /// 재고이력 사유 'POS 주문 #번호 (홀|배달) · 메뉴 2 · 메뉴 1 (재료변경)'에서 셈 (주문마다 한 번)
  ({int orders, List<(String, int, int)> rows}) posSalesBetween(DateTime from, DateTime to) {
    final a = DateTime(from.year, from.month, from.day);
    final b = DateTime(to.year, to.month, to.day + 1);
    final seen = <String>{};
    final m = <String, (int, int)>{};
    for (final h in history) {
      if (h.kind != '판매' || !h.reason.startsWith('POS 주문 #') || h.time.isBefore(a) || !h.time.isBefore(b)) continue;
      final parts = h.reason.split(' · ');
      if (!seen.add('${ymd(h.time)}|${parts.first}')) continue; // 같은 주문의 다른 재료 기록은 건너뜀
      final hall = parts.first.contains('(홀)');
      for (final p in parts.skip(1)) {
        final mm = RegExp(r'^(.+?)\s+(\d+)(?:\s+\(.*\))?$').firstMatch(p.trim());
        if (mm == null) continue;
        final n = int.parse(mm.group(2)!);
        final cur = m[mm.group(1)!] ?? (0, 0);
        m[mm.group(1)!] = hall ? (cur.$1 + n, cur.$2) : (cur.$1, cur.$2 + n);
      }
    }
    return (orders: seen.length, rows: [for (final e in m.entries) (e.key, e.value.$1, e.value.$2)]);
  }

  /// AI 답의 숫자가 모두 근거 데이터에 있는지 (순위 1~5는 허용)
  static bool _grounded(String answer, String facts) {
    final re = RegExp(r'\d+(?:\.\d+)?');
    final allowed = <double>{1, 2, 3, 4, 5};
    for (final m in re.allMatches(facts.replaceAll(',', ''))) {
      allowed.add(double.parse(m.group(0)!));
    }
    for (final m in re.allMatches(answer.replaceAll(',', ''))) {
      if (!allowed.contains(double.parse(m.group(0)!))) return false;
    }
    return true;
  }

  // ---------------- 챗봇 ③ 레시피·옵션 조정 ----------------
  static final _changeWords = RegExp(r'바꿔|바꾸|변경|수정|늘려|줄여|추가|넣어|빼\s*줘|빼\s*주|빼\s*고|빼\s*자|제외|삭제|으로\s*해|로\s*해|설정|처리');

  /// "완숙토마토" → "토마토", "레몬즙 원액" → "레몬즙"
  static String _coreName(String n) {
    for (final w in ['완숙', '국산', '수입', '특']) {
      if (n.startsWith(w) && n.length > w.length + 1) return n.substring(w.length);
    }
    if (n.endsWith('원액') && n.length > 3) return n.substring(0, n.length - 2);
    return n;
  }

  /// 글에 들어간 품목 (긴 이름 우선, 없으면 핵심 이름으로)
  Item? _itemIn(String compact, {Iterable<Item>? among}) {
    final list = (among ?? items).toList();
    Item? best;
    var len = 0;
    for (final x in list) {
      final n = x.name.replaceAll(RegExp(r'\s+'), '');
      if (n.length > len && compact.contains(n)) {
        best = x;
        len = n.length;
      }
    }
    if (best != null) return best;
    for (final x in list) {
      final c = _coreName(x.name.replaceAll(RegExp(r'\s+'), ''));
      if (c.length >= 2 && c.length > len && compact.contains(c)) {
        best = x;
        len = c.length;
      }
    }
    return best;
  }

  /// 레시피·옵션 변경 요청이면 (변경안, 안내 문구). 변경 요청이 아니면 null
  (ChatProposal?, String?)? _parseChange(String q) {
    if (!_changeWords.hasMatch(q)) return null;
    final compact = q.replaceAll(RegExp(r'\s+'), '');
    const help = '예: ‘토마토 샐러드 토마토 3개로 바꿔 줘’, ‘토마토 샐러드에 바질 5g 추가해 줘’, ‘양파 빼기 옵션은 양파 차감 안 하게 해 줘’';

    // ① 옵션 처리 방법 ("양파 빼기 옵션은 …")
    String? option;
    var optLen = 0;
    for (final o in optionRules.keys) {
      final c = o.replaceAll(RegExp(r'\s+'), '');
      if (c.length > optLen && compact.contains(c)) {
        option = o;
        optLen = c.length;
      }
    }
    option ??= RegExp(r'([가-힣A-Za-z]+\s*(?:빼기|추가|곱빼기|많이|적게))\s*옵션').firstMatch(q)?.group(1)?.trim();
    if (option != null || compact.contains('옵션')) {
      if (option == null) return (null, '어떤 옵션인지 알려 주세요. $help');
      final rest = compact.replaceFirst(option.replaceAll(RegExp(r'\s+'), ''), '');
      final noEffect = RegExp(r'영향없|무시|그대로|상관없').hasMatch(compact);
      final target = noEffect ? null : (_itemIn(rest) ?? _itemIn(option.replaceAll(RegExp(r'\s+'), '')));
      if (!noEffect && target == null) return (null, '‘$option’ 옵션일 때 어떤 재료를 차감하지 않을지 알려 주세요. (재고에 영향이 없으면 ‘영향 없음’이라고 해 주세요)');
      final now = optionRules[option];
      final itemId = target?.id ?? '';
      if (now == itemId) return (null, '‘$option’ 옵션은 이미 그렇게 설정되어 있어요.');
      return (
        ChatProposal(
          kind: 'option',
          option: option,
          itemId: itemId,
          summary: '‘$option’ 옵션: ${target == null ? '재고에 영향 없음' : '${target.name}은(는) 차감하지 않음'}'
              '${now == null ? '' : ' (지금: ${now.isEmpty ? '재고에 영향 없음' : '${itemById(now)?.name ?? now} 차감 안 함'})'}',
        ),
        null,
      );
    }

    // ② 레시피 (메뉴 이름이 들어 있어야 함)
    SaleMenu? menu;
    var menuKey = '';
    for (final m in menus) {
      for (final n in [m.name, ...m.aliases]) {
        final c = n.replaceAll(RegExp(r'\s+'), '');
        if (c.length > menuKey.length && compact.contains(c)) {
          menu = m;
          menuKey = c;
        }
      }
    }
    if (menu == null) {
      if (compact.contains('레시피')) return (null, '어느 메뉴의 레시피인지 알려 주세요. $help');
      return null; // 레시피 이야기가 아님 → 일반 답변
    }
    final rest = compact.replaceFirst(menuKey, '');
    final inRecipe = [for (final r in menu.recipe) if (itemById(r.itemId) != null) itemById(r.itemId)!];
    final item = _itemIn(rest, among: inRecipe) ?? _itemIn(rest);
    if (item == null) return (null, '‘${menu.name}’의 어떤 재료를 바꿀지 알려 주세요. $help');
    final row = menu.recipe.where((r) => r.itemId == item.id).firstOrNull;
    final remove = RegExp(r'빼줘|빼주|빼고|빼자|제외|삭제|없애').hasMatch(rest);
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*(개|g|그램|kg|키로|ml|밀리|l|리터)?', caseSensitive: false).firstMatch(rest);
    if (remove && m == null) {
      if (row == null) return (null, '‘${menu.name}’ 레시피에 ${item.name}이(가) 없어요.');
      if (menu.recipe.length <= 1) return (null, '재료가 하나뿐이라 뺄 수 없어요. 메뉴·레시피 화면에서 고쳐 주세요.');
      return (
        ChatProposal(kind: 'recipe_remove', menuId: menu.id, itemId: item.id, summary: '‘${menu.name}’ 레시피에서 ${item.name} 빼기 (지금 ${fmt(row.qty)}${row.unit})'),
        null,
      );
    }
    if (m == null) return (null, '얼마로 바꿀지 숫자와 단위를 함께 알려 주세요. $help');
    final qty = double.parse(m.group(1)!);
    var unit = switch ((m.group(2) ?? '').toLowerCase()) {
      '개' => '개',
      'g' || '그램' => 'g',
      'kg' || '키로' => 'kg',
      'ml' || '밀리' => 'ml',
      'l' || '리터' => 'ml',
      _ => row?.unit ?? (units.contains(item.unit) ? item.unit : '개'),
    };
    final q2 = (m.group(2) ?? '').toLowerCase() == 'l' || m.group(2) == '리터' ? qty * 1000 : qty;
    if (q2 <= 0 || q2 > 100000) return (null, '수량을 0보다 크게 알려 주세요.');
    if (!units.contains(unit)) unit = '개';
    if (toStockUnit(item, q2, unit) == null) {
      return (null, '${item.name}은(는) ${item.unit} 단위 품목이라 $unit(으)로 환산할 수 없어요. ${item.unit} 단위로 말해 주세요.');
    }
    if (row == null) {
      return (
        ChatProposal(kind: 'recipe_add', menuId: menu.id, itemId: item.id, qty: q2, unit: unit, summary: '‘${menu.name}’ 레시피에 ${item.name} ${fmt(q2)}$unit 추가 (1인분 기준)'),
        null,
      );
    }
    if (row.qty == q2 && row.unit == unit) return (null, '‘${menu.name}’의 ${item.name}은(는) 이미 ${fmt(q2)}$unit이에요.');
    return (
      ChatProposal(
        kind: 'recipe_set',
        menuId: menu.id,
        itemId: item.id,
        qty: q2,
        unit: unit,
        summary: '‘${menu.name}’ 레시피의 ${item.name}: ${fmt(row.qty)}${row.unit} → ${fmt(q2)}$unit (1인분 기준)',
      ),
      null,
    );
  }

  /// 챗봇 변경안 [적용]
  String applyProposal(ChatProposal p) {
    if (p.applied != null) return p.applied! ? '이미 적용했어요.' : '취소한 제안이에요.';
    if (p.kind == 'option') {
      if (p.itemId.isNotEmpty && itemById(p.itemId) == null) return '품목을 찾을 수 없어요.';
      setOptionRule(p.option, p.itemId);
    } else {
      final m = menuById(p.menuId);
      if (m == null) return '메뉴를 찾을 수 없어요.';
      final rows = m.copy().recipe;
      switch (p.kind) {
        case 'recipe_set':
          for (final r in rows) {
            if (r.itemId == p.itemId) {
              r.qty = p.qty;
              r.unit = p.unit;
            }
          }
        case 'recipe_add':
          rows.add(RecipeRow(id: 'r${DateTime.now().millisecondsSinceEpoch}', itemId: p.itemId, qty: p.qty, unit: p.unit));
        case 'recipe_remove':
          rows.removeWhere((r) => r.itemId == p.itemId);
      }
      final err = saveMenu(m.id, m.name, m.posAlias, rows, m.price);
      if (err != null) return err;
    }
    p.applied = true;
    notifyListeners();
    return '적용했어요. 다음 마감 정산부터 반영돼요.';
  }

  void rejectProposal(ChatProposal p) {
    if (p.applied != null) return;
    p.applied = false;
    notifyListeners();
  }

  /// AI에게 넘기는 매장 데이터 (숫자는 모두 여기서만 나옴)
  String llmStoreData() {
    final b = StringBuffer();
    final now = DateTime.now();
    b.writeln('오늘: ${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}');
    b.writeln('매장: ${member?.storeName ?? ''}');
    b.writeln('품목 재고 (이름: 현재 재고 / 안전재고 / 상태):');
    for (final x in items) {
      b.writeln('- ${x.name}: ${fmt(x.qty)}${x.unit} / ${fmt(x.safe)}${x.unit} / ${x.isLow ? '부족' : '충분'}${x.lastReceived.isEmpty ? '' : ' (명세서 입고일 ${x.lastReceived}, 실제 처리일 ${lastProcessed(x.id) ?? '-'})'}');
    }
    final low = lowItems;
    b.writeln('안전재고보다 적은 품목: ${low.isEmpty ? '없음' : low.map((x) => x.name).join(', ')}');
    // 소진 예상: 최근 7일 판매·폐기·추가 소모로 계산한 하루 평균 사용량 기준
    final rank = depletionRanking;
    if (rank.isEmpty) {
      b.writeln('소진 예상: 최근 7일 사용 기록 없음 (계산 불가)');
    } else {
      b.writeln('소진 예상 (빠른 순, 하루 평균 사용량 기준):');
      for (final (x, _) in rank.take(8)) {
        b.writeln('- ${x.name}: 하루 약 ${fmt(dailyUse(x.id)!)}${x.unit} 사용, ${depletionText(x.id)}');
      }
    }
    final usage = todayUsage;
    if (usage.isNotEmpty) {
      b.writeln('오늘 추가 소모·폐기:');
      for (final h in usage.take(8)) {
        b.writeln('- ${itemById(h.itemId)?.name ?? h.itemId} ${fmt(-h.delta)}${itemById(h.itemId)?.unit ?? ''} (${h.reason})');
      }
    }
    final (saleDate, done) = posSales();
    if (done.isEmpty) {
      b.writeln('최근 POS 판매 기록: 없음');
    } else {
      b.writeln('POS 판매 ($saleDate, 메뉴: 합계 / 홀 / 배달, 많이 팔린 순):');
      final sorted = [...done]..sort((a, c) => (c.$2 + c.$3).compareTo(a.$2 + a.$3));
      for (final (name, hall, del) in sorted) {
        b.writeln('- $name: ${hall + del}개 / $hall개 / $del개');
      }
    }
    if (optionRules.isNotEmpty) {
      b.writeln('옵션 처리 규칙:');
      optionRules.forEach((o, id) => b.writeln('- $o: ${id.isEmpty ? '재고에 영향 없음' : '${itemById(id)?.name ?? id} 차감 안 함'}'));
    }
    b.writeln('메뉴별 레시피 (1인분 사용량):');
    for (final m in menus) {
      final rows = m.recipe.map((r) => '${itemById(r.itemId)?.name ?? r.itemId} ${fmt(r.qty)}${r.unit}').join(', ');
      b.writeln('- ${m.name}: $rows');
    }
    final recent = history.take(8).toList();
    if (recent.isNotEmpty) {
      b.writeln('최근 재고 변동 (최신순):');
      for (final h in recent) {
        b.writeln('- ${itemById(h.itemId)?.name ?? h.itemId} ${h.delta >= 0 ? '+' : ''}${fmt(h.delta)} (${h.reason})');
      }
    }
    return b.toString();
  }

  // ---------------- 설정 ----------------
  /// 거래처 저장. 문제가 있으면 오류 문구, 성공하면 null
  /// orderDays: 정기 발주 요일 (1=월 … 7=일). null이면 수정할 때 기존 값을 그대로 둠
  /// orderMinute: 정기 발주 시간 (자정부터 몇 분, 540 = 오전 9:00). null이면 수정할 때 기존 값, 새 거래처는 오전 9:00
  /// (orderDays·orderMinute는 '전체 품목' 정기 발주 1개로 저장하는 예전 방식)
  /// orderPlans: 정기 발주 묶음들 (12/12, 거래처 화면). 넘기면 위 두 값보다 먼저. 요일이 없는 묶음은 빼고 저장
  String? saveSupplier(
    String? editId,
    String name,
    String phone,
    String type, [
    String bizNumber = '',
    List<int>? orderDays,
    int? orderMinute,
    List<OrderPlan>? orderPlans,
  ]) {
    final days = orderDays == null ? null : ({...orderDays.where((d) => d >= 1 && d <= 7)}.toList()..sort());
    final minute = orderMinute?.clamp(0, 24 * 60 - 1);
    final plans = orderPlans == null
        ? null
        : [
            for (final p in orderPlans)
              if (p.days.any((d) => d >= 1 && d <= 7))
                p.copy()
                  ..name = p.name.trim()
                  ..days = ({...p.days.where((d) => d >= 1 && d <= 7)}.toList()..sort())
                  ..minute = p.minute.clamp(0, 24 * 60 - 1),
          ];
    name = name.trim();
    phone = phone.trim();
    type = type.trim();
    if (name.isEmpty || type.isEmpty) return '거래처 이름과 사업 분류를 입력하세요.';
    final bizDigits = bizNumber.replaceAll(RegExp(r'[^0-9]'), '');
    if (bizDigits.isNotEmpty && bizDigits.length != 10) return '사업자등록번호는 숫자 10자리예요. (예: 123-45-67890)';
    final biz = bizDigits.isEmpty ? '' : '${bizDigits.substring(0, 3)}-${bizDigits.substring(3, 5)}-${bizDigits.substring(5)}';
    if (suppliers.any((x) => x.id != editId && x.name == name)) return '같은 이름의 거래처가 있습니다.';
    if (editId != null) {
      for (final x in suppliers) {
        if (x.id == editId) {
          if (receipt.supplier == x.name) receipt.supplier = name;
          x
            ..name = name
            ..phone = phone
            ..businessType = type
            ..bizNumber = biz;
          if (plans != null) {
            x.orderPlans = plans;
          } else if (days != null) {
            // 예전 방식(요일만): 이 거래처 품목을 모두 고른 묶음 1개
            x.orderPlans = [
              if (days.isNotEmpty)
                OrderPlan(
                  id: x.orderPlans.isEmpty ? 'plan${DateTime.now().millisecondsSinceEpoch}' : x.orderPlans.first.id,
                  days: days,
                  minute: minute ?? x.orderMinute,
                  itemIds: [
                    for (final i in items)
                      if (i.supplierId == x.id) i.id,
                  ],
                ),
            ];
          } else if (minute != null) {
            for (final p in x.orderPlans) {
              p.minute = minute;
            }
          }
        }
      }
    } else {
      suppliers.add(
        Supplier(
          id: 'sup${DateTime.now().millisecondsSinceEpoch}',
          name: name,
          phone: phone,
          businessType: type,
          bizNumber: biz,
          orderDays: days,
          orderMinute: minute ?? Supplier.defaultOrderMinute,
          orderPlans: plans,
        ),
      );
    }
    _save((r) => r.upsertSuppliers(suppliers));
    notifyListeners();
    return null;
  }

  /// 정기 발주 묶음 하나 저장 (거래처 관리 › 정기 발주 탭). 문제가 있으면 오류 문구, 성공하면 null.
  /// 품목은 그 거래처에서 입고받은 품목만 남김. 같은 ID가 있으면 바꾸고, 없으면 추가
  String? saveOrderPlan(String supplierId, OrderPlan plan) {
    final sup = suppliers.where((x) => x.id == supplierId).firstOrNull;
    if (sup == null) return '거래처를 찾을 수 없어요.';
    final days = ({...plan.days.where((d) => d >= 1 && d <= 7)}.toList()..sort());
    if (days.isEmpty) return '요일을 골라 주세요.';
    final ids = [
      for (final x in items)
        if (x.supplierId == sup.id && plan.itemIds.contains(x.id)) x.id,
    ];
    if (ids.isEmpty) return '품목을 골라 주세요.';
    final p = OrderPlan(
      id: plan.id,
      name: plan.name.trim(),
      days: days,
      minute: plan.minute.clamp(0, 24 * 60 - 1),
      itemIds: ids,
      qty: {
        for (final id in ids)
          if ((plan.qty[id] ?? 0) > 0) id: plan.qty[id]!,
      },
    );
    final i = sup.orderPlans.indexWhere((x) => x.id == p.id);
    sup.orderPlans = [...sup.orderPlans];
    i < 0 ? sup.orderPlans.add(p) : sup.orderPlans[i] = p;
    _save((r) => r.upsertSuppliers(suppliers));
    notifyListeners();
    return null;
  }

  /// 정기 발주 묶음 하나 지우기
  void deleteOrderPlan(String supplierId, String planId) {
    final sup = suppliers.where((x) => x.id == supplierId).firstOrNull;
    if (sup == null) return;
    sup.orderPlans = [
      for (final p in sup.orderPlans)
        if (p.id != planId) p,
    ];
    _save((r) => r.upsertSuppliers(suppliers));
    notifyListeners();
  }

  /// 어느 정기 발주에도 없는 그 거래처 품목 (발주하기에서 직접 발주)
  List<Item> itemsOutsidePlans(Supplier sup) => [
        for (final x in items)
          if (x.supplierId == sup.id && !sup.orderPlans.any((p) => p.allItems || p.itemIds.contains(x.id))) x,
      ];

  void deleteSupplier(String id) {
    suppliers.removeWhere((x) => x.id == id);
    _save((r) => r.deleteSupplier(id));
    notifyListeners();
  }

  /// 메뉴 저장 (id가 null이면 새 메뉴 추가). 문제가 있으면 오류 문구, 성공하면 null
  /// [price] 판매가(원)는 선택. 비우면 null (원가만 보여 주고 마진율은 안 보여 줌)
  String? saveMenu(String? id, String name, String posAlias, List<RecipeRow> rows, [int? price]) {
    name = name.trim();
    if (price != null && price <= 0) price = null;
    final aliasList = splitAliases(posAlias);
    posAlias = aliasList.isEmpty ? name.replaceAll(' ', '') : aliasList.join(', ');
    if (name.isEmpty) return '메뉴명을 입력하세요.';
    String key(String v) => v.replaceAll(RegExp(r'\s+'), '');
    final mine = {for (final a in splitAliases(posAlias)) key(a)};
    for (final m in menus) {
      if (m.id == id) continue;
      if (m.name == name) return '같은 이름의 메뉴가 있습니다.';
      final dup = m.aliases.where((a) => mine.contains(key(a))).firstOrNull;
      if (dup != null) return 'POS 상품명 ‘$dup’은(는) ‘${m.name}’ 메뉴에 이미 있어요.';
    }
    if (rows.isEmpty) return '재료를 1개 이상 추가하세요.';
    for (final r in rows) {
      final item = itemById(r.itemId);
      if (item == null || r.qty.isNaN || r.qty <= 0 || !units.contains(r.unit)) return '재료·수량·단위를 확인하세요.';
      if (toStockUnit(item, r.qty, r.unit) == null) return '${item.name}: ${r.unit} 단위 환산 불가';
    }
    final existing = id == null ? null : menuById(id);
    if (existing == null) {
      menus.add(SaleMenu(id: 'm${DateTime.now().millisecondsSinceEpoch}', name: name, posAlias: posAlias, recipe: rows, price: price));
    } else {
      existing
        ..name = name
        ..posAlias = posAlias
        ..price = price
        ..recipe = rows;
    }
    _save((r) => r.upsertMenus(menus));
    notifyListeners();
    return null;
  }

  void deleteMenu(String id) {
    menus.removeWhere((m) => m.id == id);
    _save((r) => r.deleteMenu(id));
    notifyListeners();
  }

  /// POS 상품명 한꺼번에 저장 (메뉴 id → 상품명)
  String? saveAliases(Map<String, String> aliases) {
    final lists = {for (final e in aliases.entries) e.key: splitAliases(e.value)};
    if (lists.values.any((v) => v.isEmpty)) return 'POS 상품명을 입력하세요.';
    final all = [for (final v in lists.values) ...v.map((a) => a.replaceAll(RegExp(r'\s+'), ''))];
    if (all.toSet().length != all.length) return '같은 POS 상품명이 있습니다.';
    lists.forEach((id, v) => menuById(id)?.posAlias = v.join(', '));
    _save((r) => r.upsertMenus(menus));
    notifyListeners();
    return null;
  }

  /// 데이터 초기화: 빈 매장으로 (로그인 중이면 Firestore의 매장 데이터도 비움)
  void reset() {
    _resetAll();
    _clearPhotos();
    _save((r) => r.replaceAll(_emptyStore()));
    notifyListeners();
  }

  // ---------------- 초기 등록: ① 거래처 → ② 재고 품목 (필수) · ③ 메뉴 (선택, 12/12) ----------------
  /// 명세서 한 장으로 ①②가 끝나면 바로 등록 완료. 메뉴는 나중에 넣어도 됨
  /// (메뉴가 없으면 판매할 때 재고 자동 차감·메뉴 원가만 안 됨)
  bool get setupSuppliersDone => suppliers.isNotEmpty;
  bool get setupItemsDone => items.isNotEmpty;
  bool get setupMenusDone => menus.isNotEmpty;
  static const setupRequiredCount = 2; // 필수 단계 수 (거래처·재고 품목)
  int get setupDoneCount => [setupSuppliersDone, setupItemsDone].where((x) => x).length;
  bool get setupComplete => setupDoneCount == setupRequiredCount;

  // ---------------- 메뉴 화면에서 목록에 없는 재료 바로 등록 (12/12) ----------------
  static const ingredientUnits = ['개', 'g', 'ml'];

  /// 메뉴 레시피용 새 재료: 이름·단위만 받아 재고 0으로 등록 (안전재고 0 → 품목 관리에서 '정보 입력 필요').
  /// 같은 이름 품목이 있으면 새로 만들지 않고 그 품목을 돌려줌 (existed: true)
  ({String? id, bool existed, String? error}) addIngredientFromMenu(String name, String unit) {
    name = name.trim();
    if (name.isEmpty) return (id: null, existed: false, error: '재료 이름을 넣어 주세요.');
    if (!ingredientUnits.contains(unit)) return (id: null, existed: false, error: '단위를 골라 주세요.');
    final same = _sameNameItem(name);
    if (same != null) return (id: same.id, existed: true, error: null);
    final info = guessItemInfo(name);
    final item = Item(
      id: _newItemId(),
      name: name,
      icon: info.icon,
      unit: unit,
      qty: 0,
      safe: 0,
      storage: info.storage,
      lastReceived: '',
      unitWeightG: null,
      description: '낱개',
      category: info.category,
    );
    items.add(item);
    _save((r) => r.upsertItems([item]));
    notifyListeners();
    return (id: item.id, existed: false, error: null);
  }

  /// 메뉴를 저장하지 않고 나가면, 그 화면에서 새로 만든 재료를 지움 (레시피에 쓰이거나 재고·기록이 생긴 품목은 남김)
  int discardMenuIngredients(Iterable<String> ids) {
    final targets = {
      for (final id in ids)
        if (itemById(id) case final x? when x.qty == 0 && !history.any((h) => h.itemId == id)) id,
    };
    return targets.isEmpty ? 0 : deleteItems(targets);
  }

  // ---------------- 홈 '우리 가게' 카드 (초기 등록 후): 품목 · 메뉴 · 거래처 ----------------
  bool _isToday(DateTime t) {
    final n = DateTime.now();
    return t.year == n.year && t.month == n.month && t.day == n.day;
  }

  /// 오늘 POS 판매로 재고를 자동으로 뺀 횟수 (재고이력 kind '판매', 재료 한 줄이 1회)
  int get todayAutoDeducts => history.where((h) => h.kind == '판매' && _isToday(h.time)).length;

  /// 품목을 급한 순서로: 부족(안전재고 대비 남은 비율이 낮은 순) → 3일 안에 소진 예상 → 나머지(이름순)
  List<Item> get itemsByUrgency {
    int rank(Item x) => x.isLow ? 0 : ((daysLeft(x.id) ?? 99) < 3 ? 1 : 2);
    double ratio(Item x) => x.safe <= 0 ? 1 : x.qty / x.safe;
    return [...items]..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        if (r != 0) return r;
        if (rank(a) == 0) return ratio(a).compareTo(ratio(b));
        if (rank(a) == 1) return (daysLeft(a.id) ?? 99).compareTo(daysLeft(b.id) ?? 99);
        return a.name.compareTo(b.name);
      });
  }

  /// 지금 재고로 이 메뉴를 몇 개 더 만들 수 있는지와 가장 먼저 떨어지는 재료. 계산할 수 없으면 null
  (double, Item)? menuServingsLeft(SaleMenu m) {
    (double, Item)? best;
    for (final r in m.recipe) {
      final item = itemById(r.itemId);
      if (item == null) continue;
      final need = toStockUnit(item, r.qty, r.unit);
      if (need == null || need <= 0) continue;
      final left = item.qty <= 0 ? 0.0 : item.qty / need;
      if (best == null || left < best.$1) best = (left, item);
    }
    return best;
  }

  /// 품절이 가까운 메뉴 수 (지금 재고로 10개 미만)
  int get soonOutMenuCount => menus.where((m) => (menuServingsLeft(m)?.$1 ?? 99) < 10).length;

  /// 오늘 POS 주문으로 팔린 메뉴별 개수 (사유 'POS 주문 #번호 (홀) · 메뉴 2 · 메뉴 1', 주문마다 한 번만 셈)
  Map<String, int> get todayMenuSales {
    final seen = <String>{};
    final m = <String, int>{};
    for (final h in history) {
      if (h.kind != '판매' || !h.reason.startsWith('POS 주문 #') || !_isToday(h.time)) continue;
      final parts = h.reason.split(' · ');
      if (!seen.add(parts.first)) continue; // 같은 주문의 다른 재료 기록은 건너뜀
      for (final p in parts.skip(1)) {
        final mm = RegExp(r'^(.+?)\s+(\d+)(?:\s+\(.*\))?$').firstMatch(p.trim()); // 12/13: "메뉴 1 (재료변경)"도
        if (mm == null) continue;
        m[mm.group(1)!] = (m[mm.group(1)!] ?? 0) + int.parse(mm.group(2)!);
      }
    }
    return m;
  }

  /// 이 메뉴가 오늘 팔린 개수 (메뉴 이름과 POS 상품명 별칭을 모두 셈)
  int menuSoldToday(SaleMenu menu, [Map<String, int>? sales]) {
    final s = sales ?? todayMenuSales;
    return {menu.name, ...menu.aliases}.fold(0, (sum, n) => sum + (s[n] ?? 0));
  }

  /// 이 거래처에 연결된 품목 수 (품목의 거래처ID 기준)
  int supplierItemCount(Supplier sup) => items.where((x) => x.supplierId == sup.id).length;

  /// 이 거래처에서 받는 품목 중 부족한 것
  List<Item> supplierLowItems(Supplier sup) => lowItems.where((x) => supplierOfItem(x.id)?.id == sup.id).toList();

  /// 이 거래처의 마지막 입고 승인 시각 (입고 기록이 없으면 null)
  DateTime? supplierLastIntake(Supplier sup) {
    DateTime? last;
    for (final r in intakes) {
      if (r.supplier == sup.name && (last == null || r.time.isAfter(last))) last = r.time;
    }
    return last;
  }

  /// 이 거래처의 입고 예정 (없으면 null)
  ExpectedDelivery? supplierExpected(Supplier sup) {
    for (final e in expectedDeliveries) {
      if (e.supplierId == sup.id || e.supplier == sup.name) return e;
    }
    return null;
  }

  /// ① 예시로 채우기: 시연 거래처 2곳 (이미 있는 거래처는 그대로 두고 추가)
  String fillSampleSuppliers() {
    final have = suppliers.map((x) => x.id).toSet();
    final add = defaultSuppliers().where((x) => !have.contains(x.id)).toList();
    if (add.isEmpty) return '예시 거래처가 이미 있어요.';
    suppliers.addAll(add);
    _save((r) => r.upsertSuppliers(add));
    notifyListeners();
    return '예시 거래처 ${add.length}곳을 등록했어요: ${add.map((x) => x.name).join(', ')}';
  }

  /// ② 예시로 채우기: 시연 재고 품목 (등록된 거래처면 품목의 거래처로 연결)
  String fillSampleItems() {
    if (suppliers.isEmpty) return '거래처를 먼저 등록해 주세요.';
    final haveItems = items.map((x) => x.id).toSet();
    final supIds = suppliers.map((x) => x.id).toSet();
    final newItems = [
      for (final x in seedItems())
        if (!haveItems.contains(x.id)) x..supplierId = supIds.contains(x.supplierId) ? x.supplierId : '',
    ];
    if (newItems.isEmpty) return '예시 품목이 이미 있어요.';
    items.addAll(newItems);
    _save((r) => r.upsertItems(newItems));
    notifyListeners();
    return '예시 품목 ${newItems.length}개를 등록했어요.';
  }

  /// ③ 예시로 채우기: 시연 메뉴 3개 (레시피에 쓰는 품목이 모두 있어야 추가) + 옵션·배달 용기 기본값
  String fillSampleMenus() {
    final haveIds = items.map((x) => x.id).toSet();
    final haveMenus = menus.map((m) => m.id).toSet();
    final add = [
      for (final m in defaultMenus())
        if (!haveMenus.contains(m.id) && m.recipe.every((r) => haveIds.contains(r.itemId))) m,
    ];
    if (add.isEmpty) {
      return menus.isNotEmpty ? '예시 메뉴가 이미 있어요.' : '예시 메뉴에 쓰는 품목이 없어요. ② 재고 품목을 예시로 먼저 채워 주세요.';
    }
    menus.addAll(add);
    _save((r) => r.upsertMenus(add));
    if (optionRules.isEmpty) {
      final rules = {for (final e in defaultOptionRules().entries) if (haveIds.contains(e.value)) e.key: e.value};
      optionRules = rules;
      _save((r) async {
        for (final e in rules.entries) {
          await r.setOptionRule(e.key, e.value);
        }
      });
    }
    if (deliveryPackItemId.isEmpty && haveIds.contains('container')) {
      deliveryPackItemId = 'container';
      deliveryPackBasis = 'menu';
      _save((r) => r.saveDeliveryPack('container', 'menu'));
    }
    notifyListeners();
    return '예시 메뉴 ${add.length}개를 등록했어요: ${add.map((m) => m.name).join(', ')}';
  }

  /// 시연 데이터 불러오기: 예시 품목·거래처·메뉴·옵션으로 채움 (기존 데이터는 지워짐)
  void loadDemo() {
    _resetAll();
    _clearPhotos();
    final d = _demoStore();
    items = d.items;
    suppliers = d.suppliers;
    menus = d.menus;
    optionRules = {...d.optionRules};
    deliveryPackItemId = d.deliveryPackItemId;
    deliveryPackBasis = d.deliveryPackBasis;
    expectedDeliveries = [...d.expected];
    // 이미 운영 중인 가게처럼: 11월 2일부터 어제까지 입고·POS 판매·폐기 기록 (품목 최근입고일도 맞춰짐)
    final rec = buildDemoRecords(
      items: items,
      menus: menus,
      suppliers: suppliers,
      supplierOfItem: {for (final x in items) if (x.supplierId.isNotEmpty) x.id: x.supplierId},
      deliveryPackItemId: deliveryPackItemId,
    );
    history.addAll(rec.history);
    intakes.addAll(rec.intakes);
    // 명세서 보관함: 지난 입고마다 거래처 견본 명세서 사진 (12/13, 시연 중 화면 흐름에는 영향 없음)
    if (!kIsWeb) unawaited(_linkDemoArchive([...rec.intakes]));
    // 발주 화면 '평소 발주량': 지난 입고 수량으로 채움 (비어 있으면 안전재고 2배로만 나옴)
    orderQtyLog = {
      for (final e in rec.orderQtyLog.entries) e.key: [...e.value],
    };
    final qtyLog = {
      for (final e in orderQtyLog.entries) e.key: [...e.value],
    };
    // 12/13: 11월 2일에 앱을 쓰기 시작한 가게 → 그 전 날짜 금액 요약은 없음 (예전에 저장된 1월~ 요약도 빈 값으로 덮어씀)
    dailySummary = {};
    final summary = dailySummary;
    _save((r) async {
      await r.replaceAll(d);
      await r.addRecords(history: rec.history, intakes: rec.intakes);
      await r.saveDailySummary(summary);
      await r.saveOrderQtyLog(qtyLog);
    });
    // 오늘 발주일 알림을 다시 띄울 수 있게 '오늘 보냄' 기록을 지운 뒤 한 번 더 알림 (MainShell이 다시 예약)
    final uid = storeUid;
    if (uid != null) unawaited(NotifyService.resetOrderDayShown(uid).then((_) => notifyListeners()));
    notifyListeners();
  }

  /// 모든 데이터와 화면 상태를 처음 값으로 (저장·화면 갱신 없음)
  void _resetAll() {
    tab = tabHome;
    items = [];
    history.clear();
    dailySummary = {};
    intakes.clear();
    expectedDeliveries = [];
    pendingIntakes = [];
    manualIntake = false;
    invoiceByAi = false;
    ocrStage = '';
    ocrFilledByApp = [];
    deliveryPackItemId = '';
    deliveryPackBasis = 'menu';
    intakeStartedAt = null;
    lastIntakeSeconds = null;
    receipt = Receipt();
    receiptApproved = false;
    invoiceOcr = null;
    ocrMissing = [];
    ocrFailed = false;
    recipientConfirmed = false;
    chat.clear();
    suppliers = [];
    menus = [];
    favorites = [...defaultFavorites];
    orderQtyLog = {};
    optionRules = {};
    intakeStep = 0;
    selectedItemId = null;
    stockFilter = 'all';
    stockSort = 'name';
    qtyDesc = true;
    stockSearch = '';
  }
}

/// 명세서 한 장 자동 등록 결과 (초기 등록 [촬영으로 등록])
class InvoiceAutoResult {
  InvoiceAutoResult({
    required this.supplierId,
    required this.supplierAdded,
    required this.supplierError,
    required this.itemIds,
    required this.skipped,
    required this.unreadable,
    required this.similar,
    this.rows = const {},
  });

  /// 품목ID → 그 품목의 명세서 줄 (새로 등록한 품목 + 이름이 같아 건너뛴 품목). 받은 양 기본값용
  final Map<String, OcrItem> rows;

  /// 연결된 거래처 (못 읽었거나 등록에 실패하면 null)
  final String? supplierId;

  /// 이번에 새로 등록한 거래처인지 (false면 이미 있던 거래처)
  final bool supplierAdded;

  /// 거래처를 등록하지 못한 이유
  final String? supplierError;

  /// 새로 등록한 품목
  final List<String> itemIds;

  /// 이름이 같은 품목이 이미 있어서 건너뜀
  final List<Item> skipped;

  /// 품목 이름을 읽지 못한 줄 (등록 안 함)
  final List<OcrItem> unreadable;

  /// 이미 있는 품목과 비슷한 줄 (등록 안 함)
  final List<(OcrItem, Item)> similar;
}
