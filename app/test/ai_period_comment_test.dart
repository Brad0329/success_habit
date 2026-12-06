// F-113 기간 AI 코멘트 — 요약 숫자가 통계와 같다·검색어와 상관없이 기간 전체·지운 항목·기간 프롬프트·화면(팝업, 저장 0).
// 실제 PlanStore 파일로 만든 기록을 센다. Gemini는 가짜 http 클라이언트. 팝업 모양·실제 키로 받기는 사용자 실테스트.
import 'dart:io';

import 'package:chaerok/ai_comments.dart';
import 'package:chaerok/ai_settings.dart';
import 'package:chaerok/ai_summary.dart';
import 'package:chaerok/log.dart';
import 'package:chaerok/plan_stats.dart';
import 'package:chaerok/plan_stats_screen.dart';
import 'package:chaerok/plans.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_fakes.dart';

// 10월 5~9일 = 월~금.
DateTime d(int day) => DateTime(2026, 10, day);

void main() {
  late Directory tmp;
  late Directory plansDir;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_ai_period');
    plansDir = Directory('${tmp.path}/plans');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String idOf(PlanStore s, String title) => s.current.firstWhere((i) => i.title == title).id;

  /// F-037 수용 기준 예 — 운동 2/3 · 독서 0/2 보류 1 (10-05~07).
  Future<PlanStore> seed() async {
    final s = PlanStore(plansDir);
    await s.saveList([(null, '운동'), (null, '독서')], d(5));
    final run = idOf(s, '운동'), read = idOf(s, '독서');
    await s.toggle(d(5), run, d(7));
    await s.toggle(d(6), run, d(7));
    await s.toggleHold(d(6), read, d(7));
    return s;
  }

  test('(변이) 요약의 항목별 숫자·비율이 같은 기간 통계 결과와 같다 — 운동 2/3 · 독서 0/2 보류 1', () async {
    final s = await seed();
    final lines = periodSummary(s, d(5), d(7), d(7)).split('\n');
    expect(lines.first, '기간: 2026-10-05 ~ 2026-10-07 (3일)');
    expect(lines, contains('합계: DO 2/5 (40%)'));
    expect(lines, contains('- 운동: 2 / 3일 · 67% · 보류 0일 · 최장 연속 2일'));
    expect(lines, contains('- 독서: 0 / 2일 · 0% · 보류 1일 · 최장 연속 0일'));
    // 같은 계산(planStats)과 줄마다 대조
    for (final st in planStats(s, d(5), d(7), d(7)).current) {
      expect(lines.any((l) => l.startsWith('- ${st.item.title}: ${st.done} / ${st.due}일 · ${ratePct(st.rate!)}% · 보류 ${st.held}일')),
          isTrue, reason: st.item.title);
    }
  });

  test('지운 항목 묶음이 들어간다(기간 전체)', () async {
    final s = await seed();
    await s.saveList([(idOf(s, '운동'), '운동')], d(7)); // 독서를 07일부터 지움
    final text = periodSummary(s, d(5), d(7), d(7));
    expect(text, contains('지운 항목\n- 독서: 0 / 1일 · 0% · 보류 1일 · 최장 연속 0일 (DO)'));
  });

  test('system_instruction = 설정 기간 프롬프트(없으면 기본)', () async {
    final server = FakeServer();
    final kit = makeKit(tmp, server);
    await requestAiComment(kit, AiPromptKind.period, '기간 요약');
    expect(server.body(0)['system_instruction'], defaultPeriodPrompt);
    kit.settings.setPrompt(AiPromptKind.period, '기간은 숫자로');
    await requestAiComment(kit, AiPromptKind.period, '기간 요약');
    expect(server.body(1)['system_instruction'], '기간은 숫자로');
    expect(server.input(1), '기간 요약');
  });

  group('화면', () {
    final button = find.byKey(const ValueKey('ai-period-button'));

    Future<(AiKit, FakeServer)> show(WidgetTester t, PlanStore s) async {
      final server = FakeServer((_) async => utf8Response(geminiReply('이번 달은 꾸준했어요.'), 200));
      final kit = makeKit(tmp, server);
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: PlanStatsScreen(store: s, ai: kit, now: () => DateTime(2026, 10, 7, 21))));
      return (kit, server);
    }

    testWidgets('계획 있는 기간에 버튼 → 누르면 팝업에 답 글 / ai_comments.json 쓰기 0 / 검색어가 있어도 요약은 기간 전체', (t) async {
      final s = (await t.runAsync(seed))!;
      final (_, server) = await show(t, s);
      expect(button, findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('plan-stats-search')), '독');
      await t.pump();
      expect(find.text('운동'), findsNothing, reason: '화면은 검색어로 걸렀다');
      await t.tap(button);
      await t.pumpAndSettle();
      expect(server.requests, hasLength(1));
      expect(server.input(0), allOf(contains('- 운동: 2 / 3일'), contains('- 독서: 0 / 2일')));
      expect(find.byKey(const ValueKey('ai-period-dialog')), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const ValueKey('ai-period-text'))).data, '이번 달은 꾸준했어요.');
      expect(find.text('✦ AI 코멘트 · 10/01~10/07'), findsOneWidget);
      await t.tap(find.text('닫기'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-period-dialog')), findsNothing);
      expect(File('${plansDir.path}/ai_comments.json').existsSync(), isFalse);
    });

    testWidgets('계획 없는 기간이면 버튼 없음', (t) async {
      final s = PlanStore(plansDir); // 목록 없음
      await show(t, s);
      expect(find.text('이 기간에는 계획이 없습니다'), findsOneWidget);
      expect(button, findsNothing);
    });
  });
}
