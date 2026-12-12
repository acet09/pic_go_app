import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 발주 수량 칸 (정기 발주 창 · 긴급 발주 화면 같이 씀): [−] 숫자(단위) [+]. 숫자를 누르면 바로 입력
/// 키: qty-{품목ID} · qty-minus-{품목ID} · qty-plus-{품목ID}
class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.itemId, required this.controller, required this.unit, required this.onStep, required this.onChanged});
  final String itemId;
  final TextEditingController controller;
  final String unit;
  final void Function(int dir) onStep;
  final VoidCallback onChanged;

  Widget _btn(String key, IconData icon, String label, int dir) => Semantics(
        button: true,
        label: label,
        child: InkWell(
          key: ValueKey('$key-$itemId'),
          onTap: () => onStep(dir),
          child: SizedBox(width: 30, height: 34, child: Icon(icon, size: 16, color: AppColors.blue)),
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _btn('qty-minus', Icons.remove, '수량 줄이기', -1),
          Container(
            width: 70,
            height: 34,
            decoration: const BoxDecoration(
              border: Border.symmetric(vertical: BorderSide(color: AppColors.border)),
            ),
            child: TextField(
              key: ValueKey('qty-$itemId'),
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink),
              onChanged: (_) => onChanged(),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
                suffixText: unit,
                suffixStyle: const TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
            ),
          ),
          _btn('qty-plus', Icons.add, '수량 늘리기', 1),
        ]),
      );
}
