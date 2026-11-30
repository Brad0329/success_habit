package com.brad0329.chaerok.phone

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 채널 "chaerok/app" — Dart가 부르는 기기 기능. 앱 files 폴더 경로·F-103 링크 열기·F-102 위젯으로 열렸는지(lib/platform.dart)와
 * F-102 위젯 다시 그리기(lib/widget_summary.dart).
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
                else -> result.notImplemented()
            }
        }
    }

    /** 떠 있는 앱을 위젯으로 다시 열었을 때 — 새 인텐트를 남겨 두면 앞으로 올 때 Dart가 [takeFocusToday]로 묻는다. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    /** F-102 위젯을 눌러 열렸나 — 한 번 물으면 지운다. 최근 앱에서 다시 연 것은 옛 인텐트가 그대로 오므로 아니다. */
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

    companion object {
        private const val TAG = "chaerok"

        /** 위젯(PlanWidget)이 앱을 열 때 싣는 신호. */
        const val EXTRA_FOCUS_TODAY = "focus_today"
    }
}
