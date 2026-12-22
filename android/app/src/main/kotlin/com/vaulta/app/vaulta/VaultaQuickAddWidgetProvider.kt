package com.vaulta.app.vaulta

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class VaultaQuickAddWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.vaulta_quick_add_widget)

            views.setOnClickPendingIntent(
                R.id.widget_header,
                createQuickAddIntent(context, null, 100),
            )
            views.setOnClickPendingIntent(
                R.id.btn_quick_expense,
                createQuickAddIntent(context, "expense", 101),
            )
            views.setOnClickPendingIntent(
                R.id.btn_quick_income,
                createQuickAddIntent(context, "income", 102),
            )
            views.setOnClickPendingIntent(
                R.id.btn_quick_transfer,
                createQuickAddIntent(context, "transfer", 103),
            )
            views.setOnClickPendingIntent(
                R.id.btn_quick_ai,
                createQuickAddIntent(context, "ai", 104),
            )
            views.setOnClickPendingIntent(
                R.id.chip_cat_food,
                createQuickAddIntent(context, "expense:Food", 105),
            )
            views.setOnClickPendingIntent(
                R.id.chip_cat_transport,
                createQuickAddIntent(context, "expense:Transport", 106),
            )
            views.setOnClickPendingIntent(
                R.id.chip_cat_shopping,
                createQuickAddIntent(context, "expense:Shopping", 107),
            )
            views.setOnClickPendingIntent(
                R.id.chip_cat_bills,
                createQuickAddIntent(context, "expense:Bills", 108),
            )

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }

    companion object {
        fun createQuickAddIntent(
            context: Context,
            action: String?,
            requestCode: Int,
        ): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
                if (action != null) {
                    putExtra("quick_add_action", action)
                }
            }
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
