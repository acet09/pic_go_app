import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart' show ReceiptLine;
import '../models/item.dart' show ExpectedDelivery;
import '../services/llm_service.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import '../widgets/delivery_confirm_sheet.dart';
import '../widgets/form_parts.dart';
import '../widgets/image_pick.dart';
import '../widgets/live_camera.dart';
import 'camera_capture_screen.dart';
import 'cost_screen.dart' show signedPct;
import 'report_screen.dart';
import 'invoice_archive_screen.dart' show InvoiceArchiveCard;
import 'setup_photo.dart' show AddItemDialog, AmountDialog, AmountStepper, InvoicePhotoCard, UnitPicker;
import 'item_add_screen.dart';
import 'settings_screen.dart' show SupplierEditScreen;

/// 명세표 거래처 [수정]: 명세표 값을 채운 거래처 등록 화면 → 저장하면 이번 명세표에 연결
Future<void> editInvoiceSupplier(BuildContext context) async {
  final s = context.read<AppState>();
  final before = {for (final x in s.suppliers) x.id};
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => SupplierEditScreen(
        initialName: s.invoiceSupplierName,
        initialBiz: s.invoiceOcr?.supplierBiz ?? '',
        initialPhone: s.invoiceOcr?.supplierPhone ?? '',
        backLabel: '입고 검수'),
  ));
  if (!context.mounted) return;
  s.linkInvoiceSupplier(before);
  if (!s.supplierUnregistered) toast(context, '거래처 ‘${s.invoiceSupplier!.name}’를 등록했어요.');
}

/// 명세표 없이 입고 (영수증·직접 입력): 5단계
const _stepLabels = ['명세표', 'OCR 확인', '실물 확인', '대조·승인', '완료'];

/// 명세표로 입고 (12/11): ① 촬영 → ② 명세서로 한 번에 입고 (확인·입고 한 화면) → ③ 완료
const _invoiceLabels = ['명세서 촬영', '확인·입고', '완료'];

/// 입고 검수 (HTML의 intake()). 명세표로 입고는 3단계, 주문대로 입고 3단계, 명세표 없이 입고 5단계
class IntakeScreen extends StatelessWidget {
  const IntakeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // 명세표 인식 결과가 없으면 2~4단계 화면을 보여주지 않고 1단계(명세표)로
    final step = (s.intakeStep >= 1 && s.intakeStep <= 3 && s.invoiceOcr == null && !s.receiptApproved && !s.manualIntake) ? 0 : s.intakeStep;
    // 발주한 물건(주문대로 입고)은 입고 예정 → 받은 수량 → 완료 3단계
    final order = s.fromExpected;
    // 명세표로 입고는 촬영 → 명세서로 한 번에 입고 → 완료 3단계 (명세표 없이 입고만 5단계)
    final oneShot = !s.manualIntake && step >= 1 && step <= 3;
    final three = order || !s.manualIntake;
    final labels = order ? const ['입고 예정', '받은 수량', '완료'] : (three ? _invoiceLabels : _stepLabels);
    final shown = three ? (step >= 4 ? 2 : (step >= 1 ? 1 : 0)) : step;
    final title = order ? '주문대로 입고' : (oneShot ? '명세서로 한 번에 입고' : '입고 검수');
    final header = <Widget>[
      ScreenTitle(title, trailing: AppBadge('STEP ${shown + 1} / ${labels.length}', type: BadgeType.blue)),
      StepProgress(index: shown, labels: labels),
    ];
    final body = oneShot
        ? const <Widget>[SizedBox(height: 4), _OneShotIntake()]
        : switch (step) {
            0 => _step0(context, s),
            1 => _step1(context, s),
            2 => _step2(context, s),
            3 => _step3(context, s),
            _ => _step4(context, s),
          };
    // 단계가 바뀔 때마다 새 화면으로 (입력칸 초기값 갱신)
    return KeyedSubtree(key: ValueKey('intake-$step'), child: ScreenScroll(children: [...header, ...body]));
  }

  void _next(BuildContext context, AppState s) {
    FocusScope.of(context).unfocus();
    toast(context, s.intakeNext());
  }

  /// 하단 버튼을 가로로 나란히 (이전 · 다음)
  Widget _navRow(List<AppButton> buttons) => Row(children: [
        for (final (i, b) in buttons.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: b),
        ],
      ]);

  AppButton _prevButton(AppState s) => AppButton(label: '← 이전', secondary: true, full: true, dense: true, onPressed: s.intakePrev);

  // 1단계: 명세표 촬영 (앱 안 실시간 카메라 + 글자 인식 안내)
  List<Widget> _step0(BuildContext context, AppState s) => [
        // 아직 입고 처리하지 않은 명세표 (오늘 들어올 거래처)
        if (s.expectedDeliveries.isNotEmpty && !s.receiptApproved) ...[
          _WaitingList(
            title: '입고 예정 ${s.expectedDeliveries.length}건',
            list: s.expectedDeliveries,
            onStart: s.ocrBusy
                ? null
                : (e) {
                    final err = s.startExpectedIntake(e);
                    if (err != null) toast(context, err);
                  },
          ),
          const SizedBox(height: 12),
          const SmallTitle('주문 없이 들어온 물건은 명세표를 찍어 입고'),
        ],
        UploadArea(
          title: '입고명세표 촬영',
          children: [
            const _InvoiceCapture(),
            const SizedBox(height: 8),
            // 명세표 사진을 찍어야 분석으로 넘어갈 수 있음
            AppButton(
              label: s.ocrBusy ? (s.ocrStage.isEmpty ? '명세표 읽는 중…' : s.ocrStage) : '명세표 분석',
              full: true,
              secondary: s.photos['invoice'] == null,
              onPressed: (s.photos['invoice'] == null || s.ocrBusy)
                  ? null
                  : () async {
                      FocusScope.of(context).unfocus();
                      final msg = await s.analyzeInvoice();
                      if (!context.mounted) return;
                      toast(context, s.duplicateBlock ?? msg);
                    },
            ),
          ],
        ),
        const SizedBox(height: 10),
        AppButton(
          label: '명세표 없이 입고 (영수증·직접 입력)',
          secondary: true,
          full: true,
          icon: const Icon(Icons.edit_note, size: 18),
          onPressed: s.ocrBusy
              ? null
              : () async {
                  if (s.photos['invoice'] != null && !s.receiptApproved) {
                    final ok = await confirmDialog(context, '찍어 둔 명세표 사진은 지우고 명세표 없이 입고할까요?');
                    if (!ok || !context.mounted) return;
                  }
                  s.startManualIntake();
                },
        ),
        if (s.ocrFailed && !s.ocrBusy) ...[
          const SizedBox(height: 14),
          const NoticeBox(AppState.ocrFailMessage, type: NoticeType.danger),
        ],
        if (s.receiptApproved) ...[
          const SizedBox(height: 14),
          const NoticeBox('승인 완료된 명세표입니다.', type: NoticeType.success),
        ],
        // 12/12: 명세서 보관함 (지난 명세서 n장 · 최근 3장 · 전체 보기)
        if (s.intakes.isNotEmpty) ...[
          const SizedBox(height: 14),
          const InvoiceArchiveCard(),
        ],
      ];

  // 2단계: 명세표 없이 입고·주문대로 입고 (명세표로 입고는 _OneShotIntake 한 화면)
  List<Widget> _step1(BuildContext context, AppState s) => s.fromExpected ? _orderStep1(context, s) : _manualStep1(context, s);

  // 2단계 (발주한 물건): 받은 수량만 확인 → [입고 승인]. 명세표는 가격 기록용 (선택)
  List<Widget> _orderStep1(BuildContext context, AppState s) {
    final r = s.receipt;
    final diff = r.activeLines.where((l) => l.actual != l.expected).length;
    return [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(r.supplier, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
            AppBadge(diff == 0 ? '주문대로' : '다르게 온 품목 $diff', type: diff == 0 ? BadgeType.green : BadgeType.yellow),
          ]),
          SubText('${r.id} · ${r.date}'),
          const HLine(),
          const SmallTitle('받은 수량 (다르게 온 품목만 고치세요)'),
          for (final (i, l) in r.lines.indexed) ...[
            if (i > 0) const HLine(),
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.itemById(l.itemId ?? '')?.name ?? l.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  SubText('주문 ${fmt(l.expected)}${l.unitText}'
                      '${l.actual == l.expected || l.actual < 0 ? '' : l.actual < l.expected ? ' · ${fmt(l.expected - l.actual)}${l.unitText} 덜 옴' : ' · ${fmt(l.actual - l.expected)}${l.unitText} 더 옴'}'),
                ]),
              ),
              QtyInput(
                key: ValueKey('o-$i-${l.actual}'),
                initial: '${l.actual}',
                suffix: l.unitText,
                onChanged: (v) => s.setReceiptQty('a:$i', v),
                onDone: s.refresh,
              ),
            ]),
          ],
          if (diff > 0) ...[
            const SizedBox(height: 8),
            AppButton(label: '모두 주문대로', secondary: true, full: true, dense: true, onPressed: s.confirmAllLines),
          ],
        ]),
      ),
      const SectionTitle('명세표로 가격 기록 (선택)'),
      const _PriceCard(),
      const SizedBox(height: 14),
      ..._blockers([s.receiptLineBlock]),
      _navRow([
        AppButton(
          label: '입고 취소',
          secondary: true,
          full: true,
          dense: true,
          onPressed: () {
            s.cancelIntake();
            toast(context, '입고를 취소했어요.');
          },
        ),
        AppButton(
          label: '입고 승인',
          full: true,
          dense: true,
          onPressed: () {
            FocusScope.of(context).unfocus();
            toast(context, s.approveIntake());
          },
        ),
      ]),
    ];
  }

  // 2단계 (명세표 없이 입고): 거래처·품목·수량 직접 입력
  List<Widget> _manualStep1(BuildContext context, AppState s) => [
        const SizedBox(height: 12),
        const _ManualIntakeEditor(),
        const SizedBox(height: 14),
        ..._blockers([s.receiptLineBlock]),
        _navRow([
          AppButton(
            label: '입고 취소',
            secondary: true,
            full: true,
            dense: true,
            onPressed: () async {
              final ok = s.receipt.lines.isEmpty || await confirmDialog(context, '입력한 내용을 지우고 입고를 취소할까요?');
              if (!ok || !context.mounted) return;
              s.cancelIntake();
              toast(context, '입고를 취소했어요.');
            },
          ),
          AppButton(label: '다음 →', full: true, dense: true, onPressed: () => _next(context, s)),
        ]),
      ];

  /// 다음 단계로 못 가는 이유를 버튼 바로 위에 크게 표시
  List<Widget> _blockers(List<String?> reasons) {
    final list = reasons.whereType<String>().toList();
    if (list.isEmpty) return const [];
    return [
      NoticeBox('다음 단계로 가기 전에 확인이 필요해요.\n${list.map((e) => '· $e').join('\n')}', type: NoticeType.danger),
      const SizedBox(height: 10),
    ];
  }

  // 3단계: 실물 검수 (명세표 품목마다). 12/11 바코드 검수 삭제: 원탭 확인만
  List<Widget> _step2(BuildContext context, AppState s) {
    final r = s.receipt;
    final active = [for (final (i, l) in r.lines.indexed) if (!l.excluded) (i, l)];
    return [
      AppButton(label: '모두 명세표 수량대로 확인', secondary: true, full: true, onPressed: s.confirmAllLines),
      const SizedBox(height: 10),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SmallTitle('실물 확인 수량 (${active.length}개 품목)'),
            for (final (n, (i, l)) in active.indexed) ...[
              if (n > 0) const HLine(),
              _LineActualRow(index: i, line: l),
              if (l.perPack == null && s.canAutoWeight(l)) _AutoWeightRow(index: i, line: l),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      ..._blockers([s.receiptLineBlock]),
      _navRow([
        _prevButton(s),
        AppButton(label: '다음 →', full: true, dense: true, onPressed: () => _next(context, s)),
      ]),
    ];
  }

  // 4단계: 명세표 ↔ 실물 대조, 최종 승인
  List<Widget> _step3(BuildContext context, AppState s) {
    final r = s.receipt;
    final rows = [for (final l in r.activeLines) ('${s.itemById(l.itemId ?? '')?.name ?? l.name}${l.free ? ' (덤)' : ''}', l.expected, l.actual)];
    final mismatches = r.mismatchCount;
    const head = TextStyle(fontSize: 11, color: Color(0xFF728096), fontWeight: FontWeight.w700);
    return [
      _DateRow(invoiceDate: r.date, processed: AppState.ymd(DateTime.now()), manual: s.manualIntake),
      const SizedBox(height: 12),
      const SmallTitle('입고명세표 ↔ 실물 대조'),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Table(
          columnWidths: const {0: FlexColumnWidth(1.4), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1), 3: FlexColumnWidth(1)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              decoration: const BoxDecoration(color: Color(0xFFF6F8FB)),
              children: [
                for (final (i, t) in ['품목', '명세표', '실물', '결과'].indexed)
                  Padding(padding: const EdgeInsets.all(8), child: Text(t, style: head, textAlign: i == 0 ? TextAlign.left : TextAlign.center)),
              ],
            ),
            for (final (name, a, b) in rows)
              TableRow(children: [
                Padding(padding: const EdgeInsets.all(8), child: Text(name, style: const TextStyle(fontSize: 12))),
                Text('$a', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                Text('$b', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                Text(a == b ? '일치' : '불일치',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: a == b ? const Color(0xFF20906D) : const Color(0xFFD84A53))),
              ]),
          ],
        ),
      ),
      const SizedBox(height: 14),
      NoticeBox(
        mismatches > 0 ? '불일치 $mismatches건' : '전체 일치',
        type: mismatches > 0 ? NoticeType.danger : NoticeType.success,
      ),
      if (r.hasExcess) ...[
        const SizedBox(height: 14),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SmallTitle('초과 입고 처리 (${r.activeLines.where((l) => l.diff > 0).map((l) => l.name).join(', ')})'),
              Wrap(spacing: 7, children: [
                AppPill('초과분 수령', active: r.excess == 'accept', onTap: () => s.setExcess('accept')),
                AppPill('초과분 반품', active: r.excess == 'return', onTap: () => s.setExcess('return')),
              ]),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SmallTitle('재고에 반영할 수량'),
            for (final (i, l) in r.activeLines.indexed)
              TxRow(
                left: Text(s.itemById(l.itemId ?? '')?.name ?? l.name),
                right: DeltaText('+${fmt(r.acceptedOf(l) * (l.perPack ?? 0))}${s.itemById(l.itemId ?? '')?.unit ?? ''}', plus: true),
                showDivider: i < r.activeLines.length - 1,
              ),
            if (r.lines.any((l) => l.excluded)) SubText('제외: ${r.lines.where((l) => l.excluded).map((l) => l.name).join(', ')}'),
            if (r.freeLines.isNotEmpty) SubText('덤·서비스(0원): ${r.freeLines.map((l) => l.name).join(', ')}'),
            const SizedBox(height: 10),
            LabeledField(label: '검수 메모 (선택)', initialValue: r.note, onChanged: (v) => r.note = v),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _navRow([
        _prevButton(s),
        AppButton(
          label: '입고 승인',
          secondary: s.receiptApproved,
          full: true,
          dense: true,
          onPressed: () {
            FocusScope.of(context).unfocus();
            toast(context, s.approveIntake());
          },
        ),
      ]),
    ];
  }

  // 5단계: 완료
  List<Widget> _step4(BuildContext context, AppState s) => [
        const SuccessBlock(title: '입고 승인 완료'),
        if (s.lastIntakeSeconds != null) ...[
          SubText('입고 1건 처리 시간: ${s.lastIntakeSeconds! ~/ 60}분 ${s.lastIntakeSeconds! % 60}초', center: true),
          const SizedBox(height: 10),
        ],
        _DateRow(invoiceDate: s.receipt.date, processed: s.intakes.isEmpty ? AppState.ymd(DateTime.now()) : AppState.ymd(s.intakes.first.time), manual: s.manualIntake),
        const SizedBox(height: 10),
        AppCard(
          child: Column(children: [
            for (final (i, l) in s.receipt.activeLines.indexed)
              TxRow(
                left: Text('${s.itemById(l.itemId ?? '')?.name ?? l.name} 현재 재고'),
                right: Text(
                  s.itemById(l.itemId ?? '') == null ? '-' : '${fmt(s.itemById(l.itemId!)!.qty)}${s.itemById(l.itemId!)!.unit}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                showDivider: i < s.receipt.activeLines.length - 1,
              ),
          ]),
        ),
        // 이번 명세표로 단가가 바뀌었으면: 어느 메뉴 원가가 얼마나 변했는지 (명세표를 찍은 결과)
        if (s.intakeCostChanged.isNotEmpty) ...[
          const SizedBox(height: 10),
          NoticeBox(
            [
              '단가가 바뀌어 메뉴 원가가 달라졌어요',
              for (final x in s.intakeCostChanged)
                '· ${x.name} ${signedPct((x.unitCost! - x.prevCost!) / x.prevCost! * 100)}',
              for (final m in s.menusUsing(s.intakeCostChanged.map((x) => x.id)))
                '→ ${m.name} 원가 ${fmt(s.menuCost(m, before: true).roundToDouble())}원 → ${fmt(s.menuCost(m).roundToDouble())}원',
            ].join('\n'),
            type: NoticeType.warn,
          ),
          const SizedBox(height: 8),
          AppButton(
            label: '메뉴 원가 보기',
            secondary: true,
            full: true,
            dense: true,
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportScreen(initialTab: ReportScreen.tabPrice))),
          ),
        ],
        const SizedBox(height: 14),
        // 남은 입고 예정 명세표가 있으면 [새 입고 시작 (N)] + 거래처 목록, 다 끝났으면 홈으로만
        if (s.expectedDeliveries.isNotEmpty) ...[
          _WaitingList(title: '아직 입고 처리 안 된 명세표', list: s.expectedDeliveries),
          const SizedBox(height: 12),
          ButtonStack(children: [
            AppButton(label: '새 입고 시작 (${s.expectedDeliveries.length})', full: true, onPressed: s.startNewIntake),
            AppButton(label: '홈으로', secondary: true, full: true, onPressed: () => s.setTab(AppState.tabHome)),
          ]),
        ] else ...[
          const NoticeBox('오늘 입고 예정 명세표를 모두 처리했어요.', type: NoticeType.success),
          const SizedBox(height: 12),
          // 예정 입고를 다 끝낸 뒤 추가로 물건이 들어온 경우: 입고 첫 화면(명세표 촬영 / 명세표 없이 입고)으로
          ButtonStack(children: [
            AppButton(
              label: '추가 입고',
              full: true,
              icon: const Icon(Icons.add_box_outlined, size: 18),
              onPressed: s.startNewIntake,
            ),
            AppButton(label: '홈으로', secondary: true, full: true, onPressed: () => s.setTab(AppState.tabHome)),
          ]),
        ],
      ];
}

/// 입고 대기 명세표 목록 (거래처 · 명세표 번호 · 요약)
class _WaitingList extends StatelessWidget {
  const _WaitingList({required this.title, required this.list, this.onStart});
  final String title;
  final List<ExpectedDelivery> list;

  /// 발주 품목이 있는 입고 예정의 [주문대로 입고] (없으면 버튼을 보여 주지 않음)
  final ValueChanged<ExpectedDelivery>? onStart;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        decoration: BoxDecoration(color: AppColors.warnBg, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.local_shipping_rounded, color: AppColors.warn, size: 19),
            const SizedBox(width: 8),
            Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
          ]),
          const SizedBox(height: 6),
          for (final e in list)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // 12/13: 정기·긴급 뱃지 · 거래처 · 확인 전/입고일
                Row(children: [
                  if (AppState.deliveryKindText(e).isNotEmpty) ...[DeliveryKindBadge(e), const SizedBox(width: 6)],
                  Expanded(child: Text(e.supplier, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
                  Text(_when(e),
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: e.confirmed ? AppColors.warn : AppColors.muted)),
                ]),
                const SizedBox(height: 4),
                Row(children: [
                Expanded(
                  child: Text(
                      [
                        if (e.planName.isNotEmpty && e.planName != '정기 발주') e.planName,
                        if (e.invoiceNo.isNotEmpty) e.invoiceNo,
                        if (e.summary.isNotEmpty) e.summary,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ),
                if (!e.confirmed) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 32,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12), textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                      onPressed: () => showDeliveryConfirmSheet(context, e),
                      child: const Text('확인됨'),
                    ),
                  ),
                ] else if (onStart != null && e.lines.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 32,
                    child: FilledButton(
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      onPressed: () => onStart!(e),
                      child: const Text('주문대로 입고'),
                    ),
                  ),
                ],
                ]),
              ]),
            ),
        ]),
      );

  /// 오른쪽 위 글자: 거래처 확인 전 / 오늘 / 12/15
  static String _when(ExpectedDelivery e) {
    if (!e.confirmed) return '확인 전';
    if (e.date == AppState.ymd(DateTime.now())) return '오늘';
    final p = e.date.split('-');
    return p.length == 3 ? '${int.tryParse(p[1]) ?? p[1]}/${int.tryParse(p[2]) ?? p[2]}' : '';
  }
}

/// 주문대로 입고: 명세표를 찍어 품목별 매입 단가를 읽고, 지난번보다 바뀐 품목·주문에 없는 청구를 알려 줌
class _PriceCard extends StatelessWidget {
  const _PriceCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.receipt;
    final priced = r.activeLines.where((l) => l.baseCost != null).toList();
    final changes = s.priceChanges;
    final hasPhoto = s.photos['invoice'] != null;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: SubText('발주 문자에는 금액이 없어요. 명세표를 찍으면 매입 단가를 기록하고, 오른 품목을 알려 줘요.')),
          const SizedBox(width: 8),
          const _PhotoSlotButton(slot: 'invoice', label: '명세표'),
        ]),
        const SizedBox(height: 10),
        AppButton(
          label: s.priceBusy ? '명세표 읽는 중…' : (priced.isEmpty ? '명세표에서 가격 읽기' : '가격 다시 읽기'),
          full: true,
          dense: true,
          secondary: !hasPhoto,
          onPressed: (!hasPhoto || s.priceBusy)
              ? null
              : () async {
                  final m = await s.readInvoicePrices();
                  if (context.mounted) toast(context, m);
                },
        ),
        if (changes.isNotEmpty) ...[
          const SizedBox(height: 10),
          NoticeBox('단가가 바뀌었어요\n${changes.map((c) => '· ${s.priceChangeText(c)}').join('\n')}', type: NoticeType.warn),
        ] else if (priced.isNotEmpty) ...[
          const SizedBox(height: 10),
          NoticeBox('단가 ${priced.length}개 확인 · 지난번과 같아요', type: NoticeType.success),
        ],
        if (s.extraCharges.isNotEmpty) ...[
          const SizedBox(height: 8),
          NoticeBox('주문하지 않은 품목이 청구됐어요\n${s.extraCharges.map((e) => '· $e').join('\n')}', type: NoticeType.danger),
        ],
        if (priced.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final l in priced)
            TxRow(
              left: Text(s.itemById(l.itemId ?? '')?.name ?? l.name, style: const TextStyle(fontSize: 12.5)),
              right: Text(
                '${l.priceNote} · ${s.costText(s.itemById(l.itemId!)!, l.baseCost!)}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              showDivider: l != priced.last,
            ),
        ],
      ]),
    );
  }
}

/// 명세서 입고일(명세표에 적힌 날짜)과 실제 처리일(앱에서 승인한 날)을 나란히 표시
class _DateRow extends StatelessWidget {
  const _DateRow({required this.invoiceDate, required this.processed, this.manual = false});
  final String invoiceDate;
  final String processed;
  final bool manual;

  @override
  Widget build(BuildContext context) {
    final differ = invoiceDate.isNotEmpty && invoiceDate != processed;
    Widget cell(String label, String value, {bool warn = false}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(value.isEmpty ? '-' : value,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: warn ? AppColors.warn : AppColors.ink)),
          ]),
        );
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(children: [
        cell(manual ? '구매일' : '명세서 입고일', invoiceDate, warn: differ),
        Container(width: 1, height: 30, color: AppColors.border, margin: const EdgeInsets.symmetric(horizontal: 12)),
        cell('실제 처리일', processed),
        if (differ) const AppBadge('날짜 다름', type: BadgeType.yellow),
      ]),
    );
  }
}

/// 명세표 없이 입고: 거래처(선택) · 날짜 · 영수증 사진 · 품목 추가
class _ManualIntakeEditor extends StatefulWidget {
  const _ManualIntakeEditor();

  @override
  State<_ManualIntakeEditor> createState() => _ManualIntakeEditorState();
}

class _ManualIntakeEditorState extends State<_ManualIntakeEditor> {
  String? _itemId;
  final _qty = TextEditingController();
  bool _free = false;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  void _add(AppState s) {
    final id = _itemId ?? s.items.firstOrNull?.id;
    if (id == null) return;
    final err = s.addManualLine(id, _qty.text, free: _free);
    if (err != null) {
      toast(context, err);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _qty.clear();
      _free = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.receipt;
    final supOptions = [('', '거래처 없음 (시장·마트 구매)'), for (final x in s.suppliers) (x.name, x.name)];
    final supValue = supOptions.any((o) => o.$1 == r.supplier) ? r.supplier : '';
    final itemOptions = [for (final x in s.items) (x.id, '${x.name} (${x.unit})')];
    final picked = itemOptions.any((o) => o.$1 == _itemId) ? _itemId! : (itemOptions.firstOrNull?.$1 ?? '');
    final pickedItem = s.itemById(picked);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          LabeledDropdown(label: '거래처 (선택)', value: supValue, options: supOptions, onChanged: s.setManualSupplier),
          Row(children: [
            Expanded(child: LabeledField(label: '구매일', initialValue: r.date, onChanged: (v) => r.date = v)),
            const SizedBox(width: 11),
            Expanded(child: LabeledField(label: '기록 번호', initialValue: r.id, onChanged: (v) => r.id = v)),
          ]),
          Row(children: [
            const Expanded(child: SubText('영수증 사진 (선택)')),
            const _PhotoSlotButton(slot: 'receipt', label: '영수증'),
          ]),
        ]),
      ),
      const SectionTitle('받은 품목'),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (s.items.isEmpty) ...[
            const SubText('등록된 품목이 없어요.'),
            const SizedBox(height: 8),
            AppButton(
              label: '품목 추가',
              full: true,
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ItemAddScreen(backLabel: '입고 검수'))),
            ),
          ] else ...[
            SmallDropdown(key: ValueKey('mi-$picked-${s.items.length}'), value: picked, options: itemOptions, onChanged: (v) => setState(() => _itemId = v)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _qty,
                  keyboardType: TextInputType.number,
                  decoration: fieldDecoration(hint: '수량 (${pickedItem?.unit ?? ''})'),
                  style: const TextStyle(fontSize: 13),
                  onSubmitted: (_) => _add(s),
                ),
              ),
              const SizedBox(width: 6),
              FilterChip(label: const Text('덤', style: TextStyle(fontSize: 12)), selected: _free, onSelected: (v) => setState(() => _free = v)),
              const SizedBox(width: 6),
              SizedBox(height: 42, child: FilledButton(onPressed: () => _add(s), child: const Text('추가'))),
            ]),
          ],
          if (r.lines.isNotEmpty) const SizedBox(height: 8),
          for (final (i, l) in r.lines.indexed) ...[
            const HLine(),
            Row(children: [
              Expanded(
                child: Text('${l.name}${l.free ? ' · 덤' : ''}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              ),
              QtyInput(
                key: ValueKey('m-$i-${l.name}-${l.expected}'),
                initial: '${l.expected}',
                suffix: l.unitText,
                onChanged: (v) {
                  s.setReceiptQty('e:$i', v);
                  s.setReceiptQty('a:$i', v);
                },
                onDone: s.refresh,
              ),
              IconButton(
                tooltip: '빼기',
                icon: const Icon(Icons.close, size: 18, color: AppColors.muted),
                onPressed: () => s.removeLine(i),
              ),
            ]),
          ],
        ]),
      ),
    ]);
  }
}

/// 명세서로 한 번에 입고 (12/11): 명세서를 읽으면 거래처·새 품목을 등록하고 받은 수량을 명세서 수량으로 채워 둠.
/// 다르게 온 품목만 고치고 [입고 확정]을 누르면 재고에 들어감.
/// [입고 취소]·휴대폰 뒤로가기·아래 탭은 먼저 물어보고, [입고 취소]면 이번에 새로 등록한 거래처·품목을 지움
class _OneShotIntake extends StatefulWidget {
  const _OneShotIntake();

  @override
  State<_OneShotIntake> createState() => _OneShotIntakeState();
}

class _OneShotIntakeState extends State<_OneShotIntake> {
  late final AppState _s = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    LeaveGuard.add(_confirmLeave); // 아래 탭·설정으로 입고 탭을 떠날 때
    LeaveGuard.addBack(_onBack); // 휴대폰 뒤로가기
  }

  @override
  void dispose() {
    LeaveGuard.remove(_confirmLeave);
    LeaveGuard.removeBack(_onBack);
    super.dispose();
  }

  /// 지금 입고 탭에서 이 화면을 보고 있고, 이번 명세서로 새로 등록한 것이 있는지
  bool get _guarded => mounted && _s.tab == AppState.tabIntake && _s.oneShotIntake && _s.intakeHasNew;

  /// 다른 탭·설정으로 갈 때: 새로 등록한 것이 있으면 물어봄 (입고 탭을 다시 누른 것은 그대로)
  Future<bool> _confirmLeave([int? toTab]) async {
    if (!_guarded || toTab == AppState.tabIntake) return true;
    return _askCancel();
  }

  /// 뒤로가기: 새로 등록한 것이 있으면 물어봄 ([입고 취소]면 촬영 화면으로, [계속 보기]면 그대로)
  Future<bool> _onBack() async {
    if (!_guarded) return false;
    await _askCancel();
    return true;
  }

  /// 확인 창 → [입고 취소]면 입고를 취소하고 이번에 새로 등록한 거래처·품목을 지움 (true). [계속 보기]면 false
  Future<bool> _askCancel() async {
    final s = _s;
    final sup = s.intakeNewSupplier;
    final n = s.intakeNewItems.length;
    if (sup != null || n > 0) {
      final what = [if (sup != null) '거래처 1곳(${sup.name})', if (n > 0) '품목 $n개'].join('과 ');
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          title: const Text('입고를 취소할까요?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          content: Text('재고는 바뀌지 않아요. 이번 명세서로 새로 등록한 $what도 지워요.', style: const TextStyle(fontSize: 13, height: 1.5)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('계속 보기')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              child: const Text('입고 취소'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return false;
    }
    s.cancelIntake();
    if (mounted) toast(context, '입고를 취소했어요.');
    return true;
  }

  void _confirm() {
    FocusScope.of(context).unfocus();
    toast(context, _s.oneShotBlock ?? _s.approveIntake());
  }

  /// [품목 추가] (12/12): 명세서에 없던 품목을 이름·받은 양·단위로 (초기 등록 결과 화면과 같은 창)
  Future<void> _addManual() async {
    FocusScope.of(context).unfocus();
    final r = await showDialog<(String, double, String)>(context: context, builder: (_) => const AddItemDialog());
    if (r == null || !mounted) return;
    final (name, qty, unit) = r;
    toast(context, _s.addIntakeManualLine(name, qty, unit) ?? '‘$name’ 품목을 추가했어요.');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final invoice = s.photos['invoice'];

    // 이미 입고한 명세표: 취소만
    if (s.duplicateBlock != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (invoice != null) ...[_InvoiceThumbRow(path: invoice), const SizedBox(height: 10)],
        NoticeBox(s.duplicateBlock!, type: NoticeType.danger),
        const SizedBox(height: 10),
        AppButton(label: '입고 취소', full: true, onPressed: _askCancel),
      ]);
    }
    // 다른 가게 명세표 같음: 확인하기 전에는 아무것도 등록하지 않음
    if (s.recipientBlock != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (invoice != null) ...[_InvoiceThumbRow(path: invoice), const SizedBox(height: 10)],
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Row(children: [
              Icon(Icons.error, color: AppColors.red, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('우리 매장 명세서가 맞나요?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
            ]),
            const SizedBox(height: 8),
            Text(s.recipientBlock!, style: const TextStyle(fontSize: 12.5, height: 1.5, color: AppColors.ink)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: AppButton(
                  label: '우리 매장이 맞아요',
                  full: true,
                  dense: true,
                  onPressed: () {
                    s.confirmRecipient();
                    toast(context, '확인했어요. 명세서대로 맞췄어요.');
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: AppButton(label: '입고 취소', secondary: true, full: true, dense: true, onPressed: _askCancel)),
            ]),
          ]),
        ),
      ]);
    }

    final r = s.receipt;
    // 12/12: 품목명을 못 읽은 줄도 목록 안에 빈 칸으로 (품목명·수량을 사장님이 넣음)
    final linked = [for (final (i, l) in r.lines.indexed) if (!l.excluded) (i, l)];
    final excluded = [for (final (i, l) in r.lines.indexed) if (l.excluded) (i, l)];
    final todo = _todoRows(context, s);
    final sup = s.intakeNewSupplier;
    // 새로 등록한 품목 중 빼지 않은 것 (뺀 줄에만 있으면 [입고 확정] 때 등록도 취소)
    final newItems = s.intakeAddedItemIds.where((id) => linked.any((e) => e.$2.itemId == id)).length;
    final added = [if (sup != null) '거래처 ${sup.name}', if (newItems > 0) '품목 $newItems개'].join(', ');
    // 12/12: 초기 등록 [명세서로 한 번에 등록] 결과 화면과 같은 모양
    // (찍은 명세서 · 거래처 · 재고에 넣을 품목 · [품목 추가][입고 확정] · [입고 취소])
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _DoneBanner(
        title: '명세서를 읽고 자동으로 맞췄어요',
        lines: [
          '수량만 확인하고 [입고 확정]을 누르면 재고에 들어가요.',
          if (added.isNotEmpty) '새로 등록: $added',
        ],
      ),
      if (s.invoiceByAi) ...[
        const SizedBox(height: 10),
        NoticeBox('🤖 AI(${LlmService.modelName})가 손글씨를 읽어 정리했어요. 수량을 꼭 확인해 주세요.', type: NoticeType.warn),
      ],
      if (invoice != null) ...[
        const SizedBox(height: 10),
        InvoicePhotoCard(path: invoice, onTap: () => _showPhoto(context, invoice)),
      ],
      const SizedBox(height: 10),
      const _SupplierCard(),
      const SizedBox(height: 10),
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _CardLabel(linked.isEmpty ? '재고에 넣을 품목 없음' : '재고에 넣을 품목 ${linked.length}개'),
          const SizedBox(height: 4),
          if (linked.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8, right: 10),
              child: SubText('재고에 넣을 품목이 없어요. 뺀 품목을 되돌리거나 [품목 추가]를 눌러 주세요.'),
            ),
          for (final (n, (i, l)) in linked.indexed) _ReceivedRow(index: i, line: l, first: n == 0),
          // 뺀 품목(받은 양 0에서 휴지통): 목록 아래에 모아서 [되돌리기]
          if (excluded.isNotEmpty)
            Container(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.divider))),
              child: Column(children: [
                for (final (i, l) in excluded)
                  Row(children: [
                    Expanded(
                      child: Text('${_lineName(s, l) ?? '품목명 못 읽은 줄'} · 제외', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    ),
                    TextButton(onPressed: () => s.setLineExcluded(i, false), child: const Text('되돌리기', style: TextStyle(fontSize: 12))),
                  ]),
              ]),
            ),
        ]),
      ),
      if (todo.isNotEmpty) ...[
        const SizedBox(height: 10),
        _AttentionCard(children: todo),
      ],
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
          child: AppButton(
            label: '품목 추가',
            secondary: true,
            full: true,
            icon: const Icon(Icons.add_rounded, size: 18),
            onPressed: _addManual,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: AppButton(label: '입고 확정', full: true, onPressed: _confirm)),
      ]),
      const SizedBox(height: 8),
      AppButton(label: '입고 취소', secondary: true, full: true, onPressed: _askCancel),
    ]);
  }

  /// 노란 '확인할 것' 칸: 개당 무게 · 단위 환산 · 더 온 품목 · 단가 변동 (거래처 미등록은 거래처 칸에서 12/12)
  List<Widget> _todoRows(BuildContext context, AppState s) {
    final r = s.receipt;
    return [
      // 품목명·수량·단위를 못 읽은 줄은 위 받은 수량 목록에서 바로 넣음 (12/12) → 여기엔 단위 환산만
      for (final (i, l) in r.lines.indexed)
        if (!l.excluded && l.itemId != null && s.itemById(l.itemId!) != null) ...[
            if (l.perPack == null && s.canAutoWeight(l))
              Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: _AutoWeightRow(index: i, line: l))
            else if (l.perPack == null)
              _TodoRow(
                title: s.itemById(l.itemId!)!.name,
                detail: '명세서 단위(${l.unitText})를 재고 단위(${s.itemById(l.itemId!)!.unit})로 바꿀 수 없어요. 단위를 골라 주세요.',
                actions: [_UnitDropdown(value: l.unitText, onChanged: (u) => s.setLineUnit(i, u))],
              ),
        ],
      if (r.hasExcess)
        _TodoRow(
          title: '더 온 품목: ${r.activeLines.where((l) => l.diff > 0).map((l) => s.itemById(l.itemId ?? '')?.name ?? l.name).join(', ')}',
          detail: '명세서보다 더 받은 수량을 어떻게 할까요?',
          below: Wrap(spacing: 7, children: [
            AppPill('초과분 수령', active: r.excess == 'accept', onTap: () => s.setExcess('accept')),
            AppPill('초과분 반품', active: r.excess == 'return', onTap: () => s.setExcess('return')),
          ]),
        ),
      if (s.priceChanges.isNotEmpty)
        _TodoRow(title: '단가가 바뀌었어요 (안내)', detail: s.priceChanges.map(s.priceChangeText).join('\n')),
    ];
  }
}

/// 명세서 단위 칸을 못 읽은 줄: 규격(1L·15kg)은 있는데 단위가 비어서 '2ml'처럼 보임 → '확인할 것'에서 단위를 고름
bool _unitUnread(ReceiptLine l) => l.unitLabel.isEmpty && l.basePerPack != 1;

/// 명세서 수량 표시: "2병", 단위를 못 읽었으면 "2 × 1L"
String _amountText(ReceiptLine l, int n) =>
    _unitUnread(l) ? '$n × ${l.spec.isNotEmpty ? l.spec : '${fmt(l.basePerPack)}${l.baseUnit}'}' : '$n${l.unitText}';

/// 맨 위 초록 띠
class _DoneBanner extends StatelessWidget {
  const _DoneBanner({required this.title, required this.lines});
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    const fg = Color(0xFF197153);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.tealBg,
        border: Border.all(color: const Color(0xFFCAF0DF)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.check_circle_rounded, size: 18, color: fg),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: fg)),
            for (final t in lines) ...[
              const SizedBox(height: 2),
              Text(t, style: const TextStyle(fontSize: 12, color: fg)),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// 명세서 사진 작게 (누르면 크게)
class _InvoiceThumbRow extends StatelessWidget {
  const _InvoiceThumbRow({required this.path});
  final String path;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          _PhotoPreview(path: path, width: 56, height: 56, onTap: () => _showPhoto(context, path)),
          const SizedBox(width: 12),
          const Expanded(child: Text('찍은 명세서 (눌러서 크게 보기)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink))),
        ]),
      );
}

/// 카드 위 작은 제목 ('거래처'·'재고에 넣을 품목 n개', 초기 등록 결과 화면과 같은 글자)
class _CardLabel extends StatelessWidget {
  const _CardLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.muted));
}

/// 거래처 칸 (12/12: 초기 등록 결과 화면과 같은 모양): 거래처 [새로 등록]/[이미 등록됨] · 이름 · 사업자번호·전화·업종 ·
/// 명세서 날짜·번호·받는 업체 · [수정]. 거래처를 못 읽었거나 저장하지 못했으면 안내 + [거래처 등록]
class _SupplierCard extends StatelessWidget {
  const _SupplierCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.receipt;
    final sup = s.invoiceSupplier;
    final isNew = s.intakeNewSupplier != null;
    final recipient = s.recipientMatched ? ' · 받는 업체 일치' : (s.recipientConfirmed ? ' · 우리 매장 확인함' : '');
    final name = sup?.name ?? (s.invoiceSupplierName.isEmpty ? '거래처를 못 읽었어요' : s.invoiceSupplierName);
    final details = sup == null ? '' : [sup.bizNumber, sup.phone, sup.businessType].where((v) => v.isNotEmpty).join(' · ');
    const small = TextStyle(fontSize: 11.5, color: AppColors.muted);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const _CardLabel('거래처'),
          if (sup != null) ...[
            const SizedBox(width: 6),
            AppBadge(isNew ? '새로 등록' : '이미 등록됨', type: isNew ? BadgeType.green : BadgeType.gray),
          ],
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
              if (details.isNotEmpty) ...[const SizedBox(height: 2), Text(details, style: small)],
              const SizedBox(height: 2),
              Text('${r.date} · No.${r.id}$recipient', style: small),
              if (s.ocrFilledByApp.isNotEmpty) Text('못 읽어서 앱이 채움: ${s.ocrFilledByApp.join(', ')}', style: small),
              if (s.supplierBlock != null) ...[
                const SizedBox(height: 4),
                Text(s.supplierBlock!, style: const TextStyle(fontSize: 12, color: AppColors.warn, fontWeight: FontWeight.w700)),
              ],
            ]),
          ),
          const SizedBox(width: 6),
          if (sup != null)
            _TinyButton(
              '수정',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SupplierEditScreen(supplierId: sup.id, backLabel: '입고 검수'),
              )),
            )
          else
            _TinyButton('거래처 등록', onTap: () => editInvoiceSupplier(context)),
        ]),
      ]),
    );
  }
}

/// 줄의 품목 이름 (등록된 품목 이름 → 읽은 이름). 품목명을 못 읽은 줄이면 null
String? _lineName(AppState s, ReceiptLine l) {
  final item = l.itemId == null ? null : s.itemById(l.itemId!);
  if (item != null) return item.name;
  final n = AppState.lineItemName(l);
  return AppState.invoiceNameReadable(n) ? n : null;
}

/// 재고에 넣을 품목 한 줄 (12/12: 초기 등록 [명세서로 한 번에 등록]과 같은 모양)
/// 왼쪽 = 품목명 [새 품목]·[직접 추가]·[덤] / 명세서 1kg · 3팩 · 1kg 덜 옴, 오른쪽 = [−] 받은 양 [+] · 단위▾ (12/13: ✕ 없앰, 받은 양 0이면 [−] 자리 휴지통으로 빼기)
/// 받은 양은 재고 단위(kg·g·개…)로 보여 줌. 품목명을 못 읽은 줄은 품목명 칸 · [못 읽음] · 빈 받은 양 · '단위'
class _ReceivedRow extends StatelessWidget {
  const _ReceivedRow({required this.index, required this.line, required this.first});
  final int index;
  final ReceiptLine line;
  final bool first;

  /// [−][+] 한 번에 바뀌는 양: 개·kg·L은 1, g·ml은 100 (100보다 작으면 10)
  static double _step(String unit, double n) => (unit == 'g' || unit == 'ml') ? (n >= 100 ? 100 : 10) : 1;

  /// 품명 고치기 (12/12): 이 줄이 들어갈 품목 이름을 바꿈 (가게에 있는 이름이면 그 품목에 더함)
  Future<void> _rename(BuildContext context, String current) async {
    final s = context.read<AppState>();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(current: current, invoiceName: line.manual ? '' : line.name),
    );
    if (name == null || !context.mounted) return;
    final err = s.renameIntakeLine(index, name);
    if (err != null) toast(context, err);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final l = line;
    final item = l.itemId == null ? null : s.itemById(l.itemId!);
    final isNew = item != null && s.intakeAddedItemIds.contains(item.id);
    final unit = l.stockMode ? l.shownUnit : l.unitText;
    // 지금 받은 양 (보이는 단위). [−][+]를 빨리 여러 번 눌러도 누른 때의 값으로
    double now() => l.stockMode ? l.actual / AppState.unitFactor(l.shownUnit) : l.actual.toDouble();
    final n = now();
    final d = l.diff;
    final status = l.qtyUnread || l.manual || d == 0
        ? ''
        : '${l.stockMode ? AppState.lineQtyText(l, d.abs()) : _amountText(l, d.abs())} ${d < 0 ? '덜 옴' : '더 옴'}';
    final sub = item == null
        ? '직접 넣어 주세요'
        : l.manual
            ? (isNew ? '명세서에 없던 품목' : '있던 품목에 더해요')
            : l.qtyUnread
                ? '명세서 수량을 못 읽었어요'
                : (l.invoiceText.isEmpty ? '' : '명세서 ${l.invoiceText}');
    final warn = item != null && !l.manual && l.qtyUnread;
    final badge = item == null
        ? const AppBadge('못 읽음', type: BadgeType.yellow)
        : l.manual
            ? const AppBadge('직접 추가', type: BadgeType.green)
            : isNew
                ? const AppBadge('새 품목', type: BadgeType.blue)
                : null;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(border: first ? null : const Border(top: BorderSide(color: AppColors.divider))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (item == null)
              _NameField(key: ValueKey('name-$index'), index: index)
            else
              Row(children: [
                // 품명(또는 옆 연필)을 누르면 품명 고치기
                Flexible(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _rename(context, item.name),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(
                        child: Text(item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
                      ),
                      const SizedBox(width: 4),
                      Tooltip(
                        message: '품명 고치기',
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                          decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(6)),
                          child: const Icon(Icons.edit_rounded, size: 12, color: AppColors.muted),
                        ),
                      ),
                    ]),
                  ),
                ),
                if (badge != null) ...[const SizedBox(width: 4), badge],
                if (l.free) ...[const SizedBox(width: 4), const AppBadge('덤', type: BadgeType.gray)],
              ]),
            const SizedBox(height: 2),
            Row(children: [
              if (item == null) ...[badge!, const SizedBox(width: 5)],
              if (sub.isNotEmpty)
                Flexible(
                  child: Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: warn ? AppColors.warn : AppColors.muted, fontWeight: warn ? FontWeight.w700 : null)),
                ),
              if (status.isNotEmpty) ...[
                if (sub.isNotEmpty) const Text(' · ', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                Text(status, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.red)),
              ],
            ]),
          ]),
        ),
        const SizedBox(width: 6),
        AmountStepper(
          value: n,
          onMinus: () {
            final v = now(), st = _step(unit, v);
            s.setLineAmount(index, v - st < 0 ? 0 : v - st);
          },
          onPlus: () {
            final v = now();
            s.setLineAmount(index, v + _step(unit, v));
          },
          onTapValue: () async {
            final v = await showDialog<double>(
              context: context,
              builder: (_) => AmountDialog(name: item?.name ?? '품목', value: n, unit: unit),
            );
            if (v != null) s.setLineAmount(index, v);
          },
          onRemove: () => s.setLineExcluded(index, true), // 0에서 휴지통 (12/13, ✕ 버튼 없앰)
        ),
        const SizedBox(width: 5),
        UnitPicker(
          unit: l.stockMode && l.showUnit.isEmpty ? '' : unit, // 못 읽은 줄은 '단위'
          options: s.lineAmountUnits(l),
          onChanged: (u) => s.setLineShowUnit(index, u),
        ),
      ]),
    );
  }
}

/// 품목명을 못 읽은 줄의 이름 칸: 다 쓰고 나가거나 [완료]를 누르면 품목으로 등록 (같은 이름 품목이 있으면 연결)
/// 품명 고치기 창: 지금 이름이 채워져 있음 (전체 선택). 아래에 명세서 원래 글자 (직접 추가한 줄은 없음)
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.current, required this.invoiceName});
  final String current;
  final String invoiceName;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _c = TextEditingController(text: widget.current)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.current.length);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    final v = _c.text.trim();
    if (v.isEmpty) return;
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('품명 고치기', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            key: const ValueKey('rename-field'),
            controller: _c,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _ok(),
            decoration: fieldDecoration(hint: '품목명'),
          ),
          if (widget.invoiceName.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('명세서에는 ‘${widget.invoiceName}’로 적혀 있어요', style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(onPressed: _ok, child: const Text('바꾸기')),
        ],
      );
}

class _NameField extends StatefulWidget {
  const _NameField({super.key, required this.index});
  final int index;

  @override
  State<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<_NameField> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() {
    final name = _c.text.trim();
    if (name.isEmpty || !mounted) return;
    final err = context.read<AppState>().registerLineWithName(widget.index, name);
    if (err != null) toast(context, err);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 34,
        child: Focus(
          onFocusChange: (has) {
            if (!has) _done();
          },
          child: TextField(
            controller: _c,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _done(),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink),
            decoration: fieldDecoration(hint: '품목명').copyWith(
              contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFF0B44C), width: 1.5)),
            ),
          ),
        ),
      );
}

/// 노란 '확인할 것' 칸 (확인할 것이 있을 때만)
class _AttentionCard extends StatelessWidget {
  const _AttentionCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 6),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: const Color(0xFFFFE4B0)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Row(children: [
            Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFFB27812)),
            SizedBox(width: 6),
            Text('확인할 것', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF8A5A00))),
          ]),
          const SizedBox(height: 6),
          ...children,
        ]),
      );
}

/// '확인할 것' 한 줄: 제목 · 설명 · 버튼 (아래에 고르는 칸이 붙을 수 있음)
class _TodoRow extends StatelessWidget {
  const _TodoRow({required this.title, required this.detail, this.actions = const [], this.below});
  final String title;
  final String detail;
  final List<Widget> actions;
  final Widget? below;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.divider))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
                const SizedBox(height: 2),
                Text(detail, style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.4)),
              ]),
            ),
            for (final (i, a) in actions.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              a,
            ],
          ]),
          if (below != null) ...[const SizedBox(height: 6), below!],
        ]),
      );
}

/// 줄 끝의 작은 버튼 ([이름 넣기], [제외] 등)
class _TinyButton extends StatelessWidget {
  const _TinyButton(this.label, {required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.secondaryBtnFg,
          side: const BorderSide(color: AppColors.border),
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
        ),
        child: Text(label),
      );
}

/// 명세표 단위 고르기 (개·판·망·팩·병·봉·박스·kg·g·L·ml)
class _UnitDropdown extends StatelessWidget {
  const _UnitDropdown({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = [if (!AppState.lineUnits.contains(value)) value, ...AppState.lineUnits];
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 8, right: 2),
      decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(10), color: Colors.white),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          iconSize: 18,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink),
          items: [for (final u in options) DropdownMenuItem(value: u, child: Text(u))],
          onChanged: (u) {
            if (u != null && u != value) onChanged(u);
          },
        ),
      ),
    );
  }
}

/// 규격이 무게(5kg 박스)인데 우리 품목이 '개' 단위일 때: 1박스에 든 개수 → 개당 무게 자동 계산
class _AutoWeightRow extends StatefulWidget {
  const _AutoWeightRow({required this.index, required this.line});
  final int index;
  final ReceiptLine line;

  @override
  State<_AutoWeightRow> createState() => _AutoWeightRowState();
}

class _AutoWeightRowState extends State<_AutoWeightRow> {
  final _n = TextEditingController();

  @override
  void dispose() {
    _n.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final l = widget.line;
    final n = double.tryParse(_n.text.trim());
    final preview = n == null || n <= 0 ? '' : ' → 개당 약 ${fmt(((l.basePerPack / n) * 10).round() / 10)}g';
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: const Color(0xFFFFF8E6), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('개당 무게 자동 계산: 1${l.unitText}(${l.spec.isEmpty ? '${fmt(l.basePerPack)}g' : l.spec})에 몇 개 들어 있나요?$preview',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF8A5A00))),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _n,
              keyboardType: TextInputType.number,
              decoration: fieldDecoration(hint: '개수 (예: 25)'),
              style: const TextStyle(fontSize: 13),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            height: 42,
            child: FilledButton(
              onPressed: () {
                final err = s.setPiecesPerPack(widget.index, _n.text);
                toast(context, err ?? '개당 무게를 저장했어요. (환산출처: 명세표 규격 ÷ 개수)');
              },
              child: const Text('계산'),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// 3단계 품목 한 줄: 실물 수량 + 원탭 [확인] 버튼 + 사진 + 일치 여부
class _LineActualRow extends StatelessWidget {
  const _LineActualRow({required this.index, required this.line});
  final int index;
  final ReceiptLine line;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final l = line;
    final name = s.itemById(l.itemId ?? '')?.name ?? l.name;
    final d = l.diff;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink)),
            const SizedBox(height: 2),
            Text(
              '명세표 ${l.expected}${l.unitText} · ${d == 0 ? '일치' : d < 0 ? '${-d}${l.unitText} 부족' : '$d${l.unitText} 초과'}',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: d == 0 ? AppColors.teal : AppColors.red),
            ),
          ]),
        ),
        _PhotoSlotButton(slot: 'line_$index', label: name),
        const SizedBox(width: 6),
        SizedBox(
          height: 34,
          child: FilledButton(
            onPressed: d == 0 ? null : () => s.confirmLine(index),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
            child: Text(d == 0 ? '✓' : '확인', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ),
        ),
        const SizedBox(width: 6),
        QtyInput(
          key: ValueKey('a-$index-${l.actual}'),
          initial: l.actual < 0 ? '' : '${l.actual}',
          suffix: l.unitText,
          onChanged: (v) => s.setReceiptQty('a:$index', v),
          onDone: s.refresh,
        ),
      ]),
    );
  }
}

// ---------------- 입고 사진 ----------------

/// 사진 크게 보기 (두 손가락으로 확대 가능)
void _showPhoto(BuildContext context, String path, {VoidCallback? onRetake}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: InteractiveViewer(child: Image.file(File(path), fit: BoxFit.contain))),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (onRetake != null)
                TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    onRetake();
                  },
                  child: const Text('다시 찍기', style: TextStyle(color: Colors.white)),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('닫기', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// 저장된 사진 미리보기 (모서리 둥근 사각형)
class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({required this.path, this.width = double.infinity, required this.height, this.onTap});
  final String path;
  final double width;
  final double height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.file(
          File(path),
          key: ValueKey(path),
          width: width,
          height: height,
          fit: BoxFit.cover,
          cacheWidth: 800, // 화면 표시용으로 줄여서 메모리 절약
          errorBuilder: (_, _, _) => Container(
            width: width,
            height: height,
            color: AppColors.thumbBg,
            alignment: Alignment.center,
            child: const SubText('사진을 불러올 수 없어요'),
          ),
        ),
      ),
    );
  }
}

/// 3단계 실물 사진 칸: 사진이 없으면 카메라 버튼, 있으면 썸네일 (누르면 크게 보기/다시 찍기)
class _PhotoSlotButton extends StatelessWidget {
  const _PhotoSlotButton({required this.slot, this.label = '실물'});
  final String slot;
  final String label; // 촬영 화면 제목에 쓸 품목명

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final path = s.photos[slot];

    // 카메라로 찍을지, 휴대폰에 있는 사진 파일을 불러올지 고른다
    Future<void> shoot() async {
      final choice = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('카메라로 촬영'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('파일에서 불러오기'),
              onTap: () => Navigator.pop(ctx, 'file'),
            ),
          ]),
        ),
      );
      if (choice == null || !context.mounted) return;
      String? temp;
      if (choice == 'camera') {
        temp = await Navigator.of(context).push<String>(
          MaterialPageRoute(builder: (_) => CameraCaptureScreen(title: '$label 실물 촬영')),
        );
      } else {
        try {
          temp = await pickImageFile();
        } catch (e) {
          if (context.mounted) toast(context, '파일을 열지 못했어요. ($e)');
          return;
        }
      }
      if (temp == null) return; // 닫기·취소
      final msg = await s.savePhoto(slot, temp);
      if (context.mounted) toast(context, msg);
    }

    if (path != null) {
      return Semantics(
        button: true,
        label: '실물 사진 보기',
        child: _PhotoPreview(
          path: path,
          width: 40,
          height: 40,
          onTap: () => _showPhoto(context, path, onRetake: shoot),
        ),
      );
    }
    return Semantics(
      button: true,
      label: '실물 사진 찍기',
      child: Material(
        color: AppColors.iconBtnBg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: shoot,
          child: const SizedBox(
            width: 40,
            height: 40,
            child: Center(child: AppIcon('camera', size: 18, color: AppColors.iconBtnFg)),
          ),
        ),
      ),
    );
  }
}

/// 1단계 명세표 촬영 칸: 사진이 없으면(또는 다시 찍기 중이면) 실시간 카메라, 있으면 찍은 사진.
/// 카메라 화면 높이는 전체 화면의 1/3.
class _InvoiceCapture extends StatefulWidget {
  const _InvoiceCapture();

  @override
  State<_InvoiceCapture> createState() => _InvoiceCaptureState();
}

class _InvoiceCaptureState extends State<_InvoiceCapture> {
  final _handle = LiveCameraHandle();
  bool _retaking = false;
  bool _busy = false;

  Future<void> _shoot(AppState s) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? msg;
    try {
      final file = await _handle.capture();
      if (file == null) {
        msg = '카메라가 아직 준비되지 않았어요.';
      } else {
        msg = await s.savePhoto('invoice', file.path);
        if (mounted) _retaking = false;
      }
    } catch (e) {
      msg = '촬영에 실패했어요. ($e)';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    toast(context, msg);
  }

  /// 휴대폰에 있는 명세표 사진 파일 불러오기 (갤러리·다운로드 폴더 등)
  Future<void> _pick(AppState s) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? msg;
    try {
      final path = await pickImageFile();
      if (path != null) {
        msg = await s.savePhoto('invoice', path);
        if (mounted) _retaking = false;
      }
    } catch (e) {
      msg = '파일을 열지 못했어요. ($e)';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    toast(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final invoice = s.photos['invoice'];
    final height = MediaQuery.sizeOf(context).height / 3;
    // 입고 탭을 보고 있을 때만 카메라를 켬 (다른 탭에서는 꺼서 배터리 절약)
    final onIntakeTab = s.tab == AppState.tabIntake;
    if (invoice != null && !_retaking) {
      return Column(
        children: [
          _PhotoPreview(path: invoice, height: height, onTap: () => _showPhoto(context, invoice)),
          const SizedBox(height: 10),
          AppButton(
            label: '다시 찍기',
            secondary: true,
            full: true,
            icon: const AppIcon('camera', size: 16),
            onPressed: () => setState(() => _retaking = true),
          ),
          const SizedBox(height: 8),
          AppButton(
            label: '다른 파일 불러오기',
            secondary: true,
            full: true,
            icon: const Icon(Icons.folder_open_outlined, size: 16),
            onPressed: _busy ? null : () => _pick(s),
          ),
        ],
      );
    }
    return Column(
      children: [
        if (onIntakeTab)
          LiveCamera(height: height, recognizeText: true, handle: _handle)
        else
          SizedBox(height: height),
        const SizedBox(height: 10),
        AppButton(
          label: _busy ? '저장 중…' : '촬영하기',
          full: true,
          icon: const AppIcon('camera', size: 16),
          onPressed: _busy ? null : () => _shoot(s),
        ),
        const SizedBox(height: 8),
        AppButton(
          label: '파일에서 불러오기',
          secondary: true,
          full: true,
          icon: const Icon(Icons.folder_open_outlined, size: 16),
          onPressed: _busy ? null : () => _pick(s),
        ),
        if (_retaking && invoice != null) ...[
          const SizedBox(height: 8),
          AppButton(
            label: '취소 (이전 사진 유지)',
            secondary: true,
            full: true,
            onPressed: () => setState(() => _retaking = false),
          ),
        ],
      ],
    );
  }
}
