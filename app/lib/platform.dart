/// 채널 "chaerok/app"(MainActivity.kt) — 앱이 쓰는 기기 기능은 앱 files 폴더 경로·F-103 링크 열기·F-102 위젯으로 열렸는지·
/// AI 코멘트 공유(깔린 앱 찾기·그 앱으로 글 보내기, 여기)와 F-102 위젯 다시 그리기(`widget_summary.dart`)다.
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
