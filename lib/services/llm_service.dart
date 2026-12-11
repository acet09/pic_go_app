import 'dart:async';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AI 비서 상태
enum LlmStatus {
  checking, // 연결할 모델을 고르는 중
  ready, // 사용 가능
  error, // 연결 실패 (인터넷·Firebase 설정) → [다시 연결]
}

/// 클라우드 LLM: Google Gemini (Firebase AI Logic, Gemini Developer API).
///
/// - 모델 자동 선택: [candidates] 를 앞에서부터 짧게 시험해서 처음 답한 모델을 쓴다 (기기에 기억).
///   새 모델이 나오면 [candidates] 맨 앞에 이름만 추가하면 된다. 쓰던 모델이 없어지면 자동으로 다시 고른다.
/// - API 키는 앱에 넣지 않는다. Firebase 콘솔 → AI Logic 에서 'Gemini Developer API'를 켜면 Firebase가 대신 호출한다.
/// - 숫자는 모델이 추측하지 않고, 앱이 넘겨준 [매장 데이터]에 있는 값만 쓴다 (AppState가 답의 숫자를 다시 검사).
/// - 데이터를 바꾸는 일은 하지 않는다 (조회형 답변만). 레시피·옵션 변경은 앱이 [적용] 버튼으로 사장님 확인을 받는다.
/// - 질문할 때 매장 데이터 요약(품목·재고·판매 수량)이 Google 서버로 전송된다. 거래처 연락처·회원 정보는 보내지 않는다.
///
/// 화면·AppState는 [answer] · [answerFacts] · [structureInvoice] 만 부른다.
class LlmService extends ChangeNotifier {
  LlmService._();
  static final LlmService instance = LlmService._();

  /// 시험해 볼 모델 (앞쪽이 우선: 최신 Flash → 가벼운 Flash-Lite → 예전 안정판)
  static const candidates = [
    'gemini-3.8-flash',
    'gemini-3.7-flash',
    'gemini-3.6-flash',
    'gemini-3.5-flash',
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
  ];
  static const _savedKey = 'llm_cloud_model';

  /// 화면 표시용 모델 이름 (고르기 전에는 'Gemini')
  static String get modelName => instance._modelId == null ? 'Gemini' : 'Gemini · ${instance._modelId}';

  LlmStatus status = LlmStatus.checking;
  String? errorMessage;
  bool busy = false; // 답변 만드는 중

  String? _modelId;
  GenerativeModel? _model;
  Future<void>? _selecting;

  bool get isReady => status == LlmStatus.ready;

  /// 앱 시작·챗봇 화면에서 부름. 기억해 둔 모델이 있으면 바로 준비, 없으면 뒤에서 모델을 고른다 (기다리지 않음)
  Future<void> init() async {
    if (_model != null || _selecting != null) return;
    final saved = (await SharedPreferences.getInstance()).getString(_savedKey);
    if (saved != null && candidates.contains(saved)) {
      _use(saved);
      status = LlmStatus.ready;
      notifyListeners();
      return;
    }
    unawaited(_select());
  }

  /// [다시 연결]: 기억한 모델을 지우고 처음부터 고르기
  Future<void> retry() async {
    final running = _selecting;
    if (running != null) return running;
    (await SharedPreferences.getInstance()).remove(_savedKey);
    _model = null;
    _modelId = null;
    await _select();
  }

  GenerativeModel _build(String id) => FirebaseAI.googleAI().generativeModel(
        model: id,
        generationConfig: GenerationConfig(temperature: 0.2, maxOutputTokens: 2048),
      );

  void _use(String id) {
    _modelId = id;
    _model = _build(id);
  }

  /// 후보 모델을 한꺼번에 시험해서(최대 15초) 답한 모델 중 가장 앞(최신) 모델을 고른다
  /// 하나씩 차례로 시험하면 응답 없는 모델에서 오래 기다리게 됨
  Future<void> _select() => _selecting ??= () async {
        status = LlmStatus.checking;
        errorMessage = null;
        notifyListeners();
        final errors = <String, Object>{};
        final ok = await Future.wait([
          for (final id in candidates)
            () async {
              try {
                final r = await _build(id)
                    .generateContent([Content.text('연결 확인입니다. "확인" 한 단어로만 답하세요.')])
                    .timeout(const Duration(seconds: 15));
                return (r.text ?? '').trim().isNotEmpty;
              } catch (e) {
                errors[id] = e;
                debugPrint('Gemini 모델 $id 사용 불가: $e');
                return false;
              }
            }(),
        ]);
        final i = ok.indexOf(true);
        if (i >= 0) {
          final id = candidates[i];
          _use(id);
          await (await SharedPreferences.getInstance()).setString(_savedKey, id);
          status = LlmStatus.ready;
          debugPrint('Gemini 모델 선택: $id (응답한 모델 ${ok.where((x) => x).length}개)');
        } else {
          // '모델 없음'·시간 초과보다 다른 원인(권한·App Check·인터넷)을 우선 보여 줌
          Object? why;
          for (final e in errors.values) {
            final weak = e is TimeoutException || RegExp(r'not found|404|not supported', caseSensitive: false).hasMatch('$e');
            if (why == null || !weak) why = e;
            if (!weak) break;
          }
          status = LlmStatus.error;
          errorMessage = _why(why);
        }
        _selecting = null;
        notifyListeners();
      }();

  static bool _looksOffline(Object e) =>
      RegExp(r'SocketException|Failed host lookup|network|UNAVAILABLE', caseSensitive: false).hasMatch('$e');

  static String _why(Object? e) {
    final t = '$e';
    if (e == null) return 'AI 모델을 찾지 못했어요. [다시 연결]을 눌러 주세요.';
    if (e is TimeoutException) return 'AI가 제때 답하지 않았어요. 잠시 후 [다시 연결]을 눌러 주세요.';
    if (_looksOffline(e)) return '인터넷에 연결되지 않아 AI를 쓸 수 없어요. 연결 후 [다시 연결]을 눌러 주세요.';
    if (RegExp(r'app.?check|attestation', caseSensitive: false).hasMatch(t)) {
      return 'Firebase App Check 때문에 막혔어요. 콘솔 → 보안 → App Check → API에서 AI Logic 강제 적용을 끄거나 디버그 토큰을 등록해 주세요.';
    }
    if (RegExp(r'API.*(not been used|disabled|not enabled)|PERMISSION_DENIED|403|firebasevertexai|AI Logic', caseSensitive: false).hasMatch(t)) {
      return 'Firebase 콘솔 → AI Logic에서 Gemini Developer API를 켜야 해요.';
    }
    if (RegExp(r'quota|429|RESOURCE_EXHAUSTED', caseSensitive: false).hasMatch(t)) return '오늘 쓸 수 있는 AI 사용량을 다 썼어요. 잠시 후 다시 시도해 주세요.';
    // 그 밖의 오류는 원인을 찾을 수 있게 원문 앞부분을 함께 보여 줌
    final raw = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return 'AI에 연결하지 못했어요. [다시 연결]을 눌러 주세요.\n(${raw.length > 160 ? '${raw.substring(0, 160)}…' : raw})';
  }

  /// [storeData] 를 근거로 [question] 에 답한다. 실패하면 null (호출한 쪽에서 안내)
  Future<String?> answer(String question, String storeData) => _generate(_prompt(question, storeData), maxChars: 600);

  /// 앱이 미리 계산한 [facts]만 근거로 [guide] 형식에 맞춰 짧게 답한다 (재고·판매·재입고 질문). 실패하면 null
  Future<String?> answerFacts(String question, String facts, String guide) => _generate('''
너는 식당 재고 관리 앱 '픽고'의 AI 재고 비서야.
규칙:
1. 아래 [확인된 데이터]에 있는 이름과 숫자만 그대로 써. 계산하거나 추측하거나 새 숫자를 만들지 마.
2. [확인된 데이터]에 없는 내용은 말하지 마.
3. 한국어 존댓말, 표·마크다운 없이 답해.
4. $guide

[확인된 데이터]
$facts

[질문]
$question''', maxChars: 500);

  /// 손글씨·흐린 명세표: 글자 인식(OCR)으로 읽은 글자를 "품목명 | 규격 | 단위 | 수량 | 단가" 줄로 정리.
  /// 사진을 직접 보내지 않고, 휴대폰이 읽은 글자만 보낸다. 실패하면 null
  Future<String?> structureInvoice(String ocrText) {
    final text = ocrText.length > 2500 ? ocrText.substring(0, 2500) : ocrText;
    return _generate('''
아래는 거래명세표(납품서) 사진에서 글자 인식으로 읽은 글자야. 손글씨라서 순서가 섞이거나 틀린 글자가 있을 수 있어.
품목 줄만 골라서 한 줄에 하나씩 다음 형식으로만 써. 설명은 쓰지 마.
품목명 | 규격 | 단위 | 수량 | 단가
규칙:
1. 글자에 없는 품목이나 숫자는 지어내지 마. 모르는 칸은 - 로 써.
2. 수량은 정수만. 합계·공급가액·세액·사업자 정보 줄은 빼.
3. 덤·서비스로 적힌 품목은 단가를 0으로 써.

[인식한 글자]
$text''', maxChars: 1500);
  }

  /// 프롬프트 하나로 답 만들기. 쓰던 모델이 없어졌으면 한 번 다시 골라서 재시도. 실패하면 null
  Future<String?> _generate(String prompt, {required int maxChars, bool retried = false}) async {
    if (_model == null && _selecting != null) await _selecting;
    final model = _model;
    if (model == null || busy) return null;
    busy = true;
    notifyListeners();
    try {
      final r = await model.generateContent([Content.text(prompt)]).timeout(const Duration(seconds: 40));
      var text = _clean(r.text ?? '');
      if (text.length > maxChars) text = text.substring(0, maxChars);
      return text.isEmpty ? null : text;
    } catch (e) {
      debugPrint('Gemini 오류 ($_modelId): $e');
      final gone = RegExp(r'not found|404|not supported|deprecated|NOT_FOUND', caseSensitive: false).hasMatch('$e');
      if (gone && !retried) {
        busy = false;
        await retry(); // 다른 모델로 자동 교체
        return _generate(prompt, maxChars: maxChars, retried: true);
      }
      if (!_looksOffline(e)) {
        errorMessage = _why(e);
        notifyListeners();
      }
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  String _prompt(String question, String storeData) => '''
너는 식당 재고 관리 앱 '픽고'의 AI 재고 비서야. 이 매장의 재고 관리만 돕는다.
규칙:
1. 질문이 이 매장의 재고·입고·발주·판매·메뉴·원가·거래처와 관련 없으면(날씨, 뉴스, 잡담, 숙제, 코딩, 건강·법률·투자 상담, 다른 가게 이야기 등) 다른 말 없이 OFF_TOPIC 한 단어만 출력해.
2. 아래 [매장 데이터]에 있는 숫자와 이름만 사용해. 숫자나 품목을 지어내거나 추측하지 마.
3. 데이터에 없는 내용이면 "앱에 그 정보가 없어요"라고 답해.
4. 한국어 존댓말로 2~3문장 이내로 짧게 답해. 표나 마크다운은 쓰지 마.
5. 재입고 문자를 원하면 부족 품목을 알려 주고 "아래 [재입고 문자 만들기]를 눌러 주세요"라고 답해. 문자를 보냈다거나 주문했다고 말하지 마.
6. 레시피·옵션을 바꿔 달라는 요청은 "‘토마토 샐러드 토마토 3개로 바꿔 줘’처럼 메뉴·재료·수량을 함께 말해 주세요"라고 안내해. 직접 바꿨다고 말하지 마.
7. "언제 떨어져?" 같은 질문은 [매장 데이터]의 소진 예상 값으로 답해.

[매장 데이터]
$storeData

[질문]
$question''';

  /// 마크다운 기호·앞뒤 공백 정리
  String _clean(String s) => s.replaceAll(RegExp(r'[*#`]'), '').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}
