import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 입고 검수 사진을 앱 전용 폴더에 저장한다.
///
/// 사진 칸(slot): invoice(명세표), tomato, basil, onion(실물)
/// 카메라가 찍은 임시 파일을 <앱 문서 폴더>/intake_photos/ 로 복사하고,
/// 경로는 shared_preferences에 기록해서 앱을 껐다 켜도 남아 있게 한다.
class PhotoStore {
  PhotoStore._();

  /// 예전 고정 칸 (지울 때 함께 확인). 지금은 invoice, line_0, line_1 … 처럼 아무 이름이나 씀
  static const slots = ['invoice', 'tomato', 'basil', 'onion', 'ai'];

  static List<String> _savedSlots(SharedPreferences prefs) => [
        for (final k in prefs.getKeys())
          if (k.startsWith(_keyPrefix) && k != _ownerKey) k.substring(_keyPrefix.length),
      ];
  static const _keyPrefix = 'photo_';
  static const _ownerKey = 'photo_owner_uid';
  static const _pendingKey = 'pending_intakes';

  /// 사진이 어느 회원 것인지 확인. 다른 회원(새 가입 포함)이면 이전 사진을 모두 지우고 true.
  static Future<bool> claimFor(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_ownerKey) == uid) return false;
    await clearAll();
    await prefs.setString(_ownerKey, uid);
    return true;
  }

  /// 저장된 입고 사진을 모두 지운다 (회원 변경·데이터 초기화)
  static Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    for (final slot in {...slots, ..._savedSlots(prefs)}) {
      final path = prefs.getString('$_keyPrefix$slot');
      if (path != null) {
        try {
          final f = File(path);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      await prefs.remove('$_keyPrefix$slot');
    }
    await prefs.remove(_pendingKey);
  }

  /// [from] 칸의 사진을 [to] 칸으로 옮김 (파일은 그대로, 기록만 바꿈). 옮긴 경로를 돌려줌
  static Future<String?> moveSlot(String from, String to) async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString('$_keyPrefix$from');
    if (path == null) return null;
    final old = prefs.getString('$_keyPrefix$to');
    if (old != null && old != path) {
      try {
        final f = File(old);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await prefs.setString('$_keyPrefix$to', path);
    await prefs.remove('$_keyPrefix$from');
    return path;
  }

  /// [slot] 칸 사진 지우기
  static Future<void> remove(String slot) async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString('$_keyPrefix$slot');
    if (path != null) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await prefs.remove('$_keyPrefix$slot');
  }

  /// 검수 대기 목록 (JSON) 불러오기·저장
  static Future<List<Object?>> loadPending() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingKey);
    if (raw == null) return const [];
    try {
      final v = jsonDecode(raw);
      return v is List ? v : const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> savePending(List<Map<String, dynamic>> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingKey, jsonEncode(list));
  }

  // ---- 프로필 사진 (회원별, 데이터 초기화·입고 사진 정리와 무관) ----
  static String _profileKey(String uid) => 'profile_photo_$uid';

  static Future<String?> loadProfile(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_profileKey(uid));
    return path != null && File(path).existsSync() ? path : null;
  }

  /// 갤러리에서 고른 사진을 앱 폴더로 복사해 저장 ([sourcePath]가 null이면 지움)
  static Future<String?> saveProfile(String uid, String? sourcePath) async {
    final prefs = await SharedPreferences.getInstance();
    final old = prefs.getString(_profileKey(uid));
    String? path;
    if (sourcePath != null) {
      if (sourcePath == old) return old;
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/profile');
      await dir.create(recursive: true);
      path = '${dir.path}/${uid}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(sourcePath).copy(path);
      await prefs.setString(_profileKey(uid), path);
    } else {
      await prefs.remove(_profileKey(uid));
    }
    if (old != null && old != path) {
      try {
        final f = File(old);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    return path;
  }

  /// 시연 데이터의 명세서 보관함 견본 사진 (12/13): 앱에 든 이미지([slotToAsset]의 값)를 앱 폴더에 한 번씩만 풀어 두고
  /// 여러 칸이 같은 파일을 가리키게 기록. 돌려주는 값: 칸 → 파일 경로. (지울 때는 [clearAll]이 한꺼번에 지움)
  static Future<Map<String, String>> linkAssets(Map<String, String> slotToAsset) async {
    if (slotToAsset.isEmpty) return const {};
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/intake_photos');
    await dir.create(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final files = <String, String>{};
    for (final asset in slotToAsset.values.toSet()) {
      final data = await rootBundle.load(asset);
      final path = '${dir.path}/demo_${asset.split('/').last.split('.').first}_$stamp.jpg';
      await File(path).writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      files[asset] = path;
    }
    final prefs = await SharedPreferences.getInstance();
    final result = <String, String>{};
    for (final e in slotToAsset.entries) {
      final path = files[e.value]!;
      await prefs.setString('$_keyPrefix${e.key}', path);
      result[e.key] = path;
    }
    return result;
  }

  /// 저장된 사진 경로 불러오기 (파일이 지워졌으면 빼고)
  static Future<Map<String, String>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final result = <String, String>{};
    for (final slot in _savedSlots(prefs)) {
      final path = prefs.getString('$_keyPrefix$slot');
      if (path != null && File(path).existsSync()) result[slot] = path;
    }
    return result;
  }

  /// 카메라가 찍은 임시 파일([sourcePath])을 앱 폴더로 옮겨 저장하고 새 경로를 돌려준다.
  static Future<String> save(String slot, String sourcePath) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/intake_photos');
    await dir.create(recursive: true);
    final path = '${dir.path}/${slot}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(sourcePath).copy(path);
    // 임시 파일 정리
    try {
      await File(sourcePath).delete();
    } catch (_) {}

    // 이전 사진은 지워서 용량이 쌓이지 않게
    final prefs = await SharedPreferences.getInstance();
    final old = prefs.getString('$_keyPrefix$slot');
    await prefs.setString('$_keyPrefix$slot', path);
    if (old != null && old != path) {
      final f = File(old);
      if (await f.exists()) await f.delete();
    }
    return path;
  }
}
