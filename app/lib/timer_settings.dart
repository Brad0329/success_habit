/// F-115 타이머 저장·도는 상태 — `settings/timers.json` = `{"timers": [300, 600, 30]}`(SCHEMA 변경 이력 2026-12-08).
/// 타이머마다 초(정수 1~[maxTimerSeconds]), 순서 = 만든 순서 = 계획 화면 버튼 순서, 최대 [maxTimers]개, 같은 값 여러 번 가능.
/// 규칙에 어긋난 값·키 타입 틀림은 **깨진 파일** — 로그 1줄, 저장을 거부한다(덮어쓰기 0), 계획 화면 버튼 줄 없음.
/// 도는 타이머는 Kotlin(`TimerReceiver`)이 쥔다 — 여기는 채널 `startTimer`·`cancelTimer`·`timerState`로 시키고 받은 것을 [running]에 둔다.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'atomic_file.dart';
import 'log.dart';
import 'platform.dart' as platform;
import 'platform.dart' show timerIndexKey, timerRemainingKey, timerSecondsKey;

/// 타이머 최대 개수.
const maxTimers = 10;

/// 타이머 한 개의 최대 초(99분 59초). 6000초 이상이 든 파일은 깨진 파일.
const maxTimerSeconds = 99 * 60 + 59;

const timerBrokenText = '타이머 설정을 읽지 못했습니다';
const timerZeroText = '1초 이상 정하세요';
const timerPermissionText = '알림 권한이 꺼져 있어 타이머가 울리지 않습니다';
const timerStartFailText = '타이머를 시작하지 못했습니다';

/// 버튼 글 — `분:초`(초는 두 자리): 300 → `5:00`, 30 → `0:30`.
String timerText(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// 초가 규칙에 맞지 않으면 그 이유, 맞으면 null.
String? timerProblem(int seconds) {
  if (seconds < 1) return timerZeroText;
  if (seconds > maxTimerSeconds) return '99분 59초까지 정할 수 있습니다';
  return null;
}

/// 채널로 하는 기기 일 — 테스트는 가짜를 넣는다.
class TimerPlatform {
  const TimerPlatform({
    this.start = platform.startTimer,
    this.cancel = platform.cancelTimer,
    this.state = platform.timerState,
    this.requestPermission = platform.requestNotificationPermission,
    this.fullScreenAllowed = platform.canUseFullScreenIntent,
    this.openFullScreenSettings = platform.openFullScreenIntentSettings,
  });

  final Future<void> Function(int index, int seconds) start;
  final Future<void> Function() cancel;
  final Future<Map<String, Object?>?> Function() state;
  final Future<bool> Function() requestPermission;
  final Future<bool> Function() fullScreenAllowed;
  final Future<void> Function() openFullScreenSettings;
}

/// 도는 타이머 — 몇 번째 버튼(0부터)·그 초·끝나는 시각(주입한 시계 기준).
class TimerRun {
  const TimerRun(this.index, this.seconds, this.endsAt);
  final int index;
  final int seconds;
  final DateTime endsAt;
}

class TimerStore extends ChangeNotifier {
  TimerStore(this.file, {this.platform = const TimerPlatform(), this.now = DateTime.now}) {
    _load();
  }

  final File file;
  final TimerPlatform platform;

  /// 지금 시각 — 테스트는 시계를 넣는다(남은 시간·끝남 판정).
  final DateTime Function() now;

  List<int> _timers = const [];
  TimerRun? _running;

  /// 파일이 깨졌으면 true — 저장을 거부한다(파일 그대로).
  bool broken = false;

  List<int> get timers => List.unmodifiable(_timers);

  /// 도는 타이머 — 끝 시각이 지났으면 null(울리는 것은 Kotlin이 한다).
  TimerRun? get running {
    final r = _running;
    if (r == null || !r.endsAt.isAfter(now())) return null;
    return r;
  }

  /// 남은 시간 — 도는 것이 없으면 null.
  Duration? get remaining => running?.endsAt.difference(now());

  void _load() {
    if (!file.existsSync()) return;
    try {
      final j = jsonDecode(file.readAsStringSync());
      if (j is! Map) throw const FormatException('객체가 아님');
      final list = j['timers'] ?? const [];
      if (list is! List) throw const FormatException('timers가 목록이 아님');
      if (list.length > maxTimers) throw FormatException('타이머 ${list.length}개 — 최대 $maxTimers개');
      final timers = <int>[];
      for (final (i, x) in list.indexed) {
        if (x is! int) throw FormatException('타이머 $i이 정수가 아님');
        final problem = timerProblem(x);
        if (problem != null) throw FormatException('타이머 $i: $x초 — $problem');
        timers.add(x);
      }
      _timers = timers;
    } on Object catch (e) {
      logError('타이머 설정 파일을 읽지 못함 — 타이머 저장을 막는다(파일 그대로 둠)',
          e is FormatException ? 'FormatException: ${e.message}' : e);
      _timers = const [];
      broken = true;
    }
  }

  /// 검사 → 파일 쓰기 → 메모리 반영. 거부·실패면 화면에 보일 한 줄(파일 그대로), 됐으면 null.
  String? _commit(List<int> timers, String what) {
    if (broken) {
      logWarn('타이머 저장 거부($what) — 파일이 깨져 있음');
      return timerBrokenText;
    }
    if (timers.length > maxTimers) {
      logWarn('타이머 저장 거부($what) — ${timers.length}개');
      return '최대 $maxTimers개';
    }
    for (final t in timers) {
      final problem = timerProblem(t);
      if (problem != null) {
        logWarn('타이머 저장 거부($what) — $t초: $problem');
        return problem;
      }
    }
    try {
      file.parent.createSync(recursive: true);
      writeAtomicSync(file, jsonEncode({'timers': timers}));
    } on Object catch (e) {
      logError('타이머 설정 저장 실패($what)', e);
      return '저장하지 못했습니다';
    }
    _timers = List.of(timers);
    logInfo('타이머 설정 저장($what) — ${timers.length}개');
    notifyListeners();
    return null;
  }

  Future<String?> add(int seconds) async => _commit([..._timers, seconds], '추가');

  /// 고치기 — 도는 타이머의 초가 바뀌면 그 타이머를 취소한다.
  Future<String?> replace(int i, int seconds) async {
    final refused = _commit([..._timers]..[i] = seconds, '수정');
    final r = running;
    if (refused == null && r != null && r.index == i && r.seconds != seconds) await cancel('고친 버튼이 돌던 중');
    return refused;
  }

  /// 지우기 — 도는 타이머의 버튼이면 취소한다. 그 앞 버튼을 지워도 취소한다(Kotlin이 쥔 번호가 어긋나므로 — 가정 2026-12-08).
  Future<String?> remove(int i) async {
    final refused = _commit([..._timers]..removeAt(i), '삭제');
    final r = running;
    if (refused == null && r != null && r.index >= i) {
      await cancel(r.index == i ? '지운 버튼이 돌던 중' : '앞 버튼을 지워 번호가 어긋남');
    }
    return refused;
  }

  /// 버튼을 누름 — 도는 버튼이면 취소, 아니면 알림 권한을 묻고 시작(도는 것이 있으면 Kotlin이 바꿔 건다).
  /// 시작하지 못했으면 화면에 보일 한 줄, 됐으면 null.
  Future<String?> press(int i) async {
    if (running?.index == i) {
      await cancel('도는 버튼을 다시 누름');
      return null;
    }
    final seconds = _timers[i];
    try {
      if (!await platform.requestPermission()) {
        logWarn('타이머 시작 안 함 — 알림 권한 거부');
        return timerPermissionText;
      }
    } on Object catch (e) {
      logError('타이머 알림 권한 묻기 실패 — 시작 안 함', e);
      return timerPermissionText;
    }
    try {
      await platform.start(i, seconds);
    } on Object catch (e) {
      logError('타이머 시작 채널 실패', e);
      return timerStartFailText;
    }
    _running = TimerRun(i, seconds, now().add(Duration(seconds: seconds)));
    logInfo('타이머 시작 — ${i + 1}번째 버튼, $seconds초');
    notifyListeners();
    return null;
  }

  /// 도는 타이머를 취소한다. 채널이 실패해도 화면에서는 지운다(로그 — 울릴 수 있다).
  Future<void> cancel(String why) async {
    _running = null;
    notifyListeners();
    try {
      await platform.cancel();
      logInfo('타이머 취소 — $why');
    } on Object catch (e) {
      logError('타이머 취소 채널 실패($why) — 걸린 알람이 울릴 수 있다', e);
    }
  }

  /// 앱을 열 때·다시 앞으로 올 때 — Kotlin이 쥔 도는 타이머를 받아 [running]을 맞춘다.
  /// 받은 번호·초가 지금 버튼과 맞지 않으면(깨진 파일·고친 뒤) 취소한다 — 화면에 없는 타이머가 울리지 않게.
  Future<void> refresh() async {
    Map<String, Object?>? s;
    try {
      s = await platform.state();
    } on Object catch (e) {
      // 채널이 없는 곳(PC 테스트·옛 껍데기)이나 기기 오류 — 도는 표시 없이 버튼만 그린다.
      logError('타이머 상태 묻기 실패', e);
      return;
    }
    if (s == null) {
      if (_running != null) logInfo('도는 타이머 없음(끝남·재부팅·취소)');
      _running = null;
      notifyListeners();
      return;
    }
    final index = s[timerIndexKey], seconds = s[timerSecondsKey], left = s[timerRemainingKey];
    if (index is! int || seconds is! int || left is! int) {
      logWarn('타이머 상태 형식이 틀림 — 도는 표시 없음: ${s.keys.toList()}');
      _running = null;
      notifyListeners();
      return;
    }
    if (index < 0 || index >= _timers.length || _timers[index] != seconds) {
      await cancel('도는 타이머($index번, $seconds초)가 지금 버튼과 맞지 않음');
      return;
    }
    _running = TimerRun(index, seconds, now().add(Duration(milliseconds: left)));
    notifyListeners();
  }
}
