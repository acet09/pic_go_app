import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'account_screen.dart' show AccountScreen;
import 'home_store.dart';
import 'setup_card.dart';

/// 홈 화면: 매장 카드 + 카드 하나.
/// 초기 등록(① 거래처 → ② 재고 품목 → ③ 메뉴) 전에는 등록 카드, 다 끝내면 '우리 가게' 카드(품목·메뉴·거래처).
/// (12/11: 날짜·기온, 주요 업무, 원가, 자주 쓰는 메뉴, 재고 부족 알림, 최근 업무 기록, 관리 및 조회를 뺌)
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 상단 매장 카드: 날짜 + 식당 이름 + 오늘 확인할 것. 누르면 회원정보 수정
          const _StoreCard(),
          const SizedBox(height: 14),
          if (s.storeLoading)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (s.setupComplete)
            const HomeStoreCard()
          else
            const SetupCard(),
        ],
      ),
    );
  }
}

/// 홈 상단 매장 카드: 오늘 날짜 + 식당 이름 + 오늘 확인할 것(재고 부족·입고 예정·품절 임박). 누르면 회원정보 수정
/// (12/11: 사장님 이름·프로필 사진을 빼고 식당 이름 중심으로 바꿈)
class _StoreCard extends StatelessWidget {
  const _StoreCard();

  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final storeName = (s.member?.storeName ?? '').trim();
    final now = DateTime.now();
    final date = '${now.month}월 ${now.day}일 ${_weekdays[now.weekday - 1]}요일';

    final chips = <(IconData, String)>[
      if (!s.setupComplete)
        (Icons.flag_rounded, '초기 등록 ${s.setupDoneCount}/3')
      else ...[
        (Icons.warning_amber_rounded, '재고 부족 ${s.lowItems.length}'),
        (Icons.local_shipping_rounded, '입고 예정 ${s.expectedDeliveries.length}'),
        (Icons.restaurant_menu_rounded, '품절 임박 ${s.soonOutMenuCount}'),
      ],
    ];

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.blue, Color(0xFF5B8DFF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: AppColors.blue.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountScreen())),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(date, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xCCFFFFFF))),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.storefront_rounded, color: Colors.white, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(storeName.isEmpty ? '우리 가게' : storeName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: Colors.white)),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: Color(0xCCFFFFFF)),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (icon, label) in chips)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(icon, size: 14, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                        ]),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
