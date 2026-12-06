/// F-112·F-113 Gemini(Interactions API) 호출 — **앱이 밖으로 통신하는 유일한 곳**(`ai_network_test`가 소스를 훑어 지킨다).
///
/// `POST …/v1beta/interactions` · 키는 `x-goog-api-key` 헤더에만(주소에 `key=`를 붙이지 않는다 — 로그·프록시에 남는다) ·
/// `store:false`(Google에 대화를 보관하지 않음). 모양은 privaterecord `gemini.dart`와 같다(2026-12-06 실호출 200 completed).
/// 보내는 것은 프롬프트(system_instruction)와 기록 요약(사용자 입력) 두 덩이뿐 — 도구·웹 검색·이미지 없음.
/// 틀린 키 = 400 `API_KEY_INVALID`(401 아님) · 오류 본문이 배열 `[{"error":…}]`일 때가 있다(privaterecord 2026-11-04 실측).
/// 로그에는 상태·길이만 — 키·요약·답 글은 남기지 않는다.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

const geminiEndpoint = 'https://generativelanguage.googleapis.com/v1beta/interactions';
const geminiApiRevision = '2026-05-20';

/// 모델 고정(F-111 가정 — 모델 고르기 없음). privaterecord 기본값, 실호출 확인.
const geminiModel = 'gemini-3.8-flash';

/// 답 최대 출력 토큰·시간 제한(F-111 가정).
const geminiMaxTokens = 2000;
const geminiTimeLimit = Duration(seconds: 60);

/// 화면에 보일 실패 종류 — 문구는 상태만(원인은 [GeminiError.detail]로 로그에만).
enum AiFail {
  noKey('설정에서 Gemini API 키를 넣어 주세요'),
  auth('키가 맞지 않습니다'),
  rateLimit('사용 한도에 걸렸습니다. 잠시 뒤 다시'),
  network('연결하지 못했습니다'),
  other('AI 답을 받지 못했습니다');

  const AiFail(this.text);
  final String text;
}

class GeminiError implements Exception {
  GeminiError(this.kind, this.detail);
  final AiFail kind;

  /// 로그용 원인(HTTP 상태·오류 코드·본문 앞부분). 화면에 보이지 않는다.
  final String detail;

  @override
  String toString() => 'GeminiError(${kind.name}: $detail)';
}

/// 오류 본문을 로그용으로 — 앞 200자만, 잘랐으면 전체 길이를 붙인다(조용한 절단 금지).
String _cut(String body) => body.length > 200 ? '${body.substring(0, 200)}…(전체 ${body.length}자)' : body;

class Gemini {
  /// [client]는 부를 때마다 새 클라이언트를 만든다(테스트는 가짜를 넣는다).
  Gemini({http.Client Function()? client, this.timeout = geminiTimeLimit}) : _client = client ?? http.Client.new;

  final http.Client Function() _client;
  final Duration timeout;

  /// 요청 본문 — 테스트가 이 모양을 본다.
  static Map<String, Object?> body(String system, String input) => {
        'model': geminiModel,
        'system_instruction': system,
        'store': false,
        'generation_config': {'max_output_tokens': geminiMaxTokens},
        'input': [
          {
            'type': 'user_input',
            'content': [
              {'type': 'text', 'text': input},
            ],
          },
        ],
      };

  static Map<String, String> headers(String apiKey) => {
        'x-goog-api-key': apiKey,
        'Api-Revision': geminiApiRevision,
        'content-type': 'application/json',
      };

  /// 한 번 묻고 답 글을 받는다. 실패는 [GeminiError]로 던진다.
  Future<String> ask(String apiKey, String system, String input) async {
    final c = _client();
    final http.Response res;
    try {
      res = await c
          .post(Uri.parse(geminiEndpoint), headers: headers(apiKey), body: jsonEncode(body(system, input)))
          .timeout(timeout);
    } on TimeoutException catch (e) {
      throw GeminiError(AiFail.network, '시간 초과: $e');
    } on Exception catch (e) {
      // SocketException·ClientException 등 — 연결 자체가 안 됐다.
      throw GeminiError(AiFail.network, '연결 실패: ${e.runtimeType}');
    } finally {
      c.close();
    }
    final text = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (res.statusCode != 200) throw geminiErrorFor(res.statusCode, text);
    return parseGeminiReply(text);
  }
}

/// 오류 본문 → (code, message, reasons). 객체 `{"error":…}`와 배열 `[{"error":…}]` 둘 다 온다.
(String, String, Set<String>) _errorParts(String body) {
  try {
    var j = jsonDecode(body);
    if (j is List && j.isNotEmpty) j = j.first;
    if (j is Map && j['error'] is Map) {
      final e = j['error'] as Map;
      final reasons = <String>{
        for (final d in (e['details'] is List ? e['details'] as List : const []))
          if (d is Map && d['reason'] is String) d['reason'] as String,
      };
      final code = e['code'] is String ? e['code'] as String : (e['status'] is String ? e['status'] as String : '');
      return (code, _cut('${e['message'] ?? ''}'), reasons);
    }
  } on FormatException {
    // 본문이 JSON이 아니면 앞부분만 detail에 남긴다(아래).
  }
  return ('', _cut(body), const {});
}

/// HTTP 상태 → 실패 종류. 원인 글은 로그용 detail에만.
GeminiError geminiErrorFor(int status, String body) {
  final (code, message, reasons) = _errorParts(body);
  final detail = ['HTTP $status', if (code.isNotEmpty) code, if (reasons.isNotEmpty) reasons.join(','), message].join(': ');
  final kind = switch (status) {
    400 when reasons.contains('API_KEY_INVALID') => AiFail.auth,
    401 || 403 => AiFail.auth,
    429 => AiFail.rateLimit,
    _ => AiFail.other,
  };
  return GeminiError(kind, detail);
}

/// 200 응답 본문 → 답 글(`model_output`의 text만 모은다). `incomplete`(잘림)는 받은 데까지 쓴다 — 글이 비면 실패.
String parseGeminiReply(String body) {
  final Object? j;
  try {
    j = jsonDecode(body);
  } on FormatException catch (e) {
    throw GeminiError(AiFail.other, 'JSON 아님: ${e.message}');
  }
  if (j is! Map) throw GeminiError(AiFail.other, '최상위가 객체가 아님');
  final status = j['status'];
  if (status != 'completed' && status != 'incomplete') throw GeminiError(AiFail.other, 'status=$status');
  final buf = StringBuffer();
  for (final s in j['steps'] is List ? j['steps'] as List : const <Object?>[]) {
    if (s is Map && s['type'] == 'model_output' && s['content'] is List) {
      for (final c in s['content'] as List) {
        if (c is Map && c['type'] == 'text' && c['text'] is String) buf.write(c['text']);
      }
    }
  }
  final text = buf.toString().trim();
  if (text.isEmpty) throw GeminiError(AiFail.other, '답 글이 비어 있음(status=$status)');
  return text;
}
