import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../theme/app_colors.dart';

/// 이 위젯 아래에서는 카메라를 켜지 않는다. (온보딩 미리보기 등)
class CameraPreviewDisabled extends InheritedWidget {
  const CameraPreviewDisabled({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CameraPreviewDisabled>() != null;

  @override
  bool updateShouldNotify(covariant InheritedWidget oldWidget) => false;
}

/// 바깥(버튼)에서 촬영을 요청할 때 쓰는 손잡이
class LiveCameraHandle {
  _LiveCameraState? _state;

  /// 사진을 찍어 임시 파일로 돌려준다. 카메라가 준비되지 않았으면 null.
  Future<XFile?> capture() async => _state?._capture();
}

/// 글자 인식 상태
enum TextGuide { searching, weak, good }

/// 화면 안에 띄우는 실시간 카메라.
/// [recognizeText]가 true면 0.6초마다 화면 속 글자를 ML Kit로 읽어서
/// 명세표가 잘 찍히는지 색과 문구로 안내한다. (12/11 바코드 읽기 삭제: 명세표 글자만 읽음)
class LiveCamera extends StatefulWidget {
  const LiveCamera({super.key, this.height, this.recognizeText = false, this.handle, this.borderRadius = 14});

  /// null이면 부모 크기에 맞춤
  final double? height;
  final bool recognizeText;
  final LiveCameraHandle? handle;
  final double borderRadius;

  @override
  State<LiveCamera> createState() => _LiveCameraState();
}

class _LiveCameraState extends State<LiveCamera> with WidgetsBindingObserver {
  CameraController? _cam;
  TextRecognizer? _recognizer;
  String? _error;
  bool _starting = false;

  // 글자 인식
  TextGuide _guide = TextGuide.searching;
  int _lines = 0;
  bool _scanning = false;
  DateTime _lastScan = DateTime.fromMillisecondsSinceEpoch(0);
  static const _scanInterval = Duration(milliseconds: 600);

  @override
  void initState() {
    super.initState();
    widget.handle?._state = this;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cam == null && !_starting && !CameraPreviewDisabled.of(context)) _start();
  }

  @override
  void dispose() {
    if (widget.handle?._state == this) widget.handle!._state = null;
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  /// 앱이 백그라운드로 가면 카메라를 끄고, 돌아오면 다시 켠다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 권한 창이 뜰 때도 inactive가 되므로, 켜는 중일 때는 건드리지 않는다
    if (_starting) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (_cam == null) return;
      _stop();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && _cam == null && mounted && !CameraPreviewDisabled.of(context)) {
      _start();
    }
  }

  Future<void> _start() async {
    if (kIsWeb) {
      _error = '웹에서는 카메라를 쓸 수 없어요.\n휴대폰으로 실행해 주세요.'; // 첫 build 전에 불리므로 setState 없이
      return;
    }
    _starting = true;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraException('NoCamera', '카메라 없음');
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final cam = CameraController(
        back,
        // 1080p: 명세표의 작은 글자를 읽어야 해서 한 단계 높임
        // (720p에서는 A4 명세표 본문 글자가 약 18px로 ML Kit 권장 한글 크기(약 24px)보다 작음)
        ResolutionPreset.veryHigh,
        enableAudio: false,
        // ML Kit는 Android에서 NV21, iOS에서 BGRA 형식 프레임을 받는다
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await cam.initialize();
      if (!mounted) {
        await cam.dispose();
        return;
      }
      _cam = cam;
      // 자동 초점 (화면을 누르면 그 자리에 초점)
      try {
        await cam.setFocusMode(FocusMode.auto);
      } catch (_) {}
      if (widget.recognizeText) {
        _recognizer = TextRecognizer(script: TextRecognitionScript.korean);
        await cam.startImageStream(_onFrame);
      }
      setState(() => _error = null);
    } on CameraException catch (e) {
      if (!mounted) return;
      final denied = e.code.contains('AccessDenied') || e.code.contains('Permission');
      setState(() => _error = denied
          ? '카메라 권한이 필요해요.\n설정 → 애플리케이션 → 픽고 → 권한에서 카메라를 허용해 주세요.'
          : '카메라를 켤 수 없어요. (${e.code})');
    } catch (e) {
      if (mounted) setState(() => _error = '카메라를 켤 수 없어요. ($e)');
    } finally {
      _starting = false;
    }
  }

  void _stop() {
    final cam = _cam;
    _cam = null;
    cam?.dispose();
    _recognizer?.close();
    _recognizer = null;
  }

  Future<XFile?> _capture() async {
    final cam = _cam;
    if (cam == null || !cam.value.isInitialized || cam.value.isTakingPicture) return null;
    if (cam.value.isStreamingImages) await cam.stopImageStream();
    return cam.takePicture();
  }

  // ---------------- 글자 인식 ----------------

  Future<void> _onFrame(CameraImage image) async {
    final now = DateTime.now();
    // 글자는 0.6초마다 읽는다
    if (_scanning || now.difference(_lastScan) < _scanInterval) return;
    final cam = _cam;
    final recognizer = _recognizer;
    if (cam == null || recognizer == null) return;
    _scanning = true;
    _lastScan = now;
    try {
      final input = _toInputImage(image, cam.description);
      final result = await recognizer.processImage(input);
      final lines = result.blocks.fold<int>(0, (sum, b) => sum + b.lines.length);
      if (!mounted) return;
      setState(() {
        _lines = lines;
        _guide = lines >= 5
            ? TextGuide.good
            : lines >= 1
                ? TextGuide.weak
                : TextGuide.searching;
      });
    } catch (_) {
      // 한 프레임 실패는 무시하고 다음 프레임에서 다시 시도
    } finally {
      _scanning = false;
    }
  }

  InputImage _toInputImage(CameraImage image, CameraDescription camera) {
    final rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation) ?? InputImageRotation.rotation0deg;
    final size = Size(image.width.toDouble(), image.height.toDouble());
    if (Platform.isIOS) {
      final plane = image.planes.first;
      return InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: size,
          rotation: rotation,
          format: InputImageFormat.bgra8888,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
    }
    // Android: NV21로 한 덩어리면 줄 끝 여백(bytesPerRow > 폭)을 빼고, Y/U/V 세 장이면 NV21로 합친다
    final plane0 = image.planes.first;
    final bytes = image.planes.length == 1
        ? (plane0.bytesPerRow == image.width ? plane0.bytes : _packNv21(plane0.bytes, image.width, image.height, plane0.bytesPerRow))
        : _yuv420ToNv21(image);
    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: size,
        rotation: rotation,
        format: InputImageFormat.nv21,
        bytesPerRow: image.width,
      ),
    );
  }

  /// 줄마다 여백이 붙은 NV21 → 여백 없는 NV21
  static Uint8List _packNv21(Uint8List src, int w, int h, int stride) {
    final out = Uint8List(w * h + w * (h ~/ 2));
    var o = 0;
    for (var row = 0; row < h + h ~/ 2; row++) {
      final start = row * stride;
      if (start + w > src.length) break;
      out.setRange(o, o + w, src, start);
      o += w;
    }
    return out;
  }

  static Uint8List _yuv420ToNv21(CameraImage image) {
    final w = image.width;
    final h = image.height;
    final out = Uint8List(w * h + 2 * (w ~/ 2) * (h ~/ 2));
    var i = 0;
    final yPlane = image.planes[0];
    for (var row = 0; row < h; row++) {
      final start = row * yPlane.bytesPerRow;
      out.setRange(i, i + w, yPlane.bytes, start);
      i += w;
    }
    final u = image.planes[1];
    final v = image.planes[2];
    final uPix = u.bytesPerPixel ?? 1;
    final vPix = v.bytesPerPixel ?? 1;
    for (var row = 0; row < h ~/ 2; row++) {
      for (var col = 0; col < w ~/ 2; col++) {
        final vi = row * v.bytesPerRow + col * vPix;
        final ui = row * u.bytesPerRow + col * uPix;
        out[i++] = vi < v.bytes.length ? v.bytes[vi] : 128;
        out[i++] = ui < u.bytes.length ? u.bytes[ui] : 128;
      }
    }
    return out;
  }

  // ---------------- 화면 ----------------

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.borderRadius);
    final disabled = CameraPreviewDisabled.of(context);
    final cam = _cam;
    Widget body;
    if (disabled) {
      body = _placeholder(icon: Icons.photo_camera_outlined, text: '실시간 카메라 화면');
    } else if (_error != null) {
      body = _placeholder(icon: Icons.no_photography_outlined, text: _error!);
    } else if (cam == null || !cam.value.isInitialized) {
      body = _placeholder(icon: Icons.photo_camera_outlined, text: '카메라를 켜는 중…', loading: true);
    } else {
      final preview = cam.value.previewSize; // 가로 기준 크기라서 세로 화면에서는 뒤집어 씀
      body = Stack(
        fit: StackFit.expand,
        children: [
          // 화면을 누르면 그 자리에 초점·밝기 맞춤
          LayoutBuilder(
            builder: (context, box) => GestureDetector(
              onTapUp: (d) {
                final p = Offset((d.localPosition.dx / box.maxWidth).clamp(0.0, 1.0), (d.localPosition.dy / box.maxHeight).clamp(0.0, 1.0));
                cam.setFocusPoint(p).catchError((_) {});
                cam.setExposurePoint(p).catchError((_) {});
              },
              child: preview != null
                  ? FittedBox(
                      fit: BoxFit.cover,
                      clipBehavior: Clip.hardEdge,
                      child: SizedBox(width: preview.height, height: preview.width, child: CameraPreview(cam)),
                    )
                  : CameraPreview(cam),
            ),
          ),
          if (widget.recognizeText) ..._guideOverlay(),
        ],
      );
    }
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: ClipRRect(borderRadius: radius, child: ColoredBox(color: Colors.black, child: body)),
    );
  }

  List<Widget> _guideOverlay() {
    final (color, label, tip) = switch (_guide) {
      TextGuide.good => (const Color(0xFF2FD39A), '글자 $_lines줄 인식됨 · 촬영하세요', '좋아요! 지금 촬영하면 잘 읽혀요'),
      TextGuide.weak => (const Color(0xFFFFC14D), '글자가 조금 보여요 ($_lines줄)', '조금 더 가까이, 밝은 곳에서 찍어 주세요'),
      TextGuide.searching => (const Color(0xFFFF6B6F), '글자를 찾지 못했어요', '명세표를 틀 안에 맞춰 주세요'),
    };
    return [
      // 명세표 모양 모서리 틀
      Padding(
        padding: const EdgeInsets.fromLTRB(28, 40, 28, 34),
        child: CustomPaint(painter: _CornerFramePainter(color)),
      ),
      // 위쪽 상태 표시
      Positioned(
        top: 10,
        left: 10,
        right: 10,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(99)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Text(label, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ),
      ),
      // 아래쪽 안내 문구
      Positioned(
        left: 10,
        right: 10,
        bottom: 9,
        child: Text(
          tip,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
          ),
        ),
      ),
    ];
  }

  Widget _placeholder({required IconData icon, required String text, bool loading = false}) {
    return Container(
      color: AppColors.thumbBg,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading)
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
          else
            Icon(icon, size: 30, color: AppColors.navInactive),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
        ],
      ),
    );
  }
}

/// 네 모서리에 ㄱ자 선을 그리는 틀
class _CornerFramePainter extends CustomPainter {
  _CornerFramePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final len = size.shortestSide * 0.16;
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(0, len)
      ..lineTo(0, 0)
      ..lineTo(len, 0)
      ..moveTo(w - len, 0)
      ..lineTo(w, 0)
      ..lineTo(w, len)
      ..moveTo(w, h - len)
      ..lineTo(w, h)
      ..lineTo(w - len, h)
      ..moveTo(len, h)
      ..lineTo(0, h)
      ..lineTo(0, h - len);
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_CornerFramePainter old) => old.color != color;
}
