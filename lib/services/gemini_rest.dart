import 'dart:convert';
import 'dart:io';

import 'package:firebase_ai/firebase_ai.dart' show InlineDataPart, Part, QuotaExceeded, TextPart;
import 'package:flutter/foundation.dart';

/// 12/13: Firebase(picgo-app-2026)의 제미나이 하루 한도를 다 썼을 때, 팀원 키로 Gemini API를 직접 부르는 대체 경로.
///
/// - 한도는 키가 아니라 구글 클라우드 프로젝트마다 붙어서, 팀원 계정에서 만든 키는 따로 한도를 씀 (태평양 자정 = 한국 오후 5시 초기화).
/// - 키는 코드·git에 두지 않음: 프로젝트 폴더의 gemini_key.json(.gitignore)에 넣고 `--dart-define-from-file=gemini_key.json`으로 빌드
///   (Android Studio 실행 목록의 '픽고 + 팀원 키'). 키 없이 빌드하면 [hasKey]가 false라 이 경로는 쓰지 않음 (지금과 똑같음).
/// - 키는 x-goog-api-key 헤더로만 보내고 주소(쿼리)에는 넣지 않음. 오류 글자·로그에도 키나 주소 전체를 넣지 않음.
class GeminiRest {
  GeminiRest._();

  static const _key = String.fromEnvironment('GEMINI_FALLBACK_KEY');

  /// 팀원 키를 넣고 빌드했는지
  static bool get hasKey => _key.trim().isNotEmpty;

  /// 한도 초과 오류인지 (Firebase QuotaExceeded · 429 · RESOURCE_EXHAUSTED · quota)
  /// 12/13: "Your prepayment credits are depleted"(선불 크레딧 소진)도 포함. Firebase는 이 오류를 429 표시 없이 문장만 넘겨서
  /// 예전에는 팀원 키로 넘어가지 못했음
  static bool isQuota(Object e) =>
      e is QuotaExceeded || RegExp(r'quota|429|RESOURCE_EXHAUSTED|prepayment|credits? (are |is )?depleted', caseSensitive: false).hasMatch('$e');

  /// 부를 주소 (키 없음)
  @visibleForTesting
  static Uri endpoint(String model) => Uri.https('generativelanguage.googleapis.com', '/v1beta/models/$model:generateContent');

  /// generateContent 요청 본문. 사진은 inline_data(mime_type, base64)
  @visibleForTesting
  static Map<String, Object> requestBody(List<Part> parts, {required double temperature, required int maxOutputTokens}) => {
        'contents': [
          {
            'role': 'user',
            'parts': [
              for (final p in parts)
                if (p is TextPart)
                  {'text': p.text}
                else if (p is InlineDataPart)
                  {
                    'inline_data': {'mime_type': p.mimeType, 'data': base64Encode(p.bytes)},
                  },
            ],
          },
        ],
        'generationConfig': {'temperature': temperature, 'maxOutputTokens': maxOutputTokens},
      };

  /// 응답에서 답 글자만 (생각 과정 조각은 뺌). 답이 없으면 빈 글자
  @visibleForTesting
  static String textOf(Object? json) {
    if (json case {'candidates': [{'content': {'parts': final List parts}}, ...]}) {
      return [
        for (final p in parts)
          if (p case {'text': final String t} when p['thought'] != true) t,
      ].join();
    }
    return '';
  }

  /// 팀원 키로 [model]에 묻기. 실패하면 [GeminiRestException] (429·404 등은 부르는 쪽이 다음 모델로)
  static Future<String> generate(String model, List<Part> parts, {required double temperature, required int maxOutputTokens}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.postUrl(endpoint(model));
      req.headers.contentType = ContentType.json;
      req.headers.set('x-goog-api-key', _key.trim());
      req.add(utf8.encode(jsonEncode(requestBody(parts, temperature: temperature, maxOutputTokens: maxOutputTokens))));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw GeminiRestException.fromResponse(res.statusCode, body);
      return textOf(jsonDecode(body));
    } finally {
      client.close(force: true);
    }
  }
}

/// 팀원 키 경로 실패: 상태 코드 · status(RESOURCE_EXHAUSTED·NOT_FOUND …) · 메시지 앞부분만 (키·주소 없음)
class GeminiRestException implements Exception {
  GeminiRestException(this.code, this.status, this.message);

  factory GeminiRestException.fromResponse(int code, String body) {
    var status = '', message = '';
    try {
      if (jsonDecode(body) case {'error': final Map err}) {
        status = '${err['status'] ?? ''}';
        message = '${err['message'] ?? ''}';
      }
    } catch (_) {}
    return GeminiRestException(code, status, message);
  }

  final int code;
  final String status;
  final String message;

  @override
  String toString() {
    final m = message.replaceAll(RegExp(r'\s+'), ' ').trim();
    return 'Gemini 팀원 키 오류 $code $status: ${m.length > 200 ? '${m.substring(0, 200)}…' : m}';
  }
}
