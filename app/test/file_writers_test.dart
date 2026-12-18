// 앱이 파일을 쓰는 곳 등록부 — 새 쓰기 지점이 생기면 여기서 실패한다(기존판 debt-audit 2026-11-04 R1).
//
// 왜: 기존판에서 '두 쓰기 주체가 같은 상태 파일을 고침'이 3번 났고 문서로는 안 막혔다. 이 앱은 쓰는 주체가 메인 화면 엔진
// 하나다(공유 엔진·백그라운드 작업은 M채록으로 갈라졌다, 2026-11-21). 홈 화면 위젯(`PlanWidget.kt`, F-102 2026-11-26)과
// F-114 알람 수신기(`AlarmReceiver.kt`, 2026-12-07)는 실행 주체지만 각각 `widget/today.json`·`alarm/weekly.json`을 읽기만 한다
// (쓰는 주체 아님 — Kotlin은 이 검사가 훑지 않는다). F-115 타이머 수신기(`TimerReceiver.kt`, 2026-12-08)는 `timer/running.json`을
// 쓰지만 그 파일은 Kotlin만 읽고 쓴다(Dart는 채널 `timerState`로만 본다 — 쓰는 주체 하나). 쓰는 주체가 늘면 쓰기 지점마다 "누가 쓰나"를 정해 적고,
// 둘 이상이 쓰면 그 경합을 재현하는 테스트 이름을 적는다.
//
// 새 쓰기를 넣었으면: 그 파일을 누가 쓰는지 정해 아래에 적는다.
// 'multi'면 동시에 쓸 때를 재현하는 테스트(실패를 먼저 본 것)의 이름을 적는다.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 직접 쓰기 + 바꿔치기 도우미(`atomic_file.dart`) 부르기. 도우미 파일 자체는 쓰는 주체가 아니라 뺀다.
final _writeCall = RegExp(r'\.(writeAsString|writeAsBytes)(Sync)?\(|\bwriteAtomic(Sync)?\(');
const _helper = 'atomic_file.dart';

/// lib 파일 → (쓰기 호출 수, 쓰는 주체, 근거).
/// 쓰는 주체: ui = 메인 화면 엔진만 / multi = 둘 이상.
const registry = <String, (int, String, String)>{
  'ai_comments.dart': (1, 'ui', 'F-112 하루 AI 코멘트(plans/ai_comments.json) — 계획 화면만'),
  'ai_settings.dart': (1, 'ui', 'F-111 AI 설정 값(settings/*.txt) — 설정 화면만'),
  'alarm_schedule.dart': (1, 'ui', 'F-114 산출물 alarm/weekly.json — 앱만 쓰고 알람 수신기(Kotlin)는 읽기만 한다'),
  'alarm_settings.dart': (1, 'ui', 'F-114 알림 세팅(settings/alarms.json) — 설정의 알림 세팅 화면·오늘 화면 알림켜기만'),
  'chat_dot.dart': (1, 'ui', 'F-118 산출물 widget/chat_dot.txt(위젯 빨간 점) — 앱만 쓰고 지우며 위젯(Kotlin)은 있는지만 본다'),
  'chat_local.dart': (1, 'ui', 'F-117 채팅 폰 쪽 값(settings/chat_room·chat_name·chat_read.txt) — 채팅 화면만. 메시지는 서버(Firestore)에 쓴다(폰 파일 아님)'),
  'log.dart': (1, 'ui', '덧붙이기(append)만 — 줄이 섞일 뿐 내용을 덮지 않는다'),
  'plans.dart': (1, 'ui', 'F-016 계획 화면·설정 편집 화면만'),
  'sleep_store.dart': (2, 'ui', 'F-116 수면 사본(plans/sleep.json — 앱이 앞에 있을 때 헬스 커넥트에서 읽은 값)·수면 목표(settings/sleep_goal.txt — 설정 화면만). 한 저장소 안에서 읽기는 줄 세워 하나씩'),
  'timer_settings.dart': (1, 'ui', 'F-115 타이머 목록(settings/timers.json) — 설정의 타이머 만들기 화면만. 도는 타이머 timer/running.json은 Kotlin TimerReceiver만 쓴다(Dart는 안 씀)'),
  'widget_summary.dart': (1, 'ui', 'F-102 위젯 요약 — 앱만 쓰고 위젯(Kotlin)은 읽기만 한다'),
};

void main() {
  test('파일을 쓰는 lib 파일과 호출 수가 등록부와 같다', () {
    final found = <String, int>{};
    for (final f in Directory('lib').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final n = _writeCall.allMatches(f.readAsStringSync()).length;
      final name = f.uri.pathSegments.last;
      if (n > 0 && name != _helper) found[name] = n;
    }
    // 정규식이 비어 '통과'하지 않게 건수를 건다.
    expect(found.length, greaterThanOrEqualTo(2));
    expect(found, {for (final e in registry.entries) e.key: e.value.$1},
        reason: '새 파일 쓰기가 생겼거나 사라졌다 — 누가 쓰는지 정해 registry에 적을 것(머리말)');
  });

  test("'multi'인 곳은 근거에 경합 테스트·선점·덧붙이기 중 하나를 적었다", () {
    for (final e in registry.entries.where((e) => e.value.$2 == 'multi')) {
      expect(e.value.$3, contains(RegExp(r'append|_test|선점')), reason: e.key);
    }
  });
}
