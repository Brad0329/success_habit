// F-104 추천 DO · DON'T — 목록 검증, 골라 넣기(실제 plans.json), 이미 있는 것·30개 상한·실패. 모양은 사용자 실테스트.
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/help_screen.dart';
import 'package:chaerok/log.dart';
import 'package:chaerok/plan_settings.dart';
import 'package:chaerok/plans.dart';
import 'package:chaerok/recommend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'io_settle.dart';

final today = DateTime(2026, 10, 8); // 목요일

class _Throws extends PlanStore {
  _Throws(super.dir);

  @override
  Future<String?> saveItems(List<PlanRow> rows, DateTime today) async => throw const FileSystemException('꽉 참');
}

void main() {
  late Directory tmp;
  late File file;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_recommend');
    file = File('${tmp.path}/plans/plans.json');
    initLog(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Directory plans() => Directory('${tmp.path}/plans');
  Map<String, Object?> lastList() =>
      ((jsonDecode(file.readAsStringSync()) as Map)['lists'] as List).last as Map<String, Object?>;
  List<String> rowsIn(Map<String, Object?> v) =>
      [for (final i in v['items']! as List) '${(i as Map)['id']} ${i['kind']} ${i['title']}'];

  Future<void> show(WidgetTester t, PlanStore s) async {
    t.view.physicalSize = const Size(800, 4000); // 30줄이 다 그려지게
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: RecommendScreen(store: s, now: () => today)));
  }

  Finder tile(String title) => find.byKey(ValueKey('recommend-$title'));
  CheckboxListTile box(WidgetTester t, String title) => t.widget<CheckboxListTile>(tile(title));
  final button = find.byKey(const ValueKey('recommend-add'));
  Future<void> pick(WidgetTester t, String title) async {
    await t.tap(tile(title));
    await t.pump();
  }

  test('목록: DO·DON\'T 30개씩, 60개 이름이 서로 다르고 40자 이하, DO는 1~10분', () {
    List<Recommended> all(PlanKind k) => [for (final (_, items) in recommendedOf(k)) ...items];
    expect(all(PlanKind.doIt).length, 30);
    expect(all(PlanKind.dont).length, 30);
    final names = [for (final k in PlanKind.values) for (final (t, _) in all(k)) t];
    expect({for (final n in names) planNameKey(n)}.length, 60);
    expect(names.where((n) => n.length > maxPlanChars || n.trim() != n || n.isEmpty), isEmpty);
    expect(all(PlanKind.doIt).where((r) => r.$2 == null || r.$2! < 1 || r.$2! > 10), isEmpty);
    expect(all(PlanKind.dont).where((r) => r.$2 != null), isEmpty);
  });

  testWidgets('DO 2개·DON\'T 1개를 골라 넣으면 기존 계획 뒤에 한 번에, DON\'T는 주말에도 / 넣은 것은 못 고른다', (t) async {
    final s = PlanStore(plans());
    await t.runAsync(() => s.saveItems([(null, '운동', PlanKind.doIt), (null, '야식', PlanKind.dont)], today));
    var saves = 0;
    s.addListener(() => saves++);
    await show(t, s);
    expect(t.widget<FilledButton>(button).onPressed, isNull, reason: '0개면 꺼짐');
    expect(find.textContaining('설정 → 평일 계획'), findsOneWidget);
    expect(find.text('지금 2개 · 평일·주말을 합쳐 최대 30개'), findsOneWidget);

    await pick(t, '책상 위 정리'); // 목록에서 뒤에 있는 것을 먼저 골라도 목록 순서로 들어간다
    await pick(t, '이불 정리');
    await t.tap(find.text("DON'T"));
    await t.pump();
    await pick(t, '침대에서 폰 보기');
    expect(find.text('평일 계획에 넣기 (3)'), findsOneWidget);
    await t.tap(button);
    await settleUntil(t, find.text('3개를 평일 계획에 넣었습니다'));

    final v = lastList();
    expect(rowsIn(v), ['p1 do 운동', 'p3 do 이불 정리', 'p4 do 책상 위 정리', 'p2 dont 야식', 'p5 dont 침대에서 폰 보기']);
    expect(v['weekend'], ['p2', 'p5']);
    expect(saves, 1);
    expect(find.text('평일 계획에 넣기 (0)'), findsOneWidget);
    expect(box(t, '침대에서 폰 보기').onChanged, isNull);
    expect(find.descendant(of: tile('침대에서 폰 보기'), matching: find.text('평일 계획에 있음')), findsOneWidget);
    expect(box(t, '식사하면서 영상 보기').onChanged, isNotNull);
  });

  testWidgets('이미 있는 이름(띄어쓰기 무시)·주말에만 있는 이름은 못 고른다', (t) async {
    final s = PlanStore(plans());
    await t.runAsync(() async {
      await s.saveItems([(null, '이불정리', PlanKind.doIt)], today);
      await s.saveWeekend([(null, '고관절 풀기', PlanKind.doIt)], today);
    });
    await show(t, s);
    expect(box(t, '이불 정리').onChanged, isNull);
    expect(find.descendant(of: tile('이불 정리'), matching: find.text('평일 계획에 있음')), findsOneWidget);
    expect(box(t, '고관절 풀기').onChanged, isNull);
    expect(find.descendant(of: tile('고관절 풀기'), matching: find.text('주말 계획에 있음')), findsOneWidget);
    expect(find.descendant(of: tile('창 열고 환기'), matching: find.text('3분')), findsOneWidget);
  });

  testWidgets('29개에 2개 → 하나도 안 들어가고 고른 것은 그대로 / 1개면 들어간다', (t) async {
    final s = PlanStore(plans());
    await t.runAsync(() => s.saveItems([for (var k = 0; k < 29; k++) (null, '계획$k', PlanKind.doIt)], today));
    final before = file.readAsStringSync();
    await show(t, s);
    await pick(t, '이불 정리');
    await pick(t, '창 열고 환기');
    await t.tap(button);
    await settleUntil(t, find.text('계획은 30개까지'));
    expect(file.readAsStringSync(), before);
    expect(find.text('평일 계획에 넣기 (2)'), findsOneWidget);
    expect(box(t, '이불 정리').value, isTrue);

    await pick(t, '창 열고 환기'); // 빼기
    await t.tap(button);
    await settleUntil(t, find.text('1개를 평일 계획에 넣었습니다'));
    expect(rowsIn(lastList()).last, 'p30 do 이불 정리');
  });

  testWidgets('깨진 파일이면 안내가 보이고 못 고른다', (t) async {
    plans().createSync();
    file.writeAsStringSync('{깨짐');
    await show(t, PlanStore(plans()));
    expect(find.textContaining('계획 파일을 읽지 못했습니다'), findsOneWidget);
    expect(box(t, '이불 정리').onChanged, isNull);
  });

  testWidgets('저장이 던지면 "저장하지 못했습니다", 고른 것은 그대로', (t) async {
    await show(t, _Throws(plans()));
    await pick(t, '이불 정리');
    await t.tap(button);
    await t.pump();
    expect(find.text('저장하지 못했습니다'), findsOneWidget);
    expect(find.text('평일 계획에 넣기 (1)'), findsOneWidget);
  });

  testWidgets("설정 맨 아래 '추천 DO · DON'T' → 추천 화면 / 도움말 1절에 안내", (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PlanSettingsTile(store: PlanStore(plans())))));
    final tiles = t.widgetList<ListTile>(find.byType(ListTile)).toList();
    expect((tiles.last.title! as Text).data, "추천 DO · DON'T");
    await t.tap(find.byKey(const ValueKey('recommend-tile')));
    await t.pumpAndSettle();
    expect(find.byType(RecommendScreen), findsOneWidget);
    final make = helpSections.firstWhere((x) => x.$1 == '1. 계획 만들기').$2;
    expect(make.where((p) => p.contains("추천 DO · DON'T")).length, 1);
  });
}
