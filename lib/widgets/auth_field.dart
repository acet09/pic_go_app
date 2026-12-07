import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'form_parts.dart';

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
