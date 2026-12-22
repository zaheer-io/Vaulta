package com.vaulta.app.vaulta

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var pendingQuickAddAction: String? = null
    private var quickAddChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractQuickAddAction(intent)?.let {
            pendingQuickAddAction = it
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = extractQuickAddAction(intent) ?: return
        if (quickAddChannel != null) {
            quickAddChannel?.invokeMethod("onQuickAdd", action)
        } else {
            pendingQuickAddAction = action
        }
    }

    private fun extractQuickAddAction(intent: Intent?): String? {
        val action = intent?.getStringExtra("quick_add_action")
        if (!action.isNullOrBlank()) {
            intent?.removeExtra("quick_add_action")
            return action
        }
        return null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "vaulta/app_info",
        ).setMethodCallHandler { call, result ->
            if (call.method == "getVersionInfo") {
                try {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        info.longVersionCode.toInt()
                    } else {
                        @Suppress("DEPRECATION")
                        info.versionCode
                    }
                    result.success(
                        mapOf(
                            "versionName" to (info.versionName ?: "1.0.0"),
                            "buildNumber" to versionCode,
                        ),
                    )
                } catch (e: Exception) {
                    result.error("UNAVAILABLE", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }

        quickAddChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "vaulta/quick_add",
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingAction" -> {
                        val action = pendingQuickAddAction
                        pendingQuickAddAction = null
                        result.success(action)
                    }
                    "updateWidgetSummary" -> {
                        val args = call.arguments as? Map<*, *>
                        val balance = args?.get("balance") as? String ?: "₹0.00"
                        val balanceSub = args?.get("balanceSub") as? String ?: "↗ Active wallets"
                        val todaySpend = args?.get("todaySpend") as? String ?: "₹0"
                        val todaySub = args?.get("todaySub") as? String ?: "No expenses yet"
                        val monthSpend = args?.get("monthSpend") as? String ?: "₹0"
                        val monthSub = args?.get("monthSub") as? String ?: "Budget used: 0%"
                        val budgetPercent = (args?.get("budgetPercent") as? Number)?.toInt() ?: 0
                        getSharedPreferences(
                            VaultaBalanceWidgetProvider.PREFS_NAME,
                            MODE_PRIVATE,
                        ).edit()
                            .putString(VaultaBalanceWidgetProvider.KEY_BALANCE, balance)
                            .putString(VaultaBalanceWidgetProvider.KEY_BALANCE_SUB, balanceSub)
                            .putString(VaultaBalanceWidgetProvider.KEY_TODAY_SPEND, todaySpend)
                            .putString(VaultaBalanceWidgetProvider.KEY_TODAY_SUB, todaySub)
                            .putString(VaultaBalanceWidgetProvider.KEY_MONTH_SPEND, monthSpend)
                            .putString(VaultaBalanceWidgetProvider.KEY_MONTH_SUB, monthSub)
                            .putInt(VaultaBalanceWidgetProvider.KEY_BUDGET_PERCENT, budgetPercent)
                            .apply()
                        VaultaBalanceWidgetProvider.updateAll(this@MainActivity)
                        result.success(true)
                    }
                    "requestPinQuickAddWidget" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val appWidgetManager = AppWidgetManager.getInstance(this@MainActivity)
                            if (appWidgetManager != null && appWidgetManager.isRequestPinAppWidgetSupported) {
                                val provider = ComponentName(
                                    this@MainActivity,
                                    VaultaQuickAddWidgetProvider::class.java,
                                )
                                val requested = appWidgetManager.requestPinAppWidget(provider, null, null)
                                result.success(requested)
                            } else {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }
}
