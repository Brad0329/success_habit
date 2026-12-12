// F-116 수면 테스트 공용 — 채널 대신 부른 것을 적는 가짜 기기(헬스 커넥트), 실제 파일(plans/sleep.json·settings/sleep_goal.txt)을 쓰는 저장소,
// 채널 원자료 모양의 세션 만들기.
import 'dart:convert';
import 'dart:io';

import 'package:chaerok/app_paths.dart';
import 'package:chaerok/platform.dart';
import 'package:chaerok/sleep_store.dart';
import 'package:flutter/services.dart';

class FakeSleepDevice {
  /// `sleepStatus`가 돌려줄 것 — sdk 3 = 쓸 수 있음.
  var sdk = 3;
  var granted = true;
  var statusFails = false;

  /// `requestSleepPermission`의 답.
  var answer = true;
  var requestFails = false;
  var asks = 0;

  /// `readSleep`이 돌려줄 세션(채널 모양)과 부른 (from, to).
  var sessions = <Object?>[];
  var readFails = false;
  final reads = <(int, int)>[];

  SleepPlatform get platform => SleepPlatform(
        status: () async {
          if (statusFails) throw PlatformException(code: 'sleep_status');
          return {sleepSdkKey: sdk, sleepGrantedKey: sdk == 3 && granted};
        },
        request: () async {
          asks++;
          if (requestFails) throw PlatformException(code: 'boom');
          return answer;
        },
        read: (from, to) async {
          reads.add((from, to));
          if (readFails) throw PlatformException(code: 'sleep_read');
          return sessions;
        },
      );
}

/// [root] 앱 폴더의 수면 저장소(실제 파일). [now]를 안 주면 실제 시계.
SleepStore sleepStoreAt(String root, FakeSleepDevice device, {DateTime Function()? now}) =>
    SleepStore(AppPaths(root).sleep, AppPaths(root).sleepGoal, platform: device.platform, now: now ?? DateTime.now);

File sleepFile(String root) => AppPaths(root).sleep;
File goalFile(String root) => AppPaths(root).sleepGoal;

/// [content]를 그대로(글이면 글, 아니면 JSON) 수면 파일에 쓴다(깨진 파일·옛 파일 만들기용).
void writeSleepFile(String root, Object? content) {
  final f = sleepFile(root)..parent.createSync(recursive: true);
  f.writeAsStringSync(content is String ? content : jsonEncode(content));
}

void writeGoalFile(String root, String content) {
  final f = goalFile(root)..parent.createSync(recursive: true);
  f.writeAsStringSync(content);
}

/// 한국 시각(+09:00) 2026년 → UTC 밀리초.
int kst(int month, int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, month, day, hour, minute).subtract(const Duration(hours: 9)).millisecondsSinceEpoch;

const kstOffset = 9 * 3600;

/// 채널 결과 한 세션(Kotlin `sessionMap`과 같은 키).
Map<String, Object?> session(int start, int end, {int offset = kstOffset, List<List<int>> stages = const []}) =>
    {sleepStartKey: start, sleepEndKey: end, sleepEndOffsetKey: offset, sleepStagesKey: stages};
