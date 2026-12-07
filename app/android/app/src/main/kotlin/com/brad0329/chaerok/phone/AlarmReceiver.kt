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
import android.os.Handler
import android.os.Looper
import android.util.Log
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * F-114 알람 수신기. 앱(Dart `alarm_schedule.dart`)이 `files/alarm/weekly.json`(요일 "1"(월)~"7"(일) → 그날 0시부터의 분)에
 * **울릴 시각을 계산해 두면** 여기서는 지금 뒤의 첫 시각 하나를 고를 뿐이다 — 묶음 규칙을 다시 구현하지 않는다(늘 한 개만 걸려 있다).
 * 하루 켜기(2026-12-07): weekly.json에 "day"(켠 날, `yyyy-MM-dd` 현지)가 있으면 그날의 시각만 고른다 — 그날이 지나면 고를 것이 없어
 * 걸린 알람을 지운다(앱을 열지 않아도 다음 날 안 울림). "day"가 없으면 요일 목록대로(옛 산출물 — 지금 앱은 꺼짐일 때 빈 목록만 쓴다).
 * 받는 것: 알람 신호([ACTION_RING])·재부팅·앱 업데이트·시각/시간대 변경(exported=false — 시스템과 이 앱만 보낸다). 모두 '다시 걸기'만 한다.
 * 울릴 때: 정한 시각보다 [LATE_MS] 넘게 늦었으면 울리지 않는다. 아니면 상태바 알림(5초 뒤 사라짐, 채널 자체는 소리·진동 없음) +
 * 링어 모드가 보통이면 기본 알림음을 직접 틀고 5초에 끊는다. 무음·진동 모드면 글만(진동 없음 — VIBRATE 권한을 늘리지 않는다, 2026-12-07).
 */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_RING -> ring(context, intent.getLongExtra(EXTRA_AT, 0L))
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> {
                Log.i(TAG, "다시 걸기: ${intent.action}")
                schedule(context)
            }
            else -> Log.w(TAG, "모르는 신호 — 무시: ${intent.action}")
        }
    }

    private fun ring(context: Context, at: Long) {
        val now = System.currentTimeMillis()
        // 다음 것을 먼저 건다 — 아래에서 무엇이 실패해도 알람이 끊기지 않게. 정한 시각 이전은 고르지 않는다.
        schedule(context, maxOf(now, at + 1))
        if (at <= 0L) {
            Log.w(TAG, "울릴 시각이 없는 알람 신호 — 울리지 않음")
            return
        }
        if (now - at > LATE_MS) {
            Log.i(TAG, "늦게 깬 알람(${(now - at) / 60000}분 늦음) — 울리지 않고 다음 것만 걸었다")
            return
        }
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.areNotificationsEnabled()) {
            Log.w(TAG, "알림 권한이 꺼져 있어 울리지 않음")
            return
        }
        nm.notify(NOTIFICATION_ID, notification(context, nm))
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) {
            Log.i(TAG, "무음·진동 모드 — 소리 없이 글만")
            return
        }
        playSound(context)
    }

    /** 기본 알림음을 틀고 [SOUND_MS]에 끊는다(더 짧은 소리는 끝까지). 수신기가 끝나지 않게 goAsync로 붙잡는다. */
    private fun playSound(context: Context) {
        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val tone = uri?.let { RingtoneManager.getRingtone(context, it) }
        if (tone == null) {
            Log.w(TAG, "기본 알림음을 찾지 못함 — 글만")
            return
        }
        tone.audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val pending = goAsync()
        try {
            tone.play()
        } catch (e: RuntimeException) {
            Log.w(TAG, "알림음 틀기 실패 — 글만", e)
            pending.finish()
            return
        }
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                tone.stop()
            } catch (e: RuntimeException) {
                Log.w(TAG, "알림음 끄기 실패", e)
            } finally {
                pending.finish()
            }
        }, SOUND_MS)
    }

    private fun notification(context: Context, nm: NotificationManager): Notification {
        val open = PendingIntent.getActivity(
            context, 2,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(MainActivity.EXTRA_FOCUS_TODAY, true),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(CHANNEL_ID, "계획 알림", NotificationManager.IMPORTANCE_DEFAULT)
            ch.setSound(null, null) // 소리는 [playSound]가 링어 모드를 보고 직접 낸다
            ch.enableVibration(false)
            nm.createNotificationChannel(ch)
            Notification.Builder(context, CHANNEL_ID).setTimeoutAfter(SOUND_MS)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        return b.setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle("성공습관")
            .setContentText("계획을 확인하세요")
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
    }

    companion object {
        private const val TAG = "AlarmReceiver"
        private const val ACTION_RING = "com.brad0329.chaerok.phone.ALARM_RING"
        private const val EXTRA_AT = "at"
        private const val CHANNEL_ID = "plan_alarm"
        private const val NOTIFICATION_ID = 114
        private const val SOUND_MS = 5000L
        private const val LATE_MS = 10 * 60 * 1000L

        /** weekly.json의 요일 키 — Calendar 요일 → 월=1~일=7(Dart `DateTime.weekday`와 같은 번호, `alarm_contract_test`가 대조). */
        private val DAY_KEYS = mapOf(
            Calendar.MONDAY to "1", Calendar.TUESDAY to "2", Calendar.WEDNESDAY to "3", Calendar.THURSDAY to "4",
            Calendar.FRIDAY to "5", Calendar.SATURDAY to "6", Calendar.SUNDAY to "7",
        )

        /** weekly.json을 읽어 [from] 뒤의 첫 시각 하나를 건다. 파일이 없거나 비었거나 깨졌으면 걸린 알람을 지운다. */
        fun schedule(context: Context, from: Long = System.currentTimeMillis()) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val next = next(read(context), from)
            if (next == null) {
                am.cancel(ringIntent(context, 0L))
                Log.i(TAG, "울릴 시각 없음 — 걸린 알람을 지웠다")
                return
            }
            val at = ringIntent(context, next)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !am.canScheduleExactAlarms()) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, at)
                Log.w(TAG, "정확한 알람을 걸 수 없음 — 덜 정확한 알람으로 걸었다(몇 분 늦을 수 있다)")
            } else {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, at)
            }
            Log.i(TAG, "다음 알람을 걸었다: ${(next - System.currentTimeMillis()) / 60000}분 뒤")
        }

        private fun ringIntent(context: Context, at: Long): PendingIntent = PendingIntent.getBroadcast(
            context, 0,
            Intent(context, AlarmReceiver::class.java).setAction(ACTION_RING).putExtra(EXTRA_AT, at),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        /** 요일 키 → 분 목록. 없거나 깨졌으면 null(로그). */
        private fun read(context: Context): JSONObject? {
            val f = File(context.filesDir, "alarm/weekly.json")
            if (!f.exists()) {
                Log.i(TAG, "weekly.json 없음 — 앱을 열면 생긴다")
                return null
            }
            return try {
                JSONObject(f.readText())
            } catch (e: Exception) {
                Log.e(TAG, "weekly.json을 읽지 못함 — 알람을 걸지 않는다", e)
                null
            }
        }

        /** [from] 뒤(같은 시각 제외) 첫 울릴 시각 — 오늘부터 7일 뒤 같은 요일까지 본다. "day"가 있으면 그날만. */
        private fun next(weekly: JSONObject?, from: Long): Long? {
            if (weekly == null) return null
            val only = weekly.optString("day", "").ifEmpty { null }
            val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            for (d in 0..7) {
                val day = Calendar.getInstance().apply {
                    timeInMillis = from
                    add(Calendar.DAY_OF_MONTH, d)
                }
                if (only != null && fmt.format(day.time) != only) continue
                val minutes = weekly.optJSONArray(DAY_KEYS.getValue(day.get(Calendar.DAY_OF_WEEK))) ?: continue
                for (i in 0 until minutes.length()) {
                    val m = minutes.optInt(i, -1)
                    if (m < 0) continue
                    day.set(Calendar.HOUR_OF_DAY, m / 60)
                    day.set(Calendar.MINUTE, m % 60)
                    day.set(Calendar.SECOND, 0)
                    day.set(Calendar.MILLISECOND, 0)
                    if (day.timeInMillis > from) return day.timeInMillis
                }
            }
            return null
        }
    }
}
