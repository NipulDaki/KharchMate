package com.nipuldaki.kharchamate

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class KharchMateWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.kharch_mate_widget)

            views.setOnClickPendingIntent(
                R.id.btn_add_expense,
                createActionPendingIntent(
                    context = context,
                    action = MainActivity.ACTION_ADD_EXPENSE,
                    requestCode = 1001,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.btn_scan_bill,
                createActionPendingIntent(
                    context = context,
                    action = MainActivity.ACTION_SCAN_BILL,
                    requestCode = 1002,
                ),
            )

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }

    private fun createActionPendingIntent(
        context: Context,
        action: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            this.action = action
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
