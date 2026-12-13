import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart' show Supplier;
import '../models/item.dart';
import '../services/invoice_ai.dart';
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
  final s = context.read<AppState>();
  final names = [for (final x in s.items) x.name];
  final hints = s.aiItemHints, store = s.member?.storeName ?? ''; // 손글씨면 AI에 알려 줄 품목명·가게 이름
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
    // 손글씨·흐린 명세표 (12/12): 품목·수량을 못 읽으면 사진을 AI(Gemini)가 직접 읽음 (입고 화면과 같은 방식, 10초 안)
    if ((r.items.isEmpty || r.items.every((o) => o.qty == null)) && LlmService.instance.isReady) {
      r = await readInvoiceWithAi(path, r, knownNames: hints, storeName: store) ?? r;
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
  // 12/12: 이미 입고한 명세서면 읽자마자 막음 (거래처·품목·재고 모두 그대로)
  final s = context.read<AppState>();
  final dup = s.invoiceDuplicate(r);
  if (dup != null) {
    await showDialog<void>(context: context, builder: (_) => DuplicateInvoiceDialog(record: dup, number: r.number));
    return;
  }
  final result = s.autoRegisterInvoice(r);
  await openInvoiceAutoResult(context, r, result, photo: path);
}

/// 이미 입고한 명세서 안내 (사진으로 등록에서 읽자마자): 거래처 · 명세서 날짜·번호 · 재고에 넣은 때 · [확인]
class DuplicateInvoiceDialog extends StatelessWidget {
  const DuplicateInvoiceDialog({super.key, required this.record, this.number});
  final IntakeRecord record;

  /// 이번에 읽은 명세서 번호 (못 읽었으면 null)
  final String? number;

  @override
  Widget build(BuildContext context) {
    String two(int n) => n.toString().padLeft(2, '0');
    final d = DateTime.tryParse(record.date);
    final no = (number ?? '').trim().isNotEmpty
        ? number!.trim()
        : (record.invoiceNo.startsWith('R-') ? '' : record.invoiceNo.trim()); // R-…는 앱이 붙인 번호
    final invoice = [if (d != null) '${d.month}/${d.day}' else if (record.date.isNotEmpty) record.date, if (no.isNotEmpty) '번호 $no'].join(' · ');
    final t = record.time;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 84, child: Text(k, style: const TextStyle(fontSize: 12.5, color: AppColors.red))),
            Expanded(
                child: Text(v,
                    textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.red))),
          ]),
        );
    return AlertDialog(
      backgroundColor: Colors.white,
      icon: const Icon(Icons.warning_amber_rounded, color: AppColors.red, size: 32),
      title: const Text('이미 입고한 명세서예요', textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          decoration: BoxDecoration(color: AppColors.redBg, borderRadius: BorderRadius.circular(10)),
          child: Column(children: [
            row('거래처', record.supplier),
            if (invoice.isNotEmpty) row('명세서', invoice),
            row('재고에 넣은 때', '${t.month}/${t.day} ${two(t.hour)}:${two(t.minute)}'),
          ]),
        ),
        const SizedBox(height: 12),
        const Text('같은 명세서는 두 번 넣지 않아요.\n거래처·품목·재고 모두 그대로예요.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.muted)),
      ]),
      actions: [
        SizedBox(width: double.infinity, child: AppButton(label: '확인', full: true, onPressed: () => Navigator.pop(context))),
      ],
    );
  }
}

/// 자동 등록 결과 화면 열기
Future<void> openInvoiceAutoResult(BuildContext context, InvoiceOcrResult ocr, InvoiceAutoResult result, {String? photo}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceAutoResultScreen(ocr: ocr, result: result, photo: photo)));

/// 명세서로 한 번에 등록한 결과 (12/12 간소화): 찍은 명세서 보기 · 거래처 · 재고에 넣을 품목(받은 양·단위를 바로 고치고 0에서 휴지통으로 빼기)
/// · 확인이 필요해서 등록 안 한 줄. [확인 완료]를 누르면 받은 양이 바로 재고에 들어감 (입고 탭을 거치지 않음)
class InvoiceAutoResultScreen extends StatefulWidget {
  const InvoiceAutoResultScreen({super.key, required this.ocr, required this.result, this.photo});
  final InvoiceOcrResult ocr;
  final InvoiceAutoResult result;

  /// 찍은 명세서 사진 (맨 위 [크게 보기]로 확인)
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

  /// 이미 있던 품목 (명세서에 같은 이름이 있음). 받은 양을 더하고, X를 누르면 이번 재고에서만 뺌
  late final List<String> _existingIds = [for (final x in widget.result.skipped) x.id];

  /// 품목ID → 그 품목의 명세서 줄 (받은 양 기본값·안전재고·단가 계산용)
  late final Map<String, OcrItem> _rowOf = {...widget.result.rows};

  /// 품목ID → 받은 양 (화면 단위). 처음에는 명세서 수량으로 채움
  final Map<String, (double, String)> _amount = {};

  /// [품목 추가]로 직접 넣은 품목 (명세서에 없던 품목, 12/12)
  final Set<String> _manualIds = {};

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

  /// 휴지통(받은 양 0에서 [−] 자리): 새로 등록한 품목은 등록을 지우고, 있던 품목은 이번 재고에서만 뺌
  void _removeRow(Item x) {
    if (_existingIds.contains(x.id)) {
      setState(() => _existingIds.remove(x.id));
      toast(context, '‘${x.name}’은(는) 이번 재고에서 뺐어요.');
      return;
    }
    final err = _s.deleteItem(x.id);
    if (err != null) {
      toast(context, err);
      return;
    }
    setState(() {
      _itemIds.remove(x.id);
      _amount.remove(x.id);
      _manualIds.remove(x.id);
    });
    toast(context, '‘${x.name}’ 품목을 지웠어요.');
  }

  /// [품목 추가] (12/12): 명세서에 없던 품목을 이름·받은 양·단위로 넣음.
  /// 같은 이름 품목이 이미 있으면 새로 만들지 않고 그 품목에 더함 ([등록 취소]하면 새로 만든 품목은 지움)
  Future<void> _addManual() async {
    final r = await showDialog<(String, double, String)>(context: context, builder: (_) => const AddItemDialog());
    if (r == null || !mounted) return;
    final (name, qty, unit) = r;
    String key(String v) => v.replaceAll(RegExp(r'\s+'), '');
    final same = _s.items.where((x) => x.id != _s.deliveryPackItemId && key(x.name) == key(name)).firstOrNull;
    if (same != null) {
      if (_itemIds.contains(same.id) || _existingIds.contains(same.id)) {
        toast(context, '‘${same.name}’은(는) 이미 목록에 있어요. 그 줄에서 수량을 고쳐 주세요.');
        return;
      }
      // 있던 품목: 그 품목의 단위 종류로 (개 ↔ g은 개당 무게가 있을 때만)
      (double, String)? amount;
      if (AppState.unitFamily(unit) == AppState.unitFamily(same.unit)) {
        amount = (qty, unit);
      } else {
        final conv = _s.toStockUnit(same, qty, unit);
        if (conv != null) amount = (conv, same.unit);
      }
      if (amount == null) {
        toast(context, '‘${same.name}’은(는) ${same.unit} 단위 품목이에요. 단위를 맞춰 주세요.');
        return;
      }
      setState(() {
        _existingIds.add(same.id);
        _manualIds.add(same.id);
        _amount[same.id] = amount!;
      });
      toast(context, '‘${same.name}’을(를) 목록에 넣었어요.');
      return;
    }
    final before = {for (final x in _s.items) x.id};
    final row = OcrItem(name: name, qty: qty.ceil(), unit: unit);
    if (_s.registerInvoiceItems([row], _supplierId ?? '', force: true) == 0) {
      toast(context, '품목을 추가하지 못했어요.');
      return;
    }
    final added = _s.items.where((x) => !before.contains(x.id)).map((x) => x.id).toList();
    setState(() {
      _itemIds.addAll(added);
      _manualIds.addAll(added);
      for (final id in added) {
        _amount[id] = (qty, unit);
      }
    });
    toast(context, '‘$name’ 품목을 추가했어요.');
  }

  bool _isNew(Item x) => _itemIds.contains(x.id);

  /// 받은 양 (처음 보면 명세서 수량으로 채움). 있던 품목에 고를 수 없는 단위면 기본값으로
  (double, String) _amountOf(Item x) {
    final cur = _amount[x.id];
    if (cur != null && AppState.amountUnitsFor(x, isNew: _isNew(x)).contains(cur.$2)) return cur;
    final o = _rowOf[x.id];
    return _amount[x.id] = o == null ? (0, x.unit) : _s.invoiceDefaultAmount(o, x);
  }

  void _setAmount(Item x, double n) => setState(() => _amount[x.id] = ((n * 10).round() / 10, _amountOf(x).$2));

  /// [−][+] 한 번에 바뀌는 양: 개·kg·L은 1, g·ml은 100 (100보다 작으면 10)
  static double _step(String unit, double n) => (unit == 'g' || unit == 'ml') ? (n >= 100 ? 100 : 10) : 1;

  /// 단위 바꾸기: 같은 종류면 양을 환산(3kg → 3,000g), '개'로 바꾸면 명세서 수량, 명세서 규격과 같은 종류면 명세서 양
  void _setUnit(Item x, String unit) {
    final (n, old) = _amountOf(x);
    if (unit == old) return;
    var next = n;
    final o = _rowOf[x.id];
    if (AppState.unitFamily(unit) == AppState.unitFamily(old)) {
      next = n * AppState.unitFactor(old) / AppState.unitFactor(unit);
    } else if (o != null && unit == '개') {
      next = (o.qty ?? 0).toDouble();
    } else if (o != null) {
      final b = baseUnitOf(o.unit, AppState.invoiceItemSpec(o));
      if (AppState.unitFamily(b.unit) == AppState.unitFamily(unit)) next = (o.qty ?? 0) * b.perPack / AppState.unitFactor(unit);
    }
    setState(() => _amount[x.id] = (next, unit));
  }

  Future<void> _typeAmount(Item x) async {
    final (n, unit) = _amountOf(x);
    final v = await showDialog<double>(context: context, builder: (_) => AmountDialog(name: x.name, value: n, unit: unit));
    if (v != null && mounted) _setAmount(x, v);
  }

  void _openPhoto() => Navigator.push(
      context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => InvoicePhotoViewer(path: widget.photo!)));

  /// 재고에 넣을 품목: 새로 등록한 품목 + 있던 품목 (지운 것은 빠짐)
  List<Item> _stockRows(AppState s) =>
      [for (final id in [..._itemIds, ..._existingIds]) ...s.items.where((x) => x.id == id)];

  /// [확인 완료]: 받은 양을 바로 재고에 넣고 닫힘 (등록 취소를 묻지 않음)
  void _finish() {
    final rows = _stockRows(_s);
    if (rows.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final amounts = {for (final x in rows) x.id: _amountOf(x)};
    final zero = [for (final x in rows) if (amounts[x.id]!.$1 <= 0) x.name];
    final res = _s.applyInvoiceStock(widget.ocr, _supplierId, amounts, newIds: _itemIds.toSet(), rows: _rowOf, photo: widget.photo);
    toast(
        context,
        res.error ??
            [
              res.count > 0 ? '품목 ${res.count}개를 재고에 넣었어요.' : '재고에 넣은 품목이 없어요.',
              if (zero.isNotEmpty) '수량이 0인 ${zero.join(', ')}은(는) 넣지 않았어요.',
            ].join(' '));
    Navigator.pop(context);
  }

  /// 확인이 필요한 줄을 등록 (이름을 넣었거나 [따로 등록]을 고름)
  bool _registerRow(OcrItem row, {bool force = false}) {
    final before = {for (final x in _s.items) x.id};
    final n = _s.registerInvoiceItems([row], _supplierId ?? '', force: force);
    if (n == 0) {
      toast(context, '같은 이름의 품목이 이미 있어요.');
      return false;
    }
    final added = _s.items.where((x) => !before.contains(x.id)).map((x) => x.id).toList();
    for (final id in added) {
      _rowOf[id] = row;
    }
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
    final rows = _stockRows(s);
    final pending = _unreadable.length + _similar.length;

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
            ..._body(sup, rows, pending, done),
          ]),
        ),
      ),
    );
  }

  List<Widget> _body(Supplier? sup, List<Item> rows, int pending, List<String> done) {
    return [
      _ResultBanner(
        title: done.isEmpty ? '새로 등록한 것이 없어요' : '${done.join(', ')}를 등록했어요',
        sub: rows.isNotEmpty
            ? '수량만 확인하고 [확인 완료]를 누르면 재고에 들어가요.'
            : (done.isEmpty ? '이미 등록된 거래처와 품목이에요.' : '잘못 읽힌 것은 [수정]으로 고쳐 주세요.'),
        ok: done.isNotEmpty,
      ),
      const SizedBox(height: 12),

      // 찍은 명세서 (누르면 크게)
      if (widget.photo != null) ...[
        InvoicePhotoCard(path: widget.photo!, onTap: _openPhoto),
        const SizedBox(height: 10),
      ],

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

      // 재고에 넣을 품목: 받은 양·단위를 바로 고치고, 0에서 휴지통으로 빼기. 이름을 누르면 품목 정보 고치기
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Label(rows.isEmpty ? '재고에 넣을 품목 없음' : '재고에 넣을 품목 ${rows.length}개'),
          const SizedBox(height: 4),
          for (final (i, x) in rows.indexed) _stockRow(x, first: i == 0),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('명세서에서 재고에 넣을 품목을 찾지 못했어요.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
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
      // 12/12: [확인 완료] 옆에 [품목 추가] (명세서에 없던 품목을 직접)
      Row(children: [
        Expanded(
          child: AppButton(
            label: '품목 추가',
            secondary: true,
            full: true,
            icon: const Icon(Icons.add_rounded, size: 18),
            onPressed: _addManual,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: AppButton(label: '확인 완료', full: true, onPressed: _finish)),
      ]),
      const SizedBox(height: 8),
      AppButton(label: '등록 취소', secondary: true, full: true, onPressed: _askCancel),
    ];
  }

  /// 재고에 넣을 품목 한 줄: 이름(누르면 품목 정보) · 명세서에서 읽은 내용 · [−] 받은 양 [+] · 단위 · X
  Widget _stockRow(Item x, {required bool first}) {
    final isNew = _isNew(x);
    final manual = _manualIds.contains(x.id);
    final (n, unit) = _amountOf(x);
    final o = manual ? null : _rowOf[x.id];
    final unread = o != null && o.qty == null;
    final sub = manual
        ? (isNew ? '명세서에 없던 품목' : '있던 품목에 더해요')
        : o == null
            ? ''
            : (unread ? '명세서 수량을 못 읽었어요' : '명세서 ${_rowAmount(o)}');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(border: first ? null : const Border(top: BorderSide(color: AppColors.divider))),
      child: Row(children: [
        Expanded(
          child: InkWell(
            onTap: () => _editItem(x),
            borderRadius: BorderRadius.circular(6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(x.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
                ),
                if (manual)
                  ...[const SizedBox(width: 4), const AppBadge('직접 추가', type: BadgeType.green)]
                else if (!isNew)
                  ...[const SizedBox(width: 4), const AppBadge('있던 품목')],
              ]),
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: unread ? AppColors.warn : AppColors.muted, fontWeight: unread ? FontWeight.w700 : null)),
              ],
            ]),
          ),
        ),
        const SizedBox(width: 6),
        AmountStepper(
          value: n,
          onMinus: () => _setAmount(x, n - _step(unit, n) < 0 ? 0 : n - _step(unit, n)),
          onPlus: () => _setAmount(x, n + _step(unit, n)),
          onTapValue: () => _typeAmount(x),
          onRemove: () => _removeRow(x), // 0에서 휴지통 (12/13, ✕ 버튼 없앰)
        ),
        const SizedBox(width: 5),
        UnitPicker(unit: unit, options: AppState.amountUnitsFor(x, isNew: isNew), onChanged: (u) => _setUnit(x, u)),
      ]),
    );
  }
}

/// 찍은 명세서 미리보기 칸 (누르면 크게 보기)
class InvoicePhotoCard extends StatelessWidget {
  const InvoicePhotoCard({super.key, required this.path, required this.onTap});
  final String path;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
            decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.file(
                  File(path),
                  width: 44,
                  height: 56,
                  fit: BoxFit.cover,
                  cacheWidth: 200,
                  errorBuilder: (_, _, _) => Container(
                    width: 44,
                    height: 56,
                    color: AppColors.thumbBg,
                    child: const Icon(Icons.receipt_long_outlined, size: 20, color: AppColors.muted),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('찍은 명세서', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
                  SizedBox(height: 2),
                  Text('누르면 크게 볼 수 있어요', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ]),
              ),
              const Text('크게 보기 ›', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.blue)),
            ]),
          ),
        ),
      );
}

/// 찍은 명세서 크게 보기 (두 손가락으로 확대)
class InvoicePhotoViewer extends StatelessWidget {
  const InvoicePhotoViewer({super.key, required this.path});
  final String path;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF111820),
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 6, 0),
              child: Row(children: [
                const Expanded(
                  child: Text('찍은 명세서', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: '닫기',
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ]),
            ),
            Expanded(
              child: InteractiveViewer(
                maxScale: 6,
                child: Center(
                  child: Image.file(
                    File(path),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Text('사진을 열지 못했어요.', style: TextStyle(fontSize: 13, color: Color(0xFF9AA6B6))),
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('두 손가락으로 벌려서 확대', style: TextStyle(fontSize: 12, color: Color(0xFF9AA6B6))),
            ),
          ]),
        ),
      );
}

/// 받은 양 [−] 숫자 [+] (숫자를 누르면 직접 입력)
class AmountStepper extends StatelessWidget {
  const AmountStepper({super.key, required this.value, required this.onMinus, required this.onPlus, required this.onTapValue, this.onRemove});
  final double value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onTapValue;

  /// 12/13: 줄 끝 ✕ 대신, 받은 양이 0이면 [−] 자리가 빨간 휴지통 → 누르면 이 줄 빼기 (0은 '하나도 안 옴'으로 남길 수 있게 한 번 더 눌러야 뺌)
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    // 12/13: 품명이 가려지지 않게 칸을 줄임 (버튼 28→22, 숫자 칸 46→34)
    Widget btn(IconData icon, String tip, VoidCallback onTap, {Color color = AppColors.secondaryBtnFg}) => Tooltip(
          message: tip,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 22, height: 30, child: Icon(icon, size: 15, color: color)),
          ),
        );
    final remove = onRemove != null && value <= 0;
    return Container(
      height: 30,
      decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(9)),
      clipBehavior: Clip.antiAlias,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        remove ? btn(Icons.delete_outline_rounded, '빼기', onRemove!, color: AppColors.red) : btn(Icons.remove_rounded, '줄이기', onMinus),
        InkWell(
          onTap: onTapValue,
          child: Container(
            constraints: const BoxConstraints(minWidth: 34), // 줄마다 칸이 같은 자리에 오게 (3자리까지 같은 폭)
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              border: Border.symmetric(vertical: BorderSide(color: AppColors.border)),
            ),
            child: Text(fmt(value), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
          ),
        ),
        btn(Icons.add_rounded, '늘리기', onPlus),
      ]),
    );
  }
}

/// 단위 고르기 칸 (고를 단위가 하나뿐이면 글자만). 단위가 비어 있으면 주황색 '단위' (못 읽은 줄, 입고 탭과 같이 씀)
class UnitPicker extends StatelessWidget {
  const UnitPicker({super.key, required this.unit, required this.options, required this.onChanged});
  final String unit;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final many = options.length > 1;
    final empty = unit.isEmpty;
    const warn = Color(0xFFB27812);
    final chip = Container(
      width: 44, // 줄마다 같은 폭 (kg·개·L 모두). 12/13: 54→44 (품명 자리 넓히기, '단위'·'박스' 두 글자까지)
      height: 30,
      padding: EdgeInsets.only(left: 4, right: many ? 0 : 4),
      decoration: BoxDecoration(
        border: Border.all(color: empty ? const Color(0xFFF0B44C) : AppColors.border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Flexible(
          child: Text(empty ? '단위' : unit,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: empty ? warn : AppColors.secondaryBtnFg)),
        ),
        if (many) Icon(Icons.expand_more_rounded, size: 14, color: empty ? warn : AppColors.muted),
      ]),
    );
    if (!many) return chip;
    return PopupMenuButton<String>(
      tooltip: '단위 바꾸기',
      initialValue: empty ? null : unit,
      onSelected: (u) {
        if (u != unit) onChanged(u);
      },
      color: Colors.white,
      itemBuilder: (_) => [for (final u in options) PopupMenuItem(value: u, height: 40, child: Text(u))],
      child: chip,
    );
  }
}

/// [품목 추가] 창 (12/12): 품목명 · 받은 양([−] 칸 [+]) · 단위(개·g·kg·ml·L). [추가]면 (이름, 양, 단위), 취소면 null
class AddItemDialog extends StatefulWidget {
  const AddItemDialog({super.key});

  @override
  State<AddItemDialog> createState() => _AddItemDialogState();
}

class _AddItemDialogState extends State<AddItemDialog> {
  final _name = TextEditingController();
  final _qty = TextEditingController(text: '1');
  String _unit = '개';
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    super.dispose();
  }

  double get _value => double.tryParse(_qty.text.trim().replaceAll(',', '')) ?? 0;

  void _step(int dir) {
    final step = (_unit == 'g' || _unit == 'ml') ? (_value >= 100 ? 100.0 : 10.0) : 1.0;
    final next = (_value + dir * step).clamp(0, 1000000).toDouble();
    setState(() => _qty.text = fmt(next).replaceAll(',', ''));
  }

  void _ok() {
    final name = _name.text.trim();
    final v = double.tryParse(_qty.text.trim().replaceAll(',', ''));
    if (name.isEmpty) {
      setState(() => _error = '품목명을 넣어 주세요.');
      return;
    }
    if (v == null || v <= 0 || v > 1000000) {
      setState(() => _error = '받은 양을 0보다 크게 넣어 주세요.');
      return;
    }
    Navigator.pop(context, (name, v, _unit));
  }

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, String tip, int dir) => Tooltip(
          message: tip,
          child: InkWell(onTap: () => _step(dir), child: SizedBox(width: 36, height: 40, child: Icon(icon, size: 18))),
        );
    return AlertDialog(
      backgroundColor: Colors.white,
      title: const Text('품목 추가', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('품목명', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
        const SizedBox(height: 4),
        TextField(
          key: const ValueKey('add-name'),
          controller: _name,
          autofocus: true,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(hintText: '예: 양배추', isDense: true),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        const SizedBox(height: 14),
        const Text('받은 양', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
        const SizedBox(height: 6),
        Row(children: [
          Container(
            height: 40,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              btn(Icons.remove_rounded, '줄이기', -1),
              Container(
                width: 60,
                decoration: const BoxDecoration(border: Border.symmetric(vertical: BorderSide(color: AppColors.border))),
                child: TextField(
                  key: const ValueKey('add-qty'),
                  controller: _qty,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 10)),
                  onSubmitted: (_) => _ok(),
                ),
              ),
              btn(Icons.add_rounded, '늘리기', 1),
            ]),
          ),
          const SizedBox(width: 8),
          UnitPicker(unit: _unit, options: AppState.amountUnits, onChanged: (u) => setState(() => _unit = u)),
        ]),
        const SizedBox(height: 8),
        Text(_error ?? '이미 있는 품목 이름이면 그 품목에 더해요',
            style: TextStyle(fontSize: 11.5, color: _error == null ? AppColors.muted : AppColors.red, fontWeight: _error == null ? null : FontWeight.w700)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: _ok, child: const Text('추가')),
      ],
    );
  }
}

/// 받은 양 직접 넣기 (소수 가능: 1.5kg). 취소면 null
class AmountDialog extends StatefulWidget {
  const AmountDialog({super.key, required this.name, required this.value, required this.unit});
  final String name;
  final double value;
  final String unit;

  @override
  State<AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<AmountDialog> {
  late final _c = TextEditingController(text: fmt(widget.value).replaceAll(',', ''));
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    final v = double.tryParse(_c.text.trim().replaceAll(',', ''));
    if (v == null || v < 0 || v > 1000000) {
      setState(() => _error = '0 이상의 숫자를 넣어 주세요.');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('${widget.name} 받은 양', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: _c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(suffixText: widget.unit, isDense: true, errorText: _error),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _ok(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(onPressed: _ok, child: const Text('확인')),
        ],
      );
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

/// 줄 끝의 작은 버튼 (거래처 [수정], [이름 넣고 등록] 등)
class _SmallButton extends StatelessWidget {
  const _SmallButton(this.label, {required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.secondaryBtnFg,
          side: const BorderSide(color: AppColors.border),
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
        ),
        child: Text(label),
      );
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
