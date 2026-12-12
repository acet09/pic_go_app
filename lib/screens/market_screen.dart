import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/form_parts.dart';
import '../widgets/market_price.dart';
import 'settings_screen.dart' show SubPage;

/// 도매 시세: 우리 매장 품목 중 공공 도매 시세가 있는 것만 모아 보는 화면.
/// 가격과 등락만 보여 준다 (예측·주문량 권유 없음: 판단은 사장님).
/// 12/12 밤: 일별 시세가 있으면 맨 위에 '시세 흐름' 그래프 카드 (발주 화면에서 옮겨 옴).
/// 발주 화면의 시세 글자(▲14%)를 눌러 오면 그 품목이 맨 위.
class MarketScreen extends StatelessWidget {
  const MarketScreen({super.key, this.backLabel = '홈', this.focusItemId});
  final String backLabel;

  /// 맨 위에 보여 줄 품목 (발주 화면에서 누른 품목)
  final String? focusItemId;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final none = s.marketItems.isEmpty && !s.marketLoading;
    return SubPage(backLabel: backLabel, title: '도매 시세', children: [
      const SubText('우리 매장 품목 중 공공 도매 시세가 있는 품목이에요. 가격과 오르내림만 보여 드려요.'),
      if (s.trendItems.isNotEmpty) PriceTrendCard(firstItemId: focusItemId),
      const MarketPriceCard(),
      if (none && s.marketError == null) ...[
        const SizedBox(height: 12),
        const NoticeBox('시세가 있는 품목이 없어요. 공공 시세는 채소·과일·곡물·수산물 같은 원물만 있고, 가공식품·유제품·육류는 없어요.'),
      ],
      if (none && s.marketError != null) ...[
        const SizedBox(height: 12),
        AppButtonRetry(onTap: () => s.loadMarket(force: true)),
      ],
    ]);
  }
}

/// 시세를 못 받았을 때 [다시 불러오기]
class AppButtonRetry extends StatelessWidget {
  const AppButtonRetry({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton(onPressed: onTap, child: const Text('다시 불러오기', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
      );
}
