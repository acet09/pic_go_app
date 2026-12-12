import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../models/business.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/hidden_tap.dart';
import 'settings_screen.dart';

/// 메뉴·레시피 관리: 메뉴 목록 + 메뉴 추가
class MenuListScreen extends StatelessWidget {
  const MenuListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return SubPage(backLabel: '돌아가기', title: '메뉴·레시피 관리', children: [
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        child: s.menus.isEmpty
            ? const Padding(padding: EdgeInsets.symmetric(vertical: 13), child: SubText('메뉴 없음'))
            : Column(children: [
                for (final (i, m) in s.menus.indexed)
                  ListRow(
                    title: m.name,
                    subtitle: 'POS ${m.aliases.join(' / ')} · 재료 ${m.recipe.length}개 · 원가 ${fmt(s.menuCost(m).roundToDouble())}원',
                    showDivider: i < s.menus.length - 1,
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MenuEditScreen(menuId: m.id))),
                  ),
              ]),
      ),
      const SizedBox(height: 14),
      AppButton(
        label: '메뉴 추가',
        full: true,
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MenuEditScreen())),
      ),
    ]);
  }
}

/// 배달 주문에 쓰는 포장 용기: 어떤 품목을, 무엇 기준으로 차감할지 (예전: '배달 용기' 품목 고정)
class _DeliveryPackCard extends StatelessWidget {
  const _DeliveryPackCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // 보관 구분이 '기타'(용기·숟가락 같은 비식품)인 품목만. 이미 골라 둔 품목은 그대로 보이게 포함
    final options = [
      ('', '차감 안 함'),
      for (final x in s.items)
        if (x.storage == '기타' || x.id == s.deliveryPackItemId) (x.id, '${x.name} (${x.unit})'),
    ];
    final value = options.any((o) => o.$1 == s.deliveryPackItemId) ? s.deliveryPackItemId : '';
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LabeledDropdown(
          key: ValueKey('pack-$value-${s.items.length}'),
          label: '배달 판매 때 함께 차감할 품목',
          value: value,
          options: options,
          onChanged: (v) => s.setDeliveryPack(v, s.deliveryPackBasis),
        ),
        if (value.isNotEmpty) ...[
          const FieldLabel('차감 기준'),
          Wrap(spacing: 7, children: [
            AppPill('배달 메뉴 1개당 1개', active: s.deliveryPackBasis == 'menu', onTap: () => s.setDeliveryPack(value, 'menu')),
            AppPill('배달 주문 1건당 1개', active: s.deliveryPackBasis == 'order', onTap: () => s.setDeliveryPack(value, 'order')),
          ]),
          const SizedBox(height: 8),
        ],
      ]),
    );
  }
}

/// 메뉴 추가·수정 (menuId가 없으면 새 메뉴).
/// 재료가 품목 목록에 없으면 [+ 목록에 없는 재료]로 이름·단위만 넣어 바로 새 품목으로 등록 (12/12).
/// 저장하지 않고 나가면 이 화면에서 새로 만든 재료는 지움
class MenuEditScreen extends StatefulWidget {
  const MenuEditScreen({super.key, this.menuId});
  final String? menuId;

  @override
  State<MenuEditScreen> createState() => _MenuEditScreenState();
}

class _MenuEditScreenState extends State<MenuEditScreen> {
  final _name = TextEditingController();
  final _price = TextEditingController(); // 판매가 (선택)
  // POS 상품명 칸은 화면에서 뺐음. 저장된 별칭은 그대로 두고, 메뉴 이름을 바꾸면 옛 이름 대신 새 이름으로 연결
  String _origName = '';
  String _origAlias = '';
  List<RecipeRow> _rows = [];
  int _version = 0; // 줄을 지우면 입력칸을 새로 그리기 위한 번호
  late final AppState _state; // dispose에서 쓰려고 미리 잡아 둠
  final Set<String> _newIds = {}; // 이 화면에서 새로 등록한 재료(품목) id
  bool _saved = false;

  bool get _isNew => widget.menuId == null;

  /// 재료(품목)의 기본단위. 단위 목록에 없으면 개
  String _unitOf(String itemId) {
    final u = context.read<AppState>().itemById(itemId)?.unit;
    return u != null && units.contains(u) ? u : '개';
  }

  @override
  void initState() {
    super.initState();
    _state = context.read<AppState>();
    final m = widget.menuId == null ? null : context.read<AppState>().menuById(widget.menuId!);
    if (m != null) {
      final c = m.copy(); // 저장 전까지 원본을 바꾸지 않도록 복사본으로 편집
      _name.text = c.name;
      _origName = c.name;
      _origAlias = c.posAlias;
      _price.text = c.price == null ? '' : '${c.price}';
      _rows = c.recipe;
    } else {
      // 새 메뉴: 등록된 첫 품목으로 재료 한 줄 (품목이 없으면 빈 상태)
      final st = context.read<AppState>();
      final first = st.items.where((x) => x.id != st.deliveryPackItemId).firstOrNull;
      _rows = first == null ? [] : [RecipeRow(id: 'r${DateTime.now().millisecondsSinceEpoch}', itemId: first.id, qty: 1, unit: units.contains(first.unit) ? first.unit : '개')];
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    // 저장하지 않고 나가면 새로 만든 재료를 지움 (화면을 닫는 중이라 한 박자 뒤에)
    if (!_saved && _newIds.isNotEmpty) {
      final st = _state;
      final ids = {..._newIds};
      Future.microtask(() => st.discardMenuIngredients(ids));
    }
    super.dispose();
  }

  /// [+ 목록에 없는 재료]: 이름·단위만 받아 새 품목(재고 0)으로 등록하고 재료 줄을 하나 더함
  Future<void> _addNewIngredient() async {
    final res = await showDialog<({String id, bool existed})>(
      context: context,
      builder: (_) => _NewIngredientDialog(state: _state),
    );
    if (res == null || !mounted) return;
    final item = _state.itemById(res.id);
    if (item == null) return;
    setState(() {
      if (!res.existed) _newIds.add(res.id);
      _rows.add(RecipeRow(
          id: 'r${DateTime.now().millisecondsSinceEpoch}', itemId: res.id, qty: 1, unit: _unitOf(res.id)));
    });
    if (res.existed) toast(context, '‘${item.name}’은(는) 이미 있는 품목이라 그 품목으로 넣었어요.');
  }

  /// 숨은 명령(시연용)으로 채우는 토마토 샐러드: 시연 데이터([AppState.defaultMenus])와 같은 레시피.
  /// 재료마다 가게 품목에서 찾을 이름(띄어쓰기 무시, 앞쪽 우선)과 넣을 양(앞쪽부터 그 품목 단위로 환산되는 것)
  static const _demoName = '토마토 샐러드';
  static const _demoPrice = 9000;
  static const _demoRecipe = <({List<String> names, List<(double, String)> amounts})>[
    (names: ['완숙토마토', '토마토'], amounts: [(2, '개'), (400, 'g')]), // 2개 (1개 약 200g)
    (names: ['양파'], amounts: [(50, 'g'), (0.25, '개')]), // 1/4개
    (names: ['바질'], amounts: [(3, 'g'), (1, '개')]), // 잎 5~6장
    (names: ['올리브오일', '올리브유'], amounts: [(15, 'ml'), (15, 'g')]), // 1.5스푼
    // 12/12: 명세서 품목명 '레몬착즙원액'을 먼저 (없으면 이 이름으로 새로 만듦 → 나중에 명세서로 입고해도 같은 품목)
    (names: ['레몬착즙원액', '레몬즙 원액', '레몬즙'], amounts: [(15, 'ml'), (15, 'g')]), // 1.5스푼
  ];

  /// 숨은 명령 (12/12 시연용): 제목 오른쪽 보이지 않는 네모를 두 번 누르면 토마토 샐러드 이름 · 판매가 · 재료 5개를 채움 ([저장]은 직접)
  /// 가게에 없는 재료는 [+ 목록에 없는 재료]처럼 재고 0 새 품목으로 넣음 → 저장하지 않고 나가면 지움
  void _fillDemoMenu() {
    if (!mounted) return;
    String key(String v) => v.replaceAll(RegExp(r'\s+'), '');
    final rows = <RecipeRow>[];
    final stamp = DateTime.now().millisecondsSinceEpoch;
    for (final (i, d) in _demoRecipe.indexed) {
      var item = [
        for (final n in d.names) ..._state.items.where((x) => x.id != _state.deliveryPackItemId && key(x.name) == key(n)),
      ].firstOrNull;
      if (item == null) {
        final res = _state.addIngredientFromMenu(d.names.first, d.amounts.first.$2);
        if (res.id == null) continue;
        if (!res.existed) _newIds.add(res.id!);
        item = _state.itemById(res.id!);
        if (item == null) continue;
      }
      final it = item;
      final (qty, unit) = d.amounts.firstWhere((a) => _state.toStockUnit(it, a.$1, a.$2) != null, orElse: () => d.amounts.first);
      rows.add(RecipeRow(id: 'r$stamp$i', itemId: it.id, qty: qty, unit: unit));
    }
    FocusScope.of(context).unfocus();
    HapticFeedback.mediumImpact();
    setState(() {
      _name.text = _demoName;
      _price.text = '$_demoPrice';
      _rows = rows;
      _version++;
    });
    toast(context, '$_demoName 레시피를 채웠어요');
  }

  /// 저장할 POS 별칭: 새 메뉴는 빈 값(→ 메뉴명), 이름 그대로면 기존 별칭, 이름을 바꾸면 옛 이름만 새 이름으로
  String _aliasFor(String name) {
    name = name.trim();
    if (_isNew) return '';
    if (name == _origName.trim()) return _origAlias;
    String key(String v) => v.replaceAll(RegExp(r'\s+'), '');
    final kept = splitAliases(_origAlias).where((a) => key(a) != key(_origName));
    return [name, ...kept].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // 배달 포장 용기로 정한 품목은 재료 목록에서 뺌
    final options = [for (final x in s.items.where((x) => x.id != s.deliveryPackItemId)) (x.id, x.name)];
    // 숨은 명령: 제목 오른쪽 보이지 않는 네모를 두 번 누르면 토마토 샐러드로 채움 (화면에는 표시 없음, 시연용)
    // 높이는 제목 글자보다 낮게 (제목 줄 높이가 안 바뀌게)
    final hidden = HiddenTap(key: const ValueKey('hidden-menu-demo'), onFire: _fillDemoMenu, width: 44, height: 28);
    return SubPage(backLabel: '메뉴 목록', title: _isNew ? '메뉴 추가' : '메뉴 수정', titleTrailing: hidden, children: [
      AppCard(
        child: Column(children: [
          LabeledField(label: '메뉴명', controller: _name),
          // 판매가는 안 넣어도 됨. 넣으면 원가 화면에서 마진율까지 보여 줌
          LabeledField(label: '판매가 (원, 선택)', controller: _price, number: true, hint: '넣으면 마진율을 보여 줘요 · 예: 13000'),
        ]),
      ),
      const SectionTitle('재료 (메뉴 1개 기준)'),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, r) in _rows.indexed) _rowEditor(i, r, options),
          if (options.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: SubText('등록된 품목이 없어요. [+ 목록에 없는 재료]로 바로 넣을 수 있어요.'),
            ),
          Row(children: [
            Expanded(
              child: AppButton(
                label: '재료 추가',
                secondary: true,
                full: true,
                dense: true,
                onPressed: options.isEmpty ? null : () => setState(
                    () => _rows.add(RecipeRow(
                        id: 'r${DateTime.now().millisecondsSinceEpoch}',
                        itemId: options.first.$1,
                        qty: 1,
                        unit: _unitOf(options.first.$1)))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: _addNewIngredient,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  foregroundColor: AppColors.blue,
                  side: const BorderSide(color: AppColors.blue),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                ),
                child: const Text('+ 목록에 없는 재료', overflow: TextOverflow.ellipsis),
              ),
            ),
          ]),
        ]),
      ),
      // 배달 포장 용기: 매장 전체 설정(모든 메뉴 공통). 바꾸면 바로 저장됨
      const SectionTitle('배달 포장 용기 (모든 메뉴 공통)'),
      const _DeliveryPackCard(),
      const SizedBox(height: 14),
      ButtonStack(children: [
        AppButton(
          label: '저장',
          full: true,
          onPressed: () {
            FocusScope.of(context).unfocus();
            final priceText = _price.text.replaceAll(RegExp(r'[,\s원]'), '');
            final price = priceText.isEmpty ? null : double.tryParse(priceText)?.round();
            if (priceText.isNotEmpty && (price == null || price <= 0)) {
              toast(context, '판매가는 숫자로 입력하세요. (예: 13000)');
              return;
            }
            final err = s.saveMenu(widget.menuId, _name.text, _aliasFor(_name.text), _rows, price);
            if (err != null) {
              toast(context, err);
              return;
            }
            // 새로 만들었다가 레시피에서 뺀 재료는 지움
            s.discardMenuIngredients(_newIds.where((id) => !_rows.any((r) => r.itemId == id)));
            _saved = true;
            toast(context, '저장되었습니다.');
            Navigator.pop(context);
          },
        ),
        if (!_isNew)
          AppButton(
            label: '메뉴 삭제',
            secondary: true,
            full: true,
            onPressed: () async {
              final ok = await confirmDialog(context, '${_name.text} 메뉴를 삭제할까요?');
              if (!ok || !context.mounted) return;
              s.deleteMenu(widget.menuId!);
              toast(context, '삭제되었습니다.');
              Navigator.pop(context);
            },
          ),
      ]),
    ]);
  }

  Widget _rowEditor(int i, RecipeRow r, List<(String, String)> options) => Container(
        key: ValueKey('${r.id}-$_version'),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE8EDF5)), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              flex: 16,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (_newIds.contains(r.itemId))
                  const Row(children: [FieldLabel('재료'), SizedBox(width: 5), AppBadge('새로 등록', type: BadgeType.yellow)])
                else
                  const FieldLabel('재료'),
                // 재료를 고르면 단위를 그 재료의 기본단위로 자동 변경 (예: 바질 → g)
                SmallDropdown(
                  value: r.itemId,
                  options: options,
                  onChanged: (v) => setState(() {
                    r.itemId = v;
                    r.unit = _unitOf(v);
                  }),
                ),
              ]),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 9,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const FieldLabel('수량'),
                TextFormField(
                  initialValue: fmt(r.qty).replaceAll(',', ''),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 13),
                  // 옆 고르기 칸과 높이를 맞춤
                  decoration: fieldDecoration().copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 15)),
                  onChanged: (v) => r.qty = double.tryParse(v.trim()) ?? double.nan,
                ),
              ]),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 9,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const FieldLabel('단위'),
                SmallDropdown(
                  key: ValueKey('unit-${r.id}-${r.unit}'), // 재료가 바뀌어 단위가 바뀌면 칸을 새로 그림
                  value: r.unit,
                  options: [for (final u in units) (u, u)],
                  onChanged: (v) => r.unit = v,
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => setState(() {
              _rows.removeAt(i);
              _version++;
            }),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 35),
              side: const BorderSide(color: Color(0xFFDCE5F1)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('이 재료 삭제', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF495C75))),
          ),
        ]),
      );
}

/// [+ 목록에 없는 재료] 창: 이름 + 단위(개·g·ml)만. 재고 0으로 시작, 거래처·안전재고는 나중에 재고 탭에서
class _NewIngredientDialog extends StatefulWidget {
  const _NewIngredientDialog({required this.state});
  final AppState state;

  @override
  State<_NewIngredientDialog> createState() => _NewIngredientDialogState();
}

class _NewIngredientDialogState extends State<_NewIngredientDialog> {
  final _name = TextEditingController();
  String _unit = '개';
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final res = widget.state.addIngredientFromMenu(_name.text, _unit);
    if (res.error != null) {
      setState(() => _error = res.error);
      return;
    }
    Navigator.pop(context, (id: res.id!, existed: res.existed));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('새 재료 등록', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FieldLabel('이름'),
          TextField(
            controller: _name,
            autofocus: true,
            decoration: fieldDecoration(hint: '예: 공깃밥').copyWith(errorText: _error),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          const FieldLabel('단위'),
          Wrap(spacing: 7, children: [
            for (final u in AppState.ingredientUnits) AppPill(u, active: _unit == u, onTap: () => setState(() => _unit = u)),
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFF5F8FC), borderRadius: BorderRadius.circular(9)),
            child: const Text('재고 0으로 시작해요. 입고하면 채워지고, 거래처·안전재고는 재고 탭에서 나중에 넣어도 돼요.',
                style: TextStyle(fontSize: 11.5, height: 1.45, color: AppColors.muted)),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(onPressed: _submit, child: const Text('등록')),
        ],
      );
}
