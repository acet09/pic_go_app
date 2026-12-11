import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/auth_field.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/profile_icons.dart';
import 'settings_screen.dart' show SubPage;

/// 홈 프로필 카드를 누르면 나오는 화면: 프로필 사진 / 아이콘 고르기만
/// (이메일·업체명·전화번호 같은 회원정보는 설정 → 회원정보 수정에서)
class ProfilePhotoScreen extends StatefulWidget {
  const ProfilePhotoScreen({super.key});

  @override
  State<ProfilePhotoScreen> createState() => _ProfilePhotoScreenState();
}

class _ProfilePhotoScreenState extends State<ProfilePhotoScreen> {
  late final Member? _m = context.read<AppState>().member;
  late String _icon = _m?.profileIcon ?? 'store';
  late String? _imagePath = context.read<AppState>().profileImagePath;
  bool _photoChanged = false;
  bool _busy = false;

  Future<void> _pickFromGallery() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 85);
      if (picked == null || !mounted) return; // 선택 취소
      setState(() {
        _imagePath = picked.path;
        _photoChanged = true;
      });
    } catch (_) {
      if (mounted) toast(context, '사진을 불러오지 못했어요.');
    }
  }

  Future<void> _save() async {
    final m = _m;
    if (m == null) return;
    setState(() => _busy = true);
    try {
      // 아이콘은 회원정보(Firestore)에, 사진은 이 휴대폰에 저장. 업체명·전화번호는 그대로 둔다.
      if (_icon != m.profileIcon) {
        await AuthService.updateProfile(uid: m.memberId, storeName: m.storeName, phone: m.phone, profileIcon: _icon);
      }
      if (_photoChanged && mounted) {
        final err = await context.read<AppState>().setProfilePhoto(_imagePath);
        if (err != null && mounted) {
          toast(context, err);
          return;
        }
      }
      if (!mounted) return;
      toast(context, '프로필을 저장했어요.');
      Navigator.pop(context);
    } on AuthFailure catch (err) {
      if (mounted) toast(context, err.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SubPage(
        backLabel: '홈',
        title: '프로필 사진',
        children: [
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: ProfileAvatar(icon: _icon, imagePath: _imagePath, size: 96)),
              const SizedBox(height: 16),
              AppButton(label: '갤러리에서 사진 선택', full: true, onPressed: _pickFromGallery),
              if (_imagePath != null) ...[
                const SizedBox(height: 8),
                AppButton(
                  label: '사진 지우고 아이콘 쓰기',
                  secondary: true,
                  full: true,
                  onPressed: () => setState(() {
                    _imagePath = null;
                    _photoChanged = true;
                  }),
                ),
              ],
              const SizedBox(height: 18),
              const SmallTitle('또는 아이콘 선택'),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final (key, label, icon) in profileIcons)
                  Semantics(
                    button: true,
                    selected: _imagePath == null && _icon == key,
                    label: '$label 아이콘',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() {
                        _icon = key;
                        if (_imagePath != null) {
                          _imagePath = null; // 아이콘을 고르면 사진 대신 아이콘
                          _photoChanged = true;
                        }
                      }),
                      child: Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _imagePath == null && _icon == key ? AppColors.blueLight : AppColors.iconBtnBg,
                          border: Border.all(color: _imagePath == null && _icon == key ? AppColors.blue : Colors.transparent, width: 2),
                        ),
                        child: Icon(icon, size: 24, color: _imagePath == null && _icon == key ? AppColors.blue : AppColors.iconBtnFg),
                      ),
                    ),
                  ),
              ]),
            ]),
          ),
          const SizedBox(height: 16),
          AppButton(label: _busy ? '저장 중…' : '저장', full: true, onPressed: _busy ? null : _save),
        ],
      );
}

/// 회원정보 수정: 사장님 이름, 업체명, 전화번호, 이메일 (ERD 회원 테이블). 프로필 사진·아이콘은 홈 프로필 카드에서
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  late final Member? _m = context.read<AppState>().member;
  late final _store = TextEditingController(text: _m?.storeName ?? '');
  late final _owner = TextEditingController(text: _m?.ownerName ?? '');
  // 프로필 사진·아이콘은 12/11에 홈에서 뺌 (ProfilePhotoScreen은 더 이상 열지 않음)
  late final _phone = TextEditingController(text: PhoneNumberFormatter.format(_m?.phone ?? ''));
  late final _email = TextEditingController(text: _m?.email ?? '');
  final _pw = TextEditingController();

  Map<String, String> _errors = {};
  String? _notice;
  bool _noticeError = false;
  bool _busy = false;

  bool get _emailChanged {
    final m = _m;
    return m != null && _email.text.trim() != m.email;
  }

  @override
  void initState() {
    super.initState();
    _email.addListener(() => setState(() {})); // 이메일을 바꾸면 비밀번호 칸 보이기
  }

  @override
  void dispose() {
    for (final c in [_store, _owner, _phone, _email, _pw]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final m = _m;
    if (m == null) return;
    FocusScope.of(context).unfocus();
    final e = <String, String>{};
    if (_store.text.trim().isEmpty) e['store'] = '업체명을 입력해 주세요.';
    final digits = _phone.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 9 || digits.length > 11) e['phone'] = '전화번호를 확인해 주세요.';
    if (_emailChanged) {
      if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) e['email'] = '이메일 형식이 맞지 않아요.';
      if (_pw.text.isEmpty) e['pw'] = '이메일을 바꾸려면 현재 비밀번호를 입력해 주세요.';
    }
    setState(() {
      _errors = e;
      _notice = null;
    });
    if (e.isNotEmpty) return;

    setState(() => _busy = true);
    try {
      // 프로필 아이콘은 건드리지 않음 (홈 프로필 카드에서 바꿈)
      await AuthService.updateProfile(uid: m.memberId, storeName: _store.text, phone: _phone.text, ownerName: _owner.text);
      if (_emailChanged) {
        await AuthService.requestEmailChange(newEmail: _email.text, password: _pw.text);
        if (!mounted) return;
        _pw.clear();
        setState(() {
          _noticeError = false;
          _notice = '업체명·전화번호를 저장했어요.\n'
              '${_email.text.trim()}(으)로 인증 메일을 보냈어요. 메일의 링크를 누르면 이메일이 바뀌어요. '
              '바뀐 뒤에는 새 이메일(또는 아이디)로 다시 로그인해 주세요.';
        });
      } else {
        if (!mounted) return;
        toast(context, '회원정보를 저장했어요.');
        Navigator.pop(context);
      }
    } on AuthFailure catch (err) {
      if (mounted) {
        setState(() {
          _noticeError = true;
          _notice = err.message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    return SubPage(
      backLabel: '매장 설정',
      title: '회원정보 수정',
      children: [
        if (m != null) ...[
          SubText('아이디: ${m.userId}'),
          const SizedBox(height: 16),
        ],
        AuthField(label: '사장님 이름', controller: _owner),
        AuthField(label: '매장(식당) 이름', controller: _store, error: _errors['store']),
        AuthField(
          label: '전화번호',
          controller: _phone,
          keyboardType: TextInputType.phone,
          inputFormatters: const [PhoneNumberFormatter()],
          error: _errors['phone'],
        ),
        AuthField(
          label: '이메일',
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          error: _errors['email'],
        ),
        if (_emailChanged)
          AuthField(
            label: '현재 비밀번호 (본인 확인)',
            controller: _pw,
            password: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            error: _errors['pw'],
          ),
        if (_notice != null) ...[
          NoticeBox(_notice!, type: _noticeError ? NoticeType.danger : NoticeType.success),
          const SizedBox(height: 12),
        ],
        AppButton(label: _busy ? '저장 중…' : '저장', full: true, onPressed: _busy || m == null ? null : _save),
        const SizedBox(height: 10),
        // 저장하지 않고 매장 설정으로 돌아가기
        AppButton(label: '돌아가기', secondary: true, full: true, onPressed: _busy ? null : () => Navigator.pop(context)),
        const SizedBox(height: 28),
        Center(
          child: TextButton(
            onPressed: _busy || m == null
                ? null
                : () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WithdrawScreen())),
            child: const Text('회원 탈퇴', style: TextStyle(fontSize: 12, color: AppColors.muted, decoration: TextDecoration.underline)),
          ),
        ),
      ],
    );
  }
}

/// 회원 탈퇴: 안내 → 비밀번호 확인 → 매장 데이터·계정 삭제
class WithdrawScreen extends StatefulWidget {
  const WithdrawScreen({super.key});

  @override
  State<WithdrawScreen> createState() => _WithdrawScreenState();
}

class _WithdrawScreenState extends State<WithdrawScreen> {
  final _pw = TextEditingController();
  bool _agree = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  Future<void> _withdraw() async {
    FocusScope.of(context).unfocus();
    if (_pw.text.isEmpty) {
      setState(() => _error = '비밀번호를 입력해 주세요.');
      return;
    }
    final ok = await confirmDialog(context, '정말 탈퇴할까요?\n모든 매장 데이터가 지워지고 되돌릴 수 없어요.');
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final s = context.read<AppState>();
    try {
      await AuthService.deleteAccount(password: _pw.text);
      if (!mounted) return;
      s.setTab(AppState.tabHome);
      Navigator.popUntil(context, (r) => r.isFirst);
      toast(context, '탈퇴가 완료되었어요. 그동안 픽고를 이용해 주셔서 감사합니다.');
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<AppState>().member;
    return SubPage(
      backLabel: '회원정보 수정',
      title: '회원 탈퇴',
      children: [
        const NoticeBox(
          '탈퇴하면 아래 정보가 모두 지워지고 되돌릴 수 없어요.\n'
          '· 품목·재고, 거래처, 메뉴·레시피, 옵션 규칙\n'
          '· 회원정보(아이디·업체명·전화번호·이메일)\n'
          '같은 아이디로 다시 가입할 수 있어요.',
          type: NoticeType.danger,
        ),
        const SizedBox(height: 16),
        if (m != null) ...[
          SubText('탈퇴할 계정: ${m.userId} (${m.email})'),
          const SizedBox(height: 12),
        ],
        AuthField(
          label: '비밀번호 (본인 확인)',
          controller: _pw,
          password: true,
          textInputAction: TextInputAction.done,
          error: _error,
        ),
        CheckboxListTile(
          value: _agree,
          onChanged: _busy ? null : (v) => setState(() => _agree = v ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('안내 내용을 확인했고, 데이터 삭제에 동의해요.', style: TextStyle(fontSize: 13)),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy || !_agree ? null : _withdraw,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.red,
            foregroundColor: Colors.white,
            minimumSize: const Size(double.infinity, 44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          child: Text(_busy ? '탈퇴 처리 중…' : '탈퇴하기'),
        ),
      ],
    );
  }
}
