package com.doccompanion.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.text.format.DateFormat
import android.text.format.DateUtils
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.util.Date

/**
 * Next event, open jobs and four shortcuts. It sits on the home screen where
 * anyone can see it, so it is only ever given a kind, a time and a count.
 */
class QuickWidget : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        val at = widgetData.getString("next_at", null)?.toLongOrNull()
        val kind = widgetData.getString("next_kind", null)
        val jobs = widgetData.getString("jobs", null)?.toIntOrNull() ?: 0
        for (id in appWidgetIds) {
            val v = RemoteViews(context.packageName, R.layout.quick_widget)
            if (at != null && kind != null && at > System.currentTimeMillis()) {
                val time = DateFormat.getTimeFormat(context).format(Date(at))
                val day = when {
                    DateUtils.isToday(at) -> ""
                    DateUtils.isToday(at - DateUtils.DAY_IN_MILLIS) -> context.getString(R.string.widget_tomorrow) + " "
                    else -> DateFormat.format("EEE ", at).toString()
                }
                v.setTextViewText(R.id.next, "$kind, $day$time")
            } else {
                v.setTextViewText(R.id.next, context.getString(R.string.widget_nothing))
            }
            v.setTextViewText(
                R.id.jobs,
                if (jobs == 0) context.getString(R.string.widget_no_jobs)
                else context.resources.getQuantityString(R.plurals.widget_jobs, jobs, jobs),
            )
            v.setOnClickPendingIntent(R.id.root, HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java))
            for ((button, link) in listOf(R.id.capture to "capture", R.id.record to "record", R.id.note to "note", R.id.search to "search")) {
                v.setOnClickPendingIntent(
                    button,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("doccompanion://$link")),
                )
            }
            appWidgetManager.updateAppWidget(id, v)
        }
    }
}
