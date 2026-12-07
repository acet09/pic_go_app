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

  int get diff => actual - expected;
  String get unitText => unitLabel.isNotEmpty ? unitLabel : baseUnit;
  String get specText => [spec, if (unitLabel.isNotEmpty && spec != unitLabel) unitLabel].where((e) => e.isNotEmpty).join('/');
}

/// 사진 속 바코드 대조 한 건
/// verdict: 'match' 명세표 품목과 일치 · 'notOnInvoice' 등록된 바코드지만 명세표에 없음 · 'unregistered' 등록 안 된 바코드
class BarcodeCheck {
  BarcodeCheck({required this.code, required this.verdict, this.itemName = '', this.added = ''});
  final String code;
  final String verdict;
  final String itemName;
  final String added; // 실물 수량에 더한 양 ("바질 +100g")
}

/// 입고명세표 (HTML의 data.receipt)
class Receipt {
  // 모든 값은 명세표 인식(OCR) 결과로만 채운다. 처음에는 비어 있음 (예시값·이전 기록 남기지 않기)
  String id = '';
  String date = '';
  String supplier = '';
  List<ReceiptLine> lines = [];
  String method = 'manual'; // barcode(바코드), manual(원탭 확인)

  String excess = 'accept'; // 초과 입고: accept(수령), return(반품)
  String note = '';

  /// 바코드 스캔 결과: 품목ID → 스캔해서 들어온 수량(품목 기본단위)
  Map<String, double> scanned = {};

  /// 바코드 스캔 횟수 (화면 표시용)
  int scanCount = 0;

  /// 바코드 번호별 스캔 횟수 (잘못 등록된 바코드를 다른 품목으로 바꿀 때 수량을 옮기려고)
  Map<String, int> codeCount = {};

  /// 실물 사진으로 읽은 바코드와 등록 바코드 대조 결과 (최근 것이 앞)
  List<BarcodeCheck> photoChecks = [];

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
  Supplier({required this.id, required this.name, required this.phone, required this.businessType, this.bizNumber = ''});
  final String id;
  String name;
  String phone;
  String businessType;
  String bizNumber; // 사업자등록번호 (000-00-00000, 선택)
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
  /// 'nodata' = 답할 데이터 없음, 'unverified' = AI 답에 데이터에 없는 숫자가 있어 숨김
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
  const PosOrderLine({required this.menuId, required this.menuName, required this.qty});
  final String menuId;
  final String menuName;
  final int qty;
}
