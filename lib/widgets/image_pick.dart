import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';

/// 휴대폰에 있는 사진 파일(갤러리·다운로드 폴더 등)을 골라 임시 파일로 복사한 뒤 경로를 돌려준다.
/// 취소하면 null.
Future<String?> pickImageFile() async {
  const group = XTypeGroup(
    label: '사진',
    extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic'],
    mimeTypes: ['image/jpeg', 'image/png', 'image/webp', 'image/heic'],
  );
  final file = await openFile(acceptedTypeGroups: const [group]);
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  final name = file.name.toLowerCase();
  final dot = name.lastIndexOf('.');
  final ext = dot >= 0 ? name.substring(dot) : '.jpg';
  final dir = await getTemporaryDirectory();
  final out = File('${dir.path}/picked_${DateTime.now().millisecondsSinceEpoch}$ext');
  await out.writeAsBytes(bytes, flush: true);
  return out.path;
}
