import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/market.dart';
import '../secrets.dart';

/// 시세 불러오기 결과
class MarketLoad {
  MarketLoad({required this.rows, this.fetchedAt, this.fromCache = false, this.error});
  final List<MarketPrice> rows;

  /// 이 값을 서버에서 받은 시각 (저장해 둔 값이면 그때 시각)
  final DateTime? fetchedAt;

  /// 서버에서 못 받아 폰에 저장해 둔 값을 쓴 경우
  final bool fromCache;

  /// 실패 사유 (짧은 문구). 성공이면 null
  final String? error;
}

/// 공공 도매 시세 (한국농수산식품유통공사 '최근일자 도,소매가격정보' · 공공데이터포털, 인증키는 lib/secrets.dart)
/// 한 번 호출하면 전 품목의 조사일 가격과 1주일·1개월·1년 전 가격이 함께 온다.
/// 마지막으로 받은 응답을 폰에 저장해 두고, 네트워크가 안 되면 그 값을 돌려준다 (발표장 대비).
class MarketPriceService {
  MarketPriceService._();

  static const _bodyKey = 'market_price_body';
  static const _atKey = 'market_price_at';

  static Future<MarketLoad> load() async {
    String? error;
    if (dataGoKrKey.trim().isEmpty) {
      error = '인증키 없음';
    } else {
      try {
        final uri = Uri.https('apis.data.go.kr', '/B552845/recent/price', {
          'serviceKey': dataGoKrKey.trim(),
          'pageNo': '1',
          'numOfRows': '1000',
          'returnType': 'json',
        });
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
        try {
          final req = await client.getUrl(uri);
          final res = await req.close().timeout(const Duration(seconds: 15));
          final body = await res.transform(utf8.decoder).join();
          if (res.statusCode == 200) {
            final rows = parseMarketRows(jsonDecode(body));
            if (rows.isNotEmpty) {
              final now = DateTime.now();
              try {
                final p = await SharedPreferences.getInstance();
                await p.setString(_bodyKey, body);
                await p.setString(_atKey, now.toIso8601String());
              } catch (_) {
                // 저장 실패는 무시 (이번 값은 그대로 사용)
              }
              return MarketLoad(rows: rows, fetchedAt: now);
            }
            error = '최근 조사 자료 없음';
          } else {
            error = '시세 서버 응답 오류 (${res.statusCode})';
          }
        } finally {
          client.close();
        }
      } catch (_) {
        error = '시세 서버 연결 실패';
      }
    }
    // 실패: 저장해 둔 마지막 값 (오래된 조사분도 보여 주되 화면에 조사일을 같이 표시)
    try {
      final p = await SharedPreferences.getInstance();
      final body = p.getString(_bodyKey);
      final at = DateTime.tryParse(p.getString(_atKey) ?? '');
      if (body != null) {
        final rows = parseMarketRows(jsonDecode(body), maxAgeDays: 90);
        if (rows.isNotEmpty) return MarketLoad(rows: rows, fetchedAt: at, fromCache: true, error: error);
      }
    } catch (_) {
      // 저장된 값 없음
    }
    return MarketLoad(rows: const [], error: error);
  }
}
