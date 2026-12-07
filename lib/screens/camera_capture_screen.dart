import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/live_camera.dart';

/// 실물 사진용 전체 화면 카메라. 찍으면 임시 파일 경로를 돌려주며 닫힌다.
class CameraCaptureScreen extends StatefulWidget {
  const CameraCaptureScreen({super.key, required this.title});

  final String title;

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

class _CameraCaptureScreenState extends State<CameraCaptureScreen> {
  final _handle = LiveCameraHandle();
  bool _busy = false;

  Future<void> _shoot() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await _handle.capture();
      if (!mounted) return;
      if (file != null) {
        Navigator.of(context).pop(file.path);
        return;
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('촬영에 실패했어요. 다시 시도해 주세요.')));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 52,
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: Colors.white),
                      tooltip: '닫기',
                    ),
                    Expanded(
                      child: Text(widget.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: LiveCamera(handle: _handle),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Semantics(
                  button: true,
                  label: '촬영',
                  child: GestureDetector(
                    onTap: _shoot,
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                      ),
                      padding: const EdgeInsets.all(5),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _busy ? Colors.white54 : Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
