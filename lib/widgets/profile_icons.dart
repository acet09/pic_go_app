import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 홈 프로필 카드에서 고를 수 있는 아이콘 목록 (키, 이름, 아이콘)
const profileIcons = <(String, String, IconData)>[
  ('store', '가게', Icons.storefront_rounded),
  ('restaurant', '식당', Icons.restaurant_rounded),
  ('cafe', '카페', Icons.local_cafe_rounded),
  ('noodle', '면 요리', Icons.ramen_dining_rounded),
  ('burger', '햄버거', Icons.lunch_dining_rounded),
  ('pizza', '피자', Icons.local_pizza_rounded),
  ('bakery', '베이커리', Icons.bakery_dining_rounded),
  ('person', '사람', Icons.person_rounded),
];

IconData profileIconData(String key) {
  for (final (k, _, icon) in profileIcons) {
    if (k == key) return icon;
  }
  return Icons.storefront_rounded;
}

/// 동그란 프로필: 갤러리 사진이 있으면 사진, 없으면 고른 아이콘
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.icon, this.imagePath, this.size = 52});
  final String icon;
  final String? imagePath;
  final double size;

  @override
  Widget build(BuildContext context) {
    final path = imagePath;
    final hasImage = path != null && File(path).existsSync();
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: hasImage
          ? Image.file(File(path), width: size, height: size, fit: BoxFit.cover)
          : Icon(profileIconData(icon), size: size * 0.54, color: AppColors.blue),
    );
  }
}
