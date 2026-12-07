// F-114 알림 테스트 공용 — 채널 대신 부른 횟수를 세는 가짜 기기, 실제 파일(settings/alarms.json·alarm/weekly.json)을 쓰는 저장소.
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/alarm_settings.dart';
import 'package:chaerok/app_paths.dart';

class FakeAlarmDevice {
  var schedules = 0;
  var asks = 0;
  var opens = 0;
  var granted = true;

  AlarmPlatform get platform => AlarmPlatform(
        schedule: () async => schedules++,
        requestPermission: () async {
          asks++;
          return granted;
        },
        permissionGranted: () async => granted,
        openSettings: () async => opens++,
      );
}

/// [root] 앱 폴더의 알림 저장소(실제 파일). [now]를 안 주면 실제 시계.
AlarmStore alarmStoreAt(String root, FakeAlarmDevice device, {DateTime Function()? now}) {
  final paths = AppPaths(root);
  return AlarmStore(paths.alarms, paths.alarmWeekly, platform: device.platform, now: now ?? DateTime.now);
}

File alarmsFile(String root) => AppPaths(root).alarms;
File weeklyFile(String root) => AppPaths(root).alarmWeekly;

Map<String, Object?> readJson(File f) => (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>();
