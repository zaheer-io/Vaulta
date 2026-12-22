package com.vaulta.app.vaulta

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews

class VaultaMiniWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.vaulta_mini_widget)
            views.setOnClickPendingIntent(
                R.id.btn_mini_home,
                VaultaQuickAddWidgetProvider.createQuickAddIntent(context, null, 300),
            )
            views.setOnClickPendingIntent(
                R.id.btn_mini_expense,
                VaultaQuickAddWidgetProvider.createQuickAddIntent(context, "expense", 301),
            )
            views.setOnClickPendingIntent(
                R.id.btn_mini_income,
                VaultaQuickAddWidgetProvider.createQuickAddIntent(context, "income", 302),
            )
            views.setOnClickPendingIntent(
                R.id.btn_mini_transfer,
                VaultaQuickAddWidgetProvider.createQuickAddIntent(context, "transfer", 303),
            )
            views.setOnClickPendingIntent(
                R.id.btn_mini_ai,
                VaultaQuickAddWidgetProvider.createQuickAddIntent(context, "ai", 304),
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
