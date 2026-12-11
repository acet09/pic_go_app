import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/profile_icons.dart';
import 'account_screen.dart' show ProfilePhotoScreen;
import 'home_store.dart';
import 'setup_card.dart';

/// 홈 화면: 프로필 카드 + 카드 하나.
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
          // 상단 프로필 카드: 사진/아이콘 + OOO 사장님 + 업체명. 누르면 프로필 사진/아이콘 고르기 (회원정보는 설정에서)
          _ProfileCard(
            ownerName: s.member?.ownerName ?? '',
            storeName: s.member?.storeName ?? '',
            icon: s.member?.profileIcon ?? 'store',
            imagePath: s.profileImagePath,
          ),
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

/// 홈 상단 프로필 카드 (사진/아이콘 + 사장님 이름 + 업체명). 누르면 회원정보 수정
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.ownerName, required this.storeName, required this.icon, this.imagePath});
  final String ownerName;
  final String storeName;
  final String icon;
  final String? imagePath;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: Ink(
          // 파란 그라데이션 카드 (연한 배경 위에서 눈에 띄게)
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
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfilePhotoScreen())),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
              child: Row(
                children: [
                  ProfileAvatar(icon: icon, imagePath: imagePath, size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('안녕하세요,', style: TextStyle(fontSize: 12, color: Color(0xDDFFFFFF))),
                        const SizedBox(height: 2),
                        Text(ownerName.trim().isEmpty ? '사장님' : '${ownerName.trim()} 사장님',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: Colors.white)),
                        if (storeName.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(storeName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: Color(0xDDFFFFFF))),
                        ],
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white),
                ],
              ),
            ),
          ),
        ),
      );
}
