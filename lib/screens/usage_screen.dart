import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'settings_screen.dart' show SubPage;
import 'stock_screen.dart' show timeText;

/// 추가 소모·폐기 입력 (POS 주문 차감 외에 "조리 실수 1개 → 5개" 같은 경우)
/// 레시피 차감으로 잡히지 않은 사용량을 품목별로 직접 빼고, 사유와 함께 재고 이력에 남긴다.
class UsageScreen extends StatefulWidget {
  const UsageScreen({super.key, this.backLabel = '홈', this.itemId, this.waste = false});
  final String backLabel;

  /// true면 '폐기'를 고른 채로 엶 (홈 품목 탭 [폐기 등록], 12/12)
  final bool waste;

  /// 품목 상세에서 열면 그 품목을 미리 선택
  final String? itemId;

  @override
  State<UsageScreen> createState() => _UsageScreenState();
}

class _UsageScreenState extends State<UsageScreen> {
  final _qty = TextEditingController();
  final _memo = TextEditingController();
  String _kind = 'extra'; // extra = 추가 소모, waste = 폐기
  String _itemId = '';
  String _reason = '';

  @override
  void initState() {
    super.initState();
    if (widget.waste) _kind = 'waste';
    final items = context.read<AppState>().items;
    if (widget.itemId != null && items.any((x) => x.id == widget.itemId)) {
      _itemId = widget.itemId!;
    } else if (items.isNotEmpty) {
      _itemId = items.first.id;
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    _memo.dispose();
    super.dispose();
  }

  void _save(AppState s) {
    FocusScope.of(context).unfocus();
    final err = s.recordUsage(itemId: _itemId, kind: _kind, qtyText: _qty.text, reason: _reason, memo: _memo.text);
    if (err != null) {
      toast(context, err);
      return;
    }
    final item = s.itemById(_itemId);
    toast(context, '${item?.name ?? ''} ${_kind == 'waste' ? '폐기' : '추가 소모'}를 기록했어요. (남은 재고 ${fmt(item?.qty ?? 0)}${item?.unit ?? ''})');
    _qty.clear();
    _memo.clear();
    setState(() => _reason = '');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final item = s.itemById(_itemId);
    final reasons = AppState.usageReasons[_kind]!;
    final today = s.todayUsage;

    return SubPage(backLabel: widget.backLabel, title: '추가 소모 · 폐기', children: [
      const SizedBox(height: 14),
      if (s.items.isEmpty)
        const NoticeBox('등록된 품목이 없어요.', type: NoticeType.warn)
      else
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SmallTitle('구분'),
            Row(children: [
              Expanded(child: _KindButton(label: '추가 소모', sub: '조리 실수·재조리', selected: _kind == 'extra', onTap: () => setState(() {
                    _kind = 'extra';
                    _reason = '';
                  }))),
              const SizedBox(width: 8),
              Expanded(child: _KindButton(label: '폐기', sub: '유통기한·변질·파손', selected: _kind == 'waste', onTap: () => setState(() {
                    _kind = 'waste';
                    _reason = '';
                  }))),
            ]),
            const SizedBox(height: 14),
            LabeledDropdown(
              label: '품목',
              value: _itemId,
              options: [for (final x in s.items) (x.id, '${x.name} (재고 ${fmt(x.qty)}${x.unit})')],
              onChanged: (v) => setState(() => _itemId = v),
            ),
            LabeledField(label: '수량 (${item?.unit ?? ''})', controller: _qty, number: true, hint: '예: 5'),
            const SmallTitle('사유'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final r in reasons) AppPill(r, active: _reason == r, onTap: () => setState(() => _reason = r)),
            ]),
            const SizedBox(height: 12),
            LabeledField(label: '메모 (선택)', controller: _memo, hint: '예: 샐러드 2접시 다시 만듦'),
            AppButton(label: _kind == 'waste' ? '폐기 기록하기' : '추가 소모 기록하기', full: true, onPressed: () => _save(s)),
          ]),
        ),
      const SectionTitle('오늘 기록'),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: today.isEmpty
            ? const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: SubText('오늘 입력한 추가 소모·폐기가 없어요.'))
            : Column(children: [
                for (final (i, h) in today.indexed)
                  TxRow(
                    left: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.itemById(h.itemId)?.name ?? h.itemId, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${timeText(h.time)} · ${h.reason}', style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                    ]),
                    right: DeltaText('${fmt(h.delta)}${s.itemById(h.itemId)?.unit ?? ''}', plus: false),
                    showDivider: i < today.length - 1,
                  ),
              ]),
      ),
    ]);
  }
}

class _KindButton extends StatelessWidget {
  const _KindButton({required this.label, required this.sub, required this.selected, required this.onTap});
  final String label, sub;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? const Color(0xFFEAF0FF) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? AppColors.blue : AppColors.border, width: selected ? 1.6 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            child: Column(children: [
              Text(label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: selected ? AppColors.blue : AppColors.ink)),
              const SizedBox(height: 2),
              Text(sub, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
            ]),
          ),
        ),
      );
}
