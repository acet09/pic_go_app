import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/item.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'common.dart';
import 'form_parts.dart';

/// 12/13: 긴급 발주 문자에 거래처 답장을 받으면 [확인됨] + 입고일 고르기 → '오늘 입고'·'입고 예정'으로 보임
Future<void> showDeliveryConfirmSheet(BuildContext context, ExpectedDelivery e) async {
  final date = await showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => _ConfirmSheet(delivery: e),
  );
  if (date == null || !context.mounted) return;
  context.read<AppState>().confirmDelivery(e, date);
  final today = DateUtils.dateOnly(DateTime.now());
  toast(context, '${e.supplier} 발주를 확인했어요. ${date == today ? '오늘 입고' : '${date.month}/${date.day} 입고 예정'}으로 보여요.');
}

/// 발주 종류 뱃지: "긴급" 빨강 · "정기 · 월 채소" 회색 (예전 저장분은 안 보임)
class DeliveryKindBadge extends StatelessWidget {
  const DeliveryKindBadge(this.delivery, {super.key});
  final ExpectedDelivery delivery;

  @override
  Widget build(BuildContext context) {
    final t = AppState.deliveryKindText(delivery);
    if (t.isEmpty) return const SizedBox.shrink();
    return AppBadge(t, type: delivery.kind == '긴급' ? BadgeType.red : BadgeType.gray);
  }
}

class _ConfirmSheet extends StatefulWidget {
  const _ConfirmSheet({required this.delivery});
  final ExpectedDelivery delivery;

  @override
  State<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends State<_ConfirmSheet> {
  final _today = DateUtils.dateOnly(DateTime.now());
  late DateTime _date = _today;

  DateTime get _tomorrow => _today.add(const Duration(days: 1));

  Widget _chip(String label, bool selected, VoidCallback onTap) => ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
        selectedColor: AppColors.blueLight,
        backgroundColor: Colors.white,
        side: BorderSide(color: selected ? AppColors.blue : AppColors.border, width: selected ? 1.5 : 1),
        labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: selected ? AppColors.blueDark : AppColors.ink),
      );

  Future<void> _pick() async {
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: _today, lastDate: _today.add(const Duration(days: 60)));
    if (d != null && mounted) setState(() => _date = DateUtils.dateOnly(d));
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.delivery;
    final s = context.read<AppState>();
    final linesText = s.deliveryLinesText(e);
    final other = _date != _today && _date != _tomorrow;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              if (AppState.deliveryKindText(e).isNotEmpty) ...[DeliveryKindBadge(e), const SizedBox(width: 6)],
              Expanded(
                child: Text('${e.supplier} 발주 확인', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ),
            ]),
            const SizedBox(height: 4),
            Text(linesText.isEmpty ? e.summary : linesText, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
            if (e.sentAt.isNotEmpty) Text('${e.sentAt} 문자 보냄', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 16),
            const Text('거래처가 말한 입고일', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.ink)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _chip('오늘 ${_today.month}/${_today.day}', _date == _today, () => setState(() => _date = _today)),
              _chip('내일 ${_tomorrow.month}/${_tomorrow.day}', _date == _tomorrow, () => setState(() => _date = _tomorrow)),
              _chip(other ? '${_date.month}/${_date.day}' : '날짜 고르기', other, _pick),
            ]),
            const SizedBox(height: 18),
            AppButton(label: '확인됨 · ${_date.month}/${_date.day} 입고', full: true, onPressed: () => Navigator.pop(context, _date)),
            const SizedBox(height: 4),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('아직 답 없음', style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
