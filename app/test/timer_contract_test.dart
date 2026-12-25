// F-115 타이머 계약 — 채널 메서드 이름·인자/결과 키·산출물 위치가 Dart(platform.dart·app_paths.dart)와
// Kotlin(MainActivity 받는 쪽·TimerReceiver)에 따로 있다(CLAUDE.md '같은 규칙이 두 곳 이상'). 어긋나면 타이머가 조용히 안 걸리거나
// 앱을 다시 열었을 때 도는 버튼이 안 보인다.
import 'dart:io';

import 'package:chaerok/app_paths.dart';
import 'package:chaerok/platform.dart';
import 'package:flutter_test/flutter_test.dart';

const _kt = 'android/app/src/main/kotlin/com/brad0329/chaerok/phone';

void main() {
  final receiver = File('$_kt/TimerReceiver.kt').readAsStringSync();
  final activity = File('$_kt/MainActivity.kt').readAsStringSync();
  final dart = File('lib/platform.dart').readAsStringSync();

  /// Kotlin `const val NAME = "값"` → 값.
  String ktConst(String name) {
    final m = RegExp('const val $name = "([^"]*)"').firstMatch(receiver);
    expect(m, isNotNull, reason: 'TimerReceiver.kt에 $name이 없다');
    return m!.group(1)!;
  }

  test('도는 타이머 산출물 위치 — Kotlin이 쓰는 이름 = app_paths.dart 고정값', () {
    final path = const AppPaths('/f').timerRunning.path.substring('/f/'.length);
    expect(ktConst('RUNNING_FILE'), path);
    expect(RegExp(r'File\(context\.filesDir, RUNNING_FILE\)').allMatches(receiver).length, greaterThanOrEqualTo(3),
        reason: '쓰기·읽기·지우기가 모두 같은 상수를 쓴다');
    expect(RegExp(r'File\(context\.filesDir, "').hasMatch(receiver), isFalse, reason: '다른 이름을 직접 쓰지 않는다');
  });

  test('채널 메서드 이름 — Dart가 부르는 것 = MainActivity가 받는 것, 시작·취소·상태는 TimerReceiver로 간다', () {
    const names = {'startTimer', 'cancelTimer', 'timerState', 'canUseFullScreenIntent', 'openFullScreenIntentSettings'};
    final called = {for (final m in RegExp(r"invokeMethod<[^(]*>\('(\w+)'").allMatches(dart)) m.group(1)!};
    final handled = {for (final m in RegExp(r'"(\w+)" ->').allMatches(activity)) m.group(1)!};
    expect(called.intersection(names), names);
    expect(handled.intersection(names), names);
    expect(RegExp(r'"startTimer" -> startTimer\(').hasMatch(activity), isTrue);
    expect(activity, contains('TimerReceiver.start(this, index, seconds)'));
    expect(RegExp(r'"cancelTimer" -> \{\s*TimerReceiver\.cancel\(this\)').hasMatch(activity), isTrue);
    expect(activity, contains('"timerState" -> result.success(TimerReceiver.state(this))'));
  });

  test('인자·결과 키 — Dart 상수 = Kotlin 상수, MainActivity·TimerReceiver가 그 상수로 읽고 돌려준다', () {
    expect(ktConst('KEY_INDEX'), timerIndexKey);
    expect(ktConst('KEY_SECONDS'), timerSecondsKey);
    expect(ktConst('KEY_REMAINING'), timerRemainingKey);
    // Dart startTimer는 두 키로 보낸다
    expect(dart, contains("'startTimer', {timerIndexKey: index, timerSecondsKey: seconds}"));
    // MainActivity는 같은 상수로 꺼낸다
    expect(activity, contains('call.argument<Int>(TimerReceiver.KEY_INDEX)'));
    expect(activity, contains('call.argument<Int>(TimerReceiver.KEY_SECONDS)'));
    // state가 돌려주는 맵의 키 셋
    final state = RegExp(r'return mapOf\(([\s\S]*?)\)\r?\n').firstMatch(receiver)?.group(1);
    expect(state, isNotNull);
    final keys = {for (final m in RegExp(r'(KEY_\w+) to').allMatches(state!)) m.group(1)!};
    expect(keys, {'KEY_INDEX', 'KEY_SECONDS', 'KEY_REMAINING'});
  });

  test('매니페스트 — 권한 USE_FULL_SCREEN_INTENT, 수신기·해제 화면 exported=false, 해제 화면은 singleInstance·최근 앱 제외·따로 작업', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('<uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/>'));
    final rec = RegExp(r'<receiver\s+android:name="\.TimerReceiver"[^>]*>').firstMatch(manifest)?.group(0);
    expect(rec, contains('android:exported="false"'));
    final act = RegExp(r'<activity\s+android:name="\.TimerAlarmActivity"[^>]*>').firstMatch(manifest)?.group(0);
    expect(act, isNotNull);
    for (final a in [
      'android:exported="false"',
      'android:launchMode="singleInstance"',
      'android:excludeFromRecents="true"',
      'android:taskAffinity=""',
      'android:showWhenLocked="true"',
      'android:turnScreenOn="true"',
    ]) {
      expect(act, contains(a));
    }
  });

  test('울림 방식 — 부팅 뒤 경과 시간 정확한 알람, 알람음·USAGE_ALARM 채널, FLAG_INSISTENT·CATEGORY_ALARM·전체 화면·밀어 지움', () {
    for (final s in [
      'setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP',
      'RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)',
      'AudioAttributes.USAGE_ALARM',
      'NotificationManager.IMPORTANCE_HIGH',
      'enableVibration(false)',
      'Notification.FLAG_INSISTENT',
      'Notification.CATEGORY_ALARM',
      'setFullScreenIntent(',
      'setDeleteIntent(',
      'Settings.Global.BOOT_COUNT',
    ]) {
      expect(receiver, contains(s));
    }
    expect(receiver, isNot(contains('RTC_WAKEUP')), reason: '시계를 바꿔도 남은 시간이 그대로여야 한다');
  });
}
