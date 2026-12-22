package io.github.qap1.yfme

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.text.format.DateUtils
import android.view.View
import android.widget.RemoteViews

/** Drop, find, record, the last copy, and the reminder that comes next. What it shows is written by `lib/system/widgets.dart`. */
class LastWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, all: AppWidgetManager, ids: IntArray) {
        // Where the package `home_widget` keeps it.
        val kept = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        val text = kept.getString("text", null).orEmpty()
        val by = kept.getString("by", null).orEmpty()
        val at = kept.getString("when", null)?.toLongOrNull() ?: 0
        val title = kept.getString("next", null).orEmpty()
        // One that rang already is not what comes next.
        val next = if (title.isEmpty() || at < System.currentTimeMillis()) "" else context.getString(R.string.by_when, title, said(context, at))
        for (id in ids) {
            val v = RemoteViews(context.packageName, R.layout.widget)
            v.setTextViewText(R.id.text, text.ifEmpty { context.getString(R.string.widget_empty) })
            v.setTextViewText(R.id.by, by)
            v.setViewVisibility(R.id.by, if (by.isEmpty()) View.GONE else View.VISIBLE)
            v.setTextViewText(R.id.next, next)
            v.setViewVisibility(R.id.next, if (next.isEmpty()) View.GONE else View.VISIBLE)
            v.setOnClickPendingIntent(R.id.next, page(context, "/remember"))
            v.setOnClickPendingIntent(R.id.last, page(context, "/clipboard"))
            v.setOnClickPendingIntent(R.id.drop, page(context, "/drop"))
            v.setOnClickPendingIntent(R.id.find, page(context, "/search"))
            v.setOnClickPendingIntent(R.id.record, page(context, "/voice"))
            all.updateAppWidget(id, v)
        }
    }

    private fun said(context: Context, at: Long): String {
        val day = if (DateUtils.isToday(at)) 0 else DateUtils.FORMAT_SHOW_WEEKDAY or DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_ABBREV_ALL
        return DateUtils.formatDateTime(context, at, DateUtils.FORMAT_SHOW_TIME or day)
    }

    private fun page(context: Context, route: String): PendingIntent = Notices.page(context, route)
}
