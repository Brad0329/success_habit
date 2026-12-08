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
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 채널 "chaerok/app" — Dart가 부르는 기기 기능. 앱 files 폴더 경로·F-103 링크 열기·F-102 위젯(F-114 알림도 같은 신호)으로 열렸는지·
 * AI 코멘트 공유(깔린 앱 찾기·그 앱으로 글 보내기)·F-114 알림(다시 걸기·알림 권한 묻기/보기·앱 알림 설정 열기)(lib/platform.dart)과
 * F-102 위젯 다시 그리기(lib/widget_summary.dart). F-115 타이머(시작·취소·도는 상태 — [TimerReceiver], 전체 화면 알림 허용 보기/열기).
 */
class MainActivity : FlutterActivity() {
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
        if (requestCode != REQUEST_NOTIFICATIONS) return
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        Log.i(TAG, "알림 권한 답: ${if (granted) "허용" else "거부"}")
        permissionResult?.success(granted)
        permissionResult = null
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

    /** AI 코멘트 공유 — 받은 패키지 중 깔려 있고 글 공유(ACTION_SEND text/plain)를 받는 것만, 받은 순서 그대로. */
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

    /** AI 코멘트 공유 — 그 앱으로 글을 바로 보낸다(공유 창을 거치지 않음). 보낼 수 없으면 false. 글은 로그에 남기지 않는다. */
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

        /** 위젯(PlanWidget)·F-114 알림(AlarmReceiver)이 앱을 열 때 싣는 신호 — 오늘 목록으로 옮긴다. */
        const val EXTRA_FOCUS_TODAY = "focus_today"
    }
}
