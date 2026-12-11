import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/item.dart';
import '../services/invoice_ocr.dart';
import '../services/llm_service.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/image_pick.dart';
import 'camera_capture_screen.dart';
import 'settings_screen.dart' show SubPage, SupplierEditScreen;

/// 초기 가게정보 등록의 [촬영으로 등록]: 명세서 한 장으로 ① 거래처 ② 재고 품목을 채운다.

/// PC에서 띄운 안드로이드 에뮬레이터인지 (PC 에뮬레이터는 x86, 실제 휴대폰은 ARM)
bool get isPcEmulator => Platform.isAndroid && (Abi.current() == Abi.androidX64 || Abi.current() == Abi.androidIA32);

/// 명세서 사진 받기: 실제 휴대폰은 카메라 촬영, PC 에뮬레이터(와 PC 앱)는 파일 고르기. 취소하면 null
Future<String?> getInvoicePhoto(BuildContext context, String title) async {
  final useFile = isPcEmulator || !(Platform.isAndroid || Platform.isIOS);
  if (useFile) {
    try {
      return await pickImageFile();
    } catch (e) {
      if (context.mounted) toast(context, '파일을 열지 못했어요. ($e)');
      return null;
    }
  }
  return Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => CameraCaptureScreen(title: title)));
}

/// 사진의 글자를 읽는 동안 '읽는 중' 창을 띄움. 못 읽으면 null
Future<InvoiceOcrResult?> _readInvoiceWithProgress(BuildContext context, String path) async {
  final names = [for (final x in context.read<AppState>().items) x.name];
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: Colors.white,
        content: Row(children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 16),
          Expanded(child: Text('명세서 글자를 읽는 중…', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
        ]),
      ),
    ),
  );
  try {
    var r = await readInvoice(path, names);
    // 손글씨·흐린 명세표: 품목 줄을 못 찾으면 읽은 글자를 AI(Gemini)가 품목 줄로 정리 (입고 화면과 같은 방식)
    if (r.items.isEmpty && r.lineCount > 0 && LlmService.instance.isReady) {
      final text = await LlmService.instance.structureInvoice(r.rawText);
      final aiItems = text == null ? <OcrItem>[] : parseAiInvoiceLines(text);
      if (aiItems.isNotEmpty) r = r.withItems(aiItems);
    }
    return r.lineCount == 0 ? null : r;
  } catch (e) {
    debugPrint('초기 등록 명세서 읽기 오류: $e');
    return null;
  } finally {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }
}

/// ① 거래처 [촬영으로 등록]: 명세서의 공급자 상호·사업자번호를 '새 거래처 등록' 화면에 미리 채움.
/// 거래처를 저장하면 같은 명세서의 품목 줄로 ② '명세서로 품목 등록'까지 이어서 한 번에 처리 (다시 찍지 않음)
Future<void> registerSupplierByPhoto(BuildContext context) async {
  final path = await getInvoicePhoto(context, '거래처 명세서 촬영');
  if (path == null || !context.mounted) return;
  final r = await _readInvoiceWithProgress(context, path);
  if (!context.mounted) return;
  if (r == null) {
    toast(context, '명세서 글자를 읽지 못했어요. 다시 찍거나 [직접 등록하기]를 눌러 주세요.');
    return;
  }
  final s = context.read<AppState>();
  final name = AppState.cleanSupplierName(r.supplier ?? '');
  final bizDigits = (r.supplierBiz ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  final hasNewItems = newItemRows(s, r).isNotEmpty;
  final known = s.matchSupplier(bizDigits, name);
  if (known != null) {
    // 이미 있는 거래처: 품목이 있으면 바로 품목 등록으로
    if (!hasNewItems) {
      toast(context, '‘${known.name}’은(는) 이미 등록된 거래처예요.');
      return;
    }
    toast(context, '‘${known.name}’은(는) 이미 등록된 거래처예요. 명세서 품목을 이어서 등록해요.');
    await _continueWithItems(context, r, known.id);
    return;
  }
  final notice = name.isEmpty
      ? '명세서에서 거래처 이름을 찾지 못했어요. 직접 입력해 주세요.'
      : hasNewItems
          ? '명세서에서 읽었어요. 전화번호와 사업 분류를 넣어 주세요. 등록하면 명세서 품목도 이어서 등록해요.'
          : '명세서에서 읽었어요. 전화번호와 사업 분류를 넣어 주세요.';
  final before = {for (final x in s.suppliers) x.id};
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => SupplierEditScreen(
        initialName: name,
        initialBiz: bizDigits.length == 10 ? bizDigits : '',
        backLabel: '홈',
        notice: notice,
      ),
    ),
  );
  if (!context.mounted) return;
  // [등록하기]로 거래처를 저장했을 때만 (뒤로 나가면 여기서 끝)
  final added = s.suppliers.where((x) => !before.contains(x.id)).lastOrNull;
  if (added == null || !hasNewItems) return;
  await _continueWithItems(context, r, added.id);
}

/// 명세서 품목 중 아직 등록 안 된 줄
List<OcrItem> newItemRows(AppState s, InvoiceOcrResult r) =>
    [for (final o in r.items) if (AppState.invoiceItemName(o).isNotEmpty && s.registeredItemFor(o) == null) o];

/// 같은 명세서로 ② 품목 등록 화면 열기 (거래처를 미리 골라 둠)
Future<void> _continueWithItems(BuildContext context, InvoiceOcrResult r, String supplierId) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceItemsRegisterScreen(result: r, supplierId: supplierId)));

/// ② 재고 품목 [촬영으로 등록]: 명세서의 품목 줄을 읽어 고른 것만 한 번에 등록
Future<void> registerItemsByPhoto(BuildContext context) async {
  final path = await getInvoicePhoto(context, '품목 명세서 촬영');
  if (path == null || !context.mounted) return;
  final r = await _readInvoiceWithProgress(context, path);
  if (!context.mounted) return;
  if (r == null || r.items.isEmpty) {
    toast(context, '명세서에서 품목 줄을 찾지 못했어요. 다시 찍거나 [직접 등록하기]를 눌러 주세요.');
    return;
  }
  await Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceItemsRegisterScreen(result: r)));
}

/// 명세서로 품목 등록: 읽은 품목 줄 목록(체크) + 거래처 고르기 → [선택한 N개 등록]
class InvoiceItemsRegisterScreen extends StatefulWidget {
  const InvoiceItemsRegisterScreen({super.key, required this.result, this.supplierId});
  final InvoiceOcrResult result;

  /// 미리 고를 거래처 (① 거래처 촬영 등록에서 이어서 올 때). 없으면 명세서 상호로 찾음
  final String? supplierId;

  @override
  State<InvoiceItemsRegisterScreen> createState() => _InvoiceItemsRegisterScreenState();
}

class _InvoiceItemsRegisterScreenState extends State<InvoiceItemsRegisterScreen> {
  late final AppState _s = context.read<AppState>();
  late final List<OcrItem> _rows = widget.result.items;
  late String _supplierId =
      widget.supplierId ?? _s.matchSupplier(widget.result.supplierBiz ?? '', widget.result.supplier ?? '')?.id ?? '';

  /// 체크한 줄 번호 (처음에는 아직 없는 품목 모두)
  late final Set<int> _checked = {
    for (final (i, o) in _rows.indexed)
      if (_s.registeredItemFor(o) == null && AppState.invoiceItemName(o).isNotEmpty) i,
  };

  void _register() {
    if (_checked.isEmpty) {
      toast(context, '등록할 품목을 골라 주세요.');
      return;
    }
    final picked = [for (final i in _checked.toList()..sort()) _rows[i]];
    final n = _s.registerInvoiceItems(picked, _supplierId);
    toast(context, n == 0 ? '새로 등록할 품목이 없어요.' : '품목 $n개를 등록했어요. 재고 탭에서 현재 재고를 넣어 주세요.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ocrSupplier = AppState.cleanSupplierName(widget.result.supplier ?? '');
    final supplierKnown = s.matchSupplier(widget.result.supplierBiz ?? '', ocrSupplier) != null;
    return SubPage(backLabel: '홈', title: '명세서로 품목 등록', children: [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LabeledDropdown(
            label: '거래처',
            value: s.suppliers.any((x) => x.id == _supplierId) ? _supplierId : '',
            options: [('', '구분 없음'), for (final x in s.suppliers) (x.id, x.name)],
            onChanged: (v) => setState(() => _supplierId = v),
          ),
          if (ocrSupplier.isNotEmpty && !supplierKnown)
            Text('명세서의 ‘$ocrSupplier’은(는) 아직 등록된 거래처가 아니에요.',
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
        ]),
      ),
      const SizedBox(height: 14),
      Text('읽은 품목 ${_rows.length}개 · 등록할 품목을 고르세요',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.muted)),
      const SizedBox(height: 8),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(children: [
          for (final (i, o) in _rows.indexed)
            _RowTile(
              row: o,
              registered: s.registeredItemFor(o),
              checked: _checked.contains(i),
              last: i == _rows.length - 1,
              onChanged: (v) => setState(() => v ? _checked.add(i) : _checked.remove(i)),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      const Text('현재 재고 0으로 등록돼요. 현재 재고·안전재고는 재고 탭의 품목 설정에서 고쳐 주세요.',
          style: TextStyle(fontSize: 12, color: AppColors.muted)),
      const SizedBox(height: 14),
      AppButton(label: '선택한 ${_checked.length}개 등록', full: true, onPressed: _register),
    ]);
  }
}

/// 품목 줄 한 칸: 체크 + 이름 + 규격·수량·단위. 이미 있는 품목은 '등록됨'
class _RowTile extends StatelessWidget {
  const _RowTile({required this.row, required this.registered, required this.checked, required this.last, required this.onChanged});
  final OcrItem row;
  final Item? registered; // 이미 등록된 품목
  final bool checked;
  final bool last;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final name = AppState.invoiceItemName(row);
    final spec = AppState.invoiceItemSpec(row);
    final base = baseUnitOf(row.unit, spec);
    final disabled = registered != null || name.isEmpty;
    final detail = registered != null
        ? '이미 등록된 품목 (${registered!.name})'
        : [
            if (spec.isNotEmpty) spec,
            if (row.qty != null) '${row.qty}${row.unit}',
            '단위 ${base.unit}',
          ].join(' · ');
    return Container(
      decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: AppColors.divider))),
      child: InkWell(
        onTap: disabled ? null : () => onChanged(!checked),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Checkbox(
              value: disabled ? false : checked,
              onChanged: disabled ? null : (v) => onChanged(v ?? false),
              activeColor: AppColors.blue,
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name.isEmpty ? row.name : name,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: disabled ? AppColors.navInactive : AppColors.ink)),
                const SizedBox(height: 2),
                Text(detail, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
              ]),
            ),
            if (registered != null) ...[
              const AppBadge('등록됨', type: BadgeType.gray),
              const SizedBox(width: 8),
            ],
          ]),
        ),
      ),
    );
  }
}
