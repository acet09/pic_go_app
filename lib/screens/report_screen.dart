import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'cost_screen.dart' show CostBody;
import 'inventory/inventory_dashboard_screen.dart';

/// 통계 기록: 탭 3개로 나눠 본다
/// - 재고 흐름: 요약 · 주간/월간 그래프 · 입·출고 기록 (팀원 대시보드 InventoryDashboardScreen 그대로)
/// - 판매·입고: 입고 요약 · 거래처별 입고 내역 · POS 판매 · 입고 검수 결과
/// - 가격·시세: 단가가 바뀐 품목 · 메뉴별 원가·마진율 · 공공 도매 시세 (CostBody)
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, this.initialTab = tabFlow});

  static const tabFlow = 0;
  static const tabSales = 1;
  static const tabPrice = 2;
  static const tabLabels = ['재고 흐름', '판매·입고', '가격·시세'];

  /// 처음에 열 탭 (홈 '오늘 판매' → 판매·입고, '메뉴 원가' → 가격·시세)
  final int initialTab;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  late int _tab = widget.initialTab.clamp(0, ReportScreen.tabLabels.length - 1);

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.pageBg,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                BackLink('돌아가기', onTap: () => Navigator.pop(context)),
                const ScreenTitle('통계 기록'),
                const SizedBox(height: 12),
                _ReportTabs(index: _tab, onChanged: (i) => setState(() => _tab = i)),
              ]),
            ),
            // 탭을 옮겨도 그래프의 주간/월간 선택 등이 남도록 세 탭을 모두 살려 둠
            Expanded(
              child: IndexedStack(index: _tab, children: const [
                InventoryDashboardScreen(title: '재고 흐름', showBack: false),
                ScreenScroll(children: [_SalesIntakeTab()]),
                ScreenScroll(children: [CostBody()]),
              ]),
            ),
          ]),
        ),
      );
}

/// 탭 선택 줄: [재고 흐름][판매·입고][가격·시세]
class _ReportTabs extends StatelessWidget {
  const _ReportTabs({required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          for (final (i, label) in ReportScreen.tabLabels.indexed)
            Expanded(
              child: Material(
                color: i == index ? AppColors.blue : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onChanged(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: i == index ? Colors.white : AppColors.muted),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// '판매·입고' 탭: 입고 요약 · 거래처별 입고 내역(무엇이 들어왔는지) · POS 판매 · 입고 검수 결과
class _SalesIntakeTab extends StatelessWidget {
  const _SalesIntakeTab();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.receipt;
    // 마지막으로 검수한 명세표의 품목들 (품목 수는 명세표마다 다름)
    // 명세서로 한 번에 입고한 줄은 재고 단위(g)로 들고 있어서 "10kg / 9kg"처럼 (12/12)
    final rows = [
      for (final l in r.activeLines)
        (
          s.itemById(l.itemId ?? '')?.name ?? l.name,
          l.expected,
          l.actual,
          l.stockMode ? '${AppState.lineQtyText(l, l.expected)} / ${AppState.lineQtyText(l, l.actual)}' : '${l.expected} / ${l.actual}${l.unitText}',
        ),
    ];
    // 저장된 입고 기록 기준 통계 (앱을 껐다 켜도 유지)
    final intakes = s.intakes;
    final mismatchIntakes = intakes.where((x) => x.mismatchCount > 0).length;
    final timed = intakes.where((x) => x.seconds > 0).toList();
    final avgSec = timed.isEmpty ? 0 : timed.fold<int>(0, (a, x) => a + x.seconds) ~/ timed.length;
    // 거래처별: (입고 건수, 불일치 건수, 최근 불일치 내용, 덤 받은 품목)
    final bySupplier = <String, (int, int, List<String>, List<String>)>{};
    for (final x in intakes) {
      final key = x.supplier.isEmpty ? '거래처 없음' : x.supplier;
      final cur = bySupplier[key] ?? (0, 0, <String>[], <String>[]);
      bySupplier[key] = (cur.$1 + 1, cur.$2 + (x.mismatchCount > 0 ? 1 : 0), [...cur.$3, ...x.shortages], [...cur.$4, ...x.freeItems]);
    }
    final supplierRows = bySupplier.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    // POS 판매: 오늘 주문이 있으면 오늘, 없으면 최근 7일 (메뉴, 홀, 배달)
    final (saleLabel, saleRows) = s.posSales();
    final sales = [...saleRows]..sort((a, b) => (b.$2 + b.$3).compareTo(a.$2 + a.$3));

    // 거래처별로 가장 최근 입고 날에 들어온 품목 (재고이력의 '입고 승인 · 거래처 (번호)' 기록)
    List<String> receivedItems(String supplier) {
      final recs = intakes.where((x) => (x.supplier.isEmpty ? '거래처 없음' : x.supplier) == supplier).toList()
        ..sort((a, b) => b.time.compareTo(a.time));
      if (recs.isEmpty || supplier == '거래처 없음') return const [];
      final t = recs.first.time;
      bool sameDay(DateTime a) => a.year == t.year && a.month == t.month && a.day == t.day;
      final sum = <String, double>{};
      for (final h in s.history) {
        if (h.kind == '입고' && h.delta > 0 && h.reason.contains('· $supplier (') && sameDay(h.time)) {
          sum[h.itemId] = (sum[h.itemId] ?? 0) + h.delta;
        }
      }
      return [for (final e in sum.entries) '${s.itemById(e.key)?.name ?? e.key} +${fmt(e.value)}${s.itemById(e.key)?.unit ?? ''}'];
    }

    String dateOf(String supplier) {
      final recs = intakes.where((x) => (x.supplier.isEmpty ? '거래처 없음' : x.supplier) == supplier).toList()
        ..sort((a, b) => b.time.compareTo(a.time));
      if (recs.isEmpty) return '';
      final t = recs.first.time;
      return '${t.month}/${t.day}';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: StatBox(label: '입고 승인', value: StatValue('${intakes.length}', '건'))),
        const SizedBox(width: 9),
        Expanded(child: StatBox(label: '입고 불일치', value: StatValue('$mismatchIntakes', '건'))),
        const SizedBox(width: 9),
        Expanded(child: StatBox(label: '오늘 POS 주문', value: StatValue('${s.todayPosOrders}', '건'))),
      ]),

      // 거래처별 입고 내역: 무엇이 들어왔는지 + 불일치 (저장된 입고 기록)
      const SectionTitle('거래처별 입고 내역'),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (supplierRows.isEmpty)
            const SubText('입고 기록이 없어요.')
          else
            for (final (i, e) in supplierRows.indexed) ...[
              if (i > 0) const HLine(),
              Row(children: [
                Expanded(child: Text(e.key, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                Text('입고 ${e.value.$1}건 · 불일치 ${e.value.$2}건',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: e.value.$2 > 0 ? AppColors.red : AppColors.teal)),
              ]),
              if (receivedItems(e.key).isNotEmpty)
                SubText('최근 입고(${dateOf(e.key)}): ${receivedItems(e.key).join(', ')}'),
              if (e.value.$3.isNotEmpty) SubText('최근 불일치: ${e.value.$3.take(3).join(', ')}'),
              if (e.value.$4.isNotEmpty) SubText('덤·서비스 ${e.value.$4.length}회: ${e.value.$4.take(3).join(', ')}'),
            ],
          if (timed.isNotEmpty) ...[
            const HLine(),
            SubText('입고 1건 평균 처리 시간: ${avgSec ~/ 60}분 ${avgSec % 60}초 (${timed.length}건 기준)'),
          ],
        ]),
      ),

      // POS 판매 (실시간 차감된 주문 기준)
      SectionTitle('POS 판매 · $saleLabel'),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: sales.isEmpty
            ? const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: SubText('POS 주문 기록이 없어요.'))
            : Column(children: [
                for (final (i, (name, hall, del)) in sales.indexed)
                  TxRow(
                    showDivider: i < sales.length - 1,
                    left: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    right: Text('${hall + del}개 (홀 $hall · 배달 $del)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
              ]),
      ),

      // 입고 검수 결과
      const SectionTitle('입고 검수 결과 (마지막 명세표)'),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [_Key('명세표', Color(0xFF9AA9BD)), SizedBox(width: 14), _Key('실물 확인', Color(0xFF3972E9))]),
          if (!s.receiptApproved)
            const Padding(padding: EdgeInsets.only(top: 14), child: SubText('기록 없음'))
          else
            for (final (name, exp, act, label) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  SizedBox(width: 52, child: Text(name, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
                  Expanded(
                    child: Column(children: [
                      _Track(ratio: _ratio(exp, exp, act), color: const Color(0xFF9AA9BD)),
                      const SizedBox(height: 5),
                      _Track(ratio: _ratio(act, exp, act), color: const Color(0xFF3972E9)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF8492A6))),
                ]),
              ),
        ]),
      ),

      ]);
  }

  static double _ratio(int v, int a, int b) {
    final m = [a, b, 1].reduce((x, y) => x > y ? x : y);
    return v <= 0 ? 0 : v / m;
  }
}

class _Key extends StatelessWidget {
  const _Key(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF728096))),
      ]);
}

class _Track extends StatelessWidget {
  const _Track({required this.ratio, required this.color});
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(
          value: ratio.clamp(0.0, 1.0),
          minHeight: 8,
          backgroundColor: const Color(0xFFEDF2F9),
          valueColor: AlwaysStoppedAnimation(color),
        ),
      );
}
