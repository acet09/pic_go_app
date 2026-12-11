import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/daily_price.dart';
import '../secrets.dart';

/// 일별 시세 불러오기 결과
class DailyPriceLoad {
  DailyPriceLoad({this.trends = const {}, this.error, this.fromCache = false});

  /// 시세 품목 이름 → 며칠 치 흐름
  final Map<String, PriceTrend> trends;

  /// 실패 사유 (짧은 문구). 성공이면 null
  final String? error;

  /// 이번에 새로 받지 못하고 저장해 둔 값만 쓴 경우
  final bool fromCache;
}

/// 가락시장 일별 정산 시세 (한국농수산식품유통공사 '전국 공영도매시장 정산정보' · 공공데이터포털, 인증키는 lib/secrets.dart)
///
/// - 하루치를 품목 이름별 1kg 평균가로 줄여 폰에 저장한다. 지난 날짜는 한 번만 받는다.
/// - 처음 한 번(또는 품목이 바뀌었을 때·7일마다)은 하루치 전체(가락 12/10 기준 약 4,200건·2.5MB)를 받아
///   품목코드를 알아 두고, 그다음부터는 우리 품목의 코드만 골라 받는다 (데이터 사용량 줄이기).
/// - 품목코드 = '대분류-중분류' (중분류 번호는 대분류마다 따로 매김: 양파 12-01, 감자 05-01)
/// - 정산이 끝나지 않았을 수 있는 최근 2일은 다시 받는다. 오늘은 빼고 어제까지 [_days]일.
class DailyPriceService {
  DailyPriceService._();

  /// 서울 가락시장
  static const marketCode = '110001';
  static const marketName = '가락시장';

  static const _cacheKey = 'daily_price_v2'; // v2: 품목코드를 대분류-중분류로
  static const _days = 9; // 어제부터 9일 (1주 전과 비교할 수 있게, 휴장일 하루 여유)

  static String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// [items]: 우리 매장 품목 (이름, 분류)
  static Future<DailyPriceLoad> load(List<(String, String)> items, {DateTime? now}) async {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final dayKeys = [for (var i = 1; i <= _days; i++) _ymd(today.subtract(Duration(days: i)))];
    final cache = await _Cache.read();
    cache.days.removeWhere((k, _) => !dayKeys.contains(k));

    final key = dataGoKrKey.trim();
    if (key.isEmpty) return DailyPriceLoad(trends: cache.trends(), error: '인증키 없음', fromCache: true);

    String? error;
    var okCount = 0, tryCount = 0;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      // 1) 품목코드 알아 두기: 하루치 전체 (가장 최근 거래일)
      final itemNames = {for (final (name, _) in items) name}.toList()..sort();
      final namesSig = itemNames.join('|');
      final codesAge = DateTime.tryParse(cache.codesAt) == null ? 999 : today.difference(DateTime.parse(cache.codesAt)).inDays;
      if (cache.codes.isEmpty || codesAge >= 7 || cache.codesFor != namesSig) {
        for (final day in dayKeys.take(3)) {
          tryCount++;
          final rows = await _fetchAll(client, key, day);
          okCount++;
          if (rows.isEmpty) continue; // 휴장일
          final codes = <String, Set<String>>{};
          for (final r in rows) {
            final l = '${r['gds_lclsf_cd'] ?? ''}', m = '${r['gds_mclsf_cd'] ?? ''}';
            if (l.isEmpty || m.isEmpty) continue;
            // 이 코드에 속한 이름 (summarizeDay가 만드는 이름과 같게)
            codes['$l-$m'] ??= {};
            codes['$l-$m']!.addAll(summarizeDay([r]).keys.where((k) => !k.endsWith(allTag)));
            final mName = priceName(r['gds_mclsf_nm']);
            if (mName.isNotEmpty) codes['$l-$m']!.add(mName); // 수입만 있는 품목도 중분류 이름은 남김
          }
          cache.codes = {for (final e in codes.entries) e.key: e.value.toList()};
          cache.codesAt = _ymd(today);
          cache.codesFor = namesSig;
          cache.days[day] = _Day(at: DateTime.now(), all: true, got: codes.keys.toSet(), rows: summarizeDay(rows));
          break;
        }
      }

      // 2) 우리 품목에 맞는 코드
      final allNames = cache.codes.values.expand((e) => e).toSet();
      final need = <String>{};
      for (final (name, category) in items) {
        final hit = matchPriceName(name, category, allNames);
        if (hit == null) continue;
        cache.codes.forEach((code, names) {
          if (names.contains(hit)) need.add(code);
        });
      }

      // 3) 날짜마다 빠진 코드만 받기 (최근 2일은 정산이 덜 됐을 수 있어 다시)
      final tasks = <(String, String)>[];
      final perDay = <String, int>{};
      for (final day in dayKeys) {
        final e = cache.days[day];
        final settled = e != null && e.at.isAfter(DateTime.parse(day).add(const Duration(days: 2)));
        final fresh = e != null && DateTime.now().difference(e.at).inMinutes < 30; // 방금 받은 날 (코드 알아 볼 때 받은 하루치 등)
        final codes = settled || fresh ? need.difference(e.got) : need;
        for (final c in codes) {
          tasks.add((day, c));
          perDay[day] = (perDay[day] ?? 0) + 1;
        }
      }
      final fetched = <String, Map<String, List<Map>>>{}; // 날짜 → 코드 → 기록
      final failedDays = <String>{};
      String? firstError;
      // 한 번에 하나씩 (동시에 보내면 초당 요청 제한에 걸림, 12/11 확인)
      await _pool(tasks.take(200).toList(), 1, (t) async {
        final (day, code) = t;
        tryCount++;
        try {
          final rows = await _fetchAll(client, key, day, code: code);
          okCount++;
          (fetched[day] ??= {})[code] = rows;
        } on _PriceError catch (e) {
          failedDays.add(day);
          firstError ??= e.message;
          if (e.fatal) rethrow; // 인증키 문제면 나머지도 실패하므로 그만
        } catch (_) {
          failedDays.add(day);
          firstError ??= '시세 서버 연결 실패';
        }
      });
      error = firstError;
      fetched.forEach((day, byCode) {
        final old = cache.days[day];
        final rows = {...?old?.rows};
        final got = {...?old?.got};
        byCode.forEach((code, list) {
          // 이 코드에 속한 예전 값은 지우고 새로 넣음
          for (final name in cache.codes[code] ?? const <String>[]) {
            rows.remove(name);
            rows.remove('$name$allTag');
          }
          rows.addAll(summarizeDay(list));
          got.add(code);
        });
        final complete = !failedDays.contains(day) && byCode.length >= (perDay[day] ?? 0);
        cache.days[day] = _Day(at: complete ? DateTime.now() : (old?.at ?? DateTime(2000)), all: old?.all ?? false, got: got, rows: rows);
      });
    } on _PriceError catch (e) {
      error = e.message;
    } catch (_) {
      error = '시세 서버 연결 실패';
    } finally {
      client.close();
    }
    await cache.write();
    return DailyPriceLoad(trends: cache.trends(), error: error, fromCache: tryCount > 0 && okCount == 0);
  }

  /// 하루치(코드를 주면 그 품목만) 기록을 모든 페이지 다 받아 옴
  static Future<List<Map>> _fetchAll(HttpClient client, String key, String day, {String? code}) async {
    final out = <Map>[];
    for (var page = 1; page <= 30; page++) {
      final (rows, total) = await _fetchPage(client, key, day, code, page);
      out.addAll(rows);
      if (rows.isEmpty || out.length >= total) break;
    }
    return out;
  }

  /// [code] = '대분류-중분류' (없으면 하루치 전체)
  static Future<(List<Map>, int)> _fetchPage(HttpClient client, String key, String day, String? code, int page) async {
    final lm = code?.split('-');
    final uri = Uri.https('apis.data.go.kr', '/B552845/katSale/trades', {
      'serviceKey': key,
      'pageNo': '$page',
      'numOfRows': '1000',
      'returnType': 'json',
      'cond[trd_clcln_ymd::EQ]': day,
      'cond[whsl_mrkt_cd::EQ]': marketCode,
      if (lm != null && lm.length == 2) ...{'cond[gds_lclsf_cd::EQ]': lm[0], 'cond[gds_mclsf_cd::EQ]': lm[1]},
    });
    // 초당 요청 수 제한(429)에 걸리면 잠깐 쉬었다가 다시 (최대 3번)
    for (var attempt = 0;; attempt++) {
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res.transform(utf8.decoder).join();
      final parsed = _parse(res.statusCode, body);
      if (parsed != null) return parsed;
      if (attempt < 3 && (res.statusCode == 429 || body.contains('PER_SECOND'))) {
        await Future<void>.delayed(Duration(milliseconds: 1500 * (attempt + 1)));
        continue;
      }
      throw _PriceError.from(res.statusCode, body);
    }
  }

  /// 응답 → (기록 목록, 전체 개수). 형식이 다르면 null
  static (List<Map>, int)? _parse(int status, String body) {
    if (status != 200) return null;
    try {
      final json = jsonDecode(body);
      final b = (json is Map ? json['response'] : null) is Map ? (json['response'] as Map)['body'] : null;
      if (b is! Map) return null;
      final raw = b['items'];
      Object? items = raw is Map ? raw['item'] : raw;
      if (items is Map) items = [items];
      final rows = items is List ? items.whereType<Map>().toList() : <Map>[];
      final total = int.tryParse('${b['totalCount'] ?? ''}') ?? rows.length;
      return (rows, total);
    } catch (_) {
      return null;
    }
  }

  /// 작업을 [n]개씩 동시에
  static Future<void> _pool<T>(List<T> tasks, int n, Future<void> Function(T) run) async {
    var i = 0;
    Future<void> worker() async {
      while (i < tasks.length) {
        await run(tasks[i++]);
      }
    }

    await Future.wait([for (var k = 0; k < n; k++) worker()]);
  }
}

class _PriceError implements Exception {
  _PriceError(this.message, {this.fatal = false});
  final String message;

  /// 인증키 문제처럼 다시 해도 안 되는 실패
  final bool fatal;

  factory _PriceError.from(int status, String body) {
    if (body.contains('SERVICE_KEY_IS_NOT_REGISTERED') || body.contains('등록되지 않은 서비스키')) {
      return _PriceError('시세 서비스 신청 필요', fatal: true);
    }
    if (body.contains('SERVICE_KEY') || body.contains('NO_OPENAPI_SERVICE')) return _PriceError('시세 인증 오류', fatal: true);
    if (body.contains('PER_SECOND')) return _PriceError('시세 서버가 바빠요');
    if (body.contains('LIMITED_NUMBER')) return _PriceError('오늘 시세 조회 한도 초과', fatal: true);
    return _PriceError('시세 서버 응답 오류 ($status)');
  }
}

/// 하루치 저장 값
class _Day {
  _Day({required this.at, required this.all, required this.got, required this.rows});

  /// 마지막으로 받은 시각 (날짜보다 2일 넘게 지나서 받았으면 다시 안 받음)
  final DateTime at;

  /// 하루치 전체를 받았는지
  final bool all;

  /// 받아 둔 품목코드 ('대분류-중분류')
  final Set<String> got;
  final Map<String, DayPrice> rows;

  Map<String, Object> toJson() => {
        'at': at.toIso8601String(),
        'all': all,
        'got': got.toList(),
        'rows': {for (final e in rows.entries) e.key: e.value.toJson()},
      };

  static _Day? fromJson(Object? v) {
    if (v is! Map) return null;
    final rows = <String, DayPrice>{};
    final raw = v['rows'];
    if (raw is Map) {
      raw.forEach((k, p) {
        if (DayPrice.fromJson(p) case final d?) rows['$k'] = d;
      });
    }
    return _Day(
      at: DateTime.tryParse('${v['at'] ?? ''}') ?? DateTime(2000),
      all: v['all'] == true,
      got: {for (final c in (v['got'] as List?) ?? const []) '$c'},
      rows: rows,
    );
  }
}

/// 폰에 저장해 두는 값 (SharedPreferences, JSON 한 덩어리)
class _Cache {
  Map<String, List<String>> codes = {}; // 품목코드('대분류-중분류') → 그 코드의 이름들
  String codesAt = ''; // 코드를 알아 둔 날
  String codesFor = ''; // 그때의 우리 품목 이름 (바뀌면 다시 알아 봄)
  Map<String, _Day> days = {};

  Map<String, PriceTrend> trends() => buildTrends({for (final e in days.entries) e.key: e.value.rows});

  static Future<_Cache> read() async {
    final c = _Cache();
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(DailyPriceService._cacheKey);
      if (s == null) return c;
      final j = jsonDecode(s);
      if (j is! Map) return c;
      final codes = j['codes'];
      if (codes is Map) {
        c.codes = {for (final e in codes.entries) '${e.key}': [for (final x in (e.value as List?) ?? const []) '$x']};
      }
      c.codesAt = '${j['codesAt'] ?? ''}';
      c.codesFor = '${j['codesFor'] ?? ''}';
      final days = j['days'];
      if (days is Map) {
        days.forEach((k, v) {
          if (_Day.fromJson(v) case final d?) c.days['$k'] = d;
        });
      }
    } catch (_) {
      // 저장 값이 깨졌으면 처음부터
    }
    return c;
  }

  Future<void> write() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        DailyPriceService._cacheKey,
        jsonEncode({
          'codes': codes,
          'codesAt': codesAt,
          'codesFor': codesFor,
          'days': {for (final e in days.entries) e.key: e.value.toJson()},
        }),
      );
    } catch (_) {
      // 저장 실패는 무시 (이번 값은 그대로 사용)
    }
  }
}
