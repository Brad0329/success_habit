// F-114 한 주의 울릴 시각 계산(Dart 하나 — Kotlin은 고르기만). 수용 기준 '(변이) 주간 시각'.
import 'package:chaerok/alarm_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

Alarm a(List<int> days, int start, int end, int every, {bool on = true}) =>
    Alarm(on: on, days: days, start: start, end: end, every: every);

void main() {
  group('(변이) 주간 시각', () {
    test('월·수 09:00~10:00 30분 → 월·수 각 [540, 570, 600](끝 포함), 고르지 않은 요일은 빈 목록', () {
      final w = weeklyTimes(enabled: true, alarms: [a([1, 3], 540, 600, 30)]);
      expect(w, {
        '1': [540, 570, 600],
        '2': <int>[],
        '3': [540, 570, 600],
        '4': <int>[],
        '5': <int>[],
        '6': <int>[],
        '7': <int>[],
      });
    });

    test('09:00~09:50 30분 → [540, 570](끝을 넘는 600은 빠짐)', () {
      expect(weeklyTimes(enabled: true, alarms: [a([2], 540, 590, 30)])['2'], [540, 570]);
    });

    test('꺼진 묶음은 빠지고, 두 묶음이 같은 시각이면 하나(오름차순)', () {
      final w = weeklyTimes(enabled: true, alarms: [
        a([1], 540, 600, 30),
        a([1], 570, 630, 60), // 570·630 — 570은 겹침
        a([1, 7], 480, 490, 5, on: false),
      ]);
      expect(w['1'], [540, 570, 600, 630]);
      expect(w['7'], isEmpty);
    });

    test('전체가 꺼지면 켜진 묶음이 있어도 모든 요일 빈 목록', () {
      final w = weeklyTimes(enabled: false, alarms: [a([1, 2, 3, 4, 5, 6, 7], 540, 600, 30)]);
      expect(w.keys, ['1', '2', '3', '4', '5', '6', '7']);
      expect(w.values.every((v) => v.isEmpty), isTrue);
    });
  });

  test('hhmm — 한 자리 시·분도 두 자리', () {
    expect(hhmm(0), '00:00');
    expect(hhmm(9 * 60 + 5), '09:05');
    expect(hhmm(23 * 60 + 59), '23:59');
  });
}
