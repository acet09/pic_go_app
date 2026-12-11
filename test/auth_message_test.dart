// 로그인 계정 오류 문구 (Firebase '이메일 열거 보호'를 끈 상태에서 오는 오류 코드)
import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/services/auth_service.dart';

void main() {
  group('이메일 중복 안내', () {
    test('이메일 변경: 다른 계정이 쓰는 이메일이면 "이미 사용 중"', () {
      expect(AuthService.emailChangeMessage('email-already-in-use'), '이미 사용 중인 이메일이에요.');
      expect(AuthService.emailChangeMessage('invalid-credential'), '현재 비밀번호가 맞지 않아요.');
      expect(AuthService.emailChangeMessage('wrong-password'), '현재 비밀번호가 맞지 않아요.');
      expect(AuthService.emailChangeMessage('invalid-email'), '이메일 형식이 맞지 않아요.');
    });

    test('비밀번호 찾기: 가입 안 된 이메일이면 "가입되지 않은 이메일"', () {
      expect(AuthService.passwordResetMessage('user-not-found'), '가입되지 않은 이메일이에요.');
      expect(AuthService.passwordResetMessage('invalid-email'), '이메일 형식이 맞지 않아요.');
    });
  });
}
