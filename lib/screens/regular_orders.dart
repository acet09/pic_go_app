// 정기 발주 (12/12): 거래처 관리 › [정기 발주] 탭. 요일별로 거래처마다 정한 정기 발주(이름 · 시간 · 품목)를 한눈에.
// 추가·수정은 아래에서 올라오는 창: 이름 · 요일 · 시간 · 품목 (그 거래처에서 입고받은 품목만, 종류별로 한 번에 고르기)
// · 고른 품목마다 수량 (처음 값은 평소 발주량, [−]/[+]는 포장 단위만큼). 발주일 알림으로 발주하기를 열면 이 수량이 채워짐
import 'package:flutter/cupertino.dart' show CupertinoPicker, FixedExtentScrollController;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart' show OrderPlan, Supplier;
import '../models/item.dart' show Item;
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/qty_stepper.dart';
import 'settings_screen.dart' show SubPage;

/// 정기 발주 묶음 색 (이름표): 초록 · 빨강 · 파랑 · 노랑 차례로 (거래처 안에서 몇 번째 묶음인지)
const _planColors = [
  (AppColors.quickGreenBg, AppColors.quickGreenFg),
  (AppColors.redBg, AppColors.red),
  (AppColors.blueLight, AppColors.blue),
  (AppColors.warnBg, AppColors.warn),
];

/// 거래처 수정 › [정기 발주 ›]: 그 거래처 정기 발주만 모아 보는 페이지
class RegularOrdersScreen extends StatelessWidget {
  const RegularOrdersScreen({super.key, required this.supplierId, this.backLabel = '거래처 수정'});
  final String supplierId;
  final String backLabel;

  @override
  Widget build(BuildContext context) {
    final sup = context.watch<AppState>().suppliers.where((x) => x.id == supplierId).firstOrNull;
    return SubPage(
      backLabel: backLabel,
      title: sup == null ? '정기 발주' : '${sup.name} 정기 발주',
      children: [RegularOrdersView(supplierId: supplierId)],
    );
  }
}

/// 정기 발주 목록: 요일(월~일)마다 그날 발주할 거래처 · 묶음 카드. 카드를 누르면 고치는 창, 맨 아래 [+ 정기 발주 추가]
/// [supplierId]가 있으면 그 거래처 것만 (거래처 이름은 안 보임)
class RegularOrdersView extends StatelessWidget {
  const RegularOrdersView({super.key, this.supplierId});
  final String? supplierId;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final one = supplierId != null;
    final sups = [for (final x in s.suppliers) if (!one || x.id == supplierId) x];
    final byDay = <int, List<(Supplier, OrderPlan, int)>>{}; // 요일 → (거래처, 묶음, 색 번호)
    for (final sup in sups) {
      for (final (i, p) in sup.orderPlans.indexed) {
        for (final d in p.days) {
          (byDay[d] ??= []).add((sup, p, i));
        }
      }
    }
    for (final list in byDay.values) {
      list.sort((a, b) => a.$2.minute != b.$2.minute ? a.$2.minute.compareTo(b.$2.minute) : a.$1.name.compareTo(b.$1.name));
    }
    final today = DateTime.now().weekday;
    final outside = [
      for (final sup in sups)
        if (sup.orderPlans.isNotEmpty)
          for (final rest in [s.itemsOutsidePlans(sup)])
            if (rest.isNotEmpty) (sup, rest),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (byDay.isEmpty)
        const AppCard(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Column(children: [
              Icon(Icons.event_repeat_rounded, size: 30, color: AppColors.navInactive),
              SizedBox(height: 8),
              Text('아직 정기 발주가 없어요', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
              SizedBox(height: 4),
              Text('거래처마다 요일·시간·품목을 정하면\n그날 그 시간에 모자란 품목을 알려 드려요',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.5, color: AppColors.muted)),
            ]),
          ),
        )
      else
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          child: Column(children: [
            for (var d = 1; d <= 7; d++)
              if (byDay[d] != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _DayBadge(day: d, today: d == today),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(children: [
                        for (final (j, (sup, p, color)) in byDay[d]!.indexed) ...[
                          if (j > 0) const SizedBox(height: 6),
                          _PlanCard(
                            supplier: one ? null : sup,
                            plan: p,
                            color: color,
                            items: s.planItems(sup, p),
                            onTap: () => openOrderPlanSheet(context, sup, p),
                          ),
                        ],
                      ]),
                    ),
                  ]),
                ),
          ]),
        ),
      for (final (sup, rest) in outside)
        Padding(
          padding: const EdgeInsets.only(top: 10, left: 4, right: 4),
          child: Text(
            '${one ? '' : '${sup.name} · '}정기 발주에 없는 품목 ${rest.length}개: ${AppState.itemNamesText([for (final x in rest) x.name])} (발주하기에서 직접)',
            style: const TextStyle(fontSize: 11.5, height: 1.45, color: AppColors.muted),
          ),
        ),
      const SizedBox(height: 14),
      _AddPlanButton(onTap: () => _add(context)),
    ]);
  }

  /// [+ 정기 발주 추가]: 거래처를 먼저 고르고 (한 곳뿐이거나 정해져 있으면 바로) 묶음 창
  Future<void> _add(BuildContext context) async {
    final s = context.read<AppState>();
    final sups = [for (final x in s.suppliers) if (supplierId == null || x.id == supplierId) x];
    if (sups.isEmpty) return toast(context, '먼저 거래처를 등록해 주세요.');
    final sup = sups.length == 1
        ? sups.single
        : await showModalBottomSheet<Supplier>(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.white,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
            builder: (_) => _SupplierPickSheet(suppliers: sups, itemCount: s.supplierItemCount),
          );
    if (sup == null || !context.mounted) return;
    await openOrderPlanSheet(context, sup);
  }
}

/// 정기 발주 묶음 창을 열고, [확인]이면 저장 · [이 정기 발주 삭제]면 한 번 더 묻고 지움
Future<void> openOrderPlanSheet(BuildContext context, Supplier sup, [OrderPlan? plan]) async {
  final s = context.read<AppState>();
  final items = [for (final x in s.items) if (x.supplierId == sup.id) x];
  final p = plan?.copy() ?? OrderPlan(id: 'plan${DateTime.now().millisecondsSinceEpoch}');
  final r = await showModalBottomSheet<({OrderPlan? plan})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => OrderPlanSheet(
      supplierName: sup.name,
      plan: p,
      isNew: plan == null,
      items: items,
      qty: {for (final x in items) x.id: p.qty[x.id] ?? s.planDefaultQty(x)},
      steps: {for (final x in items) x.id: AppState.orderStep(x)},
    ),
  );
  if (r == null || !context.mounted) return;
  if (r.plan == null) {
    final ok = await confirmDialog(context, '${sup.name} ${AppState.orderPlanName(p)} 정기 발주를 지울까요?');
    if (!ok || !context.mounted) return;
    s.deleteOrderPlan(sup.id, p.id);
    return toast(context, '정기 발주를 지웠어요.');
  }
  final err = s.saveOrderPlan(sup.id, r.plan!);
  toast(context, err ?? (plan == null ? '정기 발주를 추가했어요.' : '정기 발주를 고쳤어요.'));
}

/// 요일 동그라미 (오늘이면 파랗게 채움)
class _DayBadge extends StatelessWidget {
  const _DayBadge({required this.day, required this.today});
  final int day;
  final bool today;

  @override
  Widget build(BuildContext context) => Container(
        width: 34,
        height: 34,
        margin: const EdgeInsets.only(top: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: today ? AppColors.blue : AppColors.blueLight),
        child: Text(AppState.weekdayNames[day - 1],
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: today ? Colors.white : AppColors.blue)),
      );
}

/// 정기 발주 카드: (거래처 이름) 이름표 / 시간 · 품목 이름. 누르면 고치는 창
class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.supplier, required this.plan, required this.color, required this.items, required this.onTap});
  final Supplier? supplier;
  final OrderPlan plan;
  final int color;
  final List<Item> items;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _planColors[color % _planColors.length];
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 8, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  if (supplier != null) ...[
                    Flexible(
                      child: Text(supplier!.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(7)),
                    child: Text(AppState.orderPlanName(plan), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: fg)),
                  ),
                ]),
                const SizedBox(height: 4),
                Text(
                  '${AppState.orderTimeText(plan.minute)} · ${items.isEmpty ? '품목 없음' : AppState.planItemsText(plan, items)}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.muted),
                ),
              ]),
            ),
            const Icon(Icons.chevron_right, size: 20, color: AppColors.navInactive),
          ]),
        ),
      ),
    );
  }
}

/// [+ 정기 발주 추가]
class _AddPlanButton extends StatelessWidget {
  const _AddPlanButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.blueLight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFA9BDF2))),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 13),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.add_rounded, size: 18, color: AppColors.blue),
              SizedBox(width: 4),
              Text('정기 발주 추가', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.blue)),
            ]),
          ),
        ),
      );
}

/// 정기 발주를 추가할 거래처 고르기 (아래에서 올라오는 창)
class _SupplierPickSheet extends StatelessWidget {
  const _SupplierPickSheet({required this.suppliers, required this.itemCount});
  final List<Supplier> suppliers;
  final int Function(Supplier) itemCount;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('어느 거래처의 정기 발주인가요?',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
              const SizedBox(height: 10),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final x in suppliers)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      title: Text(x.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
                      subtitle: Text('입고받은 품목 ${itemCount(x)}개', style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                      trailing: const Icon(Icons.chevron_right, color: AppColors.navInactive),
                      onTap: () => Navigator.pop(context, x),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      );
}

/// 정기 발주 묶음 하나 정하기 (아래에서 올라오는 창): 이름 · 요일 · 시간 · 품목.
/// 품목은 그 거래처에서 입고받은 품목만 (종류별로 한 번에 또는 하나씩). 다른 묶음에 든 품목은 "· 금 육류에 들어 있음"
/// [확인]이면 (plan: 묶음), [이 정기 발주 삭제]면 (plan: null), 그냥 닫으면 null
class OrderPlanSheet extends StatefulWidget {
  const OrderPlanSheet(
      {super.key,
      required this.supplierName,
      required this.plan,
      required this.isNew,
      required this.items,
      this.qty = const {},
      this.steps = const {}});
  final String supplierName;
  final OrderPlan plan;
  final bool isNew;

  /// 이 거래처에서 입고받은 품목
  final List<Item> items;

  /// 품목 → 수량 칸 처음 값 (정한 수량, 없으면 평소 발주량)
  final Map<String, double> qty;

  /// 품목 → [−]/[+] 한 번에 움직이는 양 (포장 단위)
  final Map<String, double> steps;

  @override
  State<OrderPlanSheet> createState() => _OrderPlanSheetState();
}

class _OrderPlanSheetState extends State<OrderPlanSheet> {
  late final _name = TextEditingController(text: widget.plan.name);
  late final Set<int> _days = {...widget.plan.days};
  late int _minute = widget.plan.minute;
  late final Set<String> _picked = {
    for (final x in widget.items)
      if (widget.plan.allItems || widget.plan.itemIds.contains(x.id)) x.id,
  };
  late final Map<String, TextEditingController> _qty = {
    for (final x in widget.items) x.id: TextEditingController(text: _num(widget.qty[x.id] ?? 0)),
  };
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    for (final c in _qty.values) {
      c.dispose();
    }
    super.dispose();
  }

  static String _num(double q) => q <= 0 ? '' : fmt(q).replaceAll(',', '');

  /// [−]/[+]: 포장 단위 칸에 맞춰 한 칸씩 (빼도 한 칸 아래로는 안 내려감, 빼려면 체크를 끔)
  void _bump(Item x, int dir) {
    final step = widget.steps[x.id] ?? 1;
    final cur = double.tryParse(_qty[x.id]!.text.trim()) ?? 0;
    final next = dir > 0 ? ((cur / step).floor() + 1) * step : ((cur / step).ceil() - 1) * step;
    setState(() {
      _qty[x.id]!.text = _num(next < step ? step : next);
      _error = null;
    });
  }

  static String _category(Item x) => x.category.trim().isEmpty ? '기타' : x.category.trim();

  /// 품목 종류별 묶음 (축산물 · 유제품 …), 목록 순서 그대로
  Map<String, List<Item>> get _groups {
    final g = <String, List<Item>>{};
    for (final x in widget.items) {
      (g[_category(x)] ??= []).add(x);
    }
    return g;
  }

  Future<void> _pickTime() async {
    FocusScope.of(context).unfocus();
    final m = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => OrderTimeSheet(minute: _minute),
    );
    if (m != null && mounted) setState(() => _minute = m);
  }

  void _confirm() {
    if (_days.isEmpty) return setState(() => _error = '요일을 골라 주세요.');
    if (_picked.isEmpty) {
      return setState(() => _error = widget.items.isEmpty ? '${widget.supplierName}에서 입고받은 품목이 생기면 정할 수 있어요.' : '품목을 골라 주세요.');
    }
    final qty = <String, double>{};
    for (final x in widget.items.where((x) => _picked.contains(x.id))) {
      final q = double.tryParse(_qty[x.id]!.text.trim().replaceAll(',', '')) ?? 0;
      if (q <= 0) return setState(() => _error = '${x.name} 수량을 넣어 주세요.');
      qty[x.id] = q;
    }
    var name = _name.text.trim();
    if (name.isEmpty) {
      // 이름을 안 넣으면 가장 많이 고른 품목 종류 ("축산물")
      final count = <String, int>{};
      for (final x in widget.items.where((x) => _picked.contains(x.id))) {
        count[_category(x)] = (count[_category(x)] ?? 0) + 1;
      }
      name = (count.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    }
    Navigator.pop(
      context,
      (
        plan: OrderPlan(
          id: widget.plan.id,
          name: name,
          days: _days.toList()..sort(),
          minute: _minute,
          itemIds: [for (final x in widget.items) if (_picked.contains(x.id)) x.id],
          qty: qty,
        ),
      ),
    );
  }

  /// 종류 줄 ("축산물 전체"): 체크 하나로 그 종류 품목을 모두 켜고 끔 (일부만 켜져 있으면 −)
  Widget _check(bool? value, String label, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(children: [
            SizedBox(
              width: 34,
              height: 34,
              child: Checkbox(value: value, tristate: value == null, activeColor: AppColors.blue, onChanged: (_) => onTap()),
            ),
            const SizedBox(width: 4),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink))),
          ]),
        ),
      );

  /// 품목 한 줄: 체크 · 이름 · 고른 품목이면 수량 칸 (12/12: 평소·최근 입고 같은 작은 글씨는 뺌, 이름만)
  Widget _itemRow(Item x) {
    final on = _picked.contains(x.id);
    void toggle() => setState(() {
          on ? _picked.remove(x.id) : _picked.add(x.id);
          _error = null;
        });
    return InkWell(
      onTap: toggle,
      child: Padding(
        padding: const EdgeInsets.only(left: 22, top: 2, bottom: 2),
        child: Row(children: [
          SizedBox(
            width: 34,
            height: 34,
            child: Checkbox(value: on, activeColor: AppColors.blue, onChanged: (_) => toggle()),
          ),
          const SizedBox(width: 4),
          Expanded(child: Text(x.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.ink))),
          if (on) ...[
            const SizedBox(width: 6),
            QtyStepper(
              itemId: x.id,
              controller: _qty[x.id]!,
              unit: x.unit,
              onStep: (d) => _bump(x, d),
              onChanged: () => setState(() => _error = null),
            ),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                  widget.isNew
                      ? '정기 발주 추가'
                      : (widget.plan.name.trim().isEmpty ? '정기 발주' : '정기 발주 · ${widget.plan.name.trim()}'),
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
              const SizedBox(height: 2),
              Text(widget.supplierName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    LabeledField(label: '이름 (선택)', controller: _name, hint: '예: 채소, 육류'),
                    const FieldLabel('요일 · 시간'),
                    _OrderDayPicker(
                      selected: _days,
                      onToggle: (d) => setState(() {
                        _days.contains(d) ? _days.remove(d) : _days.add(d);
                        _error = null;
                      }),
                    ),
                    const SizedBox(height: 8),
                    _OrderTimeField(minute: _minute, onTap: _pickTime),
                    const SizedBox(height: 14),
                    FieldLabel('품목 · 수량 · ${widget.supplierName}에서 입고받은 품목 ${widget.items.length}개'),
                    if (widget.items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 4),
                        child: Text('아직 입고받은 품목이 없어요. 이 거래처에서 입고하면 여기서 고를 수 있어요.',
                            style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.muted)),
                      )
                    else
                      for (final MapEntry(key: cat, value: list) in groups.entries) ...[
                        _check(
                          list.every((x) => _picked.contains(x.id)) ? true : (list.any((x) => _picked.contains(x.id)) ? null : false),
                          '$cat 전체',
                          () => setState(() {
                            final on = list.every((x) => _picked.contains(x.id));
                            for (final x in list) {
                              on ? _picked.remove(x.id) : _picked.add(x.id);
                            }
                            _error = null;
                          }),
                        ),
                        for (final x in list) _itemRow(x),
                      ],
                  ]),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!,
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.red)),
                ),
              const SizedBox(height: 10),
              AppButton(label: '확인', full: true, onPressed: _confirm),
              if (!widget.isNew)
                TextButton(
                  onPressed: () => Navigator.pop(context, (plan: null)),
                  child: const Text('이 정기 발주 삭제', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.red)),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 거래처 정기 발주 요일 고르기 (월~일 동그라미, 여러 개 선택)
class _OrderDayPicker extends StatelessWidget {
  const _OrderDayPicker({required this.selected, required this.onToggle});
  final Set<int> selected;
  final ValueChanged<int> onToggle;

  static const _names = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  Widget build(BuildContext context) => Row(children: [
        for (var d = 1; d <= 7; d++) ...[
          if (d > 1) const SizedBox(width: 6),
          _dayButton(d),
        ],
      ]);

  Widget _dayButton(int d) {
    final on = selected.contains(d);
    return Semantics(
      button: true,
      selected: on,
      label: '${_names[d - 1]}요일',
      child: GestureDetector(
        onTap: () => onToggle(d),
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? AppColors.blue : Colors.white,
            border: Border.all(color: on ? AppColors.blue : const Color(0xFFDCE5F0)),
          ),
          child: Text(_names[d - 1],
              style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? Colors.white : AppColors.muted)),
        ),
      ),
    );
  }
}

/// 발주 시간 칸 (🕘 오전 9:00 ▾). 누르면 [OrderTimeSheet]
class _OrderTimeField extends StatelessWidget {
  const _OrderTimeField({required this.minute, required this.onTap});
  final int minute;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '발주 시간 ${AppState.orderTimeText(minute)}',
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFDCE5F0))),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(children: [
                const Icon(Icons.schedule_rounded, size: 19, color: AppColors.blue),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(AppState.orderTimeText(minute),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
                ),
                const Icon(Icons.arrow_drop_down_rounded, color: AppColors.navInactive),
              ]),
            ),
          ),
        ),
      );
}

/// 발주 시간 고르기 (아래에서 올라오는 바퀴: 오전/오후 · 시 · 분 10분 단위). [확인]을 누르면 자정부터 몇 분을 돌려줌
class OrderTimeSheet extends StatefulWidget {
  const OrderTimeSheet({super.key, required this.minute});
  final int minute;

  @override
  State<OrderTimeSheet> createState() => _OrderTimeSheetState();
}

class _OrderTimeSheetState extends State<OrderTimeSheet> {
  static const _minutes = [0, 10, 20, 30, 40, 50];
  late int _pm = widget.minute ~/ 60 >= 12 ? 1 : 0;
  late int _hour = (widget.minute ~/ 60) % 12 == 0 ? 12 : (widget.minute ~/ 60) % 12; // 1~12
  late int _min = ((widget.minute % 60) / 10).round().clamp(0, 5);

  int get _result => ((_hour % 12) + (_pm == 1 ? 12 : 0)) * 60 + _minutes[_min];

  Widget _wheel(List<String> labels, int initial, ValueChanged<int> onChanged, String label) => Expanded(
        child: Semantics(
          label: label,
          child: CupertinoPicker(
            scrollController: FixedExtentScrollController(initialItem: initial),
            itemExtent: 40,
            selectionOverlay: Container(
              decoration: BoxDecoration(color: AppColors.blue.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(8)),
            ),
            onSelectedItemChanged: (i) => setState(() => onChanged(i)),
            children: [
              for (final t in labels)
                Center(child: Text(t, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.ink))),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('발주 시간', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
            const SizedBox(height: 6),
            SizedBox(
              height: 180,
              child: Row(children: [
                _wheel(const ['오전', '오후'], _pm, (i) => _pm = i, '오전 오후'),
                _wheel([for (var h = 1; h <= 12; h++) '$h시'], _hour - 1, (i) => _hour = i + 1, '시'),
                _wheel([for (final m in _minutes) '${m.toString().padLeft(2, '0')}분'], _min, (i) => _min = i, '분'),
              ]),
            ),
            const SizedBox(height: 12),
            AppButton(label: '확인', full: true, onPressed: () => Navigator.pop(context, _result)),
          ]),
        ),
      );
}
