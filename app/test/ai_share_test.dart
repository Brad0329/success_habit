// F-112·F-113 공유 — 목록(복사 + 깔린 앱만, 고정 순서, 카카오톡 맨 끝)·고정 목록 모양·복사 글·채널 메서드 Dart↔Kotlin 대조.
// 실제 앱 목록·보내기는 사용자 실테스트.
import 'dart:io';

import 'package:chaerok/ai_share.dart';
import 'package:chaerok/log.dart';
import 'package:chaerok/plan_screen.dart';
import 'package:chaerok/plans.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_fakes.dart';

const _kt = 'android/app/src/main/kotlin/com/brad0329/chaerok/phone/MainActivity.kt';

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_ai_share');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// 공유 버튼 하나뿐인 화면 — 누르면 목록을 띄운다.
  Future<List<(String, String)>> openSheet(WidgetTester t, List<String> installed, {String text = '공유 글'}) async {
    final sent = <(String, String)>[];
    final share = AiShare(targets: (_) async => installed, send: (pkg, txt) async {
      sent.add((pkg, txt));
      return true;
    });
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) => TextButton(onPressed: () => showAiShareSheet(c, share, text), child: const Text('열기'))),
      ),
    ));
    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    return sent;
  }

  List<String> tiles(WidgetTester t) => [
        for (final w in t.widgetList<ListTile>(find.byType(ListTile))) (w.title! as Text).data!,
      ];

  testWidgets('목록 = 복사 + 채널이 돌려준 깔린 앱만, 고정 목록 순서, 카카오톡 맨 끝 / 고르면 그 앱으로 그 글', (t) async {
    final sent = await openSheet(t, ['com.kakao.talk', 'com.example.unknown', 'com.anthropic.claude', 'com.openai.chatgpt']);
    expect(tiles(t), ['복사', 'ChatGPT', 'Claude', '카카오톡']);
    await t.tap(find.text('Claude'));
    await t.pumpAndSettle();
    expect(sent, [('com.anthropic.claude', '공유 글')]);
  });

  testWidgets('깔린 앱이 0개면 복사만', (t) async {
    await openSheet(t, const []);
    expect(tiles(t), ['복사']);
  });

  test('고정 목록 패키지 이름이 겹치지 않고 패키지 이름 모양이다, 카카오톡이 맨 끝', () {
    final pkgs = [for (final a in shareApps) a.$2];
    expect(pkgs.toSet(), hasLength(pkgs.length));
    expect({for (final a in shareApps) a.$1}, hasLength(pkgs.length));
    final shape = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$');
    for (final p in pkgs) {
      expect(shape.hasMatch(p), isTrue, reason: p);
    }
    expect(shareApps.last, ('카카오톡', 'com.kakao.talk'));
    expect(pkgs.length, 9);
  });

  testWidgets("'복사' → 클립보드 글 = 공유 글([기록 요약]…[AI 코멘트]…) — 하루 카드의 [공유 ↗]에서", (t) async {
    final copied = captureClipboard();
    final s = (await t.runAsync(() async {
      final s = PlanStore(Directory('${tmp.path}/plans'), now: () => DateTime(2026, 11, 13));
      await s.saveItems([(null, '운동', PlanKind.doIt)], DateTime(2026, 11, 13));
      return s;
    }))!;
    final kit = makeKit(tmp, FakeServer(), share: AiShare(targets: (_) async => const [], send: (_, _) async => false));
    kit.comments.save(DateTime(2026, 11, 13), '잘했어요', DateTime(2026, 11, 13, 21));
    t.view.physicalSize = const Size(800, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: PlanScreen(store: s, ai: kit, now: () => DateTime(2026, 11, 13, 21, 4), takeFocusToday: () async => false)));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('ai-day-share')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('share-copy')));
    await t.pumpAndSettle();
    expect(copied, hasLength(1));
    expect(copied.single, startsWith('[기록 요약]\n날짜: 2026-11-13 (금)\n'));
    expect(copied.single, contains('- 운동: 안 한 것'));
    expect(copied.single, endsWith('\n\n[AI 코멘트]\n잘했어요'));
    expect(find.text('복사했습니다'), findsOneWidget);
  });

  test('채널 메서드 이름 shareTargets·shareText가 Dart와 MainActivity.kt에 같게 있다', () {
    final dart = File('lib/platform.dart').readAsStringSync();
    final kt = File(_kt).readAsStringSync();
    final called = {for (final m in RegExp(r"invoke(?:List)?Method<\w+>\('(share\w+)'").allMatches(dart)) m.group(1)!};
    final handled = {for (final m in RegExp(r'"(share\w+)" ->').allMatches(kt)) m.group(1)!};
    expect(called, {'shareTargets', 'shareText'});
    expect(handled, called);
    // shareText 인자 이름도 같게(Dart 맵 키 = Kotlin call.argument 이름)
    final dartArgs = {for (final m in RegExp(r"'shareText', \{([^}]*)\}").firstMatch(dart)!.group(1)!.split(',')) m.split(':').first.trim().replaceAll("'", '')};
    final ktArgs = {for (final m in RegExp(r'call\.argument<String>\("(\w+)"\)').allMatches(kt)) m.group(1)!};
    expect(dartArgs, {'package', 'text'});
    expect(ktArgs, dartArgs);
  });
}
