import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 화면 아래 짧은 알림 (HTML의 notice 토스트)
void toast(BuildContext context, String? message) {
  if (message == null || message.isEmpty) return;
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(message, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
    backgroundColor: const Color(0xFF19385F),
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    duration: const Duration(milliseconds: 2900),
  ));
}

/// 예/아니오 확인 창 (HTML의 confirm)
Future<bool> confirmDialog(BuildContext context, String message) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('확인')),
      ],
    ),
  );
  return result ?? false;
}

/// 각 탭 본문의 스크롤 영역 (.screen)
class ScreenScroll extends StatelessWidget {
  const ScreenScroll({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );
}

/// 화면 큰 제목 + 오른쪽 뱃지 (h2)
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.title, {super.key, this.trailing, this.leading});
  final String title;
  final Widget? trailing;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          Expanded(
            child: Text(title, style: const TextStyle(fontSize: 23, height: 1.3, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: AppColors.ink)),
          ),
          if (trailing != null) trailing!,
        ],
      );
}

/// 회색 설명 글 (.subtext)
class SubText extends StatelessWidget {
  const SubText(this.text, {super.key, this.center = false});
  final String text;
  final bool center;

  @override
  Widget build(BuildContext context) =>
      Text(text, textAlign: center ? TextAlign.center : null, style: const TextStyle(fontSize: 12, color: AppColors.muted, height: 1.5));
}

/// 작은 제목 (h3)
class SmallTitle extends StatelessWidget {
  const SmallTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 11),
        child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: AppColors.ink)),
      );
}

/// 얇은 구분선 (.hr)
class HLine extends StatelessWidget {
  const HLine({super.key});
  @override
  Widget build(BuildContext context) => Container(height: 1, color: const Color(0xFFEDF1F6), margin: const EdgeInsets.symmetric(vertical: 15));
}

enum NoticeType { info, warn, danger, success }

/// 안내 상자 (.notice)
class NoticeBox extends StatelessWidget {
  const NoticeBox(this.text, {super.key, this.type = NoticeType.info});
  final String text;
  final NoticeType type;

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg) = switch (type) {
      NoticeType.warn => (AppColors.warnBg, const Color(0xFFFFE4B0), const Color(0xFF956114)),
      NoticeType.danger => (AppColors.redBg, const Color(0xFFFFD3D7), const Color(0xFFB74249)),
      NoticeType.success => (const Color(0xFFEAF8F2), const Color(0xFFCAF0DF), const Color(0xFF197153)),
      NoticeType.info => (const Color(0xFFF5F8FC), const Color(0xFFE8EDF5), const Color(0xFF5A6B82)),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: bg, border: Border.all(color: border), borderRadius: BorderRadius.circular(12)),
      child: Text(text, style: TextStyle(fontSize: 12, height: 1.5, color: fg)),
    );
  }
}

/// 글자 입력칸 + 위 라벨 (.form-label + .field)
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    this.controller,
    this.initialValue,
    this.onChanged,
    this.hint,
    this.number = false,
    this.phone = false,
    this.obscure = false,
  });
  final String label;
  final TextEditingController? controller;
  final String? initialValue;
  final ValueChanged<String>? onChanged;
  final String? hint;
  final bool number;
  final bool phone;
  final bool obscure;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FieldLabel(label),
            TextFormField(
              controller: controller,
              initialValue: controller == null ? initialValue : null,
              onChanged: onChanged,
              obscureText: obscure,
              keyboardType: number
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : phone
                      ? TextInputType.phone
                      : TextInputType.text,
              style: const TextStyle(fontSize: 13, color: AppColors.ink),
              decoration: fieldDecoration(hint: hint),
            ),
          ],
        ),
      );
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF5C6B80))),
      );
}

/// 입력칸 공통 모양
InputDecoration fieldDecoration({String? hint}) => InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13, color: Color(0xFFA6B1C0)),
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: Color(0xFFDCE5F0))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: AppColors.blue)),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
    );

/// 고르기 칸 + 위 라벨 (select)
class LabeledDropdown extends StatelessWidget {
  const LabeledDropdown({super.key, required this.label, required this.value, required this.options, required this.onChanged});
  final String label;
  final String value;
  final List<(String value, String text)> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FieldLabel(label),
            SmallDropdown(value: value, options: options, onChanged: onChanged),
          ],
        ),
      );
}

class SmallDropdown extends StatelessWidget {
  const SmallDropdown({super.key, required this.value, required this.options, required this.onChanged});
  final String value;
  final List<(String value, String text)> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: fieldDecoration(),
        style: const TextStyle(fontSize: 13, color: AppColors.ink),
        items: [for (final (v, t) in options) DropdownMenuItem(value: v, child: Text(t, overflow: TextOverflow.ellipsis))],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      );
}

/// 둥근 선택 버튼 (.pill)
class AppPill extends StatelessWidget {
  const AppPill(this.label, {super.key, this.active = false, this.onTap});
  final String label;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: active ? const Color(0xFFEAF0FF) : Colors.white,
        shape: StadiumBorder(side: BorderSide(color: active ? const Color(0xFFCDDCFF) : const Color(0xFFDFE8F5))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Text(label,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: active ? const Color(0xFF365FDA) : const Color(0xFF5D7192))),
          ),
        ),
      );
}

/// 정렬 버튼 (.sort-chip)
class SortChip extends StatelessWidget {
  const SortChip(this.label, {super.key, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: on ? const Color(0xFFEAF0FF) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(color: on ? const Color(0xFFBCD0FF) : const Color(0xFFDAE4F2)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: on ? const Color(0xFF2857CF) : const Color(0xFF5A708C))),
          ),
        ),
      );
}

/// 메인 화면(상단 뒤로·홈 바가 있는 곳) 안인지 표시
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required super.child});

  static bool inShell(BuildContext context) => context.getInheritedWidgetOfExactType<ShellScope>() != null;

  @override
  bool updateShouldNotify(ShellScope oldWidget) => false;
}

/// 아래 탭·설정을 눌러 열린 화면을 한꺼번에 닫기 전에 물어볼 화면 (예: 명세서 자동 등록 결과)
/// 화면이 열려 있는 동안 [add]로 물어보는 함수를 걸어 두고, 닫힐 때 [remove]로 뺀다.
class LeaveGuard {
  static final _guards = <Future<bool> Function(int? toTab)>[];
  static final _backs = <Future<bool> Function()>[];

  /// [guard]는 가려는 탭 번호를 받음 (설정 화면이면 null)
  static void add(Future<bool> Function(int? toTab) guard) => _guards.add(guard);
  static void remove(Future<bool> Function(int? toTab) guard) => _guards.remove(guard);

  /// 걸린 화면이 모두 '나가도 된다'고 하면 true (하나라도 [계속 보기]면 false)
  static Future<bool> confirm({int? toTab}) async {
    for (final g in _guards.reversed.toList()) {
      if (!await g(toTab)) return false;
    }
    return true;
  }

  /// 위에 열린 화면이 없을 때 휴대폰 뒤로가기를 직접 처리할 화면 (예: 명세서로 한 번에 입고).
  /// 처리했으면 true를 돌려주고, 아니면 false (그러면 원래대로 이전 단계·홈으로)
  static void addBack(Future<bool> Function() handler) => _backs.add(handler);
  static void removeBack(Future<bool> Function() handler) => _backs.remove(handler);

  static Future<bool> handleBack() async {
    for (final h in _backs.reversed.toList()) {
      if (await h()) return true;
    }
    return false;
  }
}

/// "< 재고 목록" 같은 뒤로 링크 (.back). 메인 화면 안에서는 상단 바가 대신하므로 숨김
class BackLink extends StatelessWidget {
  const BackLink(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ShellScope.inShell(context)
      ? const SizedBox.shrink()
      : Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: InkWell(
          onTap: onTap,
          child: Text('← $label', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF718096))),
        ),
      );
}

/// 왼쪽 글 + 오른쪽 값 한 줄 (.transaction)
class TxRow extends StatelessWidget {
  const TxRow({super.key, required this.left, required this.right, this.showDivider = true});
  final Widget left;
  final Widget right;
  final bool showDivider;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: showDivider ? const Border(bottom: BorderSide(color: Color(0xFFEDF0F5))) : null),
        child: Row(
          children: [
            Expanded(child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 12, color: AppColors.ink), child: left)),
            const SizedBox(width: 8),
            DefaultTextStyle.merge(style: const TextStyle(fontSize: 12, color: AppColors.ink), child: right),
          ],
        ),
      );
}

/// 증감 숫자 (+3개 초록 / −2개 빨강)
class DeltaText extends StatelessWidget {
  const DeltaText(this.text, {super.key, required this.plus});
  final String text;
  final bool plus;

  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: plus ? const Color(0xFF239C76) : const Color(0xFFD65962)));
}

/// 입고 5단계 진행 막대 (.progress)
class StepProgress extends StatelessWidget {
  const StepProgress({super.key, required this.index, required this.labels});
  final int index;
  final List<String> labels;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 17, bottom: 22),
        child: Row(
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      height: 5,
                      decoration: BoxDecoration(
                        color: i <= index ? AppColors.blue : const Color(0xFFE7EBF2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(labels[i],
                        maxLines: 1,
                        overflow: TextOverflow.visible,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: i == index ? FontWeight.w800 : FontWeight.w400,
                          color: i == index ? AppColors.blue : const Color(0xFF8E9CAF),
                        )),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
}

/// 번호 + 설명 한 줄 (.flow-row)
class FlowRow extends StatelessWidget {
  const FlowRow(this.number, this.text, {super.key});
  final int number;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0xFFEDF2FA), borderRadius: BorderRadius.circular(7)),
              child: Text('$number', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF4870C6))),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12, color: Color(0xFF63748B)))),
          ],
        ),
      );
}

/// 점선 업로드 영역 (.upload-area)
class UploadArea extends StatelessWidget {
  const UploadArea({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
        decoration: BoxDecoration(
          color: const Color(0xFFFBFDFF),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFB7C8E3), width: 1.7),
        ),
        child: Column(
          children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink)),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      );
}

/// 완료 화면의 초록 체크 (.success-symbol)
class SuccessBlock extends StatelessWidget {
  const SuccessBlock({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 10),
        child: Center(
          child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF15A06B))),
        ),
      );
}

/// 작은 숫자 입력칸 (.qty-control) — 입력 중에는 화면을 다시 그리지 않고, 다 쓰면 onDone 호출
class QtyInput extends StatelessWidget {
  const QtyInput({super.key, required this.initial, required this.suffix, required this.onChanged, required this.onDone});
  final String initial;
  final String suffix;
  final ValueChanged<String> onChanged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 76,
            child: Focus(
              onFocusChange: (has) {
                if (!has) onDone();
              },
              child: TextFormField(
                initialValue: initial,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink),
                decoration: fieldDecoration().copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 9)),
                onChanged: onChanged,
                onFieldSubmitted: (_) => onDone(),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(suffix, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      );
}

/// 버튼 사이 간격용 세로 묶음
class ButtonStack extends StatelessWidget {
  const ButtonStack({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 10), children[i]],
        ],
      );
}
