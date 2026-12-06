// F-112 하루 AI 코멘트 — 기록 요약·요청 본문·저장(실제 plans/ai_comments.json)·깨진 파일·오류 분류·로그·통신 한 곳·화면.
// Gemini는 가짜 http 클라이언트(고정 응답)로 본다. 카드 모양·실제 키로 받기는 사용자 실테스트.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/ai_comments.dart';
import 'package:chaerok/ai_settings.dart';
import 'package:chaerok/ai_summary.dart';
import 'package:chaerok/gemini.dart';
import 'package:chaerok/log.dart';
import 'package:chaerok/plan_screen.dart';
import 'package:chaerok/plans.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'ai_fakes.dart';

// 11월 13일 = 금요일(오늘).
DateTime d(int day) => DateTime(2026, 11, day);

void main() {
  late Directory tmp;
  late Directory plansDir;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_ai_day');
    plansDir = Directory('${tmp.path}/plans');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String log() => File('${tmp.path}/chaerok.log').existsSync() ? File('${tmp.path}/chaerok.log').readAsStringSync() : '';
  String idOf(PlanStore s, String title) => s.current.firstWhere((i) => i.title == title).id;

  /// DO [운동 체크, 독서 미체크, 산책 보류] + DON'T [야식 어김] — 11-13.
  Future<PlanStore> seed() async {
    final s = PlanStore(plansDir, now: () => d(13));
    await s.saveItems([
      (null, '운동', PlanKind.doIt),
      (null, '독서', PlanKind.doIt),
      (null, '산책', PlanKind.doIt),
      (null, '야식', PlanKind.dont),
    ], d(13));
    await s.toggle(d(13), idOf(s, '운동'), d(13));
    await s.toggleHold(d(13), idOf(s, '산책'), d(13));
    return s;
  }

  test('(변이) 요약의 합계·줄별 상태가 그날 화면 셈과 같다 — DO 1/2 · DON\'T 0/1, 산책 보류', () async {
    final s = await seed();
    final text = daySummary(s, d(13), d(13));
    final lines = text.split('\n');
    expect(lines, containsAllInOrder(['DO', '- 운동: 한 것', '- 독서: 안 한 것', '- 산책: 보류', "DON'T", '- 야식: 어김']));
    expect(lines, contains("합계: DO 1/2 · DON'T 0/1"));
    // 화면 묶음 머리와 같은 셈(PlanStore.summary)
    expect(s.summary(d(13), kind: PlanKind.doIt), (1, 2));
    expect(s.summary(d(13), kind: PlanKind.dont), (0, 1));
    expect(lines.first, '날짜: 2026-11-13 (금)');
  });

  test('요약에 정체성 문장·하루 평가 글이 들어가고, 없으면 "하루 평가 없음" / 당일 계획이 들어간다', () async {
    final s = await seed();
    expect(daySummary(s, d(13), d(13)), contains('하루 평가 없음'));
    expect(daySummary(s, d(13), d(13)), isNot(contains('나는 이런 사람')));
    await s.saveIdentities(['나는 운동하는 사람이다']);
    await s.saveReview(d(13), '보고서를 끝냈다', d(13));
    expect(await s.addOneDay(d(13), '병원 가기', PlanKind.doIt, d(13)), isNull);
    final text = daySummary(s, d(13), d(13));
    expect(text, contains('나는 이런 사람: 나는 운동하는 사람이다'));
    expect(text, contains('하루 평가: 보고서를 끝냈다'));
    expect(text, isNot(contains('하루 평가 없음')));
    expect(text, contains('- 병원 가기: 안 한 것 (당일 계획)'));
  });

  test('요청 본문: model·store:false·system_instruction(기본/설정)·사용자 입력 = 요약, 키는 헤더에만', () async {
    final server = FakeServer();
    final kit = makeKit(tmp, server, key: 'AIzaKEY-zz99');
    final a = await requestAiComment(kit, AiPromptKind.day, '요약 글');
    expect(a.text, '좋은 하루였어요.');
    expect(server.requests, hasLength(1));
    final req = server.requests.single;
    expect(req.method, 'POST');
    expect(req.url.toString(), geminiEndpoint);
    expect(req.url.toString(), isNot(contains('key=')));
    expect(req.url.toString(), isNot(contains('AIzaKEY')));
    expect(req.headers['x-goog-api-key'], 'AIzaKEY-zz99');
    expect(req.headers['Api-Revision'], '2026-05-20');
    expect(req.body, isNot(contains('AIzaKEY')), reason: '키는 본문에 없다');
    final body = server.body(0);
    expect(body['model'], 'gemini-3.8-flash');
    expect(body['store'], false);
    expect(body['system_instruction'], defaultDayPrompt);
    expect(body['generation_config'], {'max_output_tokens': 2000});
    expect(server.input(0), '요약 글');
    kit.settings.setPrompt(AiPromptKind.day, '내 프롬프트');
    await requestAiComment(kit, AiPromptKind.day, '요약 글');
    expect(server.body(1)['system_instruction'], '내 프롬프트');
  });

  test('(변이) 코멘트 저장: 12-05가 있을 때 12-06을 저장하면 파일을 새로 읽어 두 날 다 / 같은 날 다시 → 그날만 새 글', () {
    final file = File('${plansDir.path}/ai_comments.json');
    final store = AiCommentStore(file);
    expect(store.save(DateTime(2026, 12, 5), '어제 코멘트', DateTime(2026, 12, 5, 22)), isTrue);
    expect(AiCommentStore(file).save(DateTime(2026, 12, 6), '오늘 코멘트', DateTime(2026, 12, 6, 21, 30)), isTrue);
    Map<String, Object?> read() => jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    expect(read(), {
      '2026-12-05': {'text': '어제 코멘트', 'at': '2026-12-05T22:00:00.000'},
      '2026-12-06': {'text': '오늘 코멘트', 'at': '2026-12-06T21:30:00.000'},
    });
    expect(AiCommentStore(file).save(DateTime(2026, 12, 6), '다시 받은 코멘트', DateTime(2026, 12, 6, 23)), isTrue);
    expect(read()['2026-12-05'], {'text': '어제 코멘트', 'at': '2026-12-05T22:00:00.000'});
    expect(read()['2026-12-06'], {'text': '다시 받은 코멘트', 'at': '2026-12-06T23:00:00.000'});
    expect(AiCommentStore(file).commentOn(DateTime(2026, 12, 6))?.text, '다시 받은 코멘트');
  });

  test('(변이) 깨진 ai_comments.json → 저장 거부, 파일 바이트 그대로, 로그 1줄 — 계획·평가 저장은 그대로 된다', () async {
    final s = await seed();
    final file = File('${plansDir.path}/ai_comments.json')..writeAsStringSync('{"2026-11-12": 깨짐');
    final before = file.readAsBytesSync();
    final store = AiCommentStore(file);
    expect(store.broken, isTrue);
    expect(store.save(d(13), '코멘트', d(13)), isFalse);
    expect(file.readAsBytesSync(), before);
    expect(RegExp('AI 코멘트 파일을 읽지 못함').allMatches(log()).length, 1);
    expect(await s.saveReview(d(13), '평가는 된다', d(13)), isTrue);
    expect(await s.toggle(d(13), idOf(s, '독서'), d(13)), isTrue);
    final again = PlanStore(plansDir, now: () => d(13));
    expect(again.reviewOn(d(13)), '평가는 된다');
    expect(again.doneOn(d(13)), contains(idOf(s, '독서')));
  });

  group('오류 분류', () {
    Future<AiAnswer> ask(FakeServer server, {String? key = 'AIzaKEY-zz99'}) =>
        requestAiComment(makeKit(tmp, server, key: key), AiPromptKind.day, '요약');

    test('키 없음이면 요청 0회 + 키 안내 / 400 API_KEY_INVALID / 429 / 시간 초과·소켓 오류 — 문구에 본문·키 없음', () async {
      final server = FakeServer();
      expect((await ask(server, key: null)).error, '설정에서 Gemini API 키를 넣어 주세요');
      expect(server.requests, isEmpty);

      const invalid = '[{"error":{"code":400,"message":"API key not valid. BODYSECRET","status":"INVALID_ARGUMENT",'
          '"details":[{"@type":"type.googleapis.com/google.rpc.ErrorInfo","reason":"API_KEY_INVALID"}]}}]';
      final cases = <(Future<http.Response> Function(http.Request), String)>[
        ((_) async => utf8Response(invalid, 400), '키가 맞지 않습니다'),
        ((_) async => utf8Response('{"error":{"code":429,"message":"quota BODYSECRET","status":"RESOURCE_EXHAUSTED"}}', 429),
            '사용 한도에 걸렸습니다. 잠시 뒤 다시'),
        ((_) async => throw TimeoutException('느림'), '연결하지 못했습니다'),
        ((_) async => throw const SocketException('없음'), '연결하지 못했습니다'),
        ((_) async => utf8Response('<html>BODYSECRET</html>', 500), 'AI 답을 받지 못했습니다'),
      ];
      for (final (answer, want) in cases) {
        final a = await ask(FakeServer(answer));
        expect(a.text, isNull);
        expect(a.error, want);
        expect(a.error, isNot(contains('BODYSECRET')));
        expect(a.error, isNot(contains('AIzaKEY')));
        expect(a.error, isNot(contains('400')));
      }
    });

    testWidgets('geminiTimeLimit 경계: 60초 직전엔 기다리고, 60초면 연결 실패', (t) async {
      final never = Completer<http.Response>();
      final kit = makeKit(tmp, FakeServer((_) => never.future));
      AiAnswer? got;
      unawaited(requestAiComment(kit, AiPromptKind.day, '요약').then((a) => got = a));
      await t.pump(geminiTimeLimit - const Duration(milliseconds: 1));
      expect(got, isNull);
      await t.pump(const Duration(milliseconds: 1));
      expect(got?.error, '연결하지 못했습니다');
      expect(geminiTimeLimit, const Duration(seconds: 60));
    });
  });

  test('(변이) 로그에 키·계획 이름·평가 글·AI 답 글이 남지 않는다', () async {
    final s = PlanStore(plansDir, now: () => d(13));
    await s.saveItems([(null, '비밀운동이름', PlanKind.doIt)], d(13));
    await s.saveReview(d(13), '비밀평가글귀', d(13));
    final server = FakeServer((_) async => utf8Response(geminiReply('비밀답글내용'), 200));
    final kit = makeKit(tmp, server, key: 'SECRETKEY-qq77');
    final summary = daySummary(s, d(13), d(13));
    final a = await requestAiComment(kit, AiPromptKind.day, summary);
    expect(a.text, '비밀답글내용');
    expect(kit.comments.save(d(13), a.text!, d(13)), isTrue);
    expect(server.input(0), allOf(contains('비밀운동이름'), contains('비밀평가글귀')), reason: '보낸 것에는 들어 있다');
    final all = log();
    expect(all, contains('AI 코멘트(day) 받음'), reason: '로그 파일을 실제로 썼다');
    for (final secret in ['SECRETKEY', 'qq77', '비밀운동이름', '비밀평가글귀', '비밀답글내용']) {
      expect(all, isNot(contains(secret)), reason: secret);
    }
  });

  test('(변이) 밖으로 나가는 통신은 한 곳 — http를 쓰는 lib 파일은 gemini.dart 하나, 그 파일의 주소는 Gemini 엔드포인트 하나', () {
    final net = RegExp(r"package:http/|\bHttpClient\b|dart:io'\s+show[^;]*HttpClient");
    final users = [
      for (final f in Directory('lib').listSync().whereType<File>().where((f) => f.path.endsWith('.dart')))
        if (net.hasMatch(f.readAsStringSync())) f.uri.pathSegments.last,
    ];
    expect(users, ['gemini.dart']);
    final src = File('lib/gemini.dart').readAsStringSync();
    final urls = {for (final m in RegExp(r'''https?://[^'"\s)]+''').allMatches(src)) m.group(0)!};
    expect(urls, {geminiEndpoint});
    expect(geminiEndpoint, 'https://generativelanguage.googleapis.com/v1beta/interactions');
  });

  group('화면', () {
    Future<(PlanStore, AiKit, FakeServer)> show(WidgetTester t, {FakeServer? server}) async {
      final s = (await t.runAsync(seed))!;
      final srv = server ?? FakeServer();
      final kit = makeKit(tmp, srv);
      t.view.physicalSize = const Size(800, 3000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          home: PlanScreen(
              store: s, ai: kit, now: () => DateTime(2026, 11, 13, 21, 4), takeFocusToday: () async => false)));
      await t.pump();
      return (s, kit, srv);
    }

    final button = find.byKey(const ValueKey('ai-day-button'));
    Finder day(int n) => find.text('$n').first;

    testWidgets('오늘·지난 날에 버튼, 미래엔 없음 / 누르면 카드에 답 글, 다시 열면 저장된 카드', (t) async {
      final (_, kit, server) = await show(t);
      expect(button, findsOneWidget);
      await t.tap(day(20));
      await t.pump();
      expect(button, findsNothing);
      expect(find.byKey(const ValueKey('ai-day-card')), findsNothing);
      await t.tap(day(12));
      await t.pump();
      expect(button, findsOneWidget);

      await t.tap(day(13));
      await t.pump();
      await t.tap(button);
      await t.pumpAndSettle();
      expect(server.requests, hasLength(1));
      expect(t.widget<Text>(find.byKey(const ValueKey('ai-day-text'))).data, '좋은 하루였어요.');
      expect(find.text('✦ AI 코멘트 · 11월 13일'), findsOneWidget);
      expect(button, findsNothing);
      expect(kit.comments.commentOn(d(13))?.text, '좋은 하루였어요.');

      await t.tap(day(12));
      await t.pump();
      expect(find.byKey(const ValueKey('ai-day-card')), findsNothing);
      await t.tap(day(13));
      await t.pump();
      expect(t.widget<Text>(find.byKey(const ValueKey('ai-day-text'))).data, '좋은 하루였어요.');
      expect(server.requests, hasLength(1), reason: '다시 열면 저장된 카드 — 새 요청 없음');
    });

    testWidgets('받는 중 두 번 눌러도 요청 1회 / 다시 받기는 그날 글을 덮고, 실패하면 옛 카드 + 오류 한 줄', (t) async {
      final gate = Completer<http.Response>();
      final server = FakeServer((_) => gate.future);
      final (_, kit, _) = await show(t, server: server);
      await t.tap(button);
      await t.tap(button, warnIfMissed: false);
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(server.requests, hasLength(1));
      gate.complete(utf8Response(geminiReply('첫 코멘트'), 200));
      await t.pumpAndSettle();
      expect(server.requests, hasLength(1));
      expect(find.text('첫 코멘트'), findsOneWidget);

      server.answer = (_) async => utf8Response(geminiReply('두 번째 코멘트'), 200);
      await t.tap(find.byKey(const ValueKey('ai-day-again')));
      await t.pumpAndSettle();
      expect(find.text('두 번째 코멘트'), findsOneWidget);
      expect(kit.comments.commentOn(d(13))?.text, '두 번째 코멘트');

      server.answer = (_) async => utf8Response('{"error":{"code":429}}', 429);
      await t.tap(find.byKey(const ValueKey('ai-day-again')));
      await t.pumpAndSettle();
      expect(find.text('두 번째 코멘트'), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const ValueKey('ai-error'))).data, '사용 한도에 걸렸습니다. 잠시 뒤 다시');
      expect(kit.comments.commentOn(d(13))?.text, '두 번째 코멘트');
    });

    testWidgets('깨진 코멘트 파일이면 받은 글은 카드로 보이고 "저장하지 못했습니다"', (t) async {
      Directory('${tmp.path}/plans').createSync(recursive: true);
      final file = File('${tmp.path}/plans/ai_comments.json')..writeAsStringSync('[깨짐');
      await show(t);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text('좋은 하루였어요.'), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const ValueKey('ai-error'))).data, '저장하지 못했습니다');
      expect(file.readAsStringSync(), '[깨짐');
    });
  });
}
