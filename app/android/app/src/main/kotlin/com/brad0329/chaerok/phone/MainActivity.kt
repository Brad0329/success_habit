package com.brad0329.chaerok.phone

import android.Manifest
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * 채널 "chaerok/app" — Dart가 부르는 기기 기능. 앱 files 폴더 경로·F-103 링크 열기·F-102 위젯(F-114 알림도 같은 신호)으로 열렸는지·
 * F-117 초대 코드 공유(깔린 앱 찾기·그 앱으로 글 보내기)·F-114 알림(다시 걸기·알림 권한 묻기/보기·앱 알림 설정 열기)(lib/platform.dart)과
 * F-102 위젯 다시 그리기(lib/widget_summary.dart). F-115 타이머(시작·취소·도는 상태 — [TimerReceiver], 전체 화면 알림 허용 보기/열기).
 * F-116 수면(헬스 커넥트 상태·수면 읽기 권한 묻기·수면 세션 원자료 읽기 — **읽기만**, 날짜·총 수면 계산은 Dart `sleep.dart`).
 */
class MainActivity : FlutterActivity() {
    /** F-116 헬스 커넥트의 suspend 함수(권한 확인·읽기)를 돌리는 곳 — 화면이 닫히면 함께 취소한다. */
    private val scope = MainScope()

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chaerok/app").setMethodCallHandler { call, result ->
            when (call.method) {
                "filesDir" -> result.success(filesDir.absolutePath)
                "refreshWidget" -> {
                    PlanWidget.refreshAll(this)
                    result.success(null)
                }
                "openUrl" -> result.success(openUrl(call.arguments as? String))
                "takeFocusToday" -> result.success(takeFocusToday())
                "shareTargets" -> result.success(shareTargets(call.arguments as? List<*>))
                "shareText" -> result.success(shareText(call.argument<String>("package"), call.argument<String>("text")))
                "scheduleAlarm" -> {
                    AlarmReceiver.schedule(this)
                    result.success(null)
                }
                "requestNotificationPermission" -> requestNotificationPermission(result)
                "notificationsEnabled" -> result.success(notificationsEnabled())
                "openNotificationSettings" -> {
                    openNotificationSettings()
                    result.success(null)
                }
                "startTimer" -> startTimer(call.argument<Int>(TimerReceiver.KEY_INDEX), call.argument<Int>(TimerReceiver.KEY_SECONDS), result)
                "cancelTimer" -> {
                    TimerReceiver.cancel(this)
                    result.success(null)
                }
                "timerState" -> result.success(TimerReceiver.state(this))
                "canUseFullScreenIntent" -> result.success(canUseFullScreenIntent())
                "openFullScreenIntentSettings" -> {
                    openFullScreenIntentSettings()
                    result.success(null)
                }
                "sleepStatus" -> sleepStatus(result)
                "requestSleepPermission" -> requestSleepPermission(result)
                "readSleep" -> readSleep(call.argument<Number>(KEY_SLEEP_FROM)?.toLong(), call.argument<Number>(KEY_SLEEP_TO)?.toLong(), result)
                else -> result.notImplemented()
            }
        }
    }

    /** 떠 있는 앱을 위젯·F-114 알림으로 다시 열었을 때 — 새 인텐트를 남겨 두면 앞으로 올 때 Dart가 [takeFocusToday]로 묻는다. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    /** F-114 알림 권한 묻기를 기다리는 답(한 번에 하나). */
    private var permissionResult: MethodChannel.Result? = null

    /** F-114 알림 표시 권한(안드로이드 13+)을 묻는다. 13 미만·이미 허용이면 묻지 않고 지금 상태로 답한다. */
    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(notificationsEnabled())
            return
        }
        permissionResult?.let {
            Log.w(TAG, "알림 권한 묻기가 겹침 — 앞의 것은 거부로 답한다")
            it.success(false)
        }
        permissionResult = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_SLEEP) {
            // F-116 안드로이드 14+ — 답의 grantResults 대신 헬스 커넥트에 부여 목록을 다시 묻는다(조사 2026-12-12).
            finishSleepPermissionFromController()
            return
        }
        if (requestCode != REQUEST_NOTIFICATIONS) return
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        Log.i(TAG, "알림 권한 답: ${if (granted) "허용" else "거부"}")
        permissionResult?.success(granted)
        permissionResult = null
    }

    /** F-116 수면 권한 묻기를 기다리는 답(한 번에 하나). */
    private var sleepPermissionResult: MethodChannel.Result? = null

    /** F-116 헬스 커넥트 상태 — `{sdk, granted}`. sdk가 [HealthConnectClient.SDK_AVAILABLE]이 아니면 권한은 묻지 않고 false. */
    private fun sleepStatus(result: MethodChannel.Result) {
        val sdk = HealthConnectClient.getSdkStatus(this)
        if (sdk != HealthConnectClient.SDK_AVAILABLE) {
            Log.i(TAG, "sleepStatus: 헬스 커넥트를 쓸 수 없음(sdk 상태 $sdk)")
            result.success(mapOf(KEY_SLEEP_SDK to sdk, KEY_SLEEP_GRANTED to false))
            return
        }
        scope.launch {
            try {
                val granted = HealthConnectClient.getOrCreate(this@MainActivity).permissionController
                    .getGrantedPermissions().contains(SLEEP_READ)
                result.success(mapOf(KEY_SLEEP_SDK to sdk, KEY_SLEEP_GRANTED to granted))
            } catch (e: CancellationException) {
                throw e // 화면이 닫혀 취소됨 — 답할 곳이 없다
            } catch (e: Exception) {
                Log.e(TAG, "sleepStatus: 권한 확인 실패", e)
                result.error("sleep_status", e.javaClass.simpleName, null)
            }
        }
    }

    /**
     * F-116 수면 읽기 권한을 묻는다. 안드로이드 14+는 헬스 커넥트가 플랫폼 권한이라 [requestPermissions] —
     * 계약의 인텐트는 14+에서 ComponentActivity만 가로채는 가짜 액션이라 FlutterActivity가 띄우면 ActivityNotFoundException.
     * 13 이하는 계약의 인텐트를 [startActivityForResult]로 띄우고 [onActivityResult]에서 [parseResult]로 읽는다.
     */
    private fun requestSleepPermission(result: MethodChannel.Result) {
        if (HealthConnectClient.getSdkStatus(this) != HealthConnectClient.SDK_AVAILABLE) {
            Log.w(TAG, "requestSleepPermission: 헬스 커넥트를 쓸 수 없음 — 거부로 답한다")
            result.success(false)
            return
        }
        sleepPermissionResult?.let {
            Log.w(TAG, "수면 권한 묻기가 겹침 — 앞의 것은 거부로 답한다")
            it.success(false)
        }
        sleepPermissionResult = result
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            requestPermissions(arrayOf(SLEEP_READ), REQUEST_SLEEP)
            return
        }
        val ask = PermissionController.createRequestPermissionResultContract().createIntent(this, setOf(SLEEP_READ))
        try {
            startActivityForResult(ask, REQUEST_SLEEP)
        } catch (e: ActivityNotFoundException) {
            Log.w(TAG, "requestSleepPermission: 헬스 커넥트 권한 화면이 없음", e)
            finishSleepPermission(false)
        }
    }

    /** 13 이하 헬스 커넥트 권한 창의 답 — FlutterActivity는 ComponentActivity가 아니라 Activity Result API 대신 이것을 쓴다(super는 플러그인에 넘긴다). */
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_SLEEP) return
        val granted = PermissionController.createRequestPermissionResultContract().parseResult(resultCode, data)
        finishSleepPermission(granted.contains(SLEEP_READ))
    }

    /** 14+ 권한 창의 답 — 헬스 커넥트에 부여 목록을 다시 묻는다. */
    private fun finishSleepPermissionFromController() {
        scope.launch {
            val granted = try {
                HealthConnectClient.getOrCreate(this@MainActivity).permissionController
                    .getGrantedPermissions().contains(SLEEP_READ)
            } catch (e: CancellationException) {
                throw e // 화면이 닫혀 취소됨 — 답할 곳이 없다
            } catch (e: Exception) {
                Log.e(TAG, "수면 권한 답 확인 실패 — 거부로 답한다", e)
                false
            }
            finishSleepPermission(granted)
        }
    }

    private fun finishSleepPermission(granted: Boolean) {
        Log.i(TAG, "수면 권한 답: ${if (granted) "허용" else "거부"}")
        sleepPermissionResult?.success(granted)
        sleepPermissionResult = null
    }

    /**
     * F-116 [from]~[to](밀리초) 사이의 수면 세션 원자료 — 세션마다 `{start, end, endOffset, stages}`.
     * 페이지를 끝까지(pageToken이 null이거나 빈 글일 때까지) 받는다 — 첫 페이지만 받으면 1000건에서 조용히 잘린다.
     * 끝 오프셋이 없는 기록은 폰 지금 시간대의 그 시각 오프셋으로 채운다. 로그에는 건수만(수면 값·시각 금지).
     */
    private fun readSleep(from: Long?, to: Long?, result: MethodChannel.Result) {
        if (from == null || to == null || to < from) {
            Log.w(TAG, "readSleep: 인자가 맞지 않음")
            result.error("bad_args", "from·to", null)
            return
        }
        scope.launch {
            try {
                val client = HealthConnectClient.getOrCreate(this@MainActivity)
                val filter = TimeRangeFilter.between(Instant.ofEpochMilli(from), Instant.ofEpochMilli(to))
                val sessions = mutableListOf<Map<String, Any>>()
                var pages = 0
                var pageToken: String? = null
                do {
                    val response = client.readRecords(ReadRecordsRequest(SleepSessionRecord::class, filter, pageToken = pageToken))
                    response.records.mapTo(sessions) { sessionMap(it) }
                    pages++
                    pageToken = response.pageToken
                } while (!pageToken.isNullOrEmpty())
                Log.i(TAG, "readSleep: 세션 ${sessions.size}건, ${pages}쪽")
                result.success(sessions)
            } catch (e: CancellationException) {
                throw e // 화면이 닫혀 취소됨 — 답할 곳이 없다
            } catch (e: Exception) {
                Log.e(TAG, "readSleep: 읽기 실패", e)
                result.error("sleep_read", e.javaClass.simpleName, null)
            }
        }
    }

    private fun sessionMap(r: SleepSessionRecord): Map<String, Any> {
        val offset = r.endZoneOffset ?: ZoneId.systemDefault().rules.getOffset(r.endTime)
        return mapOf(
            KEY_SLEEP_START to r.startTime.toEpochMilli(),
            KEY_SLEEP_END to r.endTime.toEpochMilli(),
            KEY_SLEEP_END_OFFSET to offset.totalSeconds,
            KEY_SLEEP_STAGES to r.stages.map { listOf(it.startTime.toEpochMilli(), it.endTime.toEpochMilli(), it.stage) },
        )
    }

    /** 지금 이 앱의 알림이 보이는가 — 권한 거부·앱 알림 끔이면 false. */
    private fun notificationsEnabled(): Boolean =
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled()

    /** F-114 이 앱의 알림 설정 화면(안드로이드 8+), 그 아래는 앱 정보 화면. */
    private fun openNotificationSettings() {
        val i = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
        try {
            startActivity(i)
        } catch (e: ActivityNotFoundException) {
            Log.w(TAG, "openNotificationSettings: 알림 설정 화면이 없음", e)
        }
    }

    /** F-115 타이머 시작 — 번호·초가 정수가 아니면 오류로 답한다(Dart가 로그·안내). */
    private fun startTimer(index: Int?, seconds: Int?, result: MethodChannel.Result) {
        if (index == null || seconds == null || seconds < 1) {
            Log.w(TAG, "startTimer: 인자가 맞지 않음(index=$index, seconds=$seconds)")
            result.error("bad_args", "index·seconds", null)
            return
        }
        TimerReceiver.start(this, index, seconds)
        result.success(null)
    }

    /** F-115 전체 화면 알림(잠금 화면 위 해제 화면)을 띄울 수 있나 — 안드로이드 14 미만은 늘 true. */
    private fun canUseFullScreenIntent(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).canUseFullScreenIntent()

    /** F-115 이 앱의 전체 화면 알림 허용 화면(안드로이드 14+), 그 아래·없으면 앱 알림 설정. */
    private fun openFullScreenIntentSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            try {
                startActivity(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$packageName")))
                return
            } catch (e: ActivityNotFoundException) {
                Log.w(TAG, "openFullScreenIntentSettings: 전체 화면 알림 설정 화면이 없음 — 앱 알림 설정을 연다", e)
            }
        }
        openNotificationSettings()
    }

    /** F-102 위젯·F-114 알림을 눌러 열렸나 — 한 번 물으면 지운다. 최근 앱에서 다시 연 것은 옛 인텐트가 그대로 오므로 아니다. */
    private fun takeFocusToday(): Boolean {
        val focus = intent.getBooleanExtra(EXTRA_FOCUS_TODAY, false) &&
            (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) == 0
        intent.removeExtra(EXTRA_FOCUS_TODAY)
        return focus
    }

    /** F-103 링크를 기기가 고른 앱(유튜브 앱·브라우저)으로 연다. 열 앱이 없으면 false — 화면이 문구를 띄운다. 링크 글은 로그에 남기지 않는다. */
    private fun openUrl(url: String?): Boolean {
        if (url == null) {
            Log.w(TAG, "openUrl: 링크가 글이 아님")
            return false
        }
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
            true
        } catch (e: ActivityNotFoundException) {
            Log.w(TAG, "openUrl: 링크를 열 앱이 없음", e)
            false
        }
    }

    /** F-117 초대 코드 공유 — 받은 패키지 중 깔려 있고 글 공유(ACTION_SEND text/plain)를 받는 것만, 받은 순서 그대로. */
    private fun shareTargets(packages: List<*>?): List<String> {
        if (packages == null) {
            Log.w(TAG, "shareTargets: 패키지 목록이 아님")
            return emptyList()
        }
        return packages.filterIsInstance<String>().filter { pkg ->
            val send = Intent(Intent.ACTION_SEND).setType("text/plain").setPackage(pkg)
            packageManager.queryIntentActivities(send, 0).isNotEmpty()
        }
    }

    /** F-117 초대 코드 공유 — 그 앱으로 글을 바로 보낸다(공유 창을 거치지 않음). 보낼 수 없으면 false. 글은 로그에 남기지 않는다. */
    private fun shareText(pkg: String?, text: String?): Boolean {
        if (pkg == null || text == null) {
            Log.w(TAG, "shareText: 패키지나 글이 없음")
            return false
        }
        return try {
            startActivity(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text).setPackage(pkg))
            true
        } catch (e: ActivityNotFoundException) {
            Log.w(TAG, "shareText: 받을 앱이 없음($pkg)", e)
            false
        }
    }

    companion object {
        private const val TAG = "chaerok"

        private const val REQUEST_NOTIFICATIONS = 114
        private const val REQUEST_SLEEP = 116

        /** F-116 수면 읽기 권한 이름("android.permission.health.READ_SLEEP" — 매니페스트에 같은 이름). */
        private val SLEEP_READ = HealthPermission.getReadPermission(SleepSessionRecord::class)

        /** F-116 채널 인자·결과 키 — Dart `platform.dart`와 같다(`sleep_contract_test`). */
        const val KEY_SLEEP_SDK = "sdk"
        const val KEY_SLEEP_GRANTED = "granted"
        const val KEY_SLEEP_FROM = "from"
        const val KEY_SLEEP_TO = "to"
        const val KEY_SLEEP_START = "start"
        const val KEY_SLEEP_END = "end"
        const val KEY_SLEEP_END_OFFSET = "endOffset"
        const val KEY_SLEEP_STAGES = "stages"

        /** 위젯(PlanWidget)·F-114 알림(AlarmReceiver)이 앱을 열 때 싣는 신호 — 오늘 목록으로 옮긴다. */
        const val EXTRA_FOCUS_TODAY = "focus_today"
    }
}
