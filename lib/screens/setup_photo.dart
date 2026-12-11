import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart' show Supplier;
import '../models/item.dart';
import '../services/invoice_ocr.dart';
import '../services/llm_service.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/image_pick.dart';
import 'camera_capture_screen.dart';
import 'settings_screen.dart' show SupplierEditScreen;
import 'stock_screen.dart' show ItemDetail;

/// 초기 가게정보 등록의 [촬영으로 등록]: 명세서 한 장으로 ① 거래처 ② 재고 품목을 한 번에 자동 등록하고 결과를 보여 준다.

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

/// ① 거래처 · ② 재고 품목 [촬영으로 등록]: 명세서 한 장을 찍으면 확인 창 없이 거래처와 새 품목을 바로 등록하고
/// 결과 화면에서 잘못 읽힌 것만 고치게 함
Future<void> registerByPhoto(BuildContext context) async {
  final path = await getInvoicePhoto(context, '명세서 촬영');
  if (path == null || !context.mounted) return;
  final r = await _readInvoiceWithProgress(context, path);
  if (!context.mounted) return;
  if (r == null || (AppState.cleanSupplierName(r.supplier ?? '').isEmpty && r.items.isEmpty)) {
    toast(context, '명세서에서 거래처와 품목을 찾지 못했어요. 다시 찍거나 [직접 등록하기]를 눌러 주세요.');
    return;
  }
  final result = context.read<AppState>().autoRegisterInvoice(r);
  await openInvoiceAutoResult(context, r, result, photo: path);
}

/// 자동 등록 결과 화면 열기
Future<void> openInvoiceAutoResult(BuildContext context, InvoiceOcrResult ocr, InvoiceAutoResult result, {String? photo}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceAutoResultScreen(ocr: ocr, result: result, photo: photo)));

/// 명세서로 한 번에 등록한 결과: 거래처 · 등록한 품목([수정]·[삭제]) · 확인이 필요해서 등록 안 한 줄
class InvoiceAutoResultScreen extends StatefulWidget {
  const InvoiceAutoResultScreen({super.key, required this.ocr, required this.result, this.photo});
  final InvoiceOcrResult ocr;
  final InvoiceAutoResult result;

  /// 찍은 명세서 사진 ([이 수량도 재고에 넣기]로 입고할 때 같이 넘김)
  final String? photo;

  @override
  State<InvoiceAutoResultScreen> createState() => _InvoiceAutoResultScreenState();
}

class _InvoiceAutoResultScreenState extends State<InvoiceAutoResultScreen> {
  late final AppState _s = context.read<AppState>();
  late String? _supplierId = widget.result.supplierId;
  late bool _supplierAdded = widget.result.supplierAdded;
  late final List<String> _itemIds = [...widget.result.itemIds];
  late final List<OcrItem> _unreadable = [...widget.result.unreadable];
  late final List<(OcrItem, Item)> _similar = [...widget.result.similar];

  static const _backLabel = '등록 결과';

  /// 거래처를 못 읽었거나 등록하지 못했을 때: 직접 등록하고, 방금 등록한 품목을 그 거래처에 연결
  Future<void> _registerSupplier() async {
    final ocr = widget.ocr;
    final biz = (ocr.supplierBiz ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final before = {for (final x in _s.suppliers) x.id};
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SupplierEditScreen(
          initialName: AppState.cleanSupplierName(ocr.supplier ?? ''),
          initialBiz: biz.length == 10 ? biz : '',
          initialPhone: ocr.supplierPhone ?? '',
          backLabel: _backLabel,
          notice: widget.result.supplierError ?? '명세서 거래처를 등록해 주세요.',
        ),
      ),
    );
    if (!mounted) return;
    final added = _s.suppliers.where((x) => !before.contains(x.id)).lastOrNull;
    if (added == null) return;
    _s.linkItemsToSupplier(_itemIds, added.id);
    setState(() {
      _supplierId = added.id;
      _supplierAdded = true;
    });
  }

  void _editSupplier(String id) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => SupplierEditScreen(supplierId: id, backLabel: _backLabel)));

  void _editItem(Item x) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (ctx) => Scaffold(
            backgroundColor: AppColors.pageBg,
            body: SafeArea(
              child: ItemDetail(item: x, backLabel: _backLabel, onBack: () => Navigator.pop(ctx), showDelete: false),
            ),
          ),
        ),
      );

  void _deleteItem(Item x) {
    final err = _s.deleteItem(x.id);
    if (err != null) {
      toast(context, err);
      return;
    }
    setState(() => _itemIds.remove(x.id));
    toast(context, '‘${x.name}’ 품목을 지웠어요.');
  }

  /// 확인이 필요한 줄을 등록 (이름을 넣었거나 [따로 등록]을 고름)
  bool _registerRow(OcrItem row, {bool force = false}) {
    final before = {for (final x in _s.items) x.id};
    final n = _s.registerInvoiceItems([row], _supplierId ?? '', force: force);
    if (n == 0) {
      toast(context, '같은 이름의 품목이 이미 있어요.');
      return false;
    }
    final added = _s.items.where((x) => !before.contains(x.id)).map((x) => x.id);
    setState(() => _itemIds.addAll(added));
    toast(context, '‘${AppState.invoiceItemName(row)}’ 품목을 등록했어요.');
    return true;
  }

  Future<void> _nameAndRegister(OcrItem o) async {
    final name = await showDialog<String>(context: context, builder: (_) => ItemNameDialog(amount: _rowAmount(o)));
    if (name == null || name.trim().isEmpty || !mounted) return;
    final row = OcrItem(
        name: name.trim(), qty: o.qty, spec: AppState.invoiceItemSpec(o), unit: o.unit, price: o.price, amount: o.amount);
    if (_registerRow(row)) setState(() => _unreadable.remove(o));
  }

  void _registerSimilar((OcrItem, Item) e) {
    if (_registerRow(e.$1, force: true)) setState(() => _similar.remove(e));
  }

  /// 이번에 새로 등록한 거래처 (이미 있던 거래처면 null)
  Supplier? get _newSupplier => _supplierAdded ? _s.suppliers.where((x) => x.id == _supplierId).firstOrNull : null;

  /// 이번에 새로 등록한 품목 (결과 화면에서 지운 것은 빠짐)
  List<Item> get _newItems => [for (final id in _itemIds) ..._s.items.where((x) => x.id == id)];

  bool get _hasNew => _newSupplier != null || _newItems.isNotEmpty;

  @override
  void initState() {
    super.initState();
    LeaveGuard.add(_confirmLeave); // 아래 탭·설정을 눌러 나갈 때도 물어봄
  }

  @override
  void dispose() {
    LeaveGuard.remove(_confirmLeave);
    super.dispose();
  }

  /// [등록 취소]·뒤로가기: 확인 창 → [등록 취소]면 이번에 등록한 거래처·품목을 모두 지우고 닫힘
  Future<void> _askCancel() async {
    if (await _confirmLeave() && mounted) Navigator.pop(context);
  }

  /// [이 수량도 재고에 넣기 (첫 입고)]: 등록은 그대로 두고, 같은 명세서로 입고 탭의 '명세서로 한 번에 입고'를 염
  Future<void> _toIntake() async {
    if (_s.intakeInProgress) {
      final ok = await confirmDialog(context, '입고 탭에서 하던 입고가 있어요. 그만두고 이 명세서로 입고할까요?');
      if (!ok || !mounted) return;
      _s.cancelIntake();
    }
    final msg = await _s.startIntakeFromOcr(widget.ocr, photoPath: widget.photo);
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst); // 등록은 그대로 두고 닫음 (묻지 않음)
    toast(context, msg);
  }

  /// 나가도 되는지: 새로 등록한 것이 없으면 그냥 true. 있으면 확인 창 → [등록 취소]면 지우고 true, [계속 보기]면 false
  Future<bool> _confirmLeave([int? toTab]) async {
    if (!mounted || !_hasNew) return true;
    final sup = _newSupplier;
    final n = _newItems.length;
    final what = [if (sup != null) '거래처 1곳(${sup.name})', if (n > 0) '품목 $n개'].join('과 ');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('명세서 등록을 취소할까요?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: Text('이번에 등록한 $what를 지워요. 이미 있던 거래처·품목은 그대로예요.',
            style: const TextStyle(fontSize: 13, height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('계속 보기')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            child: const Text('등록 취소'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    _s.cancelInvoiceAutoRegister(_itemIds, addedSupplierId: sup?.id);
    if (mounted) toast(context, '명세서 등록을 취소했어요.');
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final sup = s.suppliers.where((x) => x.id == _supplierId).firstOrNull;
    final added = [for (final id in _itemIds) ...s.items.where((x) => x.id == id)];
    final pending = _unreadable.length + _similar.length;
    final skipped = widget.result.skipped;

    final done = [if (sup != null && _supplierAdded) '거래처 1곳', if (added.isNotEmpty) '품목 ${added.length}개'];
    // 휴대폰 뒤로가기·‹ 홈도 [등록 취소]처럼 먼저 물어봄 (새로 등록한 것이 없으면 그냥 닫힘)
    return PopScope(
      canPop: !_hasNew,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _askCancel();
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBg,
        body: SafeArea(
          child: ScreenScroll(children: [
            BackLink('홈', onTap: _askCancel),
            const ScreenTitle('명세서로 한 번에 등록'),
            const SizedBox(height: 18),
            ..._body(sup, added, pending, skipped, done),
          ]),
        ),
      ),
    );
  }

  List<Widget> _body(Supplier? sup, List<Item> added, int pending, List<Item> skipped, List<String> done) {
    return [
      _ResultBanner(
        title: done.isEmpty ? '새로 등록한 것이 없어요' : '${done.join(', ')}를 등록했어요',
        sub: done.isEmpty ? '이미 등록된 거래처와 품목이에요.' : '잘못 읽힌 것만 [수정]으로 고쳐 주세요.',
        ok: done.isNotEmpty,
      ),
      const SizedBox(height: 12),

      // 거래처
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const _Label('거래처'),
            const SizedBox(width: 6),
            if (sup != null) AppBadge(_supplierAdded ? '새로 등록' : '이미 등록됨', type: _supplierAdded ? BadgeType.green : BadgeType.gray),
          ]),
          const SizedBox(height: 8),
          if (sup != null)
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(sup.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
                  const SizedBox(height: 2),
                  Text([sup.bizNumber, sup.phone, sup.businessType].where((v) => v.isNotEmpty).join(' · '),
                      style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ]),
              ),
              _SmallButton('수정', onTap: () => _editSupplier(sup.id)),
            ])
          else
            Row(children: [
              Expanded(
                child: Text(widget.result.supplierError ?? '거래처가 등록되지 않았어요.',
                    style: const TextStyle(fontSize: 12, color: AppColors.warn, fontWeight: FontWeight.w700)),
              ),
              _SmallButton('거래처 등록', onTap: _registerSupplier),
            ]),
        ]),
      ),
      const SizedBox(height: 10),

      // 등록한 재고 품목
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Label(added.isEmpty ? '등록한 재고 품목 없음' : '등록한 재고 품목 ${added.length}개 · 현재 재고 0으로 시작'),
          const SizedBox(height: 4),
          for (final (i, x) in added.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: AppColors.divider))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(x.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
                    const SizedBox(height: 2),
                    Text('${x.description} · 안전재고 ${fmt(x.safe)}${x.unit}',
                        style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                  ]),
                ),
                _SmallButton('수정', onTap: () => _editItem(x)),
                const SizedBox(width: 6),
                _SmallButton('', icon: Icons.delete_outline_rounded, tooltip: '삭제', onTap: () => _deleteItem(x)),
              ]),
            ),
          if (skipped.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text('이미 있는 품목 ${skipped.length}개(${skipped.map((x) => x.name).join(', ')})는 건너뛰었어요.',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
            ),
          if (added.isEmpty && skipped.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('명세서에서 새로 등록할 품목을 찾지 못했어요.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ),
        ]),
      ),

      // 확인이 필요해서 등록 안 한 줄
      if (pending > 0) ...[
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 13, 12, 6),
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border.all(color: const Color(0xFFFFE4B0)),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.warn),
              const SizedBox(width: 5),
              Text('확인이 필요해서 등록 안 한 줄 $pending개',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.warn)),
            ]),
            const SizedBox(height: 4),
            for (final o in _unreadable)
              _PendingRow(
                title: '품목명 확인 필요',
                detail: '${_rowAmount(o)} · 이름을 못 읽었어요',
                action: _SmallButton('이름 넣고 등록', onTap: () => _nameAndRegister(o)),
              ),
            for (final e in _similar)
              _PendingRow(
                title: AppState.invoiceItemName(e.$1),
                detail: '${_rowAmount(e.$1)} · 이미 있는 ‘${e.$2.name}’와 비슷해요',
                action: _SmallButton('따로 등록', onTap: () => _registerSimilar(e)),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 16),
      AppButton(label: '확인 완료', full: true, onPressed: () => Navigator.pop(context)),
      if (widget.ocr.items.isNotEmpty) ...[
        const SizedBox(height: 8),
        AppButton(
          label: '이 수량도 재고에 넣기 (첫 입고)',
          secondary: true,
          full: true,
          icon: const Icon(Icons.move_to_inbox_outlined, size: 18),
          onPressed: _toIntake,
        ),
      ],
      const SizedBox(height: 8),
      AppButton(label: '등록 취소', secondary: true, full: true, onPressed: _askCancel),
    ];
  }
}

/// 명세서 줄의 규격·수량 ("15kg · 3팩")
String _rowAmount(OcrItem o) {
  final spec = AppState.invoiceItemSpec(o);
  // 단위 칸을 못 읽었으면 "1 × 15kg" (입고 화면과 같은 글자, "15kg · 1"처럼 단위 없는 숫자로 두지 않음)
  if (o.unit.isEmpty && spec.isNotEmpty && o.qty != null) return '${o.qty} × $spec';
  return [if (spec.isNotEmpty) spec, if (o.qty != null) '${o.qty}${o.unit}'].join(' · ');
}

/// 맨 위 결과 띠 (등록함: 초록, 없음: 회색)
class _ResultBanner extends StatelessWidget {
  const _ResultBanner({required this.title, required this.sub, required this.ok});
  final String title;
  final String sub;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final fg = ok ? const Color(0xFF197153) : const Color(0xFF5A6B82);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: ok ? AppColors.tealBg : const Color(0xFFF5F8FC),
        border: Border.all(color: ok ? const Color(0xFFCAF0DF) : const Color(0xFFE8EDF5)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(ok ? Icons.check_circle_rounded : Icons.info_outline_rounded, size: 18, color: fg),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: fg)),
            const SizedBox(height: 2),
            Text(sub, style: TextStyle(fontSize: 12, color: fg)),
          ]),
        ),
      ]),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.muted));
}

/// 줄 끝의 작은 버튼 ([수정], [삭제] 등)
class _SmallButton extends StatelessWidget {
  const _SmallButton(this.label, {required this.onTap, this.icon, this.tooltip});
  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.secondaryBtnFg,
        side: const BorderSide(color: AppColors.border),
        minimumSize: const Size(0, 32),
        padding: EdgeInsets.symmetric(horizontal: icon != null ? 6 : 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
      ),
      child: icon != null ? Icon(icon, size: 17) : Text(label),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// 확인이 필요한 줄 한 칸
class _PendingRow extends StatelessWidget {
  const _PendingRow({required this.title, required this.detail, required this.action});
  final String title;
  final String detail;
  final Widget action;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.divider))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
              const SizedBox(height: 2),
              Text(detail, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
            ]),
          ),
          action,
        ]),
      );
}

/// 이름을 못 읽은 줄: 품목 이름 넣기 (넣은 이름을 돌려줌, 취소면 null). 입고 화면에서도 씀
class ItemNameDialog extends StatefulWidget {
  const ItemNameDialog({super.key, required this.amount});

  /// 명세서에서 읽은 규격·수량 ("15kg · 3망")
  final String amount;

  @override
  State<ItemNameDialog> createState() => _ItemNameDialogState();
}

class _ItemNameDialogState extends State<ItemNameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amount = widget.amount;
    return AlertDialog(
      backgroundColor: Colors.white,
      title: const Text('품목 이름 넣기', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (amount.isNotEmpty) Text('명세서에서 읽은 내용: $amount', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 10),
        TextField(
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(hintText: '예: 양파', isDense: true),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.pop(context, _name.text), child: const Text('등록')),
      ],
    );
  }
}
