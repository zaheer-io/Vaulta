package com.vaulta.app.vaulta

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

class VaultaBalanceWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId)
        }
    }

    companion object {
        const val PREFS_NAME = "vaulta_home_widgets"
        const val KEY_BALANCE = "total_balance"
        const val KEY_BALANCE_SUB = "balance_sub"
        const val KEY_TODAY_SPEND = "today_spend"
        const val KEY_TODAY_SUB = "today_sub"
        const val KEY_MONTH_SPEND = "month_spend"
        const val KEY_MONTH_SUB = "month_sub"
        const val KEY_BUDGET_PERCENT = "budget_percent"

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, VaultaBalanceWidgetProvider::class.java),
            )
            for (id in ids) {
                updateWidget(context, manager, id)
            }
        }

        private fun updateWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val balance = prefs.getString(KEY_BALANCE, "₹0.00") ?: "₹0.00"
            val balanceSub = prefs.getString(KEY_BALANCE_SUB, "↗ Active wallets") ?: "↗ Active wallets"
            val todaySpend = prefs.getString(KEY_TODAY_SPEND, "₹0") ?: "₹0"
            val todaySub = prefs.getString(KEY_TODAY_SUB, "No expenses yet") ?: "No expenses yet"
            val monthSpend = prefs.getString(KEY_MONTH_SPEND, "₹0") ?: "₹0"
            val monthSub = prefs.getString(KEY_MONTH_SUB, "Budget used: 0%") ?: "Budget used: 0%"
            val budgetPercent = prefs.getInt(KEY_BUDGET_PERCENT, 0).coerceIn(0, 100)

            val views = RemoteViews(context.packageName, R.layout.vaulta_balance_widget)
            views.setTextViewText(R.id.tv_widget_balance, balance)
            views.setTextViewText(R.id.tv_widget_balance_sub, balanceSub)
            views.setTextViewText(R.id.tv_widget_today_spend, todaySpend)
            views.setTextViewText(R.id.tv_widget_today_sub, todaySub)
            views.setTextViewText(R.id.tv_widget_month_spend, monthSpend)
            views.setTextViewText(R.id.tv_widget_month_sub, monthSub)
            views.setProgressBar(R.id.pb_widget_budget, 100, budgetPercent, false)

            views.setOnClickPendingIntent(
                R.id.balance_widget_root,
                VaultaQuickAddWidgetProvider.createQuickAddIntent(context, null, 200),
            )
            views.setOnClickPendingIntent(
                R.id.btn_balance_add,
                VaultaQuickAddWidgetProvider.createQuickAddIntent(context, "expense", 201),
            )

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
