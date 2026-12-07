// F-114 '알림 세팅' 화면·설정 줄 — 눌렀을 때 실제 settings/alarms.json이 어떻게 되는가. 모양은 사용자 실테스트.
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/alarm_schedule.dart';
import 'package:chaerok/alarm_screen.dart';
import 'package:chaerok/alarm_settings.dart';
import 'package:chaerok/log.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'alarm_fakes.dart';

void main() {
  late Directory tmp;
  late FakeAlarmDevice device;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_alarm_screen');
    initLog(tmp);
    device = FakeAlarmDevice();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  const monWed = Alarm(days: [1, 3], start: 540, end: 600, every: 30);

  Future<AlarmStore> show(WidgetTester t, [AlarmStore? store]) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = store ?? alarmStoreAt(tmp.path, device);
    await t.pumpWidget(MaterialApp(home: AlarmScreen(store: s)));
    await t.pumpAndSettle();
    return s;
  }

  Future<void> tap(WidgetTester t, String key) async {
    await t.tap(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
  }

  testWidgets('설정 줄 — 꺼짐 / 켜면 "켜짐 · 켜진 묶음 수개"', (t) async {
    final s = alarmStoreAt(tmp.path, device);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [AlarmSettingsSection(store: s)]))));
    expect(t.widget<Text>(find.byKey(const ValueKey('alarm-tile-state'))).data, '꺼짐');
    await t.runAsync(() async {
      await s.add(monWed);
      await s.add(monWed);
      await s.setOn(1, false);
      await s.setEnabled(true);
    });
    await t.pump();
    expect(t.widget<Text>(find.byKey(const ValueKey('alarm-tile-state'))).data, '켜짐 · 1개');
  });

  testWidgets('설정 줄 — 오늘 켠 뒤 시계를 다음 날로 넘기면 다시 그릴 때 꺼짐', (t) async {
    var clock = DateTime(2026, 12, 7, 23, 50);
    final s = alarmStoreAt(tmp.path, device, now: () => clock);
    Widget tile() => MaterialApp(home: Scaffold(body: ListView(children: [AlarmSettingsSection(store: s)])));
    await t.runAsync(() async {
      await s.add(monWed);
      await s.setEnabled(true);
    });
    await t.pumpWidget(tile());
    expect(t.widget<Text>(find.byKey(const ValueKey('alarm-tile-state'))).data, '켜짐 · 1개');
    clock = DateTime(2026, 12, 8, 0, 0);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(tile());
    expect(t.widget<Text>(find.byKey(const ValueKey('alarm-tile-state'))).data, '꺼짐');
  });

  testWidgets("'오늘 알림' 스위치를 켜면 day=오늘 / 오늘이 고른 요일이 아니면 SnackBar, 묶음 0개면 안 띄움", (t) async {
    var clock = DateTime(2026, 12, 8, 9); // 화요일 — monWed에 없음
    final s = alarmStoreAt(tmp.path, device, now: () => clock);
    await show(t, s);
    expect(find.text('오늘 알림'), findsOneWidget);
    expect(find.text('자정에 저절로 꺼집니다'), findsOneWidget);
    await tap(t, 'alarm-enabled');
    expect(find.text(alarmNotTodayText), findsNothing, reason: '묶음 0개 — 이 화면에서 정하면 된다');
    await tap(t, 'alarm-enabled');
    await t.runAsync(() => s.add(monWed));
    await t.pump();
    await tap(t, 'alarm-enabled');
    expect(readJson(alarmsFile(tmp.path)), containsPair('day', '2026-12-08'));
    expect(find.text(alarmNotTodayText), findsOneWidget);

    ScaffoldMessenger.of(t.element(find.byType(ListView))).clearSnackBars();
    await t.pumpAndSettle();
    await tap(t, 'alarm-enabled'); // 끄기
    clock = DateTime(2026, 12, 9, 9); // 수요일
    await tap(t, 'alarm-enabled');
    expect(readJson(alarmsFile(tmp.path)), containsPair('day', '2026-12-09'));
    expect(find.text(alarmNotTodayText), findsNothing);
  });

  testWidgets('묶음 0개면 안내 / [+ 알림 추가] → 새 묶음 기본값(월~금 09:00~18:00 30분)으로 저장 → 줄 글', (t) async {
    await show(t);
    expect(find.textContaining('알림 묶음이 없습니다'), findsOneWidget);
    await tap(t, 'alarm-add');
    await tap(t, 'alarm-save');
    expect(readJson(alarmsFile(tmp.path))['alarms'], [
      {'on': true, 'days': [1, 2, 3, 4, 5], 'start': '09:00', 'end': '18:00', 'every': 30},
    ]);
    expect(find.text('월 화 수 목 금'), findsOneWidget);
    expect(find.text('09:00 ~ 18:00 · 30분마다'), findsOneWidget);
  });

  testWidgets('(변이) 편집 창에서 요일을 다 빼고 저장 → 창에 한 줄, 파일 없음 / 하나 고르면 저장', (t) async {
    await show(t);
    await tap(t, 'alarm-add');
    for (var d = 1; d <= 5; d++) {
      await tap(t, 'alarm-day-$d');
    }
    await tap(t, 'alarm-save');
    expect(t.widget<Text>(find.byKey(const ValueKey('alarm-edit-error'))).data, alarmNoDaysText);
    expect(alarmsFile(tmp.path).existsSync(), isFalse);
    await tap(t, 'alarm-day-7');
    await tap(t, 'alarm-save');
    expect((readJson(alarmsFile(tmp.path))['alarms']! as List).single, containsPair('days', [7]));
  });

  testWidgets('줄 스위치 끄기 → on:false / 줄 → [삭제] → 묶음 0개(확인 창 없음)', (t) async {
    final s = alarmStoreAt(tmp.path, device);
    await s.add(monWed);
    await show(t, s);
    await tap(t, 'alarm-on-0');
    expect((readJson(alarmsFile(tmp.path))['alarms']! as List).single, containsPair('on', false));
    await tap(t, 'alarm-0');
    await tap(t, 'alarm-delete');
    expect(readJson(alarmsFile(tmp.path))['alarms'], isEmpty);
    expect(find.textContaining('알림 묶음이 없습니다'), findsOneWidget);
  });

  testWidgets('묶음 10개면 [+ 알림 추가]가 꺼지고 "최대 10개"', (t) async {
    final s = alarmStoreAt(tmp.path, device);
    for (var i = 0; i < 9; i++) {
      await s.add(monWed);
    }
    await show(t, s);
    expect(t.widget<TextButton>(find.byKey(const ValueKey('alarm-add'))).onPressed, isNotNull);
    expect(find.byKey(const ValueKey('alarm-full')), findsNothing);
    await tap(t, 'alarm-add');
    await tap(t, 'alarm-save');
    expect(readJson(alarmsFile(tmp.path))['alarms'], hasLength(10));
    expect(t.widget<TextButton>(find.byKey(const ValueKey('alarm-add'))).onPressed, isNull);
    expect(t.widget<Text>(find.byKey(const ValueKey('alarm-full'))).data, '최대 10개');
  });

  testWidgets('(변이) 깨진 파일 → 화면 오류 한 줄, 전체 스위치를 눌러도 파일 바이트·weekly.json 그대로', (t) async {
    alarmsFile(tmp.path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{"enabled": [');
    weeklyFile(tmp.path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'1': [540]}));
    final before = alarmsFile(tmp.path).readAsBytesSync();
    await show(t);
    expect(t.widget<Text>(find.byKey(const ValueKey('alarm-broken'))).data, '알림 설정을 읽지 못했습니다');
    await tap(t, 'alarm-enabled');
    expect(t.widget<Text>(find.byKey(const ValueKey('alarm-note'))).data, alarmBrokenText);
    expect(alarmsFile(tmp.path).readAsBytesSync(), before);
    expect(weeklyFile(tmp.path).readAsStringSync(), '{"1":[540]}');
    expect(device.schedules, 0);
  });

  testWidgets('전체 스위치를 켜면 권한을 묻고, 거부면 "알림 권한이 꺼져 있어…" 줄 + [설정 열기]', (t) async {
    device.granted = false;
    await show(t);
    expect(find.byKey(const ValueKey('alarm-permission-off')), findsNothing, reason: '꺼져 있으면 안내 없음');
    await tap(t, 'alarm-enabled');
    expect(device.asks, 1);
    expect(readJson(alarmsFile(tmp.path))['enabled'], isTrue);
    expect(find.text('알림 권한이 꺼져 있어 울리지 않습니다'), findsOneWidget);
    await t.tap(find.text('설정 열기'));
    await t.pumpAndSettle();
    expect(device.opens, 1);
  });
}
