// F-115 타이머 테스트 공용 — 채널 대신 부른 것을 적는 가짜 기기, 실제 파일(settings/timers.json)을 쓰는 저장소.
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/app_paths.dart';
import 'package:chaerok/timer_settings.dart';

class FakeTimerDevice {
  final starts = <(int, int)>[];
  var cancels = 0;
  var asks = 0;
  var granted = true;
  var fullScreen = true;
  var opens = 0;

  /// `timerState`가 돌려줄 것 — null이면 '없음'.
  Map<String, Object?>? state;

  TimerPlatform get platform => TimerPlatform(
        start: (i, s) async => starts.add((i, s)),
        cancel: () async => cancels++,
        state: () async => state,
        requestPermission: () async {
          asks++;
          return granted;
        },
        fullScreenAllowed: () async => fullScreen,
        openFullScreenSettings: () async => opens++,
      );
}

/// [root] 앱 폴더의 타이머 저장소(실제 파일). [now]를 안 주면 실제 시계.
TimerStore timerStoreAt(String root, FakeTimerDevice device, {DateTime Function()? now}) =>
    TimerStore(AppPaths(root).timers, platform: device.platform, now: now ?? DateTime.now);

File timersFile(String root) => AppPaths(root).timers;

/// [timers] 목록을 그대로 파일에 쓴다(깨진 파일·옛 파일 만들기용).
void writeTimers(String root, Object? content) {
  final f = timersFile(root)..parent.createSync(recursive: true);
  f.writeAsStringSync(content is String ? content : jsonEncode(content));
}

List<Object?> readTimers(String root) => (jsonDecode(timersFile(root).readAsStringSync()) as Map)['timers'] as List<Object?>;
