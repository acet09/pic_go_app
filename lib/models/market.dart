/// 공공 도매 시세 한 줄 (한국농수산식품유통공사 '최근일자 도,소매가격정보', 공공데이터포털)
/// 앱은 이 값을 그대로 보여 주기만 한다. 오를지 내릴지 예측하거나 얼마나 사라고 권하지 않는다 (판단은 사장님).
class MarketPrice {
  MarketPrice({
    required this.itemCode,
    required this.itemName,
    required this.kindCode,
    required this.kindName,
    required this.gradeCode,
    required this.gradeName,
    required this.seCode,
    required this.seName,
    required this.unitText,
    required this.date,
    required this.price,
    this.dayAgo,
    this.weekAgo,
    this.monthAgo,
    this.yearAgo,
  });

  final String itemCode; // 품목코드 (245 = 양파)
  final String itemName; // 품목명 ("깐마늘(국산)")
  final String kindCode; // 품종코드
  final String kindName; // 품종명 ("깐마늘(대서)")
  final String gradeCode; // 04 상품, 05 중품
  final String gradeName;
  final String seCode; // 01 소매, 02 중도매
  final String seName;
  final String unitText; // 조사 단위 ("15kg", "1포기")
  final DateTime date; // 조사일
  final double price; // 조사일 평균가격 (조사 단위 기준, 원)
  final double? dayAgo; // 1일 전(직전 조사일) 가격
  final double? weekAgo; // 1주일 전 가격
  final double? monthAgo; // 1개월 전 가격
  final double? yearAgo; // 1년 전 가격

  static double? _pct(double now, double? before) => before == null || before <= 0 ? null : (now - before) / before * 100;

  /// 1주일 전·1개월 전·1년 전과 비교한 등락률(%). 비교할 가격이 없으면 null
  double? get dayPct => _pct(price, dayAgo);
  double? get weekPct => _pct(price, weekAgo);
  double? get monthPct => _pct(price, monthAgo);
  double? get yearPct => _pct(price, yearAgo);

  /// "양파 상품" / "깐마늘(대서) 상품"
  String get label => '${kindName.isEmpty ? itemName : kindName} $gradeName'.trim();

  /// 조사일 "12/1"
  String get dateText => '${date.month}/${date.day}';
}

double? _num(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '').trim());
  return null;
}

/// API 응답(JSON)을 시세 목록으로. 조사일이 [now] 기준 [maxAgeDays]일보다 오래된 줄은 버린다
/// (응답에 2011년·2022년 같은 예전 조사분이 섞여 있음).
List<MarketPrice> parseMarketRows(Object? json, {DateTime? now, int maxAgeDays = 30}) {
  final today = now ?? DateTime.now();
  Object? items = json;
  if (json is Map) {
    final body = (json['response'] as Map?)?['body'] as Map?;
    final raw = body?['items'];
    items = raw is Map ? raw['item'] : raw;
  }
  if (items is Map) items = [items]; // 한 줄뿐이면 목록이 아니라 객체로 올 수 있음
  if (items is! List) return [];
  final out = <MarketPrice>[];
  for (final r in items.whereType<Map>()) {
    final ymd = '${r['exmn_ymd'] ?? ''}';
    final price = _num(r['exmn_dd_prc']);
    if (ymd.length != 8 || price == null || price <= 0) continue;
    final date = DateTime.tryParse('${ymd.substring(0, 4)}-${ymd.substring(4, 6)}-${ymd.substring(6, 8)}');
    if (date == null || today.difference(date).inDays > maxAgeDays) continue;
    out.add(MarketPrice(
      itemCode: '${r['item_cd'] ?? ''}',
      itemName: '${r['item_nm'] ?? ''}',
      kindCode: '${r['vrty_cd'] ?? ''}',
      kindName: '${r['vrty_nm'] ?? ''}',
      gradeCode: '${r['grd_cd'] ?? ''}',
      gradeName: '${r['grd_nm'] ?? ''}',
      seCode: '${r['se_cd'] ?? ''}',
      seName: '${r['se_nm'] ?? ''}',
      unitText: '${r['unit_sz'] ?? ''}${r['unit'] ?? ''}',
      date: date,
      price: price,
      dayAgo: _num(r['dd1_bfr_prc']),
      weekAgo: _num(r['ww1_bfr_prc']),
      monthAgo: _num(r['mm1_bfr_prc']),
      yearAgo: _num(r['yy1_bfr_prc']),
    ));
  }
  return out;
}

/// 시세를 연결하지 않는 분류 (가공품·유제품 등은 원물 시세와 다른 물건: '레몬즙 원액' ≠ 레몬)
const marketSkipCategories = {'가공식품', '소모품', '조미료', '유제품'};

/// 시세 품목명에서 찾을 낱말: "깐마늘(국산)" → [깐마늘, 마늘]
List<String> _keysOf(String marketName) {
  final base = marketName.replaceAll(RegExp(r'\(.*?\)'), '').replaceAll(' ', '');
  return [base, if (base.startsWith('깐') && base.length > 2) base.substring(1)];
}

/// 우리 매장 품목에 맞는 시세 한 줄. 없으면 null.
/// 이름에 시세 품목명이 들어 있으면 연결 (가장 긴 이름 우선: '양배추'는 '배추'가 아니라 '양배추').
/// 같은 품목에 여러 줄이 있으면 중도매 → 상품 등급 → 최근 조사일 → 품종코드 순으로 고른다.
MarketPrice? matchMarket(String itemName, String category, List<MarketPrice> rows) {
  if (marketSkipCategories.contains(category)) return null;
  final name = itemName.replaceAll(' ', '');
  if (name.isEmpty) return null;
  var bestLen = 0;
  String? bestCode;
  for (final r in rows) {
    for (final k in _keysOf(r.itemName)) {
      final hit = k.length >= 2 ? name.contains(k) : name == k;
      if (hit && k.length > bestLen) {
        bestLen = k.length;
        bestCode = r.itemCode;
      }
    }
  }
  if (bestCode == null) return null;
  int score(MarketPrice r) => (r.seCode == '02' ? 100 : 0) + (r.gradeCode == '04' ? 10 : 0);
  final same = rows.where((r) => r.itemCode == bestCode).toList()
    ..sort((a, b) {
      final s = score(b) - score(a);
      if (s != 0) return s;
      final d = b.date.compareTo(a.date);
      return d != 0 ? d : a.kindCode.compareTo(b.kindCode); // 같은 조건이면 품종코드 순 (항상 같은 줄이 나오게)
    });
  return same.first;
}
