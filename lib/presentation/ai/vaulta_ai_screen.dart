import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants/category_icons.dart';
import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../data/services/gemini_advisor_service.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/recurring_rule.dart';
import '../../domain/entities/saved_location.dart';
import '../../domain/entities/tag.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/budget_calculator.dart';
import '../budgets/budgets_screen.dart';
import '../insights/insights_screen.dart';
import '../insights/monthly_recap_screen.dart';
import '../profile/user_profile_screen.dart';
import '../recurring/recurring_screen.dart';
import '../settings/manage_categories_tags_screen.dart';
import '../settings/settings_screen.dart';
import '../splits/split_management_screen.dart';
import '../transactions/add_transaction_screen.dart';
import '../wallets/net_worth_screen.dart';
import '../wallets/wallets_screen.dart';
import '../widgets/currency_fx_sheet.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_markdown_text.dart';
import '../widgets/vaulta_toast.dart';

class VaultaAiScreen extends ConsumerStatefulWidget {
  const VaultaAiScreen({
    super.key,
    this.initialPrompt,
    this.launchOrigin,
  });

  final String? initialPrompt;
  final Offset? launchOrigin;

  @override
  ConsumerState<VaultaAiScreen> createState() => _VaultaAiScreenState();
}

class _VaultaAiScreenState extends ConsumerState<VaultaAiScreen>
    with TickerProviderStateMixin {
  final _questionController = TextEditingController();
  final _scrollController = ScrollController();
  final _inputFocusNode = FocusNode();

  late final AnimationController _pulseCtrl;
  late final AnimationController _glowCtrl;
  late final AnimationController _launchCtrl;
  late final AnimationController _orbitCtrl;

  List<AiChatMessage> _messages = const [];
  String? _newestAnimatedMessageId;
  String? _revealedMetadataMessageId;
  String _activeModel = GeminiAdvisorService.defaultModel;
  bool _loading = false;
  bool _scanningReceipt = false;
  File? _scanningFile;
  bool _showScrollDown = false;
  bool _inputFocused = false;
  bool _sentInitialPrompt = false;
  bool _historyLoaded = false;
  bool _isExistingChatLaunch = false;
  String? _errorMessage;

  static const _starterPrompts = [
    (
      title: 'Analyze All Budgets',
      subtitle: 'Check every budget, limits & yesterday spend',
      icon: Icons.pie_chart_rounded,
      prompt:
          'Analyze all my active budgets including daily/yesterday and monthly limits, flag any risks, and tell me what to adjust.',
    ),
    (
      title: 'Plan My Salary',
      subtitle: 'Split income across needs, bills & savings',
      icon: Icons.payments_rounded,
      prompt:
          'Create a practical salary allocation plan (needs, recurring bills/EMIs, budgets, and savings) using my current income and commitments.',
    ),
    (
      title: "Yesterday's Budget",
      subtitle: 'See last day spend vs daily budget limit',
      icon: Icons.today_rounded,
      prompt:
          'What was my yesterday / last day spending and budget status across my budgets?',
    ),
    (
      title: 'Bills & EMI Check',
      subtitle: 'Verify wallet coverage for due dates',
      icon: Icons.event_repeat_rounded,
      prompt:
          'Check if my current wallet balance and monthly income cover my upcoming recurring bills and EMIs, and highlight any tight dates.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    _launchCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _orbitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();
    _inputFocusNode.addListener(_onFocusChange);
    _scrollController.addListener(_onScroll);
    _initStateAsync();
  }

  @override
  void dispose() {
    _inputFocusNode.removeListener(_onFocusChange);
    _scrollController.removeListener(_onScroll);
    _pulseCtrl.dispose();
    _glowCtrl.dispose();
    _launchCtrl.dispose();
    _orbitCtrl.dispose();
    _inputFocusNode.dispose();
    _questionController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    final focused = _inputFocusNode.hasFocus;
    if (focused == _inputFocused) return;
    setState(() => _inputFocused = focused);
    if (focused) {
      _glowCtrl.repeat();
    } else {
      _glowCtrl.stop();
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final distFromBottom =
        _scrollController.position.maxScrollExtent - _scrollController.offset;
    final shouldShow = distFromBottom > 140;
    if (shouldShow != _showScrollDown) {
      setState(() => _showScrollDown = shouldShow);
    }
  }

  Future<void> _initStateAsync() async {
    final service = ref.read(geminiAdvisorServiceProvider);
    final history = await service.loadChatHistory();
    final model = await service.getModel();
    if (!mounted) return;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final isExisting = history.isNotEmpty;
    setState(() {
      _messages = history;
      _activeModel = model;
      _historyLoaded = true;
      _isExistingChatLaunch = isExisting;
    });
    if (disableAnim || widget.initialPrompt != null) {
      _launchCtrl.value = 1.0;
    } else if (isExisting) {
      _launchCtrl.duration = const Duration(milliseconds: 320);
      _launchCtrl.forward(from: 0);
    } else {
      _launchCtrl.duration = const Duration(milliseconds: 1400);
      _launchCtrl.forward(from: 0);
    }
    _scrollToBottom(immediate: isExisting);

    final initial = widget.initialPrompt?.trim();
    if (initial != null && initial.isNotEmpty && !_sentInitialPrompt) {
      _sentInitialPrompt = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final accounts =
            ref.read(accountsStreamProvider).value ?? const <Account>[];
        final transactions = ref.read(transactionsStreamProvider).value ??
            const <TransactionRecord>[];
        final budgetStatuses = ref.read(budgetStatusesProvider);
        final categories = ref.read(categoriesStreamProvider).value ??
            const <CategoryEntity>[];
        final recurringRules = ref.read(recurringRulesStreamProvider).value ??
            const <RecurringRuleEntity>[];
        final salarySchedules = ref.read(salarySchedulesStreamProvider).value ??
            const <SalaryScheduleEntity>[];
        final tags = ref.read(tagsStreamProvider).value ?? const <TagEntity>[];
        final savedLocations = ref.read(savedLocationsStreamProvider).value ??
            const <SavedLocation>[];
        final txTagIds = ref.read(transactionTagIdsStreamProvider).value ??
            const <String, List<String>>{};

        final snapshot = GeminiAdvisorService.buildSnapshot(
          accounts: accounts,
          transactions: transactions,
          budgetStatuses: budgetStatuses,
          categories: categories,
          recurringRules: recurringRules,
          salarySchedules: salarySchedules,
          tags: tags,
          savedLocations: savedLocations,
          txTagIds: txTagIds,
        );
        _sendMessage(
          snapshot: snapshot,
          prompt: initial,
          transactions: transactions,
          categories: categories,
          accounts: accounts,
          budgetStatuses: budgetStatuses,
        );
      });
    }
  }

  void _scrollToBottom({bool immediate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (immediate) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage({
    required FinancialSnapshotSummary snapshot,
    required String prompt,
    required List<TransactionRecord> transactions,
    required List<CategoryEntity> categories,
    required List<Account> accounts,
    required List<BudgetPeriodStatus> budgetStatuses,
    String? displayLabel,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty || _loading) return;
    FocusScope.of(context).unfocus();

    final service = ref.read(geminiAdvisorServiceProvider);
    final userMsg = AiChatMessage(
      id: 'u-${DateTime.now().microsecondsSinceEpoch}',
      isUser: true,
      text: displayLabel ?? trimmed,
      timestamp: DateTime.now(),
    );

    final priorHistory = _messages;
    setState(() {
      _messages = [...priorHistory, userMsg];
      _loading = true;
      _errorMessage = null;
    });
    _scrollToBottom();

    final queryCtx = GeminiAdvisorService.buildQueryContext(
      question: trimmed,
      transactions: transactions,
      categories: categories,
      accounts: accounts,
      budgetStatuses: budgetStatuses,
      tags: ref.read(tagsStreamProvider).value ?? const <TagEntity>[],
      savedLocations:
          ref.read(savedLocationsStreamProvider).value ?? const <SavedLocation>[],
      txTagIds: ref.read(transactionTagIdsStreamProvider).value ??
          const <String, List<String>>{},
    );

    try {
      final res = await service.askAdvisor(
        snapshot: snapshot,
        userQuestion: trimmed,
        promptLabel: displayLabel ?? trimmed,
        queryContext: queryCtx,
        recentHistory: priorHistory,
      );
      if (!mounted) return;
      final aiId = 'a-${DateTime.now().microsecondsSinceEpoch}';
      final aiMsg = AiChatMessage(
        id: aiId,
        isUser: false,
        text: res.text,
        timestamp: res.generatedAt,
        totalTokens: res.totalTokens,
        modelUsed: _activeModel,
      );
      final updated = [..._messages, aiMsg];
      setState(() {
        _messages = updated;
        _newestAnimatedMessageId = aiId;
        _loading = false;
      });
      await service.saveChatHistory(updated);
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      final errText = e.toString();
      final isMissingApi = errText.toLowerCase().contains('api key');
      setState(() {
        if (isMissingApi) {
          _messages = priorHistory;
        }
        _loading = false;
        _errorMessage = errText;
      });
    }
  }

  Future<void> _regenerateLast({
    required FinancialSnapshotSummary snapshot,
    required List<TransactionRecord> transactions,
    required List<CategoryEntity> categories,
    required List<Account> accounts,
    required List<BudgetPeriodStatus> budgetStatuses,
  }) async {
    if (_loading || _messages.isEmpty) return;
    final lastUserIdx = _messages.lastIndexWhere((m) => m.isUser);
    if (lastUserIdx < 0) return;
    final lastUserText = _messages[lastUserIdx].text;
    final trimmedHistory = _messages.sublist(0, lastUserIdx);
    setState(() => _messages = trimmedHistory);
    await _sendMessage(
      snapshot: snapshot,
      prompt: lastUserText,
      transactions: transactions,
      categories: categories,
      accounts: accounts,
      budgetStatuses: budgetStatuses,
    );
  }

  Future<void> _clearChat() async {
    await ref.read(geminiAdvisorServiceProvider).clearChatHistory();
    if (!mounted) return;
    setState(() {
      _messages = const [];
      _newestAnimatedMessageId = null;
      _revealedMetadataMessageId = null;
      _errorMessage = null;
    });
  }

  void _openMoreMenu(
    FinancialSnapshotSummary snapshot,
    bool hideBalances,
  ) {
    final colors = context.vaultaColors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: Theme.of(ctx).scaffoldBackgroundColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.glassBorder),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: colors.glassBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.tune_rounded),
                title: const Text('Models & AI Settings'),
                subtitle: Text(
                  GeminiAdvisorService.findModelOption(_activeModel)?.label ??
                      _activeModel,
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openSettingsSheet();
                },
              ),
              ListTile(
                leading: const Icon(Icons.analytics_outlined),
                title: const Text('Live Financial Snapshot'),
                subtitle: const Text('Inspect data sent to AI (0 credits)'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openSnapshotSheet(snapshot, hideBalances);
                },
              ),
              if (_messages.isNotEmpty)
                ListTile(
                  leading: Icon(Icons.delete_outline_rounded, color: colors.danger),
                  title: Text(
                    'Clear Chat History',
                    style: TextStyle(color: colors.danger),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _clearChat();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSnapshotSheet(
    FinancialSnapshotSummary snapshot,
    bool hideBalances,
  ) {
    final colors = context.vaultaColors;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Theme.of(ctx).scaffoldBackgroundColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.glassBorder),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Live Financial Context',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Aggregated locally (0 credits). Specific shop/day queries also search all transactions locally.',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _SnapshotStat(
                        label: 'Net Balance',
                        value: hideBalances
                            ? Money.masked()
                            : Money.format(
                                snapshot.totalBalanceMinor,
                                trimTrailingZeroDecimals: true,
                              ),
                        color: colors.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: _SnapshotStat(
                        label: 'Month Income',
                        value: hideBalances
                            ? Money.masked()
                            : Money.format(
                                snapshot.monthIncomeMinor,
                                trimTrailingZeroDecimals: true,
                              ),
                        color: colors.income,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _SnapshotStat(
                        label: 'Month Spend',
                        value: hideBalances
                            ? Money.masked()
                            : Money.format(
                                snapshot.monthExpenseMinor,
                                trimTrailingZeroDecimals: true,
                              ),
                        color: colors.expense,
                      ),
                    ),
                    Expanded(
                      child: _SnapshotStat(
                        label: 'Bills/mo • Budgets',
                        value: hideBalances
                            ? Money.masked()
                            : '${Money.format(snapshot.committedMonthlyBillsMinor, trimTrailingZeroDecimals: true)} • ${snapshot.activeBudgetCount}',
                        color: colors.primaryAccent,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 22),
                Text(
                  snapshot.compactPromptContext,
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                        height: 1.4,
                        color: colors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _ensureCameraPermission() async {
    try {
      var status = await Permission.camera.status;
      if (status.isGranted) return true;
      status = await Permission.camera.request();
      if (status.isGranted) return true;
      if (mounted) {
        VaultaToast.warning(
          context,
          'Camera permission is required to scan receipts.',
        );
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _openScanReceiptSheet(
    List<Account> accounts,
    List<CategoryEntity> categories,
  ) async {
    if (_scanningReceipt) return;
    if (!accounts.any((a) => !a.isArchived)) {
      VaultaToast.warning(context, 'Please add a wallet first.');
      return;
    }
    var runOcr = true;
    if (!GeminiAdvisorService.modelSupportsVision(_activeModel)) {
      final hasGroqKey =
          await ref.read(geminiAdvisorServiceProvider).hasGroqApiKey();
      if (!mounted) return;
      final decision = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: Colors.transparent,
        useSafeArea: true,
        builder: (ctx) {
          final colors = ctx.vaultaColors;
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final surfaceBg =
              isDark ? const Color(0xFF0F172A) : const Color(0xFFF9F8F6);
          final borderCol = isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFE5E7EB);
          final primaryBtn =
              isDark ? colors.primaryAccent : const Color(0xFF111827);
          final activeLabel =
              GeminiAdvisorService.findModelOption(_activeModel)?.label ??
                  _activeModel;

          return Container(
            decoration: BoxDecoration(
              color: surfaceBg,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: borderCol)),
            ),
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.textSecondary.withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: colors.warning.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.document_scanner_outlined,
                        color: colors.warning,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Vision Model Required for OCR',
                            style: Theme.of(ctx)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$activeLabel is chat-only',
                            style: Theme.of(ctx)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderCol),
                  ),
                  child: Text(
                    hasGroqKey
                        ? 'Switch to Qwen 3.8 27B (Groq Free) or Gemini / GPT-4o Mini to auto-fill shop, items, category, date, time & amount.'
                        : 'Free OpenRouter endpoints do not support receipt OCR. Switch to Gemini Flash Lite, GPT-4o Mini, or add a free Groq key for Qwen 3.8 27B in AI Settings.',
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                          height: 1.45,
                        ),
                  ),
                ),
                const SizedBox(height: 16),
                if (hasGroqKey) ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: primaryBtn,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                    ),
                    onPressed: () => Navigator.pop(ctx, 'groq_qwen'),
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: const Text(
                      'Switch to Qwen 3.8 27B (Groq Free)',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ] else ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: primaryBtn,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                    ),
                    onPressed: () => Navigator.pop(ctx, 'gemini'),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text(
                      'Switch to Gemini 2.5 Flash Lite',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (hasGroqKey) ...[
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      side: BorderSide(color: borderCol),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                    ),
                    onPressed: () => Navigator.pop(ctx, 'gemini'),
                    child: Text(
                      'Switch to Gemini 2.5 Flash Lite',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    side: BorderSide(color: borderCol),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx, 'gpt4o_mini'),
                  child: Text(
                    'Switch to GPT-4o Mini',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'no_ocr'),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.textSecondary,
                  ),
                  child: const Text('Attach Receipt Without OCR'),
                ),
              ],
            ),
          );
        },
      );
      if (!mounted || decision == null) return;
      final svc = ref.read(geminiAdvisorServiceProvider);
      if (decision == 'groq_qwen') {
        await svc.setActiveProvider(AiApiProvider.groq);
        await svc.setModel(GeminiAdvisorService.defaultGroqModel);
        if (mounted) {
          setState(() => _activeModel = GeminiAdvisorService.defaultGroqModel);
        }
      } else if (decision == 'gpt4o_mini') {
        await svc.setActiveProvider(AiApiProvider.openRouter);
        await svc.setModel('openai/gpt-4o-mini');
        if (mounted) setState(() => _activeModel = 'openai/gpt-4o-mini');
      } else if (decision == 'gemini') {
        await svc.setActiveProvider(AiApiProvider.openRouter);
        await svc.setModel(GeminiAdvisorService.defaultModel);
        if (mounted) {
          setState(() => _activeModel = GeminiAdvisorService.defaultModel);
        }
      } else {
        runOcr = false;
      }
    }
    if (!mounted) return;
    const choice = 'scan';

    File? pickedFile;
    if (choice == 'scan') {
      if (!await _ensureCameraPermission()) return;
      final scanner = DocumentScanner(
        options: DocumentScannerOptions(
          documentFormats: const {DocumentFormat.jpeg},
          mode: ScannerMode.full,
          isGalleryImport: true,
          pageLimit: 1,
        ),
      );
      try {
        final result = await scanner.scanDocument();
        final images = result.images;
        if (images != null && images.isNotEmpty) {
          pickedFile = File(images.first);
        }
      } catch (_) {
        if (mounted) {
          final picker = ImagePicker();
          final x = await picker.pickImage(
            source: ImageSource.camera,
            imageQuality: 85,
            maxWidth: 1600,
          );
          if (x != null) pickedFile = File(x.path);
        }
      } finally {
        await scanner.close();
      }
    } else {
      final source =
          choice == 'camera' ? ImageSource.camera : ImageSource.gallery;
      if (source == ImageSource.camera && !await _ensureCameraPermission()) {
        return;
      }
      final picker = ImagePicker();
      final x = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (x != null) pickedFile = File(x.path);
    }

    if (pickedFile == null || !mounted) return;
    await _processScannedReceipt(pickedFile, categories, runOcr: runOcr);
  }

  Future<void> _processScannedReceipt(
    File file,
    List<CategoryEntity> categories, {
    bool runOcr = true,
  }) async {
    ReceiptExtractionResult? extracted;
    if (runOcr) {
      setState(() {
        _scanningReceipt = true;
        _scanningFile = file;
      });
      try {
        final expenseCats = categories
            .where((c) => c.type == 'expense')
            .map((c) => c.name)
            .toList();
        extracted = await ref
            .read(geminiAdvisorServiceProvider)
            .extractReceiptDetails(file, categoryNames: expenseCats);
      } finally {
        if (mounted) {
          setState(() {
            _scanningReceipt = false;
            _scanningFile = null;
          });
        }
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      VaultaPageRoute(
        builder: (_) => AddTransactionScreen(
          initialType: TransactionType.expense,
          initialReceiptFile: file,
          initialExtraction: extracted,
        ),
      ),
    );
  }

  Widget _buildModelOptionTile(
    BuildContext ctx, {
    required AiModelOption model,
    required bool selected,
    required bool isDark,
    required VaultaColors colors,
    required VoidCallback onTap,
    bool isRecommended = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? colors.primaryAccent.withValues(alpha: 0.10)
                : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC))
                    .withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? colors.primaryAccent.withValues(alpha: 0.65)
                  : colors.glassBorder.withValues(alpha: 0.35),
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primaryAccent.withValues(alpha: 0.12),
                ),
                child: Center(
                  child: Text(
                    model.provider.substring(0, 1),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: colors.primaryAccent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            model.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(ctx)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (isRecommended) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.income.withValues(alpha: 0.14),
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                            child: Text(
                              'Best',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: colors.income,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      '${model.provider} • ${model.badge}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(ctx)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (model.supportsVision
                          ? colors.primaryAccent
                          : colors.textSecondary)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                ),
                child: Text(
                  model.supportsVision ? 'OCR ✦' : 'Chat',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: model.supportsVision
                        ? colors.primaryAccent
                        : colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSettingsSheet() async {
    final service = ref.read(geminiAdvisorServiceProvider);
    final hasCustomOpenRouter = await service.hasCustomApiKey();
    final currentOpenRouterKey = await service.getApiKey();
    final hasCustomGroq = await service.hasGroqApiKey();
    final currentGroqKey = await service.getGroqApiKey();
    var selectedModel = await service.getModel();
    var selectedProvider =
        GeminiAdvisorService.findModelOption(selectedModel)?.apiProvider ??
            await service.getActiveProvider();
    var selectedStyle = await service.getResponseStyle();
    if (!mounted) return;

    final sessionTokens = _messages.fold<int>(
      0,
      (sum, m) => sum + (m.totalTokens ?? 0),
    );

    final openRouterKeyController = TextEditingController(
      text: hasCustomOpenRouter ? currentOpenRouterKey : '',
    );
    final groqKeyController = TextEditingController(
      text: hasCustomGroq ? currentGroqKey : '',
    );
    final customModelController = TextEditingController(
      text: GeminiAdvisorService.findModelOption(selectedModel) == null
          ? selectedModel
          : '',
    );

    var obscureKey = true;
    var showFreeModelsTab =
        GeminiAdvisorService.findModelOption(selectedModel)?.isFree ?? false;
    final hasOpenRouterKey = currentOpenRouterKey.trim().isNotEmpty;
    final hasGroqKey = currentGroqKey.trim().isNotEmpty;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.vaultaColors;

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocalState) {
          final isGroq = selectedProvider == AiApiProvider.groq;
          final activeKeyConnected = isGroq ? hasGroqKey : hasOpenRouterKey;
          final activeKeyCustom = isGroq ? hasCustomGroq : hasCustomOpenRouter;
          final activeKeyController =
              isGroq ? groqKeyController : openRouterKeyController;

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.90,
                  ),
                  decoration: BoxDecoration(
                    color: (isDark ? const Color(0xFF0F172A) : Colors.white)
                        .withValues(alpha: 0.92),
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(28)),
                    border: Border(
                      top: BorderSide(
                        color: colors.glassBorder.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              width: 38,
                              height: 4,
                              decoration: BoxDecoration(
                                color:
                                    colors.glassBorder.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    colors: [
                                      Color(0xFF1E293B),
                                      Color(0xFF2563EB),
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.auto_awesome_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Vaulta AI Settings',
                                      style: Theme.of(ctx)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.w800),
                                    ),
                                    Text(
                                      sessionTokens > 0
                                          ? 'Session usage: ~$sessionTokens tokens'
                                          : 'OpenRouter & Groq models',
                                      style: Theme.of(ctx)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                              color: colors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () => Navigator.pop(ctx, 'cancel'),
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // 1. AI Provider Switcher (OpenRouter / Groq Free)
                          Text(
                            'AI Provider',
                            style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                                  color: colors.textSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: (isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFF1F5F9))
                                  .withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                for (final p in [
                                  (
                                    provider: AiApiProvider.openRouter,
                                    label: 'OpenRouter',
                                    tag: hasOpenRouterKey ? 'Ready' : null,
                                  ),
                                  (
                                    provider: AiApiProvider.groq,
                                    label: 'Groq',
                                    tag: 'FREE',
                                  ),
                                ])
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () {
                                        if (selectedProvider == p.provider) {
                                          return;
                                        }
                                        setLocalState(() {
                                          selectedProvider = p.provider;
                                          customModelController.clear();
                                          if (p.provider ==
                                              AiApiProvider.groq) {
                                            final opt = GeminiAdvisorService
                                                .findModelOption(selectedModel);
                                            if (opt?.apiProvider !=
                                                AiApiProvider.groq) {
                                              selectedModel =
                                                  GeminiAdvisorService
                                                      .defaultGroqModel;
                                            }
                                          } else {
                                            final opt = GeminiAdvisorService
                                                .findModelOption(selectedModel);
                                            if (opt?.apiProvider !=
                                                AiApiProvider.openRouter) {
                                              selectedModel = showFreeModelsTab
                                                  ? 'openrouter/free'
                                                  : GeminiAdvisorService
                                                      .defaultModel;
                                            }
                                          }
                                        });
                                      },
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 180),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: selectedProvider == p.provider
                                              ? (isDark
                                                  ? colors.primaryAccent
                                                  : const Color(0xFF111827))
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(11),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              p.label,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: selectedProvider ==
                                                        p.provider
                                                    ? Colors.white
                                                    : colors.textSecondary,
                                              ),
                                            ),
                                            if (p.tag != null) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: (p.provider ==
                                                              AiApiProvider.groq
                                                          ? colors.income
                                                          : colors.primaryAccent)
                                                      .withValues(
                                                    alpha: selectedProvider ==
                                                            p.provider
                                                        ? 0.25
                                                        : 0.14,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                    VaultaRadii.pill,
                                                  ),
                                                ),
                                                child: Text(
                                                  p.tag!,
                                                  style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: selectedProvider ==
                                                            p.provider
                                                        ? Colors.white
                                                        : (p.provider ==
                                                                AiApiProvider
                                                                    .groq
                                                            ? colors.income
                                                            : colors
                                                                .primaryAccent),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),

                          // 2. Contextual API Key Card (OpenRouter or Groq)
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            child: Container(
                              key: ValueKey(selectedProvider),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: (isDark
                                        ? const Color(0xFF1E293B)
                                        : const Color(0xFFF8FAFC))
                                    .withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: activeKeyConnected
                                      ? colors.glassBorder
                                          .withValues(alpha: 0.4)
                                      : colors.warning.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.key_rounded,
                                        size: 16,
                                        color: activeKeyConnected
                                            ? colors.income
                                            : colors.warning,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        isGroq
                                            ? 'Groq API Key'
                                            : 'OpenRouter API Key',
                                        style: Theme.of(ctx)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(
                                                fontWeight: FontWeight.w700),
                                      ),
                                      const Spacer(),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: (activeKeyConnected
                                                  ? colors.income
                                                  : colors.warning)
                                              .withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(
                                            VaultaRadii.pill,
                                          ),
                                        ),
                                        child: Text(
                                          activeKeyConnected
                                              ? 'Connected'
                                              : 'Not Set',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: activeKeyConnected
                                                ? colors.income
                                                : colors.warning,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: activeKeyController,
                                    obscureText: obscureKey,
                                    style: const TextStyle(fontSize: 13.5),
                                    decoration: InputDecoration(
                                      hintText: isGroq
                                          ? 'Paste gsk_... key'
                                          : 'Paste sk-or-v1-... key',
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 11,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide(
                                          color: colors.glassBorder
                                              .withValues(alpha: 0.4),
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide(
                                          color: colors.glassBorder
                                              .withValues(alpha: 0.4),
                                        ),
                                      ),
                                      suffixIcon: IconButton(
                                        icon: Icon(
                                          obscureKey
                                              ? Icons.visibility_rounded
                                              : Icons.visibility_off_rounded,
                                          size: 18,
                                        ),
                                        onPressed: () => setLocalState(
                                          () => obscureKey = !obscureKey,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (isGroq) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      'Free API at console.groq.com • No credit card needed',
                                      style: Theme.of(ctx)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                              color: colors.textSecondary),
                                    ),
                                  ],
                                  if (activeKeyCustom) ...[
                                    const SizedBox(height: 4),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton.icon(
                                        onPressed: () => Navigator.pop(
                                          ctx,
                                          isGroq
                                              ? 'reset_groq_key'
                                              : 'reset_key',
                                        ),
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 15,
                                        ),
                                        label: const Text('Remove Saved Key'),
                                        style: TextButton.styleFrom(
                                          foregroundColor: colors.danger,
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),

                          // 3. Response Style Toggle
                          Text(
                            'Response Style',
                            style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                                  color: colors.textSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _StyleOptionPill(
                                  icon: Icons.bolt_rounded,
                                  title: 'Concise',
                                  subtitle: 'Low credit',
                                  selected:
                                      selectedStyle == AiResponseStyle.concise,
                                  onTap: () => setLocalState(
                                    () =>
                                        selectedStyle = AiResponseStyle.concise,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _StyleOptionPill(
                                  icon: Icons.notes_rounded,
                                  title: 'Detailed',
                                  subtitle: 'Full breakdown',
                                  selected:
                                      selectedStyle == AiResponseStyle.detailed,
                                  onTap: () => setLocalState(
                                    () => selectedStyle =
                                        AiResponseStyle.detailed,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),

                          // 4. Easy-Access Model Selector
                          Text(
                            isGroq ? 'Groq Models (Free)' : 'OpenRouter Models',
                            style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                                  color: colors.textSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 8),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, anim) =>
                                  FadeTransition(opacity: anim, child: child),
                              child: isGroq
                                  ? Column(
                                      key: const ValueKey('groq_models'),
                                      children: [
                                        for (final m
                                            in GeminiAdvisorService.groqModels)
                                          _buildModelOptionTile(
                                            ctx,
                                            model: m,
                                            selected: selectedModel == m.id,
                                            isDark: isDark,
                                            colors: colors,
                                            isRecommended: m.supportsVision,
                                            onTap: () {
                                              customModelController.clear();
                                              setLocalState(
                                                () => selectedModel = m.id,
                                              );
                                            },
                                          ),
                                      ],
                                    )
                                  : Column(
                                      key: const ValueKey('openrouter_models'),
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: (isDark
                                                    ? const Color(0xFF1E293B)
                                                    : const Color(0xFFF1F5F9))
                                                .withValues(alpha: 0.9),
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                          child: Row(
                                            children: [
                                              for (final tab in [
                                                (
                                                  label: 'Paid Models (OCR)',
                                                  isFree: false
                                                ),
                                                (
                                                  label: 'Free Models',
                                                  isFree: true
                                                ),
                                              ])
                                                Expanded(
                                                  child: GestureDetector(
                                                    onTap: () => setLocalState(
                                                      () => showFreeModelsTab =
                                                          tab.isFree,
                                                    ),
                                                    child: AnimatedContainer(
                                                      duration: const Duration(
                                                        milliseconds: 160,
                                                      ),
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        vertical: 9,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: showFreeModelsTab ==
                                                                tab.isFree
                                                            ? (isDark
                                                                ? colors
                                                                    .primaryAccent
                                                                : const Color(
                                                                    0xFF111827))
                                                            : Colors
                                                                .transparent,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(11),
                                                      ),
                                                      alignment:
                                                          Alignment.center,
                                                      child: Text(
                                                        tab.label,
                                                        style: TextStyle(
                                                          fontSize: 12.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color:
                                                              showFreeModelsTab ==
                                                                      tab.isFree
                                                                  ? Colors.white
                                                                  : colors
                                                                      .textSecondary,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        AnimatedSize(
                                          duration:
                                              const Duration(milliseconds: 220),
                                          curve: Curves.easeOutCubic,
                                          alignment: Alignment.topCenter,
                                          child: AnimatedSwitcher(
                                            duration: const Duration(
                                                milliseconds: 200),
                                            switchInCurve: Curves.easeOutCubic,
                                            switchOutCurve: Curves.easeInCubic,
                                            transitionBuilder: (child, anim) =>
                                                FadeTransition(
                                              opacity: anim,
                                              child: child,
                                            ),
                                            child: Column(
                                              key: ValueKey(showFreeModelsTab),
                                              children: [
                                                for (final m in (showFreeModelsTab
                                                    ? GeminiAdvisorService
                                                        .freeModels
                                                    : GeminiAdvisorService
                                                        .paidModels))
                                                  _buildModelOptionTile(
                                                    ctx,
                                                    model: m,
                                                    selected:
                                                        selectedModel == m.id,
                                                    isDark: isDark,
                                                    colors: colors,
                                                    isRecommended: m.id ==
                                                        GeminiAdvisorService
                                                            .defaultModel,
                                                    onTap: () {
                                                      customModelController
                                                          .clear();
                                                      setLocalState(
                                                        () => selectedModel =
                                                            m.id,
                                                      );
                                                    },
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: customModelController,
                            style: const TextStyle(fontSize: 13.5),
                            decoration: InputDecoration(
                              labelText: isGroq
                                  ? 'Custom Groq Model ID'
                                  : 'Custom OpenRouter Model ID',
                              hintText: isGroq
                                  ? 'e.g. llama-3.3-70b-versatile'
                                  : 'e.g. anthropic/claude-3.5-haiku',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color:
                                      colors.glassBorder.withValues(alpha: 0.4),
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color:
                                      colors.glassBorder.withValues(alpha: 0.4),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),

                          // Save CTA
                          SizedBox(
                            width: double.infinity,
                            child: GestureDetector(
                              onTap: () => Navigator.pop(ctx, 'save'),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFF1E293B),
                                      Color(0xFF2563EB),
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  borderRadius:
                                      BorderRadius.circular(VaultaRadii.pill),
                                ),
                                child: const Center(
                                  child: Text(
                                    'Save Settings',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    if (action == 'save') {
      final customModel = customModelController.text.trim();
      final finalModel = customModel.isNotEmpty ? customModel : selectedModel;
      await service.setActiveProvider(selectedProvider);
      await service.setModel(finalModel);
      await service.setResponseStyle(selectedStyle);
      if (openRouterKeyController.text.trim().isNotEmpty) {
        await service.setCustomApiKey(openRouterKeyController.text);
      }
      if (groqKeyController.text.trim().isNotEmpty) {
        await service.setGroqApiKey(groqKeyController.text);
      }
      if (mounted) {
        setState(() {
          _activeModel = finalModel;
        });
        VaultaToast.show(context, 'Vaulta AI settings saved.');
      }
    } else if (action == 'reset_key') {
      await service.setCustomApiKey(null);
      if (mounted) {
        VaultaToast.show(context, 'Removed saved OpenRouter key.');
      }
    } else if (action == 'reset_groq_key') {
      await service.setGroqApiKey(null);
      if (mounted) {
        VaultaToast.show(context, 'Removed saved Groq key.');
      }
    }
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      openRouterKeyController.dispose();
      groqKeyController.dispose();
      customModelController.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hideBalances = ref.watch(privacyHideBalancesProvider);
    final accounts =
        ref.watch(accountsStreamProvider).value ?? const <Account>[];
    final transactions =
        ref.watch(transactionsStreamProvider).value ??
            const <TransactionRecord>[];
    final budgetStatuses = ref.watch(budgetStatusesProvider);
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final recurringRules =
        ref.watch(recurringRulesStreamProvider).value ??
            const <RecurringRuleEntity>[];
    final salarySchedules =
        ref.watch(salarySchedulesStreamProvider).value ??
            const <SalaryScheduleEntity>[];
    final tags = ref.watch(tagsStreamProvider).value ?? const <TagEntity>[];
    final savedLocations =
        ref.watch(savedLocationsStreamProvider).value ?? const <SavedLocation>[];
    final txTagIds = ref.watch(transactionTagIdsStreamProvider).value ??
        const <String, List<String>>{};

    final modelOption = GeminiAdvisorService.findModelOption(_activeModel);
    final modelLabel = modelOption?.label ?? _activeModel.split('/').last;
    final providerName =
        modelOption?.apiProvider == AiApiProvider.groq ? 'Groq' : 'OpenRouter';
    final cloudUser = ref.watch(cloudUserStreamProvider).value;
    final weekStart = ref.watch(weekStartProvider);
    final themeMode = ref.watch(themeModeProvider);
    final haptics = ref.watch(hapticFeedbackProvider);
    final appSettingsCtx =
        'AI=$providerName ($modelLabel / $_activeModel), Currency=INR (₹), '
        'WeekStart=${weekStart == DateTime.sunday ? 'Sunday' : 'Monday'}, '
        'HideBalances=$hideBalances, Theme=${themeMode.name}, Haptics=$haptics, '
        'CloudSync=${cloudUser != null ? 'Signed in (${cloudUser.email ?? 'active'})' : 'Local Offline'}';

    final snapshot = GeminiAdvisorService.buildSnapshot(
      accounts: accounts,
      transactions: transactions,
      budgetStatuses: budgetStatuses,
      categories: categories,
      recurringRules: recurringRules,
      salarySchedules: salarySchedules,
      tags: tags,
      savedLocations: savedLocations,
      txTagIds: txTagIds,
      appSettingsContext: appSettingsCtx,
    );

    final topPad = MediaQuery.of(context).padding.top + kToolbarHeight + 8;
    final rawName = ref.watch(userProfileProvider).displayName.trim();
    final userName =
        (rawName.isEmpty || rawName == 'Vaulta User') ? 'there' : rawName;
    final canvasBg =
        isDark ? const Color(0xFF121212) : const Color(0xFFF9F8F6);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        if (_launchCtrl.isAnimating) {
          _launchCtrl.animateTo(
            1.0,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
          );
        }
      },
      child: AnimatedBuilder(
        animation: _launchCtrl,
        builder: (context, _) {
          final t = _launchCtrl.value;
          // Existing chat starts immediately with a crisp 320ms entrance.
          final chromeOpacity = _isExistingChatLaunch
              ? Curves.easeOutCubic.transform((t / 0.70).clamp(0.0, 1.0))
              : Curves.easeOutCubic.transform(
                  ((t - 0.55) / 0.25).clamp(0.0, 1.0),
                );
          final existingChatOpacity = _isExistingChatLaunch
              ? Curves.easeOutCubic.transform(t.clamp(0.0, 1.0))
              : chromeOpacity;
          final stage4Opacity = Curves.easeOutCubic.transform(
            ((t - 0.72) / 0.28).clamp(0.0, 1.0),
          );

          return Scaffold(
            backgroundColor: canvasBg,
            extendBodyBehindAppBar: true,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              leading: Opacity(
                opacity: chromeOpacity,
                child: IconButton(
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              ),
              flexibleSpace: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: Container(
                    decoration: BoxDecoration(
                      color: (isDark ? const Color(0xFF1E1E1E) : Colors.white)
                          .withValues(alpha: 0.72 * chromeOpacity),
                      border: Border(
                        bottom: BorderSide(
                          color: colors.glassBorder
                              .withValues(alpha: 0.28 * chromeOpacity),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              title: Opacity(
                opacity: chromeOpacity,
                child: GestureDetector(
                  onTap: _openSettingsSheet,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                    decoration: BoxDecoration(
                      color: (isDark ? const Color(0xFF1E1E1E) : Colors.white)
                          .withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      border: Border.all(
                        color: colors.glassBorder.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.auto_awesome_rounded,
                          size: 14,
                          color: Color(0xFF2563EB),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Vaulta AI • $modelLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 17,
                          color: colors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                Opacity(
                  opacity: chromeOpacity,
                  child: IconButton(
                    tooltip: 'New Chat',
                    onPressed: _loading ? null : _clearChat,
                    icon: const Icon(Icons.add_rounded, size: 24),
                  ),
                ),
                Opacity(
                  opacity: chromeOpacity,
                  child: IconButton(
                    tooltip: 'More Options',
                    onPressed: () => _openMoreMenu(snapshot, hideBalances),
                    icon: const Icon(Icons.more_horiz_rounded, size: 22),
                  ),
                ),
              ],
            ),
            body: Stack(
              children: [
                Column(
                  children: [
                    Expanded(
                      child: Stack(
                        children: [
                          !_historyLoaded
                              ? Center(
                                  child: ScaleTransition(
                                    scale: Tween<double>(begin: 0.92, end: 1.08)
                                        .animate(
                                      CurvedAnimation(
                                        parent: _pulseCtrl,
                                        curve: Curves.easeInOut,
                                      ),
                                    ),
                                    child: Container(
                                      width: 52,
                                      height: 52,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: const Color(0xFF2563EB)
                                            .withValues(alpha: 0.12),
                                      ),
                                      child: const Icon(
                                        Icons.auto_awesome_rounded,
                                        color: Color(0xFF2563EB),
                                        size: 26,
                                      ),
                                    ),
                                  ),
                                )
                              : (_messages.isEmpty
                                  ? Opacity(
                                      opacity: stage4Opacity,
                                      child: Transform.scale(
                                        scale: 0.94 + (0.06 * stage4Opacity),
                                        child: _buildEmptyWelcome(
                                          context,
                                          topPad,
                                          snapshot,
                                          hideBalances,
                                          transactions,
                                          categories,
                                          accounts,
                                          budgetStatuses,
                                        ),
                                      ),
                                    )
                                  : Opacity(
                                      opacity: existingChatOpacity,
                                      child: Transform.translate(
                                        offset: Offset(
                                          0,
                                          (1.0 - existingChatOpacity) * 18,
                                        ),
                                        child: Transform.scale(
                                          scale: 0.97 +
                                              (0.03 * existingChatOpacity),
                                          child: ListView.builder(
                                          controller: _scrollController,
                                          padding: EdgeInsets.fromLTRB(
                                              20, topPad, 20, 24),
                                          itemCount: _messages.length +
                                              (_loading ? 1 : 0),
                                          itemBuilder: (context, index) {
                                            if (_loading &&
                                                index == _messages.length) {
                                              return _LivingThinkingState(
                                                animation: _pulseCtrl,
                                              );
                                            }
                                            final msg = _messages[index];
                                            if (msg.isUser) {
                                              return _UserMessageBubble(
                                                  message: msg);
                                            }
                                            final isLastAssistant =
                                                index == _messages.length - 1;
                                            final shouldAnimate = msg.id ==
                                                _newestAnimatedMessageId;
                                            return _EditorialAssistantMessage(
                                              message: msg,
                                              categories: categories,
                                              animateIn: shouldAnimate,
                                              showMetadata:
                                                  _revealedMetadataMessageId ==
                                                      msg.id,
                                              onLongPress: () => setState(() {
                                                _revealedMetadataMessageId =
                                                    _revealedMetadataMessageId ==
                                                            msg.id
                                                        ? null
                                                        : msg.id;
                                              }),
                                              onCopy: () {
                                                Clipboard.setData(ClipboardData(
                                                    text: msg.text));
                                                VaultaToast.show(context,
                                                    'Response copied.');
                                              },
                                              onRegenerate: isLastAssistant &&
                                                      !_loading
                                                  ? () => _regenerateLast(
                                                        snapshot: snapshot,
                                                        transactions:
                                                            transactions,
                                                        categories: categories,
                                                        accounts: accounts,
                                                        budgetStatuses:
                                                            budgetStatuses,
                                                      )
                                                  : null,
                                              onLogExpense: () =>
                                                  Navigator.of(context).push(
                                                VaultaPageRoute(
                                                  builder: (_) =>
                                                      const AddTransactionScreen(
                                                    initialType:
                                                        TransactionType.expense,
                                                  ),
                                                ),
                                              ),
                                              onAction: (actionKey) =>
                                                  _handleAiAction(
                                                actionKey,
                                                accounts: accounts,
                                                categories: categories,
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  )),
                          if (_showScrollDown && _messages.isNotEmpty)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 10,
                              child: Center(
                                child: ClipOval(
                                  child: BackdropFilter(
                                    filter: ImageFilter.blur(
                                        sigmaX: 12, sigmaY: 12),
                                    child: Material(
                                      color: (isDark
                                              ? const Color(0xFF1E293B)
                                              : Colors.white)
                                          .withValues(alpha: 0.78),
                                      shape: CircleBorder(
                                        side: BorderSide(
                                          color: colors.glassBorder
                                              .withValues(alpha: 0.45),
                                        ),
                                      ),
                                      child: InkWell(
                                        customBorder: const CircleBorder(),
                                        onTap: _scrollToBottom,
                                        child: Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Icon(
                                            Icons.keyboard_arrow_down_rounded,
                                            size: 20,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_scanningReceipt && _scanningFile != null)
                            Positioned.fill(
                              child: _ReceiptScanningOverlay(
                                file: _scanningFile!,
                                pulseAnimation: _pulseCtrl,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: GlassCard(
                          level: GlassSurfaceLevel.standard,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                size: 18,
                                color: colors.danger,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _errorMessage!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: colors.danger, fontSize: 12.5),
                                ),
                              ),
                              if (_errorMessage!
                                  .toLowerCase()
                                  .contains('api key'))
                                TextButton(
                                  onPressed: _openSettingsSheet,
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                  ),
                                  child: const Text('Set Key'),
                                ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    setState(() => _errorMessage = null),
                                icon: const Icon(Icons.close_rounded, size: 16),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (_messages.isNotEmpty)
                      SizedBox(
                        height: 40,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          scrollDirection: Axis.horizontal,
                          itemCount: _starterPrompts.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, i) {
                            final item = _starterPrompts[i];
                            return _FrostedSuggestionPill(
                              icon: item.icon,
                              label: item.title,
                              enabled: !_loading,
                              onTap: () => _sendMessage(
                                snapshot: snapshot,
                                prompt: item.prompt,
                                transactions: transactions,
                                categories: categories,
                                accounts: accounts,
                                budgetStatuses: budgetStatuses,
                                displayLabel: item.title,
                              ),
                            );
                          },
                        ),
                      ),
                    Opacity(
                      opacity: chromeOpacity,
                      child: Transform.translate(
                        offset: Offset(0, (1.0 - chromeOpacity) * 28),
                        child: SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _FloatingGlassInputCapsule(
                                  controller: _questionController,
                                  focusNode: _inputFocusNode,
                                  glowAnimation: _glowCtrl,
                                  isFocused: _inputFocused,
                                  loading: _loading,
                                  scanningReceipt: _scanningReceipt,
                                  onScanReceipt: () => _openScanReceiptSheet(
                                      accounts, categories),
                                  onSend: () => _submitTyped(
                                    snapshot,
                                    transactions,
                                    categories,
                                    accounts,
                                    budgetStatuses,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'AI reads local encrypted data • Verify important figures.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.textSecondary
                                        .withValues(alpha: 0.78),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (t < 0.99 && (_messages.isEmpty || _isExistingChatLaunch))
                  Positioned.fill(
                    child: IgnorePointer(
                      ignoring: t > 0.72,
                      child: _LaunchChoreographyOverlay(
                        progress: t,
                        userName: userName,
                        launchOrigin: widget.launchOrigin,
                        isDark: isDark,
                        skipGreeting: _isExistingChatLaunch,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _handleAiAction(
    String actionKey, {
    required List<Account> accounts,
    required List<CategoryEntity> categories,
  }) {
    switch (actionKey) {
      case 'add_expense':
        Navigator.of(context).push(
          VaultaPageRoute(
            builder: (_) => const AddTransactionScreen(
              initialType: TransactionType.expense,
            ),
          ),
        );
      case 'add_income':
        Navigator.of(context).push(
          VaultaPageRoute(
            builder: (_) => const AddTransactionScreen(
              initialType: TransactionType.income,
            ),
          ),
        );
      case 'add_transfer':
        Navigator.of(context).push(
          VaultaPageRoute(
            builder: (_) => const AddTransactionScreen(
              initialType: TransactionType.transfer,
            ),
          ),
        );
      case 'scan_receipt':
        _openScanReceiptSheet(accounts, categories);
      case 'manage_categories':
        Navigator.of(context).push(
          VaultaPageRoute(builder: (_) => const ManageCategoriesTagsScreen()),
        );
      case 'wallets':
        Navigator.of(context).push(
          VaultaPageRoute(
            builder: (_) => const _StandaloneTabPage(child: WalletsScreen()),
          ),
        );
      case 'budgets':
        Navigator.of(context).push(
          VaultaPageRoute(
            builder: (_) => const _StandaloneTabPage(child: BudgetsScreen()),
          ),
        );
      case 'live_fx':
        showCurrencySheet(context, initialTab: 1);
      case 'net_worth':
        Navigator.of(context).push(
          VaultaPageRoute(builder: (_) => const NetWorthScreen()),
        );
      case 'insights':
        Navigator.of(context).push(
          VaultaPageRoute(builder: (_) => const InsightsScreen()),
        );
      case 'monthly_recap':
        Navigator.of(context).push(
          VaultaPageRoute(builder: (_) => const MonthlyRecapScreen()),
        );
      case 'splits':
        Navigator.of(context).push(
          VaultaPageRoute(builder: (_) => const SplitManagementScreen()),
        );
      case 'recurring':
        Navigator.of(context).push(
          VaultaPageRoute(builder: (_) => const RecurringScreen()),
        );
      case 'ai_settings':
        _openSettingsSheet();
      case 'profile':
        Navigator.of(context).push(
          VaultaPageRoute(builder: (_) => const UserProfileScreen()),
        );
      case 'settings':
      case 'backup':
      case 'account_data':
      case 'goals':
        Navigator.of(context).push(
          VaultaPageRoute(builder: (_) => const SettingsScreen()),
        );
    }
  }

  Widget _buildEmptyWelcome(
    BuildContext context,
    double topPad,
    FinancialSnapshotSummary snapshot,
    bool hideBalances,
    List<TransactionRecord> transactions,
    List<CategoryEntity> categories,
    List<Account> accounts,
    List<BudgetPeriodStatus> budgetStatuses,
  ) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final daysInMonth = DateUtils.getDaysInMonth(now.year, now.month);
    final remainingDays = (daysInMonth - now.day + 1).clamp(1, 31);
    final safeMinor = ((snapshot.monthIncomeMinor -
                snapshot.monthExpenseMinor -
                snapshot.committedMonthlyBillsMinor) ~/
            remainingDays)
        .clamp(0, 1 << 50);

    final incStr = hideBalances
        ? Money.masked()
        : Money.format(snapshot.monthIncomeMinor, trimTrailingZeroDecimals: true);
    final expStr = hideBalances
        ? Money.masked()
        : Money.format(snapshot.monthExpenseMinor,
            trimTrailingZeroDecimals: true);
    final safeStr = hideBalances
        ? Money.masked()
        : Money.format(safeMinor, trimTrailingZeroDecimals: true);

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, topPad + 8, 20, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight:
                (constraints.maxHeight - topPad - 20).clamp(0.0, 2000.0),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Column(
                children: [
                  Text(
                    'Need clarity on your money?',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                  ),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: () => _openSnapshotSheet(snapshot, hideBalances),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        border: Border.all(
                          color: colors.glassBorder.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        'Income $incStr • Spent $expStr • Safe $safeStr/day',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _VaultaSmartRadar(
                orbitAnimation: _orbitCtrl,
                enabled: !_loading,
                onAnalyzeCenter: () {
                  HapticFeedback.lightImpact();
                  _sendMessage(
                    snapshot: snapshot,
                    prompt:
                        'Analyze my overall financial health, spending pace, active budgets, and upcoming bills/EMIs.',
                    transactions: transactions,
                    categories: categories,
                    accounts: accounts,
                    budgetStatuses: budgetStatuses,
                    displayLabel: 'Analyze My Money',
                  );
                },
                onSelectNode: (label, prompt) {
                  HapticFeedback.lightImpact();
                  _sendMessage(
                    snapshot: snapshot,
                    prompt: prompt,
                    transactions: transactions,
                    categories: categories,
                    accounts: accounts,
                    budgetStatuses: budgetStatuses,
                    displayLabel: label,
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _submitTyped(
    FinancialSnapshotSummary snapshot,
    List<TransactionRecord> transactions,
    List<CategoryEntity> categories,
    List<Account> accounts,
    List<BudgetPeriodStatus> budgetStatuses,
  ) {
    final q = _questionController.text.trim();
    if (q.isEmpty) return;
    _questionController.clear();
    _sendMessage(
      snapshot: snapshot,
      prompt: q,
      transactions: transactions,
      categories: categories,
      accounts: accounts,
      budgetStatuses: budgetStatuses,
    );
  }
}

class _UserMessageBubble extends StatelessWidget {
  const _UserMessageBubble({required this.message});

  final AiChatMessage message;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bubbleBg = isDark ? colors.primaryAccent : const Color(0xFF111827);

    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 18, left: 56),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: bubbleBg,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          message.text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14.5,
            height: 1.4,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _EditorialAssistantMessage extends StatelessWidget {
  const _EditorialAssistantMessage({
    required this.message,
    required this.categories,
    required this.animateIn,
    required this.showMetadata,
    required this.onLongPress,
    required this.onCopy,
    required this.onLogExpense,
    required this.onAction,
    this.onRegenerate,
  });

  final AiChatMessage message;
  final List<CategoryEntity> categories;
  final bool animateIn;
  final bool showMetadata;
  final VoidCallback onLongPress;
  final VoidCallback onCopy;
  final VoidCallback onLogExpense;
  final ValueChanged<String> onAction;
  final VoidCallback? onRegenerate;

  static final RegExp _actionTagPattern = RegExp(r'\[\[action:([a-z_]+)\]\]');

  static const Map<String, ({String label, IconData icon})> _actionMeta = {
    'add_expense': (label: 'Add Expense', icon: Icons.remove_circle_outline),
    'add_income': (label: 'Add Income', icon: Icons.add_circle_outline),
    'add_transfer': (label: 'Transfer', icon: Icons.swap_horiz_rounded),
    'scan_receipt': (
      label: 'Scan Receipt',
      icon: Icons.document_scanner_outlined,
    ),
    'manage_categories': (
      label: 'Manage Categories',
      icon: Icons.category_outlined,
    ),
    'wallets': (label: 'Open Wallets', icon: Icons.account_balance_wallet_outlined),
    'budgets': (label: 'Open Budgets', icon: Icons.pie_chart_outline_rounded),
    'live_fx': (label: 'Live FX Rates', icon: Icons.currency_exchange_rounded),
    'net_worth': (label: 'Net Worth Hub', icon: Icons.trending_up_rounded),
    'insights': (label: 'Reports & Insights', icon: Icons.bar_chart_rounded),
    'monthly_recap': (
      label: 'Monthly Recap',
      icon: Icons.auto_awesome_mosaic_outlined,
    ),
    'splits': (label: 'Split Expenses', icon: Icons.call_split_rounded),
    'recurring': (label: 'Salary & Bills', icon: Icons.event_repeat_rounded),
    'ai_settings': (label: 'Change AI Model', icon: Icons.tune_rounded),
    'settings': (label: 'Settings & Privacy', icon: Icons.settings_outlined),
    'backup': (label: 'Backup & Export', icon: Icons.cloud_upload_outlined),
    'profile': (label: 'Your Profile', icon: Icons.person_outline_rounded),
    'account_data': (
      label: 'Account & Data',
      icon: Icons.manage_accounts_outlined,
    ),
    'goals': (label: 'Settings & Goals', icon: Icons.flag_outlined),
  };

  (String, List<String>) _parseActions() {
    final keys = <String>[];
    for (final m in _actionTagPattern.allMatches(message.text)) {
      final key = m.group(1);
      if (key != null && _actionMeta.containsKey(key) && !keys.contains(key)) {
        keys.add(key);
      }
    }
    final cleanText = message.text.replaceAll(_actionTagPattern, '').trim();
    return (cleanText, keys);
  }

  List<CategoryEntity> _matchedCategories(String cleanText) {
    final lower = cleanText.toLowerCase();
    final matched = <CategoryEntity>[];
    for (final cat in categories) {
      if (cat.isArchived) continue;
      final nameLower = cat.name.toLowerCase();
      if (nameLower.length >= 3 && lower.contains(nameLower)) {
        matched.add(cat);
      }
    }
    return matched.length >= 2 ? matched.take(10).toList() : const [];
  }

  bool _isEmptySpendState(String cleanText) {
    final lower = cleanText.toLowerCase();
    return lower.contains('no spending') ||
        lower.contains('no expenses') ||
        lower.contains("can't see any spending") ||
        lower.contains('no recorded') ||
        lower.contains('₹0') ||
        lower.contains('0 spent');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final (cleanText, actionKeys) = _parseActions();
    final matchedCats = _matchedCategories(cleanText);
    final showEmptyAction = _isEmptySpendState(cleanText) && actionKeys.isEmpty;

    return GestureDetector(
      onLongPress: onLongPress,
      behavior: HitTestBehavior.translucent,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_awesome_rounded,
                  size: 14,
                  color: colors.primaryAccent,
                ),
                const SizedBox(width: 6),
                Text(
                  'Vaulta AI',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.textSecondary,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _EditorialAiText(
              text: cleanText,
              animateIn: animateIn,
            ),

            if (actionKeys.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'QUICK ACTIONS',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final key in actionKeys)
                    FilledButton.icon(
                      onPressed: () => onAction(key),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: Icon(_actionMeta[key]!.icon, size: 16),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _actionMeta[key]!.label,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_forward_rounded, size: 14),
                        ],
                      ),
                    ),
                ],
              ),
            ],

            // Subtle Category Tags (only shown when no action buttons are present)
            if (matchedCats.isNotEmpty && actionKeys.isEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final cat in matchedCats)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Color(cat.color).withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        border: Border.all(
                          color: Color(cat.color).withValues(alpha: 0.28),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            categoryIconFor(cat.icon),
                            size: 14,
                            color: Color(cat.color),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            cat.name,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],

            // Quick Action Card for Empty / Zero Spend states
            if (showEmptyAction) ...[
              const SizedBox(height: 12),
              GlassCard(
                level: GlassSurfaceLevel.standard,
                borderRadius: 16,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.receipt_long_rounded,
                      size: 18,
                      color: colors.primaryAccent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Want to log a missing expense?',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: onLogExpense,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                      ),
                      child: const Text('+ Log Expense'),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  tooltip: 'Copy',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: onCopy,
                  icon: Icon(
                    Icons.copy_rounded,
                    size: 15,
                    color: colors.textSecondary.withValues(alpha: 0.55),
                  ),
                ),
                if (onRegenerate != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Regenerate',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: onRegenerate,
                    icon: Icon(
                      Icons.refresh_rounded,
                      size: 16,
                      color: colors.textSecondary.withValues(alpha: 0.55),
                    ),
                  ),
                ],
                if (showMetadata) ...[
                  const SizedBox(width: 8),
                  Text(
                    [
                      DateFormat('hh:mm a').format(message.timestamp),
                      if (message.totalTokens != null)
                        '~${message.totalTokens} tok',
                    ].join(' • '),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.textSecondary.withValues(alpha: 0.7),
                          fontSize: 11,
                        ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders borderless editorial markdown with smooth line-by-line fade-in.
class _EditorialAiText extends StatelessWidget {
  const _EditorialAiText({
    required this.text,
    required this.animateIn,
  });

  final String text;
  final bool animateIn;

  @override
  Widget build(BuildContext context) {
    final baseStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          height: 1.54,
          fontSize: 15,
        );
    final lines = text.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lines.length; i++)
          _LineFadeWrapper(
            animate: animateIn,
            delayMs: (i * 35).clamp(0, 420),
            child: lines[i].trim().isEmpty
                ? const SizedBox(height: 8)
                : VaultaMarkdownText.buildLine(
                    context,
                    lines[i],
                    baseStyle,
                    selectable: true,
                  ),
          ),
      ],
    );
  }
}

class _LineFadeWrapper extends StatelessWidget {
  const _LineFadeWrapper({
    required this.animate,
    required this.delayMs,
    required this.child,
  });

  final bool animate;
  final int delayMs;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!animate) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 220 + delayMs),
      curve: Curves.easeOut,
      builder: (context, value, _) {
        final t = ((value - (delayMs / (220 + delayMs))) /
                (220 / (220 + delayMs)))
            .clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 4 * (1 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

class _LivingThinkingState extends StatelessWidget {
  const _LivingThinkingState({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final pulse = 0.72 + (animation.value * 0.28);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Transform.scale(
                    scale: 0.92 + (animation.value * 0.16),
                    child: Opacity(
                      opacity: pulse,
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        size: 16,
                        color: colors.primaryAccent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Scanning your finances...',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: colors.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _ShimmerSkeletonBar(widthFraction: 0.85, progress: animation.value),
              const SizedBox(height: 7),
              _ShimmerSkeletonBar(widthFraction: 0.62, progress: animation.value),
            ],
          );
        },
      ),
    );
  }
}

class _ShimmerSkeletonBar extends StatelessWidget {
  const _ShimmerSkeletonBar({
    required this.widthFraction,
    required this.progress,
  });

  final double widthFraction;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return FractionallySizedBox(
      widthFactor: widthFraction,
      child: Container(
        height: 10,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          gradient: LinearGradient(
            begin: Alignment(-1.0 + (progress * 2), 0),
            end: Alignment(0.2 + (progress * 2), 0),
            colors: [
              colors.glassBorder.withValues(alpha: 0.25),
              colors.primaryAccent.withValues(alpha: 0.28),
              colors.glassBorder.withValues(alpha: 0.25),
            ],
          ),
        ),
      ),
    );
  }
}

class _FrostedSuggestionPill extends StatefulWidget {
  const _FrostedSuggestionPill({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_FrostedSuggestionPill> createState() => _FrostedSuggestionPillState();
}

class _FrostedSuggestionPillState extends State<_FrostedSuggestionPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: widget.enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.enabled ? widget.onTap : null,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                color: (isDark ? const Color(0xFF1E293B) : Colors.white)
                    .withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(VaultaRadii.pill),
                border: Border.all(
                  color: colors.glassBorder.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, size: 15, color: colors.primaryAccent),
                  const SizedBox(width: 6),
                  Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingGlassInputCapsule extends StatelessWidget {
  const _FloatingGlassInputCapsule({
    required this.controller,
    required this.focusNode,
    required this.glowAnimation,
    required this.isFocused,
    required this.loading,
    required this.scanningReceipt,
    required this.onScanReceipt,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final Animation<double> glowAnimation;
  final bool isFocused;
  final bool loading;
  final bool scanningReceipt;
  final VoidCallback onScanReceipt;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final capsuleBg = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final capsuleBorder = isFocused
        ? const Color(0xFF2563EB).withValues(alpha: 0.65)
        : (isDark
            ? Colors.white.withValues(alpha: 0.12)
            : const Color(0xFFE5E7EB));
    const sendBg = Color(0xFF2563EB);
    final iconColor = isDark
        ? Colors.white.withValues(alpha: 0.85)
        : const Color(0xFF374151);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      decoration: BoxDecoration(
        color: capsuleBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: capsuleBorder, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: controller,
            focusNode: focusNode,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.send,
            minLines: 1,
            maxLines: 4,
            style: const TextStyle(fontSize: 15),
            decoration: InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              filled: false,
              hintText: 'What would you like to check?',
              hintStyle: TextStyle(
                color: colors.textSecondary.withValues(alpha: 0.78),
              ),
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            ),
            onSubmitted: (_) => onSend(),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Tooltip(
                message: 'Scan Receipt (OCR)',
                child: InkWell(
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  onTap: scanningReceipt ? null : onScanReceipt,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: colors.textSecondary.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (scanningReceipt)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF2563EB),
                            ),
                          )
                        else
                          Icon(
                            Icons.document_scanner_outlined,
                            size: 16,
                            color: iconColor,
                          ),
                        const SizedBox(width: 5),
                        Text(
                          'OCR',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: iconColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Spacer(),
              Material(
                color: sendBg,
                shape: const CircleBorder(),
                elevation: 0,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: loading ? null : onSend,
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Center(
                      child: loading
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.arrow_upward_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SnapshotStat extends StatelessWidget {
  const _SnapshotStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.textSecondary,
              ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _StyleOptionPill extends StatelessWidget {
  const _StyleOptionPill({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: selected
              ? colors.primaryAccent.withValues(alpha: 0.12)
              : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC))
                  .withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? colors.primaryAccent.withValues(alpha: 0.65)
                : colors.glassBorder.withValues(alpha: 0.35),
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? colors.primaryAccent : colors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.textSecondary,
                          fontSize: 10.5,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _ReceiptScanningOverlay extends StatefulWidget {
  const _ReceiptScanningOverlay({
    required this.file,
    required this.pulseAnimation,
  });

  final File file;
  final Animation<double> pulseAnimation;

  @override
  State<_ReceiptScanningOverlay> createState() =>
      _ReceiptScanningOverlayState();
}

class _ReceiptScanningOverlayState extends State<_ReceiptScanningOverlay>
    with SingleTickerProviderStateMixin {
  static const _royalBlue = Color(0xFF2563EB);
  static const _cyanGlow = Color(0xFF38BDF8);

  late final AnimationController _scanCtrl;
  int _activeStage = 0;

  static const _stages = [
    'Reading receipt text & layout',
    'Detecting merchant, date & time',
    'Extracting items, tax & total',
    'Matching Vaulta category',
  ];

  @override
  void initState() {
    super.initState();
    _scanCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1650),
    )..repeat(reverse: true);
    _advanceStages();
  }

  Future<void> _advanceStages() async {
    for (var i = 1; i < _stages.length; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 950));
      if (!mounted) return;
      setState(() => _activeStage = i);
    }
  }

  @override
  void dispose() {
    _scanCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF0B1220) : Colors.white;
    final borderCol = isDark
        ? _royalBlue.withValues(alpha: 0.35)
        : const Color(0xFFDBEAFE);

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
      child: Container(
        color: Colors.black.withValues(alpha: 0.54),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: borderCol, width: 1.4),
            boxShadow: [
              BoxShadow(
                color: _royalBlue.withValues(alpha: 0.22),
                blurRadius: 34,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // AI Vision Pill
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: _royalBlue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  border: Border.all(
                    color: _royalBlue.withValues(alpha: 0.32),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: widget.pulseAnimation,
                      builder: (_, child) => Transform.scale(
                        scale: 0.90 + (0.18 * widget.pulseAnimation.value),
                        child: child,
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        size: 14,
                        color: _royalBlue,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'VAULTA AI VISION',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                        color: _royalBlue,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Focused Receipt Preview + Sweeping Laser Beam + Corner Reticles
              SizedBox(
                width: 176,
                height: 204,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.file(
                        widget.file,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        color: const Color(0xFF0F172A).withValues(alpha: 0.24),
                        border: Border.all(
                          color: _royalBlue.withValues(alpha: 0.55),
                          width: 1.5,
                        ),
                      ),
                    ),
                    // Sweeping Laser Scan Beam
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: AnimatedBuilder(
                        animation: _scanCtrl,
                        builder: (_, _) {
                          final pos = Curves.easeInOut.transform(_scanCtrl.value);
                          return Align(
                            alignment: Alignment(0, -0.92 + (1.84 * pos)),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  height: 22,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        _cyanGlow.withValues(alpha: 0.0),
                                        _cyanGlow.withValues(alpha: 0.34),
                                      ],
                                    ),
                                  ),
                                ),
                                Container(
                                  height: 2.5,
                                  decoration: BoxDecoration(
                                    color: _cyanGlow,
                                    boxShadow: [
                                      BoxShadow(
                                        color:
                                            _cyanGlow.withValues(alpha: 0.85),
                                        blurRadius: 10,
                                        spreadRadius: 1.5,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    // 4 Corner Reticles
                    const _ScanCornerReticle(alignment: Alignment.topLeft),
                    const _ScanCornerReticle(alignment: Alignment.topRight),
                    const _ScanCornerReticle(alignment: Alignment.bottomLeft),
                    const _ScanCornerReticle(alignment: Alignment.bottomRight),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Text(
                'Analyzing Receipt...',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 12),

              // AI Extraction Stage Pipeline
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < _stages.length; i++) ...[
                      if (i > 0) const SizedBox(height: 7),
                      Row(
                        children: [
                          if (i < _activeStage)
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 16,
                              color: Color(0xFF10B981),
                            )
                          else if (i == _activeStage)
                            AnimatedBuilder(
                              animation: widget.pulseAnimation,
                              builder: (_, _) => Container(
                                width: 16,
                                height: 16,
                                alignment: Alignment.center,
                                child: Container(
                                  width: 8 + (3 * widget.pulseAnimation.value),
                                  height: 8 + (3 * widget.pulseAnimation.value),
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _royalBlue,
                                  ),
                                ),
                              ),
                            )
                          else
                            Icon(
                              Icons.circle_outlined,
                              size: 15,
                              color:
                                  colors.textSecondary.withValues(alpha: 0.45),
                            ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              _stages[i],
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: i == _activeStage
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: i <= _activeStage
                                    ? colors.textPrimary
                                    : colors.textSecondary
                                        .withValues(alpha: 0.65),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanCornerReticle extends StatelessWidget {
  const _ScanCornerReticle({required this.alignment});

  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final isTop = alignment.y < 0;
    final isLeft = alignment.x < 0;
    const stroke = BorderSide(color: Color(0xFF38BDF8), width: 3);

    return Align(
      alignment: alignment,
      child: Container(
        width: 20,
        height: 20,
        margin: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.only(
            topLeft: isTop && isLeft ? const Radius.circular(6) : Radius.zero,
            topRight:
                isTop && !isLeft ? const Radius.circular(6) : Radius.zero,
            bottomLeft:
                !isTop && isLeft ? const Radius.circular(6) : Radius.zero,
            bottomRight:
                !isTop && !isLeft ? const Radius.circular(6) : Radius.zero,
          ),
          border: Border(
            top: isTop ? stroke : BorderSide.none,
            bottom: !isTop ? stroke : BorderSide.none,
            left: isLeft ? stroke : BorderSide.none,
            right: !isLeft ? stroke : BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class _LaunchChoreographyOverlay extends StatelessWidget {
  const _LaunchChoreographyOverlay({
    required this.progress,
    required this.userName,
    required this.launchOrigin,
    required this.isDark,
    this.skipGreeting = false,
  });

  final double progress;
  final String userName;
  final Offset? launchOrigin;
  final bool isDark;
  final bool skipGreeting;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final origin = launchOrigin ?? Offset(size.width * 0.85, size.height * 0.1);
    final align = Alignment(
      ((origin.dx / size.width) * 2 - 1).clamp(-1.0, 1.0),
      ((origin.dy / size.height) * 2 - 1).clamp(-1.0, 1.0),
    );

    // Stage 1: 0.00 - 0.32 (Radial Indigo Wash & Dot-Matrix Pulse)
    final washIn = Curves.easeOutCubic.transform((progress / 0.28).clamp(0.0, 1.0));
    final washOut =
        1.0 - Curves.easeInCubic.transform(((progress - 0.32) / 0.16).clamp(0.0, 1.0));
    final washAlpha = (washIn * washOut).clamp(0.0, 1.0);

    final sparkleOpacity = progress < 0.32
        ? Curves.easeOutCubic.transform((progress / 0.14).clamp(0.0, 1.0))
        : (1.0 - Curves.easeInCubic.transform(((progress - 0.32) / 0.12).clamp(0.0, 1.0)))
            .clamp(0.0, 1.0);

    // Stage 2: 0.32 - 0.57 (Personalized Greeting)
    final greetingIn =
        Curves.easeOutCubic.transform(((progress - 0.30) / 0.18).clamp(0.0, 1.0));
    // Stage 3: 0.57 - 0.82 (Morph upward & downward)
    final morphT =
        Curves.easeInOutCubic.transform(((progress - 0.56) / 0.25).clamp(0.0, 1.0));
    final greetingFadeOut =
        1.0 - Curves.easeInCubic.transform(((progress - 0.72) / 0.12).clamp(0.0, 1.0));

    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subtitleColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Stack(
      children: [
        if (washAlpha > 0.01)
          Positioned.fill(
            child: Opacity(
              opacity: washAlpha,
              child: BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: 12 * washAlpha,
                  sigmaY: 12 * washAlpha,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: align,
                      radius: 0.2 + (1.4 * washIn),
                      colors: [
                        const Color(0xFF2563EB).withValues(alpha: 0.18),
                        const Color(0xFF6366F1).withValues(alpha: 0.12),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (sparkleOpacity > 0.01)
          Center(
            child: Opacity(
              opacity: sparkleOpacity,
              child: Transform.scale(
                scale: 0.85 + (0.25 * washIn),
                child: CustomPaint(
                  size: const Size(76, 76),
                  painter: _DotMatrixSparklePainter(
                    pulse: (progress / 0.32).clamp(0.0, 1.0),
                  ),
                ),
              ),
            ),
          ),
        if (!skipGreeting && greetingIn > 0.01 && greetingFadeOut > 0.01)
          Positioned.fill(
            child: Opacity(
              opacity: (greetingIn * greetingFadeOut).clamp(0.0, 1.0),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Transform.translate(
                    offset: Offset(
                      0,
                      lerpDouble(8 * (1 - greetingIn), -size.height * 0.36, morphT)!,
                    ),
                    child: Transform.scale(
                      scale: lerpDouble(1.0, 0.78, morphT)!,
                      child: Text(
                        'Hi $userName!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: titleColor,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ),
                  Transform.translate(
                    offset: Offset(
                      0,
                      lerpDouble(32, size.height * 0.34, morphT)!,
                    ),
                    child: Text(
                      'What would you like to check?',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: lerpDouble(18, 15, morphT)!,
                        fontWeight: FontWeight.w500,
                        color: subtitleColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _DotMatrixSparklePainter extends CustomPainter {
  const _DotMatrixSparklePainter({required this.pulse});

  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final step = size.width / 6;
    final converge = Curves.easeOutBack.transform(pulse);

    for (var r = -2; r <= 2; r++) {
      for (var c = -2; c <= 2; c++) {
        final manhattan = r.abs() + c.abs();
        if (manhattan > 2) continue;
        final spread = lerpDouble(1.35, 0.92, converge)!;
        final pos = Offset(
          center.dx + (c * step * spread),
          center.dy + (r * step * spread),
        );
        final dotRadius = manhattan == 0
            ? 4.2
            : (manhattan == 1 ? 3.2 : 2.3);
        final color = Color.lerp(
          const Color(0xFF6366F1),
          const Color(0xFF2563EB),
          (2 - manhattan) / 2,
        )!;
        canvas.drawCircle(
          pos,
          dotRadius,
          Paint()..color = color.withValues(alpha: 0.92),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotMatrixSparklePainter oldDelegate) =>
      oldDelegate.pulse != pulse;
}

class _VaultaSmartRadar extends StatelessWidget {
  const _VaultaSmartRadar({
    required this.orbitAnimation,
    required this.enabled,
    required this.onAnalyzeCenter,
    required this.onSelectNode,
  });

  final Animation<double> orbitAnimation;
  final bool enabled;
  final VoidCallback onAnalyzeCenter;
  final void Function(String label, String prompt) onSelectNode;

  static const _nodes = [
    (
      label: 'Budgets',
      icon: Icons.pie_chart_rounded,
      prompt: 'Analyze all my active budgets',
      align: Alignment(-0.84, -0.74),
      phase: 0.0,
    ),
    (
      label: 'Salary Split',
      icon: Icons.account_balance_wallet_rounded,
      prompt: 'Help me plan and split my salary',
      align: Alignment(0.84, -0.74),
      phase: 1.5,
    ),
    (
      label: 'Yesterday',
      icon: Icons.schedule_rounded,
      prompt: "Summarize yesterday's spending",
      align: Alignment(-0.84, 0.74),
      phase: 3.1,
    ),
    (
      label: 'Bills & EMIs',
      icon: Icons.receipt_long_rounded,
      prompt: 'Check my upcoming bills and EMI coverage',
      align: Alignment(0.84, 0.74),
      phase: 4.7,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ringColor = const Color(0xFF2563EB).withValues(
      alpha: isDark ? 0.22 : 0.14,
    );

    return SizedBox(
      width: 310,
      height: 270,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 248,
            height: 248,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: ringColor, width: 1),
            ),
          ),
          Container(
            width: 174,
            height: 174,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: const Color(0xFF6366F1).withValues(
                  alpha: isDark ? 0.24 : 0.16,
                ),
                width: 1,
              ),
            ),
          ),
          AnimatedBuilder(
            animation: orbitAnimation,
            builder: (context, _) {
              final angle = orbitAnimation.value * 2 * math.pi;
              return Stack(
                children: [
                  for (final node in _nodes)
                    Align(
                      alignment: node.align,
                      child: Transform.translate(
                        offset: Offset(
                          0,
                          math.sin(angle + node.phase) * 4.5,
                        ),
                        child: GestureDetector(
                          onTap: enabled
                              ? () => onSelectNode(node.label, node.prompt)
                              : null,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isDark
                                      ? const Color(0xFF1E1E1E)
                                      : Colors.white,
                                  border: Border.all(
                                    color: colors.glassBorder
                                        .withValues(alpha: 0.55),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.26 : 0.06,
                                      ),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  node.icon,
                                  size: 21,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                node.label,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          GestureDetector(
            onTap: enabled ? onAnalyzeCenter : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(VaultaRadii.pill),
                gradient: const LinearGradient(
                  colors: [Color(0xFF2563EB), Color(0xFF6366F1)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.34),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Text(
                'ANALYZE MY MONEY ✦',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StandaloneTabPage extends StatelessWidget {
  const _StandaloneTabPage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        toolbarHeight: 44,
      ),
      body: SafeArea(
        top: false,
        child: child,
      ),
    );
  }
}
