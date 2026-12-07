import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart' show toast;
import 'item_add_screen.dart';
import 'menu_screens.dart';
import 'settings_screen.dart' show SuppliersScreen, SubPage;

/// 초기 등록 안내 카드: ① 거래처 → ② 바코드(재고 품목) → ③ 메뉴
/// 로그인 후 홈 맨 위에 보이고, 세 단계를 다 끝내면 사라진다 (설정 > 초기 등록에서 다시 볼 수 있음).
/// 단계마다 [등록하기](기존 등록 화면)와 [예시로 채우기](시연용 더미 데이터)가 있다.
class SetupCard extends StatelessWidget {
  const SetupCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final steps = <_Step>[
      _Step(
        title: '거래처',
        hint: '발주 문자를 보낼 거래처 이름·전화번호',
        done: s.setupSuppliersDone,
        status: '${s.suppliers.length}곳 등록됨',
        page: () => const SuppliersScreen(),
        sample: s.fillSampleSuppliers,
      ),
      _Step(
        title: '바코드',
        hint: '재고 품목마다 바코드·현재 재고·안전재고',
        done: s.setupBarcodesDone,
        status: '품목 ${s.items.length}개 · 바코드 ${s.barcodes.length}개',
        page: () => const ItemAddScreen(backLabel: '홈'),
        sample: s.fillSampleBarcodes,
      ),
      _Step(
        title: '메뉴',
        hint: '가게에서 파는 메뉴와 레시피 (판매하면 재고 자동 차감)',
        done: s.setupMenusDone,
        status: '메뉴 ${s.menus.length}개 등록됨',
        page: () => const MenuListScreen(),
        sample: s.fillSampleMenus,
      ),
    ];
    final current = steps.indexWhere((e) => !e.done); // 지금 할 단계 (-1이면 모두 완료)

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(
              child: Text('우리 가게 정보를 등록해 주세요',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
            ),
            AppBadge('${s.setupDoneCount}/3 완료', type: s.setupComplete ? BadgeType.green : BadgeType.blue),
          ]),
          const SizedBox(height: 4),
          Text(
            s.setupComplete
                ? '등록이 끝났어요. 이제 판매하면 재고가 자동으로 빠지고, 부족하면 알려 드려요.'
                : '순서대로 등록하면 판매할 때 재고가 자동으로 빠져요.',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++)
            _StepRow(
              no: i + 1,
              step: steps[i],
              locked: !steps[i].done && current != -1 && i > current, // 앞 단계가 먼저
              last: i == steps.length - 1,
            ),
        ],
      ),
    );
  }
}

/// 설정 > 초기 등록: 홈 카드가 사라진 뒤에도 다시 볼 수 있게
class SetupPage extends StatelessWidget {
  const SetupPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const SubPage(backLabel: '설정 목록', title: '초기 등록', children: [SetupCard()]);
}

class _Step {
  const _Step({required this.title, required this.hint, required this.done, required this.status, required this.page, required this.sample});
  final String title;
  final String hint;
  final bool done;
  final String status;
  final Widget Function() page;
  final String Function() sample;
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.no, required this.step, required this.locked, required this.last});
  final int no;
  final _Step step;
  final bool locked;
  final bool last;

  void _open(BuildContext context) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => step.page()));

  @override
  Widget build(BuildContext context) {
    final color = step.done ? AppColors.teal : (locked ? AppColors.navInactive : AppColors.blue);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: locked ? null : () => _open(context),
            borderRadius: BorderRadius.circular(10),
            child: Row(children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: step.done ? AppColors.tealBg : (locked ? AppColors.barTrack : AppColors.blueLight),
                  shape: BoxShape.circle,
                ),
                child: step.done
                    ? const Icon(Icons.check_rounded, size: 16, color: AppColors.teal)
                    : Text('$no', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(step.title,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: locked ? AppColors.navInactive : AppColors.ink)),
                  const SizedBox(height: 2),
                  Text(step.done ? step.status : (locked ? '앞 단계를 먼저 끝내 주세요' : step.hint),
                      style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ]),
              ),
              Text(step.done ? '수정 ›' : (locked ? '' : '등록하기 ›'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
            ]),
          ),
          if (!step.done && !locked) ...[
            const SizedBox(height: 8),
            Row(children: [
              const SizedBox(width: 36),
              Expanded(
                child: AppButton(
                  label: '직접 등록하기',
                  dense: true,
                  full: true,
                  onPressed: () => _open(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                  label: '예시로 채우기',
                  secondary: true,
                  dense: true,
                  full: true,
                  onPressed: () => toast(context, step.sample()),
                ),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}
