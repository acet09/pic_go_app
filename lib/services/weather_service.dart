import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:geolocator/geolocator.dart';

/// 현재 기온 (Open-Meteo, API 키 없이 사용)
class WeatherNow {
  WeatherNow({required this.temp, required this.code});
  final double temp;
  final int code; // WMO 날씨 코드

  String get label => switch (code) {
        0 => '맑음',
        1 || 2 => '구름 조금',
        3 => '흐림',
        45 || 48 => '안개',
        >= 51 && <= 67 => '비',
        >= 71 && <= 77 => '눈',
        >= 80 && <= 82 => '소나기',
        85 || 86 => '눈',
        >= 95 => '뇌우',
        _ => '',
      };

  String get emoji => switch (code) {
        0 => '☀️',
        1 || 2 => '🌤️',
        3 || 45 || 48 => '☁️',
        >= 51 && <= 67 => '🌧️',
        >= 80 && <= 82 => '🌧️',
        >= 71 && <= 77 => '🌨️',
        85 || 86 => '🌨️',
        >= 95 => '⛈️',
        _ => '🌡️',
      };
}

/// 휴대폰 현재 위치로 기온 조회. 결과 또는 실패 사유(짧은 문구)를 돌려줌
class WeatherService {
  WeatherService._();

  static WeatherNow? _cache;
  static DateTime? _cachedAt;

  static Future<(WeatherNow?, String?)> current({bool force = false}) async {
    if (!force && _cache != null && _cachedAt != null && DateTime.now().difference(_cachedAt!) < const Duration(minutes: 30)) {
      return (_cache, null);
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return (null, '위치 꺼짐');
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return (null, '위치 권한 없음');

      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 10)),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) return (null, '위치 확인 실패');

      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': pos.latitude.toStringAsFixed(3),
        'longitude': pos.longitude.toStringAsFixed(3),
        'current': 'temperature_2m,weather_code',
        'timezone': 'auto',
      });
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client.getUrl(uri);
        final res = await req.close().timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) return (null, '기온 확인 실패');
        final body = await res.transform(utf8.decoder).join();
        final cur = (jsonDecode(body) as Map<String, dynamic>)['current'] as Map<String, dynamic>?;
        final t = cur?['temperature_2m'];
        if (t is! num) return (null, '기온 확인 실패');
        _cache = WeatherNow(temp: t.toDouble(), code: (cur?['weather_code'] as num?)?.toInt() ?? -1);
        _cachedAt = DateTime.now();
        return (_cache, null);
      } finally {
        client.close();
      }
    } catch (_) {
      return (null, '기온 확인 실패');
    }
  }
}
