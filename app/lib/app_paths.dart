/// 앱 files 폴더 안 저장 위치 — Dart 안에서는 이름을 여기 한 곳에서만 조합한다(위젯 요약 이름은 Kotlin `PlanWidget`도 쓴다 — `widget_contract_test`가 대조).
/// 이름의 근거는 docs/SCHEMA.md '폰 안의 폴더 나무'. 이름을 바꾸면 폰에 쌓인 계획을 못 읽는다(`app_paths_test`가 고정).
library;

import 'dart:io';

/// [AppPaths.plans] 안의 계획 파일(사용자 데이터).
const planFileName = 'plans.json';

/// [AppPaths.plans] 안의 하루 평가 파일(사용자 데이터, F-024).
const reviewFileName = 'reviews.json';

/// [AppPaths.plans] 안의 하루 AI 코멘트 파일(사용자 데이터, F-112 — SCHEMA 변경 이력 2026-12-06).
const aiCommentsFileName = 'ai_comments.json';

/// [AppPaths.settings] 안의 설정 값 파일(사용자 설정, F-111 — 값 하나에 파일 하나). 채록 시절 같은 이름 파일이 남아 있으면 그대로 읽는다.
const apiKeyFileName = 'gemini_api_key.txt';
const settingsPasswordFileName = 'settings_password.txt';
const dayPromptFileName = 'ai_prompt_day.txt';
const periodPromptFileName = 'ai_prompt_period.txt';

/// [AppPaths.settings] 안의 알림 세팅 파일(사용자 설정, F-114 — SCHEMA 변경 이력 2026-12-07). 묶음 목록이라 값 하나에 파일 하나(.txt)가 아니다.
const alarmsFileName = 'alarms.json';

/// [AppPaths.settings] 안의 타이머 파일(사용자 설정, F-115 — SCHEMA 변경 이력 2026-12-08). 목록이라 값 하나에 파일 하나(.txt)가 아니다.
const timersFileName = 'timers.json';

/// [AppPaths.plans] 안의 수면 사본(사용자 데이터, F-116 — SCHEMA 변경 이력 2026-12-12). 깬 날 → 총 수면 분.
const sleepFileName = 'sleep.json';

/// [AppPaths.settings] 안의 수면 목표(사용자 설정, F-116 — 값 하나에 파일 하나, 분 한 줄).
const sleepGoalFileName = 'sleep_goal.txt';

/// [AppPaths.settings] 안의 F-117 친구 채팅 값(사용자 설정 — SCHEMA 변경 이력 2026-12-17, 값 하나에 파일 하나).
/// 방 초대 코드 · 닉네임 · 마지막으로 읽은 메시지의 서버 시각(밀리초). 방 나가기 때 셋 다 지운다.
const chatRoomFileName = 'chat_room.txt';
const chatNameFileName = 'chat_name.txt';
const chatReadFileName = 'chat_read.txt';

/// files 폴더의 앱 로그(산출물 — 1MB 넘으면 `.1`로 밀어 둔다).
const logFileName = 'chaerok.log';

class AppPaths {
  const AppPaths(this.root);

  /// 앱 files 폴더 경로.
  final String root;

  /// 계획([planFileName])·하루 평가([reviewFileName]).
  Directory get plans => Directory('$root/plans');

  /// F-112 하루 AI 코멘트([aiCommentsFileName]) — 계획 폴더 안, 계획·평가와 따로 파일.
  File get aiComments => File('$root/plans/$aiCommentsFileName');

  /// F-111 AI 설정 값(키·비밀번호·프롬프트 — 값 하나에 파일 하나).
  Directory get settings => Directory('$root/settings');

  /// F-114 알림 세팅([alarmsFileName]) — 전체 켜기 + 묶음 목록.
  File get alarms => File('$root/settings/$alarmsFileName');

  /// F-114 한 주의 울릴 시각(산출물 — [alarms]에서 다시 만든다). 알람 수신기(Kotlin `AlarmReceiver`)가 같은 이름을 읽는다.
  File get alarmWeekly => File('$root/alarm/weekly.json');

  /// F-115 타이머 목록([timersFileName]) — 초, 만든 순서.
  File get timers => File('$root/settings/$timersFileName');

  /// F-115 도는 타이머(산출물 — Kotlin `TimerReceiver`만 읽고 쓴다, Dart는 채널 `timerState`로만 본다). 이름은 `timer_contract_test`가 Kotlin과 대조한다.
  File get timerRunning => File('$root/timer/running.json');

  /// F-116 수면 사본([sleepFileName]) — 헬스 커넥트에서 읽은 값, 계획·평가와 따로 파일.
  File get sleep => File('$root/plans/$sleepFileName');

  /// F-116 수면 목표([sleepGoalFileName]) — 분 한 줄.
  File get sleepGoal => File('$root/settings/$sleepGoalFileName');

  /// F-117 채팅 방 코드([chatRoomFileName]).
  File get chatRoom => File('$root/settings/$chatRoomFileName');

  /// F-117 채팅 닉네임([chatNameFileName]).
  File get chatName => File('$root/settings/$chatNameFileName');

  /// F-117 채팅 읽은 시각([chatReadFileName]).
  File get chatRead => File('$root/settings/$chatReadFileName');

  /// F-102 홈 화면 위젯 요약(산출물). 위젯(Kotlin `PlanWidget`)이 같은 이름을 읽는다.
  File get widgetSummary => File('$root/widget/today.json');

  /// F-118 위젯 빨간 점(산출물 — 있으면 점, 내용은 켠 시각 밀리초). 앱(`chat_dot.dart`)만 쓰고 지우며 위젯(Kotlin `PlanWidget`)은 있는지만 본다.
  File get chatDot => File('$root/widget/chat_dot.txt');
}
