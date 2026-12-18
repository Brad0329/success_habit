package com.brad0329.chaerok.phone

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * F-102 홈 화면 위젯(보기 전용). 앱(Dart `widget_summary.dart`)이 `files/widget/today.json`에 **보일 글 그대로** 쓰고,
 * 여기서는 읽어 그리기만 한다 — 계획 규칙을 다시 구현하지 않는다. 하는 판단은 날짜(요약한 날이 오늘·어제인가, 날짜 글)와 자리(몇 줄 들어가나)뿐.
 * 크기를 바꾸면 모양이 바뀐다(Android 12 이상, 폭 [LARGE_WIDTH] 미만이면 작은 모양). 11 이하는 큰 모양만.
 * 큰 모양 아래 칸은 남은 높이만큼 줄을 채운다. 누르면 앱의 오늘 목록이 열린다. 자정에 다시 그리도록 정확하지 않은 알람 하나(권한 없음 — 몇 분 늦을 수 있다).
 * F-118: 앱(Dart `chat_dot.dart`)이 `files/widget/chat_dot.txt`를 두면 오른쪽 위에 빨간 점 — 여기서는 있는지만 본다(쓰지 않는다).
 */
class PlanWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) draw(context, manager, id)
        scheduleMidnight(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        draw(context, manager, id)
    }

    override fun onDisabled(context: Context) {
        (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(midnightIntent(context))
    }

    companion object {
        private const val TAG = "PlanWidget"

        /** 이 폭(dp)부터 큰 모양. 실측 2026-11-30: 2×2 = 211·264, 4×2 = 556(접는 폰). */
        private const val LARGE_WIDTH = 300f

        /** 큰 모양 아래 칸의 열 수. */
        private const val COLUMNS = 2

        /** 앱이 요약을 새로 쓴 뒤 부른다(MainActivity 채널 "refreshWidget"). */
        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, PlanWidget::class.java))
            for (id in ids) draw(context, manager, id)
        }

        private fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            val s = read(context)
            val showDot = chatDot(context)
            val options = manager.getAppWidgetOptions(id)
            val views = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // 홈 화면이 알려 준 실제 크기마다 하나씩(접음·펼침·가로). 안 알려 주는 홈 화면이면 기본 크기 둘.
                @Suppress("DEPRECATION")
                val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                val use = if (sizes.isNullOrEmpty()) listOf(SizeF(110f, 110f), SizeF(LARGE_WIDTH, 110f)) else sizes
                RemoteViews(use.associateWith { (if (it.width < LARGE_WIDTH) small(context, s) else large(context, s, it.height)).dot(showDot) })
            } else {
                large(context, s, options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110).toFloat()).dot(showDot)
            }
            manager.updateAppWidget(id, views)
        }

        /** F-118 채팅 새 메시지 점 — 파일이 있으면 점. 못 보면(권한·입출력 오류) 점 없음으로 그린다. */
        private fun chatDot(context: Context): Boolean = try {
            File(context.filesDir, "widget/chat_dot.txt").exists()
        } catch (e: Exception) {
            Log.e(TAG, "채팅 점 파일을 보지 못함 — 점 없이 그린다", e)
            false
        }

        private fun RemoteViews.dot(on: Boolean): RemoteViews {
            setViewVisibility(R.id.chat_dot, if (on) View.VISIBLE else View.GONE)
            return this
        }

        /** 요약 파일. 없거나 깨졌으면 null(빈 모양 — 앱을 열면 다시 쓴다). */
        private fun read(context: Context): JSONObject? {
            val f = File(context.filesDir, "widget/today.json")
            if (!f.exists()) {
                Log.i(TAG, "요약 파일 없음 — 앱을 열면 생긴다")
                return null
            }
            return try {
                JSONObject(f.readText())
            } catch (e: Exception) {
                Log.e(TAG, "요약 파일을 읽지 못함 — 빈 모양으로 그린다", e)
                null
            }
        }

        private fun dayKey(c: Calendar) = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(c.time)

        private val weekdays = arrayOf("일", "월", "화", "수", "목", "금", "토")

        /** "11월 26일 (목)" — 위젯의 날짜 글은 여기서만 만든다(앱 요약에는 `date`만 있다 — 앱 화면의 같은 모양 글은 plan_screen.dart가 따로 만든다, 표시라 대조 안 함). */
        private fun dayLabel(c: Calendar) =
            "${c.get(Calendar.MONTH) + 1}월 ${c.get(Calendar.DAY_OF_MONTH)}일 (${weekdays[c.get(Calendar.DAY_OF_WEEK) - 1]})"

        private fun parseDay(key: String): Calendar? = try {
            Calendar.getInstance().apply { time = SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(key)!! }
        } catch (e: Exception) {
            Log.e(TAG, "요약 날짜를 읽지 못함 — '어제'로 적는다", e)
            null
        }

        private fun JSONObject.str(key: String): String? = if (isNull(key)) null else optString(key, "").ifEmpty { null }

        /** 요약이 오늘 것인가. 아니면 '새 하루예요' 모양. */
        private fun isToday(s: JSONObject) = s.optString("date") == dayKey(Calendar.getInstance())

        private fun openApp(context: Context): PendingIntent = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(MainActivity.EXTRA_FOCUS_TODAY, true),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        private fun RemoteViews.text(id: Int, value: String?) {
            if (value == null) {
                setViewVisibility(id, View.GONE)
            } else {
                setViewVisibility(id, View.VISIBLE)
                setTextViewText(id, value)
            }
        }

        private fun RemoteViews.bar(row: Int, bar: Int, label: Int, part: JSONObject?) {
            if (part == null) {
                setViewVisibility(row, View.GONE)
                return
            }
            setViewVisibility(row, View.VISIBLE)
            setProgressBar(bar, 100, part.optInt("pct"), false)
            setTextViewText(label, part.optString("label"))
        }

        /** 큰 모양 아래 칸에 들어가는 줄 수 — 높이에서 위쪽(여백 50dp + 글 네 줄 74sp)을 뺀 나머지 / 한 줄 21sp. */
        private fun rowsFor(context: Context, height: Float): Int {
            val scale = context.resources.configuration.fontScale
            return ((height - 50 - 74 * scale) / (21 * scale)).toInt().coerceAtLeast(0)
        }

        /** 큰 모양 아래 칸 — 앱이 정한 순서대로 두 열. 줄이 높이를 고르게 나눠 빈 공간이 없다. 자리가 모자라면 마지막 칸에 "외 N개". */
        private fun fill(context: Context, v: RemoteViews, items: JSONArray?, maxRows: Int) {
            v.removeAllViews(R.id.items)
            val total = items?.length() ?: 0
            val slots = maxRows * COLUMNS
            val shown = if (total > slots) slots - 1 else total
            if (items == null || shown <= 0) return
            val cells = (0 until shown).map { items.getJSONObject(it) }
            val used = if (total > slots) slots else shown
            for (first in 0 until used step COLUMNS) {
                val row = RemoteViews(context.packageName, R.layout.widget_row)
                row.cell(R.id.title_a, R.id.note_a, context, cells.getOrNull(first), total - shown)
                if (first + 1 < used) {
                    row.cell(R.id.title_b, R.id.note_b, context, cells.getOrNull(first + 1), total - shown)
                }
                v.addView(R.id.items, row)
            }
        }

        /** 한 칸. [item]이 null이면 "외 [more]개". */
        private fun RemoteViews.cell(title: Int, note: Int, context: Context, item: JSONObject?, more: Int) {
            if (item == null) {
                setTextViewText(title, "외 ${more}개")
                setTextColor(title, context.getColor(R.color.widget_sub))
                return
            }
            setTextViewText(title, item.optString("title"))
            setTextViewText(note, item.optString("note"))
            if (item.optBoolean("warn")) setTextColor(note, context.getColor(R.color.widget_warn))
        }

        private fun large(context: Context, s: JSONObject?, height: Float): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.widget_large)
            v.setOnClickPendingIntent(R.id.widget_root, openApp(context))
            val today = Calendar.getInstance()
            v.text(R.id.identity, s?.str("identity"))
            if (s != null && isToday(s) && !s.optBoolean("empty", true)) {
                v.setTextViewText(R.id.title, "오늘 · ${dayLabel(today)}")
                v.setViewVisibility(R.id.progress, View.VISIBLE)
                v.setViewVisibility(R.id.message, View.GONE)
                v.bar(R.id.do_row, R.id.do_bar, R.id.do_label, s.optJSONObject("do"))
                v.bar(R.id.dont_row, R.id.dont_bar, R.id.dont_label, s.optJSONObject("dont"))
                fill(context, v, s.optJSONArray("items"), rowsFor(context, height))
                return v
            }
            v.setViewVisibility(R.id.progress, View.GONE)
            v.setViewVisibility(R.id.message, View.VISIBLE)
            if (s == null || isToday(s)) {
                // 파일이 없거나 오늘 계획이 없다(깨진 파일 포함).
                v.setTextViewText(R.id.title, "오늘 · ${dayLabel(today)}")
                v.setTextViewText(R.id.message_main, "눌러서 계획을 넣으세요")
                v.text(R.id.message_sub, null)
                return v
            }
            // 자정을 넘겨 앱을 아직 안 열었다 — 지난 요약은 그날 결과로 보인다.
            v.setTextViewText(R.id.title, dayLabel(today))
            v.setTextViewText(R.id.message_main, "새 하루예요. 눌러서 오늘 계획을 여세요")
            val yesterday = (today.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, -1) }
            val day = if (s.optString("date") == dayKey(yesterday)) "어제" else dayLabel(parseDay(s.optString("date")) ?: yesterday)
            val summary = if (s.optBoolean("empty", true)) null else s.str("summary")
            v.text(R.id.message_sub, summary?.let { "$day · $it" })
            return v
        }

        private fun small(context: Context, s: JSONObject?): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.widget_small)
            v.setOnClickPendingIntent(R.id.widget_root, openApp(context))
            v.setTextViewText(R.id.title, dayLabel(Calendar.getInstance()))
            val fresh = s != null && isToday(s) && !s.optBoolean("empty", true)
            if (!fresh) {
                v.text(R.id.do_line, if (s != null && !isToday(s)) "새 하루" else "계획 넣기")
                v.text(R.id.dont_line, null)
                return v
            }
            v.text(R.id.do_line, s!!.optJSONObject("do")?.let { "DO ${it.optString("label")}" })
            v.text(R.id.dont_line, s.optJSONObject("dont")?.let { "DON'T ${it.optString("label")}" })
            return v
        }

        private fun midnightIntent(context: Context): PendingIntent {
            val i = Intent(context, PlanWidget::class.java).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
            val ids = AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, PlanWidget::class.java))
            i.putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            return PendingIntent.getBroadcast(context, 1, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }

        /** 다음 자정 1분 뒤에 다시 그린다 — 정확하지 않은 알람(권한 없음). 다시 그릴 때마다 다음 자정을 잡는다. */
        private fun scheduleMidnight(context: Context) {
            val next = Calendar.getInstance().apply {
                add(Calendar.DAY_OF_MONTH, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 1)
                set(Calendar.SECOND, 0)
            }
            (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager)
                .set(AlarmManager.RTC, next.timeInMillis, midnightIntent(context))
        }
    }
}
