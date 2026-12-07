// F-114 알림 세팅 저장 — 실제 settings/alarms.json·alarm/weekly.json을 읽어 본다. 화면 동작은 alarm_screen_test.
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/alarm_schedule.dart';
import 'package:chaerok/alarm_settings.dart';
import 'package:chaerok/log.dart';
import 'package:flutter_test/flutter_test.dart';

import 'alarm_fakes.dart';

void main() {
  late Directory tmp;
  late FakeAlarmDevice device;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_alarm_settings');
    initLog(tmp);
    device = FakeAlarmDevice();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  AlarmStore open() => alarmStoreAt(tmp.path, device);
  String log() => File('${tmp.path}/chaerok.log').existsSync() ? File('${tmp.path}/chaerok.log').readAsStringSync() : '';
  const weekdays = Alarm(days: [1, 2, 3, 4, 5], start: 540, end: 1080, every: 30);
  const monWed = Alarm(days: [1, 3], start: 540, end: 600, every: 30);

  test('파일이 없으면 묶음 0개·전체 꺼짐 / 추가·수정·스위치 끄기·삭제 → 새로 읽으면 그대로(끈 묶음은 on:false) / plans/ 쓰기 0', () async {
    final s = open();
    expect(s.alarms, isEmpty);
    expect(s.enabled, isFalse);
    expect(alarmsFile(tmp.path).existsSync(), isFalse);

    expect(await s.add(weekdays), isNull);
    expect(await s.add(monWed), isNull);
    expect(await s.replace(0, const Alarm(days: [6, 7], start: 600, end: 720, every: 60)), isNull);
    expect(await s.setOn(1, false), isNull);
    expect(readJson(alarmsFile(tmp.path)), {
      'enabled': false,
      'alarms': [
        {'on': true, 'days': [6, 7], 'start': '10:00', 'end': '12:00', 'every': 60},
        {'on': false, 'days': [1, 3], 'start': '09:00', 'end': '10:00', 'every': 30},
      ],
    });
    final again = open();
    expect(again.broken, isFalse);
    expect([for (final a in again.alarms) [a.on, a.days, a.start, a.end, a.every]], [
      [true, [6, 7], 600, 720, 60],
      [false, [1, 3], 540, 600, 30],
    ]);

    expect(await again.remove(0), isNull);
    expect(readJson(alarmsFile(tmp.path))['alarms'], [
      {'on': false, 'days': [1, 3], 'start': '09:00', 'end': '10:00', 'every': 30},
    ]);
    expect(open().alarms, hasLength(1));
    expect(Directory('${tmp.path}/plans').existsSync(), isFalse, reason: '알림 저장은 plans/를 건드리지 않는다');
  });

  test('enabled 키가 없으면 꺼짐 → weekly 빈 목록 / 켜면 켜진 묶음 시각, 끄면 다시 빈 목록(묶음은 파일에 그대로)', () async {
    alarmsFile(tmp.path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({
        'alarms': [
          {'on': true, 'days': [1, 3], 'start': '09:00', 'end': '10:00', 'every': 30},
          {'on': false, 'days': [2], 'start': '09:00', 'end': '10:00', 'every': 30},
        ],
      }));
    final s = open();
    expect(s.broken, isFalse);
    expect(s.enabled, isFalse);
    await s.sync();
    expect(readJson(weeklyFile(tmp.path)).values.every((v) => (v! as List).isEmpty), isTrue);

    expect(await s.setEnabled(true), isNull);
    final on = readJson(weeklyFile(tmp.path));
    expect(on['1'], [540, 570, 600]);
    expect(on['3'], [540, 570, 600]);
    expect(on['2'], isEmpty, reason: '꺼진 묶음');
    expect(readJson(alarmsFile(tmp.path))['enabled'], isTrue);

    expect(await s.setEnabled(false), isNull);
    expect(readJson(weeklyFile(tmp.path)).values.every((v) => (v! as List).isEmpty), isTrue);
    expect(readJson(alarmsFile(tmp.path))['alarms'], hasLength(2));
  });

  group('(변이) 하루 켜기 — 켜짐 = enabled 참 + day가 오늘', () {
    var clock = DateTime(2026, 12, 7, 8, 30); // 월요일
    AlarmStore openAt() => alarmStoreAt(tmp.path, device, now: () => clock);
    void writeAlarms(Map<String, Object?> j) => alarmsFile(tmp.path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({
        ...j,
        'alarms': [
          {'on': true, 'days': [1, 3], 'start': '09:00', 'end': '10:00', 'every': 30},
        ],
      }));
    bool allEmpty(Map<String, Object?> w) =>
        w.keys.toSet().containsAll(['1', '2', '3', '4', '5', '6', '7']) &&
        w.entries.where((e) => e.key != 'day').every((e) => (e.value! as List).isEmpty);
    setUp(() => clock = DateTime(2026, 12, 7, 8, 30));

    test('enabled:true + day=오늘 → 켜짐, weekly.json에 시각과 day=오늘 / 켜기는 enabled:true·day:오늘을 쓴다', () async {
      writeAlarms({'enabled': true, 'day': '2026-12-07'});
      final s = openAt();
      expect(s.broken, isFalse);
      expect(s.enabled, isTrue);
      await s.sync();
      final w = readJson(weeklyFile(tmp.path));
      expect(w['day'], '2026-12-07');
      expect(w['1'], [540, 570, 600]);
      expect(w['3'], [540, 570, 600]);

      clock = DateTime(2026, 12, 9, 23, 59);
      expect(s.enabled, isFalse, reason: '앱을 연 채 날이 바뀌면 꺼짐으로 보인다');
      expect(await s.setEnabled(true), isNull);
      expect(readJson(alarmsFile(tmp.path)), containsPair('day', '2026-12-09'));
      expect(readJson(alarmsFile(tmp.path)), containsPair('enabled', true));
      expect(readJson(weeklyFile(tmp.path))['day'], '2026-12-09');
    });

    for (final (why, j) in [
      ('day가 어제', <String, Object?>{'enabled': true, 'day': '2026-12-06'}),
      ('day 없음', <String, Object?>{'enabled': true}),
    ]) {
      test('$why → 꺼짐, 앱 시작 sync에서 weekly.json 모든 요일 빈 목록·day 없음', () async {
        writeAlarms(j);
        weeklyFile(tmp.path)
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(jsonEncode({'1': [540], 'day': '2026-12-06'}));
        final s = openAt();
        expect(s.broken, isFalse);
        expect(s.enabled, isFalse);
        await s.sync();
        final w = readJson(weeklyFile(tmp.path));
        expect(allEmpty(w), isTrue);
        expect(w.containsKey('day'), isFalse);
        expect(device.schedules, 1);
      });
    }

    for (final bad in ['2026-12-7', '2026/12/07', '2026-02-30', '', 20261207, true]) {
      test('형식이 틀린 day(${jsonEncode(bad)}) → 깨진 파일(저장 거부, 파일 그대로)', () async {
        writeAlarms({'enabled': true, 'day': bad});
        final before = alarmsFile(tmp.path).readAsBytesSync();
        final s = openAt();
        expect(s.broken, isTrue);
        expect(s.enabled, isFalse);
        expect(await s.setEnabled(true), alarmBrokenText);
        expect(alarmsFile(tmp.path).readAsBytesSync(), before);
      });
    }

    test('끄기 → enabled:false(day는 그대로), weekly.json 빈 목록·day 없음 / 묶음을 고쳐도 enabled·day 그대로', () async {
      final s = openAt();
      await s.add(monWed);
      expect(await s.setEnabled(true), isNull);
      expect(await s.setOn(0, true), isNull);
      expect(readJson(alarmsFile(tmp.path)), containsPair('day', '2026-12-07'));
      expect(readJson(alarmsFile(tmp.path)), containsPair('enabled', true));
      expect(await s.setEnabled(false), isNull);
      expect(readJson(alarmsFile(tmp.path)), containsPair('enabled', false));
      expect(readJson(alarmsFile(tmp.path)), containsPair('day', '2026-12-07'));
      final w = readJson(weeklyFile(tmp.path));
      expect(allEmpty(w), isTrue);
      expect(w.containsKey('day'), isFalse);
    });
  });

  group('(변이) 규칙에 어긋난 묶음', () {
    test('요일 0개·시작 ≥ 끝·간격이 목록 밖 → 저장 거부(이유 한 줄), 파일 바이트 그대로', () async {
      final s = open();
      await s.add(weekdays);
      final before = alarmsFile(tmp.path).readAsBytesSync();
      final schedules = device.schedules;
      expect(await s.add(const Alarm(days: [], start: 540, end: 600, every: 30)), alarmNoDaysText);
      expect(await s.add(const Alarm(days: [1], start: 600, end: 600, every: 30)), alarmOrderText);
      expect(await s.replace(0, const Alarm(days: [1], start: 660, end: 600, every: 30)), alarmOrderText);
      expect(await s.add(const Alarm(days: [1], start: 540, end: 600, every: 25)), alarmIntervalText);
      expect(alarmsFile(tmp.path).readAsBytesSync(), before);
      expect(s.alarms, hasLength(1));
      expect(device.schedules, schedules, reason: '거부면 다시 걸지도 않는다');
    });

    for (final (why, alarm) in [
      ('요일 0개', {'on': true, 'days': <int>[], 'start': '09:00', 'end': '10:00', 'every': 30}),
      ('시작 ≥ 끝', {'on': true, 'days': [1], 'start': '10:00', 'end': '10:00', 'every': 30}),
      ('간격 목록 밖', {'on': true, 'days': [1], 'start': '09:00', 'end': '10:00', 'every': 7}),
    ]) {
      test('그런 값($why)이 든 파일은 깨진 파일로 읽는다', () {
        alarmsFile(tmp.path)
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(jsonEncode({'enabled': true, 'alarms': [alarm]}));
        final s = open();
        expect(s.broken, isTrue);
        expect(s.alarms, isEmpty);
        expect(s.enabled, isFalse);
      });
    }
  });

  group('(변이) 깨진 alarms.json', () {
    for (final (why, text) in [
      ('JSON 아님', '{"enabled": tru'),
      ('enabled 타입 틀림', '{"enabled": "yes", "alarms": []}'),
      ('every 타입 틀림', '{"enabled": true, "alarms": [{"on": true, "days": [1], "start": "09:00", "end": "10:00", "every": "30"}]}'),
    ]) {
      test('$why → 로그 1줄, 저장해도 파일 바이트 그대로, weekly.json 그대로, 다시 걸기 0', () async {
        alarmsFile(tmp.path)
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(text);
        weeklyFile(tmp.path)
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('{"1":[540]}');
        final before = alarmsFile(tmp.path).readAsBytesSync();
        final s = open();
        expect(s.broken, isTrue);
        expect(RegExp('알림 설정 파일을 읽지 못함').allMatches(log()).length, 1);
        expect(await s.setEnabled(true), alarmBrokenText);
        expect(await s.add(weekdays), alarmBrokenText);
        await s.sync(); // 앱 시작 때
        expect(alarmsFile(tmp.path).readAsBytesSync(), before);
        expect(weeklyFile(tmp.path).readAsStringSync(), '{"1":[540]}');
        expect(device.schedules, 0);
      });
    }
  });

  test('저장·스위치·삭제·앱 시작 때마다 weekly.json을 다시 쓰고 scheduleAlarm을 한 번 / 켜진 묶음 0개면 빈 목록을 쓰고 부른다', () async {
    final s = open();
    await s.sync(); // 앱 시작 — 파일 없음
    expect(device.schedules, 1);
    expect(readJson(weeklyFile(tmp.path)).values.every((v) => (v! as List).isEmpty), isTrue);
    await s.setEnabled(true);
    expect(device.schedules, 2);
    await s.add(monWed);
    expect(device.schedules, 3);
    expect(readJson(weeklyFile(tmp.path))['1'], [540, 570, 600]);
    await s.setOn(0, false);
    expect(device.schedules, 4);
    expect((readJson(weeklyFile(tmp.path))..remove('day')).values.every((v) => (v! as List).isEmpty), isTrue,
        reason: '켜진 묶음 0개(오늘 켜짐이라 day는 붙는다)');
    weeklyFile(tmp.path).deleteSync();
    await s.remove(0);
    expect(device.schedules, 5);
    expect(weeklyFile(tmp.path).existsSync(), isTrue, reason: '삭제 뒤에도 다시 쓴다');
  });

  test('상한 — 10개째는 저장, 11번째는 거부(파일 그대로) / 11개 든 파일은 깨진 파일', () async {
    final s = open();
    for (var i = 0; i < maxAlarms; i++) {
      expect(await s.add(monWed), isNull);
    }
    expect(readJson(alarmsFile(tmp.path))['alarms'], hasLength(10));
    final before = alarmsFile(tmp.path).readAsBytesSync();
    expect(await s.add(monWed), '최대 10개');
    expect(alarmsFile(tmp.path).readAsBytesSync(), before);

    final eleven = {
      'enabled': true,
      'alarms': [
        for (var i = 0; i < 11; i++) {'on': true, 'days': [1], 'start': '09:00', 'end': '10:00', 'every': 30},
      ],
    };
    alarmsFile(tmp.path).writeAsStringSync(jsonEncode(eleven));
    expect(open().broken, isTrue);
  });
}
