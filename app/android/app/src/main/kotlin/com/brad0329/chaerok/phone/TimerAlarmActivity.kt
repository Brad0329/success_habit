package com.brad0329.chaerok.phone

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference

/**
 * F-115 해제 화면 — 타이머 알림의 전체 화면 인텐트·알림 누르기로 뜬다. Flutter 엔진 없이 네이티브(빨리 뜨고 앱 화면과 섞이지 않는다).
 * 잠금 화면 위에 뜨고 화면을 켠다(showWhenLocked·turnScreenOn, 8.1 미만은 창 깃발). 글: `⏱ 10:00` / `타이머 끝` / [해제].
 * [해제] = [TimerReceiver.dismiss](알림 취소 → 소리 멈춤 + 이 화면 닫기). 알림 쪽 [해제]·밀어 지움도 [closeShown]으로 이 화면을 닫는다.
 * 매니페스트: exported=false·singleInstance·excludeFromRecents·taskAffinity "" — 최근 앱에 남지 않고 앱 화면 작업과 섞이지 않는다.
 */
class TimerAlarmActivity : Activity() {
    private lateinit var time: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContentView(layout())
        show(intent)
        shown = WeakReference(this)
        Log.i(TAG, "해제 화면 열림")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        show(intent)
    }

    override fun onDestroy() {
        if (shown?.get() === this) shown = null
        super.onDestroy()
    }

    private fun show(intent: Intent) {
        time.text = "⏱ ${TimerReceiver.timeText(intent.getIntExtra(EXTRA_SECONDS, 0))}"
    }

    private fun layout(): LinearLayout {
        fun sp(v: Float) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, v, resources.displayMetrics)
        time = TextView(this).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 48f)
            gravity = Gravity.CENTER
        }
        val title = TextView(this).apply {
            text = "타이머 끝"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 24f)
            gravity = Gravity.CENTER
            setPadding(0, sp(8f).toInt(), 0, sp(32f).toInt())
        }
        val dismiss = Button(this).apply {
            text = "해제"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            setOnClickListener {
                TimerReceiver.dismiss(this@TimerAlarmActivity, "해제 화면 단추")
                finish()
            }
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            addView(time)
            addView(title)
            addView(dismiss, LinearLayout.LayoutParams(sp(160f).toInt(), LinearLayout.LayoutParams.WRAP_CONTENT))
        }
    }

    companion object {
        private const val TAG = "TimerAlarmActivity"
        const val EXTRA_SECONDS = "seconds"

        /** 떠 있는 해제 화면 — 같은 프로세스의 수신기가 알림 쪽 [해제] 때 닫는다(프로세스가 새로 떴으면 화면도 없다). */
        private var shown: WeakReference<TimerAlarmActivity>? = null

        fun closeShown() {
            shown?.get()?.finish()
            shown = null
        }
    }
}
