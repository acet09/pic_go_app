import 'market.dart' show marketSkipCategories;

/// 일별 도매 시세 (한국농수산식품유통공사 '전국 공영도매시장 정산정보', 공공데이터포털)
/// 하루치 정산 기록을 품목 이름별 1kg 평균가로 묶어 두고, 며칠 치를 이어 오르내림을 본다.
/// 앱은 오르내림 사실만 보여 준다. 얼마나 사라고 권하지 않는다 (판단은 사장님).

/// 하루 · 한 품목 요약
class DayPrice {
  const DayPrice(this.perKg, this.kg);

  /// 1kg 평균가 (거래량 가중, 원)
  final double perKg;

  /// 거래량 (kg)
  final double kg;

  List<double> toJson() => [perKg, kg];

  static DayPrice? fromJson(Object? v) {
    if (v is! List || v.length < 2) return null;
    final p = _num(v[0]), k = _num(v[1]);
    return p == null || k == null ? null : DayPrice(p, k);
  }
}

double? _num(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '').trim());
  return null;
}

/// 시세 품목 이름 정리: "양파(일반)" → "양파", 띄어쓰기 없앰
String priceName(Object? raw) => '${raw ?? ''}'.replaceAll(RegExp(r'\(.*?\)'), '').replaceAll(' ', '').trim();

/// 수입산까지 합친 값의 키 꼬리표 ('레몬#전체'). 국산 거래가 드문 품목은 이 값으로 흐름을 본다
const allTag = '#전체';

/// 수입산 기록: 소분류 이름에 '수입'이 있거나 산지코드가 80(외국)으로 시작
bool isImportRow(Map r) => '${r['gds_sclsf_nm'] ?? ''}'.contains('수입') || '${r['plor_cd'] ?? ''}'.startsWith('80');

/// 하루치 정산 기록(JSON item 목록)을 품목 이름별 1kg 평균가로 묶음.
/// kg·g 단위 기록만 쓴다 (개·단·속은 무게로 바꿀 수 없어 뺌).
/// - 중분류명('양파') = 국산만, '양파#전체' = 수입산까지 (12/10 가락 마늘: 수입 마늘쫑이 섞이면 1kg 7,000원 → 5,700원)
/// - 소분류명('깐마늘대서', '찰토마토' 등) = 국산만. '기타'는 여러 품목에 같은 이름이라 뺌
Map<String, DayPrice> summarizeDay(Iterable<Map> rows) {
  final money = <String, double>{}; // Σ(1kg가 × kg)
  final weight = <String, double>{}; // Σkg
  for (final r in rows) {
    final unitQty = _num(r['unit_qty']);
    final avg = _num(r['avgprc']);
    if (unitQty == null || unitQty <= 0 || avg == null || avg <= 0) continue;
    final unit = '${r['unit_nm'] ?? ''}'.trim().toLowerCase();
    final kgPerUnit = unit == 'kg' ? unitQty : (unit == 'g' ? unitQty / 1000 : null);
    if (kgPerUnit == null) continue;
    final perKg = avg / kgPerUnit;
    if (perKg < 10 || perKg > 2000000) continue; // 단위가 잘못 들어간 줄
    // 거래 무게: 총가격 ÷ 평균가 = 거래 단위 수 (없으면 1단위로 셈)
    final tot = _num(r['totprc']);
    final kg = (tot != null && tot > 0 ? tot / avg : 1) * kgPerUnit;
    final mName = priceName(r['gds_mclsf_nm']);
    final sName = priceName(r['gds_sclsf_nm']);
    final imported = isImportRow(r);
    final keys = {
      if (mName.isNotEmpty) '$mName$allTag',
      if (!imported && mName.isNotEmpty) mName,
      if (!imported && sName.length >= 2 && sName != '기타') sName,
    };
    for (final name in keys) {
      money[name] = (money[name] ?? 0) + perKg * kg;
      weight[name] = (weight[name] ?? 0) + kg;
    }
  }
  return {
    for (final e in weight.entries)
      if (e.value > 0) e.key: DayPrice(money[e.key]! / e.value, e.value),
  };
}

double? _pct(double now, double before) => before <= 0 ? null : (now - before) / before * 100;

/// 한 품목의 며칠 치 시세 (오래된 날 → 최근)
class PriceTrend {
  PriceTrend(this.name, this.days);

  /// 시세 품목 이름 ('양파')
  final String name;
  final List<(DateTime, DayPrice)> days;

  DayPrice get last => days.last.$2;
  DateTime get lastDate => days.last.$1;

  /// 흐름선용 최근 5일
  List<(DateTime, DayPrice)> get recent => days.length <= 5 ? days : days.sublist(days.length - 5);

  /// 3일 연속 오름 = 1, 내림 = -1, 아니면 0 (최근 3번 모두 전날보다 올랐/내렸을 때)
  int get streak {
    if (days.length < 4) return 0;
    final p = [for (final d in days.sublist(days.length - 4)) d.$2.perKg];
    if (p[0] < p[1] && p[1] < p[2] && p[2] < p[3]) return 1;
    if (p[0] > p[1] && p[1] > p[2] && p[2] > p[3]) return -1;
    return 0;
  }

  /// 3일 동안 바뀐 비율(%) (3일 연속일 때 배지에 씀)
  double? get streakPct => days.length < 4 ? null : _pct(last.perKg, days[days.length - 4].$2.perKg);

  /// 바로 전 거래일보다 (%)
  double? get dayPct => days.length < 2 ? null : _pct(last.perKg, days[days.length - 2].$2.perKg);

  /// 1주 전보다 (%): 마지막 날보다 7일 이상 앞선 날 중 가장 가까운 날과 비교
  double? get weekPct {
    for (var i = days.length - 2; i >= 0; i--) {
      if (lastDate.difference(days[i].$1).inDays >= 7) return _pct(last.perKg, days[i].$2.perKg);
    }
    return null;
  }
}

/// 날짜별 하루치 요약('yyyy-MM-dd' → 이름 → 시세)을 품목 이름별 흐름으로 바꿈.
/// 국산 값이 있는 날이 수입 포함 값이 있는 날의 70% 이상이면 국산으로, 아니면 수입산까지 합친 값으로 본다
/// (레몬처럼 국산 거래가 있다 없다 하면 날마다 값이 크게 뛰어 보이므로).
Map<String, PriceTrend> buildTrends(Map<String, Map<String, DayPrice>> byDay) {
  final dates = byDay.keys.toList()..sort();
  final out = <String, List<(DateTime, DayPrice)>>{};
  for (final d in dates) {
    final date = DateTime.tryParse(d);
    if (date == null) continue;
    byDay[d]!.forEach((name, p) => (out[name] ??= []).add((date, p)));
  }
  final result = <String, PriceTrend>{};
  final names = {for (final k in out.keys) k.endsWith(allTag) ? k.substring(0, k.length - allTag.length) : k};
  for (final name in names) {
    final dom = out[name], all = out['$name$allTag'];
    final pick = dom != null && dom.length >= (all?.length ?? 0) * 0.7 ? dom : (all ?? dom!);
    result[name] = PriceTrend(name, pick);
  }
  return result;
}

/// 우리 매장 품목에 맞는 시세 이름. 품목 이름에 들어 있는 가장 긴 이름 ('완숙토마토'는 '토마토'보다 '완숙토마토')
/// 한 글자 이름('배'·'파')은 품목 이름과 똑같을 때만. 가공품·소모품 등은 연결하지 않음.
String? matchPriceName(String itemName, String category, Iterable<String> names) {
  if (marketSkipCategories.contains(category)) return null;
  final name = itemName.replaceAll(' ', '');
  if (name.isEmpty) return null;
  String? best;
  for (final k in names) {
    final hit = k.length >= 2 ? name.contains(k) : name == k;
    if (hit && (best == null || k.length > best.length)) best = k;
  }
  return best;
}
