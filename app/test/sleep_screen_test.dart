// F-116 설정 '수면' 묶음 — 상태별 오른쪽 글·권한 요청·목표 고르기. 저장은 실제 파일(settings/sleep_goal.txt), 채널은 가짜.
// 모양(줄 배치·고르기 창)은 사용자 실테스트.
import 'dart:io';

import 'package:chaerok/log.dart';
import 'package:chaerok/plans.dart';
import 'package:chaerok/settings_screen.dart';
import 'package:chaerok/sleep_screen.dart';
import 'package:chaerok/sleep_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sleep_fakes.dart';

void main() {
  late Directory tmp;
  late FakeSleepDevice device;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('chaerok_sleep_screen');
    initLog(tmp);
    device = FakeSleepDevice();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<SleepStore> open(WidgetTester t) async {
    final s = sleepStoreAt(tmp.path, device, now: () => DateTime(2026, 12, 12, 9));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [SleepSettingsSection(store: s)]))));
    await s.refresh();
    await t.pump();
    return s;
  }

  String linkText(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('sleep-link-state'))).data!;
  String goalText(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('sleep-goal-state'))).data!;

  testWidgets('오른쪽 글 — 권한 있음 연결됨 / 권한 없음 연결 안 됨 / 헬스 커넥트 없음 쓸 수 없음', (t) async {
    final s = await open(t);
    expect(linkText(t), '연결됨');
    device.granted = false;
    await s.refresh();
    await t.pump();
    expect(linkText(t), '연결 안 됨');
    device.sdk = 1;
    await s.refresh();
    await t.pump();
    expect(linkText(t), '쓸 수 없음');
  });

  testWidgets('쓸 수 없음을 누르면 SnackBar "이 폰에서는 헬스 커넥트를 쓸 수 없습니다", 권한을 묻지 않는다', (t) async {
    device.sdk = 1;
    await open(t);
    await t.tap(find.byKey(const ValueKey('sleep-link-tile')));
    await t.pump();
    expect(find.text(sleepUnavailableText), findsOneWidget);
    expect(device.asks, 0);
  });

  testWidgets('연결 안 됨을 누르면 권한 요청 — 거부면 SnackBar 문구 + 연결 안 됨 / 허용이면 연결됨', (t) async {
    device.granted = false;
    await open(t);
    expect(linkText(t), '연결 안 됨');
    device.answer = false;
    await t.tap(find.byKey(const ValueKey('sleep-link-tile')));
    await t.pump();
    expect(device.asks, 1);
    expect(find.text(sleepDeniedText), findsOneWidget);
    expect(linkText(t), '연결 안 됨');

    device
      ..answer = true
      ..granted = true;
    await t.tap(find.byKey(const ValueKey('sleep-link-tile')));
    await t.pump();
    expect(device.asks, 2);
    expect(linkText(t), '연결됨');
    expect(device.reads, hasLength(1));
  });

  testWidgets('수면 목표 오른쪽 7시간 → 고르기 창에서 7시간 30분 → 오른쪽 7시간 30분, 파일 450', (t) async {
    await open(t);
    expect(goalText(t), '7시간');
    await t.tap(find.byKey(const ValueKey('sleep-goal-tile')));
    await t.pumpAndSettle();
    expect(find.byType(SimpleDialogOption), findsNWidgets(13));
    await t.tap(find.byKey(const ValueKey('sleep-goal-450')));
    await t.pumpAndSettle();
    expect(goalText(t), '7시간 30분');
    expect(goalFile(tmp.path).readAsStringSync().trim(), '450');
  });

  testWidgets('설정 화면에 수면 묶음은 sleep을 넣을 때만', (t) async {
    final plans = PlanStore(Directory('${tmp.path}/plans'));
    await t.pumpWidget(MaterialApp(home: SettingsScreen(plans: plans)));
    expect(find.byType(SleepSettingsSection), findsNothing);
    final s = sleepStoreAt(tmp.path, device);
    await t.pumpWidget(MaterialApp(home: SettingsScreen(plans: plans, sleep: s)));
    expect(find.byType(SleepSettingsSection), findsOneWidget);
    expect(find.text('수면'), findsOneWidget);
  });
}
