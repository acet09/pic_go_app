import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import 'item_add_screen.dart';
import 'menu_screens.dart';
import 'settings_screen.dart' show SuppliersScreen, SubPage;
import 'setup_photo.dart';

/// 초기 가게정보 등록 카드: ① 거래처 → ② 재고 품목 (필수) · ③ 메뉴 (선택, 12/12) (12/11 바코드 삭제)
/// 로그인 후 홈에 보이고, ①②를 끝내면 '우리 가게' 카드로 바뀐다 (설정 > 초기 등록에서 다시 볼 수 있음).
/// 메뉴는 재고에 없는 재료가 들어가면 바로 만들기 어려워서 선택으로 둠 (메뉴 화면에서 새 재료를 바로 등록할 수 있음).
/// 지금 할 단계에 [직접 등록하기](기존 등록 화면)와 [촬영으로 등록]이 있다. 메뉴는 명세서에 없어서 직접 등록만.
/// [촬영으로 등록]은 명세서 한 장으로 거래처와 재고 품목을 한 번에 자동 등록한다 (① 거래처 ② 재고 품목이 함께 완료).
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
        photo: registerByPhoto, // 명세서 한 장으로 거래처·재고 품목을 한 번에
      ),
      _Step(
        title: '재고 품목',
        hint: '재고 품목마다 거래처·현재 재고·안전재고',
        done: s.setupItemsDone,
        status: '품목 ${s.items.length}개',
        page: () => const ItemAddScreen(backLabel: '홈'),
        photo: registerByPhoto,
        // 등록을 끝낸 뒤 [수정]은 품목 추가 화면이 아니라 하단 '재고' 탭의 재고 관리 화면 그대로
        edit: (ctx) {
          Navigator.of(ctx).popUntil((r) => r.isFirst); // 설정 > 초기 등록에서 열었으면 닫고
          ctx.read<AppState>().setTab(AppState.tabStock);
        },
      ),
      _Step(
        title: '메뉴',
        hint: '나중에 해도 돼요 · 넣으면 판매할 때 재고가 자동으로 빠져요',
        done: s.setupMenusDone,
        status: '메뉴 ${s.menus.length}개 등록됨',
        page: () => const MenuListScreen(),
        optional: true,
      ),
    ];
    final current = steps.indexWhere((e) => !e.done && !e.optional); // 지금 할 필수 단계 (-1이면 필수 단계 완료)

    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('초기 가게정보 등록',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: AppColors.ink)),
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
  const _Step({
    required this.title,
    required this.hint,
    required this.done,
    required this.status,
    required this.page,
    this.photo,
    this.edit,
    this.optional = false,
  });
  final String title;
  final String hint;
  final bool done;
  final String status;
  final Widget Function() page;

  /// [촬영으로 등록] (없으면 [직접 등록하기]만)
  final Future<void> Function(BuildContext)? photo;

  /// 끝낸 단계의 [수정] (없으면 [page]를 엶)
  final void Function(BuildContext)? edit;

  /// 선택 단계 (메뉴): 안 해도 등록 완료. 앞 단계 전에는 잠겨 있어도 안내 문구를 그대로 보여 줌
  final bool optional;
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
    final photo = step.photo;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            // 끝낸 단계만 줄을 눌러 수정 (지금 할 단계는 아래 버튼으로)
            onTap: step.done ? () => (step.edit ?? _open)(context) : null,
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
                  Row(children: [
                    Text(step.title,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: locked ? AppColors.navInactive : AppColors.ink)),
                    if (step.optional && !step.done) ...[
                      const SizedBox(width: 6),
                      const AppBadge('선택'),
                    ],
                  ]),
                  const SizedBox(height: 2),
                  Text(step.done ? step.status : (locked && !step.optional ? '앞 단계를 먼저 끝내 주세요' : step.hint),
                      style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ]),
              ),
              if (step.done) Text('수정 ›', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
            ]),
          ),
          if (!step.done && !locked) ...[
            const SizedBox(height: 10),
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
              if (photo != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: AppButton(
                    label: '촬영으로 등록',
                    secondary: true,
                    dense: true,
                    full: true,
                    onPressed: () => photo(context),
                  ),
                ),
              ],
            ]),
          ],
        ],
      ),
    );
  }
}
