import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/item.dart';
import '../screens/barcode_scan_screen.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'barcode_form.dart';
import 'barcode_image.dart';
import 'common.dart';
import 'form_parts.dart';

/// 품목 상세의 "바코드" 칸: 등록된 바코드 목록 + 스캔/직접 입력으로 추가
class ItemBarcodeSection extends StatelessWidget {
  const ItemBarcodeSection({super.key, required this.item});
  final Item item;

  /// [fromImage]면 사진 파일에서 바코드를 읽고, 아니면 카메라로 스캔
  Future<void> _scanAndAdd(BuildContext context, {bool fromImage = false}) async {
    final code = fromImage
        ? await pickBarcodeFromImage(context)
        : await Navigator.of(context).push<String>(
            MaterialPageRoute(builder: (_) => BarcodeScanScreen(title: '${item.name} 바코드 스캔')),
          );
    if (code == null || !context.mounted) return;
    final s = context.read<AppState>();
    final dup = s.barcodeFor(code);
    if (dup != null) {
      final owner = s.itemById(dup.itemId)?.name ?? '다른 품목';
      toast(context, dup.itemId == item.id ? '이미 등록된 바코드예요.' : '이미 ‘$owner’에 등록된 바코드예요.');
      return;
    }
    final saved = await showBarcodeForm(context, itemId: item.id, code: code);
    if (saved && context.mounted) toast(context, '바코드를 등록했어요.');
  }

  Future<void> _typeAndAdd(BuildContext context) async {
    final saved = await showBarcodeForm(context, itemId: item.id);
    if (saved && context.mounted) toast(context, '바코드를 등록했어요.');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final list = s.barcodesOf(item.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('바코드', trailing: AppBadge('${list.length}개', type: BadgeType.blue)),
        AppCard(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: SubText('등록된 바코드가 없어요.'),
                )
              else
                for (final (i, b) in list.indexed)
                  ListRow(
                    title: b.code,
                    subtitle: [
                      '1회 스캔 = ${fmt(b.packQty)}${item.unit}',
                      if (b.supplierId.isNotEmpty && s.supplierName(b.supplierId).isNotEmpty) s.supplierName(b.supplierId),
                    ].join(' · '),
                    showDivider: i < list.length - 1,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      // 잘못 등록한 바코드: 지우고 다시 등록하지 않고 맞는 품목으로 바로 옮김
                      IconButton(
                        tooltip: '다른 품목으로 바꾸기',
                        icon: const Icon(Icons.swap_horiz, size: 20, color: AppColors.muted),
                        onPressed: () async {
                          final id = await pickItemForBarcode(context, b.code);
                          if (id == null || id.isEmpty || !context.mounted) return;
                          final err = s.reassignBarcode(b.code, id);
                          toast(context, err ?? '바코드를 ‘${s.itemById(id)?.name ?? ''}’(으)로 옮겼어요.');
                        },
                      ),
                      IconButton(
                        tooltip: '바코드 삭제',
                        icon: const Icon(Icons.close, size: 18, color: AppColors.muted),
                        onPressed: () async {
                          final ok = await confirmDialog(context, '바코드 ${b.code}를 삭제할까요?');
                          if (!ok || !context.mounted) return;
                          s.deleteBarcode(b.code);
                          toast(context, '삭제되었습니다.');
                        },
                      ),
                    ]),
                  ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: AppButton(
                    label: '스캔해서 등록',
                    full: true,
                    icon: const Icon(Icons.qr_code_scanner, size: 16, color: Colors.white),
                    onPressed: () => _scanAndAdd(context),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppButton(label: '직접 입력', secondary: true, full: true, onPressed: () => _typeAndAdd(context)),
                ),
              ]),
              const SizedBox(height: 8),
              AppButton(
                label: '사진으로 등록 (바코드 사진 불러오기)',
                secondary: true,
                full: true,
                icon: const Icon(Icons.image_outlined, size: 16),
                onPressed: () => _scanAndAdd(context, fromImage: true),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
