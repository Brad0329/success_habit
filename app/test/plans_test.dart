// F-016 계획관리 — 목록 이력·체크·집계·검증(REQUIREMENTS F-016 수용 기준). 모양은 사용자 실테스트.
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/log.dart';
import 'package:chaerok/plan_settings.dart';
import 'package:chaerok/plans.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'old_plans_file.dart';

// 10월 5~9·12~16·20일 = 평일 — 아래 F-016~F-026 테스트는 평일 규칙을 본다. 주말·휴일(F-031)은 '평일·주말' 묶음이 11월 날짜로 따로 건다.
DateTime d(int day) => DateTime(2026, 10, day);

/// 저장 호출만 받아 적는 가짜 — 위젯 테스트의 가짜 시계 안에서는 파일 쓰기가 끝나지 않는다('이름 바꾸기 창' 주석).
class _Capture extends PlanStore {
  _Capture(super.dir);
  final saved = <List<(String?, String, PlanKind)>>[];

  @override
  Future<String?> saveItems(List<(String?, String, PlanKind)> rows, DateTime today) async {
    saved.add(rows);
    return null;
  }

  // F-039 — 메모리에만(빈 칸 버림은 실제 저장소 규칙과 같게).
  var ids = <String>[];
  final savedIds = <List<String>>[];

  @override
  List<String> get identities => ids;

  @override
  Future<String?> saveIdentities(List<String> texts) async {
    savedIds.add(texts);
    ids = [for (final t in texts) if (t.trim().isNotEmpty) t.trim()];
    return null;
  }

  // F-103 — 링크도 메모리에만, 저장 호출을 받아 적는다.
  // F-103 테스트만 목록을 고정한다(null이면 실제 저장소 그대로 — 다른 테스트 영향 0).
  List<PlanItem>? fixed;

  @override
  List<PlanItem> get current => fixed ?? super.current;
  final videos = <String, String>{};
  final savedVideos = <(String, String)>[];

  @override
  String? videoOf(String id) => videos[id];

  @override
  Future<String?> saveVideo(String id, String url) async {
    savedVideos.add((id, url));
    if (url.trim().isEmpty) {
      videos.remove(id);
    } else {
      videos[id] = url.trim();
    }
    return null;
  }
}

void main() {
  late Directory tmp;
  late File file;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_plans');
    file = File('${tmp.path}/plans.json');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  PlanStore open() => PlanStore(tmp);
  List<String> titles(List<PlanItem>? xs) => [for (final x in xs!) x.title];
  String idOf(PlanStore s, DateTime day, String title) => s.itemsOn(day)!.firstWhere((i) => i.title == title).id;

  test('첫 저장: 이력 1개, 그날 목록 2개, 전날은 계획 없음', () async {
    final s = open();
    expect(await s.saveList([(null, '운동'), (null, '독서')], d(8)), isNull);
    expect(titles(s.itemsOn(d(8))), ['운동', '독서']);
    expect(s.itemsOn(d(7)), isNull);
    expect(s.summary(d(7)), isNull);
    expect(file.readAsStringSync(), contains('"from":"2026-10-08"'));
    expect(RegExp('"from"').allMatches(file.readAsStringSync()).length, 1);
  });

  test('같은 날 다시 바꾸면 이력이 늘지 않는다 / 그대로면 파일 쓰기 0', () async {
    final s = open();
    await s.saveList([(null, '운동')], d(8));
    final id = s.current.single.id;
    await s.saveList([(id, '운동'), (null, '독서')], d(8));
    expect(RegExp('"from"').allMatches(file.readAsStringSync()).length, 1);
    expect(titles(open().itemsOn(d(8))), ['운동', '독서']);
    file.deleteSync();
    expect(await s.saveList([for (final i in s.current) (i.id, i.title)], d(8)), isNull);
    expect(file.existsSync(), isFalse);
  });

  test('지난 날 그대로: 목록을 바꿔도 지난 날의 목록·체크는 남는다', () async {
    final s = open();
    await s.saveList([(null, '운동'), (null, '독서')], d(5));
    expect(await s.toggle(d(6), idOf(s, d(6), '독서'), d(6)), isTrue);
    final run = idOf(s, d(8), '운동');
    await s.saveList([(run, '운동'), (null, '일기')], d(8));
    final r = open();
    expect(titles(r.itemsOn(d(6))), ['운동', '독서']);
    expect(r.summary(d(6)), (1, 2));
    expect(titles(r.itemsOn(d(8))), ['운동', '일기']);
    expect(titles(r.itemsOn(d(20))), ['운동', '일기']);
  });

  test('순서 바꾸기: 다시 열어도 새 순서, 오늘 체크 유지, 지난 날은 옛 순서', () async {
    final s = open();
    await s.saveList([(null, '운동'), (null, '독서'), (null, '일기')], d(5));
    final today = s.current;
    expect(await s.toggle(d(8), today[2].id, d(8)), isTrue);
    await s.saveList([for (final i in [today[2], today[0], today[1]]) (i.id, i.title)], d(8));
    final r = open();
    expect(titles(r.itemsOn(d(8))), ['일기', '운동', '독서']);
    expect(r.doneOn(d(8)), {today[2].id});
    expect(titles(r.itemsOn(d(6))), ['운동', '독서', '일기']);
  });

  test('이름 바꾸기: 오늘 체크 유지, 지난 날은 옛 이름', () async {
    final s = open();
    await s.saveList([(null, '운동')], d(7));
    final id = s.current.single.id;
    await s.toggle(d(8), id, d(8));
    await s.saveList([(id, '운동 30분')], d(8));
    expect(s.doneOn(d(8)), {id});
    expect(titles(s.itemsOn(d(8))), ['운동 30분']);
    expect(titles(s.itemsOn(d(7))), ['운동']);
  });

  test('오늘 지운 항목의 오늘 체크는 집계에서 빠진다', () async {
    final s = open();
    await s.saveList([(null, '운동'), (null, '독서')], d(8));
    final run = idOf(s, d(8), '운동');
    await s.toggle(d(8), idOf(s, d(8), '독서'), d(8));
    await s.saveList([(run, '운동')], d(8));
    expect(s.summary(d(8)), (0, 1));
    expect(s.doneOn(d(8)), isEmpty);
  });

  test('체크·해제: 다시 읽어도 체크, 다시 누르면 해제', () async {
    final s = open();
    await s.saveList([(null, '운동')], d(8));
    final id = s.current.single.id;
    expect(await s.toggle(d(8), id, d(8)), isTrue);
    expect(open().doneOn(d(8)), {id});
    expect(await s.toggle(d(8), id, d(8)), isTrue);
    expect(open().doneOn(d(8)), isEmpty);
  });

  test('미래·계획 없는 날·목록에 없는 id 체크는 거부, 쓰기 0', () async {
    final s = open();
    await s.saveList([(null, '운동')], d(8));
    final id = s.current.single.id;
    file.deleteSync();
    expect(await s.toggle(d(9), id, d(8)), isFalse);
    expect(await s.toggle(d(7), id, d(8)), isFalse);
    expect(await s.toggle(d(8), 'p999', d(8)), isFalse);
    expect(file.existsSync(), isFalse);
    expect(await s.toggle(d(8), id, d(8)), isTrue); // 오늘은 된다(위 거부가 늘 거부라서 통과한 게 아님)
  });

  test('달력 집계: 날짜별 (한 수, 전체), 계획 없는 날 null', () async {
    final s = open();
    await s.saveList([(null, '운동'), (null, '독서')], d(5));
    await s.toggle(d(6), idOf(s, d(6), '운동'), d(8));
    expect(s.summary(d(6)), (1, 2));
    expect(s.summary(d(7)), (0, 2));
    expect(s.summary(d(4)), isNull);
  });

  test('검증: 빈 이름·31개·41자·같은 이름은 거부, 파일은 그대로', () async {
    final s = open();
    await s.saveList([(null, '운동')], d(8));
    final before = file.readAsStringSync();
    expect(await s.saveList([(null, '   ')], d(8)), isNotNull);
    expect(await s.saveList([for (var k = 0; k < 31; k++) (null, '계획$k')], d(8)), contains('30'));
    expect(await s.saveList([(null, '가' * 41)], d(8)), contains('40'));
    expect(await s.saveList([(null, '운 동'), (null, '운동')], d(8)), isNotNull);
    expect(file.readAsStringSync(), before);
    expect(await s.saveList([for (var k = 0; k < 30; k++) (null, '계획$k')], d(8)), isNull);
    expect(await s.saveList([(null, '가' * 40)], d(8)), isNull);
  });

  // 2026-11-08 실기기: 이름 바꾸기 창에서 '취소' → 빨간 화면(창이 닫히는 중에 이미 버린 입력 칸 컨트롤러를 씀).
  // 바꾸기(저장)는 위 '이름 바꾸기' 테스트가 저장소에서 건다 — 위젯 테스트의 가짜 시계 안에서 시작한 파일 쓰기는
  // 끝나지 않아 폴더를 잠근다(2026-11-08 시도). 그래서 여기는 창 닫기만 본다.
  testWidgets('이름 바꾸기 창: 취소해도 오류 없이 닫히고 그대로(두 번 열어도)', (t) async {
    final s = PlanStore(tmp);
    await t.runAsync(() => s.saveList([(null, '운동')], d(8)));
    await t.pumpWidget(MaterialApp(home: PlanEditScreen(store: s, now: () => d(8))));
    for (var k = 0; k < 2; k++) {
      await t.tap(find.byTooltip('이름 바꾸기'));
      await t.pumpAndSettle();
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '바꿀까');
      await t.tap(find.text('취소'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    }
    expect(s.current.single.title, '운동');
  });

  test('깨진 파일: 저장·체크 거부, 파일 덮어쓰기 0', () async {
    file.writeAsStringSync('{깨짐');
    final s = open();
    expect(s.broken, isTrue);
    expect(await s.saveList([(null, '운동')], d(8)), isNotNull);
    expect(await s.toggle(d(8), 'p1', d(8)), isFalse);
    expect(file.readAsStringSync(), '{깨짐');
  });

  // ---- F-025 보류 ------------------------------------------------------------------
  group('보류', () {
    test('보류 + 체크 → (1, 2), 새로 읽어도 같음 / 해제 → (1, 3)', () async {
      final s = open();
      await s.saveList([(null, '운동'), (null, '독서'), (null, '회사')], d(15));
      expect(await s.toggleHold(d(15), idOf(s, d(15), '회사'), d(15)), isTrue);
      expect(await s.toggle(d(15), idOf(s, d(15), '운동'), d(15)), isTrue);
      expect(s.summary(d(15)), (1, 2));
      final r = open();
      expect(r.summary(d(15)), (1, 2));
      expect(r.heldOn(d(15)), {idOf(r, d(15), '회사')});
      expect(await r.toggleHold(d(15), idOf(r, d(15), '회사'), d(15)), isTrue);
      expect(open().summary(d(15)), (1, 3));
    });

    test('체크한 항목을 보류하면 체크가 풀린다 / 보류한 항목 체크는 거부, 쓰기 0', () async {
      final s = open();
      await s.saveList([(null, '운동')], d(15));
      final id = s.current.single.id;
      await s.toggle(d(15), id, d(15));
      expect(await s.toggleHold(d(15), id, d(15)), isTrue);
      expect(s.doneOn(d(15)), isEmpty);
      expect(open().doneOn(d(15)), isEmpty);
      final before = file.readAsStringSync();
      expect(await s.toggle(d(15), id, d(15)), isFalse);
      expect(file.readAsStringSync(), before);
      expect(s.summary(d(15)), (0, 0));
    });

    test('미래·계획 없는 날·목록에 없는 id·깨진 파일 → 거부, 쓰기 0', () async {
      final s = open();
      await s.saveList([(null, '운동')], d(15));
      final id = s.current.single.id;
      file.deleteSync();
      expect(await s.toggleHold(d(16), id, d(15)), isFalse);
      expect(await s.toggleHold(d(14), id, d(15)), isFalse);
      expect(await s.toggleHold(d(15), 'p999', d(15)), isFalse);
      expect(file.existsSync(), isFalse);
      expect(await s.toggleHold(d(15), id, d(15)), isTrue); // 오늘은 된다
      file.writeAsStringSync('{깨짐');
      expect(await open().toggleHold(d(15), id, d(15)), isFalse);
      expect(file.readAsStringSync(), '{깨짐');
    });

    test('held 키 없는 옛 plans.json → 목록·체크 그대로, 보류 0건', () async {
      file.writeAsStringSync('{"version":1,"next_id":3,"lists":[{"from":"2026-10-10","items":'
          '[{"id":"p1","title":"운동"},{"id":"p2","title":"독서"}]}],"done":{"2026-10-12":["p2"]}}');
      final s = open();
      expect(s.broken, isFalse);
      expect(s.summary(d(12)), (1, 2));
      expect(s.heldOn(d(12)), isEmpty);
      expect(await s.toggleHold(d(12), 'p1', d(15)), isTrue);
      expect(open().summary(d(12)), (1, 1));
    });

    test('이름 바꾸기 → 보류 유지 / 오늘 지운 항목의 보류는 집계에서 빠진다', () async {
      final s = open();
      await s.saveList([(null, '운동'), (null, '회사')], d(15));
      final run = idOf(s, d(15), '운동');
      final work = idOf(s, d(15), '회사');
      await s.toggleHold(d(15), work, d(15));
      await s.saveList([(run, '운동'), (work, '회사 업무')], d(15));
      expect(s.heldOn(d(15)), {work});
      await s.saveList([(run, '운동')], d(15));
      expect(s.heldOn(d(15)), isEmpty);
      expect(s.summary(d(15)), (0, 1));
    });
  });

  // ---- F-026 DO · DON'T --------------------------------------------------------------
  group("DO · DON'T", () {
    test('종류별 저장 → 다시 열어도 종류 그대로, 종류별 집계', () async {
      final s = open();
      await s.saveItems([(null, '운동', PlanKind.doIt), (null, '독서', PlanKind.doIt), (null, '야식', PlanKind.dont)], d(15));
      final r = open();
      expect([for (final i in r.itemsOn(d(15))!) i.kind], [PlanKind.doIt, PlanKind.doIt, PlanKind.dont]);
      expect(r.summary(d(15), kind: PlanKind.doIt), (0, 2));
      expect(r.summary(d(15), kind: PlanKind.dont), (0, 1));
      expect(file.readAsStringSync(), contains('"kind":"dont"'));
    });

    test('kind 없는 옛 항목은 DO / 모르는 kind는 깨진 파일(저장 거부, 파일 그대로)', () async {
      file.writeAsStringSync('{"version":1,"next_id":2,"lists":[{"from":"2026-10-10","items":'
          '[{"id":"p1","title":"운동"}]}],"done":{}}');
      expect(open().current.single.kind, PlanKind.doIt);
      const bad = '{"version":1,"next_id":2,"lists":[{"from":"2026-10-10","items":'
          '[{"id":"p1","title":"운동","kind":"maybe"}]}],"done":{}}';
      file.writeAsStringSync(bad);
      final s = open();
      expect(s.broken, isTrue);
      expect(await s.saveList([(null, '독서')], d(15)), isNotNull);
      expect(file.readAsStringSync(), bad);
    });

    test('종류를 모르는 저장(이름·순서 바꾸기)도 종류를 그대로 둔다', () async {
      final s = open();
      await s.saveItems([(null, '운동', PlanKind.doIt), (null, '야식', PlanKind.dont)], d(15));
      final run = idOf(s, d(15), '운동'), night = idOf(s, d(15), '야식');
      await s.saveList([(night, '야식 금지'), (run, '운동')], d(15));
      expect({for (final i in open().current) i.title: i.kind}, {'야식 금지': PlanKind.dont, '운동': PlanKind.doIt});
    });

    test('같은 이름은 종류가 달라도 거부', () async {
      final s = open();
      expect(await s.saveItems([(null, '운동', PlanKind.doIt), (null, '운 동', PlanKind.dont)], d(15)), isNotNull);
      expect(file.existsSync(), isFalse);
    });

    test("DON'T 체크 = 지켰다 → (1, 1), 보류하면 (0, 0)", () async {
      final s = open();
      await s.saveItems([(null, '운동', PlanKind.doIt), (null, '야식', PlanKind.dont)], d(15));
      final night = idOf(s, d(15), '야식');
      expect(await s.toggle(d(15), night, d(15)), isTrue);
      expect(s.summary(d(15), kind: PlanKind.dont), (1, 1));
      expect(s.summary(d(15), kind: PlanKind.doIt), (0, 1));
      await s.toggleHold(d(15), night, d(15));
      expect(s.summary(d(15), kind: PlanKind.dont), (0, 0));
    });

    testWidgets("설정 편집: DON'T 칸에 추가 → 종류 dont로 저장 호출", (t) async {
      final s = _Capture(tmp);
      await t.pumpWidget(MaterialApp(home: PlanEditScreen(store: s, now: () => d(15))));
      await t.enterText(find.byKey(const ValueKey('plan-add-dont')), '야식');
      await t.tap(find.byKey(const ValueKey('plan-add-button-dont')));
      await t.pump();
      expect(s.saved, [
        [(null, '야식', PlanKind.dont)],
      ]);
      await t.enterText(find.byKey(const ValueKey('plan-add-do')), '운동');
      await t.tap(find.byKey(const ValueKey('plan-add-button-do')));
      await t.pump();
      expect(s.saved.last, [(null, '운동', PlanKind.doIt)]);
    });
  });

  // ---- F-031 평일 · 주말(휴일) ---------------------------------------------------------
  // 2026-11: 14·21·28 = 토, 16 = 월, 17 = 화, 18 = 수.
  group('평일·주말', () {
    DateTime n(int day) => DateTime(2026, 11, day);
    const oldFile = '{"version":1,"next_id":3,"lists":[{"from":"2026-11-02","items":'
        '[{"id":"p1","title":"운동"},{"id":"p2","title":"독서"}]}],"done":{"2026-11-14":["p1"]}}';
    List<String> heldTitles(PlanStore s, DateTime day) =>
        [for (final i in s.itemsOn(day)!) if (s.heldOn(day).contains(i.id)) i.title];

    /// 평일 [운동, 독서] + 주말 [등산](11-16 월요일에 저장).
    Future<PlanStore> withHike({List<String> onWeekend = const []}) async {
      writeOldPlans(file, from: '2026-11-16', weekday: ['운동', '독서'], weekendOnly: ['등산'], onWeekend: onWeekend);
      return open();
    }

    test('합치기 전 칸: 토요일 = 등산(위) · 운동·독서(보류), (0, 1) / 평일엔 등산 없음', () async {
      final r = await withHike();
      expect(titles(r.itemsOn(n(21))), ['등산', '운동', '독서']);
      expect(heldTitles(r, n(21)), ['운동', '독서']);
      expect(r.summary(n(21)), (0, 1));
      expect(titles(r.itemsOn(n(18))), ['운동', '독서']);
    });

    test('합치기 전 칸: 주말 계획에도 든 운동은 토요일 보류 아님 (0, 2)', () async {
      final r = await withHike(onWeekend: ['운동']);
      expect(titles(r.itemsOn(n(21))), ['등산', '운동', '독서']);
      expect(heldTitles(r, n(21)), ['독서']);
      expect(r.summary(n(21)), (0, 2));
    });

    test('F-108 합치기: 평일만 → 월~금, 평일+주말 → 매일, 주말만 → 토·일 / 지난 주말 그대로 / 옛 APK도 읽는 weekday·weekend', () async {
      final s = await withHike(onWeekend: ['운동']);
      await s.mergeFromToday(n(24));
      final r = open();
      expect({for (final i in r.current) i.title: i.days}, {'운동': null, '독서': [1, 2, 3, 4, 5], '등산': [6, 7]});
      expect(titles(r.itemsOn(n(25))), ['운동', '독서']);
      expect(titles(r.itemsOn(n(28))), ['운동', '등산']);
      expect(r.heldOn(n(28)), isEmpty);
      expect(titles(r.itemsOn(n(21))), ['등산', '운동', '독서'], reason: '지난 토요일 그대로');
      expect(heldTitles(r, n(21)), ['독서']);
      final last = (jsonDecode(file.readAsStringSync())['lists'] as List).last as Map;
      expect(last['from'], '2026-11-24');
      expect(last['weekend'], ['p1', 'p3']);
      expect([for (final i in last['items'] as List) (i as Map)['weekday']], [null, null, false]);
    });

    test('F-108 합치기: 이미 고른 요일은 그대로, 일곱 요일 모두는 매일', () async {
      file.writeAsStringSync('{"version":1,"next_id":4,"lists":[{"from":"2026-11-16","items":'
          '[{"id":"p1","title":"운동","days":[3,6]},{"id":"p2","title":"독서","days":[1,2,3,4,5,6,7]},'
          '{"id":"p3","title":"등산","weekday":false,"days":[6]}],"weekend":["p3"]}],"done":{},"dont_rest_from":"2026-11-16"}');
      final s = open();
      await s.mergeFromToday(n(24));
      expect([for (final i in open().current) i.days], [[3, 6], null, [6]]);
      expect(titles(s.itemsOn(n(28))), ['운동', '독서', '등산']);
    });

    test('F-108 합치기: 나누기 전 파일 → 오늘부터 월~금, 지난 주말(체크)은 그대로', () async {
      file.writeAsStringSync(oldFile);
      await open().mergeFromToday(n(17));
      final r = open();
      expect(titles(r.itemsOn(n(14))), ['운동', '독서']);
      expect(r.summary(n(14)), (1, 2));
      expect(titles(r.itemsOn(n(18))), ['운동', '독서']);
      expect(r.itemsOn(n(21)), isEmpty);
    });

    test('F-108 다시 합치기는 쓰기 0 / 목록이 없거나 깨진 파일도 쓰기 0', () async {
      await open().mergeFromToday(n(17));
      expect(file.existsSync(), isFalse);
      final s = await withHike();
      await s.mergeFromToday(n(17));
      final once = file.readAsStringSync();
      file.deleteSync();
      await s.mergeFromToday(n(18));
      expect(file.existsSync(), isFalse);
      file.writeAsStringSync(once);
      await open().mergeFromToday(n(18));
      expect(file.readAsStringSync(), once);
      file.writeAsStringSync('{깨짐');
      await open().mergeFromToday(n(17));
      expect(file.readAsStringSync(), '{깨짐');
    });

    test('F-108 새 계획은 매일 / 합치기가 안 된 채 저장해도 있던 것은 같은 규칙으로 옮겨진다', () async {
      final s = await withHike();
      await s.saveItems([for (final i in s.current) (i.id, i.title, i.kind), (null, '청소', PlanKind.doIt)], n(17));
      expect({for (final i in open().current) i.title: i.days},
          {'운동': [1, 2, 3, 4, 5], '독서': [1, 2, 3, 4, 5], '등산': [6, 7], '청소': null});
      expect(titles(s.itemsOn(n(21))), ['등산', '청소']);
    });

    test('같은 이름은 요일이 달라도 거부, 파일 그대로', () async {
      final s = await withHike();
      await s.mergeFromToday(n(17));
      final before = file.readAsStringSync();
      expect(await s.saveItems([for (final i in s.current) (i.id, i.title, i.kind), (null, '등 산', PlanKind.dont)], n(17)), isNotNull);
      expect(file.readAsStringSync(), before);
    });

    test('그날만 풀기: 토요일 보류된 독서를 길게 눌러 풀면 체크 가능, 다음 토요일은 보류 / 다시 누르면 보류·체크 풀림', () async {
      final s = await withHike();
      final read = idOf(s, n(18), '독서');
      expect(await s.toggle(n(21), read, n(21)), isFalse);
      expect(await s.toggleHold(n(21), read, n(21)), isTrue);
      expect(await s.toggle(n(21), read, n(21)), isTrue);
      final r = open();
      expect(heldTitles(r, n(21)), ['운동']);
      expect(r.summary(n(21)), (1, 2));
      expect(heldTitles(r, n(28)), ['운동', '독서']);
      expect(await r.toggleHold(n(21), read, n(21)), isTrue);
      expect(heldTitles(open(), n(21)), ['운동', '독서']);
      expect(open().doneOn(n(21)), isEmpty);
      expect(open().summary(n(21)), (0, 1));
    });

    test('옛 휴일(holidays만 있는 파일): 수요일 → 토·일 고른 것 + 나머지 보류 / 해제 → 평일 목록·체크 다시 / 다시 지정하면 새 규칙', () async {
      file.writeAsStringSync(oldFile);
      final s = open();
      await s.mergeFromToday(n(16));
      await s.saveItems([for (final i in s.current) (i.id, i.title, i.kind), (null, '등산', PlanKind.doIt)], n(16));
      expect(await s.saveDays(s.current.last.id, {7}, n(16)), isNull); // 일요일만 골라도 옛 휴일에 나타난다(F-108)
      final run = idOf(s, n(18), '운동');
      expect(await s.toggle(n(18), run, n(18)), isTrue);
      addOldHolidays(file, ['2026-11-18']);
      final r = open();
      expect(r.isHoliday(n(18)), isTrue);
      expect(titles(r.itemsOn(n(18))), ['등산', '운동', '독서']);
      expect(r.summary(n(18)), (0, 1));
      expect(r.doneOn(n(18)), isEmpty);
      expect(await r.toggleHold(n(18), run, n(18)), isTrue); // 그날만 풀기도 옛 규칙 그대로
      expect(open().summary(n(18)), (1, 2));
      expect(open().restHeldOn(n(18)), {idOf(r, n(18), '독서')});
      expect(file.readAsStringSync(), isNot(contains('holidays_do_held')), reason: '다른 저장이 옛 휴일을 새 휴일로 바꾸지 않는다');
      expect(await r.toggleHoliday(n(18)), isTrue);
      final back = open();
      expect(back.isHoliday(n(18)), isFalse);
      expect(titles(back.itemsOn(n(18))), ['운동', '독서']);
      expect(back.summary(n(18)), (1, 2));
      expect(await back.toggleHoliday(n(18)), isTrue);
      final again = open();
      expect(titles(again.itemsOn(n(18))), ['운동', '독서']);
      expect(heldTitles(again, n(18)), ['운동', '독서']);
      expect(again.restHeldOn(n(18)), isEmpty);
    });

    group('F-031 바뀜 휴일 = DO만 보류(2026-12-25)', () {
      Map<String, Object?> json() => jsonDecode(file.readAsStringSync()) as Map<String, Object?>;

      /// 11-16(월)부터: 운동(매일)·회의(월~금)·등산(토·일) DO + 야식(매일) DON'T, DON'T 기본 지킴. 오늘 = 18(수).
      PlanStore at18() => PlanStore(tmp, now: () => n(18));
      Future<PlanStore> seed() async {
        final s = at18();
        await s.adoptDontDefault(n(16));
        await s.saveItems([
          for (final t in ['운동', '회의', '등산']) (null, t, PlanKind.doIt),
          (null, '야식', PlanKind.dont),
        ], n(16));
        await s.saveDays(s.current[1].id, {1, 2, 3, 4, 5}, n(16));
        await s.saveDays(s.current[2].id, {6, 7}, n(16));
        return s;
      }

      test("수·토·지난 날·미래: 그 요일 목록 그대로에 DO만 보류, DON'T는 평소대로 / 다시 읽어도 / 해제하면 전의 체크 다시", () async {
        final s = await seed();
        final run = idOf(s, n(18), '운동');
        await s.toggle(n(18), run, n(18));
        final days = [17, 18, 21, 25]; // 지난 화 · 오늘 수 · 미래 토 · 미래 수
        final before = {for (final k in days) k: titles(s.itemsOn(n(k)))};
        for (final k in days) {
          expect(s.canSetHoliday(n(k)), isTrue);
          expect(await s.toggleHoliday(n(k)), isTrue);
        }
        final r = at18();
        for (final k in days) {
          expect(r.isHoliday(n(k)), isTrue, reason: '$k일');
          expect(titles(r.itemsOn(n(k))), before[k], reason: '$k일');
          expect(heldTitles(r, n(k)), k == 21 ? ['운동', '등산'] : ['운동', '회의'], reason: '$k일');
          expect(r.summary(n(k), kind: PlanKind.doIt), (0, 0), reason: '$k일');
        }
        expect(r.summary(n(18), kind: PlanKind.dont), (1, 1));
        expect(json()['holidays'], ['2026-11-17', '2026-11-18', '2026-11-21', '2026-11-25']);
        expect(json()['holidays_do_held'], json()['holidays']);
        for (final k in days) {
          expect(await r.toggleHoliday(n(k)), isTrue);
        }
        final back = at18();
        expect(back.summary(n(18), kind: PlanKind.doIt), (1, 2));
        expect([for (final k in days) ...back.heldOn(n(k))], isEmpty);
        expect(json().containsKey('holidays_do_held'), isFalse, reason: '0건이면 키 없음');
      });

      test('나누기 전 칸도 지정 / 첫 목록 전 날은 거부(쓰기 0) / 당일 계획 DO도 보류', () async {
        file.writeAsStringSync(oldFile);
        final s = PlanStore(tmp, now: () => n(14));
        final before = file.readAsStringSync();
        expect(await s.toggleHoliday(n(1)), isFalse);
        expect(file.readAsStringSync(), before);
        expect(await s.addOneDay(n(14), '병원', PlanKind.doIt, n(14)), isNull);
        expect(await s.addOneDay(n(14), '군것질', PlanKind.dont, n(14)), isNull);
        expect(await s.toggleHoliday(n(14)), isTrue);
        expect(titles(open().itemsOn(n(14))), ['운동', '독서', '병원', '군것질']);
        expect(heldTitles(open(), n(14)), ['운동', '독서', '병원']);
      });

      test('길게 눌러 풀면 체크 가능·다시 읽어도 / 다시 누르면 보류·체크 풀림 / 해제 뒤 다시 지정하면 모두 보류에서 시작', () async {
        final s = await seed();
        final run = idOf(s, n(18), '운동');
        await s.toggleHoliday(n(18));
        expect(await s.toggle(n(18), run, n(18)), isFalse);
        expect(await s.toggleHold(n(18), run, n(18)), isTrue);
        expect(await s.toggle(n(18), run, n(18)), isTrue);
        final r = at18();
        expect(heldTitles(r, n(18)), ['회의']);
        expect(r.summary(n(18), kind: PlanKind.doIt), (1, 1));
        await r.toggleHold(n(18), run, n(18));
        expect(heldTitles(at18(), n(18)), ['운동', '회의']);
        expect((json()['done']! as Map).containsKey('2026-11-18'), isFalse);
        await r.toggleHold(n(18), run, n(18));
        await r.toggleHoliday(n(18));
        await r.toggleHoliday(n(18));
        expect(heldTitles(at18(), n(18)), ['운동', '회의']);
      });

      test('휴일 지정 전에 직접 보류한 DO도 한 번에 풀린다', () async {
        final s = await seed();
        final run = idOf(s, n(18), '운동');
        await s.toggleHold(n(18), run, n(18));
        await s.toggleHoliday(n(18));
        expect(await s.toggleHold(n(18), run, n(18)), isTrue);
        expect(heldTitles(at18(), n(18)), ['회의']);
        expect(await s.toggle(n(18), run, n(18)), isTrue);
      });

      test('지난 주말(합치기 전 칸)에 그날만 풀어 둔 기록은 휴일 지정·해제에도 남는다', () async {
        final s = await withHike();
        final run = idOf(s, n(18), '운동');
        await s.toggleHold(n(21), run, n(21));
        await s.toggleHoliday(n(21));
        expect((json()['released']! as Map)['2026-11-21'], [run]);
        expect(heldTitles(open(), n(21)), ['등산', '독서']);
        await s.toggleHoliday(n(21));
        expect(heldTitles(open(), n(21)), ['독서']);
      });

      test('쓰기 실패: 휴일 지정·해제와 보류 풀기가 모두 되돌려진다', () async {
        final s = await seed();
        final run = idOf(s, n(18), '운동');
        await s.toggleHold(n(18), run, n(18));
        // 폴더를 지우고 같은 이름의 파일을 두면 쓰기가 실패한다.
        Future<void> failing(Future<bool> Function() act) async {
          tmp.deleteSync(recursive: true);
          File(tmp.path).writeAsStringSync('막음');
          await expectLater(act(), throwsA(isA<FileSystemException>()));
          File(tmp.path).deleteSync();
          tmp.createSync();
        }

        await failing(() => s.toggleHoliday(n(18)));
        expect(s.isHoliday(n(18)), isFalse);
        expect(heldTitles(s, n(18)), ['운동']);
        await s.toggleHoliday(n(18));
        await failing(() => s.toggleHold(n(18), run, n(18)));
        expect(heldTitles(s, n(18)), ['운동', '회의']);
        await s.toggleHold(n(18), run, n(18));
        await failing(() => s.toggleHoliday(n(18)));
        expect(s.isHoliday(n(18)), isTrue);
        expect(titles(s.itemsOn(n(18))), ['운동', '회의', '야식']);
        expect(heldTitles(s, n(18)), ['회의']);
      });

      test('holidays_do_held가 문자열 목록이 아니면 깨진 파일 — 저장 거부, 파일 그대로', () async {
        await seed();
        final good = json();
        for (final bad in <Object>['2026-11-18', [1], ['2026-11-18', null], {'2026-11-18': true}]) {
          final text = jsonEncode({...good, 'holidays': ['2026-11-18'], 'holidays_do_held': bad});
          file.writeAsStringSync(text);
          final s = at18();
          expect(s.broken, isTrue, reason: '$bad');
          expect(await s.toggleHoliday(n(18)), isFalse);
          expect(await s.saveItems([(null, '새것', PlanKind.doIt)], n(18)), isNotNull);
          expect(file.readAsStringSync(), text);
        }
      });
    });

    // 2026-11-24 사용자: 평일 DON'T는 주말·휴일에도 보류 없이(SCHEMA `dont_rest_from` — 표시가 없는 파일은 아직 안 넣은 것).
    test("F-108 합치기: 주말 편입 전 파일의 평일 DON'T는 매일, 편입 뒤 보류로 되돌린 것은 월~금 / 지난 토요일 그대로", () async {
      writeOldPlans(file, from: '2026-11-09', weekday: ['운동'], dont: ['야식'], weekendOnly: ['등산'], dontRest: false);
      final s = open();
      await s.mergeFromToday(n(17));
      expect(titles(open().itemsOn(n(21))), ['야식', '등산']);
      expect(heldTitles(open(), n(14)), ['운동', '야식'], reason: '지난 토요일은 그대로');
      expect(file.readAsStringSync(), contains('"dont_rest_from":"2026-11-17"'));

      writeOldPlans(file, from: '2026-11-09', weekday: ['운동'], dont: ['야식'], weekendOnly: ['등산']);
      await open().mergeFromToday(n(17));
      expect(titles(open().itemsOn(n(21))), ['등산']);
    });

    testWidgets('F-108 설정: 계획 줄 하나 → 편집 화면 하나에 모두, 새 항목은 묶음 맨 뒤로 저장 호출', (t) async {
      writeOldPlans(file, from: '2026-11-16', weekday: ['운동'], weekendOnly: ['등산']);
      final store = _Capture(tmp);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: PlanSettingsTile(store: store))));
      expect(find.byKey(const ValueKey('plan-tile')), findsOneWidget);
      expect(find.textContaining('주말'), findsNothing);
      await t.tap(find.byKey(const ValueKey('plan-tile')));
      await t.pumpAndSettle();
      expect(find.text('운동'), findsOneWidget);
      expect(find.text('등산'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('plan-add-do')), '산책');
      await t.tap(find.byKey(const ValueKey('plan-add-button-do')));
      await t.pump();
      expect(store.saved.single, [('p1', '운동', PlanKind.doIt), ('p2', '등산', PlanKind.doIt), (null, '산책', PlanKind.doIt)]);
    });
  });

  // ---- F-024 하루 평가 ----------------------------------------------------------
  group('하루 평가', () {
    late File reviews;
    setUp(() => reviews = File('${tmp.path}/reviews.json'));

    test('오늘·지난 날 저장 → 새로 읽어도 그 글 / 미래는 거부, 쓰기 0', () async {
      final s = open();
      expect(await s.saveReview(d(13), '보고서 끝냄', d(13)), isTrue);
      expect(await s.saveReview(d(10), '지난 날\n두 줄', d(13)), isTrue);
      final before = reviews.readAsStringSync();
      expect(await s.saveReview(d(14), '내일', d(13)), isFalse);
      expect(reviews.readAsStringSync(), before);
      final again = open();
      expect(again.reviewOn(d(13)), '보고서 끝냄');
      expect(again.reviewOn(d(10)), '지난 날\n두 줄');
      expect(again.reviewOn(d(14)), isNull);
      expect(file.existsSync(), isFalse, reason: '계획 파일은 건드리지 않는다');
    });

    test('같은 글이면 쓰기 0 / 공백뿐이면 지움 / 1001자 거부', () async {
      final s = open();
      await s.saveReview(d(13), '그대로', d(13));
      reviews.writeAsStringSync('{"version":1,"reviews":{"2026-10-13":"그대로"},"표시":1}');
      expect(await s.saveReview(d(13), '그대로', d(13)), isTrue);
      expect(reviews.readAsStringSync(), contains('"표시":1'), reason: '같은 글이면 다시 쓰지 않는다');
      expect(await s.saveReview(d(13), '가' * (maxReviewChars + 1), d(13)), isFalse);
      expect(await s.saveReview(d(13), '가' * maxReviewChars, d(13)), isTrue);
      expect(await s.saveReview(d(13), '  \n ', d(13)), isTrue);
      expect(s.reviewOn(d(13)), isNull);
      expect(open().reviewOn(d(13)), isNull);
    });

    test('깨진 reviews.json: 로그 1줄 · 평가 저장 거부·덮어쓰기 0, 계획 체크는 된다', () async {
      final logDir = Directory('${tmp.path}/log')..createSync();
      initLog(logDir);
      final s0 = open();
      await s0.saveList([(null, '운동')], d(13));
      reviews.writeAsStringSync('{깨짐');
      final s = open();
      expect(s.reviewOn(d(13)), isNull);
      expect(s.reviewsBroken, isTrue);
      expect(await s.saveReview(d(13), '글', d(13)), isFalse);
      expect(reviews.readAsStringSync(), '{깨짐');
      expect(await s.toggle(d(13), s.current.single.id, d(13)), isTrue);
      final log = File('${logDir.path}/chaerok.log').readAsStringSync();
      expect('하루 평가 파일을 읽지 못함'.allMatches(log).length, 1);
    });
  });

  group("F-026 바뀜 DON'T 기본 지킴(2026-11-24)", () {
    // 10-05~09 = 평일. 새 규칙 시작 = 10-07.
    PlanStore at(int day) => PlanStore(tmp, now: () => DateTime(2026, 10, day, 21));
    Future<PlanStore> seed() async {
      final s = at(5);
      await s.saveItems([(null, '운동', PlanKind.doIt), (null, '야식', PlanKind.dont)], d(5));
      return s;
    }

    test("새 규칙 날: 안 눌러도 지킴, 누르면 어김(다시 읽어도), 다시 누르면 지킴", () async {
      final s0 = await seed();
      await s0.adoptDontDefault(d(7));
      final s = at(7);
      expect(s.summary(d(7), kind: PlanKind.dont), (1, 1));
      expect(await s.toggle(d(7), idOf(s, d(7), '야식'), d(7)), isTrue);
      expect(s.summary(d(7), kind: PlanKind.dont), (0, 1));
      expect(at(7).summary(d(7), kind: PlanKind.dont), (0, 1));
      await s.toggle(d(7), idOf(s, d(7), '야식'), d(7));
      expect(at(7).summary(d(7), kind: PlanKind.dont), (1, 1));
    });

    test('지난 날은 옛 규칙 그대로, 시작 처리를 다시 해도 쓰기 0', () async {
      final s0 = await seed();
      await s0.toggle(d(5), idOf(s0, d(5), '야식'), d(6)); // 10-05 체크(지킴), 10-06 안 함
      await s0.adoptDontDefault(d(7));
      final before = file.readAsStringSync();
      expect(before, contains('"dont_default_from":"2026-10-07"'));
      final s = at(8);
      await s.adoptDontDefault(d(8));
      expect(file.readAsStringSync(), before);
      expect([for (final k in [5, 6, 7, 8]) s.summary(d(k), kind: PlanKind.dont)], [(1, 1), (0, 1), (1, 1), (1, 1)]);
    });

    test('미래 날짜는 기본 지킴 없음 / DO는 기본 지킴 아님', () async {
      final s0 = await seed();
      await s0.adoptDontDefault(d(7));
      final s = at(7);
      expect(s.doneOn(d(8)), isEmpty);
      expect(s.summary(d(7), kind: PlanKind.doIt), (0, 1));
    });

    test('어긴 DON\'T 보류 → (0, 0), 보류 해제 → 다시 지킴 (1, 1)', () async {
      final s0 = await seed();
      await s0.adoptDontDefault(d(7));
      final s = at(7);
      final id = idOf(s, d(7), '야식');
      await s.toggle(d(7), id, d(7));
      expect(await s.toggleHold(d(7), id, d(7)), isTrue);
      expect(at(7).summary(d(7), kind: PlanKind.dont), (0, 0));
      await s.toggleHold(d(7), id, d(7));
      expect(at(7).summary(d(7), kind: PlanKind.dont), (1, 1));
    });
  });

  group('F-039 정체성 문장', () {
    test('저장 → 새로 읽어도 그대로, 앞뒤 공백 제거·빈 칸 버림', () async {
      final s = open();
      expect(await s.saveIdentities(['  나는 운동하는 사람이다 ', '', '   ']), isNull);
      expect(open().identities, ['나는 운동하는 사람이다']);
    });

    test('0개가 기본 — 파일에 키 없음, 모두 비우면 키가 사라진다', () async {
      final s = open();
      await s.saveList([(null, '운동')], d(5));
      expect(s.identities, isEmpty);
      expect(file.readAsStringSync(), isNot(contains('identities')));
      await s.saveIdentities(['나는 읽는 사람이다']);
      expect(file.readAsStringSync(), contains('"identities":["나는 읽는 사람이다"]'));
      await s.saveIdentities(['', '', '']);
      expect(file.readAsStringSync(), isNot(contains('identities')));
      expect(open().identities, isEmpty);
    });

    test('4개·41자·같은 문장(공백·대소문자만 다름)은 거부, 파일 그대로', () async {
      final s = open();
      await s.saveIdentities(['나는 Runner다']);
      final before = file.readAsStringSync();
      expect(await s.saveIdentities(['a', 'b', 'c', 'd']), '문장은 3개까지');
      expect(await s.saveIdentities(['가' * 41]), '문장은 40자까지');
      expect(await s.saveIdentities(['나는 Runner다', '나는runner 다']), '같은 문장이 있습니다');
      expect(file.readAsStringSync(), before);
      expect(s.identities, ['나는 Runner다']);
      expect(await s.saveIdentities(['가' * 40]), isNull); // 경계: 40자는 된다
      expect(await s.saveIdentities(['a', 'b', 'c']), isNull); // 경계: 3개는 된다
      expect(open().identities, ['a', 'b', 'c']);
    });

    test('같은 목록을 다시 저장하면 쓰기 0', () async {
      final s = open();
      await s.saveIdentities(['나는 읽는 사람이다']);
      file.setLastModifiedSync(DateTime(2020));
      expect(await s.saveIdentities([' 나는 읽는 사람이다']), isNull);
      expect(file.lastModifiedSync(), DateTime(2020));
    });

    test('정체성을 저장해도 계획 목록·체크는 그대로', () async {
      final s = open();
      await s.saveList([(null, '운동')], d(5));
      await s.toggle(d(5), idOf(s, d(5), '운동'), d(5));
      await s.saveIdentities(['나는 운동하는 사람이다']);
      final r = open();
      expect(titles(r.itemsOn(d(5))), ['운동']);
      expect(r.summary(d(5)), (1, 1));
    });

    testWidgets('설정: 줄 요약 "선택 — 안 씀" → 편집 칸 3개에 써서 저장하면 요약이 그 문장 → 비우고 저장하면 다시 안 씀', (t) async {
      final s = _Capture(tmp);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: PlanSettingsTile(store: s))));
      expect(find.text('선택 — 안 씀'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('identity-tile')));
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(3));
      await t.enterText(find.byKey(const ValueKey('identity-field-1')), '나는 읽는 사람이다');
      await t.tap(find.byKey(const ValueKey('identity-save')));
      await t.pumpAndSettle();
      expect(s.savedIds.single, ['', '나는 읽는 사람이다', '']);
      expect(find.text('나는 읽는 사람이다'), findsOneWidget); // 설정 줄 요약
      await t.tap(find.byKey(const ValueKey('identity-tile')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('identity-field-0')), '');
      await t.tap(find.byKey(const ValueKey('identity-save')));
      await t.pumpAndSettle();
      expect(find.text('선택 — 안 씀'), findsOneWidget);
    });

    test('identities가 문자열 목록이 아니면 깨진 파일 — 저장 거부, 파일 그대로', () async {
      file.writeAsStringSync('{"version":1,"next_id":1,"lists":[],"done":{},"identities":[3]}');
      final before = file.readAsStringSync();
      final s = open();
      expect(s.broken, isTrue);
      expect(await s.saveIdentities(['나는 읽는 사람이다']), isNotNull);
      expect(file.readAsStringSync(), before);
    });
  });

  group('F-103 도움 동영상', () {
    const link = 'https://youtu.be/abc';

    Future<PlanStore> seed() async {
      final s = open();
      await s.saveItems([(null, '요가', PlanKind.doIt), (null, '독서', PlanKind.doIt), (null, '야식', PlanKind.dont)], d(5));
      return s;
    }

    Map<String, Object?> json() => jsonDecode(file.readAsStringSync()) as Map<String, Object?>;

    test('DO에 링크 저장 → videos에 1건, 다시 읽어도 같다 / 빈 글로 저장하면 키가 없다', () async {
      final s = await seed();
      final yoga = idOf(s, d(5), '요가');
      expect(json().containsKey('videos'), isFalse);
      expect(await s.saveVideo(yoga, '  $link '), isNull);
      expect(json()['videos'], {yoga: link});
      expect(open().videoOf(yoga), link);
      expect(open().videoOf(idOf(s, d(5), '독서')), isNull);
      expect(await s.saveVideo(yoga, '   '), isNull);
      expect(json().containsKey('videos'), isFalse);
      expect(open().videoOf(yoga), isNull);
    });

    test('videos 키가 없는 옛 파일 → 링크 0건, 계획·체크 그대로', () async {
      file.writeAsStringSync(jsonEncode({
        'version': 1,
        'next_id': 2,
        'lists': [
          {'from': '2026-10-01', 'items': [{'id': 'p1', 'title': '요가', 'kind': 'do'}], 'weekend': []},
        ],
        'done': {'2026-10-05': ['p1']},
      }));
      final s = open();
      expect(s.broken, isFalse);
      expect(s.videoOf('p1'), isNull);
      expect(titles(s.itemsOn(d(5))), ['요가']);
      expect(s.summary(d(5)), (1, 1));
      expect(await s.saveVideo('p1', link), isNull); // 옛 파일 위에 저장해도 다른 키 그대로
      expect(json()['done'], {'2026-10-05': ['p1']});
    });

    for (final bad in ['{"p1":3}', '["p1"]', '"p1"']) {
      test('videos가 $bad 이면 깨진 파일 — 저장·체크 거부, 파일 그대로', () async {
        file.writeAsStringSync(
            '{"version":1,"next_id":2,"lists":[{"from":"2026-10-01","items":[{"id":"p1","title":"요가"}]}],"done":{},"videos":$bad}');
        final before = file.readAsStringSync();
        final s = open();
        expect(s.broken, isTrue);
        expect(await s.saveVideo('p1', link), isNotNull);
        expect(await s.toggle(d(5), 'p1', d(5)), isFalse);
        expect(file.readAsStringSync(), before);
      });
    }

    test('유튜브가 아닌 주소·ftp·주소 아닌 글은 거부, 파일 그대로 / www.·m.·youtu.be·youtube.com 모두 받음', () async {
      final s = await seed();
      final yoga = idOf(s, d(5), '요가');
      final before = file.readAsStringSync();
      for (final bad in ['https://example.com/a', 'ftp://youtu.be/a', '요가 영상', 'youtu.be/abc', 'https://youtu.be.evil.com/a']) {
        expect(await s.saveVideo(yoga, bad), '유튜브 링크만 넣을 수 있습니다', reason: bad);
      }
      expect(file.readAsStringSync(), before);
      for (final ok in [
        'https://www.youtube.com/watch?v=abc',
        'https://m.youtube.com/watch?v=abc',
        'http://youtube.com/shorts/abc',
        link,
      ]) {
        expect(await s.saveVideo(yoga, ok), isNull, reason: ok);
        expect(open().videoOf(yoga), ok);
      }
    });

    test('300자 링크는 저장 / 301자는 거부', () async {
      final s = await seed();
      final yoga = idOf(s, d(5), '요가');
      const head = 'https://youtu.be/';
      final at = head + 'a' * (maxVideoUrlChars - head.length);
      expect(at.length, 300);
      expect(await s.saveVideo(yoga, '${at}a'), '링크는 300자까지');
      expect(open().videoOf(yoga), isNull);
      expect(await s.saveVideo(yoga, at), isNull);
      expect(open().videoOf(yoga), at);
    });

    test("DON'T·지금 목록에 없는 id는 거부, 쓰기 0", () async {
      final s = await seed();
      file.setLastModifiedSync(DateTime(2020));
      expect(await s.saveVideo(idOf(s, d(5), '야식'), link), isNotNull);
      expect(await s.saveVideo('p999', link), isNotNull);
      expect(file.lastModifiedSync(), DateTime(2020));
    });

    test('계획을 지우면 링크도 빠진다 / 이름·순서를 바꿔도 링크는 그대로', () async {
      final s = await seed();
      final yoga = idOf(s, d(5), '요가');
      final read = idOf(s, d(5), '독서');
      final dont = idOf(s, d(5), '야식');
      await s.saveVideo(yoga, link);
      await s.saveVideo(read, 'https://youtu.be/b');
      // 이름 바꾸기 + 순서 바꾸기
      await s.saveItems([(read, '책 읽기', PlanKind.doIt), (yoga, '요가 10분', PlanKind.doIt), (dont, '야식', PlanKind.dont)], d(6));
      expect(open().videoOf(yoga), link);
      expect(open().videoOf(read), 'https://youtu.be/b');
      // 독서를 지운다
      await s.saveItems([(yoga, '요가 10분', PlanKind.doIt), (dont, '야식', PlanKind.dont)], d(7));
      expect(json()['videos'], {yoga: link});
      expect(open().videoOf(read), isNull);
    });

    test('같은 링크로 다시 저장하면 쓰기 0 / 없는 링크를 지우면 쓰기 0', () async {
      final s = await seed();
      final yoga = idOf(s, d(5), '요가');
      await s.saveVideo(yoga, link);
      file.setLastModifiedSync(DateTime(2020));
      expect(await s.saveVideo(yoga, ' $link'), isNull);
      expect(await s.saveVideo(idOf(s, d(5), '독서'), ''), isNull);
      expect(file.lastModifiedSync(), DateTime(2020));
    });

    testWidgets("설정: DO 줄에만 영상 아이콘 → 링크 창에 넣고 저장 → 다시 열면 그 링크와 '지우기' → 지우기", (t) async {
      final s = _Capture(tmp)..fixed = const [PlanItem('p1', '요가'), PlanItem('p2', '야식', PlanKind.dont)];
      await t.pumpWidget(MaterialApp(home: PlanEditScreen(store: s)));
      expect(find.byKey(const ValueKey('plan-video-p1')), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-video-p2')), findsNothing);
      await t.tap(find.byKey(const ValueKey('plan-video-p1')));
      await t.pumpAndSettle();
      expect(find.text('도움 채널 및 동영상 — 요가'), findsOneWidget);
      expect(find.byKey(const ValueKey('video-clear')), findsNothing); // 링크가 없으면 '지우기' 없음
      await t.enterText(find.byKey(const ValueKey('video-field')), link);
      await t.tap(find.byKey(const ValueKey('video-save')));
      await t.pumpAndSettle();
      expect(s.savedVideos, [('p1', link)]);
      await t.tap(find.byKey(const ValueKey('plan-video-p1')));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byKey(const ValueKey('video-field'))).controller!.text, link);
      await t.tap(find.byKey(const ValueKey('video-clear')));
      await t.pumpAndSettle();
      expect(s.savedVideos.last, ('p1', ''));
      expect(s.videos, isEmpty);
    });
  });
}
