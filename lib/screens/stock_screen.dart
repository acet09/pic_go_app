import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/business.dart';
import '../models/item.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'inventory/inventory_dashboard_page.dart' show StockItemCard;
import 'inventory/inventory_dashboard_screen.dart' show InventoryDashboardScreen;
import 'item_add_screen.dart';
import 'usage_screen.dart';

/// 재고 탭: 목록 또는 품목 상세 (HTML의 stock())
class StockScreen extends StatelessWidget {
  const StockScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final id = s.selectedItemId;
    final item = id == null ? null : s.itemById(id);
    if (item == null) return const _StockList();
    return ItemDetail(key: ValueKey('detail-${item.id}'), item: item);
  }
}

/// 재고 목록 = 품목 관리 (품목 추가 · 정보 입력 필요 · 여러 개 삭제를 여기서)
class _StockList extends StatefulWidget {
  const _StockList();

  @override
  State<_StockList> createState() => _StockListState();
}

class _StockListState extends State<_StockList> {
  bool _selecting = false;
  final Set<String> _selected = {};

  // 목록이 길어서 3개씩 한 페이지 (옆으로 밀거나 ‹ › 로 넘김)
  static const _perPage = 3;
  int _page = 0;
  int _slide = 1; // 넘기는 방향 (1: 다음, -1: 이전)

  void _goPage(int p, int pages) {
    if (p < 0 || p >= pages || p == _page) return;
    setState(() {
      _slide = p > _page ? 1 : -1;
      _page = p;
    });
  }

  Future<void> _deleteSelected(AppState s) async {
    if (_selected.isEmpty) return;
    final ok = await confirmDialog(context, '선택한 품목 ${_selected.length}개를 삭제할까요?\n재고와 처리 이력도 함께 지워져요.');
    if (!ok || !mounted) return;
    final n = s.deleteItems(_selected);
    setState(() {
      _selected.clear();
      _selecting = false;
    });
    toast(context, '품목 $n개를 삭제했어요.');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final items = s.visibleItems;
    final lowOnly = s.stockFilter == 'low'; // 홈 '재고 부족 알림 → 전체 보기'로 들어온 경우
    final needOnly = s.stockFilter == 'need'; // '정보 입력 필요' 줄을 눌러 들어온 경우
    final needCount = s.items.where((x) => !s.isItemComplete(x)).length;
    _selected.removeWhere((id) => !s.canDeleteItem(id));
    final title = lowOnly
        ? '부족 품목'
        : needOnly
        ? '정보 입력 필요'
        : '재고 관리';
    return ScreenScroll(
      children: [
        ScreenTitle(
          title,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppBadge(
                lowOnly
                    ? '${items.length}개 부족'
                    : needOnly
                    ? '${items.length}개'
                    : '${s.items.length}개 품목',
                type: lowOnly || needOnly ? BadgeType.red : BadgeType.blue,
              ),
              if (!lowOnly && !needOnly && !_selecting) ...[
                // (재고 대시보드 그래프 바로가기는 뺌: 통계는 홈 '통계 기록'에서)
                const SizedBox(width: 6),
                // 품목 추가
                SizedBox(
                  height: 32,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ItemAddScreen(backLabel: '재고 관리'))),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.blue,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('품목 추가', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ),
                // 더보기: 여러 개 삭제
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: AppColors.muted),
                  tooltip: '더보기',
                  onSelected: (v) {
                    if (v == 'delete') {
                      setState(() {
                        _selecting = true;
                        _selected.clear();
                      });
                    }
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('여러 개 삭제'))],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 정보가 빠진 품목이 있을 때만 한 줄 표시 → 누르면 그 품목만
        if (needCount > 0 && !needOnly && !lowOnly && !_selecting) ...[
          Material(
            color: AppColors.redBg,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => s.setFilter('need'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, size: 18, color: AppColors.red),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '정보 입력 필요 $needCount개',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.red),
                      ),
                    ),
                    const Icon(Icons.chevron_right, size: 20, color: AppColors.red),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextFormField(
          initialValue: s.stockSearch,
          decoration: fieldDecoration(hint: '품목명 검색'),
          style: const TextStyle(fontSize: 13),
          onChanged: s.setSearch,
        ),
        // 보관 구분(전체·냉장·냉동·상온·기타)은 전체 재고에서만
        if (!lowOnly && !needOnly) ...[
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (key, label) in const [('all', '전체'), ('냉장', '냉장'), ('냉동', '냉동'), ('상온', '상온'), ('기타', '기타')]) ...[
                  AppPill(label, active: s.stockFilter == key, onTap: () => s.setFilter(key)),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
        Padding(
          padding: EdgeInsets.only(top: lowOnly || needOnly ? 12 : 9, bottom: 14),
          child: Row(
            children: [
              Expanded(
                child: Text('${items.length}개 표시', style: const TextStyle(fontSize: 10, color: Color(0xFF8492A6))),
              ),
              SortChip('품목명 가나다순', on: s.stockSort == 'name', onTap: s.sortByName),
              const SizedBox(width: 6),
              SortChip(
                s.stockSort == 'qty' ? (s.qtyDesc ? '수량 많은 순 ↓' : '수량 적은 순 ↑') : '수량 정렬 ↕',
                on: s.stockSort == 'qty',
                onTap: s.sortByQty,
              ),
            ],
          ),
        ),
        // 현재 재고 카드 (예전 재고 대시보드의 '현재 재고'를 옮김) · 3개씩 페이지
        Builder(
          builder: (context) {
            if (items.isEmpty) {
              return const AppCard(child: SubText('해당 품목이 없습니다.'));
            }
            final pages = (items.length + _perPage - 1) ~/ _perPage;
            final page = _page.clamp(0, pages - 1);
            final pageItems = items.skip(page * _perPage).take(_perPage).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  // 손가락으로 옆으로 밀어 페이지 넘기기 (책 넘기듯)
                  onHorizontalDragEnd: (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v < -200) _goPage(page + 1, pages);
                    if (v > 200) _goPage(page - 1, pages);
                  },
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (child, anim) => SlideTransition(
                      position: Tween(begin: Offset(0.15 * _slide, 0), end: Offset.zero).animate(anim),
                      child: FadeTransition(opacity: anim, child: child),
                    ),
                    child: Column(
                      key: ValueKey('stock-page-$page-${items.length}'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final x in pageItems) ...[
                          _StockCardRow(
                            item: x,
                            selecting: _selecting,
                            checked: _selected.contains(x.id),
                            needOnly: needOnly,
                            onChanged: (v) => setState(() => v ? _selected.add(x.id) : _selected.remove(x.id)),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
                  ),
                ),
                if (pages > 1)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: '이전 페이지',
                        onPressed: page > 0 ? () => _goPage(page - 1, pages) : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text(
                        '${page + 1} / $pages',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                      IconButton(
                        tooltip: '다음 페이지',
                        onPressed: page < pages - 1 ? () => _goPage(page + 1, pages) : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
              ],
            );
          },
        ),
        if (_selecting) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: '취소',
                  secondary: true,
                  full: true,
                  dense: true,
                  onPressed: () => setState(() {
                    _selecting = false;
                    _selected.clear();
                  }),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: AppButton(
                  label: _selected.isEmpty ? '삭제할 품목을 고르세요' : '선택한 ${_selected.length}개 삭제',
                  full: true,
                  dense: true,
                  onPressed: _selected.isEmpty ? null : () => _deleteSelected(s),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// 재고 목록 카드 한 개: 현재 재고 카드 + (여러 개 삭제 중이면) 체크 + 빠진 정보 안내. 누르면 품목 상세
class _StockCardRow extends StatelessWidget {
  const _StockCardRow({required this.item, required this.selecting, required this.checked, required this.needOnly, required this.onChanged});
  final Item item;
  final bool selecting;
  final bool checked;
  final bool needOnly;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final x = item;
    final canDelete = s.canDeleteItem(x.id);
    final complete = s.isItemComplete(x);
    final extra = <Widget>[
      if (selecting && !canDelete)
        const Text('레시피에 쓰여 삭제 불가', style: TextStyle(fontSize: 11, color: AppColors.muted)),
      if (!complete) ...[
        if (needOnly)
          for (final m in s.missingDetail(x))
            Text('· $m', style: const TextStyle(fontSize: 11, height: 1.4, color: AppColors.red, fontWeight: FontWeight.w600))
        else
          Text('정보 입력 필요 · ${s.missingInfo(x).join(' · ')}',
              style: const TextStyle(fontSize: 11, color: AppColors.red, fontWeight: FontWeight.w700)),
      ],
    ];
    final card = Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: selecting ? (canDelete ? () => onChanged(!checked) : null) : () => s.openItem(x.id),
        child: StockItemCard(
          item: InventoryDashboardScreen.stockItemOf(x, s.history),
          extra: extra.isEmpty ? null : Column(crossAxisAlignment: CrossAxisAlignment.start, children: extra),
        ),
      ),
    );
    if (!selecting) return card;
    return Row(children: [
      Checkbox(value: checked, activeColor: AppColors.red, onChanged: canDelete ? (v) => onChanged(v == true) : null),
      Expanded(child: card),
    ]);
  }
}

/// 품목 상세 + 품목 설정 + 변동 이력
class ItemDetail extends StatefulWidget {
  const ItemDetail({super.key, required this.item, this.backLabel = '재고 목록', this.onBack, this.showDelete = true});
  final Item item;

  /// 뒤로가기 글자와 동작. onBack이 없으면 재고 목록으로 돌아감
  final String backLabel;
  final VoidCallback? onBack;

  /// 맨 아래 [품목 삭제] 버튼 표시
  final bool showDelete;

  @override
  State<ItemDetail> createState() => _ItemDetailState();
}

class _ItemDetailState extends State<ItemDetail> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _safe = TextEditingController(text: fmt(widget.item.safe).replaceAll(',', ''));
  late final _weight = TextEditingController(text: widget.item.unitWeightG == null ? '' : fmt(widget.item.unitWeightG!).replaceAll(',', ''));
  late String _storage = widget.item.storage;
  late String _category = widget.item.category;
  late String _supplierId = widget.item.supplierId; // '' = 거래처 구분 없음

  // 재고 변동 이력 (12/12 밤): 5줄 높이 상자 안에서 스크롤, 끝에 가까워지면 10줄씩 더 그림
  static const _histPage = 5;
  int _histShown = _histPage * 2;
  int _histTotal = 0;
  late final _histScroll = ScrollController()..addListener(_moreHistory);

  void _moreHistory() {
    if (_histShown < _histTotal && _histScroll.position.extentAfter < 120) setState(() => _histShown += 10);
  }

  @override
  void dispose() {
    _name.dispose();
    _safe.dispose();
    _weight.dispose();
    _histScroll.dispose();
    super.dispose();
  }

  Widget _histRow(Item item, HistoryEntry h, bool divider) => TxRow(
    left: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(h.reason, style: const TextStyle(fontWeight: FontWeight.w700)),
        Text('${timeText(h.time)} · 변경 후 ${fmt(h.after)}${item.unit}', style: const TextStyle(fontSize: 10, color: AppColors.muted)),
      ],
    ),
    right: DeltaText('${h.delta >= 0 ? '+' : ''}${fmt(h.delta)}${item.unit}', plus: h.delta >= 0),
    showDivider: divider,
  );

  /// 5줄이 넘으면: 처음 5줄을 보이지 않게 깔아 상자 높이를 맞추고, 그 위에 스크롤 목록
  Widget _histBox(Item item, List<HistoryEntry> hist) {
    final n = _histShown < hist.length ? _histShown : hist.length;
    return Stack(
      children: [
        IgnorePointer(
          child: ExcludeSemantics(
            child: Opacity(
              opacity: 0,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                // 상자 안 5번째 줄도 아래 구분선이 있으므로 같은 모양으로 (높이 1px 차이로 5번째 줄이 잘리지 않게)
                child: Column(children: [for (final h in hist.take(_histPage)) _histRow(item, h, true)]),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Scrollbar(
            controller: _histScroll,
            thumbVisibility: true,
            child: ListView.builder(
              key: const ValueKey('item-history-list'),
              controller: _histScroll,
              padding: const EdgeInsets.only(right: 10),
              itemCount: n,
              itemBuilder: (_, i) => _histRow(item, hist[i], i < hist.length - 1),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final item = widget.item;
    final hist = s.history.where((h) => h.itemId == item.id).toList();
    _histTotal = hist.length;
    return ScreenScroll(
      children: [
        BackLink(widget.backLabel, onTap: widget.onBack ?? s.closeItem),
        Text(item.name, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.8)),
        SubText('${item.category} · ${item.description}'),
        const SizedBox(height: 18),
        // 필수 정보가 빠졌으면 무엇을 채워야 하는지 (아래 품목 설정에서 저장하면 등록 완료)
        if (s.missingInfo(item).isNotEmpty) ...[
          NoticeBox(
            ['정보 입력 필요 ${s.missingInfo(item).length}가지', for (final m in s.missingDetail(item)) '· $m'].join('\n'),
            type: NoticeType.warn,
          ),
          const SizedBox(height: 12),
        ],
        AppCard(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SubText('현재 재고'),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: fmt(item.qty),
                                style: const TextStyle(fontSize: 33, fontWeight: FontWeight.w800, letterSpacing: -0.8),
                              ),
                              TextSpan(
                                text: ' ${item.unit}',
                                style: const TextStyle(fontSize: 12, color: AppColors.muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppBadge(item.isLow ? '부족' : '정상', type: item.isLow ? BadgeType.red : BadgeType.green),
                ],
              ),
              const HLine(),
              _kv('명세서 입고일', item.lastReceived.isEmpty ? '기록 없음' : item.lastReceived),
              const HLine(),
              _kv('실제 처리일', s.lastProcessed(item.id) ?? '기록 없음'),
              const HLine(),
              _kv('보관 장소', item.storage),
              const HLine(),
              _kv('매입 단가', (item.unitCost ?? 0) <= 0 ? '기록 없음' : s.costText(item, item.unitCost!)),
              const HLine(),
              // 공공 도매 시세가 있는 품목만 (가격과 1개월 전 대비 등락)
              if (s.marketOf(item) case final m?) ...[
                _kv(
                  '도매 시세 (${m.dateText})',
                  '${fmt(m.price.roundToDouble())}원/${m.unitText}${m.monthPct == null ? '' : ' · 한 달 전보다 ${m.monthPct!.round() > 0 ? '+' : ''}${m.monthPct!.round()}%'}',
                ),
                const HLine(),
              ],
              // 최근 7일 판매·폐기·추가 소모 기준
              _kv('소진 예상', s.depletionText(item.id) ?? '사용 기록 없음'),
              if (s.dailyUse(item.id) != null) ...[const HLine(), _kv('하루 평균 사용', '${fmt(s.dailyUse(item.id)!)}${item.unit}')],
            ],
          ),
        ),
        // 명세표에서 읽은 매입 단가 기록 (최근 5번)
        if (hist.any((h) => h.kind == '단가')) ...[
          const SectionTitle('단가 기록'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
            child: Column(
              children: [
                for (final (i, h) in hist.where((h) => h.kind == '단가').take(5).indexed)
                  ListRow(
                    title: h.reason.replaceFirst('단가 ', ''),
                    subtitle: '${h.time.month}/${h.time.day} ${timeText(h.time)}',
                    showDivider: i < hist.where((h) => h.kind == '단가').take(5).length - 1,
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        AppButton(
          label: '추가 소모·폐기 입력',
          secondary: true,
          full: true,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => UsageScreen(backLabel: item.name, itemId: item.id),
            ),
          ),
        ),
        const SectionTitle('품목 설정'),
        AppCard(
          child: Column(
            children: [
              // 12/12 밤: 이름 고치기. 메뉴 레시피·정기 발주는 품목ID로 이어져 있어 같이 바뀜
              LabeledField(label: '품목명', controller: _name),
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Align(alignment: Alignment.centerLeft, child: SubText('바꾸면 메뉴 레시피 · 발주 문자에도 새 이름으로 나와요')),
              ),
              LabeledDropdown(
                label: '분류',
                value: _category,
                options: [
                  for (final c in {...itemCategories, if (_category.isNotEmpty) _category}) (c, c),
                ],
                onChanged: (v) => setState(() => _category = v),
              ),
              LabeledField(label: '안전재고 (${item.unit})', controller: _safe, number: true),
              LabeledDropdown(
                label: '보관 구분',
                value: _storage,
                options: [for (final x in storages) (x, x)],
                onChanged: (v) => setState(() => _storage = v),
              ),
              // 12/11 바코드 삭제: 품목의 거래처는 여기서 고름 (재입고 문자·홈 거래처 카드에 씀)
              LabeledDropdown(
                label: '거래처',
                value: s.suppliers.any((x) => x.id == _supplierId) ? _supplierId : '',
                options: [('', '구분 없음'), for (final x in s.suppliers) (x.id, x.name)],
                onChanged: (v) => setState(() => _supplierId = v),
              ),
              if (item.unit == '개') LabeledField(label: '개당 평균 무게 (g)', controller: _weight, number: true),
              // 환산출처: 직접 입력 / 명세표 규격 ÷ 개수
              if (item.unit == '개' && item.weightSource.isNotEmpty && item.unitWeightG != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SubText('현재 ${fmt(item.unitWeightG!)}g · 출처: ${item.weightSource}'),
                ),
              AppButton(
                label: '저장',
                secondary: true,
                full: true,
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  // 이름부터 확인 (안 되면 아무것도 저장하지 않음) → 나머지 설정 → 이름
                  final nameErr = s.itemNameError(item, _name.text);
                  if (nameErr != null) {
                    toast(context, nameErr);
                    return;
                  }
                  final sid = s.suppliers.any((x) => x.id == _supplierId) ? _supplierId : '';
                  final msg = s.saveItemConfig(item, _safe.text, _storage, _weight.text, category: _category, supplierId: sid);
                  if (msg == '저장되었습니다.') {
                    s.renameItem(item, _name.text);
                    _name.text = item.name; // 띄어쓰기 정리된 이름
                  }
                  toast(context, msg);
                },
              ),
            ],
          ),
        ),
        SectionTitle(
          '재고 변동 이력',
          trailing: hist.isEmpty
              ? null
              : Text('${fmt(hist.length.toDouble())}건', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: hist.isEmpty
              ? const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: SubText('이력 없음'))
              : hist.length <= _histPage
              ? Column(children: [for (final (i, h) in hist.indexed) _histRow(item, h, i < hist.length - 1)])
              : _histBox(item, hist),
        ),
        const SizedBox(height: 18),
        AppButton(
          label: '관리자 보정',
          full: true,
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AdjustScreen(item: item))),
        ),
        if (widget.showDelete) ...[
          const SizedBox(height: 10),
          AppButton(
            label: '품목 삭제',
            secondary: true,
            full: true,
            onPressed: () async {
              // 레시피에 쓰이는 품목은 확인 창 없이 바로 이유를 알려 줌
              final used = [
                for (final m in s.menus)
                  if (m.recipe.any((r) => r.itemId == item.id)) m.name,
              ];
              if (used.isNotEmpty) {
                toast(context, '‘${used.join(', ')}’ 레시피에 쓰이고 있어요. 메뉴·레시피에서 먼저 빼 주세요.');
                return;
              }
              final ok = await confirmDialog(context, '‘${item.name}’ 품목을 삭제할까요?\n재고와 처리 이력도 함께 지워져요.');
              if (!ok || !context.mounted) return;
              final err = s.deleteItem(item.id);
              if (err != null) {
                toast(context, err);
                return;
              }
              toast(context, '삭제되었습니다.');
              (widget.onBack ?? s.closeItem)();
            },
          ),
        ],
      ],
    );
  }

  Widget _kv(String k, String v) => Row(children: [
        Expanded(child: SubText(k)),
        Text(v, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
      ]);
}

/// "2026. 11. 9. 오전 7:40" 형식의 짧은 시각
String timeText(DateTime t) {
  final ampm = t.hour < 12 ? '오전' : '오후';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '${t.year % 100}. ${t.month}. ${t.day}. $ampm $h:$m';
}

/// 관리자 재고 보정 화면 (새 페이지)
class AdjustScreen extends StatefulWidget {
  const AdjustScreen({super.key, required this.item});
  final Item item;

  @override
  State<AdjustScreen> createState() => _AdjustScreenState();
}

class _AdjustScreenState extends State<AdjustScreen> {
  String _mode = 'add';
  final _qty = TextEditingController(text: '1');
  final _reason = TextEditingController();
  final _pin = TextEditingController();

  @override
  void dispose() {
    _qty.dispose();
    _reason.dispose();
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final item = widget.item;
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: SafeArea(
        child: ScreenScroll(
          children: [
            BackLink(item.name, onTap: () => Navigator.pop(context)),
            const ScreenTitle('관리자 보정'),
            const SizedBox(height: 14),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(item.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      ),
                      AppBadge('현재 ${fmt(item.qty)}${item.unit}', type: BadgeType.blue),
                    ],
                  ),
                  const HLine(),
                  LabeledDropdown(
                    label: '보정 종류',
                    value: _mode,
                    options: const [('add', '재고 증가 (+)'), ('subtract', '재고 감소 (−)'), ('set', '실재고 수량으로 변경')],
                    onChanged: (v) => setState(() => _mode = v),
                  ),
                  LabeledField(label: _mode == 'set' ? '변경 후 재고 (${item.unit})' : '보정 수량 (${item.unit})', controller: _qty, number: true),
                  LabeledField(label: '보정 사유', controller: _reason),
                  LabeledField(label: '관리자 PIN', controller: _pin, obscure: true, number: true),
                  const SizedBox(height: 2),
                  AppButton(
                    label: '보정 승인',
                    full: true,
                    onPressed: () {
                      FocusScope.of(context).unfocus();
                      final result = s.applyAdjust(item, _mode, _qty.text, _reason.text, _pin.text);
                      toast(context, result.message);
                      if (result.ok) Navigator.pop(context);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
