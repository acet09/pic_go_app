import 'package:flutter/material.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';

import 'form_parts.dart';
import 'image_pick.dart';
import 'live_camera.dart' show barcodeChecksumOk;

/// 사진 파일(갤러리·다운로드 등)에서 바코드 번호를 읽는다. 기기 안에서 처리 (ML Kit)
Future<List<String>> readBarcodesFromImage(String path) async {
  final scanner = BarcodeScanner(formats: const [BarcodeFormat.all]);
  try {
    final found = await scanner.processImage(InputImage.fromFilePath(path));
    final codes = <String>[];
    for (final b in found) {
      final v = b.rawValue?.trim();
      if (v != null && v.isNotEmpty && barcodeChecksumOk(v) && !codes.contains(v)) codes.add(v); // 검사 숫자 틀린 번호는 버림
    }
    return codes;
  } finally {
    await scanner.close();
  }
}

/// [사진으로 등록]: 사진을 고르고 바코드를 읽어 번호를 돌려준다.
/// 바코드가 여러 개면 고르게 하고, 못 찾으면 안내 후 null
Future<String?> pickBarcodeFromImage(BuildContext context) async {
  String? path;
  try {
    path = await pickImageFile();
  } catch (e) {
    if (context.mounted) toast(context, '사진을 열지 못했어요. ($e)');
    return null;
  }
  if (path == null || !context.mounted) return null; // 취소
  List<String> codes;
  try {
    codes = await readBarcodesFromImage(path);
  } catch (e) {
    if (context.mounted) toast(context, '바코드를 읽지 못했어요. ($e)');
    return null;
  }
  if (!context.mounted) return null;
  if (codes.isEmpty) {
    toast(context, '사진에서 바코드를 찾지 못했어요. 바코드가 크고 선명하게 나온 사진을 골라 주세요.');
    return null;
  }
  if (codes.length == 1) return codes.first;
  return showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text('바코드 ${codes.length}개를 찾았어요', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      children: [
        for (final c in codes)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, c),
            child: Text(c, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 1)),
          ),
      ],
    ),
  );
}
