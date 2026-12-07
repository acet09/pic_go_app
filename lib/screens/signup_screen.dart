import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/auth_field.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'settings_screen.dart' show SubPage;

/// 회원가입 화면. 입력 항목은 ERD v0.6 '회원' 테이블 기준
/// (업체명, 전화번호, 아이디, 이메일, 비밀번호 / 회원ID·가입일시는 자동)
class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _store = TextEditingController();
  final _phone = TextEditingController();
  final _id = TextEditingController();
  final _email = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();

  Map<String, String> _errors = {};
  String? _serverError;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_store, _phone, _id, _email, _pw, _pw2]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String> _validate() {
    final e = <String, String>{};
    if (_store.text.trim().isEmpty) e['store'] = '업체명을 입력해 주세요.';
    final digits = _phone.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 9 || digits.length > 11) e['phone'] = '전화번호를 확인해 주세요. (예: 010-1234-5678)';
    if (!AuthService.userIdPattern.hasMatch(_id.text.trim().toLowerCase())) {
      e['id'] = '영문 소문자·숫자·밑줄(_)로 4~20자로 정해 주세요.';
    }
    final mail = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(mail)) e['email'] = '이메일 형식이 맞지 않아요.';
    if (_pw.text.length < 6) e['pw'] = '비밀번호는 6자 이상으로 정해 주세요.';
    if (_pw2.text != _pw.text) e['pw2'] = '비밀번호가 서로 달라요.';
    return e;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final errors = _validate();
    setState(() {
      _errors = errors;
      _serverError = null;
    });
    if (errors.isNotEmpty) return;
    setState(() => _busy = true);
    try {
      await AuthService.signUp(
        userId: _id.text,
        email: _email.text,
        password: _pw.text,
        phone: _phone.text,
        storeName: _store.text,
      );
      if (!mounted) return;
      toast(context, '가입을 환영해요! ${_store.text.trim()} 사장님');
      // 가입하면 바로 로그인 상태가 되므로, 이 화면을 닫으면 AuthGate가 홈을 보여 줌
      Navigator.of(context).pop();
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _serverError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      backLabel: '로그인으로',
      title: '회원가입',
      children: [
        const SmallTitle('매장 정보'),
        const SizedBox(height: 10),
        AuthField(label: '업체명', controller: _store, hint: '예: 토마토 샐러드', error: _errors['store']),
        AuthField(
          label: '전화번호',
          controller: _phone,
          hint: '010-1234-5678',
          keyboardType: TextInputType.phone,
          error: _errors['phone'],
          autofillHints: const [AutofillHints.telephoneNumber],
        ),
        const SizedBox(height: 6),
        const SmallTitle('로그인 정보'),
        const SizedBox(height: 10),
        AuthField(
          label: '아이디',
          controller: _id,
          hint: '예: tomato_salad',
          helper: '영문 소문자·숫자·밑줄(_) 4~20자',
          error: _errors['id'],
          autofillHints: const [AutofillHints.newUsername],
        ),
        AuthField(
          label: '이메일',
          controller: _email,
          hint: 'name@example.com',
          keyboardType: TextInputType.emailAddress,
          error: _errors['email'],
          autofillHints: const [AutofillHints.email],
        ),
        AuthField(
          label: '비밀번호',
          controller: _pw,
          hint: '6자 이상',
          password: true,
          error: _errors['pw'],
          autofillHints: const [AutofillHints.newPassword],
        ),
        AuthField(
          label: '비밀번호 확인',
          controller: _pw2,
          hint: '비밀번호를 한 번 더 입력',
          password: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          error: _errors['pw2'],
        ),
        if (_serverError != null) ...[
          NoticeBox(_serverError!, type: NoticeType.danger),
          const SizedBox(height: 12),
        ],
        AppButton(label: _busy ? '가입하는 중…' : '가입하기', full: true, onPressed: _busy ? null : _submit),
      ],
    );
  }
}
