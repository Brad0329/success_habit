/// F-112·F-113 AI에 보내는 기록 요약 글 — 코드가 만든다(사용자가 고치지 않는다). 숫자는 화면과 같은 셈을 그대로 부른다:
/// 하루 = [PlanStore.summary]·doneOn·heldOn(계획 화면 묶음 머리·달력 칸과 같음), 기간 = [planStats]·[planBestStreaks](통계 화면과 같음).
library;

import 'plan_stats.dart';
import 'plan_streak.dart';
import 'plans.dart';
import 'weekday.dart';

String _kindLabel(PlanKind k) => k == PlanKind.dont ? "DON'T" : 'DO';

/// 하루 요약 — 날짜·요일 / 정체성 / DO·DON'T 줄마다 상태 / 합계 / 🔥 연속(오늘만) / 하루 평가. 당일 계획도 그날 목록이라 들어간다.
String daySummary(PlanStore s, DateTime day, DateTime today) {
  final items = s.itemsOn(day) ?? const <PlanItem>[];
  final done = s.doneOn(day);
  final held = s.heldOn(day);
  final out = <String>['날짜: ${dayKey(day)} (${weekdayKo(day)})'];
  if (s.identities.isNotEmpty) out.add('나는 이런 사람: ${s.identities.join(' / ')}');
  final kinds = [for (final k in PlanKind.values) if (items.any((i) => i.kind == k)) k];
  if (kinds.isEmpty) out.add('이날은 계획이 없음');
  for (final k in kinds) {
    out.add(_kindLabel(k));
    for (final i in items.where((i) => i.kind == k)) {
      final state = held.contains(i.id)
          ? '보류'
          : done.contains(i.id)
              ? (k == PlanKind.dont ? '지킴' : '한 것')
              : (k == PlanKind.dont ? '어김' : '안 한 것');
      out.add('- ${i.title}: $state${s.isOneDay(day, i.id) ? ' (당일 계획)' : ''}');
    }
  }
  if (kinds.isNotEmpty) {
    out.add('합계: ${[for (final k in kinds) '${_kindLabel(k)} ${s.summary(day, kind: k)!.$1}/${s.summary(day, kind: k)!.$2}'].join(' · ')}');
  }
  if (dayKey(day) == dayKey(today)) {
    final streaks = planStreaks(s, today).today;
    final fire = [
      for (final i in items)
        if ((streaks[i.id]?.streak ?? 0) > 0) '${i.title} ${streaks[i.id]!.streak}일',
    ];
    if (fire.isNotEmpty) out.add('🔥 연속: ${fire.join(' · ')}');
  }
  final review = s.reviewOn(day);
  out.add(review == null ? '하루 평가 없음' : '하루 평가: $review');
  return out.join('\n');
}

String _rate(PlanStat st) => st.rate == null ? '—' : '${ratePct(st.rate!)}%';

String _statLine(PlanStat st, Map<String, int> best) =>
    '- ${st.item.title}: ${st.done} / ${st.due}일 · ${_rate(st)} · 보류 ${st.held}일 · 최장 연속 ${best[st.item.id] ?? 0}일';

/// 기간 요약 — 기간 / 묶음 합계 / 항목마다 `성공 / 해야 한 날 · 비율 · 보류 · 최장 연속` / 지운 항목. 검색어와 상관없이 기간 전체.
String periodSummary(PlanStore s, DateTime from, DateTime to, DateTime today) {
  final st = planStats(s, from, to, today);
  final best = planBestStreaks(s, from, to, today);
  final all = [...st.current, ...st.removed];
  final kinds = [for (final k in PlanKind.values) if (all.any((x) => x.item.kind == k)) k];
  String pct((int, int) v) => v.$2 == 0 ? '—' : '${ratePct(v.$1 / v.$2)}%';
  final out = <String>[
    '기간: ${dayKey(st.from)} ~ ${dayKey(st.to)} (${st.days}일)',
    '합계: ${[for (final k in kinds) '${_kindLabel(k)} ${st.total(k).$1}/${st.total(k).$2} (${pct(st.total(k))})'].join(' · ')}',
  ];
  for (final k in kinds) {
    final rows = [for (final x in st.current) if (x.item.kind == k) x];
    if (rows.isEmpty) continue;
    out.add(_kindLabel(k));
    out.addAll([for (final x in rows) _statLine(x, best)]);
  }
  if (st.removed.isNotEmpty) {
    out.add('지운 항목');
    out.addAll([for (final x in st.removed) '${_statLine(x, best)} (${_kindLabel(x.item.kind)})']);
  }
  return out.join('\n');
}
