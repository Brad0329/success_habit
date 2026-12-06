// F-111 AI 키 설정 + 프롬프트 편집 — 실제 settings/ 파일을 읽어 본다. 키 칸·창 모양은 사용자 실테스트.
import 'dart:io';

import 'package:chaerok/ai_comments.dart';
import 'package:chaerok/ai_settings.dart';
import 'package:chaerok/ai_settings_screen.dart';
import 'package:chaerok/log.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_fakes.dart';

void main() {
  late Directory tmp;
  late Directory dir;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_ai_settings');
    dir = Directory('${tmp.path}/settings');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  File f(String name) => File('${dir.path}/$name');
  String log() => File('${tmp.path}/chaerok.log').existsSync() ? File('${tmp.path}/chaerok.log').readAsStringSync() : '';

  test('키 저장 → 새로 읽어도 그 키, 파일 = 앞뒤 공백 자른 키 / 빈 값 → 파일 없음 / 표시는 •••• + 끝 4자리', () {
    final s = AiSettings(dir);
    expect(s.apiKey, isNull);
    expect(s.maskedKey, isNull);
    s.setApiKey('  AIzaSyTEST-abcd \n');
    expect(f('gemini_api_key.txt').readAsStringSync(), 'AIzaSyTEST-abcd');
    final again = AiSettings(dir);
    expect(again.apiKey, 'AIzaSyTEST-abcd');
    expect(again.maskedKey, '••••abcd');
    again.setApiKey('abcd');
    expect(again.maskedKey, '••••', reason: '4자 이하면 끝 4자리도 안 보인다');
    again.setApiKey('   ');
    expect(f('gemini_api_key.txt').existsSync(), isFalse);
    expect(AiSettings(dir).apiKey, isNull);
  });

  group('(변이) 키 칸 잠금', () {
    Future<AiSettings> show(WidgetTester t) async {
      final s = AiSettings(dir)..setApiKey('old-key-1234');
      await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [AiSettingsSection(settings: s)]))));
      return s;
    }

    Future<void> unlock(WidgetTester t, String pw) async {
      await t.tap(find.byKey(const ValueKey('ai-key-button')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('ai-password-field')), pw);
      await t.tap(find.byKey(const ValueKey('ai-password-ok')));
      await t.pumpAndSettle();
    }

    Future<void> cancelKeyDialog(WidgetTester t) async {
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
    }

    testWidgets('비밀번호가 틀리면 키 입력 창이 안 열리고 키 파일 그대로 / 맞는 비밀번호·1111이면 열린다(바꾼 뒤에도 1111)', (t) async {
      final s = await show(t);
      final key = f('gemini_api_key.txt');
      final before = key.readAsBytesSync();

      await unlock(t, '0000');
      expect(find.byKey(const ValueKey('ai-key-field')), findsNothing);
      expect(find.text('비밀번호가 맞지 않습니다'), findsOneWidget);
      expect(key.readAsBytesSync(), before);

      await unlock(t, '1111'); // 비밀번호 파일 없음 = 1111
      expect(find.byKey(const ValueKey('ai-key-field')), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('ai-key-field')), ' new-key-5678 ');
      await t.tap(find.byKey(const ValueKey('ai-key-save')));
      await t.pumpAndSettle();
      expect(key.readAsStringSync(), 'new-key-5678');
      expect(find.text('저장됨 · ••••5678'), findsOneWidget);

      expect(s.changePassword('1111', '2468', '2468'), isNull);
      await unlock(t, '2468');
      expect(find.byKey(const ValueKey('ai-key-field')), findsOneWidget);
      await cancelKeyDialog(t);
      await unlock(t, '1111');
      expect(find.byKey(const ValueKey('ai-key-field')), findsOneWidget, reason: '1111은 비밀번호를 바꿔도 늘 통한다');
      await t.tap(find.byKey(const ValueKey('ai-key-clear')));
      await t.pumpAndSettle();
      expect(key.existsSync(), isFalse);
      expect(find.text('없음'), findsOneWidget);
    });
  });

  test('비밀번호 바꾸기: 네 자리 숫자 아님·두 번 다름·지금 비밀번호 틀림 → 거부, 파일 그대로 / 바꾼 뒤 옛 비밀번호는 안 통한다', () {
    final s = AiSettings(dir);
    final pw = f('settings_password.txt');
    expect(s.changePassword('1111', '123', '123'), isNotNull);
    expect(s.changePassword('1111', '12a4', '12a4'), isNotNull);
    expect(s.changePassword('1111', '1357', '1358'), isNotNull);
    expect(pw.existsSync(), isFalse);

    expect(s.changePassword('1111', '1357', '1357'), isNull);
    expect(pw.readAsStringSync(), '1357');
    expect(s.changePassword('0000', '2468', '2468'), isNotNull);
    expect(s.changePassword('1357', '12345', '12345'), isNotNull);
    expect(pw.readAsStringSync(), '1357');

    expect(s.changePassword('1357', '2468', '2468'), isNull);
    final again = AiSettings(dir);
    expect(again.passwordMatches('1357'), isFalse, reason: '옛 비밀번호(1111 아닌 것)는 안 통한다');
    expect(again.passwordMatches('2468'), isTrue);
    expect(again.passwordMatches('1111'), isTrue);
  });

  test('프롬프트: 파일 없으면 기본 / 저장한 글이 다음 요청의 system_instruction / [기본으로]·공백뿐 → 파일 없음 / 2001자 거부, 2000자 된다', () async {
    final server = FakeServer();
    final kit = makeKit(tmp, server);
    final s = kit.settings;
    expect(s.prompt(AiPromptKind.day), defaultDayPrompt);
    expect(s.prompt(AiPromptKind.period), defaultPeriodPrompt);

    expect(s.setPrompt(AiPromptKind.day, '  짧게 칭찬만 해 줘  '), isNull);
    expect(f('ai_prompt_day.txt').readAsStringSync(), '짧게 칭찬만 해 줘');
    expect(AiSettings(dir).prompt(AiPromptKind.day), '짧게 칭찬만 해 줘');
    await requestAiComment(kit, AiPromptKind.day, '요약');
    expect(server.body(0)['system_instruction'], '짧게 칭찬만 해 줘');

    expect(s.setPrompt(AiPromptKind.day, ''), isNull); // [기본으로]
    expect(f('ai_prompt_day.txt').existsSync(), isFalse);
    expect(s.prompt(AiPromptKind.day), defaultDayPrompt);
    s.setPrompt(AiPromptKind.period, '기간 프롬프트');
    expect(s.setPrompt(AiPromptKind.period, ' \n  '), isNull);
    expect(f('ai_prompt_period.txt').existsSync(), isFalse);

    expect(s.setPrompt(AiPromptKind.day, '가' * (maxPromptChars + 1)), isNotNull);
    expect(f('ai_prompt_day.txt').existsSync(), isFalse);
    expect(s.setPrompt(AiPromptKind.day, '가' * maxPromptChars), isNull);
    expect(f('ai_prompt_day.txt').readAsStringSync().length, 2000);
    expect(maxPromptChars, 2000);
  });

  testWidgets('프롬프트 편집 창: 지금 프롬프트가 채워져 열리고, 저장하면 파일에', (t) async {
    final s = AiSettings(dir);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [AiSettingsSection(settings: s)]))));
    await t.tap(find.byKey(const ValueKey('ai-prompt-period')));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byKey(const ValueKey('ai-prompt-field'))).controller!.text, defaultPeriodPrompt);
    await t.enterText(find.byKey(const ValueKey('ai-prompt-field')), '숫자로만 말해 줘');
    await t.tap(find.byKey(const ValueKey('ai-prompt-save')));
    await t.pumpAndSettle();
    expect(f('ai_prompt_period.txt').readAsStringSync(), '숫자로만 말해 줘');
    await t.tap(find.byKey(const ValueKey('ai-prompt-period')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ai-prompt-reset')));
    await t.pumpAndSettle();
    expect(f('ai_prompt_period.txt').existsSync(), isFalse);
  });

  test('(변이) 키 파일을 못 읽으면 로그 1줄 + 없음으로 보이고, 파일은 지우거나 덮지 않는다', () {
    dir.createSync(recursive: true);
    final key = f('gemini_api_key.txt')..writeAsBytesSync([0xff, 0xfe, 0xc3, 0x28]); // UTF-8 아님 — 읽기 예외
    final before = key.readAsBytesSync();
    final s = AiSettings(dir);
    expect(s.apiKey, isNull);
    expect(s.maskedKey, isNull);
    expect(RegExp('Gemini API 키 파일을 읽지 못함').allMatches(log()).length, 1);
    expect(key.existsSync(), isTrue);
    expect(key.readAsBytesSync(), before);
    // 다른 값(프롬프트) 저장도 키 파일을 건드리지 않는다.
    s.setPrompt(AiPromptKind.day, '프롬프트');
    expect(key.readAsBytesSync(), before);
  });
}
