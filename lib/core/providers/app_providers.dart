import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database/app_database.dart' as db;
import '../../data/repositories/budget_repository.dart';
import '../../data/repositories/goals_and_splits_repository.dart';
import '../../data/repositories/net_worth_repository.dart';
import '../../data/repositories/recurring_repository.dart';
import '../../data/repositories/wallet_repository.dart';
import '../../data/services/app_version_service.dart';
import '../../data/services/cloud_auth_service.dart';
import '../../data/services/cloud_sync_service.dart';
import '../../data/services/currency_service.dart';
import '../../data/services/gemini_advisor_service.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/receipt_storage_service.dart';
import '../../data/services/security_service.dart';
import '../../data/services/tigris_storage_service.dart';
import '../../data/services/user_profile_service.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/asset_liability.dart';
import '../../domain/entities/budget.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/recurring_rule.dart';
import '../../domain/entities/saved_location.dart';
import '../../domain/entities/savings_goal.dart';
import '../../domain/entities/split_iou.dart';
import '../../domain/entities/tag.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/entities/user_profile.dart';
import '../../domain/usecases/balance_calculator.dart';
import '../../domain/usecases/budget_calculator.dart';
import '../../domain/usecases/history_filter.dart';

final appDatabaseProvider = Provider<db.AppDatabase>((ref) {
  final database = db.AppDatabase();
  ref.onDispose(database.close);
  return database;
});

final walletRepositoryProvider = Provider<WalletRepository>((ref) {
  return WalletRepository(ref.watch(appDatabaseProvider));
});

final budgetRepositoryProvider = Provider<BudgetRepository>((ref) {
  return BudgetRepository(ref.watch(appDatabaseProvider));
});

final recurringRepositoryProvider = Provider<RecurringRepository>((ref) {
  return RecurringRepository(ref.watch(appDatabaseProvider));
});

final goalsAndSplitsRepositoryProvider =
    Provider<GoalsAndSplitsRepository>((ref) {
  return GoalsAndSplitsRepository(ref.watch(appDatabaseProvider));
});

final savingsGoalsStreamProvider = StreamProvider<List<SavingsGoal>>((ref) {
  return ref.watch(goalsAndSplitsRepositoryProvider).watchGoals();
});

final splitIousStreamProvider = StreamProvider<List<SplitIou>>((ref) {
  return ref.watch(goalsAndSplitsRepositoryProvider).watchSplitIous();
});

final netWorthRepositoryProvider = Provider<NetWorthRepository>((ref) {
  return NetWorthRepository(ref.watch(appDatabaseProvider));
});

final assetLiabilityItemsStreamProvider =
    StreamProvider<List<AssetLiabilityItem>>((ref) {
  return ref.watch(netWorthRepositoryProvider).watchItems();
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService();
});

final tigrisStorageProvider = Provider<TigrisStorageService>((ref) {
  return TigrisStorageService();
});

final appVersionServiceProvider = Provider<AppVersionService>((ref) {
  return AppVersionService();
});

final receiptStorageProvider = Provider<ReceiptStorageService>((ref) {
  return ReceiptStorageService(
    tigrisStorage: ref.watch(tigrisStorageProvider),
  );
});

final securityServiceProvider = Provider<SecurityService>((ref) {
  return SecurityService();
});

final geminiAdvisorServiceProvider = Provider<GeminiAdvisorService>((ref) {
  return GeminiAdvisorService();
});

final recurringRulesStreamProvider =
    StreamProvider<List<RecurringRuleEntity>>((ref) {
  return ref.watch(recurringRepositoryProvider).watchRules();
});

final recurringOccurrencesStreamProvider =
    StreamProvider<List<RecurringOccurrenceEntity>>((ref) {
  return ref.watch(recurringRepositoryProvider).watchOccurrences();
});

final salarySchedulesStreamProvider =
    StreamProvider<List<SalaryScheduleEntity>>((ref) {
  return ref.watch(recurringRepositoryProvider).watchSalarySchedules();
});

final budgetsStreamProvider = StreamProvider<List<BudgetEntity>>((ref) {
  return ref.watch(budgetRepositoryProvider).watchBudgets();
});

final budgetStatusesProvider = Provider<List<BudgetPeriodStatus>>((ref) {
  final budgets = ref.watch(budgetsStreamProvider).value ?? const <BudgetEntity>[];
  final txs =
      ref.watch(transactionsStreamProvider).value ?? const <TransactionRecord>[];
  final txTags =
      ref.watch(transactionTagIdsStreamProvider).value ?? const <String, List<String>>{};
  final now = DateTime.now();
  return budgets
      .where((b) => b.isActive)
      .map((b) => BudgetCalculator.evaluate(b, txs, now, txTagsByTxId: txTags))
      .toList();
});

final accountsStreamProvider = StreamProvider<List<Account>>((ref) {
  return ref.watch(walletRepositoryProvider).watchAccounts(includeArchived: true);
});

final transactionsStreamProvider =
    StreamProvider<List<TransactionRecord>>((ref) {
  return ref.watch(walletRepositoryProvider).watchTransactions();
});

final categoriesStreamProvider = StreamProvider<List<CategoryEntity>>((ref) {
  return ref.watch(walletRepositoryProvider).watchCategories();
});

final tagsStreamProvider = StreamProvider<List<TagEntity>>((ref) {
  return ref.watch(walletRepositoryProvider).watchTags();
});

final savedLocationsStreamProvider = StreamProvider<List<SavedLocation>>((ref) {
  return ref.watch(walletRepositoryProvider).watchSavedLocations();
});

final transactionTagIdsStreamProvider =
    StreamProvider<Map<String, List<String>>>((ref) {
  return ref.watch(walletRepositoryProvider).watchAllTransactionTagIds();
});

class HistoryFilterNotifier extends Notifier<HistoryFilterCriteria> {
  @override
  HistoryFilterCriteria build() => const HistoryFilterCriteria();

  void update(HistoryFilterCriteria criteria) => state = criteria;
  void reset() => state = const HistoryFilterCriteria();
}

final historyFilterProvider =
    NotifierProvider<HistoryFilterNotifier, HistoryFilterCriteria>(
  HistoryFilterNotifier.new,
);

final accountsWithBalanceProvider =
    Provider<AsyncValue<List<AccountWithBalance>>>((ref) {
  final accountsAsync = ref.watch(accountsStreamProvider);
  final txsAsync = ref.watch(transactionsStreamProvider);

  if (accountsAsync.isLoading || txsAsync.isLoading) {
    return const AsyncValue.loading();
  }
  if (accountsAsync.hasError) {
    return AsyncValue.error(
      accountsAsync.error!,
      accountsAsync.stackTrace ?? StackTrace.current,
    );
  }
  if (txsAsync.hasError) {
    return AsyncValue.error(
      txsAsync.error!,
      txsAsync.stackTrace ?? StackTrace.current,
    );
  }

  final accounts = accountsAsync.value ?? const <Account>[];
  final txs = txsAsync.value ?? const <TransactionRecord>[];

  return AsyncValue.data(
    accounts
        .map(
          (account) => AccountWithBalance(
            account: account,
            summary: BalanceCalculator.computeAccountBalance(account, txs),
          ),
        )
        .toList(),
  );
});

class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _storageKey = 'vaulta_theme_mode_v1';
  static const _storage = FlutterSecureStorage();
  bool _loaded = false;
  Future<void>? _loadingFuture;

  @override
  ThemeMode build() {
    _loadingFuture ??= _loadInitial();
    return ThemeMode.light;
  }

  Future<void> _loadInitial() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      if (ref.mounted && raw != null) {
        switch (raw) {
          case 'dark':
            state = ThemeMode.dark;
          case 'system':
            state = ThemeMode.system;
          case 'light':
            state = ThemeMode.light;
        }
      }
    } catch (_) {
      // Ignore in test/headless environments.
    } finally {
      _loaded = true;
    }
  }

  Future<ThemeMode> ensureLoaded() async {
    if (!_loaded) {
      await (_loadingFuture ??= _loadInitial());
    }
    return state;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    try {
      await _storage.write(key: _storageKey, value: mode.name);
    } catch (_) {}
  }

  Future<void> toggle() async {
    final next = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    await setThemeMode(next);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class PrivacyHideBalancesNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;

  void set(bool value) => state = value;
}

final privacyHideBalancesProvider =
    NotifierProvider<PrivacyHideBalancesNotifier, bool>(
  PrivacyHideBalancesNotifier.new,
);

class BoolSettingNotifier extends Notifier<bool> {
  BoolSettingNotifier(this._initial);
  final bool _initial;

  @override
  bool build() => _initial;

  void set(bool value) => state = value;
  void toggle() => state = !state;
}

final hapticFeedbackProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier(true),
);

final salaryAlertsProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier(true),
);

final billAlertsProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier(true),
);

final budgetAlertsProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier(true),
);

final quietHoursProvider = NotifierProvider<BoolSettingNotifier, bool>(
  () => BoolSettingNotifier(true),
);

class WeekStartNotifier extends Notifier<int> {
  @override
  int build() => DateTime.monday;

  void set(int day) => state = day;
}

final weekStartProvider = NotifierProvider<WeekStartNotifier, int>(
  WeekStartNotifier.new,
);

final userProfileServiceProvider = Provider<UserProfileService>((ref) {
  return UserProfileService();
});

class UserProfileNotifier extends Notifier<UserProfile> {
  bool _edited = false;
  bool _loaded = false;
  Future<void>? _loadingFuture;

  @override
  UserProfile build() {
    _loadingFuture ??= _loadInitial();
    return const UserProfile();
  }

  Future<void> _loadInitial() async {
    try {
      final loaded = await ref.read(userProfileServiceProvider).load();
      if (!_edited && ref.mounted) {
        state = loaded;
      }
    } finally {
      _loaded = true;
    }
  }

  Future<UserProfile> ensureLoaded() async {
    if (!_loaded) {
      await (_loadingFuture ??= _loadInitial());
    }
    return state;
  }

  Future<void> updateProfile(UserProfile next) async {
    _edited = true;
    final stamped = next.copyWith(updatedAt: DateTime.now());
    state = stamped;
    await ref.read(userProfileServiceProvider).save(stamped);
  }

  Future<void> reload() async {
    final loaded = await ref.read(userProfileServiceProvider).load();
    if (ref.mounted) {
      state = loaded;
    }
  }
}

class OnboardingCompletedNotifier extends Notifier<bool> {
  static const _key = 'onboarding_completed_v1';

  @override
  bool build() {
    Future.microtask(_load);
    return false;
  }

  Future<void> _load() async {
    try {
      final database = ref.read(appDatabaseProvider);
      final rows = await database.select(database.appSettings).get();
      final match = rows.where((r) => r.key == _key);
      if (match.isNotEmpty && match.first.value == 'true' && ref.mounted) {
        state = true;
      }
    } catch (_) {
      // Ignore in test environments where appDatabaseProvider may not be used.
    }
  }

  Future<void> markCompleted() async {
    state = true;
    final database = ref.read(appDatabaseProvider);
    await database.into(database.appSettings).insertOnConflictUpdate(
          db.AppSettingsCompanion.insert(
            key: _key,
            value: 'true',
            updatedAt: DateTime.now(),
          ),
        );
  }

  Future<void> reset() async {
    state = false;
    try {
      final database = ref.read(appDatabaseProvider);
      await (database.delete(database.appSettings)
            ..where((s) => s.key.equals(_key)))
          .go();
    } catch (_) {}
  }
}

final onboardingCompletedProvider =
    NotifierProvider<OnboardingCompletedNotifier, bool>(
  OnboardingCompletedNotifier.new,
);

final userProfileProvider =
    NotifierProvider<UserProfileNotifier, UserProfile>(
  UserProfileNotifier.new,
);

final cloudAuthServiceProvider = Provider<CloudAuthService>((ref) {
  return CloudAuthService();
});

final cloudSyncServiceProvider = Provider<CloudSyncService>((ref) {
  return CloudSyncService(
    ref.watch(appDatabaseProvider),
    ref.watch(userProfileServiceProvider),
    receiptStorage: ref.watch(receiptStorageProvider),
    tigrisStorage: ref.watch(tigrisStorageProvider),
  );
});

final cloudUserStreamProvider = StreamProvider<User?>((ref) {
  return ref.watch(cloudAuthServiceProvider).authStateChanges();
});

class LastCloudSyncNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  void set(DateTime time) => state = time;
}

final lastCloudSyncProvider =
    NotifierProvider<LastCloudSyncNotifier, DateTime?>(
  LastCloudSyncNotifier.new,
);

final currencyServiceProvider = Provider<CurrencyService>((ref) {
  return CurrencyService(ref.watch(appDatabaseProvider));
});

class DefaultCurrencyNotifier extends Notifier<String> {
  @override
  String build() {
    Future.microtask(ensureLoaded);
    return 'INR';
  }

  Future<void> ensureLoaded() async {
    final code = await ref.read(currencyServiceProvider).loadDefaultCurrency();
    if (state != code) state = code;
  }

  Future<void> setCurrency(String code) async {
    final upper = code.toUpperCase();
    state = upper;
    await ref.read(currencyServiceProvider).saveDefaultCurrency(upper);
  }
}

final defaultCurrencyProvider =
    NotifierProvider<DefaultCurrencyNotifier, String>(
  DefaultCurrencyNotifier.new,
);

class FxRatesNotifier extends Notifier<FxRatesSnapshot> {
  @override
  FxRatesSnapshot build() {
    Future.microtask(() => refresh());
    return FxRatesSnapshot(
      ratesFromInr: CurrencyService.fallbackRatesFromInr(),
      updatedAt: DateTime.now(),
      isLive: false,
    );
  }

  Future<void> refresh({bool force = false}) async {
    final snap = await ref
        .read(currencyServiceProvider)
        .loadRates(forceRefresh: force);
    state = snap;
  }
}

final fxRatesProvider = NotifierProvider<FxRatesNotifier, FxRatesSnapshot>(
  FxRatesNotifier.new,
);
