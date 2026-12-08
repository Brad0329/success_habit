// F-115 타이머 저장·도는 상태 — 실제 settings/timers.json을 읽어 본다. 화면 동작은 timer_screen_test·plan_screen_test.
import 'dart:io';

import 'package:chaerok/log.dart';
import 'package:chaerok/timer_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'timer_fakes.dart';

void main() {
  late Directory tmp;
  late FakeTimerDevice device;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_timer_settings');
    initLog(tmp);
    device = FakeTimerDevice();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  TimerStore open({DateTime Function()? now}) => timerStoreAt(tmp.path, device, now: now);
  String log() => File('${tmp.path}/chaerok.log').existsSync() ? File('${tmp.path}/chaerok.log').readAsStringSync() : '';

  test('파일이 없으면 0개 / 추가·수정·삭제 → 새로 읽으면 그대로(만든 순서) / plans/ 쓰기 0', () async {
    final s = open();
    expect(s.timers, isEmpty);
    expect(s.broken, isFalse);
    expect(timersFile(tmp.path).existsSync(), isFalse);

    expect(await s.add(300), isNull);
    expect(await s.add(600), isNull);
    expect(await s.add(30), isNull);
    expect(await s.add(300), isNull, reason: '같은 시간을 둘 만들어도 된다');
    expect(readTimers(tmp.path), [300, 600, 30, 300]);
    expect(open().timers, [300, 600, 30, 300]);

    expect(await s.replace(1, 90), isNull);
    expect(await s.remove(0), isNull);
    expect(readTimers(tmp.path), [90, 30, 300]);
    final again = open();
    expect(again.broken, isFalse);
    expect(again.timers, [90, 30, 300]);
    expect(Directory('${tmp.path}/plans').existsSync(), isFalse, reason: '타이머 저장은 plans/를 건드리지 않는다');
  });

  test('0초는 저장 거부 "1초 이상 정하세요"·파일 그대로 / 6000초 저장 거부 / 5999초는 저장', () async {
    final s = open();
    await s.add(300);
    final before = timersFile(tmp.path).readAsBytesSync();
    expect(await s.add(0), timerZeroText);
    expect(await s.replace(0, 0), timerZeroText);
    expect(await s.add(6000), isNotNull);
    expect(timersFile(tmp.path).readAsBytesSync(), before);
    expect(s.timers, [300]);
    expect(await s.add(maxTimerSeconds), isNull);
    expect(readTimers(tmp.path), [300, 5999]);
  });

  test('(변이) 0초·6000초·정수 아님·11개·키 타입 틀림이 든 파일은 깨진 파일 — 5999초·10개는 읽힘', () {
    final bad = <Object?>[
      {'timers': [300, 0]},
      {'timers': [6000]},
      {'timers': [-5]},
      {'timers': [300.0]},
      {'timers': ['300']},
      {'timers': List.filled(11, 60)},
      {'timers': 300},
      [300],
      '{"timers": [300',
    ];
    for (final content in bad) {
      writeTimers(tmp.path, content);
      final s = open();
      expect(s.broken, isTrue, reason: '$content');
      expect(s.timers, isEmpty, reason: '$content');
    }
    writeTimers(tmp.path, {'timers': [maxTimerSeconds, 1]});
    expect(open().broken, isFalse);
    expect(open().timers, [5999, 1]);
    writeTimers(tmp.path, {'timers': List.filled(maxTimers, 60)});
    expect(open().broken, isFalse);
    expect(open().timers, hasLength(10));
  });

  test('(변이) 깨진 파일 → 로그 1줄, 저장(추가)을 해도 거부·파일 바이트 그대로', () async {
    writeTimers(tmp.path, '{"timers": [300, "x"]}');
    final before = timersFile(tmp.path).readAsBytesSync();
    final s = open();
    expect(s.broken, isTrue);
    expect('타이머 설정 파일을 읽지 못함'.allMatches(log()).length, 1);
    expect(await s.add(300), timerBrokenText);
    expect(timersFile(tmp.path).readAsBytesSync(), before);
  });

  test('10개면 11번째 거부 "최대 10개"·파일 그대로', () async {
    final s = open();
    for (var i = 1; i <= maxTimers; i++) {
      expect(await s.add(i * 60), isNull);
    }
    final before = timersFile(tmp.path).readAsBytesSync();
    expect(await s.add(60), '최대 10개');
    expect(timersFile(tmp.path).readAsBytesSync(), before);
  });

  test('도는 타이머의 버튼을 지우면 cancelTimer 한 번 / 뒤 버튼을 지우면 그대로 / 초를 고치면 취소, 같은 초면 그대로', () async {
    var clock = DateTime(2026, 12, 8, 9);
    final s = open(now: () => clock);
    await s.add(300);
    await s.add(600);
    await s.add(30);

    expect(await s.press(1), isNull);
    expect(device.starts, [(1, 600)]);
    expect(await s.remove(2), isNull);
    expect(device.cancels, 0, reason: '뒤 버튼은 번호가 안 바뀐다');
    expect(s.running?.index, 1);
    expect(await s.replace(1, 600), isNull);
    expect(device.cancels, 0, reason: '초가 같으면 그대로');
    expect(await s.remove(1), isNull);
    expect(device.cancels, 1);
    expect(s.running, isNull);

    await s.press(0);
    expect(await s.replace(0, 301), isNull);
    expect(device.cancels, 2);
    expect(s.running, isNull);
  });

  test('timerState가 지금 버튼과 맞지 않는 번호·초면 취소한다', () async {
    final s = open();
    await s.add(300);
    device.state = {'index': 0, 'seconds': 600, 'remainingMs': 5000};
    await s.refresh();
    expect(s.running, isNull);
    expect(device.cancels, 1);
    device.state = {'index': 0, 'seconds': 300, 'remainingMs': 5000};
    await s.refresh();
    expect(s.running?.index, 0);
  });
}
