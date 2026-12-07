import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/startup_service.dart';
import '../theme/app_colors.dart';
import 'onboarding_screen.dart';

/// 앱 시작 화면: 로고 + 다운로드 진행률 → (첫 설치) 온보딩 / (그 외) 홈
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.homeBuilder, this.service});

  /// 준비가 끝난 뒤 갈 홈 화면
  final WidgetBuilder homeBuilder;

  /// 비워 두면 실제 준비 작업([StartupService.standard])을 쓴다.
  final StartupService? service;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String _label = '준비 중…';
  double _progress = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _retry() {
    setState(() {
      _failed = false;
      _progress = 0;
      _label = '준비 중…';
    });
    _start();
  }

  Future<void> _start() async {
    try {
      final service = widget.service ?? StartupService.standard();
      await service.run((label, progress) {
        if (!mounted) return;
        setState(() {
          _label = label;
          _progress = progress;
        });
      });
      // 선택 단계가 실패했으면 잠깐 알려 줌 (앱은 계속 시작, 그 기능만 나중에 다시 시도)
      if (service.skipped.isNotEmpty && mounted) {
        setState(() => _label = '준비 완료 (나중에 다시 시도: ${service.skipped.join(', ')})');
        await Future.delayed(const Duration(milliseconds: 900));
      }
      final onboardingDone =
          !StartupService.alwaysShowOnboarding && await StartupService.isOnboardingDone();
      await Future.delayed(const Duration(milliseconds: 300)); // 100% 막대를 잠깐 보여 줌
      if (!mounted) return;
      Navigator.of(context).pushReplacement(PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 400),
        pageBuilder: (_, _, _) =>
            onboardingDone ? widget.homeBuilder(context) : OnboardingScreen(homeBuilder: widget.homeBuilder),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
      ));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              children: [
                const Spacer(flex: 3),
                // 로고가 살짝 커지면서 나타남
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutBack,
                  builder: (_, t, child) => Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Transform.scale(scale: 0.8 + 0.2 * t, child: child),
                  ),
                  child: Image.asset('assets/images/picgo_logo.png', width: 150, height: 150),
                ),
                const SizedBox(height: 18),
                const Text('픽고',
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: AppColors.ink, letterSpacing: -0.5)),
                const SizedBox(height: 6),
                const Text('사진 한 장으로, 입고부터 재고까지',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted)),
                const Spacer(flex: 3),
                if (_failed) _retryView() else _progressBar(),
                const SizedBox(height: 48),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _progressBar() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(_label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
            ),
            Text('${(_progress * 100).round()}%',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.blue)),
          ],
        ),
        const SizedBox(height: 8),
        // 막대가 끊기지 않고 부드럽게 차오르도록
        TweenAnimationBuilder<double>(
          tween: Tween(end: _progress),
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOut,
          builder: (_, value, _) => ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 6,
              backgroundColor: AppColors.barTrack,
              valueColor: const AlwaysStoppedAnimation(AppColors.blue),
            ),
          ),
        ),
      ],
    );
  }

  Widget _retryView() {
    return Column(
      children: [
        const Text('데이터를 받지 못했어요. 인터넷 연결을 확인해 주세요.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.red, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: _retry,
          style: FilledButton.styleFrom(backgroundColor: AppColors.blue),
          child: const Text('다시 시도'),
        ),
      ],
    );
  }
}
