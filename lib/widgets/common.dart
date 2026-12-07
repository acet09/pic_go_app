import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 숫자 표시: 15000 → 15,000 / 소수는 1자리까지 (HTML의 fmt)
String fmt(num n) {
  final rounded = (n * 10).round() / 10;
  final isInt = rounded == rounded.truncateToDouble();
  final intPart = rounded.abs().truncate().toString();
  final buf = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(',');
    buf.write(intPart[i]);
  }
  final sign = rounded < 0 ? '-' : '';
  if (isInt) return '$sign$buf';
  final dec = ((rounded.abs() - rounded.abs().truncate()) * 10).round();
  return '$sign$buf.$dec';
}

/// 흰 바탕 + 테두리 카드 (.card)
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      );
}

enum BadgeType { gray, red, yellow, green, blue }

/// 작은 상태 뱃지 (.badge)
class AppBadge extends StatelessWidget {
  const AppBadge(this.text, {super.key, this.type = BadgeType.gray});
  final String text;
  final BadgeType type;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (type) {
      BadgeType.red => (const Color(0xFFFFF0F1), const Color(0xFFD44952)),
      BadgeType.yellow => (const Color(0xFFFFF3D9), const Color(0xFFB27812)),
      BadgeType.green => (const Color(0xFFE6F7EF), const Color(0xFF14835D)),
      BadgeType.blue => (const Color(0xFFEAF0FF), const Color(0xFF315BD9)),
      BadgeType.gray => (const Color(0xFFF0F2F5), const Color(0xFF667487)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: fg)),
    );
  }
}

/// 숫자 통계 상자 (.stat-box)
class StatBox extends StatelessWidget {
  const StatBox({super.key, required this.label, required this.value});
  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            const SizedBox(height: 6),
            value,
          ],
        ),
      );
}

/// "6 건"처럼 큰 숫자 + 작은 단위 (.stat-value)
class StatValue extends StatelessWidget {
  const StatValue(this.value, this.unit, {super.key, this.color = AppColors.ink});
  final String value;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(text: value, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: color)),
          TextSpan(text: ' $unit', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
        ]),
        maxLines: 1,
      );
}

/// 섹션 제목 + 오른쪽 링크 (.section-title)
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 23, bottom: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: AppColors.ink)),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// 기본/보조 버튼 (.button, .button.secondary)
class AppButton extends StatelessWidget {
  const AppButton({super.key, required this.label, required this.onPressed, this.icon, this.secondary = false, this.full = false, this.dense = false});
  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;
  final bool secondary;
  final bool full;

  /// 가로로 여러 개 나란히 놓을 때: 좌우 여백을 줄임
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final bg = secondary ? AppColors.secondaryBtnBg : AppColors.blue;
    final fg = secondary ? AppColors.secondaryBtnFg : Colors.white;
    final button = FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        minimumSize: const Size(0, 44),
        padding: EdgeInsets.symmetric(horizontal: dense ? 6 : 15, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[IconTheme(data: IconThemeData(color: fg), child: icon!), const SizedBox(width: 7)],
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
    return full ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// 안전재고 대비 진행 막대 (.counterbar)
class CounterBar extends StatelessWidget {
  const CounterBar({super.key, required this.ratio, this.color = AppColors.barWarn});
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: LinearProgressIndicator(
          value: ratio.clamp(0.0, 1.0),
          minHeight: 6,
          backgroundColor: AppColors.barTrack,
          valueColor: AlwaysStoppedAnimation(color),
        ),
      );
}

/// 이모지 썸네일 (.thumb)
class ItemThumb extends StatelessWidget {
  const ItemThumb(this.emoji, {super.key, this.size = 42});
  final String emoji;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.thumbBg, borderRadius: BorderRadius.circular(12)),
        child: Text(emoji, style: TextStyle(fontSize: size * 0.52)),
      );
}

/// 카드 안 목록 한 줄 (.list-item) — 마지막 줄이 아니면 아래 구분선
class ListRow extends StatelessWidget {
  const ListRow({super.key, this.leading, required this.title, this.subtitle, this.extra, this.trailing, this.onTap, this.showDivider = true});
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? extra;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            border: showDivider ? const Border(bottom: BorderSide(color: AppColors.divider)) : null,
          ),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 11)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(subtitle!, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                    ],
                    if (extra != null) ...[const SizedBox(height: 7), extra!],
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 11), trailing!],
            ],
          ),
        ),
      );
}
