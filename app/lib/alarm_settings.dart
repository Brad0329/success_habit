/// F-114 알림 세팅 저장 — `settings/alarms.json` = `{"enabled": false, "day": "2026-12-07", "alarms": [{"on", "days", "start", "end", "every"}]}`
/// (SCHEMA 변경 이력 2026-12-07). **하루 켜기**: 켜짐 = `enabled` 참이고 `day`(켠 날, 폰 현지 `yyyy-MM-dd`)가 오늘 —
/// 파일·키가 없거나 다른 날이면 꺼짐(자정에 저절로 꺼짐). 형식이 틀린 `day`는 깨진 파일.
/// 규칙에 어긋난 값·키 타입 틀림은 **깨진 파일** — 로그 1줄, 저장을 거부한다(덮어쓰기 0, `weekly.json`도 그대로 — 걸린 알람 유지).
/// 저장할 때마다 `alarm/weekly.json`을 다시 쓰고(`alarm_schedule.dart`) 채널 `scheduleAlarm`으로 다음 한 개를 다시 건다.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'alarm_schedule.dart';
import 'atomic_file.dart';
import 'log.dart';
import 'plans.dart' show dayKey;
import 'platform.dart' as platform;

/// 묶음 최대 개수.
const maxAlarms = 10;

const alarmBrokenText = '알림 설정을 읽지 못했습니다';
const alarmNoDaysText = '요일을 하나 이상 고르세요';
const alarmOrderText = '끝 시각이 시작보다 늦어야 합니다';
const alarmIntervalText = '간격을 목록에서 고르세요';

/// 묶음이 규칙에 맞지 않으면 그 이유, 맞으면 null.
String? alarmProblem(Alarm a) {
  if (a.days.isEmpty) return alarmNoDaysText;
  if (a.days.any((d) => d < 1 || d > 7) || a.days.toSet().length != a.days.length) return '요일 번호가 맞지 않습니다';
  if (a.start < 0 || a.end >= 24 * 60) return '시각이 맞지 않습니다';
  if (a.start >= a.end) return alarmOrderText;
  if (!alarmIntervals.contains(a.every)) return alarmIntervalText;
  return null;
}

/// 채널로 하는 기기 일 — 테스트는 가짜를 넣는다.
class AlarmPlatform {
  const AlarmPlatform({
    this.schedule = platform.scheduleAlarm,
    this.requestPermission = platform.requestNotificationPermission,
    this.permissionGranted = platform.notificationsEnabled,
    this.openSettings = platform.openNotificationSettings,
  });

  final Future<void> Function() schedule;
  final Future<bool> Function() requestPermission;
  final Future<bool> Function() permissionGranted;
  final Future<void> Function() openSettings;
}

class AlarmStore extends ChangeNotifier {
  AlarmStore(this.file, this.weeklyFile, {this.platform = const AlarmPlatform(), this.now = DateTime.now}) {
    _load();
  }

  final File file;
  final File weeklyFile;
  final AlarmPlatform platform;

  /// 지금 시각 — 테스트는 시계를 넣는다(PlanScreen의 now와 같은 방식). '오늘'은 매번 다시 잰다(앱을 연 채 자정을 넘겨도 맞게).
  final DateTime Function() now;

  /// 파일에 적힌 그대로 — 켜짐 판정은 [enabled]가 오늘과 견준다.
  bool _enabled = false;
  String? _day;
  List<Alarm> _alarms = const [];

  /// 파일이 깨졌으면 true — 저장을 거부한다(파일·weekly.json 그대로).
  bool broken = false;

  /// 오늘 켜져 있는가 — `enabled` 참이고 `day`가 오늘.
  bool get enabled => _enabled && _day == dayKey(now());
  List<Alarm> get alarms => List.unmodifiable(_alarms);
  int get onCount => _alarms.where((a) => a.on).length;

  /// 오늘 요일이 켜진 묶음 어느 것에 들어 있는가(켤 때 '오늘은 안 울림' 안내용).
  bool get ringsToday => _alarms.any((a) => a.on && a.days.contains(now().weekday));

  void _load() {
    if (!file.existsSync()) return;
    try {
      final j = jsonDecode(file.readAsStringSync());
      if (j is! Map) throw const FormatException('객체가 아님');
      final enabled = j['enabled'] ?? false;
      if (enabled is! bool) throw const FormatException('enabled가 참/거짓이 아님');
      final day = _parseDay(j['day']);
      final list = j['alarms'] ?? const [];
      if (list is! List) throw const FormatException('alarms가 목록이 아님');
      if (list.length > maxAlarms) throw FormatException('묶음 ${list.length}개 — 최대 $maxAlarms개');
      final alarms = [for (final (i, x) in list.indexed) _parse(x, i)];
      _enabled = enabled;
      _day = day;
      _alarms = alarms;
    } on Object catch (e) {
      logError('알림 설정 파일을 읽지 못함 — 알림 저장을 막는다(파일·weekly.json 그대로 둠)',
          e is FormatException ? 'FormatException: ${e.message}' : e);
      _enabled = false;
      _day = null;
      _alarms = const [];
      broken = true;
    }
  }

  /// `day` — 없으면 null, 있으면 실제 날짜인 `yyyy-MM-dd`여야 한다(아니면 깨진 파일).
  static String? _parseDay(Object? v) {
    if (v == null) return null;
    final m = v is String ? RegExp(r'^(\d{4})-(\d\d)-(\d\d)$').firstMatch(v) : null;
    if (m == null) throw const FormatException('day가 yyyy-MM-dd가 아님');
    final d = DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
    if (dayKey(d) != v) throw const FormatException('day가 없는 날짜');
    return v as String;
  }

  static Alarm _parse(Object? x, int i) {
    if (x is! Map) throw FormatException('묶음 $i이 객체가 아님');
    final on = x['on'], days = x['days'], every = x['every'];
    if (on is! bool) throw FormatException('묶음 $i on');
    if (days is! List || days.any((d) => d is! int)) throw FormatException('묶음 $i days');
    if (every is! int) throw FormatException('묶음 $i every');
    final a = Alarm(
        on: on, days: List<int>.from(days), start: _minutes(x['start'], i), end: _minutes(x['end'], i), every: every);
    final problem = alarmProblem(a);
    if (problem != null) throw FormatException('묶음 $i: $problem');
    return a;
  }

  static int _minutes(Object? v, int i) {
    final m = v is String ? RegExp(r'^(\d\d):(\d\d)$').firstMatch(v) : null;
    final h = int.tryParse(m?.group(1) ?? ''), min = int.tryParse(m?.group(2) ?? '');
    if (h == null || min == null || h > 23 || min > 59) throw FormatException('묶음 $i 시각');
    return h * 60 + min;
  }

  String _encode(bool enabled, String? day, List<Alarm> alarms) => jsonEncode({
        'enabled': enabled,
        if (day != null) 'day': day,
        'alarms': [
          for (final a in alarms)
            {'on': a.on, 'days': a.days, 'start': hhmm(a.start), 'end': hhmm(a.end), 'every': a.every},
        ],
      });

  /// 검사 → 파일 쓰기 → 메모리 반영 → weekly.json·다시 걸기. 거부·실패면 화면에 보일 한 줄(파일 그대로), 됐으면 null.
  Future<String?> _commit(bool enabled, String? day, List<Alarm> alarms, String what) async {
    if (broken) {
      logWarn('알림 저장 거부($what) — 파일이 깨져 있음');
      return alarmBrokenText;
    }
    if (alarms.length > maxAlarms) {
      logWarn('알림 저장 거부($what) — 묶음 ${alarms.length}개');
      return '최대 $maxAlarms개';
    }
    for (final a in alarms) {
      final problem = alarmProblem(a);
      if (problem != null) {
        logWarn('알림 저장 거부($what) — $problem');
        return problem;
      }
    }
    try {
      file.parent.createSync(recursive: true);
      writeAtomicSync(file, _encode(enabled, day, alarms));
    } on Object catch (e) {
      logError('알림 설정 저장 실패($what)', e);
      return '저장하지 못했습니다';
    }
    _enabled = enabled;
    _day = day;
    _alarms = List.of(alarms);
    logInfo('알림 설정 저장($what) — 오늘 ${this.enabled ? '켜짐' : '꺼짐'}, 묶음 ${alarms.length}개(켜짐 $onCount)');
    notifyListeners();
    await sync();
    return null;
  }

  /// 켜기 = `enabled:true`·`day`:오늘(그날만). 끄기 = `enabled:false`(`day`는 그대로 둔다 — 꺼짐 판정에 안 쓰인다).
  Future<String?> setEnabled(bool v) =>
      v ? _commit(true, dayKey(now()), _alarms, '오늘 켜기') : _commit(false, _day, _alarms, '끄기');
  Future<String?> add(Alarm a) => _commit(_enabled, _day, [..._alarms, a], '묶음 추가');
  Future<String?> replace(int i, Alarm a) => _commit(_enabled, _day, [..._alarms]..[i] = a, '묶음 수정');
  Future<String?> setOn(int i, bool on) =>
      _commit(_enabled, _day, [..._alarms]..[i] = _alarms[i].copyWith(on: on), '묶음 스위치');
  Future<String?> remove(int i) => _commit(_enabled, _day, [..._alarms]..removeAt(i), '묶음 삭제');

  /// `alarm/weekly.json`을 다시 쓰고 `scheduleAlarm`을 한 번 부른다(앱 시작·저장 뒤). 깨진 파일이면 둘 다 안 한다(걸린 알람 유지).
  /// 오늘 켜져 있으면 시각과 `day`=오늘, 아니면(`day`가 지난 파일 포함) 모든 요일 빈 목록·`day` 없음.
  /// 실패는 로그만 — 알림이 못 걸려도 계획 화면은 계속 써야 한다.
  Future<void> sync() async {
    if (broken) {
      logWarn('알림 다시 걸기 건너뜀 — 설정 파일이 깨져 있어 weekly.json을 그대로 둔다');
      return;
    }
    try {
      final today = dayKey(now());
      final on = _enabled && _day == today;
      writeWeekly(weeklyFile, weeklyTimes(enabled: on, alarms: _alarms), day: on ? today : null);
    } on Object catch (e) {
      logError('알림 weekly.json 쓰기 실패 — 다시 걸지 않는다', e);
      return;
    }
    try {
      await platform.schedule();
    } on Object catch (e) {
      // 채널이 없는 곳(PC 테스트·옛 껍데기)이나 기기 오류 — 다음 앱 시작·저장 때 다시 건다.
      logError('알림 다시 걸기 채널 실패', e);
    }
  }
}
