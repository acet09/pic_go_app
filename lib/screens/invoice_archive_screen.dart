// 명세서 보관함 (12/12): 입고할 때 찍은 명세서 사진 + 그때 입고한 품목·수량을 모아 봄.
// 들어오는 곳: 입고 탭 첫 화면 맨 아래 [지난 명세서] · 거래처 수정 화면 [이 거래처 명세서]
// 사진은 이 휴대폰에만 있음 (다른 휴대폰에서 입고한 기록은 사진 없이 품목·수량만)
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/item.dart' show IntakeRecord;
import '../services/invoice_ocr.dart' show normalizeStoreName;
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/common.dart';
import '../widgets/form_parts.dart';
import 'settings_screen.dart' show SubPage;
import 'setup_photo.dart' show InvoicePhotoViewer;

/// 같은 거래처인지 ((주)·띄어쓰기 차이는 무시)
bool sameSupplier(String a, String b) => normalizeStoreName(a) == normalizeStoreName(b);

String _supplierOf(IntakeRecord r) => r.supplier.isEmpty ? '거래처 없음' : r.supplier;

/// 최근 입고 순
List<IntakeRecord> _sorted(AppState s) => [...s.intakes]..sort((a, b) => b.time.compareTo(a.time));

/// 이 거래처 명세서 수
int supplierInvoiceCount(AppState s, String supplier) => s.intakes.where((x) => sameSupplier(x.supplier, supplier)).length;

/// 명세서 날짜 "12/12" (명세서 날짜를 못 읽었으면 입고 확정한 날)
String _md(IntakeRecord r) {
  final d = DateTime.tryParse(r.date) ?? r.time;
  return '${d.month}/${d.day}';
}

/// 명세서 작은 사진 (사진이 없으면 문서 아이콘)
class InvoiceThumb extends StatelessWidget {
  const InvoiceThumb({super.key, required this.path, this.width = 38, this.height = 50});
  final String? path;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    const icon = Center(child: Icon(Icons.description_outlined, size: 19, color: AppColors.navInactive));
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFFF0F2F5),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: AppColors.border),
      ),
      child: path == null
          ? icon
          : Image.file(File(path!), fit: BoxFit.cover, cacheWidth: 160, errorBuilder: (_, _, _) => icon),
    );
  }
}

/// 입고 탭 첫 화면 맨 아래: "지난 명세서 n장 · 전체 보기 ›" + 최근 3장
class InvoiceArchiveCard extends StatelessWidget {
  const InvoiceArchiveCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = _sorted(s);
    if (list.isEmpty) return const SizedBox.shrink();
    final last = list.first;
    return AppCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InvoiceArchiveScreen())),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text('지난 명세서 ${list.length}장',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ),
              const Text('전체 보기', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.blue)),
              const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.blue),
            ]),
            const SizedBox(height: 9),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final r in list.take(3)) ...[InvoiceThumb(path: s.archivePhoto(r)), const SizedBox(width: 6)],
              const SizedBox(width: 2),
              Expanded(
                child: Text('${_md(last)} ${_supplierOf(last)}${list.length > 1 ? ' …' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// 명세서 보관함: 거래처 칩으로 거르기 · 달별 목록 · 누르면 사진 크게 + 입고한 품목·수량
class InvoiceArchiveScreen extends StatefulWidget {
  const InvoiceArchiveScreen({super.key, this.supplier, this.backLabel = '입고'});

  /// 처음부터 이 거래처만 (거래처 수정 화면에서 들어올 때)
  final String? supplier;
  final String backLabel;

  @override
  State<InvoiceArchiveScreen> createState() => _InvoiceArchiveScreenState();
}

class _InvoiceArchiveScreenState extends State<InvoiceArchiveScreen> {
  late String? _sup = widget.supplier;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final all = _sorted(s);
    final names = <String>[];
    for (final r in all) {
      final n = _supplierOf(r);
      if (!names.any((x) => sameSupplier(x, n))) names.add(n);
    }
    final sup = _sup;
    if (sup != null && !names.any((x) => sameSupplier(x, sup))) names.insert(0, sup);
    final list = sup == null ? all : all.where((r) => sameSupplier(_supplierOf(r), sup)).toList();
    // 달별로 묶기 (최근 달부터)
    final now = DateTime.now();
    final months = <String, List<IntakeRecord>>{};
    for (final r in list) {
      final d = DateTime.tryParse(r.date) ?? r.time;
      final key = d.year == now.year ? '${d.month}월' : '${d.year}년 ${d.month}월';
      (months[key] ??= []).add(r);
    }
    return SubPage(backLabel: widget.backLabel, title: '명세서 보관함', children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        _SupplierChip(label: '전체', on: sup == null, onTap: () => setState(() => _sup = null)),
        for (final n in names) _SupplierChip(label: n, on: sup != null && sameSupplier(sup, n), onTap: () => setState(() => _sup = n)),
      ]),
      const SizedBox(height: 12),
      if (list.isEmpty)
        const NoticeBox('아직 보관한 명세서가 없어요. 입고 탭에서 명세서를 찍어 입고하면 여기에 모여요.')
      else
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final MapEntry(key: month, value: rows) in months.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: Text(month, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
              ),
              for (final (i, r) in rows.indexed) _ArchiveRow(record: r, divider: i < rows.length - 1),
            ],
          ]),
        ),
      const SizedBox(height: 10),
      const Text('사진은 이 휴대폰에만 보관돼요. 다른 휴대폰에서 입고한 명세서는 품목·수량만 보여요.',
          style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
    ]);
  }
}

class _SupplierChip extends StatelessWidget {
  const _SupplierChip({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: on ? AppColors.quickBlueBg : Colors.white,
        shape: StadiumBorder(side: BorderSide(color: on ? AppColors.blue : AppColors.border)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: on ? AppColors.blue : AppColors.ink)),
          ),
        ),
      );
}

/// 보관함 한 줄: 사진 · 거래처 · "12/12 · 품목 5개 · 58,000원" · [불일치 n개]
class _ArchiveRow extends StatelessWidget {
  const _ArchiveRow({required this.record, required this.divider});
  final IntakeRecord record;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = record;
    final sub = [_md(r), '품목 ${r.lineCount}개', if (r.amount > 0) '${fmt(r.amount)}원'].join(' · ');
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceDetailScreen(record: r))),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(border: divider ? const Border(bottom: BorderSide(color: AppColors.border)) : null),
        child: Row(children: [
          InvoiceThumb(path: s.archivePhoto(r)),
          const SizedBox(width: 11),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_supplierOf(r), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink)),
              const SizedBox(height: 2),
              Text(sub, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          if (r.mismatchCount > 0) AppBadge('불일치 ${r.mismatchCount}개', type: BadgeType.red),
          const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.navInactive),
        ]),
      ),
    );
  }
}

/// 명세서 한 장: 사진(누르면 크게) · 명세서 날짜·번호 · 입고한 품목·수량 · 불일치 · 덤
class InvoiceDetailScreen extends StatelessWidget {
  const InvoiceDetailScreen({super.key, required this.record});
  final IntakeRecord record;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = record;
    final photo = s.archivePhoto(r);
    final t = r.time;
    String two(int n) => n.toString().padLeft(2, '0');
    final when = '${t.month}/${t.day} ${two(t.hour)}:${two(t.minute)}';
    return SubPage(backLabel: '명세서 보관함', title: _supplierOf(r), children: [
      if (photo != null)
        GestureDetector(
          onTap: () => Navigator.push(context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => InvoicePhotoViewer(path: photo))),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.file(
              File(photo),
              height: 260,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const NoticeBox('사진을 열지 못했어요.'),
            ),
          ),
        )
      else
        const NoticeBox('이 명세서는 사진이 없어요. (명세표 없이 입고했거나 다른 휴대폰에서 입고)'),
      if (photo != null)
        const Padding(
          padding: EdgeInsets.only(top: 5),
          child: Center(child: Text('사진을 누르면 크게 볼 수 있어요', style: TextStyle(fontSize: 11.5, color: AppColors.muted))),
        ),
      const SizedBox(height: 12),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _info('명세서 날짜', r.date.isEmpty ? '-' : r.date),
          _info('명세서 번호', r.invoiceNo.isEmpty ? '-' : r.invoiceNo),
          _info('입고 확정', when),
          if (r.amount > 0) _info('금액', '${fmt(r.amount)}원'),
        ]),
      ),
      const SizedBox(height: 12),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SmallTitle('입고한 품목 ${r.items.isEmpty ? r.lineCount : r.items.length}개'),
          if (r.items.isEmpty)
            const Text('품목·수량 기록이 없는 예전 입고예요.', style: TextStyle(fontSize: 12.5, color: AppColors.muted))
          else
            for (final x in r.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(x, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.ink)),
              ),
          if (r.shortages.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final x in r.shortages) Text(x, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.red)),
          ],
          if (r.freeItems.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('덤: ${r.freeItems.join(', ')}', style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
          ],
        ]),
      ),
    ]);
  }

  Widget _info(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          SizedBox(width: 82, child: Text(k, style: const TextStyle(fontSize: 12.5, color: AppColors.muted))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.ink))),
        ]),
      );
}
