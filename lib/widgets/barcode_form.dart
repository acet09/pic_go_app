import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'form_parts.dart';

/// 바코드를 어느 품목으로 바꿀지 고르는 아래 창. 명세표 품목(아직 안 찍힌 것 먼저)을 위에, 나머지 품목을 아래에.
/// 고른 품목ID (닫으면 null). [keepLabel]이 있으면 '지금 품목이 맞아요' 버튼을 보여 주고, 누르면 ''
Future<String?> pickItemForBarcode(BuildContext context, String code, {String? message, String? keepLabel}) {
  final s = context.read<AppState>();
  final current = s.barcodeFor(code)?.itemId;
  final unscanned = {for (final l in s.unscannedLines) l.itemId!};
  final invoiceIds = <String>{
    for (final l in s.receipt.activeLines)
      if (l.itemId != null && l.itemId != current && s.itemById(l.itemId!) != null) l.itemId!,
  }.toList()
    ..sort((a, b) => (unscanned.contains(a) ? 0 : 1).compareTo(unscanned.contains(b) ? 0 : 1));
  final others = [for (final x in s.items) if (x.id != current && !invoiceIds.contains(x.id)) x.id];
  Widget tile(BuildContext ctx, String id, {String? tag}) {
    final it = s.itemById(id)!;
    return ListTile(
      dense: true,
      title: Text(it.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
      trailing: tag == null
          ? null
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: const Color(0xFFFFF4DB), borderRadius: BorderRadius.circular(8)),
              child: Text(tag, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF8A5A00))),
            ),
      onTap: () => Navigator.pop(ctx, id),
    );
  }

  final tail = code.length > 4 ? code.substring(code.length - 4) : code;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          Text('바코드 …$tail 은(는) 어떤 상품인가요?', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(message ?? '지금은 ‘${s.itemById(current ?? '')?.name ?? '-'}’(으)로 등록돼 있어요. 고르면 바코드가 그 품목으로 바뀌고, 이번 입고에서 센 수량도 옮겨져요.',
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
          if (keepLabel != null) ...[
            const SizedBox(height: 10),
            OutlinedButton(onPressed: () => Navigator.pop(ctx, ''), child: Text(keepLabel)),
          ],
          if (invoiceIds.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('이번 명세표 품목', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.muted)),
            for (final id in invoiceIds) tile(ctx, id, tag: unscanned.contains(id) ? '아직 안 찍힘' : null),
          ],
          if (others.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('다른 품목', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.muted)),
            for (final id in others) tile(ctx, id),
          ],
        ]),
      ),
    ),
  );
}

/// 바코드 등록 창.
/// - [itemId]가 있으면 그 품목에 등록 (품목 상세에서)
/// - 없으면 품목을 고르게 함 (입고 스캔 중 처음 보는 바코드)
/// - [code]가 있으면 스캔한 번호로 고정, 없으면 직접 입력
/// 저장하면 true
Future<bool> showBarcodeForm(BuildContext context, {String? itemId, String? code}) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _BarcodeFormDialog(itemId: itemId, code: code),
  );
  return saved ?? false;
}

class _BarcodeFormDialog extends StatefulWidget {
  const _BarcodeFormDialog({this.itemId, this.code});
  final String? itemId;
  final String? code;

  @override
  State<_BarcodeFormDialog> createState() => _BarcodeFormDialogState();
}

class _BarcodeFormDialogState extends State<_BarcodeFormDialog> {
  late final _code = TextEditingController(text: widget.code ?? '');
  final _pack = TextEditingController(text: '1');
  String? _itemId;
  String _supplierId = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _itemId = widget.itemId;
  }

  @override
  void dispose() {
    _code.dispose();
    _pack.dispose();
    super.dispose();
  }

  void _save(AppState s) {
    final id = _itemId;
    if (id == null) {
      setState(() => _error = '품목을 골라 주세요.');
      return;
    }
    final err = s.addBarcode(itemId: id, code: _code.text, packText: _pack.text, supplierId: _supplierId);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final item = _itemId == null ? null : s.itemById(_itemId!);
    final fixedCode = widget.code != null;
    return AlertDialog(
      title: Text(widget.itemId == null ? '처음 보는 바코드예요' : '바코드 등록', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (fixedCode) ...[
              const FieldLabel('바코드 번호'),
              Text(widget.code!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.ink)),
              const SizedBox(height: 14),
            ] else
              LabeledField(label: '바코드 번호', controller: _code, number: true, hint: '예: 2001130000012'),
            if (widget.itemId == null)
              LabeledDropdown(
                label: '어떤 품목인가요?',
                value: _itemId ?? '',
                options: [('', '품목 고르기'), for (final x in s.items) (x.id, x.name)],
                onChanged: (v) => setState(() {
                  _itemId = v.isEmpty ? null : v;
                  _error = null;
                }),
              ),
            LabeledField(
              label: '1회 스캔 수량${item == null ? '' : ' (${item.unit})'}',
              controller: _pack,
              number: true,
              hint: '예: 15kg 망 → 15000',
            ),
            LabeledDropdown(
              label: '거래처 (선택)',
              value: _supplierId,
              options: [('', '구분 없음'), for (final x in s.suppliers) (x.id, x.name)],
              onChanged: (v) => setState(() => _supplierId = v),
            ),
            if (_error != null) Text(_error!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.red)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.itemId == null ? '건너뛰기' : '취소')),
        FilledButton(onPressed: () => _save(s), child: const Text('등록')),
      ],
    );
  }
}
