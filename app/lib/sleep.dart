/// F-116 수면 계산 — 헬스 커넥트 원자료(Kotlin `readSleep`: 세션 시작·끝 밀리초, 끝 오프셋 초, 단계 [시작·끝·종류])를
/// 깬 날 → 총 수면 분으로 바꾼다. **날짜·총 수면 계산은 여기 하나다**(Kotlin은 원자료만 돌려준다).
/// 날짜 = 세션 끝 시각을 그 세션의 끝 오프셋으로 바꾼 현지 날짜. 총 수면 = 세션 길이 − 깨어 있음 단계, 같은 날 끝난 세션은 더한다.
/// 저장·목표·헬스 커넥트 연결은 `sleep_store.dart`, 설정 화면 묶음은 `sleep_screen.dart`.
library;

import 'plans.dart' show dayKey;
import 'platform.dart' show sleepEndKey, sleepEndOffsetKey, sleepStagesKey, sleepStartKey;

/// 수면 목표 고르기 범위(분) — 4시간~10시간 30분, 30분 간격. 밖의 값이 든 목표 파일은 깨진 값.
const minSleepGoal = 240;
const maxSleepGoal = 600;
const sleepGoalStep = 30;

/// 목표 파일이 없을 때(7시간).
const defaultSleepGoal = 420;

/// 하루 총 수면의 최댓값(분) — 저장 파일의 값은 0~이 값의 정수. 넘는 값이 든 파일은 깨진 파일.
const maxSleepMinutes = 24 * 60;

/// 앱 시작·다시 앞으로 올 때 헬스 커넥트에서 읽는 날 수(오늘 끝 − 이 날 수 ~ 지금).
const sleepReadDays = 35;

/// 깨어 있음 단계 — `SleepSessionRecord` AWAKE 1·OUT_OF_BED 3·AWAKE_IN_BED 7. 이 단계의 길이는 총 수면에서 뺀다.
const awakeSleepStages = {1, 3, 7};

/// 끝 오프셋의 한계(초) — java.time `ZoneOffset`이 ±18시간까지다. 밖이면 형식이 틀린 세션.
const _maxOffsetSeconds = 18 * 3600;

/// 세션 안의 단계 하나(밀리초·종류 번호).
class SleepStage {
  const SleepStage(this.start, this.end, this.type);
  final int start;
  final int end;
  final int type;
}

/// 헬스 커넥트 수면 세션 하나 — 시작·끝(UTC 밀리초), 끝 시각의 UTC 오프셋(초), 단계(없으면 빈 목록).
class SleepSession {
  const SleepSession(this.start, this.end, this.endOffsetSeconds, [this.stages = const []]);
  final int start;
  final int end;
  final int endOffsetSeconds;
  final List<SleepStage> stages;
}

/// 채널 결과 → 세션 목록과 형식이 틀려 뺀 세션 수(조용히 버리지 않게 부르는 쪽이 로그한다).
(List<SleepSession>, int) parseSleepSessions(List<Object?> raw) {
  final out = <SleepSession>[];
  var bad = 0;
  for (final x in raw) {
    final s = _parseSession(x);
    if (s == null) {
      bad++;
    } else {
      out.add(s);
    }
  }
  return (out, bad);
}

SleepSession? _parseSession(Object? x) {
  if (x is! Map) return null;
  final start = x[sleepStartKey], end = x[sleepEndKey], offset = x[sleepEndOffsetKey], stages = x[sleepStagesKey] ?? const [];
  if (start is! int || end is! int || offset is! int || stages is! List) return null;
  if (end < start || offset.abs() > _maxOffsetSeconds) return null;
  final parsed = <SleepStage>[];
  for (final st in stages) {
    if (st is! List || st.length != 3) return null;
    final [a, b, type] = st;
    if (a is! int || b is! int || type is! int || b < a) return null;
    parsed.add(SleepStage(a, b, type));
  }
  return SleepSession(start, end, offset, parsed);
}

/// 깬 날 — 끝 시각을 끝 오프셋으로 바꾼 현지 날짜(`yyyy-MM-dd`). 폰의 지금 시간대와 무관하다.
String sleepDayOf(SleepSession s) =>
    dayKey(DateTime.fromMillisecondsSinceEpoch(s.end + s.endOffsetSeconds * 1000, isUtc: true));

/// 세션의 잠든 밀리초 — 세션 길이 − 깨어 있음 단계(세션 밖으로 나간 부분은 자른다). 단계가 없으면 세션 전체.
int sleepMillisOf(SleepSession s) {
  var awake = 0;
  for (final st in s.stages) {
    if (!awakeSleepStages.contains(st.type)) continue;
    final a = st.start < s.start ? s.start : st.start;
    final b = st.end > s.end ? s.end : st.end;
    if (b > a) awake += b - a;
  }
  final left = s.end - s.start - awake;
  return left < 0 ? 0 : left;
}

/// 깬 날 → 그날 총 수면 분(같은 날 끝난 세션의 밀리초를 더한 뒤 분 단위 내림, [maxSleepMinutes]에서 자른다).
/// [clipped]는 [maxSleepMinutes]를 넘어 자른 날 수를 받는다(부르는 쪽이 로그 — 겹친 세션이 둘 이상 기록됐을 때).
Map<String, int> sleepByDay(Iterable<SleepSession> sessions, {void Function(int clipped)? clipped}) {
  final ms = <String, int>{};
  for (final s in sessions) {
    final day = sleepDayOf(s);
    ms[day] = (ms[day] ?? 0) + sleepMillisOf(s);
  }
  var over = 0;
  final out = <String, int>{};
  for (final e in ms.entries) {
    final m = e.value ~/ Duration.millisecondsPerMinute;
    if (m > maxSleepMinutes) over++;
    out[e.key] = m > maxSleepMinutes ? maxSleepMinutes : m;
  }
  if (over > 0) clipped?.call(over);
  return out;
}

/// 읽기 시작 시각 — 오늘 끝(내일 0시) − [sleepReadDays]일, 폰 현지 시각.
DateTime sleepReadFrom(DateTime now) => DateTime(now.year, now.month, now.day + 1 - sleepReadDays);

/// 읽은 값을 저장값에 합친다 — `(시작 날, 오늘]` 안의 날짜만 새 값으로 바꾸고, 그 밖·읽은 값이 없는 날은 그대로.
/// 시작 날([from]의 날짜)은 바꾸지 않는다 — 그 전날 밤 시작한 세션이 읽은 범위에 안 들어 그날 값이 모자랄 수 있다.
/// 바뀐 날이 없으면 null(쓰기 0).
Map<String, int>? mergeSleep(Map<String, int> stored, Map<String, int> fresh, DateTime from, DateTime today) {
  final lo = dayKey(from), hi = dayKey(today);
  Map<String, int>? next;
  for (final e in fresh.entries) {
    if (e.key.compareTo(lo) <= 0 || e.key.compareTo(hi) > 0) continue;
    if (stored[e.key] == e.value) continue;
    (next ??= Map.of(stored))[e.key] = e.value;
  }
  return next;
}

/// 목표 값이 규칙(4시간~10시간 30분, 30분 단위)에 맞지 않으면 그 이유, 맞으면 null.
String? sleepGoalProblem(int minutes) {
  if (minutes < minSleepGoal || minutes > maxSleepGoal) return '수면 목표는 4시간~10시간 30분입니다';
  if (minutes % sleepGoalStep != 0) return '수면 목표는 30분 단위입니다';
  return null;
}

/// 목표 고르기 창의 값들(240, 270, … 600).
List<int> get sleepGoalChoices => [for (var g = minSleepGoal; g <= maxSleepGoal; g += sleepGoalStep) g];

/// 길이 글 — 432 → `7시간 12분`, 420 → `7시간`, 30 → `30분`.
String sleepDurationText(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '$m분';
  return m == 0 ? '$h시간' : '$h시간 $m분';
}

/// 달력 칸 글 — 목표를 채우면 `🌙7:12`, 못 채우면 `5:40`.
String sleepCellText(int minutes, int goal) =>
    '${minutes >= goal ? '🌙' : ''}${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}';

/// 하루 카드 맨 위 줄 — `🌙 수면 7시간 12분 · 목표 7시간 ✓`(못 채우면 `✗`).
String sleepDayText(int minutes, int goal) =>
    '🌙 수면 ${sleepDurationText(minutes)} · 목표 ${sleepDurationText(goal)} ${minutes >= goal ? '✓' : '✗'}';
