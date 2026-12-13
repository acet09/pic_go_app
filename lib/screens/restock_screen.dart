import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/business.dart';
import '../models/item.dart';
import '../services/sms_service.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/qty_stepper.dart';
import 'settings_screen.dart' show SubPage, SuppliersScreen;

/// 발주하기 (홈 거래처 탭 · 빠른 메뉴 · AI 비서): 버튼 두 개만 (12/12)
///  · [정기 발주] → 거래처 관리 › 정기 발주 탭 (요일·품목·수량 정하기)
///  · [긴급 발주] → [RestockScreen]
Future<void> openOrderChooser(BuildContext context, {String backLabel = '홈'}) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: Colors.white,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
  builder: (sheet) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '발주하기',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
          ),
          const SizedBox(height: 14),
          _ChooserButton(
            label: '정기 발주',
            color: AppColors.blue,
            onPressed: () {
              Navigator.pop(sheet);
              Navigator.push(context, MaterialPageRoute(builder: (_) => const SuppliersScreen(initialTab: 1)));
            },
          ),
          const SizedBox(height: 8),
          _ChooserButton(
            label: '긴급 발주',
            color: AppColors.red,
            onPressed: () {
              Navigator.pop(sheet);
              Navigator.push(context, MaterialPageRoute(builder: (_) => RestockScreen(backLabel: backLabel)));
            },
          ),
        ],
      ),
    ),
  ),
);

class _ChooserButton extends StatelessWidget {
  const _ChooserButton({required this.label, required this.color, required this.onPressed});
  final String label;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: color,
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
    ),
    child: Text(label),
  );
}

/// 발주 문자 화면: 문자 초안 → [발주 문자 보내기] (12/13: 안드로이드는 앱 안에서 바로 보냄, 안 되면 문자 앱) → 입고 예정으로 저장.
/// 물건이 오면 입고 화면에서 [주문대로 입고] 한 번으로 끝난다.
/// 12/12 다시 짬: 보통은 [긴급 발주] 화면 (발주하기 › 긴급 발주 · 홈 '발주일 전에 떨어져요' 카드)
///  · 고른 거래처 품목이 전부 나옴. 다음 정기 발주일 전에 떨어지는 품목 · 정기 발주에 없는 부족 품목 맨 위,
///    정기 발주 날 시켜도 되는 부족 품목이 그 아래 — 12/12 밤: 안전재고보다 적은 품목은 모두 [부족] · 체크된 채로
///    (알림·홈 카드에서 넘어온 품목도 체크). 나머지 품목은 체크 없이 (문자 맨 앞에 [긴급])
///  · 모자란 품목이 없어도 품목을 체크하거나 문자를 직접 써서 보낼 수 있음 (품목 없이 보내면 입고 예정에는 안 남음)
/// 정기 발주일 알림으로 열면(planId) 그 정기 발주의 품목 · 정한 수량으로 (부족한 품목만 체크)
/// 12/13: 품목 이름 아래 시세 글자(▲▼%)는 뺌 — 시세는 도매 시세 화면에서만.
/// 분류(농산물 2/5)는 접고 펼 수 있음 — 처음엔 체크된 품목이 있는 분류만 펼침.
/// 사실만 보여 주고 판단은 사장님.
class RestockScreen extends StatefulWidget {
  const RestockScreen({super.key, this.backLabel = '홈', this.supplierId, this.itemIds, this.urgent = false, this.planId});
  final String backLabel;

  /// 상단 알림·홈 카드에서 열 때: 그 거래처를 고르고 넘어온 품목만 체크
  final String? supplierId;
  final List<String>? itemIds;

  /// 알림의 [긴급 발주] · 홈 '발주일 전에 떨어져요' 카드 (지금은 늘 긴급 발주 화면이라 표시용)
  final bool urgent;

  /// 정기 발주일 알림으로 열면 그 정기 발주의 품목 · 정한 수량
  final String? planId;

  @override
  State<RestockScreen> createState() => _RestockScreenState();
}

/// 품목 한 줄과 그 줄이 왜 들어 있는지: 긴급 runout · outside · wait · other(나머지 품목) / 정기 알림 low · enough
typedef _Row = ({Item item, String kind, DateTime? next});

class _RestockScreenState extends State<RestockScreen> {
  String _supplierId = '';
  OrderPlan? _plan; // 정기 발주일 알림으로 열었을 때만 (없으면 긴급 발주)
  final Map<String, bool> _checked = {}; // 품목ID → 문자에 넣을지
  final Set<String> _open = {}; // 펼친 분류 (처음엔 체크된 품목이 있는 분류만)
  final Map<String, TextEditingController> _qty = {}; // 품목ID → 요청 수량
  final _message = TextEditingController();
  bool _edited = false; // 문자 내용을 직접 고쳤으면 자동으로 덮어쓰지 않음
  bool _sending = false; // 문자 바로 보내는 중 (버튼 두 번 눌림 막기)
  Set<String>? _preset; // 알림·홈 카드에서 넘어온 품목 (거래처를 바꾸면 버림)

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    _preset = widget.itemIds?.toSet();
    _pickStart(s);
    _resetLines(s);
  }

  /// 처음 열 거래처: 넘어온 거래처(정기 발주일 알림이면 그 정기 발주까지) →
  /// 그냥 열면 급한 품목(같으면 부족 품목)이 가장 많은 거래처 → 첫 거래처
  void _pickStart(AppState s) {
    final want = s.suppliers.where((x) => x.id == widget.supplierId).firstOrNull;
    if (want != null) {
      _supplierId = want.id;
      _plan = want.orderPlans.where((p) => p.id == widget.planId).firstOrNull;
      return;
    }
    (Supplier, int, int)? best;
    for (final sup in s.suppliers) {
      final list = s.urgentOrderItems(sup);
      if (list.isEmpty) continue;
      final hot = list.where((e) => e.kind != 'wait').length;
      if (best == null || hot > best.$2 || (hot == best.$2 && list.length > best.$3)) best = (sup, hot, list.length);
    }
    _supplierId = best?.$1.id ?? s.suppliers.firstOrNull?.id ?? '';
  }

  Supplier? _supplier(AppState s) => s.suppliers.where((x) => x.id == _supplierId).firstOrNull;

  /// 보이는 품목. 긴급: 급한 품목 → 기다려도 되는 부족 품목 → 이 거래처의 나머지 품목(이름순)
  List<_Row> _rows(AppState s) {
    final sup = _supplier(s);
    if (sup == null) return const [];
    if (_plan case final p?) {
      final low = {for (final x in s.regularOrderItems(sup, p)) x.id};
      return [for (final x in s.planItems(sup, p)) (item: x, kind: low.contains(x.id) ? 'low' : 'enough', next: null)];
    }
    final hot = s.urgentOrderItems(sup);
    final seen = {for (final r in hot) r.item.id};
    final rest = [
      for (final x in s.items)
        if (x.supplierId == sup.id && !seen.contains(x.id)) x,
    ]..sort((a, b) => a.name.compareTo(b.name));
    return [...hot, for (final x in rest) (item: x, kind: 'other', next: null)];
  }

  /// 체크 · 수량 다시 채우기 (거래처가 바뀔 때)
  void _resetLines(AppState s) {
    for (final c in _qty.values) {
      c.dispose();
    }
    _qty.clear();
    _checked.clear();
    for (final r in _rows(s)) {
      final x = r.item;
      // 정기: 넘어온 품목 (없으면 부족 품목) / 긴급: 안전재고보다 적은 품목 전부 + 넘어온 품목
      _checked[x.id] = _plan != null ? (_preset?.contains(x.id) ?? _short(r)) : (_short(r) || (_preset?.contains(x.id) ?? false));
      // 정기: 정한 양 → 평소 발주량 … / 긴급: 평소 발주량(최근 10번 중 가장 많이 쓴 수량) → 안전재고 2배까지 → 포장 한 칸
      final q = _plan?.qty[x.id] ?? s.planDefaultQty(x);
      _qty[x.id] = TextEditingController(text: fmt(q).replaceAll(',', ''));
    }
    _open
      ..clear()
      ..addAll({for (final r in _rows(s)) if (_checked[r.item.id] == true) _category(r.item)});
    _edited = false;
    _rebuildMessage(s);
  }

  List<(Item, double)> _lines(AppState s) => [
    for (final r in _rows(s))
      if (_checked[r.item.id] == true && (double.tryParse(_qty[r.item.id]?.text ?? '') ?? 0) > 0)
        (r.item, double.parse(_qty[r.item.id]!.text)),
  ];

  void _rebuildMessage(AppState s) {
    if (_edited) return;
    _message.text = s.restockMessage(_supplier(s), _lines(s), urgent: _plan == null);
  }

  /// 거래처 바꾸기 (넘어온 품목 체크는 버림)
  void _switch(AppState s, VoidCallback change) => setState(() {
    change();
    _preset = null;
    _resetLines(s);
  });

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    _message.dispose();
    super.dispose();
  }

  String _digits(String phone) => phone.replaceAll(RegExp(r'[^0-9+]'), '');

  Future<void> _openSms(AppState s) async {
    final sup = _supplier(s);
    final lines = _lines(s);
    // 품목을 안 골라도 문자를 직접 썼으면 보낼 수 있음 (12/12)
    if (lines.isEmpty && (!_edited || _message.text.trim().isEmpty)) {
      toast(context, '발주할 품목을 체크하거나 문자 내용을 직접 써 주세요.');
      return;
    }
    final phone = _digits(sup?.phone ?? '');
    final text = _message.text;
    // 12/13: 문자 앱을 열지 않고 앱 안에서 바로 보냄 (안드로이드, 처음 한 번 문자 권한 허용). 못 보내면 아래처럼 문자 앱
    var direct = SmsResult.unsupported;
    if (phone.isNotEmpty && SmsService.canSendDirect) {
      if (_sending) return;
      setState(() => _sending = true);
      direct = await SmsService.send(phone, text);
      if (!mounted) return;
      setState(() => _sending = false);
      if (direct == SmsResult.sent || direct == SmsResult.pending) {
        final name = sup?.name ?? '거래처';
        final late = direct == SmsResult.pending ? ' (전송 확인이 늦어요. 문자 앱에서 확인해 주세요)' : '';
        if (lines.isEmpty) {
          toast(context, '$name에 문자를 보냈어요.$late 고른 품목이 없어서 입고 예정에는 안 남아요.');
          return;
        }
        s.saveRestock(sup, lines, text);
        _addOrder(s, sup, lines, sms: true);
        toast(context, _plan == null
            ? '$name에 긴급 발주 문자를 보냈어요.$late 답장을 받으면 홈에서 [확인됨]을 누르세요.'
            : '$name에 발주 문자를 보냈어요.$late 물건이 오면 [주문대로 입고]를 누르세요.');
        return;
      }
    }
    // sms: 주소는 query에 직접 인코딩 (공백이 +로 바뀌는 문제 방지)
    final uri = Uri(scheme: 'sms', path: phone, query: 'body=${Uri.encodeComponent(text)}');
    final ok = await launchUrl(uri);
    if (!mounted) return;
    if (!ok) {
      toast(context, '문자 앱을 열지 못했어요. 문자 내용을 길게 눌러 복사해 주세요.');
      return;
    }
    final why = direct == SmsResult.denied
        ? '문자 권한이 없어서 '
        : direct == SmsResult.failed
            ? '문자를 바로 보내지 못해서 '
            : '';
    if (lines.isEmpty) {
      toast(context, '$why문자 앱을 열었어요. 보내 주세요. (고른 품목이 없어서 입고 예정에는 안 남아요)');
      return;
    }
    s.saveRestock(sup, lines, text);
    _addOrder(s, sup, lines, sms: true);
    toast(context, _plan == null
        ? '$why문자 앱을 열었어요. 보내 주세요. 답장을 받으면 홈에서 [확인됨]을 누르세요.'
        : '$why문자 앱을 열었어요. 보내 주세요. 물건이 오면 입고 화면에서 [주문대로 입고]를 누르면 돼요.');
  }

  /// 전화로 주문했거나 문자 앱이 없을 때: 발주 내용만 입고 예정으로 저장
  void _recordOnly(AppState s) {
    final sup = _supplier(s);
    final lines = _lines(s);
    if (lines.isEmpty) {
      toast(context, '발주할 품목을 하나 이상 골라 주세요.');
      return;
    }
    s.saveRestock(sup, lines, _message.text);
    _addOrder(s, sup, lines, sms: false);
    toast(context, '${sup?.name ?? '발주'} 입고 예정으로 저장했어요. 물건이 오면 [주문대로 입고]를 누르세요.');
  }

  /// 12/13: 입고 예정에 긴급·정기 구분을 남김. 긴급 발주를 문자로 보냈으면 거래처 답장 전까지 '확인 전'
  /// (정기 발주는 요일이 미리 정해진 약속, 전화 주문은 통화로 확인했으니 바로 입고 예정)
  void _addOrder(AppState s, Supplier? sup, List<(Item, double)> lines, {required bool sms}) {
    final plan = _plan;
    s.addOrder(sup, lines,
        kind: plan == null ? '긴급' : '정기', planName: plan == null ? '' : AppState.orderPlanName(plan), confirmed: plan != null || !sms);
  }

  /// 안전재고보다 적은 품목 → 빨간 [부족] · 처음부터 체크
  /// (긴급: 발주일 전 소진 · 정기 발주에 없음 · 정기 발주 날까지 버팀(12/12 밤 추가) / 정기 알림: 안전재고 아래)
  static bool _short(_Row r) => r.kind == 'runout' || r.kind == 'outside' || r.kind == 'wait' || r.kind == 'low';

  static String _category(Item x) => x.category.trim().isEmpty ? '기타' : x.category.trim();

  /// 품목 종류별 묶음 (농산물 · 가공식품 …). 목록 순서 그대로라 급한 품목이 든 종류가 먼저
  static Map<String, List<_Row>> _groupsOf(List<_Row> rows) {
    final g = <String, List<_Row>>{};
    for (final r in rows) {
      (g[_category(r.item)] ??= []).add(r);
    }
    return g;
  }

  /// [−]/[+]: 포장 단위 칸에 맞춰 한 칸씩 (한 칸 아래로는 안 내려감, 빼려면 체크를 끔) — 정기 발주 창과 같음
  void _bump(AppState s, Item x, int dir) {
    final step = AppState.orderStep(x);
    final c = _qty[x.id]!;
    final cur = double.tryParse(c.text.trim().replaceAll(',', '')) ?? 0;
    final next = dir > 0 ? ((cur / step).floor() + 1) * step : ((cur / step).ceil() - 1) * step;
    setState(() {
      c.text = fmt(next < step ? step : next).replaceAll(',', '');
      _rebuildMessage(s);
    });
  }

  /// 분류 머리줄 (12/12 밤): [네모] 농산물 2/5 ⌄ — 네모 = 그 분류 전체 체크·해제(일부만이면 −), 나머지 = 접기·펴기
  Widget _groupRow(AppState s, String cat, List<_Row> list) {
    final n = list.where((r) => _checked[r.item.id] == true).length;
    final all = n == list.length;
    final value = all ? true : (n > 0 ? null : false);
    final open = _open.contains(cat);
    void tapAll() => setState(() {
          for (final r in list) {
            _checked[r.item.id] = !all;
          }
          _rebuildMessage(s);
        });
    return InkWell(
      key: ValueKey('group-$cat'),
      onTap: () => setState(() => open ? _open.remove(cat) : _open.add(cat)),
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          SizedBox(
            width: 34,
            height: 34,
            child: Checkbox(
              key: ValueKey('group-check-$cat'),
              value: value,
              tristate: value == null,
              activeColor: AppColors.blue,
              onChanged: (_) => tapAll(),
            ),
          ),
          const SizedBox(width: 4),
          Text(cat, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(width: 6),
          Text('$n/${list.length}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          const Spacer(),
          Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 22, color: AppColors.muted),
        ]),
      ),
    );
  }

  /// 품목 한 줄: 체크 · 이름(한 줄, 길면 …) / 그 아래 작은 줄 [부족] · 체크한 품목만 [−] 수량 [+]
  /// (12/12: 재고·평소 글자는 뺌 / 12/12 밤: 시세 글자 추가 / 12/13: 시세 글자 다시 뺌, 사용자 요청)
  Widget _itemRow(AppState s, _Row r) {
    final x = r.item;
    final on = _checked[x.id] ?? false;
    void toggle() => setState(() {
      _checked[x.id] = !on;
      _rebuildMessage(s);
    });
    const nameStyle = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.ink);
    return InkWell(
      onTap: toggle,
      child: Padding(
        padding: const EdgeInsets.only(left: 22, top: 2, bottom: 2),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              height: 34,
              child: Checkbox(value: on, activeColor: AppColors.blue, onChanged: (_) => toggle()),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(x.name, style: nameStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (_short(r))
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: AppColors.redBg, borderRadius: BorderRadius.circular(6)),
                      child: const Text('부족', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.red)),
                    ),
                  ),
              ]),
            ),
            if (on) ...[
              const SizedBox(width: 6),
              QtyStepper(
                itemId: x.id,
                controller: _qty[x.id]!,
                unit: x.unit,
                onStep: (d) => _bump(s, x, d),
                onChanged: () => setState(() => _rebuildMessage(s)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final sup = _supplier(s);
    final plan = _plan;
    final rows = _rows(s);
    return SubPage(
      backLabel: widget.backLabel,
      title: plan == null ? '긴급 발주' : '정기 발주',
      children: [
        const SizedBox(height: 14),
        if (s.suppliers.isEmpty) ...[
          const NoticeBox('등록된 거래처가 없어요.', type: NoticeType.warn),
        ] else ...[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (plan != null) ...[
                  SmallTitle('${sup?.name ?? ''} ${AppState.orderPlanName(plan)} 정기 발주'.trim()),
                  const SizedBox(height: 4),
                  if (sup != null) SubText('거래처 ${sup.name}${sup.phone.trim().isEmpty ? ' (전화번호 없음)' : ' · ${sup.phone}'}'),
                ] else ...[
                  LabeledDropdown(
                    label: '거래처',
                    value: _supplierId,
                    options: [for (final x in s.suppliers) (x.id, x.phone.isEmpty ? '${x.name} (번호 없음)' : '${x.name} · ${x.phone}')],
                    onChanged: (v) => _switch(s, () => _supplierId = v),
                  ),
                  if (sup != null && sup.phone.trim().isEmpty) const SubText('전화번호 없음'),
                ],
                const SmallTitle('발주 품목'),
                // 12/12 밤: 목록 위·아래 설명 글은 뺌 (품목이 하나도 없을 때 안내만)
                if (rows.isEmpty) const SubText('이 거래처에서 받는 품목이 아직 없어요. 문자에 바로 써 주세요.'),
                // 분류별로 묶어 접고 펴기 · 네모로 분류 전체 고르기
                for (final MapEntry(key: cat, value: list) in _groupsOf(rows).entries) ...[
                  _groupRow(s, cat, list),
                  if (_open.contains(cat)) for (final r in list) _itemRow(s, r),
                ],
              ],
            ),
          ),
          if (sup != null) ...[
            const SectionTitle('문자 내용'),
            AppCard(
              child: TextField(
                controller: _message,
                maxLines: null,
                minLines: 5,
                decoration: fieldDecoration(),
                style: const TextStyle(fontSize: 13, height: 1.5),
                onChanged: (_) => _edited = true,
              ),
            ),
            if (_edited)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setState(() {
                    _edited = false;
                    _rebuildMessage(s);
                  }),
                  child: const Text('초안 다시 만들기', style: TextStyle(fontSize: 12)),
                ),
              ),
            const SizedBox(height: 10),
            AppButton(label: _sending ? '문자 보내는 중…' : '발주 문자 보내기', full: true, onPressed: _sending ? null : () => _openSms(s)),
            const SizedBox(height: 8),
            AppButton(label: '문자 없이 발주 기록만 (전화 주문)', secondary: true, full: true, onPressed: () => _recordOnly(s)),
          ],
        ],
      ],
    );
  }
}
