// F-115 '타이머 만들기' 화면·설정 줄 — 눌렀을 때 실제 settings/timers.json이 어떻게 되는가. 모양은 사용자 실테스트.
import 'dart:io';

import 'package:chaerok/log.dart';
import 'package:chaerok/timer_screen.dart';
import 'package:chaerok/timer_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'timer_fakes.dart';

void main() {
  late Directory tmp;
  late FakeTimerDevice device;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_timer_screen');
    initLog(tmp);
    device = FakeTimerDevice();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<TimerStore> show(WidgetTester t, [TimerStore? store]) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = store ?? timerStoreAt(tmp.path, device);
    await t.pumpWidget(MaterialApp(home: TimerScreen(store: s)));
    await t.pumpAndSettle();
    return s;
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> pick(WidgetTester t, String key, String item) async {
    await tap(t, find.byKey(ValueKey(key)));
    await tap(t, find.text(item).last);
  }

  testWidgets("설정 '타이머 만들기' 줄 — 0개면 `없음` / 3개면 `3개`", (t) async {
    final s = timerStoreAt(tmp.path, device);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [TimerSettingsSection(store: s)]))));
    expect(find.text('타이머'), findsOneWidget);
    expect(find.text('타이머 만들기'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const ValueKey('timer-tile-state'))).data, '없음');
    await s.add(300);
    await s.add(600);
    await s.add(30);
    await t.pump();
    expect(t.widget<Text>(find.byKey(const ValueKey('timer-tile-state'))).data, '3개');
  });

  testWidgets('[+ 타이머 추가] → 새 타이머 5분 00초 → [확인]이면 파일 [300], 줄 `⏱ 5분 00초` / 줄을 눌러 3분 05초로 고치기·[삭제]', (t) async {
    await show(t);
    expect(find.textContaining('타이머가 없습니다'), findsOneWidget);
    await tap(t, find.byKey(const ValueKey('timer-add')));
    expect(find.text('5분'), findsOneWidget);
    expect(find.text('0초'), findsOneWidget);
    expect(find.byKey(const ValueKey('timer-delete')), findsNothing, reason: '새 타이머에는 [삭제]가 없다');
    await tap(t, find.byKey(const ValueKey('timer-save')));
    expect(readTimers(tmp.path), [300]);
    expect(find.text('⏱ 5분 00초'), findsOneWidget);

    await tap(t, find.byKey(const ValueKey('timer-0')));
    await pick(t, 'timer-min', '3분');
    await pick(t, 'timer-sec', '5초');
    await tap(t, find.byKey(const ValueKey('timer-save')));
    expect(readTimers(tmp.path), [185]);
    expect(find.text('⏱ 3분 05초'), findsOneWidget);

    await tap(t, find.byKey(const ValueKey('timer-0')));
    await tap(t, find.byKey(const ValueKey('timer-delete')));
    expect(readTimers(tmp.path), isEmpty);
  });

  testWidgets('(변이) 편집 창에서 0분 0초 → [확인]이면 창에 "1초 이상 정하세요", 창 그대로·파일 그대로', (t) async {
    final s = timerStoreAt(tmp.path, device);
    await s.add(300);
    final before = timersFile(tmp.path).readAsBytesSync();
    await show(t, s);
    await tap(t, find.byKey(const ValueKey('timer-0')));
    await pick(t, 'timer-min', '0분');
    await tap(t, find.byKey(const ValueKey('timer-save')));
    expect(find.text(timerZeroText), findsOneWidget);
    expect(find.byKey(const ValueKey('timer-save')), findsOneWidget, reason: '창이 닫히지 않는다');
    expect(timersFile(tmp.path).readAsBytesSync(), before);
  });

  testWidgets('(변이) 깨진 파일 → 화면 한 줄 "타이머 설정을 읽지 못했습니다", [+ 타이머 추가] 꺼짐, 설정 줄 `읽지 못함`, 파일 바이트 그대로', (t) async {
    writeTimers(tmp.path, '{"timers": [0]}');
    final before = timersFile(tmp.path).readAsBytesSync();
    final s = await show(t);
    expect(find.text(timerBrokenText), findsOneWidget);
    expect(t.widget<TextButton>(find.byKey(const ValueKey('timer-add'))).onPressed, isNull);
    expect(await s.add(300), timerBrokenText, reason: '저장을 눌러도 거부');
    await t.pumpAndSettle();
    expect(timersFile(tmp.path).readAsBytesSync(), before);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [TimerSettingsSection(store: s)]))));
    expect(t.widget<Text>(find.byKey(const ValueKey('timer-tile-state'))).data, '읽지 못함');
  });

  testWidgets('10개면 [+ 타이머 추가]가 흐려지고 "최대 10개" / 9개면 켜짐', (t) async {
    final s = timerStoreAt(tmp.path, device);
    for (var i = 1; i < maxTimers; i++) {
      await s.add(i * 60);
    }
    await show(t, s);
    expect(t.widget<TextButton>(find.byKey(const ValueKey('timer-add'))).onPressed, isNotNull);
    expect(find.text('최대 10개'), findsNothing);
    await s.add(600);
    await t.pumpAndSettle();
    expect(t.widget<TextButton>(find.byKey(const ValueKey('timer-add'))).onPressed, isNull);
    expect(find.text('최대 10개'), findsOneWidget);
  });

  testWidgets('전체 화면 알림이 꺼져 있으면 안내 한 줄 + [설정 열기] / 켜져 있으면 없음', (t) async {
    await show(t);
    expect(find.byKey(const ValueKey('timer-fullscreen-off')), findsNothing);
    device.fullScreen = false;
    await t.pumpWidget(const SizedBox());
    await show(t);
    expect(find.text(timerFullScreenOffText), findsOneWidget);
    await tap(t, find.text('설정 열기'));
    expect(device.opens, 1);
  });
}
