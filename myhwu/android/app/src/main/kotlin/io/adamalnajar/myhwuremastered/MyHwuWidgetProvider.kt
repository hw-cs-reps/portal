package io.adamalnajar.myhwuremastered

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Home screen widget: the next class and the next Canvas deadline.
 *
 * The app saves a list of upcoming entries ("entries", JSON); each time the
 * widget refreshes it shows the first ones that haven't ended yet, so it
 * stays right even when MyHWU isn't opened for a while.
 */
class MyHwuWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val now = System.currentTimeMillis()
        var nextClass: Pair<String, String>? = null
        var nextDue: Pair<String, String>? = null
        try {
            val entries = JSONArray(widgetData.getString("entries", "[]") ?: "[]")
            for (i in 0 until entries.length()) {
                val e = entries.getJSONObject(i)
                if (e.getLong("end") <= now) continue
                val title = e.optString("title")
                val detail = e.optString("detail")
                when (e.optString("kind")) {
                    "class" -> if (nextClass == null) {
                        val start = e.getLong("start")
                        val label = if (start <= now) "Now" else whenLabel(start, now)
                        nextClass = Pair(title, "$label · $detail")
                    }
                    "due" -> if (nextDue == null) nextDue = Pair(title, detail)
                }
                if (nextClass != null && nextDue != null) break
            }
        } catch (_: Exception) {
            // Bad or missing data: show the empty state below.
        }

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.myhwu_widget).apply {
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
                setTextViewText(R.id.class_title, nextClass?.first ?: "No upcoming classes")
                setTextViewText(R.id.class_detail, nextClass?.second ?: "Open MyHWU to sync your timetable")
                if (nextDue != null) {
                    setViewVisibility(R.id.due_block, View.VISIBLE)
                    setTextViewText(R.id.due_title, nextDue!!.first)
                    setTextViewText(R.id.due_detail, nextDue!!.second)
                } else {
                    setViewVisibility(R.id.due_block, View.GONE)
                }
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun whenLabel(start: Long, now: Long): String {
        val mins = (start - now) / 60000
        if (mins < 60) return "In ${maxOf(mins, 1)} min"
        val day = SimpleDateFormat("yyyyMMdd", Locale.UK)
        val time = SimpleDateFormat("HH:mm", Locale.UK).format(Date(start))
        if (day.format(Date(start)) == day.format(Date(now))) return "Today $time"
        return SimpleDateFormat("EEE", Locale.UK).format(Date(start)) + " $time"
    }
}
