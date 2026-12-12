// F-116 수면 계산(sleep.dart) — 채널 원자료 모양 그대로 넣어 깬 날·총 수면 분·합치기·글을 본다. 저장은 sleep_store_test.
import 'package:chaerok/platform.dart';
import 'package:chaerok/sleep.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sleep_fakes.dart';

Map<String, int> byDay(List<Object?> raw) {
  final (sessions, bad) = parseSleepSessions(raw);
  expect(bad, 0);
  return sleepByDay(sessions);
}

void main() {
  group('(변이) 총 수면', () {
    test('23:00~07:00 세션에 AWAKE 02:00~02:30 단계 → 깬 날 450분', () {
      expect(
          byDay([
            session(kst(12, 11, 23), kst(12, 12, 7), stages: [
              [kst(12, 11, 23), kst(12, 12, 2), 4], // LIGHT
              [kst(12, 12, 2), kst(12, 12, 2, 30), 1], // AWAKE
              [kst(12, 12, 2, 30), kst(12, 12, 7), 5], // DEEP
            ]),
          ]),
          {'2026-12-12': 450});
    });

    test('단계 없는 23:30~06:00 → 390분', () {
      expect(byDay([session(kst(12, 11, 23, 30), kst(12, 12, 6))]), {'2026-12-12': 390});
    });

    test('깬 날이 같은 세션 둘(밤 360분 + 낮잠 30분) → 390분', () {
      expect(
          byDay([
            session(kst(12, 12, 0), kst(12, 12, 6)),
            session(kst(12, 12, 14), kst(12, 12, 14, 30)),
          ]),
          {'2026-12-12': 390});
    });

    test('OUT_OF_BED 3·AWAKE_IN_BED 7도 빼고, SLEEPING 2·REM 6·UNKNOWN 0은 그대로 / 세션 밖으로 나간 단계는 잘라 뺀다', () {
      expect(
          byDay([
            session(kst(12, 12, 0), kst(12, 12, 8), stages: [
              [kst(12, 11, 23), kst(12, 12, 0, 10), 7], // 세션 앞 1시간은 자르고 10분만
              [kst(12, 12, 1), kst(12, 12, 1, 20), 3],
              [kst(12, 12, 2), kst(12, 12, 3), 2],
              [kst(12, 12, 3), kst(12, 12, 4), 6],
              [kst(12, 12, 4), kst(12, 12, 5), 0],
            ]),
          ]),
          {'2026-12-12': 480 - 10 - 20});
    });

    test('분 단위 내림 — 59초 남는 세션은 그 59초를 버린다', () {
      final start = kst(12, 12, 0);
      expect(byDay([session(start, start + 90 * 60000 + 59000)]), {'2026-12-12': 90});
    });

    test('하루 합이 1440분을 넘으면(겹친 세션) 1440으로 자르고 자른 날 수를 알린다', () {
      final (sessions, _) = parseSleepSessions([
        session(kst(12, 11, 0, 30), kst(12, 12, 0, 30)), // 1440분, 깬 날 12-12
        session(kst(12, 12, 1), kst(12, 12, 2)), // + 60분
      ]);
      var clipped = 0;
      expect(sleepByDay(sessions, clipped: (k) => clipped = k), {'2026-12-12': maxSleepMinutes});
      expect(clipped, 1);
      final (exact, _) = parseSleepSessions([session(kst(12, 11, 0, 30), kst(12, 12, 0, 30))]);
      expect(sleepByDay(exact, clipped: (k) => clipped = 99), {'2026-12-12': 1440});
      expect(clipped, 1, reason: '딱 1440분이면 자르지 않는다');
    });
  });

  group('(변이) 깬 날', () {
    test('끝이 UTC 12-11 22:30, 오프셋 +09:00이면 2026-12-12', () {
      final end = DateTime.utc(2026, 12, 11, 22, 30).millisecondsSinceEpoch;
      expect(byDay([session(end - 3600000, end)]).keys, ['2026-12-12']);
    });

    test('같은 끝 시각이라도 오프셋 0이면 2026-12-11 — 폰 시간대가 아니라 세션의 끝 오프셋으로 정한다', () {
      final end = DateTime.utc(2026, 12, 11, 22, 30).millisecondsSinceEpoch;
      expect(byDay([session(end - 3600000, end, offset: 0)]).keys, ['2026-12-11']);
    });
  });

  test('형식이 틀린 세션은 빼고 그 수를 돌려준다 — 키 없음·끝이 시작보다 앞·단계 모양 틀림·오프셋 ±64801초', () {
    final ok = session(kst(12, 12, 0), kst(12, 12, 1));
    final (sessions, bad) = parseSleepSessions([
      ok,
      'x',
      {sleepStartKey: 1},
      session(kst(12, 12, 1), kst(12, 12, 0)),
      session(kst(12, 12, 0), kst(12, 12, 1), stages: [
        [1, 2],
      ]),
      session(kst(12, 12, 0), kst(12, 12, 1), offset: 64801),
      session(kst(12, 12, 0), kst(12, 12, 1), offset: -64801),
      session(kst(12, 12, 0), kst(12, 12, 1), offset: 64800),
      session(kst(12, 12, 0), kst(12, 12, 1), offset: -64800),
    ]);
    expect(bad, 6);
    expect(sessions, hasLength(3));
  });

  group('(변이) 합치기', () {
    final from = DateTime(2026, 11, 8); // 12-12 09:00의 '오늘 끝 − 35일'
    final today = DateTime(2026, 12, 12, 9);

    test('sleepReadFrom: 12-12 09:00 → 11-08 0시(오늘 끝 − 35일)', () {
      expect(sleepReadFrom(today), from);
      expect(sleepReadFrom(DateTime(2026, 12, 12, 23, 59)), from);
    });

    test('읽은 범위 안의 날짜는 새 값, 범위 밖·시작 날·세션 없는 날의 저장값은 그대로', () {
      final stored = {'2026-10-01': 400, '2026-11-08': 410, '2026-12-01': 300, '2026-12-02': 380};
      final fresh = {'2026-11-08': 100, '2026-12-01': 420, '2026-12-12': 450, '2026-11-07': 1, '2026-12-13': 2};
      expect(mergeSleep(stored, fresh, from, today), {
        '2026-10-01': 400, // 범위 밖
        '2026-11-08': 410, // 시작 날 — 전날 밤 시작한 세션이 빠졌을 수 있다
        '2026-12-01': 420, // 바뀜
        '2026-12-02': 380, // 세션 없는 날 — 지우지 않는다
        '2026-12-12': 450, // 새 날
      });
      expect(stored['2026-12-01'], 300, reason: '저장값 맵은 고치지 않는다');
    });

    test('값이 모두 같으면 null(쓰기 0)', () {
      expect(mergeSleep({'2026-12-01': 420}, {'2026-12-01': 420}, from, today), isNull);
      expect(mergeSleep({'2026-12-01': 420}, const {}, from, today), isNull);
    });
  });

  test('목표 규칙 — 240~600의 30분 단위', () {
    expect(sleepGoalProblem(240), isNull);
    expect(sleepGoalProblem(600), isNull);
    expect(sleepGoalProblem(210), isNotNull);
    expect(sleepGoalProblem(630), isNotNull);
    expect(sleepGoalProblem(425), isNotNull);
    expect(sleepGoalChoices, hasLength(13));
    expect(sleepGoalChoices.first, 240);
    expect(sleepGoalChoices.last, 600);
  });

  test('글 — 칸 🌙7:12 / 5:40, 길이 7시간 12분·7시간·7시간 30분, 하루 카드 ✓/✗', () {
    expect(sleepCellText(432, 420), '🌙7:12');
    expect(sleepCellText(420, 420), '🌙7:00');
    expect(sleepCellText(340, 420), '5:40');
    expect(sleepDurationText(432), '7시간 12분');
    expect(sleepDurationText(420), '7시간');
    expect(sleepDurationText(450), '7시간 30분');
    expect(sleepDurationText(30), '30분');
    expect(sleepDayText(432, 420), '🌙 수면 7시간 12분 · 목표 7시간 ✓');
    expect(sleepDayText(340, 420), '🌙 수면 5시간 40분 · 목표 7시간 ✗');
  });
}
