import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/budget_calculator.dart';
import '../activity/activity_screen.dart';
import '../ai/vaulta_ai_screen.dart';
import '../budgets/budgets_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../insights/insights_screen.dart';
import '../settings/settings_screen.dart';
import '../transactions/add_transaction_screen.dart';
import '../wallets/add_edit_account_screen.dart';
import '../wallets/wallets_screen.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/glass_card.dart';

/// 5-tab floating glassmorphic navigation shell with smooth animated transitions
/// (Home, Wallets, Add, Budgets, Activity).
class VaultaShell extends ConsumerStatefulWidget {
  const VaultaShell({super.key, this.initialQuickAction});

  final String? initialQuickAction;

  @override
  ConsumerState<VaultaShell> createState() => _VaultaShellState();
}

class _VaultaShellState extends ConsumerState<VaultaShell>
    with SingleTickerProviderStateMixin {
  static const MethodChannel _quickAddChannel = MethodChannel('vaulta/quick_add');

  int _selectedIndex = 0;
  int _slideDirection = 1;
  late final AnimationController _tabAnimCtrl;
  late final Animation<double> _tabCurve;
  late final List<Widget> _tabs;

  @override
  void initState() {
    super.initState();
    _tabAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
    _tabCurve = CurvedAnimation(
      parent: _tabAnimCtrl,
      curve: Curves.easeOutCubic,
    );
    _tabs = [
      DashboardScreen(
        onNavigateToTab: _switchTab,
      ),
      const WalletsScreen(),
      const BudgetsScreen(),
      const ActivityScreen(),
    ];
    _quickAddChannel.setMethodCallHandler((call) async {
      if (call.method == 'onQuickAdd' && mounted) {
        _handleQuickAddAction(call.arguments as String?);
      }
    });
    Future.microtask(() async {
      await _consumePendingQuickAdd();
      if (mounted && widget.initialQuickAction != null) {
        _handleQuickAddAction(widget.initialQuickAction);
      }
      final alertsEnabled = ref.read(budgetAlertsProvider) ||
          ref.read(billAlertsProvider) ||
          ref.read(salaryAlertsProvider);
      if (alertsEnabled) {
        await ref.read(notificationServiceProvider).requestPermission();
      }
      await ref
          .read(budgetRepositoryProvider)
          .archiveExpiredCustomBudgets(DateTime.now());
      await ref.read(recurringRepositoryProvider).processDueAutoDebits();
      final updateInfo =
          await ref.read(appVersionServiceProvider).checkForUpdate();
      if (updateInfo != null && mounted) {
        await showAppUpdateDialog(context, updateInfo);
      }
    });
  }

  Future<void> _consumePendingQuickAdd() async {
    try {
      final action =
          await _quickAddChannel.invokeMethod<String>('consumePendingAction');
      if (mounted && action != null && action.isNotEmpty) {
        _handleQuickAddAction(action);
      }
    } catch (_) {
      // Channel unavailable on non-Android platforms or widget tests.
    }
  }

  void _handleQuickAddAction(String? action) {
    if (!mounted || action == null) return;
    if (action == 'ai') {
      Navigator.of(context).push(
        VaultaPageRoute(
          builder: (_) => const VaultaAiScreen(),
        ),
      );
      return;
    }
    if (action.startsWith('expense:')) {
      final catHint = action.substring('expense:'.length).trim().toLowerCase();
      final cats = ref.read(categoriesStreamProvider).value ?? const [];
      String? matchedCatId;
      for (final c in cats) {
        if (c.type == 'expense' && c.name.toLowerCase().contains(catHint)) {
          matchedCatId = c.id;
          break;
        }
      }
      Navigator.of(context).push(
        VaultaPageRoute(
          builder: (_) => AddTransactionScreen(
            initialType: TransactionType.expense,
            initialCategoryId: matchedCatId,
          ),
        ),
      );
      return;
    }
    final TransactionType? type = switch (action) {
      'expense' => TransactionType.expense,
      'income' => TransactionType.income,
      'transfer' => TransactionType.transfer,
      _ => null,
    };
    if (type == null) return;
    Navigator.of(context).push(
      VaultaPageRoute(
        builder: (_) => AddTransactionScreen(initialType: type),
      ),
    );
  }

  String? _lastWidgetSummaryKey;

  void _syncHomeWidgets() {
    final accountsWithBal =
        ref.read(accountsWithBalanceProvider).value ?? const [];
    final txs = ref.read(transactionsStreamProvider).value ?? const [];
    final statuses = ref.read(budgetStatusesProvider);
    final hide = ref.read(privacyHideBalancesProvider);

    final now = DateTime.now();
    var totalMinor = 0;
    var activeWallets = 0;
    for (final a in accountsWithBal) {
      if (!a.account.isArchived && a.account.includeInTotal) {
        totalMinor += a.summary.currentBalanceMinor;
        activeWallets++;
      }
    }

    var todayMinor = 0;
    var todayCount = 0;
    var monthMinor = 0;
    for (final tx in txs) {
      if (tx.type != TransactionType.expense) continue;
      if (tx.transactionAt.year == now.year &&
          tx.transactionAt.month == now.month) {
        monthMinor += tx.amountMinor;
        if (tx.transactionAt.day == now.day) {
          todayMinor += tx.amountMinor;
          todayCount++;
        }
      }
    }

    var totalBudgetLimit = 0;
    var totalBudgetSpent = 0;
    for (final s in statuses) {
      if (s.effectiveAllowanceMinor > 0) {
        totalBudgetLimit += s.effectiveAllowanceMinor;
        totalBudgetSpent += s.spentMinor;
      }
    }
    final budgetPct = totalBudgetLimit > 0
        ? ((totalBudgetSpent * 100) / totalBudgetLimit).round().clamp(0, 100)
        : 0;

    String fmt(int inrMinor, {bool trim = false}) {
      if (hide) return Money.masked();
      return Money.format(
        inrMinor,
        trimTrailingZeroDecimals: trim,
      );
    }

    final balanceStr = fmt(totalMinor);
    final balanceSub = hide
        ? 'Private mode active'
        : '↗ $activeWallets active wallet${activeWallets == 1 ? '' : 's'}';
    final todayStr = fmt(todayMinor, trim: true);
    final todaySub = todayCount == 0
        ? 'No expenses yet'
        : '$todayCount expense${todayCount == 1 ? '' : 's'} today';
    final monthStr = fmt(monthMinor, trim: true);
    final monthSub = totalBudgetLimit > 0
        ? 'Budget used: $budgetPct%'
        : 'This month spend';

    final key =
        '$balanceStr|$balanceSub|$todayStr|$todaySub|$monthStr|$monthSub|$budgetPct';
    if (key == _lastWidgetSummaryKey) return;
    _lastWidgetSummaryKey = key;

    Future.microtask(() async {
      try {
        await _quickAddChannel.invokeMethod('updateWidgetSummary', {
          'balance': balanceStr,
          'balanceSub': balanceSub,
          'todaySpend': todayStr,
          'todaySub': todaySub,
          'monthSpend': monthStr,
          'monthSub': monthSub,
          'budgetPercent': budgetPct,
        });
      } catch (_) {
        // Ignore in tests or non-Android platforms.
      }
    });
  }

  @override
  void dispose() {
    _quickAddChannel.setMethodCallHandler(null);
    _tabAnimCtrl.dispose();
    super.dispose();
  }

  void _switchTab(int index) {
    if (index == _selectedIndex) return;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() {
      _slideDirection = index > _selectedIndex ? 1 : -1;
      _selectedIndex = index;
    });
    if (!disableAnimations) {
      _tabAnimCtrl.forward(from: 0.0);
    } else {
      _tabAnimCtrl.value = 1.0;
    }
  }

  Future<void> _dispatchBudgetThresholdNotifications(
    List<BudgetPeriodStatus> statuses,
  ) async {
    if (!ref.read(budgetAlertsProvider)) return;
    final budgetRepo = ref.read(budgetRepositoryProvider);
    final notif = ref.read(notificationServiceProvider);
    final quietHours = ref.read(quietHoursProvider);

    for (final status in statuses) {
      final newlyCrossed = await budgetRepo.recordNewThresholdAlerts(status);
      if (newlyCrossed.isEmpty) continue;
      final highest = newlyCrossed.last;
      await notif.showInstantAlert(
        id: status.budget.id.hashCode ^ highest,
        title: '${status.budget.name} reached $highest%',
        body:
            'Spent ${Money.format(status.spentMinor, trimTrailingZeroDecimals: true)} of ${Money.format(status.effectiveAllowanceMinor, trimTrailingZeroDecimals: true)}.',
        respectQuietHours: quietHours,
      );
    }
  }

  void _openAddTransaction([TransactionType type = TransactionType.expense]) {
    final accounts = ref.read(accountsStreamProvider).value ?? const [];
    final hasActiveWallet = accounts.any((a) => !a.isArchived);
    if (!hasActiveWallet) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Wallet Required'),
          content: const Text(
            'Please add your first wallet (bank, cash, or card) before creating a transaction.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  VaultaPageRoute(
                    builder: (_) => const AddEditAccountScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Wallet'),
            ),
          ],
        ),
      );
      return;
    }
    Navigator.of(context).push(
      VaultaPageRoute(
        builder: (_) => AddTransactionScreen(initialType: type),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<BudgetPeriodStatus>>(budgetStatusesProvider, (_, next) {
      _dispatchBudgetThresholdNotifications(next);
    });
    ref.watch(accountsWithBalanceProvider);
    ref.watch(transactionsStreamProvider);
    ref.watch(privacyHideBalancesProvider);
    ref.watch(defaultCurrencyProvider);
    ref.watch(fxRatesProvider);
    _syncHomeWidgets();

    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        appBar: AppBar(
          title: Text('Vaulta', style: Theme.of(context).textTheme.titleLarge),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: GestureDetector(
                onTapDown: (details) => Navigator.of(context).push(
                  VaultaPageRoute(
                    builder: (_) => VaultaAiScreen(
                      launchOrigin: details.globalPosition,
                    ),
                  ),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF2563EB), Color(0xFF06B6D4)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 15,
                        color: Colors.white,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'AI',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Analytics & Reports',
              onPressed: () => Navigator.of(context).push(
                VaultaPageRoute(builder: (_) => const InsightsScreen()),
              ),
              icon: const Icon(Icons.bar_chart_rounded),
            ),
            IconButton(
              tooltip: 'Settings & Privacy',
              onPressed: () => Navigator.of(context).push(
                VaultaPageRoute(builder: (_) => const SettingsScreen()),
              ),
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ),
        body: SafeArea(
          bottom: false,
          child: AnimatedBuilder(
            animation: _tabCurve,
            builder: (context, child) {
              final t = _tabCurve.value;
              final offset = (disableAnimations || _tabAnimCtrl.isCompleted)
                  ? Offset.zero
                  : Offset(_slideDirection * 0.025 * (1.0 - t), 0);
              return FractionalTranslation(
                translation: offset,
                child: child,
              );
            },
            child: RepaintBoundary(
              child: IndexedStack(
                index: _selectedIndex,
                children: _tabs,
              ),
            ),
          ),
        ),
        bottomNavigationBar: _FloatingGlassNav(
          selectedIndex: _selectedIndex,
          onSelect: _switchTab,
          onAddTap: () => _openAddTransaction(TransactionType.expense),
          onAddLongPress: () {
            HapticFeedback.mediumImpact();
            Navigator.of(context).push(
              VaultaPageRoute(builder: (_) => const VaultaAiScreen()),
            );
          },
        ),
      ),
    );
  }
}

/// Sculpted liquid-glass floating dock matching the reference silhouette:
/// rounded pill ends, smooth raised center dome around the `+` orb,
/// iridescent rim stroke, and frosted active-tab glass tile.
class _FloatingGlassNav extends StatelessWidget {
  const _FloatingGlassNav({
    required this.selectedIndex,
    required this.onSelect,
    required this.onAddTap,
    this.onAddLongPress,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onAddTap;
  final VoidCallback? onAddLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final barColor = isDark
        ? Colors.white.withValues(alpha: 0.09)
        : Colors.white;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : const Color(0xFFE2E8F0);

    Widget bar = Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: barColor,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: borderColor, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.08),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _NavButton(
            label: 'Home',
            icon: Icons.home_outlined,
            activeIcon: Icons.home_rounded,
            selected: selectedIndex == 0,
            onTap: () => onSelect(0),
          ),
          _NavButton(
            label: 'Wallets',
            icon: Icons.account_balance_wallet_outlined,
            activeIcon: Icons.account_balance_wallet_rounded,
            selected: selectedIndex == 1,
            onTap: () => onSelect(1),
          ),
          GestureDetector(
            onTap: onAddTap,
            onLongPress: onAddLongPress,
            child: Semantics(
              label: 'Add transaction',
              button: true,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primaryAccent,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.32),
                    width: 1.0,
                  ),
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
            ),
          ),
          _NavButton(
            label: 'Budget',
            icon: Icons.pie_chart_outline_rounded,
            activeIcon: Icons.pie_chart_rounded,
            selected: selectedIndex == 2,
            onTap: () => onSelect(2),
          ),
          _NavButton(
            label: 'Activity',
            icon: Icons.event_available_outlined,
            activeIcon: Icons.event_available_rounded,
            selected: selectedIndex == 3,
            onTap: () => onSelect(3),
          ),
        ],
      ),
    );

    if (isDark && !disableAnimations) {
      bar = ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: bar,
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: bar,
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final color = selected
        ? (isDark ? Colors.white : colors.primaryAccent)
        : colors.textSecondary;

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: selected ? 1.08 : 1.0,
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: Icon(
                selected ? activeIcon : icon,
                color: selected ? colors.primaryAccent : color,
                size: 22,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: selected ? 18 : 0,
              height: 3,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: colors.primaryAccent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
