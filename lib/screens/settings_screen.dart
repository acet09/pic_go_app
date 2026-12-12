import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'account_screen.dart';
import 'menu_screens.dart';
import 'setup_card.dart';
import 'onboarding_screen.dart';
import 'quick_menu.dart' show QuickMenuIcon, allQuickMenus, quickMenuById;
import 'regular_orders.dart';
import 'invoice_archive_screen.dart' show InvoiceArchiveScreen, supplierInvoiceCount;

/// 새 페이지 공통 틀 (흰 배경 + 스크롤)
class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.backLabel, required this.title, required this.children, this.titleTrailing});
  final String backLabel;
  final String title;
  final List<Widget> children;

  /// 제목 줄 오른쪽 끝에 붙는 것 (메뉴 추가의 숨은 명령 네모 등)
  final Widget? titleTrailing;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.pageBg,
        body: SafeArea(
          child: ScreenScroll(children: [
            BackLink(backLabel, onTap: () => Navigator.pop(context)),
            ScreenTitle(title, trailing: titleTrailing),
            const SizedBox(height: 18),
            ...children,
          ]),
        ),
      );
}

void _open(BuildContext context, Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

/// 매장 설정: 항목을 4개 묶음으로 접었다 펼쳐서 보여 줌
/// ① 재고 관리 ② 입고·거래처 ③ 메뉴·판매 ④ 계정·앱 (자주 쓰는 메뉴 항목도 모두 여기에서 열 수 있음)
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    _SettingsEntry quick(String id) {
      final m = quickMenuById(id)!;
      return (m.label, m.icon, () => m.open(context, s));
    }

    const grouped = {'stock', 'dashboard', 'low', 'items', 'usage', 'intake', 'suppliers', 'restock', 'recipe', 'ai'};
    final groups = <(String, IconData, List<_SettingsEntry>)>[
      ('재고 관리', Icons.inventory_2_rounded, [
        quick('stock'),
        quick('dashboard'),
        // 부족 품목은 자주 쓰는 메뉴에서 빠졌으므로 여기서 직접 재고 탭 '부족 품목'으로
        ('부족 품목', Icons.warning_amber_rounded, () {
          Navigator.popUntil(context, (r) => r.isFirst);
          s.openLowStock();
        }),
        quick('items'),
        quick('usage'),
        // 묶음에 아직 넣지 않은 자주 쓰는 메뉴가 생기면 여기에 붙음
        for (final m in allQuickMenus)
          if (!grouped.contains(m.id)) (m.label, m.icon, () => m.open(context, s)),
      ]),
      ('입고·거래처', Icons.local_shipping_rounded, [
        // 입고 검수는 자주 쓰는 메뉴에서 빠졌으므로 여기서 직접 입고 탭으로 이동
        ('입고 검수', Icons.document_scanner_rounded, () {
          Navigator.popUntil(context, (r) => r.isFirst);
          s.setTab(AppState.tabIntake);
        }),
        ('거래처 관리', Icons.local_shipping_rounded, () => _open(context, const SuppliersScreen())),
        quick('restock'),
      ]),
      ('메뉴·판매', Icons.restaurant_menu_rounded, [
        ('메뉴·레시피 관리', Icons.restaurant_menu_rounded, () => _open(context, const MenuListScreen())),
        quick('ai'),
      ]),
      ('계정·앱', Icons.manage_accounts_rounded, [
        ('초기 등록 (거래처·품목·메뉴)', Icons.flag_rounded, () => _open(context, const SetupPage())),
        ('개인정보 수정', Icons.person_rounded, () => _open(context, const AccountScreen())),
        ('시연 데이터 불러오기', Icons.playlist_add_check_rounded, () async {
          final ok = await confirmDialog(context, '예시 품목·거래처·메뉴로 채울까요?\n지금 데이터는 지워져요.');
          if (!ok || !context.mounted) return;
          context.read<AppState>().loadDemo();
          Navigator.popUntil(context, (r) => r.isFirst);
          toast(context, '시연 데이터를 불러왔어요.');
        }),
        ('데이터 초기화', Icons.restart_alt_rounded, () async {
          final ok = await confirmDialog(context, '모든 데이터를 지우고 빈 매장으로 초기화할까요?');
          if (!ok || !context.mounted) return;
          context.read<AppState>().reset();
          Navigator.popUntil(context, (r) => r.isFirst);
          toast(context, '초기화되었습니다.');
        }),
        ('앱 소개 다시 보기', Icons.info_outline_rounded, () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => OnboardingScreen(homeBuilder: (_) => const SizedBox(), replay: true)),
            )),
      ]),
    ];
    return SubPage(
      backLabel: '돌아가기',
      title: '매장 설정',
      children: [
        // 지금 로그인한 계정 (ERD 회원). 아래 설정은 모두 이 계정의 매장 데이터
        _AccountCard(member: context.watch<AppState>().member),
        const SizedBox(height: 16),
        for (final (title, icon, entries) in groups) _SettingsGroup(title: title, icon: icon, entries: entries),
        const SizedBox(height: 12),
        // 로그아웃은 묶음 밖 맨 아래에 따로 둠
        AppButton(
          label: '로그아웃',
          icon: const Icon(Icons.logout_rounded, size: 18),
          secondary: true,
          full: true,
          onPressed: () async {
            final ok = await confirmDialog(context, '로그아웃할까요?');
            if (!ok || !context.mounted) return;
            context.read<AppState>().setTab(AppState.tabHome);
            Navigator.popUntil(context, (r) => r.isFirst);
            await AuthService.signOut(); // AuthGate가 로그인 화면으로 바꿔 줌
          },
        ),
      ],
    );
  }
}

/// 설정 한 줄: (이름, 아이콘, 눌렀을 때)
typedef _SettingsEntry = (String, IconData, VoidCallback);

/// 접었다 펼치는 설정 묶음 (처음엔 접힘, 묶음 이름을 누르면 하위 항목이 펼쳐짐)
class _SettingsGroup extends StatefulWidget {
  const _SettingsGroup({required this.title, required this.icon, required this.entries});
  final String title;
  final IconData icon;
  final List<_SettingsEntry> entries;

  @override
  State<_SettingsGroup> createState() => _SettingsGroupState();
}

class _SettingsGroupState extends State<_SettingsGroup> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _expanded ? AppColors.blue.withValues(alpha: 0.35) : const Color(0xFFE5EBF4)),
        ),
        child: Column(children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(children: [
                QuickMenuIcon(widget.icon, size: 36),
                const SizedBox(width: 12),
                Expanded(child: Text(widget.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
                Text('${widget.entries.length}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.navInactive)),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: const Icon(Icons.expand_more_rounded, size: 22, color: AppColors.navInactive),
                ),
              ]),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: !_expanded
                ? const SizedBox(width: double.infinity)
                : Column(children: [
                    const Divider(height: 1, color: Color(0xFFEEF2F8)),
                    for (final (title, icon, onTap) in widget.entries)
                      InkWell(
                        onTap: onTap,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(22, 10, 14, 10),
                          child: Row(children: [
                            Icon(icon, size: 19, color: AppColors.blue),
                            const SizedBox(width: 12),
                            Expanded(child: Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
                            const Icon(Icons.chevron_right, size: 20, color: AppColors.navInactive),
                          ]),
                        ),
                      ),
                    const SizedBox(height: 4),
                  ]),
          ),
        ]),
      ),
    );
  }
}

/// 거래처 관리: [거래처 | 정기 발주] 탭 (12/12)
/// - 거래처: 거래처 카드 목록. 카드를 누르면 수정 페이지, 아래 버튼으로 새 거래처 등록
/// - 정기 발주: 요일별로 거래처마다 정한 정기 발주 ([RegularOrdersView])
class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key, this.initialTab = 0});

  /// 0 = 거래처, 1 = 정기 발주
  final int initialTab;

  static const tabLabels = ['거래처', '정기 발주'];

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  late int _tab = widget.initialTab.clamp(0, 1);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return SubPage(backLabel: '설정 목록', title: '거래처 관리', children: [
      _SupplierTabs(index: _tab, onChanged: (i) => setState(() => _tab = i)),
      const SizedBox(height: 14),
      if (_tab == 1)
        const RegularOrdersView()
      else ...[
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
          child: s.suppliers.isEmpty
              ? const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: SubText('등록된 거래처가 없습니다.'))
              : Column(children: [
                  for (final (i, x) in s.suppliers.indexed)
                    ListRow(
                      title: x.name,
                      subtitle: [
                        x.businessType.isEmpty ? '미분류' : x.businessType,
                        x.phone.isEmpty ? '전화번호 없음' : x.phone,
                        if (x.bizNumber.isNotEmpty) '사업자 ${x.bizNumber}',
                      ].join(' · '),
                      // 12/12: 정기 발주 요일·시간을 함께 ("발주 매주 월·목 오전 9:00", 묶음이 여럿이면 "월 오전 9:00 채소 · 금 오전 10:00 육류")
                      extra: Builder(builder: (_) {
                        final t = AppState.orderPlansText(x);
                        return Text(
                          t.isEmpty ? '발주 일정 없음' : (t.startsWith('매주') ? '발주 $t' : t),
                          style: TextStyle(
                              fontSize: 11.5, fontWeight: t.isEmpty ? FontWeight.w500 : FontWeight.w700, color: t.isEmpty ? AppColors.muted : AppColors.blue),
                        );
                      }),
                      trailing: const Icon(Icons.chevron_right, color: AppColors.navInactive, size: 20),
                      showDivider: i < s.suppliers.length - 1,
                      onTap: () => _open(context, SupplierEditScreen(supplierId: x.id)),
                    ),
                ]),
        ),
        const SizedBox(height: 18),
        AppButton(
          label: '거래처 추가',
          full: true,
          icon: const Icon(Icons.add, size: 18),
          onPressed: () => _open(context, const SupplierEditScreen(photo: true)),
        ),
      ],
    ]);
  }
}

/// 탭 선택 줄: [거래처][정기 발주]
class _SupplierTabs extends StatelessWidget {
  const _SupplierTabs({required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          for (final (i, label) in SuppliersScreen.tabLabels.indexed)
            Expanded(
              child: Material(
                color: i == index ? AppColors.blue : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onChanged(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: i == index ? Colors.white : AppColors.muted),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// 거래처 등록·수정 페이지. supplierId가 없으면 새 거래처 등록, 있으면 그 거래처 수정
class SupplierEditScreen extends StatefulWidget {
  const SupplierEditScreen(
      {super.key,
      this.supplierId,
      this.initialName = '',
      this.initialBiz = '',
      this.initialPhone = '',
      this.backLabel = '거래처 관리',
      this.notice,
      this.photo = false});
  final String? supplierId;

  /// 맨 위 [사진으로 등록]: 입고 탭(입고 검수)으로 가서 명세서를 찍으면 거래처·품목 자동 등록 + 바로 입고 (12/12).
  /// 거래처 관리의 [거래처 추가]에서만 (명세서 화면에서 넘어온 등록·수정 화면에는 없음)
  final bool photo;

  /// 새 거래처: 명세표에서 읽은 값 미리 채우기
  final String initialName;
  final String initialBiz;
  final String initialPhone;
  final String backLabel;

  /// 맨 위 안내 문구 (없으면 기본 문구). 초기 등록 [촬영으로 등록]에서 "명세서에서 읽었어요…"
  final String? notice;

  @override
  State<SupplierEditScreen> createState() => _SupplierEditScreenState();
}

/// 거래처 사업 분류 목록 (드롭다운). '기타'를 고르면 직접 입력
const supplierCategories = ['식자재 도매', '농산물', '축산물·정육', '수산물', '가공식품·공산품', '주류·음료', '포장재·소모품'];
const _otherCategory = '기타 (직접 입력)';

class _SupplierEditScreenState extends State<SupplierEditScreen> {
  final _name = TextEditingController();
  final _biz = TextEditingController();
  final _phone = TextEditingController();
  final _type = TextEditingController();
  String _originalName = '';

  /// 드롭다운에서 고른 값 ('' = 아직 선택 안 함, _otherCategory = 직접 입력)
  String _category = '';


  bool get _isNew => widget.supplierId == null;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    if (widget.supplierId == null) {
      _name.text = widget.initialName;
      _biz.text = widget.initialBiz;
      _phone.text = widget.initialPhone;
    }
    for (final x in s.suppliers) {
      if (x.id == widget.supplierId) {
        _originalName = x.name;
        _name.text = x.name;
        _biz.text = x.bizNumber;
        _phone.text = x.phone;
        _type.text = x.businessType;
      }
    }
    // 저장된 분류가 목록에 있으면 그 항목, 없으면 '기타'로 두고 입력칸에 그대로 보여 줌
    final t = _type.text.trim();
    _category = t.isEmpty ? '' : (supplierCategories.contains(t) ? t : _otherCategory);
  }

  @override
  void dispose() {
    for (final c in [_name, _biz, _phone, _type]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    FocusScope.of(context).unfocus();
    if (_category.isEmpty) {
      toast(context, '사업 분류를 선택해 주세요.');
      return;
    }
    final type = _category == _otherCategory ? _type.text : _category;
    final err = context.read<AppState>().saveSupplier(widget.supplierId, _name.text, _phone.text, type, _biz.text);
    if (err != null) {
      toast(context, err);
      return;
    }
    toast(context, _isNew ? '새 거래처를 등록했어요.' : '거래처 정보를 수정했어요.');
    Navigator.pop(context);
  }

  /// [사진으로 등록] (12/12): 따로 등록 화면을 열지 않고 입고 검수(입고 탭 촬영)로 보냄.
  /// 명세서로 한 번에 입고가 새 거래처·새 품목을 자동 등록하고 받은 수량을 재고에 넣음
  void _byPhoto() {
    final s = context.read<AppState>();
    if (s.receiptApproved) {
      s.startNewIntake(); // 지난 입고 완료 화면이면 새 촬영 화면으로
    } else {
      s.setTab(AppState.tabIntake); // 하던 입고가 있으면 그 화면 그대로
    }
    Navigator.popUntil(context, (r) => r.isFirst);
    toast(context, '명세서를 찍으면 거래처·품목이 자동으로 등록되고 바로 입고 검수로 이어져요.');
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(context, '$_originalName 거래처를 삭제할까요?');
    if (!ok || !mounted) return;
    context.read<AppState>().deleteSupplier(widget.supplierId!);
    toast(context, '거래처가 삭제되었습니다.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(backLabel: widget.backLabel, title: _isNew ? '새 거래처 등록' : '거래처 수정', children: [
      // 등록 / 수정 화면을 헷갈리지 않도록 맨 위에 표시
      _ModeBanner(
        isNew: _isNew,
        text: widget.notice ?? (_isNew ? '새 거래처를 등록하는 화면이에요.' : '‘$_originalName’ 정보를 수정하는 화면이에요.'),
      ),
      const SizedBox(height: 14),
      if (_isNew && widget.photo) ...[
        _PhotoRegisterTile(onTap: _byPhoto),
        const _OrDivider('또는 직접 입력'),
      ],
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LabeledField(label: '거래처 이름', controller: _name, hint: '예: 한빛식자재'),
          LabeledField(label: '사업자등록번호 (선택)', controller: _biz, hint: '123-45-67890', number: true),
          LabeledField(label: '전화번호', controller: _phone, hint: '010-0000-0000', phone: true),
          LabeledDropdown(
            label: '사업 분류',
            value: _category,
            options: [
              if (_category.isEmpty) ('', '선택해 주세요'),
              for (final c in supplierCategories) (c, c),
              (_otherCategory, _otherCategory),
            ],
            onChanged: (v) => setState(() {
              _category = v;
              if (v != _otherCategory) _type.text = v;
            }),
          ),
          if (_category == _otherCategory) LabeledField(label: '사업 분류 직접 입력', controller: _type, hint: '예: 제과 재료'),
          // 12/12: 정기 발주는 거래처 관리 › [정기 발주] 탭에서. 여기엔 한 줄만 (누르면 이 거래처 정기 발주 페이지)
          if (!_isNew) ...[
            const FieldLabel('정기 발주'),
            _RegularOrderLink(supplierId: widget.supplierId!),
            // 12/12: 이 거래처 명세서 (명세서 보관함을 이 거래처로 걸러서)
            const SizedBox(height: 12),
            const FieldLabel('명세서'),
            _InvoiceArchiveLink(supplier: _originalName),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      AppButton(label: _isNew ? '등록하기' : '수정 저장', full: true, onPressed: _save),
      if (!_isNew) ...[
        const SizedBox(height: 9),
        AppButton(label: '거래처 삭제', secondary: true, full: true, onPressed: _delete),
      ],
    ]);
  }
}

/// 거래처 수정의 정기 발주 한 줄: "월 오전 9:00 유제품 · 금 오전 10:00 육류 ›" (없으면 "정기 발주 없음"). 누르면 [RegularOrdersScreen]
class _RegularOrderLink extends StatelessWidget {
  const _RegularOrderLink({required this.supplierId});
  final String supplierId;

  @override
  Widget build(BuildContext context) {
    final sup = context.watch<AppState>().suppliers.where((x) => x.id == supplierId).firstOrNull;
    final t = sup == null ? '' : AppState.orderPlansText(sup);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFDCE5F0))),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(context, RegularOrdersScreen(supplierId: supplierId)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(children: [
            const Icon(Icons.event_repeat_rounded, size: 19, color: AppColors.blue),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                t.isEmpty ? '정기 발주 없음 · 눌러서 정하기' : t,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: t.isEmpty ? AppColors.muted : AppColors.ink),
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.navInactive),
          ]),
        ),
      ),
    );
  }
}

/// 거래처 수정의 "이 거래처 명세서 n장 ›" 한 줄. 누르면 명세서 보관함을 이 거래처로 걸러서 엶
class _InvoiceArchiveLink extends StatelessWidget {
  const _InvoiceArchiveLink({required this.supplier});
  final String supplier;

  @override
  Widget build(BuildContext context) {
    final n = supplierInvoiceCount(context.watch<AppState>(), supplier);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFDCE5F0))),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(context, InvoiceArchiveScreen(supplier: supplier, backLabel: '거래처 수정')),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(children: [
            const Icon(Icons.description_outlined, size: 19, color: AppColors.blue),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                n == 0 ? '이 거래처 명세서 없음' : '이 거래처 명세서 $n장',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: n == 0 ? AppColors.muted : AppColors.ink),
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.navInactive),
          ]),
        ),
      ),
    );
  }
}

/// 새 거래처 등록 맨 위 [사진으로 등록] 칸 (카메라 아이콘 · 이름 · 설명 · ›)
class _PhotoRegisterTile extends StatelessWidget {
  const _PhotoRegisterTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.quickBlueBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFC9D9FB)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: AppColors.blue, borderRadius: BorderRadius.circular(11)),
                child: const Icon(Icons.photo_camera_rounded, color: Colors.white, size: 21),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('사진으로 등록', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.quickBlueFg)),
                  SizedBox(height: 2),
                  Text('명세서 한 장으로 거래처·품목을 한 번에', style: TextStyle(fontSize: 12, color: AppColors.blue)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.blue),
            ]),
          ),
        ),
      );
}

/// ───── 또는 직접 입력 ─────
class _OrDivider extends StatelessWidget {
  const _OrDivider(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          const Expanded(child: Divider(color: AppColors.border)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
          ),
          const Expanded(child: Divider(color: AppColors.border)),
        ]),
      );
}

/// 등록(초록) / 수정(파랑) 구분 띠
class _ModeBanner extends StatelessWidget {
  const _ModeBanner({required this.isNew, required this.text});
  final bool isNew;
  final String text;

  @override
  Widget build(BuildContext context) {
    final fg = isNew ? AppColors.teal : AppColors.blue;
    final bg = isNew ? AppColors.tealBg : AppColors.blueLight;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(99)),
          child: Text(isNew ? '신규 등록' : '수정',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
        const SizedBox(width: 9),
        Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg))),
      ]),
    );
  }
}

/// 매장 설정 맨 위: 로그인한 업체명 + 로그인 중. 누르면 회원정보 수정
class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.member});
  final Member? member;

  @override
  Widget build(BuildContext context) {
    final m = member;
    return Material(
      color: AppColors.blueLight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFD6E2FF)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: m == null ? null : () => _open(context, const AccountScreen()),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: const Icon(Icons.storefront_outlined, color: AppColors.blue, size: 22),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(m?.storeName ?? '계정 정보를 불러오는 중…',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ),
              if (m != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.blue, borderRadius: BorderRadius.circular(99)),
                  child: const Text('로그인 중',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
              ],
              const Spacer(),
              const Icon(Icons.chevron_right, color: AppColors.navInactive),
            ],
          ),
        ),
      ),
    );
  }
}
