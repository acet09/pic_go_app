import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/barcode.dart' show isValidBarcode;
import '../models/business.dart' show storages;
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/barcode_image.dart';
import 'barcode_scan_screen.dart';
import 'settings_screen.dart' show SubPage;

/// 품목을 저장하기 전에 적어 둔 바코드
class _PendingBarcode {
  _PendingBarcode(this.code, this.packText, this.supplierId);
  final String code;
  final String packText; // 1회 스캔 수량
  final String supplierId;
}

/// 품목 추가 (ERD 품목: 품목명, 기본단위, 안전재고 … / 현재 재고는 시작 수량)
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
  final List<_PendingBarcode> _barcodes = [];
  String _category = '농산물';
  late String _unit = _units.contains(widget.initialUnit) ? widget.initialUnit : '개';
  String _storage = '냉장';

  @override
  void dispose() {
    for (final c in [_name, _desc, _safe, _qty, _weight]) {
      c.dispose();
    }
    super.dispose();
  }

  /// 바코드 한 개를 목록에 넣기 전에 확인. 문제가 있으면 이유 문구
  String? _checkBarcode(AppState s, String code, String packText, {bool forSave = false}) {
    if (!isValidBarcode(code)) return '바코드 번호를 확인하세요. (숫자·영문 4~32자)';
    final dup = s.barcodeFor(code);
    if (dup != null) return '이미 ‘${s.itemById(dup.itemId)?.name ?? '다른 품목'}’에 등록된 바코드예요.';
    if (!forSave && _barcodes.any((b) => b.code == code)) return '이미 목록에 있는 바코드예요.';
    final pack = double.tryParse(packText.trim().replaceAll(',', ''));
    if (pack == null || pack <= 0) return '1회 스캔 수량은 0보다 커야 해요.';
    if (forSave && _unit == '개' && pack != pack.roundToDouble()) return '바코드 $code: 개 단위 품목은 1회 스캔 수량을 정수로 입력하세요.';
    return null;
  }

  /// [scan]: 카메라로 스캔, [fromImage]: 사진 파일에서 읽기, 둘 다 아니면 직접 입력
  Future<void> _addBarcode({required bool scan, bool fromImage = false}) async {
    String? code;
    if (fromImage) {
      code = await pickBarcodeFromImage(context);
      if (code == null || !mounted) return;
    } else if (scan) {
      code = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const BarcodeScanScreen(title: '바코드 스캔')),
      );
      if (code == null || !mounted) return;
    }
    final result = await showDialog<_PendingBarcode>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PendingBarcodeDialog(code: code, unit: _unit, check: _checkBarcode),
    );
    if (result == null || !mounted) return;
    setState(() => _barcodes.add(result));
  }

  void _save() {
    FocusScope.of(context).unfocus();
    final s = context.read<AppState>();
    for (final b in _barcodes) {
      final err = _checkBarcode(s, b.code, b.packText, forSave: true);
      if (err != null) {
        toast(context, err);
        return;
      }
    }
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
        );
    if (err != null) {
      toast(context, err);
      return;
    }
    // 방금 추가한 품목(목록 맨 끝)에 바코드 연결
    final itemId = s.items.last.id;
    for (final b in _barcodes) {
      s.addBarcode(itemId: itemId, code: b.code, packText: b.packText, supplierId: b.supplierId);
    }
    toast(context, _barcodes.isEmpty ? '품목을 추가했어요.' : '품목과 바코드 ${_barcodes.length}개를 추가했어요.');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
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
          Row(children: [
            Expanded(child: LabeledField(label: '현재 재고 ($_unit)', controller: _qty, hint: '0', number: true)),
            const SizedBox(width: 11),
            Expanded(child: LabeledField(label: '안전재고 ($_unit)', controller: _safe, hint: '0', number: true)),
          ]),
          if (_unit == '개') LabeledField(label: '개당 평균 무게 (g, 선택)', controller: _weight, hint: '예: 200', number: true),
        ]),
      ),
      SectionTitle('바코드 (선택)', trailing: AppBadge('${_barcodes.length}개', type: BadgeType.blue)),
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_barcodes.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: SubText('등록된 바코드가 없어요.'),
            )
          else
            for (final (i, b) in _barcodes.indexed)
              ListRow(
                title: b.code,
                subtitle: [
                  '1회 스캔 = ${b.packText}$_unit',
                  if (b.supplierId.isNotEmpty) context.read<AppState>().supplierName(b.supplierId),
                ].join(' · '),
                showDivider: i < _barcodes.length - 1,
                trailing: IconButton(
                  tooltip: '목록에서 빼기',
                  icon: const Icon(Icons.close, size: 18, color: AppColors.muted),
                  onPressed: () => setState(() => _barcodes.removeAt(i)),
                ),
              ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: AppButton(
                label: '스캔해서 추가',
                full: true,
                icon: const Icon(Icons.qr_code_scanner, size: 16),
                onPressed: () => _addBarcode(scan: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: AppButton(label: '직접 입력', secondary: true, full: true, onPressed: () => _addBarcode(scan: false))),
          ]),
          const SizedBox(height: 8),
          AppButton(
            label: '사진으로 추가 (바코드 사진 불러오기)',
            secondary: true,
            full: true,
            icon: const Icon(Icons.image_outlined, size: 16),
            onPressed: () => _addBarcode(scan: false, fromImage: true),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      AppButton(label: '품목 추가', full: true, onPressed: _save),
    ]);
  }
}

/// 바코드 정보 입력 창 (품목 저장 전이라 목록에만 담아 둠)
class _PendingBarcodeDialog extends StatefulWidget {
  const _PendingBarcodeDialog({required this.code, required this.unit, required this.check});
  final String? code; // 스캔한 번호. null이면 직접 입력
  final String unit;
  final String? Function(AppState s, String code, String packText, {bool forSave}) check;

  @override
  State<_PendingBarcodeDialog> createState() => _PendingBarcodeDialogState();
}

class _PendingBarcodeDialogState extends State<_PendingBarcodeDialog> {
  late final _code = TextEditingController(text: widget.code ?? '');
  final _pack = TextEditingController(text: '1');
  String _supplierId = '';
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _pack.dispose();
    super.dispose();
  }

  void _ok(AppState s) {
    final code = _code.text.trim();
    final err = widget.check(s, code, _pack.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, _PendingBarcode(code, _pack.text.trim(), _supplierId));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return AlertDialog(
      title: const Text('바코드 추가', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.code != null) ...[
            const FieldLabel('바코드 번호'),
            Text(widget.code!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.ink)),
            const SizedBox(height: 14),
          ] else
            LabeledField(label: '바코드 번호', controller: _code, number: true, hint: '예: 2001130000012'),
          LabeledField(label: '1회 스캔 수량 (${widget.unit})', controller: _pack, number: true, hint: '예: 15kg 망 → 15000'),
          LabeledDropdown(
            label: '거래처 (선택)',
            value: _supplierId,
            options: [('', '구분 없음'), for (final x in s.suppliers) (x.id, x.name)],
            onChanged: (v) => setState(() => _supplierId = v),
          ),
          if (_error != null) Text(_error!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.red)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: () => _ok(s), child: const Text('추가')),
      ],
    );
  }
}
