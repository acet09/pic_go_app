import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import 'login_screen.dart';

/// 로그인 여부에 따라 로그인 화면 또는 홈을 보여 준다.
/// 로그인하면 Firestore users/{uid}(회원 정보)를 실시간으로 받아 AppState.member에 넣는다.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.homeBuilder});

  final WidgetBuilder homeBuilder;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  StreamSubscription<User?>? _authSub;
  StreamSubscription<Member?>? _memberSub;
  User? _user;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _authSub = AuthService.authChanges().listen((user) {
      if (!mounted) return;
      if (user?.uid != _user?.uid || !_ready) _watchMember(user?.uid);
      setState(() {
        _user = user;
        _ready = true;
      });
    });
  }

  void _watchMember(String? uid) {
    _memberSub?.cancel();
    _memberSub = null;
    final s = context.read<AppState>();
    if (uid == null) {
      s.setMember(null);
      s.clearStore(); // 로그아웃: 이전 회원의 매장 데이터를 지움
      return;
    }
    _memberSub = AuthService.memberStream(uid).listen((m) {
      s.setMember(m);
      if (m != null) AuthService.syncEmail(m).catchError((_) {}); // 이메일 변경 인증 후 DB 맞추기
    }, onError: (_) {});
    if (s.storeUid != uid) s.loadStore(uid); // 이 회원의 거래처·품목·메뉴 불러오기
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _memberSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return _loading(null);
    final user = _user;
    if (user == null) return const LoginScreen();
    final s = context.watch<AppState>();
    if (s.storeUid != user.uid) {
      if (s.storeError != null && !s.storeLoading) return _failed(s, user.uid);
      return _loading('매장 정보를 불러오는 중…');
    }
    return widget.homeBuilder(context);
  }

  Widget _loading(String? text) => Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              if (text != null) ...[
                const SizedBox(height: 14),
                Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted)),
              ],
            ],
          ),
        ),
      );

  Widget _failed(AppState s, String uid) => Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.storeError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.red)),
                const SizedBox(height: 14),
                AppButton(label: '다시 시도', onPressed: () => s.loadStore(uid)),
                TextButton(onPressed: AuthService.signOut, child: const Text('로그아웃')),
              ],
            ),
          ),
        ),
      );
}
