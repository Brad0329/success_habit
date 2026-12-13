// F-116 수면 저장·목표·헬스 커넥트 읽기 — 실제 plans/sleep.json·settings/sleep_goal.txt를 읽어 본다. 채널은 가짜(sleep_fakes).
// 화면은 plan_screen_test(달력 칸·하루 카드)·sleep_screen_test(설정 묶음).
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/log.dart';
import 'package:chaerok/sleep.dart';
import 'package:chaerok/sleep_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sleep_fakes.dart';

void main() {
  late Directory tmp;
  late FakeSleepDevice device;
  final now = DateTime(2026, 12, 12, 9);
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_sleep_store');
    initLog(tmp);
    device = FakeSleepDevice();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  SleepStore open() => sleepStoreAt(tmp.path, device, now: () => now);
  String log() => File('${tmp.path}/chaerok.log').existsSync() ? File('${tmp.path}/chaerok.log').readAsStringSync() : '';
  int logLines() => '\n'.allMatches(log()).length;

  // 12-12 깬 밤 432분, 12-10 깬 밤 340분.
  final night12 = session(kst(12, 11, 23, 30), kst(12, 12, 6, 42));
  final night10 = session(kst(12, 9, 23), kst(12, 10, 4, 40));

  group('plans/sleep.json', () {
    test('파일이 없으면 0건 / 읽어 저장 → 새로 읽으면 쓴 값 그대로 / plans.json·reviews.json 쓰기 0', () async {
      final s = open();
      expect(s.dayCount, 0);
      expect(s.broken, isFalse);
      device.sessions = [night12, night10];
      await s.refresh();
      expect(readSleepFile(tmp.path), {'2026-12-10': 340, '2026-12-12': 432});
      final again = open();
      expect(again.broken, isFalse);
      expect(again.minutesOn(DateTime(2026, 12, 12)), 432);
      expect(again.minutesOn(DateTime(2026, 12, 10)), 340);
      expect(again.minutesOn(DateTime(2026, 12, 11)), isNull);
      expect(File('${tmp.path}/plans/plans.json').existsSync(), isFalse);
      expect(File('${tmp.path}/plans/reviews.json').existsSync(), isFalse);
      expect(log(), isNot(contains('432')), reason: '로그에 수면 값을 쓰지 않는다');
    });

    test('1440분이 든 파일은 읽힌다(값 상한 경계)', () {
      writeSleepFile(tmp.path, {'2026-12-01': 1440, '2026-12-02': 0});
      final s = open();
      expect(s.broken, isFalse);
      expect(s.minutesOn(DateTime(2026, 12, 1)), 1440);
    });

    test('(변이) 깨진 sleep.json(맵 아님·날짜 형식 틀림·없는 날짜·값 1441·음수·소수·글) → 로그 1줄, 읽은 기록으로 덮어쓰지 않음, 수면 값 없음', () async {
      final bad = <Object?>[
        '[]',
        '{"2026-12-1": 400}',
        '{"20261201": 400}',
        '{"2026-02-30": 400}',
        {'2026-12-01': 1441},
        {'2026-12-01': -1},
        {'2026-12-01': 400.5},
        {'2026-12-01': '400'},
        'not json',
      ];
      device.sessions = [night12];
      for (final content in bad) {
        writeSleepFile(tmp.path, content);
        final before = sleepFile(tmp.path).readAsBytesSync();
        final lines = logLines();
        final s = open();
        expect(s.broken, isTrue, reason: '$content');
        expect('\n'.allMatches(log()).length - lines, 1, reason: '$content — 로그 1줄');
        expect(log().split('\n').reversed.skip(1).first, contains('수면 파일을 읽지 못함'));
        await s.refresh();
        expect(sleepFile(tmp.path).readAsBytesSync(), before, reason: '$content — 파일 바이트 그대로');
        expect(s.minutesOn(DateTime(2026, 12, 12)), isNull, reason: '$content');
        expect(s.minutesOn(DateTime(2026, 12, 1)), isNull, reason: '$content');
      }
    });
  });

  group('(변이) 읽어 합치기', () {
    test('읽은 범위 안의 날짜는 새 값, 범위 밖·세션 없는 날은 그대로 / 값이 모두 같으면 쓰기 0', () async {
      writeSleepFile(tmp.path, {'2026-10-01': 400, '2026-12-10': 300, '2026-12-11': 380});
      final s = open();
      device.sessions = [night12, night10];
      await s.refresh();
      expect(readSleepFile(tmp.path), {
        '2026-10-01': 400, // 35일 밖
        '2026-12-10': 340, // 새 값
        '2026-12-11': 380, // 세션 없는 날
        '2026-12-12': 432, // 새 날
      });
      // 같은 값을 띄어 쓴 파일로 바꿔 두면, 다시 써질 때만 붙여 쓴 모양으로 바뀐다.
      const spaced = '{ "2026-10-01": 400, "2026-12-10": 340, "2026-12-11": 380, "2026-12-12": 432 }';
      sleepFile(tmp.path).writeAsStringSync(spaced);
      final again = open();
      await again.refresh();
      expect(sleepFile(tmp.path).readAsStringSync(), spaced, reason: '값이 같으면 쓰지 않는다');
      expect(log(), contains('바뀐 날 0'));
    });
  });

  group('앱 시작 때 읽기', () {
    test('연결됨이면 readSleep을 (오늘 끝 − 35일 ~ 지금)으로 한 번 부르고 결과를 저장', () async {
      final s = open();
      device.sessions = [night12];
      await s.refresh();
      expect(device.reads, [(DateTime(2026, 11, 8).millisecondsSinceEpoch, now.millisecondsSinceEpoch)]);
      expect(s.link, SleepLink.connected);
      expect(readSleepFile(tmp.path), {'2026-12-12': 432});
    });

    test('연결 안 됨(권한 없음)·쓸 수 없음(sdk 1·2)·상태 오류면 readSleep을 부르지 않음 — 상태 글이 맞다', () async {
      device.granted = false;
      final s = open();
      await s.refresh();
      expect(s.link, SleepLink.disconnected);
      expect(s.link.label, '연결 안 됨');
      for (final sdk in [1, 2]) {
        device.sdk = sdk;
        await s.refresh();
        expect(s.link, SleepLink.unavailable, reason: 'sdk $sdk');
        expect(s.link.label, '쓸 수 없음');
      }
      device.statusFails = true;
      await s.refresh();
      expect(s.link, SleepLink.unavailable);
      expect(device.reads, isEmpty);
      expect(sleepFile(tmp.path).existsSync(), isFalse);
      device
        ..statusFails = false
        ..sdk = 3
        ..granted = true;
      await s.refresh();
      expect(s.link.label, '연결됨');
    });

    test('readSleep 오류면 로그 1줄, 저장값 그대로', () async {
      writeSleepFile(tmp.path, {'2026-12-10': 300});
      final before = sleepFile(tmp.path).readAsBytesSync();
      final s = open();
      device.readFails = true;
      final lines = logLines();
      await s.refresh();
      expect(device.reads, hasLength(1));
      final added = log().split('\n').skip(lines).where((l) => l.isNotEmpty).toList();
      expect(added.where((l) => l.contains('ERROR')).toList(), hasLength(1));
      expect(added.where((l) => l.contains('수면 읽기 실패')).toList(), hasLength(1));
      expect(sleepFile(tmp.path).readAsBytesSync(), before);
      expect(s.minutesOn(DateTime(2026, 12, 10)), 300);
    });
  });

  group('권한 요청', () {
    test('거부면 안내 문구 + 상태 연결 안 됨 + 로그(부여 0건) / 허용이면 null + 연결됨 + 읽기', () async {
      device.granted = false;
      final s = open();
      await s.refresh();
      device.answer = false;
      expect(await s.requestPermission(), sleepDeniedText);
      expect(s.link, SleepLink.disconnected);
      expect(log(), contains('부여 0건'));
      expect(device.reads, isEmpty);

      device.answer = true;
      device.granted = true;
      device.sessions = [night12];
      expect(await s.requestPermission(), isNull);
      expect(s.link, SleepLink.connected);
      expect(device.reads, hasLength(1));
      expect(s.minutesOn(DateTime(2026, 12, 12)), 432);
    });

    test('권한 묻기 채널 오류도 거부와 같다', () async {
      final s = open();
      device.requestFails = true;
      expect(await s.requestPermission(), sleepDeniedText);
      expect(s.link, SleepLink.disconnected);
    });
  });

  group('수면 목표 settings/sleep_goal.txt', () {
    test('파일 없음 = 420분 / 고른 값 저장 뒤 새로 읽으면 그대로 / 경계 240·600 저장, 210·630·425 거부(파일 그대로)', () {
      final s = open();
      expect(s.goal, defaultSleepGoal);
      expect(s.goal, 420);
      expect(s.setGoal(450), isNull);
      expect(goalFile(tmp.path).readAsStringSync().trim(), '450');
      expect(open().goal, 450);
      expect(s.setGoal(600), isNull);
      expect(open().goal, 600);
      expect(s.setGoal(240), isNull);
      expect(open().goal, 240);
      final before = goalFile(tmp.path).readAsBytesSync();
      expect(s.setGoal(630), isNotNull);
      expect(s.setGoal(210), isNotNull);
      expect(s.setGoal(425), isNotNull);
      expect(goalFile(tmp.path).readAsBytesSync(), before);
      expect(s.goal, 240);
      expect(Directory('${tmp.path}/plans').existsSync(), isFalse, reason: '목표 저장은 plans/를 건드리지 않는다');
    });

    test('600·240이 든 파일은 읽힌다', () {
      writeGoalFile(tmp.path, '600\n');
      expect(open().goal, 600);
      writeGoalFile(tmp.path, '240');
      expect(open().goal, 240);
    });

    test('범위 밖(630·210)·30분 단위 아님(425)·숫자 아님 → 기본 420분 + 로그 1줄, 쓰기 거부(파일 그대로)', () {
      for (final content in ['630', '210', '425', 'abc', '']) {
        writeGoalFile(tmp.path, content);
        final before = goalFile(tmp.path).readAsBytesSync();
        final lines = logLines();
        final s = open();
        expect(s.goal, 420, reason: content);
        expect(s.goalBroken, isTrue, reason: content);
        expect(logLines() - lines, 1, reason: '"$content" — 로그 1줄');
        expect(s.setGoal(450), sleepGoalBrokenText);
        expect(goalFile(tmp.path).readAsBytesSync(), before, reason: content);
      }
    });
  });
}

/// 테스트 안에서만 쓰는 읽기 — 파일 그대로 맵으로.
Map<String, Object?> readSleepFile(String root) =>
    (jsonDecode(sleepFile(root).readAsStringSync()) as Map).cast<String, Object?>();
