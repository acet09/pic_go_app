import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/startup_service.dart';
import '../theme/app_colors.dart';
import '../widgets/live_camera.dart';
import 'intake_screen.dart';
import 'stock_screen.dart';

/// 3페이지 안내 (표시 시점은 StartupService.alwaysShowOnboarding로 정함) (기획안의 기능 흐름 순서)
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.homeBuilder, this.replay = false});

  /// 설정에서 다시 보기: 끝나면 이전 화면으로 돌아감
  final bool replay;

  final WidgetBuilder homeBuilder;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const _pages = [
    _PageData(
      tag: '입고 검수',
      title: '사진 한 장으로\n입고 등록',
      body: '입고명세표를 촬영하면\n품목과 수량이 자동으로 입력돼요.',
      preview: IntakeScreen(),
    ),
    _PageData(
      tag: '실물 확인',
      title: '바코드·원탭으로\n실물 확인',
      body: '명세표와 실물을 대조하고,\n승인하면 재고에 바로 반영돼요.',
      preview: StockScreen(),
    ),
    _PageData(
      tag: 'POS 연동',
      title: '주문이 들어오면\n재고 자동 차감',
      body: 'POS 주문마다 레시피만큼 재고가 바로 줄고,\n부족한 재료를 알려 줘요.',
      preview: StockScreen(),
    ),
  ];

  final _controller = PageController();
  int _index = 0;

  bool get _isLast => _index == _pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await StartupService.markOnboardingDone();
    if (!mounted) return;
    if (widget.replay) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: widget.homeBuilder));
  }

  void _next() {
    if (_isLast) {
      _finish();
    } else {
      _controller.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: SafeArea(
          child: Column(
            children: [
              // 건너뛰기 (마지막 페이지에서는 숨김)
              SizedBox(
                height: 48,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _isLast
                      ? null
                      : TextButton(
                          onPressed: _finish,
                          child: const Text('건너뛰기',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted)),
                        ),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _pages.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (_, i) => _OnboardingPage(data: _pages[i], step: i + 1),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _pages.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == _index ? 20 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: i == _index ? AppColors.blue : const Color(0xFFCBD5E3),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton(
                        onPressed: _next,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.blue,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text(_isLast ? '시작하기' : '다음',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageData {
  const _PageData({required this.tag, required this.title, required this.body, required this.preview});
  final String tag;
  final String title;
  final String body;
  final Widget preview;
}

class _OnboardingPage extends StatelessWidget {
  const _OnboardingPage({required this.data, required this.step});
  final _PageData data;
  final int step;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Expanded(child: Center(child: _PhonePreview(child: data.preview))),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: AppColors.blueLight, borderRadius: BorderRadius.circular(99)),
            child: Text('STEP $step · ${data.tag}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.blue)),
          ),
          const SizedBox(height: 10),
          Text(data.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 22, height: 1.3, fontWeight: FontWeight.w900, color: AppColors.ink, letterSpacing: -0.4)),
          const SizedBox(height: 10),
          Text(data.body,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, height: 1.5, fontWeight: FontWeight.w600, color: AppColors.muted)),
        ],
      ),
    );
  }
}

/// 실제 앱 화면을 휴대폰 틀 안에 축소해서 보여 준다. (누르거나 입력할 수 없음)
class _PhonePreview extends StatelessWidget {
  const _PhonePreview({required this.child});
  final Widget child;

  // 축소하기 전 원래 화면 크기 (일반 휴대폰 크기)
  static const _screenSize = Size(390, 760);

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: _screenSize.width / _screenSize.height,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(28),
          boxShadow: const [BoxShadow(color: Color(0x2216263C), blurRadius: 24, offset: Offset(0, 10))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: IgnorePointer(
            child: ExcludeFocus(
              child: FittedBox(
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                child: SizedBox.fromSize(
                  size: _screenSize,
                  // 미리보기 화면끼리 스크롤이 엉키지 않도록 기본 스크롤 컨트롤러를 끊음
                  child: PrimaryScrollController.none(
                    // 미리보기에서는 카메라를 켜지 않음
                    child: CameraPreviewDisabled(
                      child: Material(color: Colors.white, child: child),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
