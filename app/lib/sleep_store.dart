/// F-116 수면 저장·목표·헬스 커넥트 연결 — 사본 `plans/sleep.json` = `{"2026-12-12": 432, …}`(깬 날 → 총 수면 분),
/// 목표 `settings/sleep_goal.txt` = 분 한 줄(SCHEMA 변경 이력 2026-12-12).
/// 맵 아님·날짜 형식 틀림·값이 0~[maxSleepMinutes] 정수 아님은 **깨진 파일** — 로그 1줄, 읽은 기록으로 덮어쓰지 않는다(파일 그대로), 달력 수면 줄 없음.
/// 목표 파일이 숫자 아님·범위 밖·30분 단위 아님이면 깨진 값 — 기본 7시간으로 보이고 목표 저장을 거부한다.
/// 앱 시작·다시 앞으로 올 때([start]) 연결돼 있으면 최근 [sleepReadDays]일을 읽어 그 날짜들의 값을 바꾼다(`mergeSleep`).
/// 로그에는 수면 값·시각을 쓰지 않는다(세션 건수·날짜 수·상태만).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'atomic_file.dart';
import 'log.dart';
import 'plans.dart' show dayKey;
import 'platform.dart' as platform;
import 'platform.dart' show sleepGrantedKey, sleepSdkKey;
import 'sleep.dart';

const sleepDeniedText = '헬스 커넥트 수면 권한이 없어 수면 기록을 읽지 못합니다';
const sleepUnavailableText = '이 폰에서는 헬스 커넥트를 쓸 수 없습니다';
const sleepGoalBrokenText = '수면 목표 파일을 읽지 못했습니다';

/// `HealthConnectClient.SDK_AVAILABLE`.
const _sdkAvailable = 3;

/// 헬스 커넥트 연결 — 설정 줄 오른쪽 글 `연결됨`·`연결 안 됨`·`쓸 수 없음`.
enum SleepLink {
  connected('연결됨'),
  disconnected('연결 안 됨'),
  unavailable('쓸 수 없음');

  const SleepLink(this.label);
  final String label;
}

/// 채널로 하는 기기 일 — 테스트는 가짜를 넣는다.
class SleepPlatform {
  const SleepPlatform({
    this.status = platform.sleepStatus,
    this.request = platform.requestSleepPermission,
    this.read = platform.readSleep,
  });

  final Future<Map<String, Object?>?> Function() status;
  final Future<bool> Function() request;
  final Future<List<Object?>> Function(int from, int to) read;
}

final _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// `yyyy-MM-dd`이고 있는 날짜인가(2026-02-30은 아님).
bool _isDay(String k) => _dayPattern.hasMatch(k) && dayKey(DateTime.parse(k)) == k;

class SleepStore extends ChangeNotifier with WidgetsBindingObserver {
  SleepStore(this.file, this.goalFile, {this.platform = const SleepPlatform(), this.now = DateTime.now}) {
    _load();
    goal = _loadGoal();
  }

  /// `plans/sleep.json`.
  final File file;

  /// `settings/sleep_goal.txt`.
  final File goalFile;
  final SleepPlatform platform;

  /// 지금 시각 — 테스트는 시계를 넣는다(읽는 범위).
  final DateTime Function() now;

  Map<String, int> _days = const {};

  /// 수면 파일이 깨졌으면 true — 저장을 막고 달력에 수면 줄을 그리지 않는다(파일 그대로).
  bool broken = false;

  /// 수면 목표(분) — 파일이 없거나 깨졌으면 [defaultSleepGoal].
  late int goal;

  /// 목표 파일이 깨졌으면 true — 목표 저장을 거부한다(파일 그대로).
  bool goalBroken = false;

  /// 헬스 커넥트 연결 — 처음 [refresh] 전에는 '연결 안 됨'.
  SleepLink link = SleepLink.disconnected;

  /// [day]의 총 수면 분 — 기록이 없거나 파일이 깨졌으면 null.
  int? minutesOn(DateTime day) => broken ? null : _days[dayKey(day)];

  /// 저장된 날 수(테스트·로그용).
  int get dayCount => _days.length;

  void _load() {
    if (!file.existsSync()) return;
    try {
      final j = jsonDecode(file.readAsStringSync());
      if (j is! Map) throw const FormatException('객체가 아님');
      final days = <String, int>{};
      for (final MapEntry(:key, :value) in j.entries) {
        // 날짜·값은 메시지에 싣지 않는다(로그에 수면 값 금지).
        if (key is! String || !_isDay(key)) throw const FormatException('날짜 형식이 틀린 키');
        if (value is! int || value < 0 || value > maxSleepMinutes) {
          throw const FormatException('값이 0~$maxSleepMinutes 정수가 아님');
        }
        days[key] = value;
      }
      _days = days;
    } on Object catch (e) {
      logError('수면 파일을 읽지 못함 — 수면 저장을 막는다(파일 그대로 둠)',
          e is FormatException ? 'FormatException: ${e.message}' : e.runtimeType);
      _days = const {};
      broken = true;
    }
  }

  int _loadGoal() {
    if (!goalFile.existsSync()) return defaultSleepGoal;
    try {
      final g = int.tryParse(goalFile.readAsStringSync().trim());
      if (g == null) throw const FormatException('숫자가 아님');
      final problem = sleepGoalProblem(g);
      if (problem != null) throw FormatException(problem);
      return g;
    } on Object catch (e) {
      logError('수면 목표 파일을 읽지 못함 — 기본 7시간, 목표 저장을 막는다(파일 그대로 둠)',
          e is FormatException ? 'FormatException: ${e.message}' : e.runtimeType);
      goalBroken = true;
      return defaultSleepGoal;
    }
  }

  /// 목표 저장 — 거부·실패면 화면에 보일 한 줄(파일 그대로), 됐으면 null.
  String? setGoal(int minutes) {
    if (goalBroken) {
      logWarn('수면 목표 저장 거부 — 목표 파일이 깨져 있음');
      return sleepGoalBrokenText;
    }
    final problem = sleepGoalProblem(minutes);
    if (problem != null) {
      logWarn('수면 목표 저장 거부 — 규칙에 안 맞음');
      return problem;
    }
    try {
      goalFile.parent.createSync(recursive: true);
      writeAtomicSync(goalFile, '$minutes');
    } on Object catch (e) {
      logError('수면 목표 저장 실패', e);
      return '저장하지 못했습니다';
    }
    goal = minutes;
    logInfo('수면 목표 저장');
    notifyListeners();
    return null;
  }

  /// 앱 시작 때 한 번(main) — 지금 읽고, 다시 앞으로 올 때마다 다시 읽는다.
  void start() {
    WidgetsBinding.instance.addObserver(this);
    unawaited(refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  Future<void> _queue = Future.value();

  /// 상태를 묻고, 연결돼 있으면 최근 [sleepReadDays]일을 읽어 저장한다 — 한 번에 하나씩(같은 임시 파일을 두 번 동시에 바꿔치지 않게).
  Future<void> refresh() => _queue = _queue.then((_) => _refresh());

  Future<void> _refresh() async {
    await _checkStatus();
    if (link == SleepLink.connected) await _read();
  }

  Future<void> _checkStatus() async {
    SleepLink next;
    try {
      next = _linkOf(await platform.status());
    } on Object catch (e) {
      // 채널이 없는 곳(옛 껍데기)이나 기기 오류 — 쓸 수 없음으로 보이고, 저장된 사본은 달력에 그대로.
      logError('헬스 커넥트 상태 묻기 실패 — 쓸 수 없음으로 둔다', e);
      next = SleepLink.unavailable;
    }
    if (next == link) return;
    logInfo('헬스 커넥트 상태: ${next.name}');
    link = next;
    notifyListeners();
  }

  static SleepLink _linkOf(Map<String, Object?>? s) {
    final sdk = s?[sleepSdkKey], granted = s?[sleepGrantedKey];
    if (sdk is! int || granted is! bool) {
      logWarn('헬스 커넥트 상태 형식이 틀림 — 쓸 수 없음으로 둔다: ${s?.keys.toList()}');
      return SleepLink.unavailable;
    }
    if (sdk != _sdkAvailable) {
      logInfo('헬스 커넥트를 쓸 수 없음(sdk 상태 $sdk — 1 없음·2 설치/업데이트 필요)');
      return SleepLink.unavailable;
    }
    return granted ? SleepLink.connected : SleepLink.disconnected;
  }

  Future<void> _read() async {
    final n = now();
    final from = sleepReadFrom(n);
    List<Object?> raw;
    try {
      raw = await platform.read(from.millisecondsSinceEpoch, n.millisecondsSinceEpoch);
    } on Object catch (e) {
      logError('수면 읽기 실패 — 저장값 그대로', e);
      return;
    }
    final (sessions, bad) = parseSleepSessions(raw);
    if (bad > 0) logWarn('수면 세션 $bad건은 형식이 틀려 뺐다');
    final fresh = sleepByDay(sessions, clipped: (k) => logWarn('하루 총 수면이 24시간을 넘은 날 $k개 — 24시간으로 자름(겹친 세션)'));
    if (broken) {
      logWarn('수면 파일이 깨져 있어 읽은 기록(세션 ${sessions.length}건)을 저장하지 않음');
      return;
    }
    final next = mergeSleep(_days, fresh, from, n);
    if (next == null) {
      logInfo('수면 읽기 — 세션 ${sessions.length}건, 날짜 ${fresh.length}개, 바뀐 날 0');
      return;
    }
    final changed = next.entries.where((e) => _days[e.key] != e.value).length;
    try {
      file.parent.createSync(recursive: true);
      writeAtomicSync(file, jsonEncode(Map.fromEntries(next.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))));
    } on Object catch (e) {
      logError('수면 저장 실패 — 저장값 그대로', e);
      return;
    }
    _days = next;
    logInfo('수면 읽기 — 세션 ${sessions.length}건, 날짜 ${fresh.length}개, 바뀐 날 $changed');
    notifyListeners();
  }

  /// 권한을 묻는다 — 거부·실패면 화면에 보일 한 줄(상태 '연결 안 됨'), 부여되면 상태를 다시 묻고 읽는다(null).
  Future<String?> requestPermission() async {
    bool granted;
    try {
      granted = await platform.request();
    } on Object catch (e) {
      logError('헬스 커넥트 권한 묻기 실패', e);
      granted = false;
    }
    if (!granted) {
      logWarn('헬스 커넥트 수면 권한 부여 0건');
      link = SleepLink.disconnected;
      notifyListeners();
      return sleepDeniedText;
    }
    logInfo('헬스 커넥트 수면 권한 부여');
    await refresh();
    return link == SleepLink.connected ? null : sleepDeniedText;
  }
}
