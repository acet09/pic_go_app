import 'package:flutter/widgets.dart';

/// 숨은 명령 (시연용): 화면 오른쪽 위에 둔 작은 네모. 두 번 누르면(더블 탭) [onFire]
/// 평소에는 투명, 손가락이 닿아 있거나 마우스가 올라가 있는 동안만 연한 회색 (12/12)
/// 홈(2부 11월 2일부터 쓴 가게 데이터) · 메뉴 추가(토마토 샐러드 채우기)에서 씀. 한 번 누르면 아무 일 없음
class HiddenTap extends StatefulWidget {
  const HiddenTap({super.key, required this.onFire, this.width = 40, this.height = 40});
  final VoidCallback onFire;
  final double width;
  final double height;

  /// 닿아 있을 때 색: 검정 14%
  static const shown = Color(0x24000000);

  @override
  State<HiddenTap> createState() => _HiddenTapState();
}

class _HiddenTapState extends State<HiddenTap> {
  bool _hover = false;
  int _down = 0; // 닿아 있는 손가락 수

  void _set(VoidCallback f) => setState(f);

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => _set(() => _hover = true),
        onExit: (_) => _set(() => _hover = false),
        child: Listener(
          onPointerDown: (_) => _set(() => _down++),
          onPointerUp: (_) => _set(() => _down = _down > 0 ? _down - 1 : 0),
          onPointerCancel: (_) => _set(() => _down = _down > 0 ? _down - 1 : 0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: widget.onFire,
            child: Container(
              width: widget.width,
              height: widget.height,
              decoration: BoxDecoration(
                color: _hover || _down > 0 ? HiddenTap.shown : const Color(0x00000000),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
      );
}
