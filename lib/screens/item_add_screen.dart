import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart' show storages;
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'settings_screen.dart' show SubPage;

/// 품목 추가 (ERD 품목: 품목명, 기본단위, 안전재고, 거래처 … / 현재 재고는 시작 수량)
/// 12/11: 바코드 칸 삭제. 거래처는 바코드 추가 창 대신 이 화면에서 고른다.
class ItemAddScreen extends StatefulWidget {
  const ItemAddScreen({
    super.key,
    this.backLabel = '재고 관리',
    this.initialName = '',
    this.initialDesc = '',
    this.initialUnit = '개',
    this.initialQty = '',
    this.notice,
  });

  /// 입고 검수에서 "간편 추가"로 열 때 명세표에서 읽은 값으로 미리 채움
  final String backLabel;
  final String initialName;
  final String initialDesc;
  final String initialUnit; // 개, g, ml
  final String initialQty; // 현재 재고 칸 (이번 입고 수량)
  final String? notice; // 화면 위 안내 문구

  @override
  State<ItemAddScreen> createState() => _ItemAddScreenState();
}

class _ItemAddScreenState extends State<ItemAddScreen> {
  static const _categories = ['농산물', '축산물', '수산물', '가공식품', '소모품', '기타'];
  static const _units = ['개', 'g', 'ml'];

  late final _name = TextEditingController(text: widget.initialName);
  late final _desc = TextEditingController(text: widget.initialDesc);
  final _safe = TextEditingController();
  late final _qty = TextEditingController(text: widget.initialQty);
  final _weight = TextEditingController();
  String _category = '농산물';
  late String _unit = _units.contains(widget.initialUnit) ? widget.initialUnit : '개';
  String _storage = '냉장';
  String _supplierId = ''; // '' = 거래처 구분 없음

  @override
  void dispose() {
    for (final c in [_name, _desc, _safe, _qty, _weight]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    FocusScope.of(context).unfocus();
    final s = context.read<AppState>();
    final err = s.addItem(
          name: _name.text,
          icon: '📦',
          category: _category,
          unit: _unit,
          description: _desc.text,
          storage: _storage,
          safeText: _safe.text,
          qtyText: _qty.text,
          weightText: _weight.text,
          supplierId: _supplierId,
        );
    if (err != null) {
      toast(context, err);
      return;
    }
    toast(context, '품목을 추가했어요.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // 고른 거래처가 지워졌으면 '구분 없음'으로
    final supplierId = s.suppliers.any((x) => x.id == _supplierId) ? _supplierId : '';
    return SubPage(backLabel: widget.backLabel, title: '품목 추가', children: [
      if (widget.notice != null) ...[NoticeBox(widget.notice!), const SizedBox(height: 12)],
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LabeledField(label: '품목명', controller: _name, hint: '예: 양상추'),
          LabeledDropdown(
            label: '분류',
            value: _category,
            options: [for (final c in _categories) (c, c)],
            onChanged: (v) => setState(() => _category = v),
          ),
          LabeledField(label: '규격', controller: _desc, hint: '예: 1kg 봉, 낱개'),
          Row(children: [
            Expanded(
              child: LabeledDropdown(
                label: '기본단위',
                value: _unit,
                options: [for (final u in _units) (u, u)],
                onChanged: (v) => setState(() => _unit = v),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: LabeledDropdown(
                label: '보관 구분',
                value: _storage,
                options: [for (final x in storages) (x, x)],
                onChanged: (v) => setState(() => _storage = v),
              ),
            ),
          ]),
          LabeledDropdown(
            label: '거래처 (선택)',
            value: supplierId,
            options: [('', '구분 없음'), for (final x in s.suppliers) (x.id, x.name)],
            onChanged: (v) => setState(() => _supplierId = v),
          ),
          Row(children: [
            Expanded(child: LabeledField(label: '현재 재고 ($_unit)', controller: _qty, hint: '0', number: true)),
            const SizedBox(width: 11),
            Expanded(child: LabeledField(label: '안전재고 ($_unit)', controller: _safe, hint: '0', number: true)),
          ]),
          if (_unit == '개') LabeledField(label: '개당 평균 무게 (g, 선택)', controller: _weight, hint: '예: 200', number: true),
        ]),
      ),
      const SizedBox(height: 14),
      AppButton(label: '품목 추가', full: true, onPressed: _save),
    ]);
  }
}
