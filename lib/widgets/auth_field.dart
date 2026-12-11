import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'form_parts.dart';

/// 전화번호 입력: 숫자만 쳐도 하이픈(-)을 자동으로 넣는다.
/// 010-1234-5678 / 02-123-4567 / 031-123-4567 형식, 숫자 외 글자는 무시.
class PhoneNumberFormatter extends TextInputFormatter {
  const PhoneNumberFormatter();

  static String format(String input) {
    var d = input.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.length > 11) d = d.substring(0, 11);
    if (d.startsWith('02')) {
      if (d.length > 10) d = d.substring(0, 10);
      if (d.length <= 2) return d;
      if (d.length <= 5) return '02-${d.substring(2)}';
      if (d.length <= 9) return '02-${d.substring(2, 5)}-${d.substring(5)}';
      return '02-${d.substring(2, 6)}-${d.substring(6)}';
    }
    if (d.length <= 3) return d;
    // 휴대폰(010 등 11자리)은 타자 중에도 3-4-4로 나눔
    final mobile = d.startsWith('010');
    if (mobile || d.length == 11) {
      if (d.length <= 7) return '${d.substring(0, 3)}-${d.substring(3)}';
      return '${d.substring(0, 3)}-${d.substring(3, 7)}-${d.substring(7)}';
    }
    if (d.length <= 6) return '${d.substring(0, 3)}-${d.substring(3)}';
    return '${d.substring(0, 3)}-${d.substring(3, 6)}-${d.substring(6)}';
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    // 지우기로 하이픈 바로 뒤 숫자를 지울 때도 자연스럽게: 커서 앞 숫자 개수를 기준으로 커서 위치를 다시 잡음
    final cursor = newValue.selection.end.clamp(0, newValue.text.length);
    final digitsBefore = newValue.text.substring(0, cursor).replaceAll(RegExp(r'[^0-9]'), '').length;
    final text = format(newValue.text);
    var pos = 0, seen = 0;
    while (pos < text.length && seen < digitsBefore) {
      if (text.codeUnitAt(pos) != 0x2D) seen++;
      pos++;
    }
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: pos));
  }
}

/// 로그인·회원가입 입력칸: 위 라벨 + 앱 공통 입력 스타일(fieldDecoration)
class AuthField extends StatefulWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.helper,
    this.error,
    this.password = false,
    this.keyboardType,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
    this.autofillHints,
    this.inputFormatters,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? helper;
  final String? error;
  final bool password;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;

  @override
  State<AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<AuthField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink)),
          const SizedBox(height: 6),
          TextField(
            controller: widget.controller,
            obscureText: widget.password && _hidden,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            onSubmitted: widget.onSubmitted,
            autofillHints: widget.autofillHints,
            inputFormatters: widget.inputFormatters,
            onChanged: widget.onChanged,
            autocorrect: false,
            enableSuggestions: !widget.password,
            style: const TextStyle(fontSize: 14),
            decoration: fieldDecoration(hint: widget.hint).copyWith(
              errorText: widget.error,
              helperText: widget.error == null ? widget.helper : null,
              helperStyle: const TextStyle(fontSize: 11, color: AppColors.muted),
              errorStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: const BorderSide(color: AppColors.red),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: const BorderSide(color: AppColors.red, width: 1.5),
              ),
              suffixIcon: widget.password
                  ? IconButton(
                      tooltip: _hidden ? '비밀번호 보기' : '비밀번호 숨기기',
                      icon: Icon(_hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                          size: 20, color: AppColors.navInactive),
                      onPressed: () => setState(() => _hidden = !_hidden),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
