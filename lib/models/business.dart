/// 명세표 품목 한 줄 (명세표에 적힌 품목마다 하나. 품목 수는 명세표에 따라 달라짐)
class ReceiptLine {
  ReceiptLine({
    required this.name,
    this.spec = '',
    this.unitLabel = '',
    this.baseUnit = '개',
    this.basePerPack = 1,
    this.itemId,
    this.expected = 0,
    this.actual = 0,
    this.unitPrice,
    this.free = false,
  });

  final String name; // 명세표 품목명
  String spec; // 규격 (예: 15kg, 30구)
  String unitLabel; // 명세표 단위 (예: 망, 팩, 병) — 2단계에서 고를 수 있음
  String baseUnit; // 규격의 기본단위 (개, g, ml)
  double basePerPack; // 명세표 1단위 = 기본단위 몇 (15kg 망 → 15000)
  String? itemId; // 연결된 우리 매장 품목 (없으면 미등록 품목)
  bool excluded = false; // 재고에 넣지 않음 (덤·사용 안 하는 품목)
  int expected; // 명세표 수량
  int actual; // 실물 수량

  /// 명세표 단가 (못 읽으면 null)
  final int? unitPrice;

  /// 덤·서비스 (0원 입고): 재고에는 넣고, 기록에 '덤'으로 남김
  bool free;

  /// 주문대로 입고에서 명세표로 읽은 매입 단가 (품목 기본단위 1당 원). 없으면 null
  double? baseCost;

  /// 명세표에 적힌 단가 표시 ("7,700원/팩")
  String priceNote = '';

  /// 연결된 품목 재고단위로 바꾼 1단위 크기 (환산할 수 없으면 null) — AppState에서 채움
  double? perPack;

  /// 명세서에서 수량을 읽지 못한 줄 (받은 수량을 넣으면 명세서 수량도 같이 채움)
  bool qtyUnread = false;

  // ---- 명세서로 한 번에 입고 (12/12: 초기 등록 결과 화면과 같은 받은 양 칸) ----
  /// 받은 양을 재고 단위 종류(개·g·ml)로 들고 있는 줄: expected·actual이 개·g·ml 수, unitLabel = baseUnit = 그 단위, basePerPack = 1
  bool stockMode = false;

  /// 받은 양을 보여 줄 단위 (g → kg, ml → L). 비어 있으면 아직 안 고름 (품목명을 못 읽은 줄)
  String showUnit = '';

  /// 명세서에서 읽은 수량·단위 (재고 단위로 바꾼 뒤에도 단위 바꾸기·금액 계산에 씀). 못 읽었으면 null
  int? ocrQty;
  String ocrUnit = '';

  /// 명세서 줄 글자 ("1kg · 3팩"): 줄 아래 '명세서 …'
  String invoiceText = '';

  /// 읽은 그대로의 중복 확인 글자 (받은 양을 고쳐도 같은 명세서면 같게)
  String fpKey = '';

  /// 명세서 1단위 = 재고 몇 (재고 단위로 바꾸기 전 perPack, 단가 계산용)
  double? packStock;

  /// [품목 추가]로 직접 넣은 줄 (명세서에 없던 품목)
  bool manual = false;

  /// 받은 양을 보여 주는 단위 (고르지 않았으면 재고 단위 그대로)
  String get shownUnit => showUnit.isNotEmpty ? showUnit : baseUnit;

  /// 명세서 금액 계산용 수량 (명세서 단위)
  int get invoiceQty => !stockMode
      ? expected
      : (ocrQty ?? (packStock == null || packStock! <= 0 ? 0 : (expected / packStock!).round()));

  int get diff => actual - expected;
  String get unitText => unitLabel.isNotEmpty ? unitLabel : baseUnit;
  String get specText => [spec, if (unitLabel.isNotEmpty && spec != unitLabel) unitLabel].where((e) => e.isNotEmpty).join('/');
}

/// 입고명세표 (HTML의 data.receipt)
/// 12/11: 바코드 검수 삭제. 실물 검수는 원탭 확인만 쓴다.
class Receipt {
  // 모든 값은 명세표 인식(OCR) 결과로만 채운다. 처음에는 비어 있음 (예시값·이전 기록 남기지 않기)
  String id = '';
  String date = '';
  String supplier = '';
  List<ReceiptLine> lines = [];

  String excess = 'accept'; // 초과 입고: accept(수령), return(반품)
  String note = '';

  /// 재고에 반영할 수량(명세표 단위). 부족하면 실물만큼, 초과면 수령/반품 선택에 따름
  int acceptedOf(ReceiptLine l) {
    final base = l.actual < l.expected ? l.actual : l.expected;
    return base + (l.diff > 0 && excess == 'accept' ? l.diff : 0);
  }

  List<ReceiptLine> get activeLines => lines.where((l) => !l.excluded).toList();
  List<ReceiptLine> get freeLines => activeLines.where((l) => l.free).toList();
  int get mismatchCount => activeLines.where((l) => l.diff != 0).length;
  bool get hasExcess => activeLines.any((l) => l.diff > 0);
  List<int> get allQuantities => [for (final l in lines) ...[l.expected, l.actual]];
}

/// 거래처
class Supplier {
  /// [orderPlans]를 넘기면 그대로 씀. [orderDays]·[orderMinute]만 넘기면 예전 방식 정기 발주 1개 ([OrderPlan.all],
  /// 앱이 매장 데이터를 불러온 뒤 그 거래처에서 입고받은 품목을 모두 고른 묶음으로 바꿈)
  Supplier(
      {required this.id,
      required this.name,
      required this.phone,
      required this.businessType,
      this.bizNumber = '',
      List<int>? orderDays,
      int orderMinute = defaultOrderMinute,
      List<OrderPlan>? orderPlans})
      : orderPlans = orderPlans ??
            [if (orderDays != null && orderDays.isNotEmpty) OrderPlan.all(days: orderDays, minute: orderMinute)];
  final String id;
  String name;
  String phone;
  String businessType;
  String bizNumber; // 사업자등록번호 (000-00-00000, 선택)

  /// 정기 발주 묶음 (12/12): 한 거래처에 요일마다 다른 품목 (예: 월 오전 9:00 채소, 금 오전 10:00 육류)
  List<OrderPlan> orderPlans;

  /// 정기 발주 요일 전체 (1=월 … 7=일, 묶음들의 요일을 합침. 비어 있으면 정하지 않음)
  List<int> get orderDays => ({for (final p in orderPlans) ...p.days}.toList()..sort());

  /// 첫 정기 발주의 시간 (자정부터 몇 분). 정기 발주가 없으면 오전 9:00
  int get orderMinute => orderPlans.isEmpty ? defaultOrderMinute : orderPlans.first.minute;

  /// 발주 시간을 정하지 않았을 때 (오전 9:00, 예전 알림 시각과 같음)
  static const defaultOrderMinute = 9 * 60;
}

/// 정기 발주 묶음 하나: 이름(채소·육류) · 요일 · 시간 · 품목 (12/12). 품목은 그 거래처에서 입고받은 품목 중에서만 고름
class OrderPlan {
  OrderPlan(
      {required this.id,
      this.name = '',
      List<int>? days,
      this.minute = Supplier.defaultOrderMinute,
      List<String>? itemIds,
      Map<String, double>? qty,
      this.allItems = false})
      : days = days ?? [],
        itemIds = itemIds ?? [],
        qty = qty ?? {};

  /// 예전 데이터('발주 요일'·'시간'만 있던 거래처): 품목을 아직 안 고른 표시.
  /// AppState가 불러온 뒤 그 거래처 품목을 모두 고른 보통 묶음으로 바꿈 (화면에서 '전체 품목'은 고를 수 없음)
  OrderPlan.all({List<int>? days, int minute = Supplier.defaultOrderMinute})
      : this(id: 'all', days: days, minute: minute, allItems: true);

  final String id;
  String name; // 빈 칸이면 화면에서 '정기 발주'
  List<int> days; // 1=월 … 7=일
  int minute; // 자정부터 몇 분 (540 = 오전 9:00)
  List<String> itemIds; // 이 묶음 품목

  /// 품목ID → 한 번에 시킬 양 (품목 재고단위, 12/12). 없는 품목은 화면에서 평소 발주량
  Map<String, double> qty;
  bool allItems; // 예전 데이터 표시 (위 [OrderPlan.all]). 새로 만들 때는 늘 false

  OrderPlan copy() =>
      OrderPlan(id: id, name: name, days: [...days], minute: minute, itemIds: [...itemIds], qty: {...qty}, allItems: allItems);
}

/// 레시피 재료 한 줄 (메뉴 1개 기준)
class RecipeRow {
  RecipeRow({required this.id, required this.itemId, required this.qty, required this.unit});
  final String id;
  String itemId;
  double qty;
  String unit; // 개, g, kg, ml
}

/// 판매 메뉴 (메뉴마다 레시피를 가짐)
class SaleMenu {
  SaleMenu({required this.id, required this.name, required this.posAlias, required this.recipe, this.price});
  final String id;
  String name;

  /// 판매가(원). 넣으면 원가 화면에서 마진율까지 보여 줌. 안 넣어도 됨 (null)
  int? price;
  String posAlias; // 토스 POS에 찍히는 상품명. 여러 개면 쉼표로 구분 ("토마토샐러드, 토마토 샐러드(L)")
  List<RecipeRow> recipe; // 메뉴 1개 기준 재료

  /// POS 상품명 목록 (별칭 여러 개)
  List<String> get aliases => splitAliases(posAlias);

  SaleMenu copy() => SaleMenu(
        id: id,
        name: name,
        posAlias: posAlias,
        price: price,
        recipe: [for (final r in recipe) RecipeRow(id: r.id, itemId: r.itemId, qty: r.qty, unit: r.unit)],
      );
}

/// "A, B" → [A, B] (빈 칸 제거, 중복 제거)
List<String> splitAliases(String text) {
  final out = <String>[];
  for (final t in text.split(RegExp(r'[,，\n]'))) {
    final v = t.trim();
    if (v.isNotEmpty && !out.contains(v)) out.add(v);
  }
  return out;
}

/// 시연용 기본 옵션 규칙: 옵션명 → 차감하지 않을 품목ID ('' = 재고에 영향 없음)
Map<String, String> defaultOptionRules() => {'양파 빼기': 'onion', '바질 빼기': 'basil'};

/// 챗봇이 제안한 레시피·옵션 변경 (사장님이 [적용]을 눌러야 바뀜)
class ChatProposal {
  ChatProposal({
    required this.kind,
    required this.summary,
    this.menuId = '',
    this.itemId = '',
    this.qty = 0,
    this.unit = '',
    this.option = '',
  });

  /// recipe_set(사용량 변경) · recipe_add(재료 추가) · recipe_remove(재료 빼기) · option(옵션 처리 방법)
  final String kind;
  final String summary; // 화면에 보여 줄 변경 내용
  final String menuId;
  final String itemId; // option: '' = 재고에 영향 없음
  final double qty;
  final String unit;
  final String option;

  /// null = 아직 결정 전, true = 적용함, false = 취소함
  bool? applied;
}

/// 챗봇 메시지
class ChatMessage {
  const ChatMessage({required this.fromUser, required this.text, this.action, this.proposal, this.source, this.detail});
  final bool fromUser;
  final String text;

  /// 답변 아래 '매장 데이터' (AI가 근거로 쓴 실제 값)
  final String? detail;

  /// 답변 출처 표시: 'ai' = AI 답변, 'data' = 내 데이터 조회, 'offline' = AI 미연결, 'fail' = AI 답변 실패,
  /// 'nodata' = 답할 데이터 없음, 'unverified' = AI 답에 데이터에 없는 숫자·품목이나 하지 않은 일이 있어 숨김,
  /// 'offtopic' = 재고·매장과 관련 없는 질문이라 답하지 않음
  final String? source;

  /// 답변 아래 버튼: 'restock' = [재입고 문자 만들기], 'proposal' = [적용][취소]
  final String? action;
  final ChatProposal? proposal;
}

const units = ['개', 'g', 'kg', 'ml'];
const itemCategories = ['농산물', '축산물', '수산물', '가공식품', '조미료', '소모품', '기타'];
const storages = ['상온', '냉장', '냉동', '기타']; // 기타: 배달 용기·숟가락·접시 같은 비식품

/// 웹 POS에서 들어온 주문 1건 (Firestore users/{uid}/주문/{주문ID})
///
/// 웹 POS(pos/index.html)가 상태 '접수'로 저장 → 앱이 받아 레시피대로 재고를 빼고 '처리됨'으로 바꿈
/// (재고가 모자라면 차감하지 않고 '재고부족'). 필드 이름은 웹 POS와 같아야 함
class PosOrder {
  PosOrder({required this.id, required this.no, required this.channel, required this.lines, required this.time});
  final String id; // 문서 ID
  final String no; // 주문번호 (화면 표시용)
  final String channel; // '홀' / '배달'
  final List<PosOrderLine> lines;
  final DateTime time; // 주문일시
}

/// 주문 품목 한 줄
class PosOrderLine {
  const PosOrderLine({required this.menuId, required this.menuName, required this.qty, this.changes = const []});
  final String menuId;
  final String menuName;
  final int qty;

  /// 12/13: 손님 요청 재료 증감 (메뉴 1개 기준). 없으면 레시피 그대로
  final List<PosIngredientChange> changes;

  /// Firestore 주문 문서의 '품목' 한 줄. 재료 조절 화면은 주문 HTML이 만들고 앱은 아래 모양만 읽음:
  /// {"메뉴ID":"m1","메뉴명":"토마토 샐러드","수량":1,
  ///  "재료변경":[{"품목ID":"tomato","품목명":"완숙토마토","증감":1,"단위":"개"},{"품목ID":"onion","품목명":"양파","증감":-50,"단위":"g"}]}
  factory PosOrderLine.fromMap(Map x) => PosOrderLine(
        menuId: (x['메뉴ID'] ?? '').toString(),
        menuName: (x['메뉴명'] ?? '').toString(),
        qty: x['수량'] is num ? (x['수량'] as num).toInt() : 0,
        changes: [
          for (final c in (x['재료변경'] is List ? x['재료변경'] as List : const []))
            if (c is Map)
              PosIngredientChange(
                itemId: (c['품목ID'] ?? '').toString(),
                itemName: (c['품목명'] ?? '').toString(),
                delta: c['증감'] is num ? (c['증감'] as num).toDouble() : double.tryParse('${c['증감']}') ?? 0,
                unit: (c['단위'] ?? '').toString().trim(),
              ),
        ],
      );
}

/// 12/13: 주문 한 줄의 재료 증감 하나 (메뉴 1개 기준). [delta] +면 더 넣음, −면 덜 넣음 (레시피 양보다 많이 빼면 빼기)
/// [unit]이 비면 레시피 단위 (레시피에 없는 재료는 품목 재고 단위)
class PosIngredientChange {
  const PosIngredientChange({this.itemId = '', this.itemName = '', required this.delta, this.unit = ''});
  final String itemId;
  final String itemName;
  final double delta;
  final String unit;
}
