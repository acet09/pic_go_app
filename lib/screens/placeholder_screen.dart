import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';

/// 아직 구현하지 않은 탭의 본문. 다음 단계에서 실제 화면으로 바꾼다.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({super.key, required this.title, required this.icon, required this.description});
  final String title;
  final String icon;
  final String description;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: AppColors.ink)),
            const SizedBox(height: 18),
            AppCard(
              child: Row(
                children: [
                  AppIcon(icon, size: 28, color: AppColors.blue),
                  const SizedBox(width: 14),
                  Expanded(child: Text(description, style: const TextStyle(fontSize: 12, color: AppColors.muted))),
                ],
              ),
            ),
          ],
        ),
      );
}

/// 설정·통계처럼 새 페이지로 여는 화면의 임시 버전 (뒤로가기 포함)
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
        ),
        body: PlaceholderScreen(title: title, icon: 'settings', description: '다음 단계에서 HTML 시안의 이 화면을 구현합니다.'),
      );
}
