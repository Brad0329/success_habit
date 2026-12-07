// F-114 알림 계약 — 같은 이름이 Dart(쓰는 쪽·부르는 쪽)와 Kotlin(AlarmReceiver 읽는 쪽·MainActivity 받는 쪽)에 따로 있다
// (CLAUDE.md '같은 규칙이 두 곳 이상'). weekly.json 위치·요일 키 번호·채널 메서드 이름이 어긋나면 알람이 조용히 안 걸린다.
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/alarm_schedule.dart';
import 'package:chaerok/app_paths.dart';
import 'package:flutter_test/flutter_test.dart';

const _kt = 'android/app/src/main/kotlin/com/brad0329/chaerok/phone';

void main() {
  final receiver = File('$_kt/AlarmReceiver.kt').readAsStringSync();
  final activity = File('$_kt/MainActivity.kt').readAsStringSync();

  test('수신기가 읽는 파일 위치 = 앱이 쓰는 위치', () {
    final dart = const AppPaths('/f').alarmWeekly.path.substring('/f/'.length);
    final kt = [for (final m in RegExp(r'File\(context\.filesDir, "([^"]+)"\)').allMatches(receiver)) m.group(1)!];
    expect(kt, [dart]);
  });

  test('요일 키 — Kotlin Calendar 요일 → 키가 Dart DateTime.weekday 번호(월=1~일=7)와 같고, Dart는 그 7개 키만 쓴다', () {
    const calendar = {
      'MONDAY': DateTime.monday, 'TUESDAY': DateTime.tuesday, 'WEDNESDAY': DateTime.wednesday,
      'THURSDAY': DateTime.thursday, 'FRIDAY': DateTime.friday, 'SATURDAY': DateTime.saturday, 'SUNDAY': DateTime.sunday,
    };
    final kt = {for (final m in RegExp(r'Calendar\.(\w+) to "(\d)"').allMatches(receiver)) m.group(1)!: m.group(2)!};
    expect(kt, {for (final e in calendar.entries) e.key: '${e.value}'});
    final written = jsonDecode(jsonEncode(weeklyTimes(enabled: true, alarms: const [
      Alarm(days: [1, 7], start: 540, end: 600, every: 30),
    ]))) as Map<String, Object?>;
    expect(written.keys.toSet(), kt.values.toSet());
    // Kotlin은 키마다 optJSONArray → optInt로 읽는다 — 값은 정수 목록이어야 한다.
    expect(receiver, contains('optJSONArray(DAY_KEYS'));
    expect(receiver, contains('optInt('));
    for (final v in written.values) {
      expect(v, isA<List<Object?>>());
      expect((v! as List).every((x) => x is int), isTrue);
    }
  });

  test('채널 — Dart가 부르는 알림 메서드 = MainActivity가 받는 것, scheduleAlarm은 수신기의 다시 걸기로 간다', () {
    final dart = File('lib/platform.dart').readAsStringSync();
    const names = {'scheduleAlarm', 'requestNotificationPermission', 'notificationsEnabled', 'openNotificationSettings'};
    final called = {for (final m in RegExp(r"invokeMethod<\w+>\('(\w+)'\)").allMatches(dart)) m.group(1)!};
    final handled = {for (final m in RegExp(r'"(\w+)" ->').allMatches(activity)) m.group(1)!};
    expect(called.intersection(names), names);
    expect(handled.intersection(names), names);
    expect(RegExp(r'"scheduleAlarm" -> \{\s*AlarmReceiver\.schedule\(this\)').hasMatch(activity), isTrue);
  });

  test('수신기가 매니페스트에 있고 다시 걸기 방송 넷을 받는다(exported=false)', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final block = RegExp(r'<receiver\s+android:name="\.AlarmReceiver"[\s\S]*?</receiver>').firstMatch(manifest)?.group(0);
    expect(block, isNotNull);
    expect(block, contains('android:exported="false"'));
    for (final a in ['BOOT_COMPLETED', 'MY_PACKAGE_REPLACED', 'TIME_SET', 'TIMEZONE_CHANGED']) {
      expect(block, contains('android.intent.action.$a'));
    }
    for (final kt in ['ACTION_BOOT_COMPLETED', 'ACTION_MY_PACKAGE_REPLACED', 'ACTION_TIME_CHANGED', 'ACTION_TIMEZONE_CHANGED']) {
      expect(receiver, contains('Intent.$kt'), reason: '수신기가 받는 신호');
    }
  });
}
