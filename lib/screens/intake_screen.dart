import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart' show BarcodeCheck, ReceiptLine;
import '../models/item.dart' show ExpectedDelivery;
import '../services/llm_service.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/app_icon.dart';
import '../widgets/barcode_form.dart';
import '../widgets/barcode_image.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import '../widgets/image_pick.dart';
import '../widgets/live_camera.dart';
import 'barcode_scan_screen.dart';
import 'camera_capture_screen.dart';
import 'cost_screen.dart' show signedPct;
import 'report_screen.dart';
import 'item_add_screen.dart';
import 'settings_screen.dart' show SupplierEditScreen;

/// 명세표 거래처 [수정]: 명세표 값을 채운 거래처 등록 화면 → 저장하면 이번 명세표에 연결
Future<void> editInvoiceSupplier(BuildContext context) async {
  final s = context.read<AppState>();
  final before = {for (final x in s.suppliers) x.id};
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => SupplierEditScreen(initialName: s.invoiceSupplierName, initialBiz: s.invoiceOcr?.supplierBiz ?? '', backLabel: '입고 검수'),
  ));
  if (!context.mounted) return;
  s.linkInvoiceSupplier(before);
  if (!s.supplierUnregistered) toast(context, '거래처 ‘${s.invoiceSupplier!.name}’를 등록했어요.');
}

const _stepLabels = ['명세표', 'OCR 확인', '실물 확인', '대조·승인', '완료'];

/// 입고 검수 5단계 (HTML의 intake())
class IntakeScreen extends StatelessWidget {
  const IntakeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // 명세표 인식 결과가 없으면 2~4단계 화면을 보여주지 않고 1단계(명세표)로
    final step = (s.intakeStep >= 1 && s.intakeStep <= 3 && s.invoiceOcr == null && !s.receiptApproved && !s.manualIntake) ? 0 : s.intakeStep;
    // 발주한 물건(주문대로 입고)은 입고 예정 → 받은 수량 → 완료 3단계
    final order = s.fromExpected;
    final labels = order ? const ['입고 예정', '받은 수량', '완료'] : _stepLabels;
    final shown = order ? (step >= 4 ? 2 : (step >= 1 ? 1 : 0)) : step;
    final header = <Widget>[
      ScreenTitle(order ? '주문대로 입고' : '입고 검수', trailing: AppBadge('STEP ${shown + 1} / ${labels.length}', type: BadgeType.blue)),
      StepProgress(index: shown, labels: labels),
    ];
    final body = switch (step) {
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
      ];

  // 2단계: OCR 결과 확인·수정
  List<Widget> _step1(BuildContext context, AppState s) {
    if (s.manualIntake) return s.fromExpected ? _orderStep1(context, s) : _manualStep1(context, s);
    final r = s.receipt;
    final invoice = s.photos['invoice'];
    return [
      if (invoice != null) ...[
        GestureDetector(
          onTap: () => _showPhoto(context, invoice),
          child: AppCard(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                _PhotoPreview(path: invoice, width: 56, height: 56),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('촬영한 입고명세표', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.ink)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
      ],
      // 이미 입고한 명세표면 막고 취소만 할 수 있게
      if (s.duplicateBlock != null) ...[
        const SizedBox(height: 10),
        NoticeBox(s.duplicateBlock!, type: NoticeType.danger),
        const SizedBox(height: 8),
        AppButton(
          label: '입고 취소',
          full: true,
          onPressed: () {
            s.cancelIntake();
            toast(context, '입고 등록을 취소했어요.');
          },
        ),
      ],
      if (s.invoiceByAi) ...[
        const SizedBox(height: 10),
        NoticeBox('🤖 AI(${LlmService.modelName})가 손글씨를 읽어 정리한 결과예요.', type: NoticeType.warn),
      ],
      if (s.invoiceOcr != null) ...[
        const SizedBox(height: 10),
        const _InvoiceCheckCard(),
      ],
      const SizedBox(height: 12),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SmallTitle('명세표 정보'),
            if (s.ocrMissing.isNotEmpty) ...[
              NoticeBox('수량을 읽지 못한 품목: ${s.ocrMissing.join(', ')}', type: NoticeType.warn),
              const SizedBox(height: 12),
            ],
            LabeledField(label: '명세서 입고일', initialValue: r.date, onChanged: (v) => r.date = v),
            const HLine(),
            SmallTitle('입고 품목 ${r.lines.length}개 (명세표 기준)'),
            // 처음 보는 품목이 여러 개면 한 번에 등록
            if (r.lines.where((l) => !l.excluded && (l.itemId == null || s.itemById(l.itemId!) == null)).length > 1) ...[
              AppButton(
                label: '새 품목 ${r.lines.where((l) => !l.excluded && (l.itemId == null || s.itemById(l.itemId!) == null)).length}개 한 번에 등록',
                full: true,
                onPressed: () {
                  final n = s.registerAllUnknownLines();
                  toast(context, '새 품목 $n개를 등록했어요. 승인하면 이번 입고 수량이 재고에 들어가요.');
                },
              ),
              const SizedBox(height: 8),
            ],
            if (r.lines.isEmpty) const SubText('명세표에서 품목을 찾지 못했어요.'),
            for (final (i, l) in r.lines.indexed) ...[
              if (i > 0) const HLine(),
              _LineEditor(index: i, line: l),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (s.priceChanges.isNotEmpty) ...[
        NoticeBox('단가가 바뀐 품목이 있어요\n${s.priceChanges.map((c) => '· ${s.priceChangeText(c)}').join('\n')}', type: NoticeType.warn),
        const SizedBox(height: 10),
      ],
      ..._blockers([s.receiptLineBlockStep1]),
      _navRow([
        _prevButton(s),
        AppButton(label: '다음 →', full: true, dense: true, onPressed: () => _next(context, s)),
      ]),
    ];
  }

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

  // 3단계: 실물 검수 (명세표 품목마다)
  List<Widget> _step2(BuildContext context, AppState s) {
    final r = s.receipt;
    const methods = [('barcode', '바코드'), ('manual', '원탭 확인')];
    final active = [for (final (i, l) in r.lines.indexed) if (!l.excluded) (i, l)];
    return [
      const SmallTitle('실물 검수 방법'),
      Row(
        children: [
          for (final (i, (key, name)) in methods.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _MethodOption(label: name, selected: r.method == key, onTap: () => s.setMethod(key))),
          ],
        ],
      ),
      const SizedBox(height: 14),
      if (r.method == 'barcode') ...[const _BarcodeScanCard(), const SizedBox(height: 10)],
      if (r.method == 'manual') ...[
        AppButton(label: '모두 명세표 수량대로 확인', secondary: true, full: true, onPressed: s.confirmAllLines),
        const SizedBox(height: 10),
      ],
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SmallTitle('실물 확인 수량 (${active.length}개 품목)'),
            for (final (n, (i, l)) in active.indexed) ...[
              if (n > 0) const HLine(),
              _LineActualRow(index: i, line: l, oneTap: r.method == 'manual'),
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
              child: Row(children: [
                Expanded(child: Text(e.supplier, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
                Text([if (e.invoiceNo.isNotEmpty) e.invoiceNo, if (e.summary.isNotEmpty) e.summary].join(' · '),
                    style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                if (onStart != null && e.lines.isNotEmpty) ...[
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
            ),
        ]),
      );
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

/// 3단계 바코드 검수 칸: 스캔 시작 버튼 + 지금까지 읽은 결과
class _BarcodeScanCard extends StatelessWidget {
  const _BarcodeScanCard();

  /// 사진을 찍거나 불러와 바코드를 읽고, 등록된 바코드·명세표 품목과 대조 (지금은 화면에서 쓰지 않음)
  // ignore: unused_element
  Future<void> _checkPhoto(BuildContext context, {required bool camera}) async {
    final s = context.read<AppState>();
    String? path;
    if (camera) {
      path = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const CameraCaptureScreen(title: '바코드 사진 대조')),
      );
    } else {
      try {
        path = await pickImageFile();
      } catch (e) {
        if (context.mounted) toast(context, '사진을 열지 못했어요. ($e)');
        return;
      }
    }
    if (path == null || !context.mounted) return;
    List<String> codes;
    try {
      codes = await readBarcodesFromImage(path);
    } catch (e) {
      if (context.mounted) toast(context, '바코드를 읽지 못했어요. ($e)');
      return;
    }
    if (!context.mounted) return;
    if (codes.isEmpty) {
      toast(context, '사진에서 바코드를 찾지 못했어요.');
      return;
    }
    final res = s.checkPhotoBarcodes(codes);
    final ok = res.where((c) => c.verdict == 'match').length;
    toast(context, '바코드 ${res.length}개 · 일치 $ok개${res.length > ok ? ' · 확인 필요 ${res.length - ok}개' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.receipt;
    // 명세표에 없는 품목은 따로 표시만 (재고 반영은 하지 않음)
    final onReceipt = {for (final l in r.lines) if (l.itemId != null) l.itemId!};
    final extra = r.scanned.entries.where((e) => !onReceipt.contains(e.key)).toList();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Expanded(child: Text('바코드 스캔', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
            AppBadge(r.scanCount == 0 ? '스캔 전' : '${r.scanCount}회 스캔', type: r.scanCount == 0 ? BadgeType.gray : BadgeType.green),
          ]),
          if (extra.isNotEmpty) ...[
            const SizedBox(height: 10),
            NoticeBox(
              '명세표에 없는 품목: ${extra.map((e) => '${s.itemById(e.key)?.name ?? e.key} ${fmt(e.value)}${s.itemById(e.key)?.unit ?? ''}').join(', ')}',
              type: NoticeType.info,
            ),
          ],
          // 바코드를 잘못 등록했을 수 있음: 명세표에 없는 품목으로 찍혔거나, 남는 품목과 안 찍힌 품목이 함께 있음
          if (s.suspectCodes.isNotEmpty) ...[
            const SizedBox(height: 10),
            NoticeBox(
              '바코드를 잘못 등록했을 수 있어요. '
              '${s.unscannedLines.isEmpty ? '' : '아직 안 찍힌 품목: ${s.unscannedLines.map((l) => s.itemById(l.itemId!)?.name ?? l.name).join(', ')}. '}'
              '아래 ‘확인 필요’ 바코드의 [바꾸기]를 눌러 맞는 품목을 골라 주세요.',
              type: NoticeType.warn,
            ),
          ],
          if (r.codeCount.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('스캔한 바코드', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 4),
            for (final e in r.codeCount.entries) _ScannedCodeRow(code: e.key, count: e.value, suspect: s.suspectCodes.contains(e.key)),
          ],
          const SizedBox(height: 12),
          AppButton(
            label: r.scanCount == 0 ? '바코드 스캔 시작' : '이어서 스캔',
            full: true,
            icon: const Icon(Icons.qr_code_scanner, size: 16),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const BarcodeScanScreen(title: '입고 바코드 스캔', continuous: true)),
            ),
          ),
          // [사진 찍어 대조]·[사진 불러와 대조]는 개발 중 시험용이라 화면에서 뺌 (바코드 스캔만 사용).
          // 다시 쓰려면 _checkPhoto(context, camera: true/false)를 부르는 버튼을 여기에 넣으면 됨.
          if (r.photoChecks.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('사진 바코드 대조', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 6),
            for (final c in r.photoChecks.take(10)) _CheckLine(check: c),
          ],
          // 명세표 품목별: 바코드로 확인했는지
          if (r.scanCount > 0 || r.photoChecks.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('명세표 품목별 바코드 확인', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 6),
            for (final l in r.activeLines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(child: Text(s.itemById(l.itemId ?? '')?.name ?? l.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
                  if (l.itemId != null && (r.scanned[l.itemId!] ?? 0) > 0)
                    AppBadge('일치 · 실물 ${l.actual}${l.unitText}', type: l.actual == l.expected ? BadgeType.green : BadgeType.yellow)
                  else if (l.itemId != null && s.barcodesOf(l.itemId!).isEmpty)
                    const AppBadge('바코드 미등록', type: BadgeType.gray)
                  else
                    const AppBadge('아직 확인 안 됨', type: BadgeType.gray),
                ]),
              ),
          ],
          if (r.scanCount > 0) ...[
            const SizedBox(height: 8),
            AppButton(
              label: '스캔 결과 지우기',
              secondary: true,
              full: true,
              onPressed: () async {
                final ok = await confirmDialog(context, '스캔한 수량을 모두 지우고 처음부터 셀까요?');
                if (ok) s.resetIntakeScan();
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// 스캔한 바코드 한 줄: 번호 끝자리 → 품목 ×횟수, [바꾸기] (잘못 등록한 바코드를 그 자리에서 고침)
class _ScannedCodeRow extends StatelessWidget {
  const _ScannedCodeRow({required this.code, required this.count, required this.suspect});
  final String code;
  final int count;
  final bool suspect;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final b = s.barcodeFor(code);
    final item = b == null ? null : s.itemById(b.itemId);
    final tail = code.substring(math.max(0, code.length - 4));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Expanded(
          child: Text('…$tail → ${item?.name ?? '-'} · $count회',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: suspect ? AppColors.red : AppColors.ink)),
        ),
        if (suspect) const AppBadge('확인 필요', type: BadgeType.red),
        TextButton(
          onPressed: b == null
              ? null
              : () async {
                  final id = await pickItemForBarcode(context, code);
                  if (id == null || id.isEmpty || !context.mounted) return;
                  final err = s.reassignBarcode(code, id);
                  toast(context, err ?? '바코드 …$tail 을(를) ‘${s.itemById(id)?.name ?? ''}’(으)로 바꾸고 이번 입고 수량도 옮겼어요.');
                },
          child: const Text('바꾸기', style: TextStyle(fontSize: 12.5)),
        ),
      ]),
    );
  }
}

/// 명세표 품목을 우리 매장 품목으로 추가 (이름·단위 미리 채움). 이번 입고 수량은 승인할 때 들어감
Future<void> quickAddFromLine(BuildContext context, ReceiptLine l) async {
  final s = context.read<AppState>();
  final desc = l.specText;
  final added = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => ItemAddScreen(
      backLabel: '입고 검수',
      initialName: l.name.replaceAll(RegExp(r'\(.*?\)'), '').trim(),
      initialDesc: desc,
      initialUnit: l.baseUnit,
      initialQty: '0',
    ),
  ));
  if (!context.mounted) return;
  s.rematchReceiptLines();
  if (added == true) toast(context, '‘${l.name}’ 품목을 추가했어요.');
}

/// 명세표 검수: ① 받는 업체(우리 매장) ② 거래처(공급자, 처음 보면 자동 저장)
class _InvoiceCheckCard extends StatelessWidget {
  const _InvoiceCheckCard();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ocr = s.invoiceOcr!;
    final store = s.member?.storeName ?? '';
    final recipientOk = s.recipientMatched;
    final recipientDone = recipientOk || s.recipientConfirmed;
    final supplierOk = !s.supplierUnregistered;
    final todo = (recipientDone ? 0 : 1) + (supplierOk ? 0 : 1);
    final supName = s.invoiceSupplierName;

    void cancel() {
      s.cancelIntake();
      toast(context, '입고 등록을 취소했어요.');
    }

    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('명세표 검수', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          AppBadge(todo == 0 ? '확인 완료' : '확인 필요 $todo건', type: todo == 0 ? BadgeType.green : BadgeType.red),
        ]),
        const SizedBox(height: 12),

        // ① 받는 업체
        _CheckRow(
          no: 1,
          title: '받는 업체 (우리 매장)',
          value: s.recipientMissing ? '명세표에 없음 (미기재)' : (s.invoiceRecipient ?? ''),
          detail: store.isEmpty ? '' : '우리 매장: $store',
          state: recipientOk ? _Check.ok : (s.recipientConfirmed ? _Check.approved : _Check.fail),
          stateText: recipientOk ? '일치' : (s.recipientConfirmed ? '사용자 승인' : (s.recipientMissing ? '미기재' : '불일치')),
        ),
        if (!recipientDone) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: AppButton(label: '우리 매장이 맞아요', full: true, dense: true, onPressed: s.confirmRecipient)),
            const SizedBox(width: 8),
            Expanded(child: AppButton(label: '입고 취소', secondary: true, full: true, dense: true, onPressed: cancel)),
          ]),
        ],
        const SizedBox(height: 10),
        const HLine(),
        const SizedBox(height: 10),

        // ② 거래처: 승인 → 명세표 값으로 자동 등록 / 수정 → 거래처 등록 화면에서 확인 후 등록
        _CheckRow(
          no: 2,
          title: '거래처 (공급자)',
          value: supName.isEmpty ? '읽지 못함' : supName,
          detail: [
            if (ocr.supplierBiz != null) '사업자 ${ocr.supplierBiz}',
            supplierOk ? '등록된 거래처: ${s.invoiceSupplier!.name}' : '거래처 목록에 없어요',
          ].join(' · '),
          state: supplierOk ? _Check.ok : (recipientDone ? _Check.fail : _Check.waiting),
          stateText: supplierOk ? (s.supplierAutoAdded ? '새로 저장' : '등록됨') : (recipientDone ? '미등록' : null),
        ),
        // 명세표 값으로 자동 저장한 새 거래처: 전화번호 등은 나중에 [수정]에서
        if (supplierOk && s.supplierAutoAdded) ...[
          const SizedBox(height: 6),
          Row(children: [
            const Expanded(child: SubText('명세표의 상호·사업자번호로 거래처를 자동 저장했어요.')),
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SupplierEditScreen(supplierId: s.invoiceSupplier!.id, backLabel: '입고 검수'),
              )),
              child: const Text('수정', style: TextStyle(fontSize: 12.5)),
            ),
          ]),
        ],
        if (!supplierOk && recipientDone) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: AppButton(
                label: '승인',
                full: true,
                dense: true,
                onPressed: () {
                  final err = s.approveInvoiceSupplier();
                  toast(context, err ?? '거래처 ‘$supName’를 등록했어요.');
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: AppButton(label: '수정', secondary: true, full: true, dense: true, onPressed: () => editInvoiceSupplier(context))),
          ]),
        ],
      ]),
    );
  }
}

enum _Check { ok, approved, fail, waiting }

/// 검수 한 줄: 번호 · 상태 아이콘 · 제목/값 · 상태 배지
class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.no, required this.title, required this.value, required this.detail, required this.state, required this.stateText});
  final int no;
  final String title, value, detail;
  final String? stateText;
  final _Check state;

  @override
  Widget build(BuildContext context) {
    final (icon, color, badge) = switch (state) {
      _Check.ok => (Icons.check_circle, AppColors.teal, BadgeType.green),
      _Check.approved => (Icons.verified_user, const Color(0xFFC98B18), BadgeType.yellow),
      _Check.fail => (Icons.error, AppColors.red, BadgeType.red),
      _Check.waiting => (Icons.schedule, AppColors.muted, BadgeType.gray),
    };
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: color, size: 26),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$no. $title', style: const TextStyle(fontSize: 11.5, color: AppColors.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: state == _Check.fail ? AppColors.red : AppColors.ink)),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 2),
            SubText(detail),
          ],
        ]),
      ),
      if (stateText != null) AppBadge(stateText!, type: badge),
    ]);
  }
}

/// 2단계 품목 한 줄: 명세표 품목 → 우리 매장 품목 연결 상태 + 명세표 수량
class _LineEditor extends StatelessWidget {
  const _LineEditor({required this.index, required this.line});
  final int index;
  final ReceiptLine line;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final l = line;
    final item = l.itemId == null ? null : s.itemById(l.itemId!);
    final (badge, type) = l.excluded
        ? ('제외', BadgeType.gray)
        : item == null
            ? ('미등록 품목', BadgeType.red)
            : l.perPack == null
                ? ('환산 불가', BadgeType.yellow)
                : ('등록 품목', BadgeType.green);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.name, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: l.excluded ? AppColors.muted : AppColors.ink)),
              const SizedBox(height: 2),
              SubText([
                if (l.specText.isNotEmpty) l.specText,
                if (item != null && !l.excluded) '→ ${item.name}${l.perPack == null ? '' : ' (1${l.unitText} = ${fmt(l.perPack!)}${item.unit})'}',
              ].join('  ')),
            ]),
          ),
          AppBadge(badge, type: type),
          const SizedBox(width: 8),
          QtyInput(
            key: ValueKey('e-$index-${l.expected}'),
            initial: l.expected < 0 ? '' : '${l.expected}',
            suffix: '',
            onChanged: (v) => s.setReceiptQty('e:$index', v),
            onDone: s.refresh,
          ),
          _UnitDropdown(value: l.unitText, onChanged: (u) => s.setLineUnit(index, u)),
        ]),
        if (!l.excluded && item != null && l.perPack == null && s.canAutoWeight(l)) ...[
          const SizedBox(height: 6),
          _AutoWeightRow(index: index, line: l),
        ],
        // 등록된 품목: 바코드 등록 상태 + 덤 표시
        if (!l.excluded && item != null) ...[
          const SizedBox(height: 4),
          Row(children: [
            _LineBarcodeChip(line: l),
            const Spacer(),
            if (l.free) ...[
              const AppBadge('덤·서비스 0원', type: BadgeType.blue),
              TextButton(onPressed: () => s.setLineFree(index, false), child: const Text('덤 아님', style: TextStyle(fontSize: 12))),
            ] else
              TextButton(
                onPressed: () => s.setLineFree(index, true),
                child: Text(l.unitPrice == null ? '덤(0원)으로 표시' : '단가 ${fmt(l.unitPrice!)}원 · 덤 표시', style: const TextStyle(fontSize: 11.5)),
              ),
          ]),
        ],
        if (!l.excluded && item == null) ...[
          const SizedBox(height: 8),
          AppButton(
            label: '새 품목으로 바로 등록',
            full: true,
            onPressed: () async {
              final err = s.registerLineAsItem(index);
              // 바코드는 따로 등록하지 않아도 됨: 검수에서 처음 찍을 때 품목을 고르면 그때 등록
              toast(context, err ?? '‘${l.name}’ 품목을 등록했어요.');
            },
          ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: AppButton(label: '자세히 입력', secondary: true, full: true, onPressed: () => quickAddFromLine(context, l))),
            const SizedBox(width: 8),
            Expanded(child: AppButton(label: '제외', secondary: true, full: true, onPressed: () => s.setLineExcluded(index, true))),
          ]),
        ],
        if (l.excluded)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => s.setLineExcluded(index, false), child: const Text('제외 취소', style: TextStyle(fontSize: 12))),
          ),
      ]),
    );
  }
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

/// 사진 바코드 대조 한 줄: 번호 · 결과 (미등록이면 [등록])
class _CheckLine extends StatelessWidget {
  const _CheckLine({required this.check});
  final BarcodeCheck check;

  @override
  Widget build(BuildContext context) {
    final c = check;
    final (icon, color, text) = switch (c.verdict) {
      'match' => (Icons.check_circle, AppColors.teal, '${c.itemName} · 명세표 품목과 일치${c.added.isEmpty ? '' : ' (${c.added})'}'),
      'notOnInvoice' => (Icons.error, AppColors.red, '${c.itemName} · 등록된 바코드지만 명세표에 없음'),
      _ => (Icons.help, AppColors.warn, '등록되지 않은 바코드'),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: color)),
            Text(c.code, style: const TextStyle(fontSize: 11, color: AppColors.muted, letterSpacing: 0.5)),
          ]),
        ),
        if (c.verdict == 'unregistered')
          TextButton(
            onPressed: () async {
              final saved = await showBarcodeForm(context, code: c.code);
              if (!saved || !context.mounted) return;
              final again = context.read<AppState>().checkPhotoBarcodes([c.code]);
              toast(context, again.first.verdict == 'match' ? '등록하고 대조했어요: 일치' : '바코드를 등록했어요.');
            },
            child: const Text('등록', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ),
      ]),
    );
  }
}

/// 명세표 품목 바코드 등록: 카메라로 찍어 번호 확인 → 이 품목에 등록 (1번 스캔 = 명세표 1단위)
Future<void> registerLineBarcode(BuildContext context, ReceiptLine l) async {
  final s = context.read<AppState>();
  final id = l.itemId;
  if (id == null) return;
  final name = s.itemById(id)?.name ?? l.name;
  final code = await Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => BarcodeScanScreen(title: '‘$name’ 바코드 등록')),
  );
  if (code == null || !context.mounted) return;
  final err = s.addBarcodeForLine(l, code);
  toast(context, err ?? '‘$name’ 바코드를 등록했어요. (1번 스캔 = 1${l.unitText})');
}

/// 2단계 품목 줄: 바코드 등록됨(번호 끝자리) / [바코드 등록] 버튼
class _LineBarcodeChip extends StatelessWidget {
  const _LineBarcodeChip({required this.line});
  final ReceiptLine line;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final codes = s.barcodesOf(line.itemId ?? '');
    if (codes.isNotEmpty) {
      final c = codes.first.code;
      return AppBadge('바코드 ✓ …${c.substring(math.max(0, c.length - 4))}${codes.length > 1 ? ' 외 ${codes.length - 1}' : ''}', type: BadgeType.green);
    }
    // 바코드는 선택 사항: 등록 버튼을 줄마다 보여 주지 않음 (검수 스캔 중 처음 찍을 때 품목을 고르면 등록)
    return const SizedBox.shrink();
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

/// 3단계 품목 한 줄: 실물 수량 (원탭 확인이면 [확인] 버튼) + 사진 + 일치 여부
class _LineActualRow extends StatelessWidget {
  const _LineActualRow({required this.index, required this.line, required this.oneTap});
  final int index;
  final ReceiptLine line;
  final bool oneTap;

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
        if (oneTap) ...[
          SizedBox(
            height: 34,
            child: FilledButton(
              onPressed: d == 0 ? null : () => s.confirmLine(index),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
              child: Text(d == 0 ? '✓' : '확인', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            ),
          ),
          const SizedBox(width: 6),
        ],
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

/// 검수 방법 선택 버튼 (.method-option)
class _MethodOption extends StatelessWidget {
  const _MethodOption({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.blue : const Color(0xFF677991);
    return Material(
      color: selected ? const Color(0xFFEFF4FF) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(color: selected ? AppColors.blue : const Color(0xFFE1E7F0), width: selected ? 1.6 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 5),
          child: Center(child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color))),
        ),
      ),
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
