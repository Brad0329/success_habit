// F-111~113 AI 테스트 공용 — 가짜 http 클라이언트(고정 응답)·키트 만들기·클립보드 가로채기. 실호출은 하지 않는다(CLAUDE.md 테스트 규칙).
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/ai_comments.dart';
import 'package:chaerok/ai_settings.dart';
import 'package:chaerok/ai_share.dart';
import 'package:chaerok/gemini.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Interactions API 200 completed 본문(privaterecord 실측 모양).
String geminiReply(String text) => jsonEncode({
      'status': 'completed',
      'steps': [
        {'type': 'user_input', 'content': [{'type': 'text', 'text': '...'}]},
        {
          'type': 'model_output',
          'content': [
            {'type': 'text', 'text': text},
          ],
        },
      ],
    });

http.Response utf8Response(String body, int status) => http.Response.bytes(utf8.encode(body), status);

/// 받은 요청을 모으고 [answer]로 답하는 가짜 서버.
class FakeServer {
  FakeServer([this.answer]);
  Future<http.Response> Function(http.Request req)? answer;
  final requests = <http.Request>[];

  Gemini gemini({Duration timeout = geminiTimeLimit}) => Gemini(
        client: () => MockClient((req) {
          requests.add(req);
          return (answer ?? (_) async => utf8Response(geminiReply('좋은 하루였어요.'), 200))(req);
        }),
        timeout: timeout,
      );

  /// n번째 요청 본문(JSON).
  Map<String, Object?> body(int n) => jsonDecode(requests[n].body) as Map<String, Object?>;

  /// n번째 요청의 사용자 입력 글(기록 요약).
  String input(int n) {
    final input = (body(n)['input']! as List).single as Map;
    return ((input['content'] as List).single as Map)['text'] as String;
  }
}

/// tmp 아래 settings/·plans/ai_comments.json으로 키트를 만든다. [key]가 있으면 키 파일을 먼저 쓴다.
AiKit makeKit(Directory tmp, FakeServer server, {String? key = 'test-key-abcd', AiShare share = const AiShare()}) {
  final settings = AiSettings(Directory('${tmp.path}/settings'));
  if (key != null) settings.setApiKey(key);
  return AiKit(
    settings: settings,
    comments: AiCommentStore(File('${tmp.path}/plans/ai_comments.json')),
    gemini: server.gemini(),
    share: share,
  );
}

/// 클립보드에 쓴 글을 모은다(시스템 채널 가로채기). 테스트 끝에 원래대로.
List<String> captureClipboard() {
  final copied = <String>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return copied;
}
