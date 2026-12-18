// 저장 위치 이름 고정 — 폰에 쌓이는 사용자 데이터 위치라 이름을 바꾸면 기존 것을 못 읽는다(기존판 D6 2026-11-15).
// 이름의 근거는 docs/SCHEMA.md '폰 안의 폴더 나무'. 위치를 더하면 여기에도 더한다.
// widget/today.json은 사용자 데이터가 아니라 산출물 — 고정하는 이유는 Kotlin 위젯이 같은 이름을 읽어서다.
import 'dart:io';

import 'package:chaerok/app_paths.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('files 폴더 안 저장 위치 이름이 그대로다(바꾸면 옛 데이터를 못 읽음)', () {
    expect(const AppPaths('/f').plans.path, '/f/plans');
    expect(const AppPaths('/f').widgetSummary.path, '/f/widget/today.json');
    expect(planFileName, 'plans.json');
    expect(reviewFileName, 'reviews.json');
    expect(logFileName, 'chaerok.log');
    // F-111·F-112 (SCHEMA 변경 이력 2026-12-06)
    expect(const AppPaths('/f').aiComments.path, '/f/plans/ai_comments.json');
    expect(const AppPaths('/f').settings.path, '/f/settings');
    expect(aiCommentsFileName, 'ai_comments.json');
    expect(apiKeyFileName, 'gemini_api_key.txt');
    expect(settingsPasswordFileName, 'settings_password.txt');
    expect(dayPromptFileName, 'ai_prompt_day.txt');
    expect(periodPromptFileName, 'ai_prompt_period.txt');
    // F-114 (SCHEMA 변경 이력 2026-12-07) — alarm/weekly.json은 산출물이지만 Kotlin 알람 수신기가 같은 이름을 읽는다.
    expect(alarmsFileName, 'alarms.json');
    expect(const AppPaths('/f').alarms.path, '/f/settings/alarms.json');
    expect(const AppPaths('/f').alarmWeekly.path, '/f/alarm/weekly.json');
    // F-115 (SCHEMA 변경 이력 2026-12-08) — timer/running.json은 산출물이지만 Kotlin 타이머 수신기가 같은 이름을 쓴다.
    expect(timersFileName, 'timers.json');
    expect(const AppPaths('/f').timers.path, '/f/settings/timers.json');
    expect(const AppPaths('/f').timerRunning.path, '/f/timer/running.json');
    // F-116 (SCHEMA 변경 이력 2026-12-12)
    expect(sleepFileName, 'sleep.json');
    expect(sleepGoalFileName, 'sleep_goal.txt');
    expect(const AppPaths('/f').sleep.path, '/f/plans/sleep.json');
    expect(const AppPaths('/f').sleepGoal.path, '/f/settings/sleep_goal.txt');
    // F-117 (SCHEMA 변경 이력 2026-12-17)
    expect(chatRoomFileName, 'chat_room.txt');
    expect(chatNameFileName, 'chat_name.txt');
    expect(chatReadFileName, 'chat_read.txt');
    expect(const AppPaths('/f').chatRoom.path, '/f/settings/chat_room.txt');
    expect(const AppPaths('/f').chatName.path, '/f/settings/chat_name.txt');
    expect(const AppPaths('/f').chatRead.path, '/f/settings/chat_read.txt');
    // F-118 (SCHEMA 변경 이력 2026-12-18) — widget/chat_dot.txt는 산출물이지만 Kotlin 위젯이 같은 이름을 읽는다.
    expect(const AppPaths('/f').chatDot.path, '/f/widget/chat_dot.txt');
  });

  test('저장 파일 이름은 app_paths.dart에서만 적는다(Phase 007 B10 — 다른 파일이 조합하면 여기 고정이 안 걸린다)', () {
    final literal = RegExp(r"[/'](plans\.json|reviews\.json|chaerok\.log|ai_comments\.json|alarms\.json|weekly\.json|timers\.json|running\.json|sleep\.json|\w+\.txt)'");
    final hits = <String>[];
    for (final f in Directory('lib').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final (k, line) in f.readAsLinesSync().indexed) {
        if (line.trimLeft().startsWith('//')) continue; // 주석의 설명은 괜찮다
        if (literal.hasMatch(line)) hits.add('${f.uri.pathSegments.last}:${k + 1}');
      }
    }
    expect(hits.length, 18, reason: '$hits');
    expect(hits.every((h) => h.startsWith('app_paths.dart:')), isTrue, reason: '$hits');
  });
}
