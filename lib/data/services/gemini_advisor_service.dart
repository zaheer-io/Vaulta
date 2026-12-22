import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';

import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/budget.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/recurring_rule.dart';
import '../../domain/entities/saved_location.dart';
import '../../domain/entities/tag.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/balance_calculator.dart';
import '../../domain/usecases/budget_calculator.dart';

class GeminiAdvisorException implements Exception {
  const GeminiAdvisorException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

enum AiApiProvider { openRouter, groq }

class AiModelOption {
  const AiModelOption({
    required this.id,
    required this.label,
    required this.provider,
    required this.badge,
    this.isFree = false,
    this.supportsVision = false,
    this.apiProvider = AiApiProvider.openRouter,
  });

  final String id;
  final String label;
  final String provider;
  final String badge;
  final bool isFree;
  final bool supportsVision;
  final AiApiProvider apiProvider;
}

enum AiResponseStyle { concise, detailed }

class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.totalTokens,
    this.modelUsed,
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final int? totalTokens;
  final String? modelUsed;

  Map<String, dynamic> toJson() => {
        'id': id,
        'isUser': isUser,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
        if (totalTokens != null) 'totalTokens': totalTokens,
        if (modelUsed != null) 'modelUsed': modelUsed,
      };

  static AiChatMessage? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final isUser = json['isUser'] as bool?;
    final text = json['text'] as String?;
    final tsRaw = json['timestamp'] as String?;
    if (id == null || isUser == null || text == null || tsRaw == null) {
      return null;
    }
    final ts = DateTime.tryParse(tsRaw);
    if (ts == null) return null;
    return AiChatMessage(
      id: id,
      isUser: isUser,
      text: text,
      timestamp: ts,
      totalTokens: (json['totalTokens'] as num?)?.toInt(),
      modelUsed: json['modelUsed'] as String?,
    );
  }
}

class GeminiAdviceResult {
  const GeminiAdviceResult({
    required this.text,
    required this.promptLabel,
    required this.generatedAt,
    this.totalTokens,
    this.fromCache = false,
  });

  final String text;
  final String promptLabel;
  final DateTime generatedAt;
  final int? totalTokens;
  final bool fromCache;
}

class FinancialSnapshotSummary {
  const FinancialSnapshotSummary({
    required this.compactPromptContext,
    required this.monthIncomeMinor,
    required this.monthExpenseMinor,
    required this.totalBalanceMinor,
    required this.committedMonthlyBillsMinor,
    required this.activeBudgetCount,
    required this.fingerprint,
  });

  final String compactPromptContext;
  final int monthIncomeMinor;
  final int monthExpenseMinor;
  final int totalBalanceMinor;
  final int committedMonthlyBillsMinor;
  final int activeBudgetCount;
  final String fingerprint;
}

class GeminiAdvisorService {
  GeminiAdvisorService({
    FlutterSecureStorage? storage,
  }) : _storage = storage ?? const FlutterSecureStorage();

  static const String _endpoint =
      'https://openrouter.ai/api/v1/chat/completions';
  static const String _groqEndpoint =
      'https://api.groq.com/openai/v1/chat/completions';
  static const String _storageApiKeyKey = 'vaulta_openrouter_api_key_v1';
  static const String _storageGroqApiKeyKey = 'vaulta_groq_api_key_v1';
  static const String _storageProviderKey = 'vaulta_ai_provider_v1';
  static const String _storageModelKey = 'vaulta_openrouter_model_v1';
  static const String _storageStyleKey = 'vaulta_ai_response_style_v1';
  static const String _storageChatHistoryKey = 'vaulta_ai_chat_history_v1';

  static const String defaultModel = 'google/gemini-2.5-flash-lite';
  static const String defaultGroqModel = 'qwen/qwen3.8-27b';

  static const List<AiModelOption> modelCatalog = [
    // Paid / Reliable Receipt OCR & Chat Models
    AiModelOption(
      id: 'google/gemini-2.5-flash-lite',
      label: 'Gemini 2.5 Flash Lite',
      provider: 'Google',
      badge: 'OCR + Chat • Fast',
      isFree: false,
      supportsVision: true,
    ),
    AiModelOption(
      id: 'google/gemini-2.5-flash',
      label: 'Gemini 2.5 Flash',
      provider: 'Google',
      badge: 'OCR + Chat • Accurate',
      isFree: false,
      supportsVision: true,
    ),
    AiModelOption(
      id: 'google/gemini-2.0-flash-001',
      label: 'Gemini 2.0 Flash',
      provider: 'Google',
      badge: 'OCR + Chat • Reliable',
      isFree: false,
      supportsVision: true,
    ),
    AiModelOption(
      id: 'openai/gpt-4o-mini',
      label: 'GPT-4o Mini',
      provider: 'OpenAI',
      badge: 'OCR + Chat • Balanced',
      isFree: false,
      supportsVision: true,
    ),
    AiModelOption(
      id: 'openai/gpt-4.1-mini',
      label: 'GPT-4.1 Mini',
      provider: 'OpenAI',
      badge: 'OCR + Chat • Smart',
      isFree: false,
      supportsVision: true,
    ),
    AiModelOption(
      id: 'openai/gpt-4o',
      label: 'GPT-4o',
      provider: 'OpenAI',
      badge: 'OCR + Chat • Pro',
      isFree: false,
      supportsVision: true,
    ),
    // Free Tier Models (Chat & Finance Analysis)
    AiModelOption(
      id: 'openrouter/free',
      label: 'OpenRouter Auto Free',
      provider: 'OpenRouter',
      badge: 'Free • Auto Chat',
      isFree: true,
      supportsVision: false,
    ),
    AiModelOption(
      id: 'meta-llama/llama-3.3-70b-instruct:free',
      label: 'Llama 3.3 70B',
      provider: 'Meta',
      badge: 'Free • Smart Chat',
      isFree: true,
      supportsVision: false,
    ),
    AiModelOption(
      id: 'deepseek/deepseek-r1-0528:free',
      label: 'DeepSeek R1',
      provider: 'DeepSeek',
      badge: 'Free • Reasoning',
      isFree: true,
      supportsVision: false,
    ),
    AiModelOption(
      id: 'google/gemma-3-27b-it:free',
      label: 'Gemma 3 27B',
      provider: 'Google',
      badge: 'Free • General',
      isFree: true,
      supportsVision: false,
    ),
    AiModelOption(
      id: 'nvidia/nemotron-3-ultra-550b-a55b:free',
      label: 'Nemotron 3 Ultra',
      provider: 'NVIDIA',
      badge: 'Free • Finance',
      isFree: true,
      supportsVision: false,
    ),
    AiModelOption(
      id: 'mistralai/mistral-small-3.1-24b-instruct:free',
      label: 'Mistral Small 3.1',
      provider: 'Mistral',
      badge: 'Free • Fast',
      isFree: true,
      supportsVision: false,
    ),
    // Groq Free Tier Models (Fast & Free API)
    AiModelOption(
      id: 'qwen/qwen3.8-27b',
      label: 'Qwen 3.8 27B',
      provider: 'Qwen',
      badge: 'Free • OCR + Chat',
      isFree: true,
      supportsVision: true,
      apiProvider: AiApiProvider.groq,
    ),
    AiModelOption(
      id: 'openai/gpt-oss-120b',
      label: 'GPT OSS 120B',
      provider: 'OpenAI',
      badge: 'Free • Deep Reasoning',
      isFree: true,
      supportsVision: false,
      apiProvider: AiApiProvider.groq,
    ),
    AiModelOption(
      id: 'openai/gpt-oss-20b',
      label: 'GPT OSS 20B',
      provider: 'OpenAI',
      badge: 'Free • Ultra-Fast Chat',
      isFree: true,
      supportsVision: false,
      apiProvider: AiApiProvider.groq,
    ),
  ];

  static List<AiModelOption> get paidModels => modelCatalog
      .where((m) => m.apiProvider == AiApiProvider.openRouter && !m.isFree)
      .toList();

  static List<AiModelOption> get freeModels => modelCatalog
      .where((m) => m.apiProvider == AiApiProvider.openRouter && m.isFree)
      .toList();

  static List<AiModelOption> get groqModels =>
      modelCatalog.where((m) => m.apiProvider == AiApiProvider.groq).toList();

  static bool modelSupportsVision(String modelId) {
    final opt = findModelOption(modelId);
    if (opt != null) return opt.supportsVision;
    final lower = modelId.toLowerCase();
    return lower.contains('gemini') ||
        lower.contains('gpt-4o') ||
        lower.contains('gpt-4.1') ||
        lower.contains('qwen3.8') ||
        lower.contains('llama-4');
  }

  static List<String> get availableModels =>
      modelCatalog.map((m) => m.id).toList();

  static AiModelOption? findModelOption(String id) {
    for (final m in modelCatalog) {
      if (m.id == id) return m;
    }
    return null;
  }

  // Pass via --dart-define=OPENROUTER_API_KEY=... or configure in Vaulta AI Settings.
  static const String _envApiKey = String.fromEnvironment('OPENROUTER_API_KEY');

  final FlutterSecureStorage _storage;

  Future<String> getApiKey() async {
    try {
      final stored = await _storage.read(key: _storageApiKeyKey);
      if (stored != null && stored.trim().isNotEmpty) {
        return stored.trim();
      }
    } catch (_) {
      // Ignore secure storage read issues in tests/headless environments.
    }
    if (_envApiKey.trim().isNotEmpty) return _envApiKey.trim();
    return '';
  }

  Future<void> setCustomApiKey(String? key) async {
    if (key == null || key.trim().isEmpty) {
      await _storage.delete(key: _storageApiKeyKey);
    } else {
      await _storage.write(key: _storageApiKeyKey, value: key.trim());
    }
  }

  Future<bool> hasCustomApiKey() async {
    try {
      final stored = await _storage.read(key: _storageApiKeyKey);
      return stored != null && stored.trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<String> getGroqApiKey() async {
    try {
      final stored = await _storage.read(key: _storageGroqApiKeyKey);
      if (stored != null && stored.trim().isNotEmpty) {
        return stored.trim();
      }
    } catch (_) {}
    return '';
  }

  Future<void> setGroqApiKey(String? key) async {
    if (key == null || key.trim().isEmpty) {
      await _storage.delete(key: _storageGroqApiKeyKey);
    } else {
      await _storage.write(key: _storageGroqApiKeyKey, value: key.trim());
    }
  }

  Future<bool> hasGroqApiKey() async {
    try {
      final stored = await _storage.read(key: _storageGroqApiKeyKey);
      return stored != null && stored.trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<AiApiProvider> getActiveProvider() async {
    try {
      final stored = await _storage.read(key: _storageProviderKey);
      if (stored == 'groq') return AiApiProvider.groq;
      if (stored == 'openrouter') return AiApiProvider.openRouter;
    } catch (_) {}
    final model = await getModel();
    final opt = findModelOption(model);
    if (opt != null) return opt.apiProvider;
    return AiApiProvider.openRouter;
  }

  Future<void> setActiveProvider(AiApiProvider provider) async {
    await _storage.write(
      key: _storageProviderKey,
      value: provider == AiApiProvider.groq ? 'groq' : 'openrouter',
    );
  }

  Future<String> getModel() async {
    try {
      final stored = await _storage.read(key: _storageModelKey);
      if (stored != null &&
          stored.trim().isNotEmpty &&
          stored.trim() != 'google/gemini-2.0-flash-001') {
        return stored.trim();
      }
    } catch (_) {}
    return defaultModel;
  }

  Future<void> setModel(String model) async {
    await _storage.write(key: _storageModelKey, value: model.trim());
  }

  Future<AiResponseStyle> getResponseStyle() async {
    try {
      final raw = await _storage.read(key: _storageStyleKey);
      if (raw == 'detailed') return AiResponseStyle.detailed;
    } catch (_) {}
    return AiResponseStyle.concise;
  }

  Future<void> setResponseStyle(AiResponseStyle style) async {
    await _storage.write(
      key: _storageStyleKey,
      value: style == AiResponseStyle.detailed ? 'detailed' : 'concise',
    );
  }

  Future<List<AiChatMessage>> loadChatHistory() async {
    try {
      final raw = await _storage.read(key: _storageChatHistoryKey);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(AiChatMessage.tryFromJson)
          .whereType<AiChatMessage>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveChatHistory(List<AiChatMessage> messages) async {
    try {
      final trimmed =
          messages.length > 24 ? messages.sublist(messages.length - 24) : messages;
      await _storage.write(
        key: _storageChatHistoryKey,
        value: jsonEncode([for (final m in trimmed) m.toJson()]),
      );
    } catch (_) {
      // Best-effort persistence.
    }
  }

  Future<void> clearChatHistory() async {
    try {
      await _storage.delete(key: _storageChatHistoryKey);
    } catch (_) {}
  }

  /// Builds a comprehensive yet token-efficient summary of ALL app data:
  /// wallets, categories, labels/tags, saved locations, location-based spend,
  /// all budgets (with previous/yesterday periods), recent transactions, and bills.
  static FinancialSnapshotSummary buildSnapshot({
    required List<Account> accounts,
    required List<TransactionRecord> transactions,
    required List<BudgetPeriodStatus> budgetStatuses,
    required List<CategoryEntity> categories,
    required List<RecurringRuleEntity> recurringRules,
    required List<SalaryScheduleEntity> salarySchedules,
    List<TagEntity> tags = const [],
    List<SavedLocation> savedLocations = const [],
    Map<String, List<String>> txTagIds = const {},
    String appSettingsContext = '',
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final monthStart = DateTime(now.year, now.month, 1);
    final monthEnd = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
    final prevMonthStart = DateTime(now.year, now.month - 1, 1);
    final prevMonthEnd = DateTime(now.year, now.month, 0, 23, 59, 59);

    final activeAccounts = accounts.where((a) => !a.isArchived).toList();
    var totalBalanceMinor = 0;
    final accountSummaries = <String>[];
    for (final acc in activeAccounts) {
      final bal = BalanceCalculator.computeAccountBalance(acc, transactions);
      if (!acc.type.isLiability) {
        totalBalanceMinor += bal.currentBalanceMinor;
      } else {
        totalBalanceMinor -= bal.currentBalanceMinor;
      }
      accountSummaries.add(
        '${acc.name}(${acc.type.name}): ${Money.format(bal.currentBalanceMinor, trimTrailingZeroDecimals: true)}',
      );
    }

    final catById = {for (final c in categories) c.id: c.name};
    final accById = {for (final a in accounts) a.id: a.name};
    final tagById = {for (final t in tags) t.id: t.name};
    var monthIncomeMinor = 0;
    var monthExpenseMinor = 0;
    var prevMonthExpenseMinor = 0;
    var todayExpenseMinor = 0;
    var yesterdayExpenseMinor = 0;
    final categorySpend = <String, int>{};
    final placeSpend = <String, ({int amount, int count})>{};
    final locationSpend = <String, ({int amount, int count})>{};
    final tagSpend = <String, ({int amount, int count})>{};

    for (final tx in transactions) {
      if (tx.isDeleted) continue;

      if (tx.type == TransactionType.expense) {
        final txDay = DateTime(
          tx.transactionAt.year,
          tx.transactionAt.month,
          tx.transactionAt.day,
        );
        if (txDay == todayStart) {
          todayExpenseMinor += tx.amountMinor;
        } else if (txDay == yesterdayStart) {
          yesterdayExpenseMinor += tx.amountMinor;
        }

        final loc = tx.locationText?.trim();
        if (loc != null && loc.isNotEmpty) {
          final existingLoc = locationSpend[loc];
          locationSpend[loc] = (
            amount: (existingLoc?.amount ?? 0) + tx.amountMinor,
            count: (existingLoc?.count ?? 0) + 1,
          );
        }

        final label = (loc != null && loc.isNotEmpty)
            ? loc
            : ((tx.description?.trim().isNotEmpty ?? false)
                ? tx.description!.trim()
                : null);
        if (label != null) {
          final existing = placeSpend[label];
          placeSpend[label] = (
            amount: (existing?.amount ?? 0) + tx.amountMinor,
            count: (existing?.count ?? 0) + 1,
          );
        }

        for (final tid in (txTagIds[tx.id] ?? const <String>[])) {
          final tName = tagById[tid];
          if (tName != null) {
            final existingTag = tagSpend[tName];
            tagSpend[tName] = (
              amount: (existingTag?.amount ?? 0) + tx.amountMinor,
              count: (existingTag?.count ?? 0) + 1,
            );
          }
        }
      }

      if (!tx.transactionAt.isBefore(monthStart) &&
          !tx.transactionAt.isAfter(monthEnd)) {
        if (tx.type == TransactionType.income) {
          monthIncomeMinor += tx.amountMinor;
        } else if (tx.type == TransactionType.expense) {
          monthExpenseMinor += tx.amountMinor;
          final catName = catById[tx.categoryId] ?? 'Uncategorized';
          categorySpend[catName] =
              (categorySpend[catName] ?? 0) + tx.amountMinor;
        }
      } else if (!tx.transactionAt.isBefore(prevMonthStart) &&
          !tx.transactionAt.isAfter(prevMonthEnd)) {
        if (tx.type == TransactionType.expense) {
          prevMonthExpenseMinor += tx.amountMinor;
        }
      }
    }

    final topCategories = categorySpend.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topPlaces = placeSpend.entries.toList()
      ..sort((a, b) => b.value.amount.compareTo(a.value.amount));
    final topLocations = locationSpend.entries.toList()
      ..sort((a, b) => b.value.amount.compareTo(a.value.amount));
    final topTags = tagSpend.entries.toList()
      ..sort((a, b) => b.value.amount.compareTo(a.value.amount));

    final activeBills = recurringRules
        .where(
          (r) =>
              r.status == RecurringStatus.active &&
              r.type == RecurringRuleType.expectedExpense,
        )
        .toList()
      ..sort((a, b) => a.nextDueDate.compareTo(b.nextDueDate));

    var committedMonthlyBillsMinor = 0;
    for (final r in activeBills) {
      switch (r.frequency) {
        case RecurrenceFrequency.daily:
          committedMonthlyBillsMinor += (r.amountMinor * 30 ~/ r.intervalValue);
        case RecurrenceFrequency.weekly:
          committedMonthlyBillsMinor += (r.amountMinor * 4 ~/ r.intervalValue);
        case RecurrenceFrequency.biWeekly:
          committedMonthlyBillsMinor += (r.amountMinor * 2 ~/ r.intervalValue);
        case RecurrenceFrequency.monthly:
          committedMonthlyBillsMinor += (r.amountMinor ~/ r.intervalValue);
        case RecurrenceFrequency.biMonthly:
          committedMonthlyBillsMinor += (r.amountMinor ~/ 2);
        case RecurrenceFrequency.quarterly:
          committedMonthlyBillsMinor += (r.amountMinor ~/ 3);
        case RecurrenceFrequency.halfYearly:
          committedMonthlyBillsMinor += (r.amountMinor ~/ 6);
        case RecurrenceFrequency.yearly:
          committedMonthlyBillsMinor += (r.amountMinor ~/ 12);
        case RecurrenceFrequency.customDays:
          final days = r.intervalValue < 1 ? 1 : r.intervalValue;
          committedMonthlyBillsMinor += (r.amountMinor * 30 ~/ days);
      }
    }

    final activeSalaries = salarySchedules
        .where((s) => s.status == RecurringStatus.active)
        .toList();

    final buf = StringBuffer()
      ..writeln(
        'Date: ${DateFormat('yyyy-MM-dd (EEE)').format(now)} | Yesterday: ${DateFormat('yyyy-MM-dd').format(yesterdayStart)}',
      )
      ..writeln(
        'Net Balance: ${Money.format(totalBalanceMinor, trimTrailingZeroDecimals: true)} across ${activeAccounts.length} wallet(s)',
      );
    if (accountSummaries.isNotEmpty) {
      buf.writeln('Wallets: ${accountSummaries.take(6).join(', ')}');
    }
    buf.writeln(
      'This Month (${DateFormat('MMM yyyy').format(now)}): Income=${Money.format(monthIncomeMinor, trimTrailingZeroDecimals: true)}, Expense=${Money.format(monthExpenseMinor, trimTrailingZeroDecimals: true)}, PrevMonthExpense=${Money.format(prevMonthExpenseMinor, trimTrailingZeroDecimals: true)}',
    );
    buf.writeln(
      'Daily Spend: Today=${Money.format(todayExpenseMinor, trimTrailingZeroDecimals: true)}, Yesterday=${Money.format(yesterdayExpenseMinor, trimTrailingZeroDecimals: true)}',
    );
    if (activeSalaries.isNotEmpty) {
      final salText = activeSalaries
          .take(4)
          .map(
            (s) =>
                '${s.name}: ${Money.format(s.expectedAmountMinor, trimTrailingZeroDecimals: true)} (next ${DateFormat('dd MMM').format(s.nextDueDate)})',
          )
          .join('; ');
      buf.writeln('Salary Schedules: $salText');
    }
    if (appSettingsContext.trim().isNotEmpty) {
      buf.writeln('App Settings & State: ${appSettingsContext.trim()}');
    }
    if (categories.isNotEmpty) {
      final expCats = categories
          .where((c) => !c.isArchived && c.type == 'expense')
          .map((c) => c.name)
          .toList();
      final incCats = categories
          .where((c) => !c.isArchived && c.type == 'income')
          .map((c) => c.name)
          .toList();
      if (expCats.isNotEmpty) {
        buf.writeln('App Expense Categories: ${expCats.join(', ')}');
      }
      if (incCats.isNotEmpty) {
        buf.writeln('App Income Categories: ${incCats.join(', ')}');
      }
    }
    if (topCategories.isNotEmpty) {
      final catsText = topCategories
          .take(8)
          .map(
            (e) =>
                '${e.key}: ${Money.format(e.value, trimTrailingZeroDecimals: true)}',
          )
          .join(', ');
      buf.writeln('Top Categories (This Month): $catsText');
    }
    if (topPlaces.isNotEmpty) {
      final placesText = topPlaces
          .take(10)
          .map(
            (e) =>
                '${e.key}: ${Money.format(e.value.amount, trimTrailingZeroDecimals: true)} (${e.value.count}x)',
          )
          .join(', ');
      buf.writeln('Top Shops/Merchants (All Time): $placesText');
    }
    if (tags.isNotEmpty) {
      final tagNames = tags.map((t) => '#${t.name}').join(', ');
      buf.writeln('App Labels/Tags: $tagNames');
    }
    if (topTags.isNotEmpty) {
      final tagText = topTags
          .take(10)
          .map(
            (e) =>
                '#${e.key}: ${Money.format(e.value.amount, trimTrailingZeroDecimals: true)} (${e.value.count}x)',
          )
          .join(', ');
      buf.writeln('Label/Tag Spend (All Time): $tagText');
    }
    if (savedLocations.isNotEmpty) {
      final locList = savedLocations.map((l) => l.name).join(', ');
      buf.writeln('Saved Locations: $locList');
    }
    if (topLocations.isNotEmpty) {
      final locSpendText = topLocations
          .take(10)
          .map(
            (e) =>
                '${e.key}: ${Money.format(e.value.amount, trimTrailingZeroDecimals: true)} (${e.value.count}x)',
          )
          .join(', ');
      buf.writeln('Location-Based Spend (All Time): $locSpendText');
    }
    final recentTxs = transactions
        .where((tx) => !tx.isDeleted)
        .toList()
      ..sort((a, b) => b.transactionAt.compareTo(a.transactionAt));
    if (recentTxs.isNotEmpty) {
      buf.writeln('Recent Transactions (Latest ${recentTxs.take(15).length}):');
      for (final tx in recentTxs.take(15)) {
        final wName = accById[tx.accountId] ?? 'Wallet';
        final cName = catById[tx.categoryId] ?? tx.type.name;
        final place = (tx.locationText?.trim().isNotEmpty ?? false)
            ? tx.locationText!.trim()
            : '';
        final desc = (tx.description?.trim().isNotEmpty ?? false)
            ? tx.description!.trim()
            : '';
        final tagLabels = (txTagIds[tx.id] ?? const <String>[])
            .map((id) => tagById[id])
            .whereType<String>()
            .map((n) => '#$n')
            .join(' ');
        final detailParts = [
          if (place.isNotEmpty) 'loc:$place',
          if (desc.isNotEmpty) desc,
          if (tagLabels.isNotEmpty) tagLabels,
        ].join(' | ');
        buf.writeln(
          '  - ${DateFormat('dd MMM').format(tx.transactionAt)} | ${tx.type.name} | ${Money.format(tx.amountMinor, trimTrailingZeroDecimals: true)} | $wName | $cName${detailParts.isNotEmpty ? ' | $detailParts' : ''}',
        );
      }
    }
    if (budgetStatuses.isNotEmpty) {
      final bText = budgetStatuses.map((s) {
        final yest = BudgetCalculator.evaluate(
          s.budget,
          transactions,
          yesterdayStart,
        );
        final prevPart =
            'prev=${Money.format(s.previousSpentMinor, trimTrailingZeroDecimals: true)}';
        final yestPart = s.budget.budgetType == BudgetType.daily
            ? ', yesterday=${Money.format(yest.spentMinor, trimTrailingZeroDecimals: true)}/${Money.format(yest.effectiveAllowanceMinor, trimTrailingZeroDecimals: true)}'
            : '';
        return '${s.budget.name}(${s.budget.budgetType.name}): ${Money.format(s.spentMinor, trimTrailingZeroDecimals: true)}/${Money.format(s.effectiveAllowanceMinor, trimTrailingZeroDecimals: true)} (${s.usagePercent.toStringAsFixed(0)}%, $prevPart$yestPart)';
      }).join('; ');
      buf.writeln('All Active Budgets: $bText');
    } else {
      buf.writeln('All Active Budgets: None configured yet');
    }
    if (activeBills.isNotEmpty) {
      final billText = activeBills
          .take(8)
          .map(
            (b) =>
                '${b.name}: ${Money.format(b.amountMinor, trimTrailingZeroDecimals: true)} (${b.frequency.name}, due ${DateFormat('dd MMM').format(b.nextDueDate)})',
          )
          .join('; ');
      buf.writeln(
        'Recurring Bills/EMIs (~${Money.format(committedMonthlyBillsMinor, trimTrailingZeroDecimals: true)}/mo): $billText',
      );
    } else {
      buf.writeln('Recurring Bills/EMIs: None');
    }

    final fingerprint = [
      totalBalanceMinor,
      monthIncomeMinor,
      monthExpenseMinor,
      committedMonthlyBillsMinor,
      budgetStatuses.length,
      budgetStatuses.fold<int>(0, (s, b) => s + b.spentMinor),
    ].join('|');

    return FinancialSnapshotSummary(
      compactPromptContext: buf.toString().trim(),
      monthIncomeMinor: monthIncomeMinor,
      monthExpenseMinor: monthExpenseMinor,
      totalBalanceMinor: totalBalanceMinor,
      committedMonthlyBillsMinor: committedMonthlyBillsMinor,
      activeBudgetCount: budgetStatuses.length,
      fingerprint: fingerprint,
    );
  }

  /// Locally searches transactions, categories, labels, locations & recent days
  /// for targeted user questions without sending raw unbounded history to the LLM.
  static String buildQueryContext({
    required String question,
    required List<TransactionRecord> transactions,
    required List<CategoryEntity> categories,
    required List<Account> accounts,
    required List<BudgetPeriodStatus> budgetStatuses,
    List<TagEntity> tags = const [],
    List<SavedLocation> savedLocations = const [],
    Map<String, List<String>> txTagIds = const {},
    String appSettingsContext = '',
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? DateTime.now();
    final qLower = question.toLowerCase();
    final catById = {for (final c in categories) c.id: c.name};
    final accById = {for (final a in accounts) a.id: a.name};
    final tagById = {for (final t in tags) t.id: t.name};

    final stopWords = {
      'what', 'whats', 'is', 'the', 'my', 'total', 'money', 'amount', 'spend',
      'spent', 'spending', 'on', 'at', 'in', 'to', 'for', 'from', 'of', 'a',
      'an', 'how', 'much', 'did', 'i', 'have', 'was', 'were', 'shop', 'store',
      'place', 'merchant', 'last', 'day', 'yesterday', 'today', 'budget',
      'budgets', 'week', 'month', 'this', 'all', 'give', 'me', 'tell', 'show',
      'check', 'please', 'can', 'you', 'about', 'and', 'or', 'are', 'list',
      'transactions', 'transaction', 'recent', 'labels', 'label', 'tags', 'tag',
      'locations', 'location', 'category', 'categories', 'wallet', 'wallets',
    };

    final tokens = qLower
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2 && !stopWords.contains(w))
        .toList();

    final lines = <String>[];

    // 1. Keyword/shop/location/label/wallet/category lookup across ALL transactions
    if (tokens.isNotEmpty) {
      final matches = <TransactionRecord>[];
      for (final tx in transactions) {
        if (tx.isDeleted) continue;
        final txTagNames = (txTagIds[tx.id] ?? const <String>[])
            .map((id) => tagById[id] ?? '')
            .join(' ');
        final haystack = [
          tx.description ?? '',
          tx.locationText ?? '',
          tx.notes ?? '',
          catById[tx.categoryId] ?? '',
          accById[tx.accountId] ?? '',
          txTagNames,
        ].join(' ').toLowerCase();

        if (tokens.any(haystack.contains)) {
          matches.add(tx);
        }
      }

      if (matches.isNotEmpty) {
        matches.sort((a, b) => b.transactionAt.compareTo(a.transactionAt));
        var expenseTotal = 0;
        var incomeTotal = 0;
        for (final tx in matches) {
          if (tx.type == TransactionType.expense) {
            expenseTotal += tx.amountMinor;
          } else if (tx.type == TransactionType.income) {
            incomeTotal += tx.amountMinor;
          }
        }
        lines.add(
          'MATCHED TRANSACTIONS for [${tokens.join(', ')}]: count=${matches.length}, totalExpense=${Money.format(expenseTotal, trimTrailingZeroDecimals: true)}, totalIncome=${Money.format(incomeTotal, trimTrailingZeroDecimals: true)}',
        );
        for (final tx in matches.take(10)) {
          final label = (tx.locationText?.isNotEmpty ?? false)
              ? '${tx.locationText} (${tx.description ?? catById[tx.categoryId] ?? tx.type.name})'
              : (tx.description ?? catById[tx.categoryId] ?? tx.type.name);
          final txTagsText = (txTagIds[tx.id] ?? const <String>[])
              .map((id) => tagById[id])
              .whereType<String>()
              .map((n) => '#$n')
              .join(' ');
          lines.add(
            '  - ${DateFormat('dd MMM yyyy').format(tx.transactionAt)}: $label = ${Money.format(tx.amountMinor, trimTrailingZeroDecimals: true)} [${tx.type.name}, ${accById[tx.accountId] ?? 'Wallet'}]${txTagsText.isNotEmpty ? ' $txTagsText' : ''}',
          );
        }
      }
    }

    // 2. Last 7 days daily breakdown if user asks about yesterday / last day / recent days
    if (qLower.contains('yesterday') ||
        qLower.contains('last day') ||
        qLower.contains('previous day') ||
        qLower.contains('daily') ||
        qLower.contains('budget')) {
      final today = DateTime(now.year, now.month, now.day);
      final dayLines = <String>[];
      for (var i = 0; i < 7; i++) {
        final d = today.subtract(Duration(days: i));
        var spent = 0;
        for (final tx in transactions) {
          if (tx.isDeleted || tx.type != TransactionType.expense) continue;
          if (tx.transactionAt.year == d.year &&
              tx.transactionAt.month == d.month &&
              tx.transactionAt.day == d.day) {
            spent += tx.amountMinor;
          }
        }
        final label = i == 0
            ? 'Today'
            : (i == 1 ? 'Yesterday' : DateFormat('dd MMM').format(d));
        dayLines.add(
          '$label=${Money.format(spent, trimTrailingZeroDecimals: true)}',
        );
      }
      lines.add('LAST 7 DAYS EXPENSE: ${dayLines.join(', ')}');

      final yesterday = today.subtract(const Duration(days: 1));
      if (budgetStatuses.isNotEmpty) {
        final yestBudgets = budgetStatuses.map((s) {
          final st = BudgetCalculator.evaluate(s.budget, transactions, yesterday);
          return '${s.budget.name}: ${Money.format(st.spentMinor, trimTrailingZeroDecimals: true)}/${Money.format(st.effectiveAllowanceMinor, trimTrailingZeroDecimals: true)} (${st.usagePercent.toStringAsFixed(0)}%)';
        }).join('; ');
        lines.add(
          'BUDGETS ON YESTERDAY (${DateFormat('dd MMM yyyy').format(yesterday)}): $yestBudgets',
        );
      }
    }

    return lines.join('\n');
  }

  Future<({AiApiProvider provider, String apiKey, String endpoint})>
      _resolveRequestConfig(String model) async {
    final modelOpt = findModelOption(model);
    final provider = modelOpt?.apiProvider ?? await getActiveProvider();
    if (provider == AiApiProvider.groq) {
      return (
        provider: AiApiProvider.groq,
        apiKey: await getGroqApiKey(),
        endpoint: _groqEndpoint,
      );
    }
    return (
      provider: AiApiProvider.openRouter,
      apiKey: await getApiKey(),
      endpoint: _endpoint,
    );
  }

  Future<GeminiAdviceResult> askAdvisor({
    required FinancialSnapshotSummary snapshot,
    required String userQuestion,
    required String promptLabel,
    String queryContext = '',
    List<AiChatMessage> recentHistory = const [],
  }) async {
    final model = await getModel();
    final config = await _resolveRequestConfig(model);
    if (config.apiKey.isEmpty) {
      throw GeminiAdvisorException(
        config.provider == AiApiProvider.groq
            ? 'No Groq API key configured. Tap AI Settings to add your gsk_... key.'
            : 'No OpenRouter API key configured. Tap AI Settings to add one.',
      );
    }
    final style = await getResponseStyle();
    final maxTokens = style == AiResponseStyle.detailed ? 1000 : 600;

    // Include at most the last 4 messages (2 turns) to keep token usage low.
    final trimmedHistory = recentHistory.length > 4
        ? recentHistory.sublist(recentHistory.length - 4)
        : recentHistory;

    final extraContext =
        queryContext.trim().isNotEmpty ? '\n\nTARGETED QUERY DATA:\n$queryContext' : '';

    final styleHint = style == AiResponseStyle.detailed
        ? 'Provide clear breakdown and helpful reasoning while staying structured.'
        : 'Keep answers concise, crisp, and actionable.';

    final messages = <Map<String, String>>[
      {
        'role': 'system',
        'content':
            'You are Vaulta AI, a helpful personal finance, math, and Vaulta wallet assistant.\n'
                'SCOPE RULE: Answer any personal finance, expense, income, budget, wallet, bill/EMI, savings goal, IOU, math/arithmetic/calculation (e.g., 2+4, percentages, splits, EMI math), and Vaulta app settings/navigation question naturally. '
                'Only decline clearly unrelated non-finance/non-math topics (such as politics, fiction, or unrelated coding).\n'
                'NO AUTO-ENTRY RULE: Never claim you automatically created or edited any transaction, category, wallet, or budget. Instead, give clear instructions and include the matching [[action:...]] tag(s) at the very end of your reply so the user gets tappable buttons.\n'
                'DATA & GREETING RULE: If the user only says hi/hello, greet briefly and ask what finance or math task they need. '
                'For financial questions, use ONLY exact numbers from LIVE USER SNAPSHOT and TARGETED QUERY DATA. '
                '$styleHint Format cleanly with **bold headings** and `- ` bullets.\n\n'
                'COMPLETE APP ROUTES & SETTINGS MAP:\n'
                '- Add Expense: "Tap + on the bottom bar > Expense" -> [[action:add_expense]]\n'
                '- Add Income: "Tap + on the bottom bar > Income" -> [[action:add_income]]\n'
                '- Transfer Between Wallets: "Tap + on the bottom bar > Transfer" -> [[action:add_transfer]]\n'
                '- Scan Receipt (OCR): "In Vaulta AI, tap the Scan Receipt button in the input bar" -> [[action:scan_receipt]]\n'
                '- Live FX Rates & Two-Way Currency Converter: "Home Dashboard > Live FX & Currency" -> [[action:live_fx]]\n'
                '- Change Display Currency (auto-converts dashboard/charts/transactions): "Settings & Privacy > Currency" -> [[action:settings]]\n'
                '- Net Worth Hub (FDs, Mutual Funds, Gold, Stocks, Loans/EMIs): "Wallets > Net Worth" -> [[action:net_worth]]\n'
                '- Reports, Smart Pace Nudges & Analytics: "Home Dashboard > Reports" -> [[action:insights]]\n'
                '- Monthly Recap (shareable summary card): "Reports & Insights > Monthly Recap" -> [[action:monthly_recap]]\n'
                '- Split Expense Management (Pending, By Person, Settled IOUs): "Activity or Dashboard > Split Management" -> [[action:splits]]\n'
                '- Add/Edit Categories, Labels/Tags & Saved Locations: "Settings & Privacy > Categories, Labels & Locations" -> [[action:manage_categories]]\n'
                '- Wallets & Accounts (add/edit/archive): "Bottom nav > Wallets" -> [[action:wallets]]\n'
                '- Budgets (Total or Category-specific, Daily/Weekly/Monthly/Yearly, Sliding Period Filter): "Bottom nav > Budget" -> [[action:budgets]]\n'
                '- Salary Schedules & Recurring Bills/EMIs: "Activity > Salary & Recurring" -> [[action:recurring]]\n'
                '- Savings Goals & Split/IOUs: "Dashboard > Goals & Splits" -> [[action:goals]]\n'
                '- Change AI Model / OpenRouter & Groq API Keys / Response Style: "Vaulta AI > Top Model Pill > Vaulta AI Settings" -> [[action:ai_settings]]\n'
                '- Settings & Privacy (Theme, PIN/Biometrics, Hide Balances, Week Start, Currency, Notifications): "Top-right Settings icon" -> [[action:settings]]\n'
                '- Backup, Restore & Export (Cloud Sync, Receipt Storage, ZIP, JSON, CSV, PDF): "Settings & Privacy > Backup, Restore & Export" -> [[action:backup]]\n'
                '- Home Screen Quick-Add Widgets & Long-Press App Shortcuts: "Long-press Vaulta app icon or add Android widget"\n'
                '- Your Profile (Avatar, Name, Role): "Settings & Privacy > Profile Card" -> [[action:profile]]\n'
                '- Sign Out / Erase Local Data / Delete Cloud Account: "Settings & Privacy > Account & Data Management" -> [[action:account_data]]\n\n'
                'LIVE USER SNAPSHOT:\n${snapshot.compactPromptContext}$extraContext',
      },
      for (final msg in trimmedHistory)
        {
          'role': msg.isUser ? 'user' : 'assistant',
          'content': msg.text,
        },
      {
        'role': 'user',
        'content': userQuestion,
      },
    ];

    final body = {
      'model': model,
      'messages': messages,
      'temperature': 0.4,
      'max_tokens': maxTokens,
    };

    final client = HttpClient();
    try {
      client.connectionTimeout = const Duration(seconds: 15);
      final req = await client.postUrl(Uri.parse(config.endpoint));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer ${config.apiKey}');
      if (config.provider == AiApiProvider.openRouter) {
        req.headers.set('HTTP-Referer', 'https://vaulta.app');
        req.headers.set('X-Title', 'Vaulta Wallet AI');
      }
      req.add(utf8.encode(jsonEncode(body)));

      final res = await req.close().timeout(const Duration(seconds: 30));
      final rawBody = await res.transform(utf8.decoder).join();
      final parsed = parseResponsePayload(rawBody, statusCode: res.statusCode);
      return GeminiAdviceResult(
        text: parsed.$1,
        promptLabel: promptLabel,
        generatedAt: DateTime.now(),
        totalTokens: parsed.$2,
        fromCache: false,
      );
    } on GeminiAdvisorException {
      rethrow;
    } on SocketException {
      throw const GeminiAdvisorException(
        'No internet connection. Vaulta AI requires network access.',
      );
    } catch (e) {
      throw GeminiAdvisorException('AI request failed: $e');
    } finally {
      client.close(force: false);
    }
  }

  /// Parses OpenRouter `/chat/completions` JSON response and returns `(text, totalTokens)`.
  static (String, int?) parseResponsePayload(
    String rawBody, {
    int statusCode = 200,
  }) {
    Map<String, dynamic> decoded;
    try {
      decoded = jsonDecode(rawBody) as Map<String, dynamic>;
    } catch (_) {
      throw GeminiAdvisorException(
        'Unexpected response from OpenRouter (HTTP $statusCode).',
        statusCode: statusCode,
      );
    }

    if (statusCode < 200 || statusCode >= 300 || decoded.containsKey('error')) {
      final errObj = decoded['error'] as Map<String, dynamic>?;
      final msg = errObj?['message'] as String? ??
          'OpenRouter API error (HTTP $statusCode).';
      throw GeminiAdvisorException(msg, statusCode: statusCode);
    }

    final choices = decoded['choices'] as List<dynamic>?;
    if (choices == null || choices.isEmpty) {
      throw const GeminiAdvisorException(
        'AI returned no suggestions. Please try again.',
      );
    }

    final first = choices.first as Map<String, dynamic>;
    final message = first['message'] as Map<String, dynamic>?;
    final text = (message?['content'] as String? ?? '').trim();

    if (text.isEmpty) {
      throw const GeminiAdvisorException(
        'AI returned an empty response. Please try a different question.',
      );
    }

    final usage = decoded['usage'] as Map<String, dynamic>?;
    final totalTokens = (usage?['total_tokens'] as num?)?.toInt();
    return (text, totalTokens);
  }

  /// Extracts merchant/shop name, food/item names, best-matching category,
  /// total amount, date, and time from a receipt image using multimodal Gemini
  /// via OpenRouter. Returns `null` if AI is unconfigured or extraction fails.
  Future<ReceiptExtractionResult?> extractReceiptDetails(
    File imageFile, {
    List<String> categoryNames = const [],
  }) async {
    final selectedModel = await getModel();
    if (!modelSupportsVision(selectedModel)) return null;
    final config = await _resolveRequestConfig(selectedModel);
    if (config.apiKey.isEmpty) return null;
    if (!await imageFile.exists()) return null;

    final bytes = await imageFile.readAsBytes();
    final lower = imageFile.path.toLowerCase();
    final mime = lower.endsWith('.png')
        ? 'image/png'
        : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
    final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
    final categoryHint = categoryNames.isEmpty
        ? ''
        : ' Available categories: ${categoryNames.join(', ')}. '
            'Pick the single best matching category name from that list.';

    final body = {
      'model': selectedModel,
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'text',
              'text':
                  'Extract from this receipt: merchant/shop name, food or item '
                      'names bought (concise comma-separated string), best '
                      'category, total amount (number only), date (YYYY-MM-DD), '
                      'and time (24h HH:mm if printed).$categoryHint '
                      'Reply ONLY with JSON like '
                      '{"merchant":"Swiggy","items":"Masala Dosa, Filter Coffee",'
                      '"category":"Food & Dining","amount":245.50,'
                      '"date":"2026-12-05","time":"14:35"}. '
                      'Use null for any field not clearly visible.',
            },
            {
              'type': 'image_url',
              'image_url': {'url': dataUrl},
            },
          ],
        },
      ],
      'temperature': 0.1,
      'max_tokens': 260,
    };

    final client = HttpClient();
    try {
      client.connectionTimeout = const Duration(seconds: 15);
      final req = await client.postUrl(Uri.parse(config.endpoint));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer ${config.apiKey}');
      if (config.provider == AiApiProvider.openRouter) {
        req.headers.set('HTTP-Referer', 'https://vaulta.app');
        req.headers.set('X-Title', 'Vaulta Wallet AI');
      }
      req.add(utf8.encode(jsonEncode(body)));

      final res = await req.close().timeout(const Duration(seconds: 25));
      final rawBody = await res.transform(utf8.decoder).join();
      final (text, _) =
          parseResponsePayload(rawBody, statusCode: res.statusCode);
      return parseReceiptExtraction(text);
    } catch (_) {
      return null;
    } finally {
      client.close(force: false);
    }
  }

  /// Parses JSON text returned by receipt OCR into [ReceiptExtractionResult].
  static ReceiptExtractionResult? parseReceiptExtraction(String text) {
    var cleaned = text.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start == -1 || end <= start) return null;
    try {
      final map = jsonDecode(cleaned.substring(start, end + 1));
      if (map is! Map<String, dynamic>) return null;

      String? cleanStr(dynamic v) {
        if (v == null) return null;
        final s = v.toString().trim();
        if (s.isEmpty || s.toLowerCase() == 'null') return null;
        return s;
      }

      final merchant = cleanStr(map['merchant']);
      final category = cleanStr(map['category']);

      String? items;
      final rawItems = map['items'];
      if (rawItems is List) {
        final joined = rawItems
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .join(', ');
        if (joined.isNotEmpty) items = joined;
      } else {
        items = cleanStr(rawItems);
      }

      final rawAmount = map['amount'];
      double? amount;
      if (rawAmount is num) {
        amount = rawAmount.toDouble();
      } else if (rawAmount is String) {
        amount = double.tryParse(rawAmount.replaceAll(RegExp(r'[^0-9.]'), ''));
      }

      final rawDate = cleanStr(map['date']);
      final date = rawDate != null ? DateTime.tryParse(rawDate) : null;

      int? timeHour;
      int? timeMinute;
      final rawTime = cleanStr(map['time']);
      if (rawTime != null) {
        final m = RegExp(
          r'^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$',
          caseSensitive: false,
        ).firstMatch(rawTime);
        if (m != null) {
          var h = int.tryParse(m.group(1)!);
          final min = int.tryParse(m.group(2)!);
          final ampm = m.group(3)?.toUpperCase();
          if (h != null && min != null && min >= 0 && min <= 59) {
            if (ampm == 'PM' && h < 12) h += 12;
            if (ampm == 'AM' && h == 12) h = 0;
            if (h >= 0 && h <= 23) {
              timeHour = h;
              timeMinute = min;
            }
          }
        }
      }

      if (merchant == null &&
          items == null &&
          category == null &&
          amount == null &&
          date == null &&
          timeHour == null) {
        return null;
      }
      return ReceiptExtractionResult(
        merchant: merchant,
        items: items,
        category: category,
        amount: amount,
        date: date,
        timeHour: timeHour,
        timeMinute: timeMinute,
      );
    } catch (_) {
      return null;
    }
  }
}

class ReceiptExtractionResult {
  const ReceiptExtractionResult({
    this.merchant,
    this.items,
    this.category,
    this.amount,
    this.date,
    this.timeHour,
    this.timeMinute,
  });

  final String? merchant;
  final String? items;
  final String? category;
  final double? amount;
  final DateTime? date;
  final int? timeHour;
  final int? timeMinute;
}
