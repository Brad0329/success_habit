// F-114 회귀 — 옛 사용자 폴더(plans/plans.json·reviews.json만, settings/alarms.json 없음)에서 알림 저장소를 시작해도 plans/ 바이트·시각 불변(2026-12-07 qa-tester가 찾은 빈틈).
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/alarm_schedule.dart';
import 'package:chaerok/alarm_settings.dart';
import 'package:chaerok/app_paths.dart';
import 'package:chaerok/log.dart';
import 'package:chaerok/plans.dart';
import 'package:flutter_test/flutter_test.dart';

import 'alarm_fakes.dart';
import 'old_plans_file.dart';

Map<String, List<int>> snapshot(Directory d) => {
      for (final f in d.listSync(recursive: true).whereType<File>()) f.path: f.readAsBytesSync(),
    };

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('qa_alarm_old');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('옛 폴더 → 전체 꺼짐·묶음 0개·weekly 빈 목록·plans 파일 쓰기 0 (시작·켜기·추가·끄기 모두)', () async {
    final paths = AppPaths(tmp.path);
    writeOldPlans(paths.plans.parent is Directory ? File('${tmp.path}/plans/plans.json') : File('${tmp.path}/plans/plans.json'),
        from: '2026-11-01', weekday: ['운동', '회사'], dont: ['야식'], weekendOnly: ['청소']);
    File('${tmp.path}/plans/reviews.json').writeAsStringSync(jsonEncode({
      'reviews': {'2026-11-02': '잘함'}
    }));
    final plansDir = Directory('${tmp.path}/plans');
    final before = snapshot(plansDir);
    final mtimes = {for (final f in plansDir.listSync().whereType<File>()) f.path: f.lastModifiedSync()};
    expect(File('${tmp.path}/settings/alarms.json').existsSync(), isFalse);

    // 옛 계획 파일이 실제로 읽히는지(픽스처가 유효한지)
    final store = PlanStore(paths.plans);
    expect(store.broken, isFalse, reason: '픽스처가 유효해야 이 시나리오가 의미 있다');

    final device = FakeAlarmDevice();
    final s = alarmStoreAt(tmp.path, device);
    expect(s.broken, isFalse);
    expect(s.enabled, isFalse);
    expect(s.alarms, isEmpty);
    await s.sync(); // 앱 시작
    expect(device.schedules, 1);
    final weekly = readJson(weeklyFile(tmp.path));
    expect(weekly.keys.toSet(), {'1', '2', '3', '4', '5', '6', '7'});
    expect(weekly.values.every((v) => (v! as List).isEmpty), isTrue);
    expect(snapshot(plansDir).keys, before.keys, reason: 'plans/에 새 파일 없음');
    snapshot(plansDir).forEach((k, v) => expect(v, before[k], reason: '$k 바이트 그대로'));

    expect(await s.setEnabled(true), isNull);
    expect(await s.add(const Alarm(days: [1, 3], start: 540, end: 600, every: 30)), isNull);
    expect(readJson(weeklyFile(tmp.path))['1'], [540, 570, 600]);
    expect(await s.setEnabled(false), isNull);
    expect(readJson(weeklyFile(tmp.path)).values.every((v) => (v! as List).isEmpty), isTrue);

    expect(snapshot(plansDir).keys, before.keys);
    snapshot(plansDir).forEach((k, v) => expect(v, before[k], reason: '$k 바이트 그대로'));
    for (final e in mtimes.entries) {
      expect(File(e.key).lastModifiedSync(), e.value, reason: '${e.key} 수정 시각 그대로');
    }
    // 같은 폴더를 다시 열면 그대로
    final again = alarmStoreAt(tmp.path, FakeAlarmDevice());
    expect(again.enabled, isFalse);
    expect(again.alarms, hasLength(1));
  });

  test('깨진 alarms.json + 기존 weekly.json → 시작·켜기·추가 뒤 두 파일 바이트 그대로, plans 그대로', () async {
    writeOldPlans(File('${tmp.path}/plans/plans.json'), from: '2026-11-01', weekday: ['운동']);
    final plansBefore = File('${tmp.path}/plans/plans.json').readAsBytesSync();
    alarmsFile(tmp.path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('[1,2,3]'); // JSON이지만 모양이 틀림(맵 아님)
    weeklyFile(tmp.path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{"1":[540],"2":[],"3":[],"4":[],"5":[],"6":[],"7":[]}');
    final a0 = alarmsFile(tmp.path).readAsBytesSync();
    final w0 = weeklyFile(tmp.path).readAsBytesSync();
    final device = FakeAlarmDevice();
    final s = alarmStoreAt(tmp.path, device);
    expect(s.broken, isTrue);
    await s.sync();
    expect(await s.setEnabled(true), alarmBrokenText);
    expect(await s.add(const Alarm(days: [1], start: 540, end: 600, every: 30)), alarmBrokenText);
    expect(await s.setEnabled(false), alarmBrokenText);
    expect(alarmsFile(tmp.path).readAsBytesSync(), a0);
    expect(weeklyFile(tmp.path).readAsBytesSync(), w0);
    expect(device.schedules, 0);
    expect(File('${tmp.path}/plans/plans.json').readAsBytesSync(), plansBefore);
  });
}
