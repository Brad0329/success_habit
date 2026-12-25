// F-024 계획 화면 하루 평가 — 자동 저장(1초·날짜 바꿀 때)·미래 칸 없음·말풍선. 모양·위치는 사용자 실테스트.
//
// 저장소는 저장만 가로채는 가짜 — 위젯 테스트의 가짜 시계 안에서 시작한 파일 쓰기는 끝나지 않아 폴더를 잠근다
// (plans_test '이름 바꾸기 창' 주석). 실제 파일 저장은 plans_test '하루 평가'가 건다.
import 'dart:io';

import 'package:chaerok/alarm_schedule.dart';
import 'package:chaerok/alarm_screen.dart';
import 'package:chaerok/log.dart';
import 'package:chaerok/plan_screen.dart';
import 'package:chaerok/plans.dart';
import 'package:chaerok/sleep_store.dart';
import 'package:chaerok/timer_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'alarm_fakes.dart';
import 'old_plans_file.dart';
import 'sleep_fakes.dart';
import 'timer_fakes.dart';

DateTime d(int day) => DateTime(2026, 11, day);

class _Store extends PlanStore {
  _Store(super.dir, {this.items = _items});
  final List<PlanItem> items;
  final saved = <(String, String)>[];
  final _mem = <String, String>{};
  var failSaves = false;

  @override
  String? reviewOn(DateTime day) => _mem[dayKey(day)];

  @override
  Future<bool> saveReview(DateTime day, String text, DateTime today) async {
    if (failSaves || dayKey(day).compareTo(dayKey(today)) > 0) return false;
    saved.add((dayKey(day), text));
    _mem[dayKey(day)] = text;
    return true;
  }

  // F-025 보류 — 목록 DO [운동, 회사] + DON'T [야식](F-026) 고정, 보류만 메모리에.
  static const _items = [PlanItem('p1', '운동'), PlanItem('p2', '회사'), PlanItem('p3', '야식', PlanKind.dont)];
  final _held = <String>{};

  // F-031 휴일 — 지정한 날만 메모리에(DO만 보류), 토·일 목록은 주말 목록 고정.
  static const _restItems = [PlanItem('p9', '등산'), PlanItem('p1', '운동')];
  final _holidays = <String>{};

  @override
  bool isHoliday(DateTime day) => _holidays.contains(dayKey(day));

  @override
  bool isRestDay(DateTime day) => isWeekend(day);

  @override
  bool canSetHoliday(DateTime day) => true;

  @override
  Future<bool> toggleHoliday(DateTime day) async {
    if (!_holidays.remove(dayKey(day))) _holidays.add(dayKey(day));
    return true;
  }

  @override
  List<PlanItem>? itemsOn(DateTime day) => isRestDay(day) ? _restItems : items;

  // F-037 통계의 '지금 항목' 묶음 — 평일 목록 고정.
  @override
  List<PlanItem> get current => items;

  // F-039 정체성 문장 — 메모리에만(기본 0개).
  var ids = <String>[];

  @override
  List<String> get identities => ids;

  // F-042 연속 — 첫 목록 날과 날마다 한 항목만 메모리에(둘 다 비면 연속 계산 0건 — 다른 테스트는 그대로).
  DateTime? first;
  final doneDays = <String, Set<String>>{};

  // F-103 도움 동영상 — 메모리에만(기본 0건).
  final videos = <String, String>{};

  @override
  String? videoOf(String id) => videos[id];

  @override
  DateTime? get firstDay => first;

  @override
  Set<String> doneOn(DateTime day) => doneDays[dayKey(day)] ?? const {};

  @override
  Set<String> heldOn(DateTime day) => {
        ..._held,
        if (isHoliday(day)) for (final i in itemsOn(day)!) if (i.kind == PlanKind.doIt) i.id,
      };

  @override
  Future<bool> toggleHold(DateTime day, String id, DateTime today) async {
    if (!_held.remove(id)) _held.add(id);
    return true;
  }
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('chaerok_plan_screen'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<_Store> show(WidgetTester t, {Map<int, String> reviews = const {}, List<PlanItem>? items}) async {
    // 달력·목록·평가 칸이 한 화면에 다 보이게 — ListView는 화면 밖 칸을 만들지 않는다.
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = items == null ? _Store(tmp) : _Store(tmp, items: items);
    reviews.forEach((day, text) => s._mem[dayKey(d(day))] = text);
    await t.pumpWidget(MaterialApp(home: PlanScreen(store: s, now: () => DateTime(2026, 11, 13, 21, 4))));
    await t.pump();
    return s;
  }

  final field = find.byKey(const ValueKey('review-field'));
  Finder day(int n) => find.text('$n').first;

  testWidgets('F-037 통계 아이콘을 누르면 통계 화면에 이번 달 항목 줄', (t) async {
    await show(t);
    await t.tap(find.byKey(const ValueKey('plan-stats')));
    await t.pumpAndSettle();
    expect(find.text('계획 통계'), findsOneWidget);
    expect(find.text('2026-11-01 ~ 11-13 (13일)'), findsOneWidget);
    // 11-01~13 평일 9일 — 운동은 평일 목록에도, 쉬는 날 목록에도 있어 13일 모두 해야 한 날.
    expect(find.text('0 / 13일'), findsOneWidget);
    expect(find.text('회사'), findsOneWidget);
  });

  testWidgets('F-042 오늘 목록에 🔥 연속·놓침 문구, 두 번 연속 놓친 날 달력 점 / 다른 날을 고르면 목록 표시 0', (t) async {
    final s = _Store(tmp)
      ..first = d(10)
      ..doneDays.addAll({
        '2026-11-10': {'p1', 'p2', 'p3'},
        '2026-11-11': {'p1', 'p3'},
        '2026-11-12': {'p1', 'p3'},
      });
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: PlanScreen(store: s, now: () => DateTime(2026, 11, 13, 21, 4))));
    await t.pump();
    // 오늘 11-13 아직: 운동·야식 3일 연속 / 회사는 11·12 놓침 → 2회 연속 놓침, 12일 칸에 점
    expect(find.textContaining('🔥'), findsNWidgets(2));
    expect((t.widget<Text>(find.byKey(const ValueKey('streak-p1')))).data, '🔥 3일');
    expect((t.widget<Text>(find.byKey(const ValueKey('miss-p2')))).data, '2회 연속 놓침');
    expect(find.byKey(const ValueKey('miss-p1')), findsNothing);
    expect(find.byKey(const ValueKey('miss-dot-2026-11-12')), findsOneWidget);
    expect(find.byKey(const ValueKey('miss-dot-2026-11-11')), findsNothing);
    await t.tap(day(12));
    await t.pump();
    expect(find.textContaining('🔥'), findsNothing);
    expect(find.byKey(const ValueKey('miss-p2')), findsNothing);
    expect(find.byKey(const ValueKey('miss-dot-2026-11-12')), findsOneWidget);
  });

  testWidgets("F-103 링크 있는 DO 줄에만 ▶ 1개 → 누르면 그 링크로 열기 1번 / 열 앱이 없으면 문구", (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = _Store(tmp)
      ..videos.addAll({'p1': 'https://youtu.be/a', 'p3': 'https://youtu.be/dont'}); // p3 = DON'T — ▶ 없어야 한다
    final opened = <String>[];
    var answer = true;
    await t.pumpWidget(MaterialApp(
        home: PlanScreen(
            store: s,
            now: () => DateTime(2026, 11, 13, 21, 4),
            openUrl: (url) async {
              opened.add(url);
              return answer;
            })));
    await t.pump();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.byKey(const ValueKey('play-p1')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('play-p1')));
    await t.pump();
    expect(opened, ['https://youtu.be/a']);
    expect(find.text('동영상을 열지 못했습니다'), findsNothing);
    answer = false;
    await t.tap(find.byKey(const ValueKey('play-p1')));
    await t.pump();
    expect(opened, hasLength(2));
    expect(find.text('동영상을 열지 못했습니다'), findsOneWidget);
    expect(s.doneOn(d(13)), isEmpty, reason: '열기만 한다 — 체크는 그대로');
  });

  testWidgets('F-039 정체성 문장이 있으면 달력 위 칸에 한 줄씩, 0개면 칸 없음', (t) async {
    final s = await show(t);
    expect(find.byKey(const ValueKey('identity-box')), findsNothing);
    s.ids = ['나는 운동하는 사람이다', '나는 읽는 사람이다'];
    await t.tap(day(12)); // 다시 그리게
    await t.pump();
    expect(find.byKey(const ValueKey('identity-box')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('identity-box')), matching: find.byType(Text)), findsNWidgets(2));
    expect(find.text('나는 운동하는 사람이다'), findsOneWidget);
  });

  testWidgets('쓰고 1초 지나면 저장, 그 전엔 저장 안 함', (t) async {
    final s = await show(t);
    await t.enterText(field, '보고서 끝냄');
    await t.pump(const Duration(milliseconds: 900));
    expect(s.saved, isEmpty);
    await t.pump(const Duration(milliseconds: 200));
    expect(s.saved, [('2026-11-13', '보고서 끝냄')]);
    await t.pump();
    expect(find.text('저장됨 · 21:04'), findsOneWidget);
  });

  // 계획 화면이 맨 밑 화면이면 뒤로 = 앱 닫힘이라 dispose가 불린다는 보장이 없다(2026-11-19 spec-checker R1).
  // 앱이 화면에서 내려가는 순간(뒤로·홈·최근 앱에서 밀어 끄기 모두 paused를 거친다) 안 저장한 글을 저장한다.
  testWidgets('1초 전에 앱이 내려가면(paused) 그때 저장 / 고친 게 없으면 저장 0', (t) async {
    final s = await show(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(s.saved, isEmpty, reason: '고친 게 없으면 저장하지 않는다');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.enterText(field, '쓰다가 바로 뒤로');
    await t.pump(const Duration(milliseconds: 300));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(s.saved, [('2026-11-13', '쓰다가 바로 뒤로')]);
    await t.pump(const Duration(seconds: 2));
    expect(s.saved.length, 1, reason: '타이머가 풀려 두 번 저장하지 않는다');
  });

  testWidgets('1초 전에 다른 날짜를 누르면 이전 날 글이 저장되고 칸은 그날 글로', (t) async {
    final s = await show(t, reviews: {10: '10일의 글'});
    await t.enterText(field, '오늘 글');
    await t.tap(day(10));
    await t.pump();
    expect(s.saved, [('2026-11-13', '오늘 글')]);
    expect(t.widget<TextField>(field).controller!.text, '10일의 글');
    await t.pump(const Duration(seconds: 2));
    expect(s.saved.length, 1, reason: '옮겨 간 날은 고치지 않았으니 저장 없음');
  });

  testWidgets('F-025 항목을 길게 누르면 보류 표시·체크 칸 꺼짐·완료 분모 줄어듦, 다시 길게 누르면 해제', (t) async {
    await show(t);
    Finder box(String title) => find.widgetWithText(CheckboxListTile, title);
    expect(find.text('0 / 2 완료'), findsOneWidget);
    expect(t.widget<CheckboxListTile>(box('회사')).onChanged, isNotNull);
    await t.longPress(find.text('회사'));
    await t.pump();
    expect(find.text('0 / 1 완료'), findsOneWidget);
    expect(find.text('보류'), findsOneWidget);
    expect(t.widget<CheckboxListTile>(box('회사')).onChanged, isNull);
    expect(t.widget<CheckboxListTile>(box('운동')).onChanged, isNotNull);
    await t.longPress(find.text('회사'));
    await t.pump();
    expect(find.text('0 / 2 완료'), findsOneWidget);
    expect(find.text('보류'), findsNothing);
  });

  testWidgets("F-026 그날 목록: DO 묶음 위 · DON'T 묶음 아래, 묶음마다 N / M", (t) async {
    await show(t);
    final doHead = find.text('DO');
    final dontHead = find.text("DON'T");
    expect(doHead, findsOneWidget);
    expect(dontHead, findsOneWidget);
    expect(find.text('0 / 2 완료'), findsOneWidget);
    expect(find.text('0 / 1 지킴'), findsOneWidget);
    final yDo = t.getTopLeft(doHead).dy, yDont = t.getTopLeft(dontHead).dy;
    expect(yDo < t.getTopLeft(find.text('운동')).dy, isTrue);
    expect(t.getTopLeft(find.text('회사')).dy < yDont, isTrue);
    expect(yDont < t.getTopLeft(find.text('야식')).dy, isTrue);
  });

  testWidgets("F-026 DON'T 항목이 없으면 DON'T 묶음 없음", (t) async {
    await show(t, items: const [PlanItem('p1', '운동')]);
    expect(find.text('DO'), findsOneWidget);
    expect(find.text("DON'T"), findsNothing);
  });

  const holidayHint = '주말·휴일 — 보류된 계획은 길게 눌러 그날만 풀 수 있습니다';

  testWidgets("F-031 '휴일로 지정' — 평일도 토·일도 단추가 있고, 누르면 그 목록 그대로 DO만 보류 + 풀기 안내", (t) async {
    await show(t);
    final toggle = find.byKey(const ValueKey('holiday-toggle'));
    for (final k in [13, 14, 8]) {
      // 금 · 토(미래) · 일
      await t.tap(day(k));
      await t.pump();
      final titles = [for (final e in t.widgetList<CheckboxListTile>(find.byType(CheckboxListTile))) (e.title! as Text).data];
      expect(find.text('휴일로 지정'), findsOneWidget, reason: '$k일');
      expect(find.text('보류'), findsNothing);
      expect(find.text(holidayHint), findsNothing);
      await t.tap(toggle);
      await t.pump();
      expect([for (final e in t.widgetList<CheckboxListTile>(find.byType(CheckboxListTile))) (e.title! as Text).data], titles);
      expect(find.text('보류'), findsNWidgets(2));
      expect(find.text('휴일 해제'), findsOneWidget);
      expect(find.text(holidayHint), k == 14 ? findsNothing : findsOneWidget, reason: '미래는 보기만 한다는 안내 그대로');
    }
  });

  testWidgets('F-031 옛 휴일(holidays만 있는 파일)은 화면에서도 옛 규칙 — 토·일 고른 계획이 나타나고 해제 단추·안내', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final file = File('${tmp.path}/plans.json');
    writeOldPlans(file, from: '2026-11-02', weekday: ['운동'], weekendOnly: ['등산']);
    addOldHolidays(file, ['2026-11-13']);
    await t.pumpWidget(MaterialApp(home: PlanScreen(store: PlanStore(tmp), now: () => DateTime(2026, 11, 13, 21, 4))));
    await t.pump();
    expect(find.text('등산'), findsOneWidget);
    expect(find.text('보류'), findsOneWidget); // 운동만
    expect(find.text('휴일 해제'), findsOneWidget);
    expect(find.text(holidayHint), findsOneWidget);
    await t.tap(day(12)); // 평일 목요일
    await t.pump();
    expect(find.text('등산'), findsNothing);
    expect(find.text('휴일로 지정'), findsOneWidget);
  });

  testWidgets('미래 날짜는 평가 칸 없음', (t) async {
    await show(t);
    expect(find.text('하루 평가하기'), findsOneWidget);
    await t.tap(day(20));
    await t.pump();
    expect(find.text('하루 평가하기'), findsNothing);
    expect(field, findsNothing);
  });

  testWidgets('평가를 쓴 날을 누르면 말풍선에 그 글, 안 쓴 날은 없음, 말풍선을 누르면 닫힘', (t) async {
    await show(t, reviews: {10: '보고서 초안을 끝냄'});
    final bubble = find.byKey(const ValueKey('review-bubble'));
    await t.tap(day(11));
    await t.pump();
    expect(bubble, findsNothing);
    await t.tap(day(10));
    await t.pump();
    expect(bubble, findsOneWidget);
    expect(find.descendant(of: bubble, matching: find.text('보고서 초안을 끝냄')), findsOneWidget);
    await t.tap(bubble);
    await t.pump();
    expect(bubble, findsNothing);
  });

  // 2026-11-24 사용자: 설정에서 평일·주말 계획을 넣었는데 달력에 안 나왔다 — 맨 밑 계획 화면이 돌아와도 다시 그리지 않았다.
  testWidgets('설정(위 화면)에서 계획을 바꾸고 돌아오면 계획 화면에 바로 보인다', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = PlanStore(tmp); // 진짜 저장소 — 저장이 알리는 것까지 건다
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(
        navigatorKey: nav, home: PlanScreen(store: s, now: () => DateTime(2026, 11, 13, 21, 4))));
    expect(find.text('운동'), findsNothing);
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('설정'))));
    await t.pumpAndSettle();
    // 파일 쓰기는 진짜 비동기라 가짜 시계 밖에서 기다린다.
    await t.runAsync(() => s.saveItems([(null, '운동', PlanKind.doIt)], d(13)));
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(find.text('운동'), findsOneWidget);
  });

  // F-039를 채록에서 옮길 때 saveIdentities가 알리지 않아, 설정에서 쓴 문장이 맨 밑 계획 화면에 안 보였다(성공습관만의 구조).
  testWidgets('F-039 설정(위 화면)에서 정체성 문장을 저장하고 돌아오면 계획 화면에 바로 보인다', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = PlanStore(tmp);
    await t.runAsync(() => s.saveItems([(null, '운동', PlanKind.doIt)], d(13))); // 계획이 있어야 달력 위 칸이 뜬다
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(
        navigatorKey: nav, home: PlanScreen(store: s, now: () => DateTime(2026, 11, 13, 21, 4))));
    expect(find.text('나는 운동하는 사람이다'), findsNothing);
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('설정'))));
    await t.pumpAndSettle();
    await t.runAsync(() => s.saveIdentities(['나는 운동하는 사람이다']));
    nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(find.text('나는 운동하는 사람이다'), findsOneWidget);
  });

  // F-102 바뀜(2026-11-30): 위젯을 누르면 오늘 목록으로. 신호는 네이티브가 주므로 가짜로 넣고, 앱이 다시 앞으로 오는 것은 생명 주기로 흉내 낸다.
  group('F-102 위젯으로 열기', () {
    late bool signal;
    final nav = GlobalKey<NavigatorState>();

    Future<_Store> open(WidgetTester t) async {
      t.view.physicalSize = const Size(800, 460); // 달력도 오늘 카드도 화면보다 길다 — 오늘 목록은 아래에 숨는다
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = _Store(tmp);
      await t.pumpWidget(MaterialApp(
        navigatorKey: nav,
        home: PlanScreen(
          store: s,
          now: () => DateTime(2026, 11, 13, 21, 4),
          takeFocusToday: () async {
            final v = signal;
            signal = false;
            return v;
          },
        ),
      ));
      await t.pumpAndSettle();
      return s;
    }

    Future<void> resume(WidgetTester t) async {
      for (final st in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        t.binding.handleAppLifecycleStateChanged(st);
      }
      for (final st in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(st);
      }
      await t.pumpAndSettle();
    }

    final card = find.byType(Card);
    double bodyTop(WidgetTester t) => t.getRect(find.byType(SingleChildScrollView)).top;

    testWidgets('처음 켤 때 신호가 있으면 오늘 카드가 본문 맨 위 / 없으면 달력부터', (t) async {
      signal = false;
      await open(t);
      expect(t.getTopLeft(card).dy, greaterThan(460));
      await t.pumpWidget(const SizedBox());
      signal = true;
      await open(t);
      expect(t.getTopLeft(card).dy, moreOrLessEquals(bodyTop(t), epsilon: 1));
      expect(find.text('11월 13일 (금) · 오늘'), findsOneWidget);
    });

    testWidgets('다른 달·다른 날을 고르고 설정을 연 채 돌아오면 → 설정이 걷히고 이달·오늘·오늘 카드 맨 위', (t) async {
      signal = false;
      await open(t);
      await t.tap(find.text('12').first);
      await t.pump();
      await t.tap(find.byTooltip('이전 달'));
      await t.pump();
      expect(find.text('2026년 10월'), findsOneWidget);
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('설정'))));
      await t.pumpAndSettle();

      await resume(t); // 신호 없음(아이콘으로 엶) — 그대로
      expect(find.text('설정'), findsOneWidget);

      signal = true;
      await resume(t);
      expect(find.text('설정'), findsNothing);
      expect(find.text('2026년 11월'), findsOneWidget);
      expect(find.text('11월 13일 (금) · 오늘'), findsOneWidget);
      expect(t.getTopLeft(card).dy, moreOrLessEquals(bodyTop(t), epsilon: 1));
    });

    testWidgets('오늘을 보며 쓰던 평가 글은 위젯으로 돌아와도 그대로다', (t) async {
      signal = true;
      final s = await open(t);
      await t.ensureVisible(find.byKey(const ValueKey('review-field')));
      await t.enterText(find.byKey(const ValueKey('review-field')), '쓰는 중');
      s.failSaves = true; // 저장이 안 된 글도 잃지 않는다
      signal = true;
      await resume(t);
      expect(find.text('쓰는 중'), findsOneWidget);
    });
  });

  group('F-114 오늘 화면 알림켜기', () {
    late FakeAlarmDevice device;
    setUp(() {
      initLog(tmp);
      device = FakeAlarmDevice();
    });

    Future<void> open(WidgetTester t) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
          home: PlanScreen(
              store: _Store(tmp), alarms: alarmStoreAt(tmp.path, device), now: () => DateTime(2026, 11, 13, 21, 4))));
      await t.pump();
    }

    final toggle = find.byKey(const ValueKey('alarm-toggle'));
    String label(WidgetTester t) => ((t.widget<TextButton>(toggle)).child! as Text).data!;

    testWidgets('켜진 묶음이 있으면 알림켜기 → enabled:true·알림끄기 / 다시 누르면 enabled:false·알림켜기', (t) async {
      await alarmStoreAt(tmp.path, device).add(const Alarm(days: [1], start: 540, end: 600, every: 30));
      await open(t);
      expect(label(t), '알림켜기');
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(readJson(alarmsFile(tmp.path))['enabled'], isTrue);
      expect(label(t), '알림끄기');
      expect(device.asks, 1, reason: '켤 때 권한을 묻는다');
      expect(find.text('알림 세팅'), findsNothing, reason: '켜진 묶음이 있으면 화면을 옮기지 않는다');
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(readJson(alarmsFile(tmp.path))['enabled'], isFalse);
      expect(label(t), '알림켜기');
    });

    testWidgets("켜진 묶음이 0개면 켜고 '알림 세팅' 화면으로", (t) async {
      await open(t);
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(readJson(alarmsFile(tmp.path))['enabled'], isTrue);
      expect(find.text('알림 세팅'), findsOneWidget);
      expect(find.byKey(const ValueKey('alarm-add')), findsOneWidget);
    });

    testWidgets('알림켜기 → 파일 enabled:true·day=오늘(주입한 시계), 알림끄기 / 시계를 다음 날로 넘기면 알림켜기 / 고른 요일이 아니면 SnackBar',
        (t) async {
      var clock = DateTime(2026, 11, 13, 21, 4); // 금요일
      final alarms = alarmStoreAt(tmp.path, device, now: () => clock);
      await alarms.add(const Alarm(days: [5], start: 540, end: 600, every: 30));
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: PlanScreen(store: _Store(tmp), alarms: alarms, now: () => clock)));
      await t.pump();
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(readJson(alarmsFile(tmp.path)), containsPair('enabled', true));
      expect(readJson(alarmsFile(tmp.path)), containsPair('day', '2026-11-13'));
      expect(label(t), '알림끄기');
      expect(find.text(alarmNotTodayText), findsNothing, reason: '금요일 묶음이라 오늘 울린다');

      clock = DateTime(2026, 11, 14, 0, 1); // 자정을 넘김(토요일)
      await t.tap(day(14)); // 다시 그림 — 새 오늘
      await t.pumpAndSettle();
      expect(label(t), '알림켜기');
      expect(alarms.enabled, isFalse);

      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(readJson(alarmsFile(tmp.path)), containsPair('day', '2026-11-14'));
      expect(label(t), '알림끄기');
      expect(find.text(alarmNotTodayText), findsOneWidget, reason: '토요일은 고른 요일이 아니다');
    });

    testWidgets('오늘이 아닌 날엔 단추 없음', (t) async {
      await open(t);
      expect(toggle, findsOneWidget);
      await t.tap(day(12));
      await t.pump();
      expect(toggle, findsNothing);
    });
  });

  group('F-115 타이머 버튼 줄', () {
    late FakeTimerDevice device;
    late DateTime clock;
    setUp(() {
      initLog(tmp);
      device = FakeTimerDevice();
      clock = DateTime(2026, 11, 13, 21, 4);
    });

    Future<void> open(WidgetTester t, {List<int> timers = const [300, 600, 30]}) async {
      final s = timerStoreAt(tmp.path, device, now: () => clock);
      for (final x in timers) {
        await s.add(x);
      }
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: PlanScreen(store: _Store(tmp), timers: s, now: () => clock)));
      await t.pump();
    }

    Finder btn(int i) => find.byKey(ValueKey('timer-btn-$i'));
    String label(WidgetTester t, int i) => t.widget<Text>(find.descendant(of: btn(i), matching: find.byType(Text))).data!;
    List<String> labels(WidgetTester t) => [for (var i = 0; btn(i).evaluate().isNotEmpty; i++) label(t, i)];

    Future<void> press(WidgetTester t, int i) async {
      await t.tap(btn(i));
      await t.pump();
    }

    /// 주입한 시계와 화면 시계를 함께 [d]만큼 흘린다.
    Future<void> pass(WidgetTester t, Duration d) async {
      clock = clock.add(d);
      await t.pump(d);
    }

    testWidgets('0개면 버튼 줄 없음', (t) async {
      await open(t, timers: const []);
      expect(find.byKey(const ValueKey('timer-bar')), findsNothing);
    });

    testWidgets('300·600·30초면 버튼 글 5:00·10:00·0:30 순서 / 다른 날짜로 옮겨도 같은 버튼', (t) async {
      await open(t);
      expect(labels(t), ['5:00', '10:00', '0:30']);
      await t.tap(day(12));
      await t.pump();
      expect(labels(t), ['5:00', '10:00', '0:30']);
      await t.tap(find.byTooltip('다음 달'));
      await t.pump();
      expect(labels(t), ['5:00', '10:00', '0:30']);
    });

    testWidgets('깨진 timers.json이면 버튼 줄 없음', (t) async {
      writeTimers(tmp.path, '{"timers": [300, 6000]}');
      await open(t, timers: const []);
      expect(find.byKey(const ValueKey('timer-bar')), findsNothing);
    });

    testWidgets('(변이) 누르면 startTimer(번호·초) 한 번 → 1초 뒤 ■ 9:59 / 다시 누르면 cancelTimer 한 번·원래 글 / 다른 버튼이면 새 번호로 startTimer, 앞 버튼 원래 글 / 끝 시각이 지나면 원래 글',
        (t) async {
      await open(t);
      await press(t, 1);
      expect(device.starts, [(1, 600)]);
      expect(device.asks, 1);
      expect(label(t, 1), '■ 10:00');
      await pass(t, const Duration(seconds: 1));
      expect(label(t, 1), '■ 9:59');

      await press(t, 1);
      expect(device.cancels, 1);
      expect(device.starts, hasLength(1), reason: '취소는 시작하지 않는다');
      expect(labels(t), ['5:00', '10:00', '0:30']);

      await press(t, 1);
      await press(t, 2);
      expect(device.starts, [(1, 600), (1, 600), (2, 30)]);
      expect(device.cancels, 1, reason: '바꿔 시작은 Kotlin이 바꿔 건다 — cancelTimer 없음');
      expect(labels(t), ['5:00', '10:00', '■ 0:30']);

      await pass(t, const Duration(seconds: 29));
      expect(label(t, 2), '■ 0:01');
      await pass(t, const Duration(seconds: 1));
      expect(labels(t), ['5:00', '10:00', '0:30'], reason: '끝 시각이 지나면 원래 글');
      expect(device.cancels, 1, reason: '끝난 것은 취소하지 않는다(울림은 Kotlin)');
    });

    testWidgets('앱을 열 때 timerState가 (번호 1·600초·남은 5000밀리초)면 둘째 버튼 ■ 0:05 / 없음이면 모두 원래 글', (t) async {
      device.state = {'index': 1, 'seconds': 600, 'remainingMs': 5000};
      await open(t);
      expect(labels(t), ['5:00', '■ 0:05', '0:30']);
      await pass(t, const Duration(seconds: 5));
      expect(labels(t), ['5:00', '10:00', '0:30']);

      device.state = null;
      await t.pumpWidget(const SizedBox());
      await open(t, timers: const []);
      expect(labels(t), ['5:00', '10:00', '0:30']);
    });

    testWidgets('앞으로 다시 올 때 timerState를 다시 받는다', (t) async {
      await open(t);
      expect(labels(t), ['5:00', '10:00', '0:30']);
      device.state = {'index': 0, 'seconds': 300, 'remainingMs': 61000};
      for (final st in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.hidden, AppLifecycleState.inactive]) {
        t.binding.handleAppLifecycleStateChanged(st);
      }
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(label(t, 0), '■ 1:01');
    });

    testWidgets('알림 권한이 거부되면 startTimer를 부르지 않고 SnackBar 문구', (t) async {
      device.granted = false;
      await open(t);
      await press(t, 0);
      await t.pump();
      expect(device.asks, 1);
      expect(device.starts, isEmpty);
      expect(find.text(timerPermissionText), findsOneWidget);
      expect(label(t, 0), '5:00');
    });
  });

  group('F-116 수면 — 달력 칸 맨 아래·하루 카드 맨 위', () {
    setUp(() => initLog(tmp));

    /// 실제 plans/sleep.json을 쓴 뒤 화면을 띄운다(오늘 11-13). 목표는 파일 없음 = 420분.
    Future<SleepStore> open(WidgetTester t, Object? sleepFile) async {
      writeSleepFile(tmp.path, sleepFile);
      final sleep = sleepStoreAt(tmp.path, FakeSleepDevice(), now: () => DateTime(2026, 11, 13, 21, 4));
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
          MaterialApp(home: PlanScreen(store: _Store(tmp), sleep: sleep, now: () => DateTime(2026, 11, 13, 21, 4))));
      await t.pump();
      return sleep;
    }

    Finder cell(String day) => find.byKey(ValueKey('sleep-cell-$day'));
    String cellText(WidgetTester t, String day) => t.widget<Text>(cell(day)).data!;
    final anySleepCell =
        find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('sleep-cell-'));
    final dayLine = find.byKey(const ValueKey('sleep-day'));

    testWidgets('(변이) 목표 420분에 432분인 날 🌙7:12, 340분인 날 5:40, 기록 없는 날·미래는 없음 / 목표 300분이면 340분인 날도 🌙5:40',
        (t) async {
      final sleep = await open(t, {'2026-11-10': 432, '2026-11-11': 340, '2026-11-20': 400});
      expect(cellText(t, '2026-11-10'), '🌙7:12');
      expect(cellText(t, '2026-11-11'), '5:40');
      expect(cell('2026-11-12'), findsNothing);
      expect(cell('2026-11-20'), findsNothing, reason: '미래는 수면 글 없음');
      expect(anySleepCell, findsNWidgets(2));
      expect(sleep.setGoal(300), isNull);
      await t.pump();
      expect(cellText(t, '2026-11-11'), '🌙5:40');
      expect(cellText(t, '2026-11-10'), '🌙7:12');
    });

    testWidgets('(변이) 깨진 sleep.json이면 달력·하루 카드 수면 글 없음', (t) async {
      await open(t, '{"2026-11-10": 2000}');
      expect(anySleepCell, findsNothing);
      await t.tap(day(10));
      await t.pump();
      expect(dayLine, findsNothing);
    });

    testWidgets('하루 카드: 432분이면 ✓ 줄, 340분이면 ✗ 줄, 기록 없는 날은 줄 없음', (t) async {
      await open(t, {'2026-11-10': 432, '2026-11-11': 340});
      expect(dayLine, findsNothing, reason: '오늘(11-13)은 기록 없음');
      await t.tap(day(10));
      await t.pump();
      expect(t.widget<Text>(dayLine).data, '🌙 수면 7시간 12분 · 목표 7시간 ✓');
      await t.tap(day(11));
      await t.pump();
      expect(t.widget<Text>(dayLine).data, '🌙 수면 5시간 40분 · 목표 7시간 ✗');
      await t.tap(day(12));
      await t.pump();
      expect(dayLine, findsNothing);
    });
  });
}
