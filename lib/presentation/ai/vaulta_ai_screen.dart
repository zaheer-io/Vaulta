import 'dart:io';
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
import '../transactions/add_transaction_screen.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';

class VaultaAiScreen extends ConsumerStatefulWidget {
  const VaultaAiScreen({super.key, this.initialPrompt});

  final String? initialPrompt;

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
    setState(() {
      _messages = history;
      _activeModel = model;
    });
    _scrollToBottom();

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

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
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
      setState(() {
        _loading = false;
        _errorMessage = e.toString();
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
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.document_scanner_rounded),
                title: const Text('Scan Receipt (Auto-Crop)'),
                subtitle: const Text('Smart scanner + AI auto-fill'),
                onTap: () => Navigator.pop(ctx, 'scan'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take Photo'),
                onTap: () => Navigator.pop(ctx, 'camera'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Upload from Gallery'),
                onTap: () => Navigator.pop(ctx, 'gallery'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;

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
    openRouterKeyController.dispose();
    groqKeyController.dispose();
    customModelController.dispose();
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

    final modelOption = GeminiAdvisorService.findModelOption(_activeModel);
    final modelLabel = modelOption?.label ?? _activeModel.split('/').last;
    final topPad = MediaQuery.of(context).padding.top + kToolbarHeight + 8;

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          flexibleSpace: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF0F172A) : Colors.white)
                      .withValues(alpha: 0.65),
                  border: Border(
                    bottom: BorderSide(
                      color: colors.glassBorder.withValues(alpha: 0.3),
                    ),
                  ),
                ),
              ),
            ),
          ),
          title: GestureDetector(
            onTap: _openSettingsSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              decoration: BoxDecoration(
                color: colors.glassSurface.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(VaultaRadii.pill),
                border: Border.all(
                  color: colors.glassBorder.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 14,
                    color: colors.primaryAccent,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Vaulta AI · $modelLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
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
          actions: [
            IconButton(
              tooltip: 'New Chat',
              onPressed: _loading ? null : _clearChat,
              icon: const Icon(Icons.add_rounded, size: 24),
            ),
            IconButton(
              tooltip: 'More Options',
              onPressed: () => _openMoreMenu(snapshot, hideBalances),
              icon: const Icon(Icons.more_horiz_rounded, size: 22),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  _messages.isEmpty
                      ? _buildEmptyWelcome(
                          context,
                          topPad,
                          snapshot,
                          hideBalances,
                          transactions,
                          categories,
                          accounts,
                          budgetStatuses,
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          padding: EdgeInsets.fromLTRB(20, topPad, 20, 24),
                          itemCount: _messages.length + (_loading ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (_loading && index == _messages.length) {
                              return _LivingThinkingState(
                                animation: _pulseCtrl,
                              );
                            }
                            final msg = _messages[index];
                            if (msg.isUser) {
                              return _UserMessageBubble(message: msg);
                            }
                            final isLastAssistant = index == _messages.length - 1;
                            final shouldAnimate =
                                msg.id == _newestAnimatedMessageId;
                            return _EditorialAssistantMessage(
                              message: msg,
                              categories: categories,
                              animateIn: shouldAnimate,
                              showMetadata:
                                  _revealedMetadataMessageId == msg.id,
                              onLongPress: () => setState(() {
                                _revealedMetadataMessageId =
                                    _revealedMetadataMessageId == msg.id
                                        ? null
                                        : msg.id;
                              }),
                              onCopy: () {
                                Clipboard.setData(ClipboardData(text: msg.text));
                                VaultaToast.show(context, 'Response copied.');
                              },
                              onRegenerate: isLastAssistant && !_loading
                                  ? () => _regenerateLast(
                                        snapshot: snapshot,
                                        transactions: transactions,
                                        categories: categories,
                                        accounts: accounts,
                                        budgetStatuses: budgetStatuses,
                                      )
                                  : null,
                              onLogExpense: () => Navigator.of(context).push(
                                VaultaPageRoute(
                                  builder: (_) => const AddTransactionScreen(
                                    initialType: TransactionType.expense,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),

                  // Centered frosted scroll-to-bottom pill above chips
                  if (_showScrollDown && _messages.isNotEmpty)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 10,
                      child: Center(
                        child: ClipOval(
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                            child: Material(
                              color: (isDark
                                      ? const Color(0xFF1E293B)
                                      : Colors.white)
                                  .withValues(alpha: 0.78),
                              shape: CircleBorder(
                                side: BorderSide(
                                  color:
                                      colors.glassBorder.withValues(alpha: 0.45),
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
                          style: TextStyle(color: colors.danger, fontSize: 12.5),
                        ),
                      ),
                      if (_errorMessage!.toLowerCase().contains('api key'))
                        TextButton(
                          onPressed: _openSettingsSheet,
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: const Text('Set Key'),
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => _errorMessage = null),
                        icon: const Icon(Icons.close_rounded, size: 16),
                      ),
                    ],
                  ),
                ),
              ),

            // Soft Frosted Suggestion Pills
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

            // Floating Liquid Glass Input Capsule with Apple-Intelligence focus glow
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: _FloatingGlassInputCapsule(
                  controller: _questionController,
                  focusNode: _inputFocusNode,
                  glowAnimation: _glowCtrl,
                  isFocused: _inputFocused,
                  loading: _loading,
                  scanningReceipt: _scanningReceipt,
                  onScanReceipt: () =>
                      _openScanReceiptSheet(accounts, categories),
                  onSend: () => _submitTyped(
                    snapshot,
                    transactions,
                    categories,
                    accounts,
                    budgetStatuses,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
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
    return ListView(
      padding: EdgeInsets.fromLTRB(20, topPad + 16, 20, 16),
      children: [
        Center(
          child: AnimatedBuilder(
            animation: _pulseCtrl,
            builder: (context, child) {
              final scale = 1.0 + (_pulseCtrl.value * 0.05);
              return Transform.scale(scale: scale, child: child);
            },
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E40AF), Color(0xFF06B6D4)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: colors.primaryAccent.withValues(alpha: 0.25),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(
                Icons.auto_awesome_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'What can I help with?',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
        ),
        const SizedBox(height: 14),

        // Soft live summary pill
        GlassCard(
          onTap: () => _openSnapshotSheet(snapshot, hideBalances),
          level: GlassSurfaceLevel.standard,
          borderRadius: VaultaRadii.pill,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _MiniStat(
                label: 'Income',
                value: hideBalances
                    ? Money.masked()
                    : Money.format(
                        snapshot.monthIncomeMinor,
                        trimTrailingZeroDecimals: true,
                      ),
                color: colors.income,
              ),
              _MiniStat(
                label: 'Spent',
                value: hideBalances
                    ? Money.masked()
                    : Money.format(
                        snapshot.monthExpenseMinor,
                        trimTrailingZeroDecimals: true,
                      ),
                color: colors.expense,
              ),
              _MiniStat(
                label: 'Budgets',
                value: '${snapshot.activeBudgetCount} active',
                color: colors.primaryAccent,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // 2x2 Soft Frosted Starter Cards
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _starterPrompts.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.25,
          ),
          itemBuilder: (context, i) {
            final item = _starterPrompts[i];
            return GlassCard(
              onTap: _loading
                  ? null
                  : () => _sendMessage(
                        snapshot: snapshot,
                        prompt: item.prompt,
                        transactions: transactions,
                        categories: categories,
                        accounts: accounts,
                        budgetStatuses: budgetStatuses,
                        displayLabel: item.title,
                      ),
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(item.icon, size: 21, color: colors.primaryAccent),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                              color: colors.textSecondary,
                            ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ],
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
    this.onRegenerate,
  });

  final AiChatMessage message;
  final List<CategoryEntity> categories;
  final bool animateIn;
  final bool showMetadata;
  final VoidCallback onLongPress;
  final VoidCallback onCopy;
  final VoidCallback onLogExpense;
  final VoidCallback? onRegenerate;

  List<CategoryEntity> _matchedCategories() {
    final lower = message.text.toLowerCase();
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

  bool _isEmptySpendState() {
    final lower = message.text.toLowerCase();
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
    final matchedCats = _matchedCategories();
    final showEmptyAction = _isEmptySpendState();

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
              text: message.text,
              animateIn: animateIn,
            ),

            // Rich Category Pill Tags when categories are listed
            if (matchedCats.isNotEmpty) ...[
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
                : _buildLine(lines[i], baseStyle),
          ),
      ],
    );
  }

  Widget _buildLine(String line, TextStyle? baseStyle) {
    final trimmed = line.trimLeft();
    final isBullet = trimmed.startsWith('- ') || trimmed.startsWith('* ');
    final cleanLine = isBullet ? trimmed.substring(2) : line;

    final spans = _parseBoldSpans(cleanLine, baseStyle);
    if (isBullet) {
      return Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('•  ', style: baseStyle?.copyWith(fontWeight: FontWeight.w800)),
            Expanded(child: SelectableText.rich(TextSpan(children: spans))),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: SelectableText.rich(TextSpan(children: spans)),
    );
  }

  List<TextSpan> _parseBoldSpans(String input, TextStyle? baseStyle) {
    final spans = <TextSpan>[];
    final regex = RegExp(r'\*\*(.+?)\*\*');
    var lastIndex = 0;
    for (final match in regex.allMatches(input)) {
      if (match.start > lastIndex) {
        spans.add(
          TextSpan(
            text: input.substring(lastIndex, match.start),
            style: baseStyle,
          ),
        );
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: baseStyle?.copyWith(fontWeight: FontWeight.w800),
        ),
      );
      lastIndex = match.end;
    }
    if (lastIndex < input.length) {
      spans.add(
        TextSpan(
          text: input.substring(lastIndex),
          style: baseStyle,
        ),
      );
    }
    return spans;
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
    final capsuleBg = isDark
        ? const Color(0xFF1E293B).withValues(alpha: 0.92)
        : Colors.white.withValues(alpha: 0.96);
    final capsuleBorder = isFocused
        ? colors.primaryAccent.withValues(alpha: 0.50)
        : (isDark
            ? Colors.white.withValues(alpha: 0.12)
            : const Color(0xFFE5E7EB));
    final sendBg = isDark ? colors.primaryAccent : const Color(0xFF111827);
    final iconColor = isDark
        ? Colors.white.withValues(alpha: 0.85)
        : const Color(0xFF374151);

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
          decoration: BoxDecoration(
            color: capsuleBg,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: capsuleBorder, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.06),
                blurRadius: 14,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Tooltip(
                message: 'Scan Receipt to Add Transaction',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: scanningReceipt ? null : onScanReceipt,
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Center(
                      child: scanningReceipt
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.primaryAccent,
                              ),
                            )
                          : Icon(
                              Icons.add_rounded,
                              size: 22,
                              color: iconColor,
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  textInputAction: TextInputAction.send,
                  minLines: 1,
                  maxLines: 4,
                  style: const TextStyle(fontSize: 15),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    filled: false,
                    hintText: 'Ask Vaulta AI',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                  ),
                  onSubmitted: (_) => onSend(),
                ),
              ),
              Tooltip(
                message: 'Scan Receipt',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: scanningReceipt ? null : onScanReceipt,
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: Center(
                      child: Icon(
                        Icons.document_scanner_outlined,
                        size: 19,
                        color: iconColor,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Material(
                color: sendBg,
                shape: const CircleBorder(),
                elevation: 0,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: loading ? null : onSend,
                  child: SizedBox(
                    width: 34,
                    height: 34,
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
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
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
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.textSecondary,
                fontSize: 10.5,
              ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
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


class _ReceiptScanningOverlay extends StatelessWidget {
  const _ReceiptScanningOverlay({
    required this.file,
    required this.pulseAnimation,
  });

  final File file;
  final Animation<double> pulseAnimation;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final borderCol = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : const Color(0xFFE5E7EB);

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
      child: Container(
        color: Colors.black.withValues(alpha: 0.36),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(28),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderCol),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: pulseAnimation,
                builder: (_, child) {
                  final scale = 0.96 + (0.06 * pulseAnimation.value);
                  return Transform.scale(scale: scale, child: child);
                },
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.file(
                        file,
                        width: 112,
                        height: 132,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Container(
                      width: 112,
                      height: 132,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: colors.primaryAccent.withValues(alpha: 0.22),
                        border: Border.all(
                          color: colors.primaryAccent,
                          width: 2,
                        ),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.document_scanner_rounded,
                          color: Colors.white,
                          size: 34,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Scanning Receipt with AI...',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 6),
              Text(
                'Extracting shop, items, category, date, time & total',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  minHeight: 5,
                  color: colors.primaryAccent,
                  backgroundColor: colors.primaryAccent.withValues(alpha: 0.14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
