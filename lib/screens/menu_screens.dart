import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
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

/// 메뉴 추가·수정 (menuId가 없으면 새 메뉴)
class MenuEditScreen extends StatefulWidget {
  const MenuEditScreen({super.key, this.menuId});
  final String? menuId;

  @override
  State<MenuEditScreen> createState() => _MenuEditScreenState();
}

class _MenuEditScreenState extends State<MenuEditScreen> {
  final _name = TextEditingController();
  final _pos = TextEditingController();
  final _price = TextEditingController(); // 판매가 (선택)
  List<RecipeRow> _rows = [];
  int _version = 0; // 줄을 지우면 입력칸을 새로 그리기 위한 번호

  bool get _isNew => widget.menuId == null;

  /// 재료(품목)의 기본단위. 단위 목록에 없으면 개
  String _unitOf(String itemId) {
    final u = context.read<AppState>().itemById(itemId)?.unit;
    return u != null && units.contains(u) ? u : '개';
  }

  @override
  void initState() {
    super.initState();
    final m = widget.menuId == null ? null : context.read<AppState>().menuById(widget.menuId!);
    if (m != null) {
      final c = m.copy(); // 저장 전까지 원본을 바꾸지 않도록 복사본으로 편집
      _name.text = c.name;
      _pos.text = c.posAlias;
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
    _pos.dispose();
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // 배달 포장 용기로 정한 품목은 재료 목록에서 뺌
    final options = [for (final x in s.items.where((x) => x.id != s.deliveryPackItemId)) (x.id, x.name)];
    return SubPage(backLabel: '메뉴 목록', title: _isNew ? '메뉴 추가' : '메뉴 수정', children: [
      AppCard(
        child: Column(children: [
          LabeledField(label: '메뉴명', controller: _name),
          LabeledField(label: 'POS 상품명 (여러 개면 쉼표로 구분)', controller: _pos, hint: '예: 토마토샐러드, 토마토 샐러드(L) · 비우면 메뉴명'),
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
              child: SubText('등록된 품목이 없어요.'),
            ),
          AppButton(
            label: '재료 추가',
            secondary: true,
            full: true,
            onPressed: options.isEmpty ? null : () => setState(
                () => _rows.add(RecipeRow(
                    id: 'r${DateTime.now().millisecondsSinceEpoch}',
                    itemId: options.first.$1,
                    qty: 1,
                    unit: _unitOf(options.first.$1)))),
          ),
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
            final err = s.saveMenu(widget.menuId, _name.text, _pos.text, _rows, price);
            if (err != null) {
              toast(context, err);
              return;
            }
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

/// POS 상품명 연결: 메뉴마다 토스 POS 상품명 입력
class AliasScreen extends StatefulWidget {
  const AliasScreen({super.key});

  @override
  State<AliasScreen> createState() => _AliasScreenState();
}

class _AliasScreenState extends State<AliasScreen> {
  final Map<String, TextEditingController> _ctrls = {};

  TextEditingController _ctrlFor(SaleMenu m) => _ctrls.putIfAbsent(m.id, () => TextEditingController(text: m.posAlias));

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return SubPage(backLabel: '돌아가기', title: 'POS 상품명 연결', children: [
      AppCard(
        child: s.menus.isEmpty
            ? const SubText('메뉴 없음')
            : Column(children: [
                for (final m in s.menus) LabeledField(label: m.name, controller: _ctrlFor(m), hint: '여러 개면 쉼표로 구분'),
                const SizedBox(height: 2),
                AppButton(
                  label: '저장',
                  full: true,
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    final err = s.saveAliases({for (final m in s.menus) m.id: _ctrlFor(m).text});
                    toast(context, err ?? '저장되었습니다.');
                  },
                ),
              ]),
      ),
    ]);
  }
}
