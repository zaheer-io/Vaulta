import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../data/database/app_database.dart' as db;
import '../../data/services/backup_service.dart';
import '../../data/services/currency_service.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/budget.dart';
import '../../domain/entities/user_profile.dart';
import '../auth/cloud_auth_screen.dart';
import '../navigation/vaulta_shell.dart';
import '../splash/splash_screen.dart';
import '../widgets/vaulta_logo.dart';
import '../widgets/vaulta_toast.dart';

enum _BudgetCycleMode { firstOfMonth, customPayday, flexible }

class _WalletTemplate {
  const _WalletTemplate({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.defaultName,
    required this.type,
    required this.icon,
    required this.badgeColor,
  });

  final String id;
  final String title;
  final String subtitle;
  final String defaultName;
  final AccountType type;
  final IconData icon;
  final Color badgeColor;
}

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const Color _bgMidnight = Color(0xFFF8FAFC);
  static const Color _cardSlate = Color(0xFFFFFFFF);
  static const Color _borderSubtle = Color(0xFFE2E8F0);
  static const Color _activeIndigo = Color(0xFF4F46E5);
  static const Color _gradStart = Color(0xFF2563EB);
  static const Color _gradEnd = Color(0xFF7C3AED);
  static const Color _textPrimary = Color(0xFF0F172A);
  static const Color _textSecondary = Color(0xFF64748B);
  static const MethodChannel _quickAddChannel = MethodChannel('vaulta/quick_add');

  static const List<_WalletTemplate> _walletTemplates = [
    _WalletTemplate(
      id: 'bank',
      title: 'Bank & UPI',
      subtitle: 'Primary checking, debit cards & instant transfers',
      defaultName: 'Primary Bank',
      type: AccountType.bank,
      icon: Icons.account_balance_rounded,
      badgeColor: Color(0xFF3B82F6),
    ),
    _WalletTemplate(
      id: 'cash',
      title: 'Physical Cash',
      subtitle: 'Notes and coins in your pocket',
      defaultName: 'Cash Wallet',
      type: AccountType.cash,
      icon: Icons.payments_rounded,
      badgeColor: Color(0xFF10B981),
    ),
    _WalletTemplate(
      id: 'card',
      title: 'Credit Card',
      subtitle: 'Track credit limits, bills & due dates',
      defaultName: 'Credit Card',
      type: AccountType.creditCard,
      icon: Icons.credit_card_rounded,
      badgeColor: Color(0xFFF59E0B),
    ),
    _WalletTemplate(
      id: 'digital',
      title: 'Digital Wallet / Savings',
      subtitle: 'Emergency fund or secondary wallets',
      defaultName: 'Savings Vault',
      type: AccountType.other,
      icon: Icons.savings_rounded,
      badgeColor: Color(0xFF8B5CF6),
    ),
  ];

  static const List<int> _avatarAccents = [
    0xFF3B82F6,
    0xFF6366F1,
    0xFF10B981,
    0xFFF59E0B,
    0xFFEC4899,
  ];

  // 0 = Welcome Hub, 1..5 = Setup Steps
  int _step = 0;
  bool _forward = true;
  bool _busy = false;

  // Step 1: Identity & Currency
  final _nameCtrl = TextEditingController();
  final int _avatarIndex = 0;
  late String _currencyCode;
  bool _privacyOnLaunch = false;

  // Step 2: Wallets
  final Set<String> _selectedWalletIds = {'bank', 'cash'};
  final Map<String, TextEditingController> _walletBalanceCtrls = {};

  // Step 3: Budget Cycle
  _BudgetCycleMode _cycleMode = _BudgetCycleMode.firstOfMonth;
  int _payday = 1;
  final _budgetCtrl = TextEditingController();

  // Step 4: Smart Features
  bool _aiScannerEnabled = true;
  bool _dailyReminderEnabled = false;
  TimeOfDay _reminderTime = const TimeOfDay(hour: 21, minute: 0);

  // Step 5: Widget Pin
  bool _widgetPinRequested = false;

  @override
  void initState() {
    super.initState();
    _currencyCode = 'INR';
    for (final t in _walletTemplates) {
      _walletBalanceCtrls[t.id] = TextEditingController();
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _budgetCtrl.dispose();
    for (final c in _walletBalanceCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _haptic() {
    if (MediaQuery.maybeDisableAnimationsOf(context) != true) {
      HapticFeedback.lightImpact();
    }
  }

  void _goToStep(int next) {
    _haptic();
    FocusScope.of(context).unfocus();
    setState(() {
      _forward = next >= _step;
      _step = next.clamp(0, 5);
    });
  }

  Future<void> _openRestoreOptions() async {
    _haptic();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black87,
      builder: (ctx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          decoration: BoxDecoration(
            color: _cardSlate,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: _borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: _textSecondary.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Text(
                'Restore Your Vault',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Choose how you want to bring back your existing accounts and history.',
                style: TextStyle(color: _textSecondary, fontSize: 13.5),
              ),
              const SizedBox(height: 16),
              _OnboardingActionTile(
                icon: Icons.cloud_sync_rounded,
                badgeColor: _gradStart,
                title: 'Sign in with Cloud Sync',
                subtitle: 'Restore encrypted data from your Google/Cloud account',
                onTap: () async {
                  Navigator.pop(ctx);
                  final signedIn = await Navigator.of(context).push<bool>(
                    VaultaPageRoute(builder: (_) => const CloudAuthScreen()),
                  );
                  if (!mounted) return;
                  final isAuthed = signedIn == true ||
                      ref.read(cloudAuthServiceProvider).currentUser != null;
                  if (isAuthed) {
                    await ref
                        .read(onboardingCompletedProvider.notifier)
                        .markCompleted();
                    if (!mounted) return;
                    Navigator.of(context).pushAndRemoveUntil(
                      FadePageRoute<void>(page: const VaultaShell()),
                      (_) => false,
                    );
                  }
                },
              ),
              const SizedBox(height: 10),
              _OnboardingActionTile(
                icon: Icons.folder_zip_rounded,
                badgeColor: _gradEnd,
                title: 'Restore Local ZIP Backup',
                subtitle: 'Pick a Vaulta .zip archive from device storage',
                onTap: () {
                  Navigator.pop(ctx);
                  _restoreLocalZipBackup();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _restoreLocalZipBackup() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (picked.isEmpty || picked.first.path == null) {
        return;
      }
      final zipFile = File(picked.first.path!);
      final docsDir = await getApplicationDocumentsDirectory();
      final dbFile = File(p.join(docsDir.path, 'vaulta.sqlite'));
      final receiptsDir = Directory(p.join(docsDir.path, 'receipts'));

      await BackupService.restoreBackup(
        zipFile: zipFile,
        destinationDbFile: dbFile,
        destinationReceiptsDir: receiptsDir,
        maxSupportedSchemaVersion: 10,
      );
      await ref.read(onboardingCompletedProvider.notifier).markCompleted();
      if (mounted) {
        VaultaToast.success(context, 'Backup restored successfully!');
        Navigator.of(context).pushAndRemoveUntil(
          FadePageRoute<void>(page: const VaultaShell()),
          (_) => false,
        );
      }
    } catch (e) {
      if (mounted) {
        VaultaToast.error(context, 'Restore failed: $e');
      }
    }
  }

  Future<void> _openCurrencyPicker() async {
    _haptic();
    final searchCtrl = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black87,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = CurrencyService.supported.where((c) {
            if (q.isEmpty) return true;
            return c.code.toLowerCase().contains(q) ||
                c.name.toLowerCase().contains(q) ||
                c.symbol.toLowerCase().contains(q);
          }).toList();

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                14,
                0,
                14,
                MediaQuery.of(ctx).viewInsets.bottom + 14,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.72,
                ),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                  decoration: BoxDecoration(
                    color: _cardSlate,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: _borderSubtle),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: _textSecondary.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      TextField(
                        controller: searchCtrl,
                        style: const TextStyle(color: _textPrimary),
                        onChanged: (_) => setSheetState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Search currency (INR, USD, EUR...)',
                          hintStyle: const TextStyle(color: _textSecondary),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: _textSecondary,
                          ),
                          filled: true,
                          fillColor: _bgMidnight,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: _borderSubtle),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: _borderSubtle),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final c = filtered[i];
                            final selected = c.code == _currencyCode;
                            return InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                setState(() => _currencyCode = c.code);
                                Navigator.pop(ctx);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? _activeIndigo.withValues(alpha: 0.14)
                                      : _bgMidnight,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: selected
                                        ? _activeIndigo
                                        : _borderSubtle,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? _activeIndigo
                                            : _cardSlate,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        c.symbol,
                                        style: const TextStyle(
                                          color: _textPrimary,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            c.name,
                                            style: const TextStyle(
                                              color: _textPrimary,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            c.code,
                                            style: const TextStyle(
                                              color: _textSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (selected)
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        color: _activeIndigo,
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    Future<void>.delayed(
      const Duration(milliseconds: 400),
      searchCtrl.dispose,
    );
  }

  Future<void> _requestPinWidget() async {
    _haptic();
    try {
      final supported = await _quickAddChannel
          .invokeMethod<bool>('requestPinQuickAddWidget');
      if (!mounted) return;
      setState(() => _widgetPinRequested = true);
      if (supported == true) {
        VaultaToast.success(context, 'Widget pin prompt opened!');
      } else {
        VaultaToast.info(
          context,
          'Long-press your home screen → Widgets → Vaulta to add.',
        );
      }
    } catch (_) {
      if (mounted) {
        VaultaToast.info(
          context,
          'Long-press your home screen → Widgets → Vaulta to add.',
        );
      }
    }
  }

  Future<void> _finishOnboarding({String? initialQuickAction}) async {
    if (_busy) return;
    _haptic();
    setState(() => _busy = true);
    try {
      final displayName = _nameCtrl.text.trim().isEmpty
          ? 'Vaulta User'
          : _nameCtrl.text.trim();
      final accentColor = _avatarAccents[_avatarIndex % _avatarAccents.length];

      await ref.read(userProfileProvider.notifier).updateProfile(
            UserProfile(
              displayName: displayName,
              tagline: 'Personal Finance',
              avatarColor: accentColor,
              avatarIconIndex: _avatarIndex,
            ),
          );
      await ref
          .read(defaultCurrencyProvider.notifier)
          .setCurrency(_currencyCode);
      ref.read(privacyHideBalancesProvider.notifier).set(_privacyOnLaunch);

      // Persist AI scanner & daily reminder preferences in appSettings.
      final database = ref.read(appDatabaseProvider);
      await database.into(database.appSettings).insertOnConflictUpdate(
            db.AppSettingsCompanion.insert(
              key: 'ai_scanner_enabled',
              value: _aiScannerEnabled.toString(),
              updatedAt: DateTime.now(),
            ),
          );
      await database.into(database.appSettings).insertOnConflictUpdate(
            db.AppSettingsCompanion.insert(
              key: 'budget_cycle_payday',
              value: _cycleMode == _BudgetCycleMode.customPayday
                  ? '$_payday'
                  : (_cycleMode == _BudgetCycleMode.flexible ? 'flex' : '1'),
              updatedAt: DateTime.now(),
            ),
          );

      // Create selected wallets if none exist yet.
      final existingAccounts =
          ref.read(accountsStreamProvider).value ?? const [];
      if (existingAccounts.isEmpty && _selectedWalletIds.isNotEmpty) {
        final walletRepo = ref.read(walletRepositoryProvider);
        for (final tmpl in _walletTemplates) {
          if (!_selectedWalletIds.contains(tmpl.id)) continue;
          final rawBal = _walletBalanceCtrls[tmpl.id]?.text.trim() ?? '';
          var minor = 0;
          if (rawBal.isNotEmpty) {
            try {
              minor = Money.parseToMinor(rawBal);
            } catch (_) {
              minor = 0;
            }
          }
          await walletRepo.createAccount(
            name: tmpl.defaultName,
            type: tmpl.type,
            openingBalanceMinor: minor,
            currencyCode: _currencyCode,
            colorValue: tmpl.badgeColor.toARGB32(),
          );
        }
      }

      // Create optional monthly budget if entered.
      final rawBudget = _budgetCtrl.text.trim();
      if (rawBudget.isNotEmpty) {
        try {
          final budgetMinor = Money.parseToMinor(rawBudget);
          if (budgetMinor > 0) {
            final cycle = _computeCycleRange();
            await ref.read(budgetRepositoryProvider).createBudget(
                  name: 'Monthly Budget',
                  budgetType: BudgetType.monthlyOverall,
                  amountMinor: budgetMinor,
                  startDate: cycle.$1,
                );
          }
        } catch (_) {}
      }

      // Schedule daily reminder nudge if enabled.
      if (_dailyReminderEnabled) {
        try {
          final notif = ref.read(notificationServiceProvider);
          await notif.requestPermission();
          final now = DateTime.now();
          var target = DateTime(
            now.year,
            now.month,
            now.day,
            _reminderTime.hour,
            _reminderTime.minute,
          );
          if (target.isBefore(now)) {
            target = target.add(const Duration(days: 1));
          }
          await notif.scheduleReminder(
            id: 90421,
            title: 'Evening Vaulta Check-In',
            body: 'Take 10 seconds to log any cash or UPI spends today.',
            scheduledAt: target,
          );
        } catch (_) {}
      }

      await ref.read(onboardingCompletedProvider.notifier).markCompleted();

      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          FadePageRoute<void>(
            page: VaultaShell(initialQuickAction: initialQuickAction),
          ),
          (_) => false,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  (DateTime, DateTime, int) _computeCycleRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_cycleMode == _BudgetCycleMode.flexible) {
      final end = today.add(const Duration(days: 29));
      return (today, end, 30);
    }
    final anchorDay =
        _cycleMode == _BudgetCycleMode.firstOfMonth ? 1 : _payday.clamp(1, 28);
    var start = DateTime(now.year, now.month, anchorDay);
    if (start.isAfter(today)) {
      start = DateTime(now.year, now.month - 1, anchorDay);
    }
    final nextStart = DateTime(start.year, start.month + 1, anchorDay);
    final end = nextStart.subtract(const Duration(days: 1));
    final daysLeft = end.difference(today).inDays + 1;
    return (start, end, daysLeft.clamp(1, 31));
  }

  @override
  Widget build(BuildContext context) {
    final curInfo = CurrencyService.infoFor(_currencyCode);

    return Theme(
      data: Theme.of(context).copyWith(
        brightness: Brightness.light,
        scaffoldBackgroundColor: _bgMidnight,
      ),
      child: Scaffold(
        backgroundColor: _bgMidnight,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: Column(
            children: [
              if (_step > 0) _buildTopBar(),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) {
                    final offset = Tween<Offset>(
                      begin: Offset(_forward ? 0.14 : -0.14, 0),
                      end: Offset.zero,
                    ).animate(anim);
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(position: offset, child: child),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(_step),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
                      child: switch (_step) {
                        0 => _buildWelcomeHub(),
                        1 => _buildStep1Identity(curInfo),
                        2 => _buildStep2Wallets(curInfo),
                        3 => _buildStep3BudgetCycle(curInfo),
                        4 => _buildStep4SmartFeatures(),
                        _ => _buildStep5Ready(),
                      },
                    ),
                  ),
                ),
              ),
              _buildBottomBar(curInfo),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final canSkip = _step == 2 || _step == 3 || _step == 4;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 4),
      child: Row(
        children: [
          IconButton(
            onPressed: _busy ? null : () => _goToStep(_step - 1),
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: _textPrimary,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Step $_step of 5',
                  style: const TextStyle(
                    color: _textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (var i = 1; i <= 5; i++) ...[
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          height: 4,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(100),
                            gradient: i <= _step
                                ? const LinearGradient(
                                    colors: [_gradStart, _gradEnd],
                                  )
                                : null,
                            color: i <= _step ? null : _borderSubtle,
                          ),
                        ),
                      ),
                      if (i < 5) const SizedBox(width: 6),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (canSkip)
            TextButton(
              onPressed: _busy ? null : () => _goToStep(_step + 1),
              child: const Text(
                'Skip',
                style: TextStyle(
                  color: _textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else
            const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _buildWelcomeHub() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 28),
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    _gradStart.withValues(alpha: 0.34),
                    _gradEnd.withValues(alpha: 0.14),
                    _bgMidnight.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: _cardSlate,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: _activeIndigo.withValues(alpha: 0.55),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _gradStart.withValues(alpha: 0.30),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(16),
              child: const VaultaLogo(size: 64),
            ),
          ],
        ),
        const SizedBox(height: 28),
        const Text(
          'Smart tracking.\nZero clutter.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _textPrimary,
            fontSize: 30,
            height: 1.15,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Set up your personal wallet in under 60 seconds. Fast offline entry, smart AI receipt scanning, and optional cloud backup.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _textSecondary,
            fontSize: 15,
            height: 1.48,
          ),
        ),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardSlate,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _borderSubtle),
          ),
          child: const Column(
            children: [
              _WelcomeFeatureRow(
                icon: Icons.bolt_rounded,
                color: _gradStart,
                text: 'Offline-first SQLite speed — works anywhere',
              ),
              SizedBox(height: 12),
              _WelcomeFeatureRow(
                icon: Icons.document_scanner_rounded,
                color: _gradEnd,
                text: 'AI receipt & text scanner with split tracking',
              ),
              SizedBox(height: 12),
              _WelcomeFeatureRow(
                icon: Icons.lock_outline_rounded,
                color: Color(0xFF10B981),
                text: 'Encrypted on device with optional cloud sync',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep1Identity(CurrencyInfo curInfo) {
    final name = _nameCtrl.text.trim();
    final initials = name.isEmpty
        ? 'VU'
        : name
            .split(RegExp(r'\s+'))
            .where((e) => e.isNotEmpty)
            .take(2)
            .map((e) => e[0].toUpperCase())
            .join();
    final avatarColor = Color(_avatarAccents[_avatarIndex]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'What should we call you?',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 27,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Personalize your dashboard and default currency.',
          style: TextStyle(color: _textSecondary, fontSize: 14.5),
        ),
        const SizedBox(height: 22),

        // Display name card + quick badge picker
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardSlate,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: avatarColor,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initials,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      style: const TextStyle(
                        color: _textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Your Display Name',
                        hintStyle: const TextStyle(color: _textSecondary),
                        filled: true,
                        fillColor: _bgMidnight,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: _borderSubtle),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: _borderSubtle),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: _activeIndigo,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Primary Currency Selector Card
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _openCurrencyPicker,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _cardSlate,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _borderSubtle),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _activeIndigo.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    curInfo.symbol,
                    style: const TextStyle(
                      color: _textPrimary,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Primary Currency',
                        style: TextStyle(
                          color: _textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${curInfo.symbol} ${curInfo.name} (${curInfo.code})',
                        style: const TextStyle(
                          color: _textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: _textSecondary,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Privacy Mode on Launch toggle pill
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            _haptic();
            setState(() => _privacyOnLaunch = !_privacyOnLaunch);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: _privacyOnLaunch
                  ? _activeIndigo.withValues(alpha: 0.12)
                  : _cardSlate,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _privacyOnLaunch ? _activeIndigo : _borderSubtle,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _privacyOnLaunch
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_outlined,
                  color: _privacyOnLaunch ? _gradStart : _textSecondary,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Privacy Mode on Launch',
                        style: TextStyle(
                          color: _textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Blur balances until tapped — great in public',
                        style: TextStyle(color: _textSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: _privacyOnLaunch,
                  activeTrackColor: _gradStart,
                  onChanged: (v) => setState(() => _privacyOnLaunch = v),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStep2Wallets(CurrencyInfo curInfo) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Where does your money live?',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 27,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Select the accounts you use daily. You can add opening balances now or later.',
          style: TextStyle(color: _textSecondary, fontSize: 14.5),
        ),
        const SizedBox(height: 20),
        for (final tmpl in _walletTemplates) ...[
          _buildWalletTemplateCard(tmpl, curInfo),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildWalletTemplateCard(_WalletTemplate tmpl, CurrencyInfo curInfo) {
    final selected = _selectedWalletIds.contains(tmpl.id);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? _activeIndigo.withValues(alpha: 0.12) : _cardSlate,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: selected ? _activeIndigo : _borderSubtle,
          width: selected ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              _haptic();
              setState(() {
                if (selected) {
                  _selectedWalletIds.remove(tmpl.id);
                } else {
                  _selectedWalletIds.add(tmpl.id);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: tmpl.badgeColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(tmpl.icon, color: tmpl.badgeColor, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tmpl.title,
                          style: const TextStyle(
                            color: _textPrimary,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tmpl.subtitle,
                          style: const TextStyle(
                            color: _textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedScale(
                    duration: const Duration(milliseconds: 180),
                    scale: selected ? 1.0 : 0.85,
                    child: Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: selected ? _activeIndigo : _textSecondary,
                      size: 24,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: selected
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(15, 0, 15, 14),
                    child: TextField(
                      controller: _walletBalanceCtrls[tmpl.id],
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                        color: _textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Enter opening balance (required)',
                        hintStyle: const TextStyle(
                          color: _textSecondary,
                          fontSize: 13,
                        ),
                        prefixText: '${curInfo.symbol} ',
                        prefixStyle: const TextStyle(
                          color: _textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                        filled: true,
                        fillColor: _bgMidnight,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: _borderSubtle),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: _borderSubtle),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3BudgetCycle(CurrencyInfo curInfo) {
    final cycle = _computeCycleRange();
    final fmt = DateFormat('MMM d');
    final rangeStr = '${fmt.format(cycle.$1)} – ${fmt.format(cycle.$2)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Set your monthly rhythm',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 27,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose when your financial month resets and set an optional monthly spend target.',
          style: TextStyle(color: _textSecondary, fontSize: 14.5),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildCycleChip('1st of Month', _BudgetCycleMode.firstOfMonth),
            _buildCycleChip('Custom Payday', _BudgetCycleMode.customPayday),
            _buildCycleChip('Flexible / Freelance', _BudgetCycleMode.flexible),
          ],
        ),
        if (_cycleMode == _BudgetCycleMode.customPayday) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _cardSlate,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _borderSubtle),
            ),
            child: Row(
              children: [
                const Text(
                  'Payday Reset Day',
                  style: TextStyle(
                    color: _textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                for (final d in const [5, 10, 15, 25]) ...[
                  GestureDetector(
                    onTap: () {
                      _haptic();
                      setState(() => _payday = d);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _payday == d ? _activeIndigo : _bgMidnight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${d}th',
                        style: TextStyle(
                          color: _payday == d ? _textPrimary : _textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),

        // Live Cycle Preview Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                _gradStart.withValues(alpha: 0.18),
                _gradEnd.withValues(alpha: 0.14),
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _activeIndigo.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              const Icon(Icons.calendar_month_rounded, color: _gradStart),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Current Cycle: $rangeStr • ${cycle.$3} days left',
                  style: const TextStyle(
                    color: _textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Optional Monthly Budget Input
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardSlate,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Monthly Spend Target (Optional)',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Powers Vaulta\'s budget progress bar on your home screen & widget.',
                style: TextStyle(color: _textSecondary, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _budgetCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(
                  color: _textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
                decoration: InputDecoration(
                  hintText: '0 (Skip for now)',
                  hintStyle: const TextStyle(
                    color: _textSecondary,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                  prefixText: '${curInfo.symbol} ',
                  prefixStyle: const TextStyle(
                    color: _gradStart,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                  filled: true,
                  fillColor: _bgMidnight,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: _borderSubtle),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: _borderSubtle),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCycleChip(String label, _BudgetCycleMode mode) {
    final selected = _cycleMode == mode;
    return GestureDetector(
      onTap: () {
        _haptic();
        setState(() {
          _cycleMode = mode;
          if (mode == _BudgetCycleMode.customPayday && _payday == 1) {
            _payday = 5;
          }
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? _activeIndigo.withValues(alpha: 0.16) : _cardSlate,
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          border: Border.all(
            color: selected ? _activeIndigo : _borderSubtle,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? _textPrimary : _textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildStep4SmartFeatures() {
    final cloudUser = ref.watch(cloudUserStreamProvider).value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Power up your workflow',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 27,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose how Vaulta helps you log faster and keep data safe.',
          style: TextStyle(color: _textSecondary, fontSize: 14.5),
        ),
        const SizedBox(height: 20),

        // 1. AI Receipt & Text Scanner
        _buildFeatureToggleCard(
          icon: Icons.document_scanner_rounded,
          iconColor: _gradEnd,
          title: 'AI Receipt & Text Scanner',
          subtitle: 'Snap bills or paste SMS/text to auto-fill expenses',
          value: _aiScannerEnabled,
          onChanged: (v) => setState(() => _aiScannerEnabled = v),
        ),
        const SizedBox(height: 12),

        // 2. Cloud Sync & Auto-Backup
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cloudUser != null
                ? _activeIndigo.withValues(alpha: 0.12)
                : _cardSlate,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: cloudUser != null ? _activeIndigo : _borderSubtle,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _gradStart.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.cloud_done_rounded,
                  color: _gradStart,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Cloud Sync & Auto-Backup',
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      cloudUser != null
                          ? 'Connected as ${cloudUser.email ?? 'Vaulta Cloud'}'
                          : 'Sign in with Google to sync across devices securely',
                      style: const TextStyle(
                        color: _textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _textPrimary,
                  side: const BorderSide(color: _activeIndigo),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  ),
                ),
                onPressed: () => Navigator.of(context).push(
                  VaultaPageRoute(builder: (_) => const CloudAuthScreen()),
                ),
                child: Text(cloudUser != null ? 'Connected' : 'Connect'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Daily Reminder Nudge
        _buildFeatureToggleCard(
          icon: Icons.notifications_active_rounded,
          iconColor: const Color(0xFFF59E0B),
          title: 'Daily Reminder Nudge',
          subtitle: 'A gentle evening ping to log unrecorded cash spends',
          value: _dailyReminderEnabled,
          onChanged: (v) => setState(() => _dailyReminderEnabled = v),
          footer: _dailyReminderEnabled
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: _reminderTime,
                      );
                      if (picked != null) {
                        setState(() => _reminderTime = picked);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _bgMidnight,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _borderSubtle),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.schedule_rounded,
                            size: 18,
                            color: _gradStart,
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Reminder time:',
                            style: TextStyle(
                              color: _textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _reminderTime.format(context),
                            style: const TextStyle(
                              color: _textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : null,
        ),
      ],
    );
  }

  Widget _buildFeatureToggleCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    Widget? footer,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: value ? _activeIndigo.withValues(alpha: 0.12) : _cardSlate,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: value ? _activeIndigo : _borderSubtle),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: _textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: _textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: value,
                activeTrackColor: _gradStart,
                onChanged: (v) {
                  _haptic();
                  onChanged(v);
                },
              ),
            ],
          ),
          ?footer,
        ],
      ),
    );
  }

  Widget _buildStep5Ready() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Your Vaulta is ready!',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Log expenses in one tap right from your phone\'s home screen.',
          style: TextStyle(color: _textSecondary, fontSize: 14.5),
        ),
        const SizedBox(height: 22),

        // Interactive Quick Add Widget Preview Showcase
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardSlate,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: _activeIndigo.withValues(alpha: 0.55),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: _gradEnd.withValues(alpha: 0.18),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const VaultaLogo(size: 20),
                  const SizedBox(width: 8),
                  const Text(
                    'Vaulta Quick Add Widget',
                    style: TextStyle(
                      color: _textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _bgMidnight,
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      border: Border.all(color: _borderSubtle),
                    ),
                    child: const Text(
                      'HOME SCREEN',
                      style: TextStyle(
                        color: _textSecondary,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Row(
                children: [
                  Expanded(
                    child: _WidgetPreviewTile(
                      label: '− Expense',
                      color: Color(0xFFBD4B5C),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: _WidgetPreviewTile(
                      label: '+ Income',
                      color: Color(0xFF29897C),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Row(
                children: [
                  Expanded(
                    child: _WidgetPreviewTile(
                      label: '⇄ Move',
                      color: Color(0xFF3B52A3),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: _WidgetPreviewTile(
                      label: '✦ AI Assistant',
                      color: Color(0xFF7C3AED),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _textPrimary,
                  backgroundColor: _bgMidnight,
                  side: const BorderSide(color: _activeIndigo),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  ),
                ),
                onPressed: _requestPinWidget,
                icon: Icon(
                  _widgetPinRequested
                      ? Icons.check_circle_rounded
                      : Icons.push_pin_rounded,
                  size: 18,
                  color: _gradStart,
                ),
                label: Text(
                  _widgetPinRequested
                      ? 'Widget Pin Requested'
                      : 'Pin Widget to Home Screen',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar(CurrencyInfo curInfo) {
    if (_step == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _GradientPillButton(
              label: 'Start Quick Setup →',
              busy: _busy,
              onTap: () => _goToStep(1),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : _openRestoreOptions,
              child: const Text(
                'Restore ZIP / Cloud Backup',
                style: TextStyle(
                  color: _textSecondary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_step == 5) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _GradientPillButton(
              label: 'Log My First Expense',
              busy: _busy,
              onTap: () => _finishOnboarding(initialQuickAction: 'expense'),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _busy ? null : () => _finishOnboarding(),
              child: const Text(
                'Go to Dashboard',
                style: TextStyle(
                  color: _textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    bool walletsValid = true;
    if (_step == 2 && _selectedWalletIds.isNotEmpty) {
      for (final id in _selectedWalletIds) {
        final raw = _walletBalanceCtrls[id]?.text.trim() ?? '';
        if (raw.isEmpty || double.tryParse(raw) == null) {
          walletsValid = false;
          break;
        }
      }
    }
    final bool disabled =
        (_step == 1 && _nameCtrl.text.trim().isEmpty) ||
        (_step == 2 && !walletsValid);
    final String ctaLabel;
    if (_step == 2) {
      final n = _selectedWalletIds.length;
      ctaLabel = n == 0
          ? 'Skip for now'
          : 'Create $n Wallet${n == 1 ? '' : 's'} →';
    } else {
      ctaLabel = 'Continue';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
      child: _GradientPillButton(
        label: ctaLabel,
        busy: _busy,
        disabled: disabled,
        onTap: () => _goToStep(_step + 1),
      ),
    );
  }
}

class _GradientPillButton extends StatelessWidget {
  const _GradientPillButton({
    required this.label,
    required this.onTap,
    this.busy = false,
    this.disabled = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool busy;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final active = !busy && !disabled;
    return Opacity(
      opacity: active ? 1.0 : 0.45,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          gradient: const LinearGradient(
            colors: [Color(0xFF3B82F6), Color(0xFF8B5CF6)],
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(VaultaRadii.pill),
            onTap: active ? onTap : null,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              alignment: Alignment.center,
              child: Text(
                busy ? 'Setting up...' : label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomeFeatureRow extends StatelessWidget {
  const _WelcomeFeatureRow({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _OnboardingActionTile extends StatelessWidget {
  const _OnboardingActionTile({
    required this.icon,
    required this.badgeColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color badgeColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: badgeColor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: Color(0xFF64748B),
            ),
          ],
        ),
      ),
    );
  }
}

class _WidgetPreviewTile extends StatelessWidget {
  const _WidgetPreviewTile({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.65)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
