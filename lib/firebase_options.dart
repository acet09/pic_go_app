// Firebase 연결 정보 (프로젝트: picgo-app-2026, Android 앱: com.example.app_picgo)
// flutterfire configure 대신 Firebase에 등록한 앱 설정값으로 직접 만든 파일.
// API 키는 앱에 들어가는 공개 식별값이라 비밀이 아니며, 실제 보호는 Firestore 보안 규칙이 담당한다.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;

class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError('웹(Chrome)용 Firebase 설정이 없어요. 휴대폰으로 실행해 주세요.');
    }
    if (defaultTargetPlatform == TargetPlatform.android) return android;
    throw UnsupportedError('이 기기용 Firebase 설정이 없어요. Android 폰으로 실행해 주세요.');
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDavL5ooJWYoxMMEKGXtDeLWcuUsaC_gvA',
    appId: '1:405492630598:android:6e79ed15bff61991acf647',
    messagingSenderId: '405492630598',
    projectId: 'picgo-app-2026',
    storageBucket: 'picgo-app-2026.firebasestorage.app',
  );
}
