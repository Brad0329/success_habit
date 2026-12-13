/// 채널 "chaerok/app"(MainActivity.kt) — 앱이 쓰는 기기 기능은 앱 files 폴더 경로·F-103 링크 열기·F-102 위젯으로 열렸는지·
/// AI 코멘트 공유(깔린 앱 찾기·그 앱으로 글 보내기, 여기)·F-114 알림(다시 걸기·알림 권한 묻기/보기·앱 알림 설정 열기, 여기)·
/// F-115 타이머(시작·취소·도는 상태·전체 화면 알림 허용 보기/열기, 여기)·F-116 수면(헬스 커넥트 상태·권한 묻기·읽기, 여기)과 F-102 위젯 다시 그리기(`widget_summary.dart`)다.
library;

import 'package:flutter/services.dart';

const _channel = MethodChannel('chaerok/app');

/// 앱 files 폴더 경로(계획·로그·위젯 요약이 여기 쌓인다).
Future<String> androidFilesDir() async => (await _channel.invokeMethod<String>('filesDir'))!;

/// F-103 링크를 기기가 고른 앱(유튜브 앱, 없으면 브라우저)으로 연다. 열 앱이 없으면 false.
/// 링크 열기에는 우리 앱이 통신하지 않는다 — 여는 앱이 자기 권한으로 받는다(우리 앱의 통신은 AI 코멘트의 `gemini.dart` 한 곳).
Future<bool> openExternalUrl(String url) async => (await _channel.invokeMethod<bool>('openUrl', url)) ?? false;

/// F-102 홈 화면 위젯을 눌러 열렸으면 true — 한 번 물으면 지워진다.
Future<bool> takeFocusToday() async => (await _channel.invokeMethod<bool>('takeFocusToday')) ?? false;

/// AI 코멘트 공유 — [packages] 중 폰에 깔려 있고 글 공유(ACTION_SEND text/plain)를 받는 앱의 패키지 이름.
Future<List<String>> shareTargets(List<String> packages) async =>
    (await _channel.invokeListMethod<String>('shareTargets', packages)) ?? const [];

/// AI 코멘트 공유 — [package] 앱으로 글을 바로 보낸다(안드로이드 공유 창을 거치지 않음). 보낼 수 없으면 false.
Future<bool> shareText(String package, String text) async =>
    (await _channel.invokeMethod<bool>('shareText', {'package': package, 'text': text})) ?? false;

/// F-114 알람 수신기에게 `alarm/weekly.json`을 다시 읽어 다음 한 개를 걸라고 한다(빈 목록이면 걸린 알람을 지운다).
Future<void> scheduleAlarm() => _channel.invokeMethod<void>('scheduleAlarm');

/// F-114 알림 표시 권한을 묻는다(안드로이드 13 미만·이미 허용이면 묻지 않고 true). 거부면 false.
Future<bool> requestNotificationPermission() async =>
    (await _channel.invokeMethod<bool>('requestNotificationPermission')) ?? false;

/// F-114 지금 이 앱의 알림이 보이는가(권한 거부·앱 알림 끔이면 false).
Future<bool> notificationsEnabled() async => (await _channel.invokeMethod<bool>('notificationsEnabled')) ?? false;

/// F-114 이 앱의 알림 설정 화면을 연다.
Future<void> openNotificationSettings() => _channel.invokeMethod<void>('openNotificationSettings');

/// F-115 타이머 시작 — Kotlin `TimerReceiver`가 [seconds]초 뒤 울릴 알람을 건다(도는 것이 있으면 바꿔 건다 — 한 번에 하나).
/// [index]는 몇 번째 버튼(0부터) — 앱을 다시 열 때 [timerState]가 돌려준다.
Future<void> startTimer(int index, int seconds) =>
    _channel.invokeMethod<void>('startTimer', {timerIndexKey: index, timerSecondsKey: seconds});

/// F-115 도는 타이머를 취소한다(없으면 아무것도 안 한다).
Future<void> cancelTimer() => _channel.invokeMethod<void>('cancelTimer');

/// F-115 도는 타이머 — `{index, seconds, remainingMs}`(키는 아래 상수), 없으면(끝남·재부팅·취소) null.
Future<Map<String, Object?>?> timerState() async =>
    (await _channel.invokeMethod<Map<Object?, Object?>>('timerState'))?.cast<String, Object?>();

/// F-115 채널 인자·결과 키 — Kotlin `MainActivity`·`TimerReceiver`와 같다(`timer_contract_test`).
const timerIndexKey = 'index';
const timerSecondsKey = 'seconds';
const timerRemainingKey = 'remainingMs';

/// F-115 전체 화면 알림(잠금 화면 위 해제 화면)을 띄울 수 있는가 — 안드로이드 14 미만은 늘 true.
Future<bool> canUseFullScreenIntent() async =>
    (await _channel.invokeMethod<bool>('canUseFullScreenIntent')) ?? false;

/// F-115 이 앱의 전체 화면 알림 허용 화면을 연다(안드로이드 14+, 그 아래는 앱 알림 설정).
Future<void> openFullScreenIntentSettings() => _channel.invokeMethod<void>('openFullScreenIntentSettings');

/// F-116 헬스 커넥트 상태 — `{sdk, granted}`(키는 아래 상수). sdk = `HealthConnectClient.getSdkStatus`(1 없음·2 설치/업데이트 필요·3 쓸 수 있음),
/// granted = 수면 읽기 권한이 있나(sdk가 3이 아니면 늘 false).
Future<Map<String, Object?>?> sleepStatus() async =>
    (await _channel.invokeMethod<Map<Object?, Object?>>('sleepStatus'))?.cast<String, Object?>();

/// F-116 수면 읽기 권한을 묻는다(헬스 커넥트 권한 창). 부여되면 true.
Future<bool> requestSleepPermission() async => (await _channel.invokeMethod<bool>('requestSleepPermission')) ?? false;

/// F-116 [from]~[to](밀리초) 사이의 수면 세션 원자료 — 세션마다 `{start, end, endOffset, stages}`(키는 아래 상수),
/// stages = `[[시작 밀리초, 끝 밀리초, 종류 번호], …]`. Kotlin이 페이지를 끝까지 받아 돌려준다. 계산은 `sleep.dart`.
Future<List<Object?>> readSleep(int from, int to) async =>
    (await _channel.invokeListMethod<Object?>('readSleep', {sleepFromKey: from, sleepToKey: to})) ?? const [];

/// F-116 채널 인자·결과 키 — Kotlin `MainActivity`와 같다(`sleep_contract_test`).
const sleepSdkKey = 'sdk';
const sleepGrantedKey = 'granted';
const sleepFromKey = 'from';
const sleepToKey = 'to';
const sleepStartKey = 'start';
const sleepEndKey = 'end';
const sleepEndOffsetKey = 'endOffset';
const sleepStagesKey = 'stages';
