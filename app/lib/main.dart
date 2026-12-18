// '성공습관' — 계획 달력 전용 앱. 화면은 계획(맨 밑)·채팅(F-117)·설정·도움말이다.
// 수집·목록·공유(채록 기능)는 2026-11-21에 다른 저장소(M채록, `chaerok_phone`)로 갈라졌다 — 여기에는 소스가 없다.
import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'ai_comments.dart';
import 'ai_settings.dart';
import 'alarm_settings.dart';
import 'app_menu.dart';
import 'app_paths.dart';
import 'chat_dot.dart';
import 'chat_local.dart';
import 'chat_room.dart';
import 'chat_screen.dart';
import 'gemini.dart';
import 'help_screen.dart';
import 'log.dart';
import 'plan_screen.dart';
import 'plans.dart';
import 'platform.dart';
import 'settings_screen.dart';
import 'sleep_store.dart';
import 'theme.dart';
import 'timer_settings.dart';
import 'widget_summary.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final files = Directory(await androidFilesDir());
  initLog(files);
  FlutterError.onError = (d) {
    logError('Flutter 오류', d.exception, d.stack);
    FlutterError.presentError(d);
  };
  final paths = AppPaths(files.path);
  // 계획 화면·설정 편집이 같은 것을 써야 한쪽에서 바꾼 것이 다른 쪽에 바로 보인다.
  final plans = PlanStore(paths.plans);
  try {
    await plans.mergeFromToday(DateTime.now()); // F-108 평일·주말로 나뉜 목록이면 오늘부터 하나로
  } on Object catch (e, st) {
    // 앱은 계속 띄운다 — 옮기기 전 목록으로 보이고, 다음 저장이나 다음 시작 때 옮긴다.
    logError('계획 합치기 실패', e, st);
  }
  try {
    await plans.adoptDontDefault(DateTime.now()); // F-026 바뀜: 옛 파일이면 오늘부터 DON'T 기본 지킴
  } on Object catch (e, st) {
    // 앱은 계속 띄운다 — 옛 규칙(체크한 DON'T만 지킴)으로 보이고, 다음 실행에서 다시 시도한다.
    logError("DON'T 기본 지킴 시작 실패", e, st);
  }
  // F-102 홈 화면 위젯 요약 — 계획이 바뀔 때·앱이 다시 앞으로 올 때 다시 쓴다.
  final widgetSync = WidgetSync(plans, paths.widgetSummary)..start();
  await widgetSync.sync();
  // F-111~113 AI 코멘트 — 설정 값(settings/)·하루 코멘트(plans/ai_comments.json)는 계획과 따로 파일.
  final ai = AiKit(settings: AiSettings(paths.settings), comments: AiCommentStore(paths.aiComments), gemini: Gemini());
  // F-114 알림 — 설정(settings/alarms.json)에서 한 주의 울릴 시각(alarm/weekly.json)을 다시 쓰고 알람 수신기에 다시 걸게 한다.
  final alarms = AlarmStore(paths.alarms, paths.alarmWeekly);
  await alarms.sync();
  // F-115 타이머 — 목록은 settings/timers.json, 도는 타이머는 Kotlin TimerReceiver가 쥔다(계획 화면이 열릴 때 상태를 받는다).
  final timers = TimerStore(paths.timers);
  // F-116 수면 — 사본 plans/sleep.json·목표 settings/sleep_goal.txt. 앱 시작·다시 앞으로 올 때 헬스 커넥트에서 최근 35일을 읽는다
  // (기다리지 않는다 — 읽는 동안에도 저장된 사본으로 화면을 띄운다).
  final sleep = SleepStore(paths.sleep, paths.sleepGoal)..start();
  // F-117 친구 채팅 — 폰 쪽 값은 settings/chat_*.txt, 메시지는 사용자의 Firebase. Firebase는 계획 화면을 띄운 뒤 초기화한다
  // (실패해도 계획 기능은 그대로 — 로그 1줄, 채팅 화면만 "연결하지 못했습니다").
  // F-118 위젯 빨간 점 — 산출물 widget/chat_dot.txt(앱이 살아 있을 때만 켜고 끈다).
  final chat = ChatKit(ChatLocal(roomFile: paths.chatRoom, nameFile: paths.chatName, readFile: paths.chatRead), dot: ChatDot(paths.chatDot, refresh: refreshWidget));
  runApp(ChaerokApp(plans: plans, ai: ai, alarms: alarms, timers: timers, sleep: sleep, chat: chat));
  unawaited(_connectChat(chat));
}

/// 안드로이드는 `google-services.json`(gradle 플러그인이 앱에 넣는다)에서 설정을 읽는다 — `firebase_options.dart`를 두지 않는다.
Future<void> _connectChat(ChatKit chat) async {
  try {
    await Firebase.initializeApp();
  } on Object catch (e, st) {
    logError('Firebase 초기화 실패 — 채팅만 안 됨, 계획 기능은 그대로', e, st);
    chat.unavailable();
    return;
  }
  await chat.connect(FirebaseFirestore.instance, FirebaseAuth.instance);
}

class ChaerokApp extends StatelessWidget {
  const ChaerokApp({super.key, required this.plans, this.ai, this.alarms, this.timers, this.sleep, this.chat});

  /// F-016 계획 — 첫 화면이자 설정 화면의 내용.
  final PlanStore plans;

  /// F-111~113 AI 코멘트(main이 늘 넣는다 — null이면 AI 버튼·설정 묶음이 없다).
  final AiKit? ai;

  /// F-114 알림 세팅(main이 늘 넣는다 — null이면 '알림' 묶음·오늘 화면 단추가 없다).
  final AlarmStore? alarms;

  /// F-115 타이머(main이 늘 넣는다 — null이면 '타이머' 묶음·계획 화면 버튼 줄이 없다).
  final TimerStore? timers;

  /// F-116 수면(main이 늘 넣는다 — null이면 '수면' 묶음·달력 수면 글이 없다).
  final SleepStore? sleep;

  /// F-117 친구 채팅(main이 늘 넣는다 — null이면 ⋯ 메뉴에 '채팅'이 없다).
  final ChatKit? chat;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '성공습관',
      theme: chaerokTheme(Brightness.light),
      darkTheme: chaerokTheme(Brightness.dark),
      // F-017 ⋯ 메뉴 — Navigator 바깥에 두어 쌓인 모든 화면이 찾는다.
      builder: (ctx, child) => AppNav(
        // 맨 밑 화면이 계획이라 메뉴의 '계획'은 위를 걷어내고 내려간다(같은 화면을 둘 만들지 않는다).
        openPlan: (c) => Navigator.of(c).popUntil((r) => r.isFirst),
        openChat: chat == null ? null : (c) => _push(c, ChatScreen(kit: chat!)),
        chatUnread: chat?.unread,
        openSettings: (c) => _push(c, SettingsScreen(plans: plans, ai: ai?.settings, alarms: alarms, timers: timers, sleep: sleep)),
        openHelp: (c) => _push(c, const HelpScreen()),
        child: guardTextScale(ctx, child),
      ),
      home: PlanScreen(store: plans, ai: ai, alarms: alarms, timers: timers, sleep: sleep),
    );
  }

  static void _push(BuildContext c, Widget page) =>
      Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => page));
}
