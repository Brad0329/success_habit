/// F-114 알림 묶음과 '한 주의 울릴 시각' 계산 — **계산은 여기 하나**다(Dart). 결과를 산출물 `alarm/weekly.json`
/// (`{"1": [540, 570], …, "7": []}` — 요일 월=1~일=7 → 그날 0시부터의 분, 오름차순, SCHEMA 변경 이력 2026-12-07)에 쓰면
/// 알람 수신기(Kotlin `AlarmReceiver`)는 그 목록에서 지금 뒤의 첫 시각을 고르기만 한다. 위치·키는 `alarm_contract_test`가 대조.
/// 켜져 있을 때만 [weeklyDayKey] = 켠 날(`yyyy-MM-dd`, 폰 현지 — 하루 켜기, SCHEMA 2026-12-07)이 붙고, 수신기는 그날의 시각만 고른다.
library;

import 'dart:convert';
import 'dart:io';

import 'atomic_file.dart';

/// 고를 수 있는 간격(분). 이 밖의 값이 든 파일은 깨진 파일이다.
const alarmIntervals = [5, 10, 15, 20, 30, 45, 60, 90, 120];

/// 알림 묶음 하나 — [start]·[end]는 0시부터의 분(파일에는 `HH:mm`), [days]는 월=1~일=7 오름차순.
class Alarm {
  const Alarm({this.on = true, required this.days, required this.start, required this.end, required this.every});

  /// 새 묶음의 기본값 — 월~금 09:00~18:00 30분마다.
  static const fresh = Alarm(days: [1, 2, 3, 4, 5], start: 9 * 60, end: 18 * 60, every: 30);

  final bool on;
  final List<int> days;
  final int start;
  final int end;
  final int every;

  Alarm copyWith({bool? on}) => Alarm(on: on ?? this.on, days: days, start: start, end: end, every: every);

  /// 그날 울리는 분 — A, A+X, … 중 B 이하(A·B 둘 다 포함).
  Iterable<int> get minutes sync* {
    for (var m = start; m <= end; m += every) {
      yield m;
    }
  }
}

/// `HH:mm`.
String hhmm(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

/// 한 주의 울릴 시각 — 전체가 꺼졌으면 모든 요일 빈 목록. 꺼진 묶음은 빠지고, 같은 시각은 하나로.
Map<String, List<int>> weeklyTimes({required bool enabled, required List<Alarm> alarms}) {
  final out = {for (var d = 1; d <= 7; d++) '$d': <int>{}};
  if (enabled) {
    for (final a in alarms.where((a) => a.on)) {
      for (final d in a.days) {
        out['$d']!.addAll(a.minutes);
      }
    }
  }
  return {for (final e in out.entries) e.key: e.value.toList()..sort()};
}

/// weekly.json의 '켠 날' 키 — Kotlin 수신기가 같은 이름으로 읽는다(`alarm_contract_test`).
const weeklyDayKey = 'day';

/// 산출물 `alarm/weekly.json`을 바꿔치기로 쓴다(폴더가 없으면 만든다). [day]가 있으면(켜짐) [weeklyDayKey]로 함께 쓴다.
/// 실패는 부르는 쪽이 로그한다.
void writeWeekly(File file, Map<String, List<int>> weekly, {String? day}) {
  file.parent.createSync(recursive: true);
  writeAtomicSync(file, jsonEncode({...weekly, if (day != null) weeklyDayKey: day}));
}
