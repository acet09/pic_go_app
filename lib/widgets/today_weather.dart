import 'package:flutter/material.dart';

import '../services/weather_service.dart';
import '../theme/app_colors.dart';

/// 오늘 날짜 + 현재 위치 기온. compact면 상단 바용 짧은 글씨 (예: 11.22 (일) ☀️ 12.3°C)
/// 기온을 못 가져오면 사유를 보여 주고, 누르면 다시 시도
class TodayWeather extends StatefulWidget {
  const TodayWeather({super.key, this.compact = false});
  final bool compact;

  @override
  State<TodayWeather> createState() => _TodayWeatherState();
}

class _TodayWeatherState extends State<TodayWeather> {
  WeatherNow? _w;
  String? _err;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    setState(() => _loading = true);
    final (w, err) = await WeatherService.current(force: force);
    if (!mounted) return;
    setState(() {
      _w = w;
      _err = err;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    const days = ['월', '화', '수', '목', '금', '토', '일'];
    final day = days[now.weekday - 1];
    final w = _w;
    final weather = _loading
        ? (widget.compact ? '…' : '기온 확인 중…')
        : w != null
            ? '${w.emoji} ${w.temp.toStringAsFixed(1)}°C${widget.compact || w.label.isEmpty ? '' : ' · ${w.label}'}'
            : (_err ?? '기온 확인 실패');
    final weatherText = InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: _loading ? null : () => _load(force: true),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(weather,
            style: TextStyle(fontSize: widget.compact ? 12 : 13, fontWeight: FontWeight.w700, color: w != null ? AppColors.ink : AppColors.muted)),
      ),
    );
    if (widget.compact) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${now.month}.${now.day} ($day)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
        weatherText,
      ]);
    }
    return Row(children: [
      Expanded(
        child: Text('${now.year}년 ${now.month}월 ${now.day}일 ($day)',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
      ),
      weatherText,
    ]);
  }
}
