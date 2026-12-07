import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// HTML 시안의 SVG 아이콘(paths)을 그대로 옮겨 같은 모양으로 그린다.
const Map<String, String> _paths = {
  'scan': '<path d="M4 8V5a1 1 0 0 1 1-1h3M16 4h3a1 1 0 0 1 1 1v3M20 16v3a1 1 0 0 1-1 1h-3M8 20H5a1 1 0 0 1-1-1v-3M3 12h18"/>',
  'settings': '<circle cx="12" cy="12" r="3"/><path d="M4.9 4.9 6.6 6.6M17.4 17.4l1.7 1.7M4.9 19.1l1.7-1.7M17.4 6.6l1.7-1.7M12 2v3m0 14v3M2 12h3m14 0h3"/>',
  'home': '<path d="m3 10 9-7 9 7v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V10Z"/><path d="M9 21v-8h6v8"/>',
  'box': '<path d="M21 8 12 3 3 8v9l9 5 9-5V8ZM3 8l9 5 9-5M12 13v9M7.5 5.5l9 5"/>',
  'chart': '<path d="M3 3v18h18M7 17v-5m5 5V7m5 10v-8"/>',
  'file': '<path d="M7 2h7l5 5v15H5V2h2ZM14 2v6h5M8 13h8M8 17h8"/>',
  'bot': '<rect x="4" y="7" width="16" height="14" rx="3"/><path d="M12 3v4M9 14h.01M15 14h.01M8 18h8M2 12h2m16 0h2"/>',
  'camera': '<path d="M4 7h3l2-3h6l2 3h3a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2Z"/><circle cx="12" cy="13" r="4"/>',
  'barcode': '<path d="M3 7V4h3M18 4h3v3M21 17v3h-3M6 20H3v-3M7 9v6m3-6v6m3-6v6m3-6v6"/>',
  'check': '<path d="m5 12 4 4L19 6"/>',
  'checkcircle': '<circle cx="12" cy="12" r="9"/><path d="m8 12 3 3 5-6"/>',
  'alert': '<path d="m10.3 3.6-8.5 14.7A2 2 0 0 0 3.5 21h17a2 2 0 0 0 1.7-2.7L13.7 3.6a2 2 0 0 0-3.4 0Z"/><path d="M12 9v4m0 4h.01"/>',
  'arrow': '<path d="M5 12h14m-6-6 6 6-6 6"/>',
  'back': '<path d="m15 18-6-6 6-6"/>',
  'chevron': '<path d="m9 18 6-6-6-6"/>',
  'plus': '<path d="M12 5v14M5 12h14"/>',
  'search': '<circle cx="11" cy="11" r="7"/><path d="m16 16 5 5"/>',
  'send': '<path d="m22 2-7 20-4-9-9-4L22 2ZM11 13 22 2"/>',
  'info': '<circle cx="12" cy="12" r="10"/><path d="M12 11v6m0-10h.01"/>',
  'clipboard': '<rect x="5" y="5" width="14" height="17" rx="2"/><rect x="9" y="2" width="6" height="6" rx="1"/><path d="M9 13h6m-6 4h6"/>',
  'upload': '<path d="M12 16V3m-5 5 5-5 5 5M4 16v3a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-3"/>',
};

class AppIcon extends StatelessWidget {
  const AppIcon(this.name, {super.key, this.size = 20, this.color});

  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? Colors.black;
    final svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" '
        'stroke="#000000" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round">'
        '${_paths[name] ?? _paths['info']}</svg>';
    return SvgPicture.string(
      svg,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(c, BlendMode.srcIn),
    );
  }
}
