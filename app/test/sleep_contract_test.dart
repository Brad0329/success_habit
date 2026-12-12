// F-116 수면 계약 — 채널 메서드 이름·인자/결과 키가 Dart(platform.dart)와 Kotlin(MainActivity)에 따로 있다
// (CLAUDE.md '같은 규칙이 두 곳 이상'). 어긋나면 수면이 조용히 안 읽힌다. Kotlin은 이 컨테이너에서 컴파일하지 못해
// 소스를 훑어 대조한다 — 페이지 반복(조용한 절단 금지)·14+ 권한 요청 방식·매니페스트 선언·의존성까지.
import 'dart:io';

import 'package:chaerok/platform.dart';
import 'package:flutter_test/flutter_test.dart';

const _kt = 'android/app/src/main/kotlin/com/brad0329/chaerok/phone';

void main() {
  final activity = File('$_kt/MainActivity.kt').readAsStringSync();
  final privacy = File('$_kt/SleepPrivacyActivity.kt').readAsStringSync();
  final dart = File('lib/platform.dart').readAsStringSync();
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
  final gradle = File('android/app/build.gradle.kts').readAsStringSync();

  /// Kotlin `const val NAME = "값"` → 값.
  String ktConst(String name) {
    final m = RegExp('const val $name = "([^"]*)"').firstMatch(activity);
    expect(m, isNotNull, reason: 'MainActivity.kt에 $name이 없다');
    return m!.group(1)!;
  }

  /// Kotlin 함수 본문 — `private fun name(` 부터 다음 `private fun`/`override fun`/`companion object` 앞까지.
  String ktFun(String name) {
    final start = activity.indexOf('private fun $name(');
    expect(start, greaterThanOrEqualTo(0), reason: '$name이 없다');
    final rest = activity.substring(start + 1);
    final end = RegExp(r'\n    (private fun|override fun|companion object|/\*\*)').firstMatch(rest)?.start ?? rest.length;
    return rest.substring(0, end);
  }

  test('채널 메서드 이름 — Dart가 부르는 것 = MainActivity가 받는 것', () {
    const names = {'sleepStatus', 'requestSleepPermission', 'readSleep'};
    final called = {for (final m in RegExp(r"invoke(?:List)?Method<[^(]*>\('(\w+)'").allMatches(dart)) m.group(1)!};
    final handled = {for (final m in RegExp(r'"(\w+)" ->').allMatches(activity)) m.group(1)!};
    expect(called.intersection(names), names);
    expect(handled.intersection(names), names);
    expect(activity, contains('"sleepStatus" -> sleepStatus(result)'));
    expect(activity, contains('"requestSleepPermission" -> requestSleepPermission(result)'));
    expect(activity, contains('"readSleep" -> readSleep(call.argument<Number>(KEY_SLEEP_FROM)?.toLong(), call.argument<Number>(KEY_SLEEP_TO)?.toLong(), result)'));
  });

  test('인자·결과 키 — Dart 상수 = Kotlin 상수, 각 쪽이 그 상수로 보내고 받는다', () {
    expect(ktConst('KEY_SLEEP_SDK'), sleepSdkKey);
    expect(ktConst('KEY_SLEEP_GRANTED'), sleepGrantedKey);
    expect(ktConst('KEY_SLEEP_FROM'), sleepFromKey);
    expect(ktConst('KEY_SLEEP_TO'), sleepToKey);
    expect(ktConst('KEY_SLEEP_START'), sleepStartKey);
    expect(ktConst('KEY_SLEEP_END'), sleepEndKey);
    expect(ktConst('KEY_SLEEP_END_OFFSET'), sleepEndOffsetKey);
    expect(ktConst('KEY_SLEEP_STAGES'), sleepStagesKey);
    expect(dart, contains("'readSleep', {sleepFromKey: from, sleepToKey: to}"));
    // 상태 맵은 두 키 — 쓸 수 없을 때와 권한을 확인했을 때 둘 다
    expect(RegExp(r'mapOf\(KEY_SLEEP_SDK to sdk, KEY_SLEEP_GRANTED to (false|granted)\)').allMatches(activity).length, 2);
    // 세션 맵은 네 키
    final session = RegExp(r'return mapOf\(([\s\S]*?)\n        \)').firstMatch(ktFun('sessionMap'))?.group(1);
    expect(session, isNotNull);
    expect({for (final m in RegExp(r'(KEY_SLEEP_\w+) to').allMatches(session!)) m.group(1)!},
        {'KEY_SLEEP_START', 'KEY_SLEEP_END', 'KEY_SLEEP_END_OFFSET', 'KEY_SLEEP_STAGES'});
    // 단계 = [시작, 끝, 종류]
    expect(session, contains('listOf(it.startTime.toEpochMilli(), it.endTime.toEpochMilli(), it.stage)'));
    // 끝 오프셋이 없으면 폰 시간대의 그 시각 오프셋
    expect(ktFun('sessionMap'), contains('r.endZoneOffset ?: ZoneId.systemDefault().rules.getOffset(r.endTime)'));
  });

  test('(변이) readSleep은 pageToken이 null이거나 빌 때까지 모든 페이지를 받는다', () {
    final body = ktFun('readSleep');
    // 한 번만 부르는 readRecords가 반복문 안에 있고, 다음 요청에 받은 토큰을 싣고, 빈 토큰에서 멈춘다.
    final loop = RegExp(r'do \{([\s\S]*?)\} while \(!pageToken\.isNullOrEmpty\(\)\)').firstMatch(body)?.group(1);
    expect(loop, isNotNull, reason: '페이지 반복이 없다 — 첫 페이지만 받으면 1000건에서 조용히 잘린다');
    expect(RegExp(r'client\.readRecords\(').allMatches(body).length, 1);
    expect(loop, contains('client.readRecords(ReadRecordsRequest(SleepSessionRecord::class, filter, pageToken = pageToken))'));
    expect(loop, contains('pageToken = response.pageToken'));
    expect(loop, contains('response.records.mapTo(sessions)'));
  });

  test('권한 요청 — 14+는 requestPermissions(+ onRequestPermissionsResult에서 부여 목록 다시 묻기), 13 이하만 계약 인텐트', () {
    final body = ktFun('requestSleepPermission');
    final modern = body.indexOf('Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE');
    final request = body.indexOf('requestPermissions(arrayOf(SLEEP_READ), REQUEST_SLEEP)');
    final legacy = body.indexOf('createRequestPermissionResultContract().createIntent(this, setOf(SLEEP_READ))');
    expect(modern, greaterThanOrEqualTo(0));
    expect(request, greaterThan(modern));
    expect(legacy, greaterThan(request), reason: '계약 인텐트는 14+ 분기가 return한 뒤에만');
    expect(body.substring(modern, legacy), contains('return'));
    expect(body, contains('startActivityForResult(ask, REQUEST_SLEEP)'));
    expect(activity, contains('createRequestPermissionResultContract().parseResult(resultCode, data)'));
    // onRequestPermissionsResult는 super를 부르고(플러그인에 넘김) 수면 답이면 헬스 커넥트에 다시 묻는다
    final onResult = activity.substring(activity.indexOf('override fun onRequestPermissionsResult('));
    expect(onResult.indexOf('super.onRequestPermissionsResult('), lessThan(onResult.indexOf('REQUEST_SLEEP')));
    expect(onResult, contains('finishSleepPermissionFromController()'));
    expect(ktFun('finishSleepPermissionFromController'), contains('getGrantedPermissions().contains(SLEEP_READ)'));
    expect(activity, contains('private val SLEEP_READ = HealthPermission.getReadPermission(SleepSessionRecord::class)'));
  });

  test('suspend 호출은 MainScope에서 — onDestroy에서 취소, 실패는 로그 + result.error', () {
    expect(activity, contains('private val scope = MainScope()'));
    expect(RegExp(r'override fun onDestroy\(\) \{\s*scope\.cancel\(\)').hasMatch(activity), isTrue);
    for (final name in ['sleepStatus', 'readSleep']) {
      final body = ktFun(name);
      expect(body, contains('scope.launch {'), reason: name);
      expect(body, contains('catch (e: CancellationException)'), reason: name);
      expect(RegExp(r'catch \(e: Exception\) \{\s*Log\.e\(').hasMatch(body), isTrue, reason: name);
      expect(body, contains('result.error('), reason: name);
    }
  });

  test('매니페스트 — READ_SLEEP 권한, 안내 화면(13 이하 필터)·14+ alias(권한·액션·분류), 헬스 커넥트 패키지 보기', () {
    expect(manifest, contains('<uses-permission android:name="android.permission.health.READ_SLEEP"/>'));
    expect(RegExp(r'android\.permission\.health\.(?!READ_SLEEP)').hasMatch(manifest), isFalse, reason: '다른 건강 권한은 쓰지 않는다');
    final act = RegExp(r'<activity\s+android:name="\.SleepPrivacyActivity"[\s\S]*?</activity>').firstMatch(manifest)?.group(0);
    expect(act, isNotNull);
    expect(act, contains('android:exported="true"'));
    expect(act, contains('<action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE" />'));
    final alias = RegExp(r'<activity-alias[\s\S]*?</activity-alias>').firstMatch(manifest)?.group(0);
    expect(alias, isNotNull);
    for (final a in [
      'android:exported="true"',
      'android:targetActivity=".SleepPrivacyActivity"',
      'android:permission="android.permission.START_VIEW_PERMISSION_USAGE"',
      '<action android:name="android.intent.action.VIEW_PERMISSION_USAGE" />',
      '<category android:name="android.intent.category.HEALTH_PERMISSIONS" />',
    ]) {
      expect(alias, contains(a));
    }
    final queries = RegExp(r'<queries>[\s\S]*?</queries>').firstMatch(manifest)?.group(0);
    expect(queries, contains('<package android:name="com.google.android.apps.healthdata"/>'));
  });

  test('안내 화면 — 고정 글만(수용 기준 문구), 인텐트를 읽지 않는다', () {
    expect(privacy, contains('const val PRIVACY_TEXT = "성공습관은 헬스 커넥트의 수면 기록을 읽어 이 폰 안에만 저장합니다. 밖으로 보내지 않습니다."'));
    expect(RegExp(r'\bintent\b|getIntent\(').hasMatch(privacy), isFalse);
    expect(privacy, isNot(contains('EditText')));
  });

  test('빌드 — minSdk 26, 의존성 connect-client 1.1.0·kotlinx-coroutines-android', () {
    expect(gradle, contains('minSdk = 26'));
    expect(gradle, isNot(contains('minSdk = flutter.minSdkVersion')));
    expect(gradle, contains('implementation("androidx.health.connect:connect-client:1.1.0")'));
    expect(RegExp(r'implementation\("org\.jetbrains\.kotlinx:kotlinx-coroutines-android:[\d.]+"\)').hasMatch(gradle), isTrue);
  });
}
