// 제미나이 한도 초과 때 팀원 키 대체 경로 (12/13) 자동 테스트
// 실행: flutter test test/gemini_rest_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app_picgo/services/gemini_rest.dart';
import 'package:app_picgo/services/llm_service.dart';

void main() {
  test('한도 초과 판별: Firebase QuotaExceeded · 429 · RESOURCE_EXHAUSTED · quota 글자', () {
    expect(GeminiRest.isQuota(QuotaExceeded('You exceeded your current quota, please check your plan.')), isTrue);
    expect(GeminiRest.isQuota(GeminiRestException(429, 'RESOURCE_EXHAUSTED', 'Resource has been exhausted')), isTrue);
    expect(GeminiRest.isQuota(Exception('HTTP 429 Too Many Requests')), isTrue);
    // 12/13: Firebase가 선불 크레딧 소진을 429 표시 없이 문장만 넘김 → 이것도 팀원 키로
    expect(GeminiRest.isQuota(ServerException('Your prepayment credits are depleted. Please go to AI Studio at https://ai.studio/projects to manage your project and billing.')), isTrue);
    expect(LlmService.shouldUseFallback(ServerException('Your prepayment credits are depleted.'), hasKey: true), isTrue);
    expect(GeminiRest.isQuota(TimeoutException('느림')), isFalse);
    // 크레딧 소진은 '오후 5시' 안내가 아니라 결제 확인 안내 (12/13)
    expect(LlmService.why(GeminiRestException(402, 'RESOURCE_EXHAUSTED', 'Your prepayment credits are depleted.')), contains('선불 크레딧'));
    expect(LlmService.why(ServerException('Your prepayment credits are depleted.')), contains('선불 크레딧'));
    expect(LlmService.why(GeminiRestException(429, 'RESOURCE_EXHAUSTED', 'Resource has been exhausted')), contains('오후 5시'));
    expect(GeminiRest.isQuota(GeminiRestException(404, 'NOT_FOUND', 'models/gemini-9 is not found')), isFalse);
    expect(GeminiRest.isQuota(const SocketException('Failed host lookup')), isFalse);
  });

  test('키 없이 빌드하면 지금과 그대로: 한도 초과여도 팀원 키로 안 보냄', () {
    expect(GeminiRest.hasKey, isFalse); // 테스트는 --dart-define 없이 돌아감
    final quota = QuotaExceeded('quota exceeded');
    expect(LlmService.shouldUseFallback(quota), isFalse);
    expect(LlmService.shouldUseFallback(quota, hasKey: true), isTrue);
    expect(LlmService.shouldUseFallback(GeminiRestException(404, 'NOT_FOUND', ''), hasKey: true), isFalse); // 모델 없음은 다음 모델로
    expect(LlmService.shouldUseFallback(TimeoutException('느림'), hasKey: true), isFalse);
  });

  test('요청 주소에 키가 없음 (키는 헤더로)', () {
    final u = GeminiRest.endpoint('gemini-3.1-flash-lite');
    expect(u.toString(), 'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-flash-lite:generateContent');
    expect(u.hasQuery, isFalse);
  });

  test('요청 본문: 글자 + 사진(inline_data · base64) + 설정', () {
    final body = GeminiRest.requestBody(
      [const TextPart('명세서를 읽어 줘'), InlineDataPart('image/jpeg', Uint8List.fromList([1, 2, 3, 250]))],
      temperature: 0.1,
      maxOutputTokens: 1024,
    );
    expect(jsonDecode(jsonEncode(body)), {
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': '명세서를 읽어 줘'},
            {
              'inline_data': {'mime_type': 'image/jpeg', 'data': base64Encode([1, 2, 3, 250])},
            },
          ],
        },
      ],
      'generationConfig': {'temperature': 0.1, 'maxOutputTokens': 1024},
    });
  });

  test('응답에서 답 글자만 (생각 조각 빼고), 답이 없으면 빈 글자', () {
    expect(
      GeminiRest.textOf({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': '생각 중', 'thought': true},
                {'text': '토마토 | 5kg | 박스 | 2 | 20000'},
                {'text': '\n바질 | 100g | 팩 | 1 | 3000'},
              ],
            },
          },
        ],
      }),
      '토마토 | 5kg | 박스 | 2 | 20000\n바질 | 100g | 팩 | 1 | 3000',
    );
    expect(GeminiRest.textOf({'candidates': []}), '');
    expect(GeminiRest.textOf({'promptFeedback': {'blockReason': 'SAFETY'}}), '');
  });

  test('실패 응답 → 코드·status·메시지만 (모델 없음은 다음 모델로 넘어가게 404 NOT_FOUND가 남음)', () {
    final e = GeminiRestException.fromResponse(
        404, jsonEncode({'error': {'code': 404, 'status': 'NOT_FOUND', 'message': 'models/gemini-3.8-flash is not found for API version v1beta'}}));
    expect('$e', contains('404 NOT_FOUND'));
    expect(RegExp(r'not found|404', caseSensitive: false).hasMatch('$e'), isTrue);
    expect('$e', isNot(contains('generativelanguage')));
    final odd = GeminiRestException.fromResponse(503, '<html>오류</html>');
    expect(odd.code, 503);
    expect(odd.status, '');
  });
}
