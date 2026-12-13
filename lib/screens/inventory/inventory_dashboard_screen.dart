// 재고 대시보드: 팀원이 만든 InventoryDashboardPage(화면)에 앱의 실제 데이터를 연결
// - 현재 재고: 품목(보관 방식·규격·최근입고일·현재 재고), 기준량 = 마지막 입고량
// - 입·출고 기록: 재고이력 (입고 / POS 판매·폐기·추가소모 등 출고)
// - 그래프 금액(만원): 재고이력 수량 × 품목 매입 단가(Item.unitCost, 명세표 단가로 갱신)
//   재고이력이 없는 지난 날은 시연 데이터의 날짜별 금액 요약(AppState.dailySummary)으로 채움

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/item.dart';
import '../../state/app_state.dart';
import 'inventory_dashboard_page.dart';

class InventoryDashboardScreen extends StatelessWidget {
  const InventoryDashboardScreen(
      {super.key, this.title = '재고 대시보드', this.extraSections = const [], this.showBack = true, this.showHistory = true});

  /// false면 입·출고 기록 표를 숨김 (12/13: 통계 기록은 판매·입고 탭에서 검색과 함께 보여 줌)
  final bool showHistory;

  /// false면 '← 돌아가기'를 숨김 (통계 기록의 탭 안에 넣을 때: 돌아가기는 탭 위에 있음)
  final bool showBack;

  /// 통계 기록 화면(ReportScreen)에서 '통계 기록'으로 씀
  final String title;

  /// 입·출고 기록 아래에 붙일 칸 (거래처별 입고, POS 판매 등)
  final List<Widget> extraSections;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daily = buildDailyFlows(s.items, s.history, s.dailySummary);
    final first = daily.keys.isEmpty ? null : daily.keys.reduce((a, b) => a < b ? a : b);
    return InventoryDashboardPage(
      // 화면 다시 그릴 때 기간·필터 선택이 초기화되지 않게 같은 키 유지
      key: const ValueKey('inventory-dashboard'),
      today: today,
      items: [for (final x in s.items) stockItemOf(x, s.history)],
      title: title,
      // 현재 재고는 재고 탭 '재고 목록'으로 옮김 → 여기서는 그래프·입출고 기록·통계만
      showStock: false,
      showHistory: showHistory,
      extraSections: extraSections,
      onBack: showBack ? () => Navigator.pop(context) : null,
      history: [
        // 12/13: 60건 제한 없앰 — 대시보드 표가 6줄 칸 안에서 20줄씩 나눠 그림 (11월 2일 기록까지)
        for (final h in s.history.where((h) => h.delta != 0))
          if (s.itemById(h.itemId) case final x?)
            StockHistory(
              date: h.time,
              type: h.delta > 0 ? FlowType.inbound : FlowType.outbound,
              name: x.name,
              amount: h.delta.abs(),
              left: h.after,
              unitLabel: x.unit,
              won: h.delta.abs() * (x.unitCost ?? 0) / 10000, // 많이 쓴 품목 순서용 (12/13)
            ),
      ],
      // 기록이 시작된 날부터는 0도 표시, 그 전은 '-'
      dailyLoader: (d) {
        final k = _key(d);
        return daily[k] ?? (first != null && k >= first ? DailyFlow.zero : null);
      },
      // 품목 추가는 재고 탭 재고 관리에만 둠
    );
  }

  static int _key(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

  /// 품목 → 대시보드 카드. 기준량은 마지막 입고량 (없으면 안전재고의 2배, 지금 재고보다 작으면 지금 재고)
  static StockItem stockItemOf(Item x, List<HistoryEntry> history) {
    double? lastIn;
    for (final h in history) {
      if (h.itemId == x.id && h.kind == '입고' && h.delta > 0) {
        lastIn = h.delta;
        break; // 재고이력은 최신순
      }
    }
    var base = lastIn ?? x.safe * 2;
    if (base < x.qty) base = x.qty;
    return StockItem(
      name: x.name,
      category: const {'냉장', '냉동', '상온'}.contains(x.storage) ? x.storage : '기타',
      unit: x.description.isEmpty ? x.unit : x.description,
      inDate: DateTime.tryParse(x.lastReceived) ?? DateTime(2000),
      current: x.qty,
      base: base,
      unitLabel: x.unit,
    );
  }

  /// 날짜(yyyymmdd) → 그날 금액(만원): 입고 / 판매 사용(POS) / 폐기 / 파손·추가소모
  /// 재고이력이 있는 날은 재고이력으로 계산, 없는 날은 [summary](시연 데이터 요약) 값
  static Map<int, DailyFlow> buildDailyFlows(List<Item> items, List<HistoryEntry> history, [Map<String, List<double>> summary = const {}]) {
    final cost = {for (final x in items) x.id: x.unitCost ?? 0};
    final out = <int, DailyFlow>{};
    final fromHistory = <int>{};
    for (final h in history) {
      if (h.delta == 0) continue;
      final won = h.delta.abs() * (cost[h.itemId] ?? 0) / 10000; // 만원
      if (won == 0) continue;
      final f = switch (h.kind) {
        '입고' when h.delta > 0 => DailyFlow(inbound: won, sales: 0, waste: 0, broken: 0),
        '판매' => DailyFlow(inbound: 0, sales: won, waste: 0, broken: 0),
        '폐기' => DailyFlow(inbound: 0, sales: 0, waste: won, broken: 0),
        _ when h.delta < 0 => DailyFlow(inbound: 0, sales: 0, waste: 0, broken: won), // 추가소모·파손·보정 등
        _ => null,
      };
      if (f == null) continue;
      final k = _key(h.time);
      fromHistory.add(k);
      out[k] = (out[k] ?? DailyFlow.zero) + f;
    }
    summary.forEach((key, v) {
      final k = int.tryParse(key);
      if (k == null || fromHistory.contains(k)) return;
      out[k] = DailyFlow(inbound: v[0], sales: v[1], waste: v[2], broken: v[3]);
    });
    return out;
  }
}
