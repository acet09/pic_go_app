import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/barcode_form.dart';
import '../widgets/barcode_image.dart';
import '../widgets/common.dart' show fmt;
import '../widgets/form_parts.dart' show toast;
import '../widgets/image_pick.dart';
import '../widgets/live_camera.dart';

/// 바코드 스캔 전체 화면.
/// - [continuous] false: 품목에 바코드 등록. 바코드를 화면에 담고 [촬영] → 찍은 사진·번호 확인 → [이 바코드로 등록]
/// - [continuous] true: 입고 검수용. 읽을 때마다 수량을 더하고, 처음 보는 바코드는 품목을 물어봄
class BarcodeScanScreen extends StatefulWidget {
  const BarcodeScanScreen({super.key, required this.title, this.continuous = false});

  final String title;
  final bool continuous;

  @override
  State<BarcodeScanScreen> createState() => _BarcodeScanScreenState();
}

class _BarcodeScanScreenState extends State<BarcodeScanScreen> {
  /// 같은 바코드가 카메라에 계속 비치는 동안 여러 번 세지 않도록, 마지막으로 읽은 시각을 기억
  final Map<String, DateTime> _lastSeen = {};
  static const _sameCodeGap = Duration(milliseconds: 1500);

  /// 이번 스캔에서 "건너뛰기"한 바코드
  final Set<String> _skipped = {};

  /// 명세표에 없는 품목이지만 '맞아요'라고 확인한 바코드 (다시 묻지 않음)
  final Set<String> _confirmedOff = {};
  bool _busy = false; // 등록 창이 떠 있는 동안 멈춤
  bool _done = false;
  String? _flash; // 방금 읽은 결과 문구

  Future<void> _onBarcode(String code) async {
    if (_busy || _done || !mounted) return;
    final now = DateTime.now();
    final last = _lastSeen[code];
    _lastSeen[code] = now;
    if (last != null && now.difference(last) < _sameCodeGap) return;

    if (!widget.continuous) {
      _done = true;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(code);
      return;
    }

    if (_skipped.contains(code)) return;
    final s = context.read<AppState>();
    // 등록된 바코드인데 이번 명세표에 없는 품목: 잘못 등록했을 수 있으니 멈추고 물어봄
    if (s.barcodeOffInvoice(code) && !_confirmedOff.contains(code)) {
      _busy = true;
      HapticFeedback.heavyImpact();
      final name = s.itemById(s.barcodeFor(code)!.itemId)?.name ?? '';
      final pick = await pickItemForBarcode(
        context,
        code,
        message: '이 바코드는 ‘$name’(으)로 등록돼 있는데, 이번 명세표에는 $name이(가) 없어요. 바코드를 잘못 등록했다면 맞는 품목을 골라 주세요.',
        keepLabel: '‘$name’이(가) 맞아요 (명세표에 없는 상품)',
      );
      if (!mounted) return;
      if (pick == null) {
        _skipped.add(code);
        setState(() => _flash = '건너뛴 바코드: $code');
      } else {
        if (pick.isEmpty) {
          _confirmedOff.add(code);
        } else {
          final err = s.reassignBarcode(code, pick);
          if (err != null) toast(context, err);
        }
        final added = s.intakeScan(code);
        setState(() => _flash = added == null ? null : (pick.isEmpty ? '명세표에 없는 품목 · $added' : '바코드를 바꿨어요 · $added'));
      }
      _lastSeen[code] = DateTime.now();
      _busy = false;
      return;
    }
    final msg = s.intakeScan(code);
    if (msg != null) {
      HapticFeedback.lightImpact();
      SystemSound.play(SystemSoundType.click);
      setState(() => _flash = msg);
      return;
    }
    // 처음 보는 바코드: 잠시 멈추고 품목을 물어본다
    _busy = true;
    HapticFeedback.heavyImpact();
    final saved = await showBarcodeForm(context, code: code);
    if (!mounted) return;
    if (saved) {
      final added = s.intakeScan(code);
      setState(() => _flash = added == null ? null : '등록 완료 · $added');
    } else {
      _skipped.add(code);
      setState(() => _flash = '건너뛴 바코드: $code');
    }
    _lastSeen[code] = DateTime.now();
    _busy = false;
  }

  /// 카메라 대신 바코드 사진 파일로 검수 (에뮬레이터 테스트·카메라가 안 될 때). 사진 속 바코드를 하나씩 스캔한 것처럼 처리
  Future<void> _scanFromImage() async {
    if (_busy) return;
    String? path;
    try {
      path = await pickImageFile();
    } catch (e) {
      if (mounted) toast(context, '사진을 열지 못했어요. ($e)');
      return;
    }
    if (path == null || !mounted) return;
    final codes = await readBarcodesFromImage(path);
    if (!mounted) return;
    if (codes.isEmpty) {
      toast(context, '사진에서 바코드를 찾지 못했어요.');
      return;
    }
    for (final c in codes) {
      _lastSeen.remove(c); // 같은 라벨 사진을 다시 불러와도 한 번 더 셈
      _skipped.remove(c);
      await _onBarcode(c);
      if (!mounted) return;
    }
  }

  // ---------------- 등록용: 촬영 → 확인 → 등록 ----------------
  final _cam = LiveCameraHandle();
  int _camKey = 0; // 다시 찍기 때 카메라를 새로 켜기 위한 번호
  String? _liveCode; // 촬영 전 화면에 비친 바코드 (안내용)
  String? _shotPath; // 찍은 사진
  List<String> _shotCodes = []; // 찍은 사진에서 읽은 번호
  String? _picked; // 등록할 번호
  bool _reading = false;

  Future<void> _shoot() async {
    if (_reading) return;
    setState(() => _reading = true);
    try {
      final file = await _cam.capture();
      if (file == null) {
        if (mounted) toast(context, '카메라가 아직 준비되지 않았어요.');
        return;
      }
      final codes = await readBarcodesFromImage(file.path);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _shotPath = file.path;
        _shotCodes = codes;
        _picked = codes.isNotEmpty ? codes.first : null;
      });
    } catch (e) {
      if (mounted) toast(context, '촬영하지 못했어요. ($e)');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  void _retake() => setState(() {
        _shotPath = null;
        _shotCodes = [];
        _picked = null;
        _liveCode = null;
        _camKey++;
      });

  /// 촬영 전: 바코드를 네모 안에 담고 [촬영]
  Widget _capturePanel() => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            _liveCode == null ? '바코드 찾는 중' : '바코드 인식됨 ($_liveCode)',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _liveCode == null ? const Color(0xFF5C6B80) : const Color(0xFF1F997A)),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _reading ? null : _shoot,
            icon: const Icon(Icons.camera_alt_outlined),
            label: Text(_reading ? '바코드 읽는 중…' : '촬영', style: const TextStyle(fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
          ),
        ]),
      );

  /// 촬영 후: 찍은 사진과 읽은 번호를 확인하고 등록 / 다시 찍기
  Widget _reviewBody() {
    final found = _shotCodes.isNotEmpty;
    return Column(children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: InteractiveViewer(child: Image.file(File(_shotPath!), fit: BoxFit.contain, width: double.infinity)),
          ),
        ),
      ),
      Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(found ? '찍은 사진에서 읽은 바코드' : '사진에서 바코드를 찾지 못했어요',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: found ? const Color(0xFF1F2A3D) : const Color(0xFFDE575B))),
          const SizedBox(height: 6),
          if (found)
            for (final c in _shotCodes)
              ListTile(
                onTap: () => setState(() => _picked = c),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(_picked == c ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: _picked == c ? const Color(0xFF3972E9) : const Color(0xFF8C99AA)),
                title: Text(c, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1)),
              )
          else
            const Text('바코드를 찾지 못했어요.',
                style: TextStyle(fontSize: 12, color: Color(0xFF5C6B80))),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _picked == null ? null : () => Navigator.of(context).pop(_picked),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
            child: const Text('이 바코드로 등록', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _retake,
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)),
            child: const Text('다시 찍기', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final single = !widget.continuous;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 52,
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: Colors.white),
                      tooltip: '닫기',
                    ),
                    Expanded(
                      child: Text(widget.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
              if (single && _shotPath != null)
                Expanded(child: _reviewBody())
              else ...[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: single
                        // 등록용: 화면에 비친 바코드는 안내만 하고, [촬영]해야 다음 단계로
                        ? LiveCamera(
                            key: ValueKey('cam-$_camKey'),
                            handle: _cam,
                            onBarcode: (c) {
                              if (_liveCode != c && mounted) setState(() => _liveCode = c);
                            },
                          )
                        : LiveCamera(onBarcode: _onBarcode),
                  ),
                ),
                if (widget.continuous) _IntakePanel(flash: _flash, onPhoto: _scanFromImage) else _capturePanel(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 입고 스캔 화면 아래: 지금까지 읽은 품목과 수량
class _IntakePanel extends StatelessWidget {
  const _IntakePanel({required this.flash, required this.onPhoto});
  final String? flash;
  final VoidCallback onPhoto;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final r = s.receipt;
    final rows = r.scanned.entries.toList();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('스캔 ${r.scanCount}회', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              const Spacer(),
              if (flash != null)
                Flexible(
                  child: Text(flash!,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1F997A))),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            const Text('아직 읽은 바코드가 없어요', style: TextStyle(fontSize: 12, color: Color(0xFF708097)))
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 120),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final e in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Expanded(child: Text(s.itemById(e.key)?.name ?? e.key, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                        Text('${fmt(e.value)}${s.itemById(e.key)?.unit ?? ''}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onPhoto,
              icon: const Icon(Icons.image_outlined, size: 18),
              label: const Text('사진에서 바코드 읽기', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)),
              child: const Text('스캔 완료', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
