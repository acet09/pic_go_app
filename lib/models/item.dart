/// 재고 품목 (HTML의 baseItems 한 줄)
class Item {
  Item({
    required this.id,
    required this.name,
    required this.icon,
    required this.unit,
    required this.qty,
    required this.safe,
    required this.storage,
    required this.lastReceived,
    required this.unitWeightG,
    required this.description,
    required this.category,
    this.weightSource = '',
    this.needsReview = false,
    this.unitCost,
    this.prevCost,
    this.costChangedAt = '',
    this.supplierId = '',
  });

  /// 이 품목을 받는 거래처ID (비어 있으면 미지정). 12/11 바코드 삭제 전에는 바코드에 붙어 있던 값
  String supplierId;

  /// 매입 단가가 마지막으로 바뀌기 전 값 (메뉴 원가 변화 계산용). 바뀐 적 없으면 null
  double? prevCost;

  /// 매입 단가가 마지막으로 바뀐 날 ('2026-12-06'). 바뀐 적 없으면 ''
  String costChangedAt;

  /// 기본단위 1당 매입 단가(원): 토마토 1개 1,500원, 생크림 1ml 7원 … (재고 대시보드 금액 계산용)
  /// 명세표 단가로 입고 승인할 때마다 최근 값으로 바뀜. 모르면 null
  double? unitCost;

  final String id;
  String name; // 재고 관리 › 품목 설정에서 바꿀 수 있음 (12/12 밤, AppState.renameItem)
  final String icon; // 이모지
  final String unit; // 개, g, kg, ml
  double qty;
  double safe; // 안전재고
  String storage; // 상온, 냉장, 냉동
  String lastReceived;
  double? unitWeightG; // 개당 평균 무게(g)
  final String description;
  String category;

  /// 명세표에서 자동 등록해 사장님 확인이 아직 없음 (품목 설정을 저장하면 false)
  bool needsReview;

  /// 개당 무게를 어디서 얻었는지 (ERD 품목.환산출처): '직접 입력', '명세표 5kg ÷ 25개' …
  String weightSource;

  bool get isLow => qty < safe;
}

/// 재고 변동 이력 (HTML의 data.history 한 줄)
class HistoryEntry {
  HistoryEntry({
    required this.itemId,
    required this.delta,
    required this.after,
    required this.reason,
    required this.time,
    this.kind = '',
  });

  final String itemId;
  final double delta;
  final double after;
  final String reason;
  final DateTime time;

  /// 구분: 입고 · 판매 · 폐기 · 추가소모 · 보정 · 미입고 · 파손 · 반품 · 기타 (ERD 재고이력.구분)
  final String kind;

  /// 사유 문구로 구분 추정 (예전 기록·구분 없이 남긴 기록용)
  static String kindOf(String reason) {
    if (reason.startsWith('단가')) return '단가';
    if (reason.startsWith('미입고')) return '미입고';
    if (reason.startsWith('파손')) return '파손';
    if (reason.contains('반품')) return '반품';
    if (reason.startsWith('입고')) return '입고';
    if (reason.contains('판매')) return '판매';
    if (reason.startsWith('폐기')) return '폐기';
    if (reason.startsWith('추가 소모')) return '추가소모';
    if (reason.contains('보정')) return '보정';
    return '기타';
  }
}

/// 입고 1건 기록 (ERD 입고명세표 + 검수 결과 요약) — 거래처별 불일치 통계·처리 시간용
class IntakeRecord {
  IntakeRecord({
    required this.invoiceNo,
    required this.supplier,
    required this.date,
    required this.lineCount,
    required this.mismatchCount,
    required this.shortages,
    required this.seconds,
    required this.time,
    this.freeItems = const [],
    this.fingerprint = '',
    this.items = const [],
    this.amount = 0,
  });

  final String invoiceNo; // 명세표 번호
  final String supplier; // 거래처명
  final String date; // 명세표 입고일
  final int lineCount; // 품목 수 (제외 빼고)
  final int mismatchCount; // 명세표와 실물이 다른 품목 수
  final List<String> shortages; // 부족·초과 내용 ("완숙토마토 1개 부족")
  final int seconds; // 명세표 분석 ~ 승인까지 걸린 시간(초)
  final List<String> freeItems; // 덤·서비스(0원)로 받은 품목 ("바질 1팩")
  final String fingerprint; // 명세표 품목·수량 요약 (같은 명세표 중복 입고 확인용)
  final List<String> items; // 입고한 품목·받은 수량 ("완숙토마토 20개") — 명세서 보관함에서 보여 줌 (12/12)
  final int amount; // 명세서 금액 합계(원, 덤 제외). 모르면 0
  final DateTime time; // 승인 시각 (명세서 사진 칸 이름에도 씀: archive_<밀리초>)
}

/// 입고 예정(발주) 품목 한 줄 (수량은 품목 기본단위: 개·g·ml)
class ExpectedLine {
  const ExpectedLine(this.itemId, this.qty);
  final String itemId;
  final int qty;
}

/// 입고 예정 명세표: 오늘 들어올 거래처 명세표 (아직 입고 처리 전). 그 거래처 명세표를 승인하면 목록에서 빠짐
/// 12/13: [kind] 긴급·정기 발주 구분, [confirmed] 거래처가 발주를 받아 줬는지 (긴급 문자는 답장 받기 전까지 false)
class ExpectedDelivery {
  const ExpectedDelivery({
    required this.supplierId,
    required this.supplier,
    this.invoiceNo = '',
    this.date = '',
    this.summary = '',
    this.lines = const [],
    this.kind = '',
    this.planName = '',
    this.confirmed = true,
    this.sentAt = '',
  });
  final String supplierId; // 거래처ID
  final String supplier; // 거래처명
  final String invoiceNo; // 명세표 번호 (있으면)
  final String date; // 입고 예정일 yyyy-MM-dd
  final String summary; // "완숙토마토 외 5품목"
  final List<ExpectedLine> lines; // 발주한 품목·수량 (있으면 [주문대로 입고] 가능)
  final String kind; // '긴급' · '정기' · '' (예전 저장분·직접 입력)
  final String planName; // 정기 발주 이름 ("월 채소")
  final bool confirmed; // 거래처 확인됨 (예전 저장분은 확인된 것으로)
  final String sentAt; // 발주 문자 보낸 시각 "16:40"

  ExpectedDelivery copyWith({String? date, bool? confirmed}) => ExpectedDelivery(
        supplierId: supplierId,
        supplier: supplier,
        invoiceNo: invoiceNo,
        date: date ?? this.date,
        summary: summary,
        lines: lines,
        kind: kind,
        planName: planName,
        confirmed: confirmed ?? this.confirmed,
        sentAt: sentAt,
      );

  Map<String, dynamic> toMap() => {'거래처ID': supplierId, '거래처명': supplier, '명세표번호': invoiceNo, '예정일': date, '요약': summary,
        '품목': [for (final l in lines) {'품목ID': l.itemId, '수량': l.qty}],
        if (kind.isNotEmpty) '종류': kind,
        if (planName.isNotEmpty) '정기이름': planName,
        if (!confirmed) '확인': false,
        if (sentAt.isNotEmpty) '보낸시각': sentAt,
      };

  static ExpectedDelivery? fromMap(Object? m) {
    if (m is! Map) return null;
    final sup = m['거래처명'];
    if (sup is! String || sup.isEmpty) return null;
    return ExpectedDelivery(
      supplierId: (m['거래처ID'] ?? '').toString(),
      supplier: sup,
      invoiceNo: (m['명세표번호'] ?? '').toString(),
      date: (m['예정일'] ?? '').toString(),
      summary: (m['요약'] ?? '').toString(),
      lines: [
        if (m['품목'] is List)
          for (final x in m['품목'] as List)
            if (x is Map && x['품목ID'] is String && x['수량'] is num && (x['수량'] as num) > 0) ExpectedLine(x['품목ID'] as String, (x['수량'] as num).round()),
      ],
      kind: (m['종류'] ?? '').toString(),
      planName: (m['정기이름'] ?? '').toString(),
      confirmed: m['확인'] != false,
      sentAt: (m['보낸시각'] ?? '').toString(),
    );
  }
}

/// 검수 대기: 명세표 사진만 찍어 두고 나중에 검수할 입고 (사진이 폰에 있으므로 폰에 저장)
class PendingIntake {
  PendingIntake({required this.id, required this.slot, required this.savedAt, this.memo = ''});
  final String id;
  final String slot; // 사진 칸 이름 (pending_…)
  final DateTime savedAt;
  final String memo; // 거래처명 등 메모

  Map<String, dynamic> toJson() => {'id': id, 'slot': slot, 'savedAt': savedAt.millisecondsSinceEpoch, 'memo': memo};

  static PendingIntake? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], slot = j['slot'], at = j['savedAt'];
    if (id is! String || slot is! String || at is! int) return null;
    return PendingIntake(id: id, slot: slot, savedAt: DateTime.fromMillisecondsSinceEpoch(at), memo: (j['memo'] ?? '') as String);
  }
}

/// 재입고 요청 기록 (ERD 재입고요청) — 문자 초안을 만든 기록
class RestockRequest {
  RestockRequest({required this.supplier, required this.phone, required this.lines, required this.message, required this.time});
  final String supplier;
  final String phone;
  final List<String> lines; // "완숙토마토 40개"
  final String message;
  final DateTime time;
}

/// 시연용 초기 데이터: 메뉴 3개(토마토 샐러드·크림파스타·포크커틀렛)를 운영 중인 매장
/// 거래처 A 한빛식자재(농산물·식자재) / B 다온축산(축산·유제품) — 품목별 거래처는 Item.supplierId (supA·supB)로 연결
/// 12/12 시연 2부 (한빛 긴급 발주): 처음엔 부족 품목 없음.
/// 완숙토마토 36개(안전 20)·바질 160g(안전 150): 토마토 샐러드 10개 단체 주문이면 둘이 함께 안전재고 아래로 떨어지고
/// 토마토는 한빛식자재 다음 발주일(3일 뒤)보다 먼저 떨어질 것으로 나옴 → 한빛식자재 재고 부족 알림 → 긴급 발주 시연
/// 생크림 1,300ml·우유 1,300ml·베이컨 380g: 크림파스타 3개를 팔면 셋이 함께 안전재고 아래로 떨어짐 (다온축산 알림)
/// 매입 단가(unitCost)는 시연 명세표 단가 기준 (예: 돼지등심 1kg 13,000원 → 13원/g)
List<Item> seedItems() => [
      // ---- A 한빛식자재 ----
      Item(
        id: 'tomato',
        name: '완숙토마토',
        icon: '🍅',
        unit: '개',
        qty: 36,
        safe: 20,
        storage: '냉장',
        lastReceived: '2026-11-24',
        unitWeightG: 200,
        description: '낱개',
        category: '농산물',
        unitCost: 1500,
        supplierId: 'supA',
      ),
      Item(
        id: 'onion',
        name: '양파',
        icon: '🧅',
        unit: 'g',
        qty: 9000,
        safe: 5000,
        storage: '상온',
        lastReceived: '2026-11-21',
        unitWeightG: null,
        description: '15kg 망',
        category: '농산물',
        unitCost: 1.2,
        supplierId: 'supA',
      ),
      Item(
        id: 'basil',
        name: '바질',
        icon: '🌿',
        unit: 'g',
        qty: 160,
        safe: 150,
        storage: '냉장',
        lastReceived: '2026-11-21',
        unitWeightG: null,
        description: '100g 팩',
        category: '농산물',
        unitCost: 45,
        supplierId: 'supA',
      ),
      Item(
        id: 'garlic',
        name: '마늘',
        icon: '🧄',
        unit: 'g',
        qty: 800,
        safe: 300,
        storage: '냉장',
        lastReceived: '2026-11-21',
        unitWeightG: null,
        description: '깐마늘 1kg 봉',
        category: '농산물',
        unitCost: 9,
        supplierId: 'supA',
      ),
      Item(
        id: 'cabbage',
        name: '양배추',
        icon: '🥬',
        unit: 'g',
        qty: 2500,
        safe: 2000,
        storage: '냉장',
        lastReceived: '2026-11-24',
        unitWeightG: null,
        description: '1통(약 2kg)',
        category: '농산물',
        unitCost: 1.5,
        supplierId: 'supA',
      ),
      Item(
        id: 'lemon',
        name: '레몬즙 원액',
        icon: '🍋',
        unit: 'ml',
        qty: 800,
        safe: 300,
        storage: '냉장',
        lastReceived: '2026-11-21',
        unitWeightG: null,
        description: '1,000ml 병',
        category: '가공식품',
        unitCost: 6,
        supplierId: 'supA',
      ),
      Item(
        id: 'olive',
        name: '올리브오일',
        icon: '🫒',
        unit: 'ml',
        qty: 1500,
        safe: 500,
        storage: '상온',
        lastReceived: '2026-11-21',
        unitWeightG: null,
        description: '1L 병',
        category: '가공식품',
        unitCost: 15,
        supplierId: 'supA',
      ),
      Item(
        id: 'pasta',
        name: '스파게티면',
        icon: '🍝',
        unit: 'g',
        qty: 3500,
        safe: 1500,
        storage: '상온',
        lastReceived: '2026-11-24',
        unitWeightG: null,
        description: '1kg 봉',
        category: '가공식품',
        unitCost: 4.5,
        supplierId: 'supA',
      ),
      Item(
        id: 'flour',
        name: '밀가루',
        icon: '🌾',
        unit: 'g',
        qty: 1500,
        safe: 1000,
        storage: '상온',
        lastReceived: '2026-11-21',
        unitWeightG: null,
        description: '중력분 1kg 봉',
        category: '가공식품',
        unitCost: 1.5,
        supplierId: 'supA',
      ),
      Item(
        id: 'crumbs',
        name: '빵가루',
        icon: '🍞',
        unit: 'g',
        qty: 1200,
        safe: 800,
        storage: '상온',
        lastReceived: '2026-11-21',
        unitWeightG: null,
        description: '1kg 봉',
        category: '가공식품',
        unitCost: 3,
        supplierId: 'supA',
      ),
      Item(
        id: 'cutsauce',
        name: '돈가스 소스',
        icon: '🥫',
        unit: 'ml',
        qty: 1000,
        safe: 600,
        storage: '냉장',
        lastReceived: '2026-11-21',
        unitWeightG: null,
        description: '2L 통',
        category: '가공식품',
        unitCost: 4,
        supplierId: 'supA',
      ),
      // 설탕·정제염·후추: 입고만 기록하고 레시피 차감은 하지 않음 (사용자가 관리자 보정으로 직접 맞춤)
      Item(id: 'salt', name: '정제염', icon: '🧂', unit: 'g', qty: 800, safe: 200, storage: '상온', lastReceived: '2026-11-13', unitWeightG: null, description: '1kg 봉', category: '조미료', unitCost: 1.2, supplierId: 'supA'),
      Item(id: 'sugar', name: '설탕', icon: '🧂', unit: 'g', qty: 700, safe: 300, storage: '상온', lastReceived: '2026-11-13', unitWeightG: null, description: '1kg 봉', category: '조미료', unitCost: 1.5, supplierId: 'supA'),
      Item(id: 'pepper', name: '후추', icon: '🧂', unit: 'g', qty: 40, safe: 10, storage: '상온', lastReceived: '2026-11-13', unitWeightG: null, description: '50g 통', category: '조미료', unitCost: 60, supplierId: 'supA'),
      // ---- B 다온축산 ----
      Item(
        id: 'pork',
        name: '돼지등심',
        icon: '🥩',
        unit: 'g',
        qty: 2400,
        safe: 1500,
        storage: '냉장',
        lastReceived: '2026-11-25',
        unitWeightG: null,
        description: '돈가스용 1kg 팩',
        category: '축산물',
        unitCost: 13,
        supplierId: 'supB',
      ),
      Item(
        id: 'bacon',
        name: '베이컨',
        icon: '🥓',
        unit: 'g',
        qty: 380,
        safe: 300,
        storage: '냉장',
        lastReceived: '2026-11-22',
        unitWeightG: null,
        description: '1kg 팩',
        category: '축산물',
        unitCost: 15,
        supplierId: 'supB',
      ),
      Item(
        id: 'egg',
        name: '달걀',
        icon: '🥚',
        unit: '개',
        qty: 24,
        safe: 10,
        storage: '냉장',
        lastReceived: '2026-11-22',
        unitWeightG: 55,
        description: '특란 30구 판',
        category: '축산물',
        unitCost: 326.7,
        supplierId: 'supB',
      ),
      Item(
        id: 'butter',
        name: '무염버터',
        icon: '🧈',
        unit: 'g',
        qty: 600,
        safe: 225,
        storage: '냉장',
        lastReceived: '2026-11-22',
        unitWeightG: null,
        description: '450g 개',
        category: '유제품',
        unitCost: 18.9,
        supplierId: 'supB',
      ),
      Item(
        id: 'parmesan',
        name: '파마산 치즈',
        icon: '🧀',
        unit: 'g',
        qty: 350,
        safe: 100,
        storage: '냉장',
        lastReceived: '2026-11-22',
        unitWeightG: null,
        description: '227g 통',
        category: '유제품',
        unitCost: 39.6,
        supplierId: 'supB',
      ),
      Item(
        id: 'cream',
        name: '생크림',
        icon: '🥛',
        unit: 'ml',
        qty: 1300,
        safe: 900,
        storage: '냉장',
        lastReceived: '2026-11-25',
        unitWeightG: null,
        description: '1,000ml 팩',
        category: '유제품',
        unitCost: 7,
        supplierId: 'supB',
      ),
      Item(
        id: 'milk',
        name: '우유',
        icon: '🥛',
        unit: 'ml',
        qty: 1300,
        safe: 1000,
        storage: '냉장',
        lastReceived: '2026-11-25',
        unitWeightG: null,
        description: '1,000ml 팩',
        category: '유제품',
        unitCost: 2.5,
        supplierId: 'supB',
      ),
      // ---- 소모품 ----
      Item(id: 'container', name: '배달 용기', icon: '📦', unit: '개', qty: 60, safe: 20, storage: '기타', lastReceived: '2026-11-13', unitWeightG: null, description: '낱개', category: '소모품', unitCost: 150),
    ];
