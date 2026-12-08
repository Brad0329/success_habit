package com.brad0329.chaerok.phone

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.RingtoneManager
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import org.json.JSONObject
import java.io.File
import java.util.Locale

/**
 * F-115 타이머 수신기(exported=false — 이 앱의 알람·알림 단추만 보낸다). 도는 타이머는 한 번에 하나, 여기(Kotlin)가 쥔다:
 * - 시작([start], 채널 `startTimer`) = 산출물 `files/timer/running.json`(번호·초·끝 시각(부팅 뒤 경과 밀리초)·부팅 횟수)을 쓰고
 *   `setExactAndAllowWhileIdle(ELAPSED_REALTIME_WAKEUP)`로 끝 시각에 [ACTION_RING]을 건다(같은 PendingIntent라 새로 걸면 앞의 것이 바뀐다).
 * - 취소([cancel], 채널 `cancelTimer`) = 알람 지우기 + running.json 지우기.
 * - 상태([state], 채널 `timerState`) = running.json을 읽어 (번호·초·남은 밀리초), 부팅 횟수가 다르거나(재부팅 — 알람도 사라졌다) 끝났으면 null.
 * - 울림([ACTION_RING]) = 타이머 전용 채널(중요도 높음·기본 알람음 + USAGE_ALARM·진동 없음)에 알림 하나 — FLAG_INSISTENT(취소될 때까지
 *   시스템이 반복 재생)·CATEGORY_ALARM·전체 화면 인텐트([TimerAlarmActivity])·[해제] 단추·밀어 지우면 [ACTION_DISMISS]. 늦게 깨도 울린다.
 * - 해제([ACTION_DISMISS]·해제 화면 단추) = 알림 취소(소리가 멈춘다) + 끝난 running.json 지우기 + 해제 화면 닫기.
 * 포그라운드 서비스는 쓰지 않는다(조사 2026-12-08 — FLAG_INSISTENT 재생은 앱 프로세스가 죽어도 시스템이 계속한다).
 */
class TimerReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_RING -> ring(context, intent.getIntExtra(EXTRA_SECONDS, 0))
            ACTION_DISMISS -> dismiss(context, "알림 단추·밀어 지움")
            else -> Log.w(TAG, "모르는 신호 — 무시: ${intent.action}")
        }
    }

    private fun ring(context: Context, seconds: Int) {
        clearIfEnded(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.areNotificationsEnabled()) {
            Log.w(TAG, "알림 권한이 꺼져 있어 타이머가 울리지 않음(${seconds}초)")
            return
        }
        val notification = notification(context, nm, seconds)
        notification.flags = notification.flags or Notification.FLAG_INSISTENT
        nm.notify(NOTIFICATION_ID, notification)
        logRingState(nm)
        Log.i(TAG, "타이머 끝 — 울림(${seconds}초)")
    }

    /** 실기기 확인용 — 채널 중요도·소리와 전체 화면 알림 허용을 남긴다(사용자가 채널 설정을 바꾸면 여기서 보인다). */
    private fun logRingState(nm: NotificationManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = nm.getNotificationChannel(CHANNEL_ID)
            Log.i(TAG, "타이머 채널: importance=${ch?.importance} sound=${ch?.sound} usage=${ch?.audioAttributes?.usage}")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            Log.i(TAG, "canUseFullScreenIntent=${nm.canUseFullScreenIntent()}")
        }
    }

    private fun notification(context: Context, nm: NotificationManager, seconds: Int): Notification {
        val alarmSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        if (alarmSound == null) Log.w(TAG, "기본 알람음을 찾지 못함 — 채널 기본 소리로 울린다")
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(CHANNEL_ID, "타이머", NotificationManager.IMPORTANCE_HIGH)
            ch.setSound(
                alarmSound,
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            ch.enableVibration(false)
            nm.createNotificationChannel(ch) // 이미 있으면 사용자가 바꾼 설정이 남는다(이름만 갱신)
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
                .setSound(alarmSound, AudioManager.STREAM_ALARM)
                .setPriority(Notification.PRIORITY_MAX)
        }
        val time = timeText(seconds)
        val dismissAction = Notification.Action.Builder(null, "해제", dismissIntent(context, 1)).build()
        return b.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("타이머 끝")
            .setContentText(time)
            .setCategory(Notification.CATEGORY_ALARM)
            .setFullScreenIntent(screenIntent(context, seconds), true)
            .setContentIntent(screenIntent(context, seconds))
            .addAction(dismissAction)
            .setOngoing(true)
            .setDeleteIntent(dismissIntent(context, 2))
            .build()
    }

    companion object {
        private const val TAG = "TimerReceiver"
        private const val ACTION_RING = "com.brad0329.chaerok.phone.TIMER_RING"
        private const val ACTION_DISMISS = "com.brad0329.chaerok.phone.TIMER_DISMISS"
        private const val EXTRA_SECONDS = "seconds"
        private const val CHANNEL_ID = "timer_alarm"
        private const val NOTIFICATION_ID = 115
        private const val RUNNING_FILE = "timer/running.json"

        /** 채널 인자·결과 키 — Dart `platform.dart`의 timerIndexKey·timerSecondsKey·timerRemainingKey와 같다(`timer_contract_test`). */
        const val KEY_INDEX = "index"
        const val KEY_SECONDS = "seconds"
        const val KEY_REMAINING = "remainingMs"

        /** running.json 키 — Kotlin만 읽고 쓴다(SCHEMA 2026-12-08). */
        private const val FILE_INDEX = "index"
        private const val FILE_SECONDS = "seconds"
        private const val FILE_END = "endElapsedMs"
        private const val FILE_BOOT = "bootCount"

        /** 해제 화면·알림 글 — 600 → `10:00`(Dart `timerText`와 같은 모양). */
        fun timeText(seconds: Int): String = String.format(Locale.US, "%d:%02d", seconds / 60, seconds % 60)

        /** [seconds]초 뒤 울릴 타이머를 건다 — 도는 것이 있으면 바꿔 건다. */
        fun start(context: Context, index: Int, seconds: Int) {
            val end = SystemClock.elapsedRealtime() + seconds * 1000L
            val f = File(context.filesDir, RUNNING_FILE)
            f.parentFile?.mkdirs()
            val json = JSONObject()
                .put(FILE_INDEX, index)
                .put(FILE_SECONDS, seconds)
                .put(FILE_END, end)
                .put(FILE_BOOT, bootCount(context))
            val tmp = File(f.parentFile, "running.json.tmp")
            try {
                tmp.writeText(json.toString())
                if (!tmp.renameTo(f)) {
                    f.delete()
                    if (!tmp.renameTo(f)) Log.e(TAG, "running.json 바꿔치기 실패 — 앱을 다시 열면 도는 표시가 없다(알람은 건다)")
                }
            } catch (e: java.io.IOException) {
                // 저장 공간 부족 등 — IOException은 채널 처리기가 잡지 않아 앱이 죽는다. 도는 표시만 잃고 알람은 그대로 건다.
                Log.e(TAG, "running.json 쓰기 실패 — 앱을 다시 열면 도는 표시가 없다(알람은 건다)", e)
            }
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pi = ringIntent(context, seconds)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !am.canScheduleExactAlarms()) {
                am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, end, pi)
                Log.w(TAG, "정확한 알람을 걸 수 없음 — 덜 정확한 알람으로 걸었다(늦을 수 있다)")
            } else {
                am.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, end, pi)
            }
            Log.i(TAG, "타이머 시작 — ${index}번 버튼, ${seconds}초")
        }

        /** 도는 타이머를 지운다(없으면 아무 일 없음). 울리는 알림은 건드리지 않는다. */
        fun cancel(context: Context) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.cancel(ringIntent(context, 0))
            val f = File(context.filesDir, RUNNING_FILE)
            if (f.exists() && !f.delete()) Log.w(TAG, "running.json 지우기 실패")
            Log.i(TAG, "타이머 취소")
        }

        /** 도는 타이머 — (번호·초·남은 밀리초), 없거나 끝났거나 재부팅 뒤면 null. */
        fun state(context: Context): Map<String, Any>? {
            val j = read(context) ?: return null
            val left = j.optLong(FILE_END, 0L) - SystemClock.elapsedRealtime()
            if (j.optInt(FILE_BOOT, -2) != bootCount(context) || left <= 0L) {
                clearIfEnded(context)
                return null
            }
            return mapOf(
                KEY_INDEX to j.optInt(FILE_INDEX, -1),
                KEY_SECONDS to j.optInt(FILE_SECONDS, 0),
                KEY_REMAINING to left.toInt(),
            )
        }

        /** 해제 — 알림 취소(소리가 멈춘다) + 끝난 running.json 지우기 + 해제 화면 닫기. */
        fun dismiss(context: Context, why: String) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(NOTIFICATION_ID)
            clearIfEnded(context)
            TimerAlarmActivity.closeShown()
            Log.i(TAG, "타이머 해제 — $why")
        }

        /** running.json이 끝났거나 재부팅 전 것이면 지운다 — 그새 새로 시작한 타이머는 남긴다. */
        private fun clearIfEnded(context: Context) {
            val j = read(context) ?: return
            val ended = j.optLong(FILE_END, 0L) <= SystemClock.elapsedRealtime() ||
                j.optInt(FILE_BOOT, -2) != bootCount(context)
            if (ended && !File(context.filesDir, RUNNING_FILE).delete()) Log.w(TAG, "끝난 running.json 지우기 실패")
        }

        private fun read(context: Context): JSONObject? {
            val f = File(context.filesDir, RUNNING_FILE)
            if (!f.exists()) return null
            return try {
                JSONObject(f.readText())
            } catch (e: Exception) {
                Log.e(TAG, "running.json을 읽지 못함 — 도는 타이머 없음으로 본다(지운다)", e)
                if (!f.delete()) Log.w(TAG, "깨진 running.json 지우기 실패")
                null
            }
        }

        /** 부팅 횟수(안드로이드 7+ Settings.Global.BOOT_COUNT). 못 읽으면 -1 — 그때는 끝 시각만으로 판정된다. */
        private fun bootCount(context: Context): Int =
            Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1)

        private fun ringIntent(context: Context, seconds: Int): PendingIntent = PendingIntent.getBroadcast(
            context, 0,
            Intent(context, TimerReceiver::class.java).setAction(ACTION_RING).putExtra(EXTRA_SECONDS, seconds),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        private fun dismissIntent(context: Context, code: Int): PendingIntent = PendingIntent.getBroadcast(
            context, code,
            Intent(context, TimerReceiver::class.java).setAction(ACTION_DISMISS),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        private fun screenIntent(context: Context, seconds: Int): PendingIntent = PendingIntent.getActivity(
            context, 3,
            Intent(context, TimerAlarmActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(TimerAlarmActivity.EXTRA_SECONDS, seconds),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }
}
