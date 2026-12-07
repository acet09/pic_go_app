import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';
import '../theme/app_colors.dart';
import '../widgets/auth_field.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'signup_screen.dart';

/// 로그인 화면: 아이디 또는 이메일 + 비밀번호
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _id = TextEditingController();
  final _pw = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    if (_id.text.trim().isEmpty || _pw.text.isEmpty) {
      setState(() => _error = '아이디(또는 이메일)와 비밀번호를 입력해 주세요.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthService.signIn(_id.text, _pw.text);
      // 성공하면 AuthGate가 홈으로 바꿔 줌
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _findPassword() async {
    // 입력 창이 자기 컨트롤러를 직접 관리하고, 입력한 이메일만 돌려준다 (취소하면 null)
    final address = await showDialog<String>(
      context: context,
      builder: (_) => _PasswordResetDialog(initialEmail: _id.text.contains('@') ? _id.text.trim() : ''),
    );
    if (address == null || !mounted) return;
    if (!address.contains('@')) {
      toast(context, '이메일을 정확히 입력해 주세요.');
      return;
    }
    try {
      await AuthService.sendPasswordReset(address);
      if (mounted) toast(context, '재설정 메일을 보냈어요. 메일함을 확인해 주세요.');
    } on AuthFailure catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: AppColors.pageBg,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Image.asset('assets/images/picgo_logo.png', height: 112),
                      const SizedBox(height: 6),
                      const Text('픽고',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.ink, letterSpacing: -0.5)),
                      const SizedBox(height: 4),
                      const Text('사진 한 장으로, 입고부터 재고까지',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted)),
                      const SizedBox(height: 30),
                      AuthField(
                        label: '아이디 또는 이메일',
                        controller: _id,
                        hint: '아이디 또는 이메일',
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.username, AutofillHints.email],
                      ),
                      AuthField(
                        label: '비밀번호',
                        controller: _pw,
                        hint: '비밀번호',
                        password: true,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _login(),
                        autofillHints: const [AutofillHints.password],
                      ),
                      if (_error != null) ...[
                        NoticeBox(_error!, type: NoticeType.danger),
                        const SizedBox(height: 12),
                      ],
                      AppButton(label: _busy ? '로그인 중…' : '로그인', full: true, onPressed: _busy ? null : _login),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          TextButton(
                            onPressed: _busy ? null : _findPassword,
                            child: const Text('비밀번호 찾기',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.muted)),
                          ),
                          Container(width: 1, height: 12, color: AppColors.border),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignupScreen())),
                            child: const Text('회원가입',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.blue)),
                          ),
                        ],
                      ),
                    ],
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

/// 비밀번호 찾기 창. 컨트롤러를 이 위젯이 가지고 있어서,
/// 창이 닫히는 애니메이션이 끝나고 위젯이 사라질 때 함께 정리된다.
class _PasswordResetDialog extends StatefulWidget {
  const _PasswordResetDialog({required this.initialEmail});
  final String initialEmail;

  @override
  State<_PasswordResetDialog> createState() => _PasswordResetDialogState();
}

class _PasswordResetDialogState extends State<_PasswordResetDialog> {
  late final _email = TextEditingController(text: widget.initialEmail);

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      title: const Text('비밀번호 찾기', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofocus: true,
            decoration: fieldDecoration(hint: '이메일'),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.blue),
          onPressed: () => Navigator.pop(context, _email.text.trim()),
          child: const Text('보내기'),
        ),
      ],
    );
  }
}
