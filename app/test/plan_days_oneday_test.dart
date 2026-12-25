// F-105 요일 계획 · F-106 당일 계획(REQUIREMENTS 계획.md 수용 기준). 모양은 사용자 실테스트.
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/plan_dialogs.dart';
import 'package:chaerok/plan_screen.dart';
import 'package:chaerok/plan_settings.dart';
import 'package:chaerok/plan_stats.dart';
import 'package:chaerok/plan_streak.dart';
import 'package:chaerok/plans.dart';
import 'package:chaerok/widget_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'old_plans_file.dart';

// 10월 5~9일 = 월~금, 10·11일 = 토·일, 12일 = 월.
DateTime d(int day) => DateTime(2026, 10, day);

/// 저장 호출만 받아 적는 가짜 — 위젯 테스트의 가짜 시계 안에서는 파일 쓰기가 끝나지 않는다(plans_test 주석).
class _Fake extends PlanStore {
  _Fake(super.dir, {super.now});
  final savedDays = <(String, Set<int>)>[];
  final added = <(String, String, PlanKind)>[];
  final removed = <String>[];
  String? answer;

  @override
  Future<String?> saveDays(String id, Set<int> days, DateTime today) async {
    savedDays.add((id, days));
    return null;
  }

  @override
  Future<String?> addOneDay(DateTime day, String title, PlanKind kind, DateTime today) async {
    added.add((dayKey(day), title, kind));
    return answer;
  }

  @override
  Future<bool> removeOneDay(DateTime day, String id, DateTime today) async {
    removed.add(id);
    return true;
  }
}

void main() {
  late Directory tmp;
  late File file;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_days');
    file = File('${tmp.path}/plans.json');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  PlanStore open([int today = 9]) => PlanStore(tmp, now: () => d(today));
  Map<String, Object?> json() => jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  List<String> titles(PlanStore s, int day) => [for (final i in s.itemsOn(d(day))!) i.title];
  String idOf(PlanStore s, String title) => s.current.firstWhere((i) => i.title == title).id;

  /// 합치기 전 칸 — 평일 운동·독서(DO)·야식(DON'T, 주말에도), 주말 등산 — 5일(월)부터. 첫 저장(saveDays)이 합친다(F-108).
  Future<PlanStore> seed([int today = 9]) async {
    writeOldPlans(file, from: '2026-10-05', weekday: ['운동', '독서'], dont: ['야식'], weekendOnly: ['등산'], onWeekend: ['야식']);
    return open(today);
  }

  /// 손으로 쓴 파일 — 항목 하나에 [item] 키를 더하고, 최상위에 [top]을 더한다.
  void write({String item = '', String top = ''}) => file.writeAsStringSync(
      '{"version":1,"next_id":2,"lists":[{"from":"2026-10-01","items":[{"id":"p1","title":"운동"$item}],"weekend":[]}],'
      '"done":{"2026-10-05":["p1"]}$top}');

  group('F-105 요일', () {
    test('월·수·금만 → 화·목 목록에 없고, 토·일에 보류로도 없다 / 다시 읽어도 같다 / days 키', () async {
      final s = await seed();
      expect(await s.saveDays(idOf(s, '운동'), {5, 1, 3}, d(5)), isNull);
      for (final st in [s, open()]) {
        for (final day in [5, 7, 9, 12]) {
          expect(titles(st, day), contains('운동'), reason: '$day일');
        }
        for (final day in [6, 8, 10, 11]) {
          expect(titles(st, day), isNot(contains('운동')), reason: '$day일');
        }
      }
      final items = ((json()['lists']! as List).last as Map)['items'] as List;
      expect(items.firstWhere((i) => i['title'] == '운동')['days'], [1, 3, 5]);
      expect((items.firstWhere((i) => i['title'] == '야식') as Map).containsKey('days'), isFalse);
    });

    test('토를 고르면 토요일에 보류 없이(목록 순서), 월~금 계획은 보류로도 없다 / 일요일엔 없다', () async {
      final s = await seed(12);
      await s.saveDays(idOf(s, '독서'), {3, 6}, d(5));
      expect(titles(s, 10), ['독서', '야식', '등산']);
      expect(s.heldOn(d(10)), isEmpty);
      expect(await s.toggle(d(10), idOf(s, '독서'), d(12)), isTrue);
      expect(s.summary(d(10), kind: PlanKind.doIt), (1, 2));
      expect(titles(s, 11), ['야식', '등산']);
    });

    test('1.3.0이 쓴 칸(합치기 전 + 토를 고른 평일 계획): 토요일에 보류 없이, 옛 휴일엔 기본 보류', () async {
      writeOldPlans(file, from: '2026-10-05', weekday: ['운동', '독서'], weekendOnly: ['등산']);
      file.writeAsStringSync(file.readAsStringSync().replaceFirst('"title":"독서"', '"title":"독서","days":[3,6]'));
      final s = open();
      expect(titles(s, 10), ['등산', '독서', '운동']);
      expect(s.heldOn(d(10)), {'p1'});
      addOldHolidays(file, ['2026-10-07']);
      expect(open().heldOn(d(7)), {'p1', 'p2'});
    });

    test('옛 휴일(holidays만 있는 파일): 토·일을 고른 것은 나타나고, 그 요일을 고른 나머지는 기본 보류, 안 고른 것은 없다', () async {
      final s = await seed();
      await s.saveDays(idOf(s, '운동'), {3}, d(5));
      await s.saveDays(idOf(s, '독서'), {4}, d(5));
      addOldHolidays(file, ['2026-10-07']); // 수
      final r = open();
      expect(titles(r, 7), ['야식', '등산', '운동']);
      expect(r.heldOn(d(7)), {idOf(r, '운동')});
    });

    test("DON'T도 요일을 따른다 / 주말에만 넣었던 계획도 어느 요일이든 고른다, 1~7 밖은 거부", () async {
      final s = await seed();
      await s.saveDays(idOf(s, '야식'), {1, 7}, d(5));
      expect(titles(s, 10), isNot(contains('야식')));
      expect(titles(s, 11), contains('야식'));
      expect(titles(s, 5), contains('야식'));
      final before = file.readAsStringSync();
      expect(await s.saveDays(idOf(s, '등산'), {0, 6}, d(5)), '고를 수 없는 요일입니다');
      expect(await s.saveDays(idOf(s, '등산'), {6, 8}, d(5)), '고를 수 없는 요일입니다');
      expect(file.readAsStringSync(), before);
      expect(await s.saveDays(idOf(s, '등산'), {1, 6}, d(5)), isNull);
      expect(titles(s, 5), contains('등산'));
      expect(titles(s, 10), contains('등산'));
      expect(titles(s, 11), isNot(contains('등산')));
    });

    test('오늘부터 적용 — 지난 날 목록·체크 그대로', () async {
      final s = await seed();
      final run = idOf(s, '운동');
      await s.toggle(d(6), run, d(8));
      await s.saveDays(run, {1}, d(8));
      expect(titles(s, 6), contains('운동'));
      expect(s.doneOn(d(6)), contains(run));
      expect(titles(s, 8), isNot(contains('운동')));
      expect(json()['lists'], hasLength(2));
    });

    test('일곱 요일 모두 → 매일(키가 빠짐) / 같은 요일 다시 저장은 쓰기 0', () async {
      final s = await seed();
      final run = idOf(s, '운동');
      await s.saveDays(run, {1}, d(5));
      file.setLastModifiedSync(DateTime(2020));
      await s.saveDays(run, {1}, d(5));
      expect(file.lastModifiedSync(), DateTime(2020));
      await s.saveDays(run, {7, 1, 2, 3, 4, 5, 6}, d(5));
      expect(open().current.firstWhere((i) => i.id == run).days, isNull);
      for (final day in [6, 10, 11]) {
        expect(titles(s, day), contains('운동'));
      }
      expect(s.heldOn(d(10)), isEmpty);
    });

    test('이름·순서를 바꿔도 요일은 그대로', () async {
      final s = await seed();
      final run = idOf(s, '운동');
      await s.saveDays(run, {1, 6}, d(5));
      await s.saveItems([(idOf(s, '독서'), '독서', PlanKind.doIt), (run, '달리기', PlanKind.doIt), (idOf(s, '야식'), '야식', PlanKind.dont)], d(6));
      expect(open().current.firstWhere((i) => i.id == run).days, [1, 6]);
    });

    test('빈 요일·목록에 없는 id·깨진 파일은 거부, 파일 그대로', () async {
      final s = await seed();
      final before = file.readAsStringSync();
      expect(await s.saveDays(idOf(s, '운동'), {}, d(5)), '요일을 하나 이상 고르세요');
      expect(await s.saveDays('p99', {1}, d(5)), isNotNull);
      expect(file.readAsStringSync(), before);
      file.writeAsStringSync('{깨짐');
      expect(await open().saveDays('p1', {1}, d(5)), isNotNull);
      expect(file.readAsStringSync(), '{깨짐');
    });

    test('days 키가 없는 옛 파일 → 그대로', () {
      write();
      final s = open();
      expect(s.broken, isFalse);
      expect(s.current.single.days, isNull);
      expect(s.summary(d(5)), (1, 1));
    });

    for (final bad in ['[]', '[0]', '[8]', '[1,1]', '["월"]', '3']) {
      test('days가 $bad 이면 깨진 파일 — 체크 거부, 파일 그대로', () async {
        write(item: ',"days":$bad');
        final before = file.readAsStringSync();
        final s = open();
        expect(s.broken, isTrue);
        expect(await s.toggle(d(5), 'p1', d(5)), isFalse);
        expect(file.readAsStringSync(), before);
      });
    }

    test("연속·통계: 안 나타나는 날은 건너뛴다 / 1회 놓침 글은 '지난번 놓침'(화면·위젯)", () async {
      final s = await seed(12);
      final run = idOf(s, '운동');
      await s.saveDays(run, {1, 3, 5}, d(5));
      for (final day in [5, 7]) {
        await s.toggle(d(day), run, d(12));
      }
      expect(planStreaks(s, d(7)).today[run]!.streak, 2);
      final st = planStats(s, d(5), d(11), d(12)).current.firstWhere((x) => x.item.id == run);
      expect((st.done, st.due, st.held), (2, 3, 0));
      expect(planStreaks(s, d(12)).today[run]!.misses, 1); // 9일(금) 놓침
      expect(missedOnceLabel(s.current.firstWhere((i) => i.id == run)), '지난번 놓침');
      final rows = widgetSummary(s, d(12))['items']! as List<Map<String, Object?>>;
      expect(rows.firstWhere((r) => r['title'] == '운동')['note'], '지난번 놓침');
      expect(rows.firstWhere((r) => r['title'] == '독서')['note'], isNot('지난번 놓침'));
    });

    test("글자 단추 — 안 고름 = '매일', 고름은 일요일부터", () {
      expect(daysLabel(const PlanItem('p', 'a')), '매일');
      expect(daysLabel(const PlanItem('p', 'a', PlanKind.doIt, true, [1, 3, 7])), '주 3회 · 일 월 수');
    });

    testWidgets('설정: 글자 단추 → 요일 창(모두 골라짐 + 안내) → 화·목 빼고 저장 / 모두 빼면 저장 꺼짐 / 고른 계획은 고른 요일로 열림', (t) async {
      write();
      final s = _Fake(tmp);
      await t.pumpWidget(MaterialApp(home: PlanEditScreen(store: s, now: () => d(9))));
      expect(find.text('매일'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('plan-days-p1')));
      await t.pumpAndSettle();
      expect(find.text('요일을 고르면 해당 요일만 나타납니다'), findsOneWidget);
      for (final n in [2, 4]) {
        await t.tap(find.byKey(ValueKey('day-$n')));
      }
      await t.pump();
      await t.tap(find.byKey(const ValueKey('days-save')));
      await t.pumpAndSettle();
      expect(s.savedDays.single.$1, 'p1');
      expect(s.savedDays.single.$2, {1, 3, 5, 6, 7});

      await t.tap(find.byKey(const ValueKey('plan-days-p1')));
      await t.pumpAndSettle();
      for (final n in [1, 2, 3, 4, 5, 6, 7]) {
        await t.tap(find.byKey(ValueKey('day-$n')));
      }
      await t.pump();
      expect(t.widget<FilledButton>(find.byKey(const ValueKey('days-save'))).onPressed, isNull);

      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      const saturday = PlanItem('p2', '등산', PlanKind.doIt, false, [6]);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: DaysDialog(item: saturday))));
      await t.tap(find.byKey(const ValueKey('day-6'))); // 하나뿐이라 빼면 0개
      await t.pump();
      expect(find.text('요일을 하나 이상 고르세요'), findsOneWidget);
      expect(find.byKey(const ValueKey('day-1')), findsOneWidget);
    });
  });

  group('F-106 당일 계획', () {
    test('오늘에만 나타난다(하는 항목 뒤) — 어제·내일엔 없음 / 다시 읽어도 / oneday 키', () async {
      final s = await seed();
      expect(await s.addOneDay(d(9), '  치과 ', PlanKind.doIt, d(9)), isNull);
      for (final st in [s, open()]) {
        expect(titles(st, 9), ['운동', '독서', '야식', '치과']);
        expect(titles(st, 8), isNot(contains('치과')));
        expect(titles(st, 12), isNot(contains('치과')));
      }
      expect((json()['oneday']! as Map).keys, ['2026-10-09']);
      expect(json()['lists'], hasLength(1), reason: '목록 이력은 그대로');
      expect(s.current.map((i) => i.title), isNot(contains('치과')));
    });

    test('체크·보류가 되고 달력·위젯 숫자에 든다 / 쉬는 날엔 보류 앞, 보류 아님', () async {
      final s = await seed(10);
      await s.addOneDay(d(10), '치과', PlanKind.doIt, d(10));
      expect(titles(s, 10), ['등산', '야식', '치과', '운동', '독서']);
      final id = s.itemsOn(d(10))!.firstWhere((i) => i.title == '치과').id;
      expect(s.heldOn(d(10)), isNot(contains(id)));
      expect(await s.toggle(d(10), id, d(10)), isTrue);
      expect(open(10).summary(d(10), kind: PlanKind.doIt), (1, 2));
      expect((widgetSummary(s, d(10))['do']! as Map)['label'], '1/2');
      await s.toggleHold(d(10), id, d(10));
      expect(s.summary(d(10), kind: PlanKind.doIt), (0, 1));
    });

    test("DON'T는 기본 지킴 — 누르면 어김", () async {
      final s = await seed();
      await s.adoptDontDefault(d(5));
      await s.addOneDay(d(9), '커피', PlanKind.dont, d(9));
      final id = s.itemsOn(d(9))!.firstWhere((i) => i.title == '커피').id;
      expect(s.doneOn(d(9)), contains(id));
      await s.toggle(d(9), id, d(9));
      expect(s.doneOn(d(9)), isNot(contains(id)));
    });

    test('통계(지금·지운 항목·합계)와 연속·두 번 놓친 날에 안 든다', () async {
      final s = await seed();
      final before = planStats(s, d(5), d(9), d(9));
      await s.addOneDay(d(9), '치과', PlanKind.doIt, d(9));
      final id = s.itemsOn(d(9))!.firstWhere((i) => i.title == '치과').id;
      final after = planStats(s, d(5), d(9), d(9));
      expect(after.removed, isEmpty);
      expect(after.total(PlanKind.doIt), before.total(PlanKind.doIt));
      expect(planStreaks(s, d(9)).today.containsKey(id), isFalse);
      expect(planBestStreaks(s, d(5), d(9), d(9)).containsKey(id), isFalse);
    });

    test('오늘이 아닌 날·빈 이름·41자·같은 이름은 거부, 파일 그대로 / 40자는 된다', () async {
      final s = await seed();
      final before = file.readAsStringSync();
      expect(await s.addOneDay(d(8), '치과', PlanKind.doIt, d(9)), '당일 계획은 오늘에만 넣을 수 있습니다');
      expect(await s.addOneDay(d(10), '치과', PlanKind.doIt, d(9)), isNotNull);
      expect(await s.addOneDay(d(9), '  ', PlanKind.doIt, d(9)), isNotNull);
      expect(await s.addOneDay(d(9), 'ㄱ' * 41, PlanKind.doIt, d(9)), isNotNull);
      expect(await s.addOneDay(d(9), '운 동', PlanKind.dont, d(9)), '같은 이름이 있습니다');
      expect(file.readAsStringSync(), before);
      expect(await s.addOneDay(d(9), 'ㄱ' * 40, PlanKind.doIt, d(9)), isNull);
    });

    test('하루 10개까지 — 10번째는 되고 11번째는 거부', () async {
      final s = await seed();
      for (var k = 1; k <= 10; k++) {
        expect(await s.addOneDay(d(9), '일$k', PlanKind.doIt, d(9)), isNull, reason: '$k번째');
      }
      final before = file.readAsStringSync();
      expect(await s.addOneDay(d(9), '일11', PlanKind.doIt, d(9)), '당일 계획은 하루 10개까지');
      expect(file.readAsStringSync(), before);
    });

    test('지우기는 오늘 것만 — 마지막을 지우면 키가 없다 / 지난 날·평소 계획은 거부(쓰기 0)', () async {
      final s = await seed();
      await s.addOneDay(d(9), '치과', PlanKind.doIt, d(9));
      final id = s.itemsOn(d(9))!.firstWhere((i) => i.title == '치과').id;
      final before = file.readAsStringSync();
      expect(await s.removeOneDay(d(9), id, d(10)), isFalse);
      expect(await s.removeOneDay(d(9), idOf(s, '운동'), d(9)), isFalse);
      expect(file.readAsStringSync(), before);
      expect(await s.removeOneDay(d(9), id, d(9)), isTrue);
      expect(json().containsKey('oneday'), isFalse);
      expect(titles(s, 9), isNot(contains('치과')));
    });

    test('평소 계획이 하나도 없어도 된다 / 그 뒤 새 계획과 번호가 겹치지 않는다', () async {
      final s = open();
      await s.addOneDay(d(9), '치과', PlanKind.doIt, d(9));
      expect(titles(open(), 9), ['치과']);
      expect(open().itemsOn(d(8)), isNull);
      final again = open();
      await again.saveList([(null, '운동')], d(9));
      final ids = [for (final i in again.itemsOn(d(9))!) i.id];
      expect(ids.toSet(), hasLength(2));
    });

    for (final bad in ['[]', '{"2026-10-09":{}}', '{"2026-10-09":[{"id":"p9"}]}', '{"2026-10-09":["p9"]}']) {
      test('oneday가 $bad 이면 깨진 파일 — 저장·체크 거부, 파일 그대로', () async {
        write(top: ',"oneday":$bad');
        final before = file.readAsStringSync();
        final s = open();
        expect(s.broken, isTrue);
        expect(await s.addOneDay(d(9), '치과', PlanKind.doIt, d(9)), isNotNull);
        expect(await s.toggle(d(5), 'p1', d(5)), isFalse);
        expect(file.readAsStringSync(), before);
      });
    }

    testWidgets("화면: 오늘에만 단추 → 창에서 DON'T로 추가 / 거부 이유면 창·글 그대로 / 오늘 것만 ✕", (t) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      write(top: ',"oneday":{"2026-10-08":[{"id":"p8","title":"어제일"}],"2026-10-09":[{"id":"p9","title":"치과"}]}');
      final s = _Fake(tmp, now: () => d(9))..answer = '같은 이름이 있습니다';
      await t.pumpWidget(MaterialApp(
          home: PlanScreen(store: s, now: () => d(9), takeFocusToday: () async => false)));
      await t.pump();
      expect(find.text('오늘만'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('oneday-add')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('oneday-dont')));
      await t.enterText(find.byKey(const ValueKey('oneday-field')), '커피');
      await t.tap(find.byKey(const ValueKey('oneday-save')));
      await t.pumpAndSettle();
      expect(s.added, [('2026-10-09', '커피', PlanKind.dont)]);
      expect(find.text('같은 이름이 있습니다'), findsOneWidget);
      expect(find.text('커피'), findsOneWidget);
      s.answer = null;
      await t.tap(find.byKey(const ValueKey('oneday-save')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('oneday-field')), findsNothing);

      await t.tap(find.byKey(const ValueKey('oneday-remove-p9')));
      await t.pump();
      expect(s.removed, ['p9']);

      await t.tap(find.text('8').first);
      await t.pump();
      expect(find.text('어제일'), findsOneWidget);
      expect(find.text('이날만'), findsOneWidget);
      expect(find.byKey(const ValueKey('oneday-add')), findsNothing);
      expect(find.byKey(const ValueKey('oneday-remove-p8')), findsNothing);
    });
  });
}
