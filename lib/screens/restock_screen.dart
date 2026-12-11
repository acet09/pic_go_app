import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/business.dart';
import '../models/item.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/market_price.dart';
import 'settings_screen.dart' show SubPage;

/// 발주: 부족 품목을 거래처별로 묶어 문자 초안 → [발주 문자 보내기] (앱이 직접 보내지 않음) → 입고 예정으로 저장
/// 물건이 오면 입고 화면에서 [주문대로 입고] 한 번으로 끝난다.
/// 수량 기본값 = 평소 발주량 (기록이 없으면 안전재고 2배까지).
/// 품목 옆 ▲/▼ 배지 = 가락시장 시세가 3일 연속 오름/내림 (사실만 보여 주고 판단은 사장님).
class RestockScreen extends StatefulWidget {
  const RestockScreen({super.key, this.backLabel = '홈'});
  final String backLabel;

  @override
  State<RestockScreen> createState() => _RestockScreenState();
}

class _RestockScreenState extends State<RestockScreen> {
  String _supplierId = '';
  final Map<String, bool> _checked = {}; // 품목ID → 문자에 넣을지
  final Map<String, TextEditingController> _qty = {}; // 품목ID → 요청 수량
  final _message = TextEditingController();
  bool _edited = false; // 문자 내용을 직접 고쳤으면 자동으로 덮어쓰지 않음

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    // 부족 품목이 가장 많이 연결된 거래처를 기본 선택
    final count = <String, int>{};
    for (final x in s.lowItems) {
      final sup = s.supplierOfItem(x.id);
      if (sup != null) count[sup.id] = (count[sup.id] ?? 0) + 1;
    }
    final best = count.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    _supplierId = best.isNotEmpty ? best.first.key : (s.suppliers.isNotEmpty ? s.suppliers.first.id : '');
    _resetLines(s);
  }

  /// 선택한 거래처 품목(연결 정보가 없으면 모든 부족 품목)을 체크
  void _resetLines(AppState s) {
    for (final c in _qty.values) {
      c.dispose();
    }
    _qty.clear();
    _checked.clear();
    for (final x in s.lowItems) {
      final sup = s.supplierOfItem(x.id);
      _checked[x.id] = sup == null || sup.id == _supplierId;
      // 평소 발주량(최근 10번 중 가장 많이 쓴 수량), 기록이 없으면 안전재고 2배까지
      _qty[x.id] = TextEditingController(text: fmt(s.usualOrderQty(x) ?? s.restockQty(x)).replaceAll(',', ''));
    }
    _edited = false;
    _rebuildMessage(s);
  }

  Supplier? _supplier(AppState s) {
    for (final x in s.suppliers) {
      if (x.id == _supplierId) return x;
    }
    return null;
  }

  List<(Item, double)> _lines(AppState s) => [
        for (final x in s.lowItems)
          if (_checked[x.id] == true && (double.tryParse(_qty[x.id]?.text ?? '') ?? 0) > 0) (x, double.parse(_qty[x.id]!.text)),
      ];

  void _rebuildMessage(AppState s) {
    if (_edited) return;
    _message.text = s.restockMessage(_supplier(s), _lines(s));
  }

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
    if (lines.isEmpty) {
      toast(context, '발주할 품목을 하나 이상 골라 주세요.');
      return;
    }
    final phone = _digits(sup?.phone ?? '');
    // sms: 주소는 query에 직접 인코딩 (공백이 +로 바뀌는 문제 방지)
    final uri = Uri(scheme: 'sms', path: phone, query: 'body=${Uri.encodeComponent(_message.text)}');
    final ok = await launchUrl(uri);
    if (!mounted) return;
    if (!ok) {
      toast(context, '문자 앱을 열지 못했어요. 문자 내용을 길게 눌러 복사해 주세요.');
      return;
    }
    s.saveRestock(sup, lines, _message.text);
    s.addOrder(sup, lines);
    toast(context, '문자 앱을 열었어요. 보내 주세요. 물건이 오면 입고 화면에서 [주문대로 입고]를 누르면 돼요.');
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
    s.addOrder(sup, lines);
    toast(context, '${sup?.name ?? '발주'} 입고 예정으로 저장했어요. 물건이 오면 [주문대로 입고]를 누르세요.');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final low = s.lowItems;
    final sup = _supplier(s);
    return SubPage(backLabel: widget.backLabel, title: '발주하기', children: [
      const SizedBox(height: 14),
      if (low.isEmpty) ...[
        const NoticeBox('안전재고보다 적은 품목이 없어요.', type: NoticeType.success),
        // 부족하지 않아도 시세는 볼 수 있게 (미리 살지는 사장님이 판단)
        const PriceTrendCard(),
      ] else ...[
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (s.suppliers.isEmpty)
              const NoticeBox('등록된 거래처가 없어요.', type: NoticeType.warn)
            else
              LabeledDropdown(
                label: '거래처',
                value: _supplierId,
                options: [for (final x in s.suppliers) (x.id, x.phone.isEmpty ? '${x.name} (번호 없음)' : '${x.name} · ${x.phone}')],
                onChanged: (v) => setState(() {
                  _supplierId = v;
                  _resetLines(s);
                }),
              ),
            if (sup != null && sup.phone.trim().isEmpty)
              const SubText('전화번호 없음'),
            const SmallTitle('발주 품목'),
            const SubText('수량은 평소 발주량 (처음엔 안전재고 2배까지)'),
            for (final x in low)
              Row(children: [
                Checkbox(
                  value: _checked[x.id] ?? false,
                  onChanged: (v) => setState(() {
                    _checked[x.id] = v ?? false;
                    _rebuildMessage(s);
                  }),
                ),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(x.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    // 다른 거래처 품목일 때만 거래처 이름
                    SubText('재고 ${fmt(x.qty)} / ${fmt(x.safe)}${x.unit}'
                        '${switch (s.supplierOfItem(x.id)) { final o? when o.id != _supplierId => ' · ${o.name}', _ => '' }}'),
                  ]),
                ),
                // 시세 3일 연속 오름·내림 (아니면 안 보임)
                TrendBadge(s.trendOf(x)),
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: _qty[x.id],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    textAlign: TextAlign.right,
                    decoration: fieldDecoration(hint: '0').copyWith(suffixText: x.unit),
                    style: const TextStyle(fontSize: 13),
                    onChanged: (_) => setState(() => _rebuildMessage(s)),
                  ),
                ),
              ]),
          ]),
        ),
        // 우리 품목의 최근 시세 흐름 (부족하지 않은 품목도 포함). 일별 시세가 없으면 예전 도매 시세 카드
        const PriceTrendCard(),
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
        AppButton(label: '발주 문자 보내기', full: true, onPressed: () => _openSms(s)),
        const SizedBox(height: 8),
        AppButton(label: '문자 없이 발주 기록만 (전화 주문)', secondary: true, full: true, onPressed: () => _recordOnly(s)),
      ],
    ]);
  }
}
