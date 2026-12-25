// F-108(2026-12-01)로 합치기 전, 평일·주말이 나뉜 plans.json을 만든다 — 앱이 더는 이런 칸을 쓰지 않지만
// 사용자 폰의 지난 날이 이 모양이라 읽는 규칙(쉬는 날 기본 보류)을 계속 건다. 번호는 p1부터 평일 → 주말 전용 순서.
import 'dart:convert';
import 'dart:io';

/// [weekday]·[dont]·[weekendOnly] = 이름들, [onWeekend] = 주말 계획에도 든 평일 계획 이름(주말 전용 뒤에 선다).
void writeOldPlans(
  File file, {
  required String from,
  List<String> weekday = const [],
  List<String> dont = const [],
  List<String> weekendOnly = const [],
  List<String> onWeekend = const [],
  bool dontRest = true,
}) {
  final titles = [...weekday, ...dont, ...weekendOnly];
  String id(String title) => 'p${titles.indexOf(title) + 1}';
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(jsonEncode({
    'version': 1,
    'next_id': titles.length + 1,
    'lists': [
      {
        'from': from,
        'items': [
          for (final t in titles)
            {
              'id': id(t),
              'title': t,
              'kind': dont.contains(t) ? 'dont' : 'do',
              if (weekendOnly.contains(t)) 'weekday': false,
            },
        ],
        'weekend': [for (final t in [...weekendOnly, ...onWeekend]) id(t)],
      },
    ],
    'done': <String, Object>{},
    if (dontRest) 'dont_rest_from': from,
  }));
}

/// 2026-12-25 전 앱이 휴일로 지정한 파일로 만든다 — [file]의 `holidays`에만 [days](`yyyy-mm-dd`)를 적는다(`holidays_do_held` 없음).
void addOldHolidays(File file, List<String> days) {
  final j = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  file.writeAsStringSync(jsonEncode({...j, 'holidays': days}));
}
