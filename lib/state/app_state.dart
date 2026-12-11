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
import '../services/invoice_ocr.dart';
import '../services/llm_service.dart';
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
  static List<Supplier> defaultSuppliers() => [
        Supplier(id: 'supA', name: '한빛식자재', phone: '010-0000-0000', businessType: '식자재 도매', bizNumber: '123-45-67890'),
        Supplier(id: 'supB', name: '다온축산', phone: '010-0000-0001', businessType: '축산물·유제품 도매', bizNumber: '234-56-78901'),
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
  StoreData _demoStore() => StoreData(
        items: seedItems(),
        suppliers: defaultSuppliers(),
        menus: defaultMenus(),
        favorites: [...defaultFavorites],
        optionRules: defaultOptionRules(),
        deliveryPackItemId: 'container',
        deliveryPackBasis: 'menu',
        // 오늘 들어올 명세표 2장 (시연용 명세표 v5와 같은 거래처·번호). 입고 승인하면 하나씩 빠짐
        expected: [
          ExpectedDelivery(supplierId: 'supA', supplier: '한빛식자재', invoiceNo: '2026-1127-01', date: ymd(DateTime.now()), summary: '완숙토마토 외 5품목', lines: const [
            ExpectedLine('tomato', 20), ExpectedLine('onion', 15000), ExpectedLine('basil', 200),
            ExpectedLine('lemon', 2000), ExpectedLine('olive', 2000), ExpectedLine('pasta', 3000),
          ]),
          ExpectedDelivery(supplierId: 'supB', supplier: '다온축산', invoiceNo: '2026-1127-21', date: ymd(DateTime.now()), summary: '돼지등심 외 4품목', lines: const [
            ExpectedLine('pork', 3000), ExpectedLine('bacon', 1000), ExpectedLine('egg', 30),
            ExpectedLine('butter', 900), ExpectedLine('cream', 2000),
          ]),
        ],
      );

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

  /// 주문 1건: 메뉴 레시피 × 수량 (+ 배달 용기) 만큼 재고 차감. 재고가 모자라면 차감하지 않고 '재고부족'
  Future<void> _processOrder(StoreRepository repo, PosOrder o) async {
    if (_repo != repo) return; // 로그아웃·계정 변경
    final lines = <(SaleMenu, int)>[];
    final problems = <String>[];
    for (final l in o.lines) {
      if (l.qty <= 0) continue;
      final menu = menus.where((m) => m.id == l.menuId).firstOrNull ?? menuForPos(l.menuName);
      if (menu == null) {
        problems.add("메뉴 '${l.menuName}'을(를) 찾지 못했어요");
        continue;
      }
      lines.add((menu, l.qty));
    }
    final need = <String, double>{};
    for (final (m, n) in lines) {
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
        need[item.id] = (need[item.id] ?? 0) + q * n;
      }
    }
    final menuCount = lines.fold<int>(0, (a, e) => a + e.$2);
    if (o.channel == '배달' && deliveryPackItemId.isNotEmpty && itemById(deliveryPackItemId) != null) {
      need[deliveryPackItemId] = (need[deliveryPackItemId] ?? 0) + (deliveryPackBasis == 'order' ? 1 : menuCount);
    }
    for (final e in need.entries) {
      final it = itemById(e.key)!;
      if (it.qty + 1e-9 < e.value) problems.add('${it.name} 부족 (필요 ${fmt(e.value)}${it.unit}, 재고 ${fmt(it.qty)}${it.unit})');
    }
    final title = lines.map((e) => '${e.$1.name} ${e.$2}').join(' · ');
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
    if (newlyLow.isNotEmpty) {
      NotifyService.lowStock(
        '재고 부족: $lowText',
        [for (final x in newlyLow) '${x.name} ${fmt(x.qty)}${x.unit} 남음 (안전재고 ${fmt(x.safe)}${x.unit})'].join('\n') +
            '\n홈 > 재고 부족 알림에서 발주할 수 있어요.',
      );
    }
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
    if (!kIsWeb) PhotoStore.clearAll().catchError((_) {});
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
  /// 발주(문자·전화)를 입고 예정으로 저장. 같은 거래처의 입고 예정이 있으면 이번 발주로 바꿈
  void addOrder(Supplier? sup, List<(Item, double)> lines) {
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
    );
    final key = normalizeStoreName(name);
    expectedDeliveries = [
      for (final x in expectedDeliveries)
        if (!((sup != null && x.supplierId == sup.id) || normalizeStoreName(x.supplier) == key)) x,
      e,
    ];
    final list = expectedDeliveries;
    _save((r) => r.saveExpected(list));
    _rememberOrderQty(lines);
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
    final per = l.perPack;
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

  /// 시세 불러오기. 3시간 안에 받아 둔 값이 있으면 다시 받지 않음 ([force]면 바로 다시)
  Future<void> loadMarket({bool force = false}) async {
    if (marketLoading) return;
    final tried = _marketTriedAt;
    if (!force && tried != null && DateTime.now().difference(tried) < const Duration(hours: 3)) return;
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
    _save((r) => r.addHistory(h));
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

  /// 재입고 추천 수량: 안전재고의 2배까지 채우는 양 (품목 단위)
  double restockQty(Item x) {
    final need = x.safe * 2 - x.qty;
    return need <= 0 ? 0 : need.ceilToDouble();
  }

  /// 문자 초안
  String restockMessage(Supplier? sup, List<(Item, double)> lines) {
    final store = member?.storeName ?? '';
    final b = StringBuffer('안녕하세요${sup == null ? '' : ' ${sup.name}'}, ${store.isEmpty ? '' : '$store입니다. '}재입고 요청드립니다.\n');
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
    }
    notifyListeners();
  }

  /// 명세표 단위 고르기 목록 (지금 단위가 목록에 없으면 앞에 붙음)
  static const lineUnits = ['개', '판', '망', '팩', '병', '봉', '박스', 'kg', 'g', 'L', 'ml'];

  /// 2단계: 명세표 품목의 단위 바꾸기 → 규격과 함께 다시 환산 (예: 바질 100g · 팩 → 1팩 = 100g)
  void setLineUnit(int i, String unit) {
    if (i < 0 || i >= receipt.lines.length) return;
    final l = receipt.lines[i];
    l.unitLabel = unit;
    final b = baseUnitOf(unit, l.spec.isNotEmpty ? l.spec : specFromName(l.name));
    l.baseUnit = b.unit;
    l.basePerPack = b.perPack;
    l.perPack = _perPackOf(l);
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
        description: l.specText.isEmpty ? '낱개' : l.specText,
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
      if (!invoiceNameReadable(lineItemName(l))) continue; // 이름을 못 읽은 줄은 사장님이 이름을 넣음
      registerLineAsItem(i, notify: false, track: true);
    }
    for (final l in receipt.lines) {
      if (!l.qtyUnread && l.actual == 0) l.actual = l.expected;
    }
    notifyListeners();
  }

  /// 이름을 못 읽은 줄: 사장님이 넣은 이름으로 품목 등록 (입고 취소하면 지움)
  String? registerLineWithName(int i, String name) {
    if (!invoiceNameReadable(name.trim())) return '품목 이름을 넣어 주세요.';
    final err = registerLineAsItem(i, notify: false, name: name, track: true);
    notifyListeners();
    return err;
  }

  /// [입고 확정] 전에 막을 것: 명세서 수량을 못 읽은 줄에 받은 수량을 안 넣음
  String? get oneShotBlock {
    final zero = [for (final l in receipt.activeLines) if (l.qtyUnread && l.actual <= 0) l.name];
    if (zero.isEmpty) return null;
    return '수량을 못 읽은 품목이 있어요: ${zero.join(', ')}. 받은 수량을 넣거나 [제외]를 눌러 주세요.';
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
  static String invoiceItemName(OcrItem o) =>
      o.name.replaceAll(RegExp(r'\(.*?\)'), '').replaceFirst(_tailSpec, '').trim();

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
    // 안전재고: 명세표 수량(기본단위)의 30% (나중에 품목 설정에서 고칠 수 있음)
    final amount = ((o.qty ?? 0) > 0 ? o.qty! : 1) * base.perPack;
    final safe = unit == '개' ? (amount * 0.3).ceilToDouble() : ((amount * 0.3) / 10).ceil() * 10.0;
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
    for (final o in r.items) {
      final n = invoiceItemName(o);
      if (!invoiceNameReadable(n)) {
        unreadable.add(o);
        continue;
      }
      final same = _sameNameItem(n);
      if (same != null) {
        if (!added.contains(same) && !skipped.contains(same)) skipped.add(same);
        continue;
      }
      final like = registeredItemFor(o);
      if (like != null) {
        similar.add((o, like));
        continue;
      }
      added.add(_addInvoiceItem(o, n, supplierId, added.length));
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
    );
  }

  /// 명세서 자동 등록 취소: 이번에 새로 등록한 품목과 거래처(새로 등록한 경우만)를 지움. 원래 있던 것은 그대로
  void cancelInvoiceAutoRegister(Iterable<String> itemIds, {String? addedSupplierId}) {
    deleteItems(itemIds);
    if (addedSupplierId != null && suppliers.any((x) => x.id == addedSupplierId)) deleteSupplier(addedSupplierId);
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
    for (final n in receipt.allQuantities) {
      if (n < 0 || n > 100000) return '수량은 0 이상의 정수로 입력하세요.';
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
    final rows = [for (final l in r.lines) '${l.name.replaceAll(RegExp(r'\s+'), '')}|${l.expected}|${l.unitText}']..sort();
    return rows.join(';');
  }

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
      if (dateRead && fp.isNotEmpty && x.fingerprint == fp && x.date == receipt.date) return x;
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
      if (weak(r) && r.lineCount > 0 && LlmService.instance.isReady) {
        // 손글씨·흐린 명세표: 읽은 글자를 AI(Gemini)가 품목 줄로 정리 (사장님 확인 필수)
        ocrStage = 'AI가 손글씨 명세표를 정리하는 중…';
        notifyListeners();
        final text = await LlmService.instance.structureInvoice(r.rawText);
        final aiItems = text == null ? <OcrItem>[] : parseAiInvoiceLines(text);
        if (aiItems.any((o) => o.qty != null)) {
          r = r.withItems(aiItems);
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
      l.perPack = _perPackOf(l);
      l.qtyUnread = r.items[i].qty == null;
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
      if (l.diff < 0) log(item.id, 0, '미입고 ${-l.diff}${l.unitText} · $sup (${r.id})');
      if (l.diff > 0 && r.excess == 'return') log(item.id, 0, '초과분 반품 ${l.diff}${l.unitText} · $sup (${r.id})');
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
          if (l.diff != 0) '${itemById(l.itemId!)?.name ?? l.name} ${l.diff.abs()}${l.unitText} ${l.diff < 0 ? '부족' : '초과'}',
      ],
      freeItems: [for (final l in r.freeLines) '${itemById(l.itemId!)?.name ?? l.name} ${r.acceptedOf(l)}${l.unitText}'],
      fingerprint: manualIntake ? '' : receiptFingerprint(r),
      seconds: secs,
      time: DateTime.now(),
    );
    intakes.insert(0, rec);
    _save((repo) => repo.addIntake(rec));
    _completeExpected(invoiceSupplier, sup);
    receiptApproved = true;
    intakeAddedSupplierId = null; // 입고 확정: 자동 등록한 거래처·품목은 그대로 둠
    intakeAddedItemIds = [];
    intakeStep = 4;
    notifyListeners();
    return '입고 승인 완료 (처리 시간 ${secs ~/ 60}분 ${secs % 60}초)${priceChanged == 0 ? '' : ' · 단가 변동 $priceChanged개'}';
  }

  // ---------------- 입고 예정 명세표 ----------------
  /// 이 거래처의 입고 예정 명세표를 처리 완료로 (입고 예정 목록에서 뺌)
  void _completeExpected(Supplier? sup, String supName) {
    final key = normalizeStoreName(sup?.name ?? supName);
    final i = expectedDeliveries.indexWhere((e) => (sup != null && e.supplierId == sup.id) || normalizeStoreName(e.supplier) == key);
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
    if (answer.isEmpty) {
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
      detail: facts?.detail,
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
      final one = _itemIn(_normalizeQuestion(q));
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
        guide: '등록 품목 수와 부족 품목(이름)을 2문장으로 요약해. 품목별 수량은 화면에 따로 표시되니 하나씩 나열하지 마.',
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
        final mm = RegExp(r'^(.+?)\s+(\d+)$').firstMatch(p.trim());
        if (mm == null) continue;
        final n = int.parse(mm.group(2)!);
        final cur = m[mm.group(1)!] ?? (0, 0);
        m[mm.group(1)!] = hall ? (cur.$1 + n, cur.$2) : (cur.$1, cur.$2 + n);
      }
    }
    final label = today.isNotEmpty ? '오늘 (${now.month}/${now.day})' : '최근 7일';
    return (label, [for (final e in m.entries) (e.key, e.value.$1, e.value.$2)]);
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
  String? saveSupplier(String? editId, String name, String phone, String type, [String bizNumber = '']) {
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
        }
      }
    } else {
      suppliers.add(Supplier(id: 'sup${DateTime.now().millisecondsSinceEpoch}', name: name, phone: phone, businessType: type, bizNumber: biz));
    }
    _save((r) => r.upsertSuppliers(suppliers));
    notifyListeners();
    return null;
  }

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

  // ---------------- 초기 등록: ① 거래처 → ② 재고 품목 → ③ 메뉴 ----------------
  bool get setupSuppliersDone => suppliers.isNotEmpty;
  bool get setupItemsDone => items.isNotEmpty;
  bool get setupMenusDone => menus.isNotEmpty;
  int get setupDoneCount => [setupSuppliersDone, setupItemsDone, setupMenusDone].where((x) => x).length;
  bool get setupComplete => setupDoneCount == 3;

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
        final mm = RegExp(r'^(.+?)\s+(\d+)$').firstMatch(p.trim());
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
    // 이미 운영 중인 가게처럼: 지난 10일 입고·POS 판매·폐기 기록 (품목 최근입고일도 맞춰짐)
    final rec = buildDemoRecords(
      items: items,
      menus: menus,
      suppliers: suppliers,
      supplierOfItem: {for (final x in items) if (x.supplierId.isNotEmpty) x.id: x.supplierId},
      deliveryPackItemId: deliveryPackItemId,
    );
    history.addAll(rec.history);
    intakes.addAll(rec.intakes);
    // 재고 대시보드 월간 그래프가 비지 않게: 올해 1월 1일 ~ 자세한 기록 전날까지 하루 금액 요약
    dailySummary = buildDemoDailySummary(recent: rec.history, unitCost: {for (final x in items) x.id: x.unitCost ?? 0});
    final summary = dailySummary;
    _save((r) async {
      await r.replaceAll(d);
      await r.addRecords(history: rec.history, intakes: rec.intakes);
      await r.saveDailySummary(summary);
    });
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
  });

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
