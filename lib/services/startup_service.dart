import 'dart:io';
import 'dart:ui' as ui;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_options.dart';
import 'llm_service.dart';

/// 스플래시에서 실행하는 준비 작업 한 단계.
class StartupStep {
  const StartupStep(this.label, this.run, {this.optional = false});

  /// 화면에 보여 줄 문구 (예: 'AI 인식 모델 준비 중…')
  final String label;

  /// 실제 작업
  final Future<void> Function() run;

  /// true면 실패해도 앱은 계속 시작 (해당 기능만 나중에 다시 시도)
  final bool optional;
}

/// 앱 시작 준비 작업 모음 (실제 작업).
/// ① Firebase 연결(필수) ② 명세표 글자 인식(한국어) 준비 ③ AI 비서(Gemini) 모델 고르기 (기다리지 않음)
/// 매장 데이터(품목·거래처·메뉴)는 로그인한 뒤 회원별로 불러온다 (AuthGate).
class StartupService {
  StartupService(this.steps);

  final List<StartupStep> steps;

  /// 마지막 실행에서 건너뛴(실패한) 선택 단계 문구
  final List<String> skipped = [];

  factory StartupService.standard() => StartupService([
        const StartupStep('서버 연결 중…', connectFirebase),
        if (!kIsWeb) const StartupStep('명세표 글자 인식(한국어) 준비 중…', warmUpOcr, optional: true),
        if (!kIsWeb) StartupStep('AI 비서(Gemini) 연결 확인 중…', LlmService.instance.init, optional: true),
      ]);

  /// Firebase(로그인·DB) 연결. 이미 연결돼 있으면(핫 리스타트 등) 건너뜀
  static Future<void> connectFirebase() async {
    if (Firebase.apps.isNotEmpty) return;
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  }

  /// 한국어 글자 인식을 한 번 돌려 둠 → 첫 명세표 분석 때 '언어 모델 준비' 대기가 줄어듦
  static Future<void> warmUpOcr() async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/ocr_warmup.png');
    if (!await file.exists()) {
      // 흰 바탕 64×64 그림을 만들어 저장
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawRect(const ui.Rect.fromLTWH(0, 0, 64, 64), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
      final img = await rec.endRecording().toImage(64, 64);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (png == null) return;
      await file.writeAsBytes(png.buffer.asUint8List());
    }
    final recognizer = TextRecognizer(script: TextRecognitionScript.korean);
    try {
      await recognizer.processImage(InputImage.fromFilePath(file.path)).timeout(const Duration(seconds: 8));
    } finally {
      await recognizer.close();
    }
  }

  /// 단계를 순서대로 실행하고, 매 단계 전후로 진행 상황을 알려 준다.
  /// [onProgress]의 progress는 0.0 ~ 1.0. 필수 단계가 실패하면 예외를 그대로 던진다.
  Future<void> run(void Function(String label, double progress) onProgress) async {
    skipped.clear();
    for (var i = 0; i < steps.length; i++) {
      final step = steps[i];
      onProgress(step.label, i / steps.length);
      if (!step.optional) {
        await step.run();
        continue;
      }
      try {
        await step.run().timeout(const Duration(seconds: 15));
      } catch (e) {
        debugPrint('시작 준비 건너뜀 (${step.label}): $e');
        skipped.add(step.label.replaceAll(' 중…', '').replaceAll('…', ''));
      }
    }
    onProgress('준비 완료', 1);
  }

  // ---- 온보딩 표시 여부 ----

  /// true: 앱을 켤 때마다 온보딩 표시 (시연용)
  /// false: 첫 설치 때만 표시 (설정 > 앱 소개 다시 보기로 언제든 볼 수 있음)
  static const alwaysShowOnboarding = false;

  static const _onboardingKey = 'onboarding_done';

  static Future<bool> isOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_onboardingKey) ?? false;
  }

  static Future<void> markOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingKey, true);
  }
}
