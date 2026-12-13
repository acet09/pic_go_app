import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// ERD v0.6 '회원' 테이블 한 행.
/// Firestore 위치: users/{회원ID}  (회원ID = Firebase 로그인 계정 uid)
/// 비밀번호는 Firebase Authentication이 해시해서 따로 보관하므로 DB에는 저장하지 않는다.
class Member {
  const Member({
    required this.memberId,
    required this.userId,
    required this.email,
    required this.phone,
    required this.storeName,
    this.ownerName = '',
    this.profileIcon = 'store',
    this.joinedAt,
  });

  final String memberId; // 회원ID
  final String userId; // 아이디
  final String email; // 이메일
  final String phone; // 전화번호
  final String storeName; // 업체명
  final String ownerName; // 대표자 이름 (홈 'OOO 사장님')
  final String profileIcon; // 프로필 아이콘 키 (widgets/profile_icons.dart)
  final DateTime? joinedAt; // 가입일시

  factory Member.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    return Member(
      memberId: doc.id,
      userId: (d['아이디'] ?? '') as String,
      email: (d['이메일'] ?? '') as String,
      phone: (d['전화번호'] ?? '') as String,
      storeName: (d['업체명'] ?? '') as String,
      ownerName: (d['대표자명'] ?? '') as String,
      profileIcon: (d['프로필아이콘'] ?? 'store') as String,
      joinedAt: (d['가입일시'] as Timestamp?)?.toDate(),
    );
  }
}

/// 화면에 그대로 보여 줄 한글 오류
class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.code});
  final String message;

  /// Firebase 오류 코드 (예: 'email-already-in-use'). 화면이 경우별로 다르게 보여 줄 때 씀
  final String? code;
  @override
  String toString() => message;
}

/// 회원가입·로그인·로그아웃과 회원 정보 읽기
class AuthService {
  AuthService._();

  static FirebaseAuth get _auth => FirebaseAuth.instance;
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> get _users => _db.collection('users');
  static CollectionReference<Map<String, dynamic>> get _usernames => _db.collection('usernames');

  /// 아이디 규칙: 영문 소문자·숫자·밑줄 4~20자
  static final userIdPattern = RegExp(r'^[a-z0-9_]{4,20}$');

  /// 비밀번호 규칙: 영문·숫자·특수기호를 모두 넣어 6자 이상 (공백 불가)
  static final passwordPattern = RegExp(r'^(?=.*[A-Za-z])(?=.*[0-9])(?=.*[^A-Za-z0-9\s])\S{6,}$');
  static const passwordRule = '영문·숫자·특수기호를 모두 넣어 6자 이상';

  /// 가입 화면에서 아이디를 입력하는 동안 바로 중복 확인 (usernames/{아이디} 문서가 있으면 사용 중)
  static Future<bool> isUserIdTaken(String userId) async {
    final id = userId.trim().toLowerCase();
    if (!userIdPattern.hasMatch(id)) return false;
    try {
      return (await _usernames.doc(id).get()).exists;
    } on FirebaseException {
      return false; // 확인 실패(인터넷 등)는 가입하기를 누를 때 다시 확인
    }
  }

  static Stream<User?> authChanges() => _auth.authStateChanges();

  /// 로그인한 회원 정보를 실시간으로 받는다. 가입 직후 문서가 아직 없으면 null.
  static Stream<Member?> memberStream(String uid) =>
      _users.doc(uid).snapshots().map((d) => d.exists ? Member.fromDoc(d) : null);

  /// 회원가입: 계정 생성 → users/{uid}(회원) + usernames/{아이디}(아이디 연결표) 저장
  static Future<void> signUp({
    required String userId,
    required String email,
    required String password,
    required String phone,
    required String storeName,
  }) async {
    final id = userId.trim().toLowerCase();
    final mail = email.trim();
    final nameRef = _usernames.doc(id);

    try {
      if ((await nameRef.get()).exists) throw const AuthFailure('이미 사용 중인 아이디예요.', code: 'user-id-taken');
    } on FirebaseException catch (e) {
      throw AuthFailure(_message(e.code));
    }

    final UserCredential cred;
    try {
      cred = await _auth.createUserWithEmailAndPassword(email: mail, password: password);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e.code), code: e.code);
    }

    final uid = cred.user!.uid;
    try {
      final batch = _db.batch();
      batch.set(nameRef, {'uid': uid, '이메일': mail});
      batch.set(_users.doc(uid), {
        '회원ID': uid,
        '아이디': id,
        '이메일': mail,
        '전화번호': phone.trim(),
        '업체명': storeName.trim(),
        '가입일시': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)); // 매장 예시 데이터 생성 표시가 먼저 써졌어도 지우지 않도록 합치기
      await batch.commit();
    } catch (_) {
      // 그 사이 다른 사람이 같은 아이디로 가입한 경우 등: 방금 만든 계정을 지워 되돌림
      try {
        await cred.user?.delete();
      } catch (_) {}
      throw const AuthFailure('회원 정보를 저장하지 못했어요. 아이디를 바꿔서 다시 시도해 주세요.');
    }
  }

  /// 로그인: 아이디 또는 이메일 + 비밀번호
  static Future<void> signIn(String idOrEmail, String password) async {
    var email = idOrEmail.trim();
    try {
      if (!email.contains('@')) {
        final snap = await _usernames.doc(email.toLowerCase()).get();
        if (!snap.exists) throw const AuthFailure('아이디 또는 비밀번호가 맞지 않아요.');
        email = (snap.data()?['이메일'] ?? '') as String;
      }
      await _auth.signInWithEmailAndPassword(email: email, password: password);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e.code));
    } on FirebaseException catch (e) {
      throw AuthFailure(_message(e.code));
    }
  }

  /// 비밀번호 재설정 메일 보내기
  static Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(passwordResetMessage(e.code));
    }
  }

  static Future<void> signOut() => _auth.signOut();

  /// 회원정보 수정: 업체명·전화번호·대표자명·프로필 아이콘 (ERD 회원)
  static Future<void> updateProfile({
    required String uid,
    required String storeName,
    required String phone,
    String? ownerName,
    String? profileIcon,
  }) async {
    try {
      await _users.doc(uid).set({
        '업체명': storeName.trim(),
        '전화번호': phone.trim(),
        if (ownerName != null) '대표자명': ownerName.trim(),
        if (profileIcon != null) '프로필아이콘': profileIcon,
      }, SetOptions(merge: true));
    } on FirebaseException catch (e) {
      throw AuthFailure(_message(e.code));
    }
  }

  /// 이메일 변경 요청: 현재 비밀번호로 본인 확인 → 새 이메일로 인증 링크 발송.
  /// 링크를 누르면 로그인 이메일이 바뀌고, 다음 로그인 때 DB(회원.이메일)도 맞춰진다.
  static Future<void> requestEmailChange({required String newEmail, required String password}) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) throw const AuthFailure('다시 로그인해 주세요.');
    try {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: user.email!, password: password));
      await user.verifyBeforeUpdateEmail(newEmail.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(emailChangeMessage(e.code));
    }
  }

  /// 로그인 계정 이메일이 바뀌었으면(인증 링크 클릭 후) DB의 회원.이메일과 아이디 연결표도 맞춘다.
  static Future<void> syncEmail(Member m) async {
    final authEmail = _auth.currentUser?.email;
    if (authEmail == null || authEmail == m.email) return;
    final batch = _db.batch();
    batch.set(_users.doc(m.memberId), {'이메일': authEmail}, SetOptions(merge: true));
    if (m.userId.isNotEmpty) {
      batch.set(_usernames.doc(m.userId), {'uid': m.memberId, '이메일': authEmail});
    }
    await batch.commit();
  }

  /// 매장 데이터가 들어 있는 하위 컬렉션 (StoreRepository와 같은 이름)
  /// '바코드'는 12/11 기능 삭제 전 데이터가 남아 있을 수 있어 탈퇴할 때 함께 지움
  /// 12/13: '시연기록'(시연 데이터의 지난 재고이력 묶음) 추가
  static const _storeCollections = ['품목', '거래처', '메뉴', '바코드', '옵션규칙', '재고이력', '입고기록', '재입고요청', '마감이력', '시연기록'];

  /// 회원 탈퇴: 비밀번호로 본인 확인 → 매장 데이터·회원 정보·아이디 연결표 삭제 → 로그인 계정 삭제.
  /// 되돌릴 수 없다.
  static Future<void> deleteAccount({required String password}) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) throw const AuthFailure('다시 로그인해 주세요.');
    final uid = user.uid;

    // 1) 본인 확인 (최근 로그인이 아니면 계정 삭제가 거부되므로 먼저 다시 인증)
    try {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: user.email!, password: password));
    } on FirebaseAuthException catch (e) {
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        throw const AuthFailure('비밀번호가 맞지 않아요.');
      }
      throw AuthFailure(_message(e.code));
    }

    // 2) Firestore: 매장 데이터 → 아이디 연결표 → 회원 문서
    try {
      final userRef = _users.doc(uid);
      final userId = ((await userRef.get()).data()?['아이디'] ?? '') as String;
      for (final name in _storeCollections) {
        final docs = (await userRef.collection(name).get()).docs;
        for (var i = 0; i < docs.length; i += 400) {
          final batch = _db.batch();
          for (final d in docs.skip(i).take(400)) {
            batch.delete(d.reference);
          }
          await batch.commit();
        }
      }
      final batch = _db.batch();
      if (userId.isNotEmpty) {
        final nameRef = _usernames.doc(userId);
        final nameDoc = await nameRef.get();
        if (nameDoc.data()?['uid'] == uid) batch.delete(nameRef);
      }
      batch.delete(userRef);
      await batch.commit();
    } on FirebaseException catch (e) {
      throw AuthFailure('회원 정보를 지우지 못했어요. ${_message(e.code)}');
    }

    // 3) 로그인 계정 삭제 → AuthGate가 로그인 화면으로 바꿈
    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure('계정을 지우지 못했어요. ${_message(e.code)}');
    }
  }

  // 중복 이메일 알림은 Firebase 콘솔의 '이메일 열거 보호'가 꺼져 있어야 옴
  // (켜져 있으면 Firebase가 오류 없이 메일만 안 보내서, 앱은 '보냈어요'로 안내하게 됨)

  /// 이메일 변경 요청 오류 문구: 다른 계정이 쓰는 이메일이면 '이미 사용 중'
  static String emailChangeMessage(String code) => switch (code) {
        'email-already-in-use' => '이미 사용 중인 이메일이에요.',
        'wrong-password' || 'invalid-credential' => '현재 비밀번호가 맞지 않아요.',
        _ => _message(code),
      };

  /// 비밀번호 재설정 오류 문구: 가입 안 된 이메일이면 '가입되지 않은 이메일'
  static String passwordResetMessage(String code) => switch (code) {
        'user-not-found' => '가입되지 않은 이메일이에요.',
        _ => _message(code),
      };

  static String _message(String code) => switch (code) {
        'email-already-in-use' => '이미 가입된 이메일이에요.',
        'invalid-email' => '이메일 형식이 맞지 않아요.',
        'weak-password' => '비밀번호는 영문·숫자·특수기호를 모두 넣어 6자 이상으로 정해 주세요.',
        'user-not-found' || 'wrong-password' || 'invalid-credential' => '아이디 또는 비밀번호가 맞지 않아요.',
        'user-disabled' => '사용이 중지된 계정이에요.',
        'too-many-requests' => '시도가 너무 많아요. 잠시 후 다시 해 주세요.',
        'network-request-failed' || 'unavailable' => '인터넷 연결을 확인해 주세요.',
        'operation-not-allowed' => '이메일 로그인이 꺼져 있어요. Firebase 설정을 확인해 주세요.',
        'permission-denied' => '접근 권한이 없어요. 보안 규칙을 확인해 주세요.',
        _ => '오류가 발생했어요. ($code)',
      };
}
