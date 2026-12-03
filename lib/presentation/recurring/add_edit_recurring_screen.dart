import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/category_icons.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/recurring_rule.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';
import '../widgets/wheel_time_picker.dart';

enum ScheduleKind { expense, subscription, income }

class AddEditRecurringScreen extends ConsumerStatefulWidget {
  const AddEditRecurringScreen({
    super.key,
    this.existingRule,
    this.existingSalary,
  });

  final RecurringRuleEntity? existingRule;
  final SalaryScheduleEntity? existingSalary;

  @override
  ConsumerState<AddEditRecurringScreen> createState() =>
      _AddEditRecurringScreenState();
}

class _AddEditRecurringScreenState
    extends ConsumerState<AddEditRecurringScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountFocus = FocusNode();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _customDaysCtrl;

  late ScheduleKind _kind;
  late RecurrenceFrequency _frequency;
  late DateTime _startDate;
  TimeOfDay _reminderTime = const TimeOfDay(hour: 9, minute: 0);
  String? _accountId;
  String? _categoryId;
  bool _showMoreOptions = false;
  bool _autoCreateEnabled = false;
  bool _saving = false;

  bool get _isEdit =>
      widget.existingRule != null || widget.existingSalary != null;

  static const _subscriptionPresets = [
    ('Mobile Recharge', 28, 299),
    ('Netflix / OTT', 30, 499),
    ('WiFi / Broadband', 30, 799),
    ('Gym Membership', 30, 1500),
    ('Cloud Storage', 30, 199),
  ];

  static const _quickDays = [7, 14, 28, 30, 45, 90];

  @override
  void initState() {
    super.initState();
    final r = widget.existingRule;
    final s = widget.existingSalary;
    if (s != null) {
      _kind = ScheduleKind.income;
      _nameCtrl = TextEditingController(text: s.name);
      _amountCtrl = TextEditingController(
        text: (s.expectedAmountMinor / 100).toStringAsFixed(0),
      );
      _customDaysCtrl = TextEditingController(text: '28');
      _frequency = s.frequency;
      _startDate = s.nextDueDate;
      _accountId = s.accountId;
      _categoryId = s.categoryId;
    } else if (r != null) {
      _kind = r.type == RecurringRuleType.expectedIncome
          ? ScheduleKind.income
          : (r.frequency == RecurrenceFrequency.customDays
              ? ScheduleKind.subscription
              : ScheduleKind.expense);
      _nameCtrl = TextEditingController(text: r.name);
      _amountCtrl = TextEditingController(
        text: (r.amountMinor / 100).toStringAsFixed(0),
      );
      _customDaysCtrl = TextEditingController(
        text: '${r.intervalValue > 0 ? r.intervalValue : 28}',
      );
      _frequency = r.frequency;
      _startDate = r.nextDueDate;
      _accountId = r.accountId;
      _categoryId = r.categoryId;
      _autoCreateEnabled = r.autoCreateEnabled;
    } else {
      _kind = ScheduleKind.expense;
      _nameCtrl = TextEditingController();
      _amountCtrl = TextEditingController();
      _customDaysCtrl = TextEditingController(text: '28');
      _frequency = RecurrenceFrequency.monthly;
      _startDate = DateTime.now();
    }

    _nameCtrl.addListener(_onFieldChanged);
    _amountCtrl.addListener(_onFieldChanged);
    _customDaysCtrl.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onFieldChanged);
    _amountCtrl.removeListener(_onFieldChanged);
    _customDaysCtrl.removeListener(_onFieldChanged);
    _amountFocus.dispose();
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _customDaysCtrl.dispose();
    super.dispose();
  }

  String _previewAmount() {
    try {
      final minor = Money.parseToMinor(_amountCtrl.text.trim());
      return Money.format(minor);
    } catch (_) {
      return '₹0.00';
    }
  }

  String _frequencyText() {
    if (_frequency == RecurrenceFrequency.customDays) {
      final d = int.tryParse(_customDaysCtrl.text.trim()) ?? 28;
      return 'Every $d days';
    }
    switch (_frequency) {
      case RecurrenceFrequency.daily:
        return 'Daily';
      case RecurrenceFrequency.weekly:
        return 'Weekly';
      case RecurrenceFrequency.biWeekly:
        return 'Every 2 weeks';
      case RecurrenceFrequency.monthly:
        return 'Monthly';
      case RecurrenceFrequency.biMonthly:
        return 'Every 2 months';
      case RecurrenceFrequency.quarterly:
        return 'Quarterly';
      case RecurrenceFrequency.halfYearly:
        return 'Half-Yearly';
      case RecurrenceFrequency.yearly:
        return 'Yearly';
      case RecurrenceFrequency.customDays:
        return 'Custom Days';
    }
  }

  Future<void> _save(
    List<Account> accounts,
    List<CategoryEntity> categories,
  ) async {
    if (!_formKey.currentState!.validate() || accounts.isEmpty) return;
    setState(() => _saving = true);
    try {
      final amountMinor = Money.parseToMinor(_amountCtrl.text.trim());
      final accId = _accountId ?? accounts.first.id;
      final repo = ref.read(recurringRepositoryProvider);
      final isIncome = _kind == ScheduleKind.income;
      final catType = isIncome ? 'income' : 'expense';
      final matchingCats =
          categories.where((c) => c.type == catType).toList();
      final resolvedCatId =
          matchingCats.any((c) => c.id == _categoryId)
              ? _categoryId!
              : (matchingCats.isNotEmpty
                  ? matchingCats.first.id
                  : (isIncome ? 'cat_inc_salary' : 'cat_exp_bills'));
      final intervalValue = _frequency == RecurrenceFrequency.customDays
          ? (int.tryParse(_customDaysCtrl.text.trim()) ?? 28).clamp(1, 3650)
          : 1;

      if (widget.existingSalary != null) {
        await repo.updateSalarySchedule(
          id: widget.existingSalary!.id,
          name: _nameCtrl.text.trim(),
          expectedAmountMinor: amountMinor,
          accountId: accId,
          categoryId: resolvedCatId,
          frequency: _frequency,
          nextDueDate: _startDate,
        );
      } else if (widget.existingRule != null) {
        await repo.updateRule(
          id: widget.existingRule!.id,
          name: _nameCtrl.text.trim(),
          type: isIncome
              ? RecurringRuleType.expectedIncome
              : RecurringRuleType.expectedExpense,
          amountMinor: amountMinor,
          accountId: accId,
          categoryId: resolvedCatId,
          frequency: _frequency,
          intervalValue: intervalValue,
          nextDueDate: _startDate,
          autoCreateEnabled: _autoCreateEnabled,
        );
      } else {
        await repo.createRule(
          name: _nameCtrl.text.trim(),
          type: isIncome
              ? RecurringRuleType.expectedIncome
              : RecurringRuleType.expectedExpense,
          amountMinor: amountMinor,
          accountId: accId,
          categoryId: resolvedCatId,
          frequency: _frequency,
          intervalValue: intervalValue,
          startDate: _startDate,
          autoCreateEnabled: _autoCreateEnabled,
        );
      }

      // Schedule background notification reminder for the due date & selected time
      final notif = ref.read(notificationServiceProvider);
      await notif.requestPermission();
      final dueReminder = DateTime(
        _startDate.year,
        _startDate.month,
        _startDate.day,
        _reminderTime.hour,
        _reminderTime.minute,
      );
      await notif.scheduleReminder(
        id: (widget.existingRule?.id ??
                    widget.existingSalary?.id ??
                    _nameCtrl.text.trim())
                .hashCode &
            0x7fffffff,
        title: isIncome
            ? 'Expected Income: ${_nameCtrl.text.trim()}'
            : 'Upcoming Bill: ${_nameCtrl.text.trim()}',
        body: '${Money.format(amountMinor)} due today',
        scheduledAt: dueReminder,
      );

      if (mounted) {
        VaultaToast.success(
          context,
          _isEdit ? 'Schedule updated' : 'Schedule saved',
        );
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final colors = context.vaultaColors;
    final title = widget.existingSalary?.name ?? widget.existingRule?.name ?? '';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Schedule?'),
        content: Text('Permanently remove "$title"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    final repo = ref.read(recurringRepositoryProvider);
    if (widget.existingSalary != null) {
      await repo.deleteSalarySchedule(widget.existingSalary!.id);
    } else if (widget.existingRule != null) {
      await repo.deleteRule(widget.existingRule!.id);
    }
    if (mounted) {
      VaultaToast.info(context, 'Schedule deleted');
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final accounts = (ref.watch(accountsStreamProvider).value ??
            const <Account>[])
        .where((a) => !a.isArchived)
        .toList();
    final allCategories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final catType = _kind == ScheduleKind.income ? 'income' : 'expense';
    final filteredCats =
        allCategories.where((c) => c.type == catType).toList();
    final selectedCat = filteredCats
            .where((c) => c.id == _categoryId)
            .firstOrNull ??
        filteredCats.firstOrNull;
    final selectedAccount = accounts
            .where((a) => a.id == _accountId)
            .firstOrNull ??
        accounts.firstOrNull;

    final heroGradient = switch (_kind) {
      ScheduleKind.expense => [
          colors.heroGradientStart,
          colors.heroGradientMid,
          colors.expense,
        ],
      ScheduleKind.subscription => [
          const Color(0xFF4F46E5),
          const Color(0xFF7C3AED),
          const Color(0xFF9333EA),
        ],
      ScheduleKind.income => [
          const Color(0xFF059669),
          const Color(0xFF10B981),
          const Color(0xFF0D9488),
        ],
    };

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(_isEdit ? 'Edit Schedule' : 'New Schedule'),
          actions: [
            if (_isEdit)
              IconButton(
                tooltip: 'Delete Schedule',
                onPressed: _saving ? null : _delete,
                icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
              ),
          ],
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
            children: [
              // 1. Interactive Live-Preview Hero Header
              GestureDetector(
                onTap: () => _amountFocus.requestFocus(),
                child: GlassCard(
                  elevated: true,
                  borderRadius: VaultaRadii.featureCard,
                  padding: const EdgeInsets.all(22),
                  gradientColors: heroGradient,
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                            child: Text(
                              _kind == ScheduleKind.subscription
                                  ? 'SUBSCRIPTION'
                                  : (_kind == ScheduleKind.income
                                      ? 'INCOME / SALARY'
                                      : 'RECURRING EXPENSE'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                            child: Text(
                              _frequencyText(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text(
                        _previewAmount(),
                        style: Theme.of(context)
                            .textTheme
                            .headlineLarge
                            ?.copyWith(
                              color: Colors.white,
                              fontSize: 36,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _nameCtrl.text.trim().isEmpty
                            ? 'Tap here to enter amount'
                            : '${_nameCtrl.text.trim()} • Next ${DateFormat('dd MMM').format(_startDate)}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.86),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // 2. Horizontal Pill Type Selector (Expense / Subscription / Income)
              if (widget.existingSalary == null) ...[
                Text(
                  'Schedule Type',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _KindPill(
                        label: 'Expense',
                        icon: Icons.receipt_long_rounded,
                        selected: _kind == ScheduleKind.expense,
                        accent: colors.expense,
                        onTap: () =>
                            setState(() => _kind = ScheduleKind.expense),
                      ),
                      const SizedBox(width: 10),
                      _KindPill(
                        label: 'Subscription',
                        icon: Icons.subscriptions_rounded,
                        selected: _kind == ScheduleKind.subscription,
                        accent: const Color(0xFF7C3AED),
                        onTap: () {
                          setState(() {
                            _kind = ScheduleKind.subscription;
                            if (_frequency == RecurrenceFrequency.monthly) {
                              _frequency = RecurrenceFrequency.customDays;
                            }
                          });
                        },
                      ),
                      const SizedBox(width: 10),
                      _KindPill(
                        label: 'Income',
                        icon: Icons.payments_rounded,
                        selected: _kind == ScheduleKind.income,
                        accent: colors.income,
                        onTap: () =>
                            setState(() => _kind = ScheduleKind.income),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Quick Subscription Presets
              if (_kind == ScheduleKind.subscription && !_isEdit) ...[
                Text(
                  'Quick Presets',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final p in _subscriptionPresets) ...[
                        ActionChip(
                          avatar: const Icon(Icons.bolt_rounded, size: 16),
                          label: Text('${p.$1} (${p.$2}d)'),
                          onPressed: () {
                            setState(() {
                              _nameCtrl.text = p.$1;
                              _frequency = RecurrenceFrequency.customDays;
                              _customDaysCtrl.text = '${p.$2}';
                              _amountCtrl.text = '${p.$3}';
                            });
                          },
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // 3. Inset Grouped Inputs Card (Borderless filled inputs)
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: _kind == ScheduleKind.income
                            ? 'Income / Salary Name'
                            : (_kind == ScheduleKind.subscription
                                ? 'Subscription Name'
                                : 'Bill / Expense Name'),
                        hintText: _kind == ScheduleKind.subscription
                            ? 'e.g. Jio 28-Day Plan, Netflix'
                            : 'e.g. House Rent, Salary',
                        prefixIcon: const Icon(Icons.edit_note_rounded),
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _amountCtrl,
                      focusNode: _amountFocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Amount (INR)',
                        prefixText: '₹ ',
                        prefixIcon: Icon(Icons.currency_rupee_rounded),
                      ),
                      validator: (v) {
                        try {
                          final m = Money.parseToMinor(v ?? '');
                          if (m <= 0) return 'Enter amount > 0';
                          return null;
                        } catch (_) {
                          return 'Invalid amount';
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Repeat Cycle',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final f in const [
                            RecurrenceFrequency.monthly,
                            RecurrenceFrequency.customDays,
                            RecurrenceFrequency.weekly,
                            RecurrenceFrequency.daily,
                            RecurrenceFrequency.yearly,
                            RecurrenceFrequency.quarterly,
                          ]) ...[
                            ChoiceChip(
                              label: Text(
                                f == RecurrenceFrequency.customDays
                                    ? 'Custom Days'
                                    : f.name[0].toUpperCase() +
                                        f.name.substring(1),
                              ),
                              selected: _frequency == f,
                              onSelected: (_) => setState(() => _frequency = f),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                    if (_frequency == RecurrenceFrequency.customDays) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _customDaysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Repeat Every (Days)',
                          hintText: 'e.g. 28',
                          suffixText: 'days',
                          prefixIcon: Icon(Icons.repeat_rounded),
                        ),
                        validator: (v) {
                          final n = int.tryParse((v ?? '').trim());
                          if (n == null || n < 1 || n > 3650) {
                            return 'Enter 1–3650 days';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final d in _quickDays)
                            ActionChip(
                              label: Text('${d}d'),
                              onPressed: () =>
                                  setState(() => _customDaysCtrl.text = '$d'),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4. Date & Category Inset Grouped Rows
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        Icons.calendar_today_rounded,
                        color: colors.primaryAccent,
                      ),
                      title: const Text('Start / Next Due Date'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            DateFormat('dd MMM yyyy').format(_startDate),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: colors.primaryAccent,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.chevron_right_rounded),
                        ],
                      ),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _startDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setState(() => _startDate = picked);
                      },
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    ListTile(
                      leading: Icon(
                        selectedCat != null
                            ? categoryIconFor(selectedCat.icon)
                            : Icons.category_outlined,
                        color: selectedCat != null
                            ? Color(selectedCat.color)
                            : colors.primaryAccent,
                      ),
                      title: const Text('Category'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            selectedCat?.name ?? 'Select',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.chevron_right_rounded),
                        ],
                      ),
                      onTap: filteredCats.isEmpty
                          ? null
                          : () => _pickCategory(filteredCats),
                    ),
                    if (_kind != ScheduleKind.income) ...[
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      SwitchListTile(
                        secondary: Icon(
                          Icons.bolt_rounded,
                          color: _autoCreateEnabled
                              ? colors.primaryAccent
                              : colors.textSecondary,
                        ),
                        title: const Text('Auto-Debit on Due Date'),
                        subtitle: const Text(
                          'Automatically record transaction when due (ideal for Netflix, mobile plans)',
                        ),
                        value: _autoCreateEnabled,
                        onChanged: (v) =>
                            setState(() => _autoCreateEnabled = v),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 5. Progressive Disclosure ("More Options & Reminders")
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        Icons.tune_rounded,
                        color: colors.textSecondary,
                      ),
                      title: const Text('More Options & Reminder Time'),
                      subtitle: Text(
                        '${selectedAccount?.name ?? 'Default Wallet'} • Remind at ${_reminderTime.format(context)}',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      trailing: Icon(
                        _showMoreOptions
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                      ),
                      onTap: () => setState(
                        () => _showMoreOptions = !_showMoreOptions,
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: _showMoreOptions
                          ? Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                              child: Column(
                                children: [
                                  const Divider(height: 1),
                                  const SizedBox(height: 12),
                                  if (accounts.isNotEmpty)
                                    DropdownButtonFormField<String>(
                                      initialValue: selectedAccount?.id,
                                      decoration: const InputDecoration(
                                        labelText: 'Account / Wallet',
                                        prefixIcon: Icon(
                                          Icons.account_balance_wallet_outlined,
                                        ),
                                      ),
                                      items: [
                                        for (final a in accounts)
                                          DropdownMenuItem(
                                            value: a.id,
                                            child: Text(a.name),
                                          ),
                                      ],
                                      onChanged: (v) =>
                                          setState(() => _accountId = v),
                                    ),
                                  const SizedBox(height: 10),
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.notifications_active_outlined,
                                    ),
                                    title: const Text('Background Reminder Time'),
                                    trailing: FilledButton.tonal(
                                      onPressed: () async {
                                        final picked = await showWheelTimePicker(
                                          context: context,
                                          initialTime: _reminderTime,
                                          title: 'Reminder Time',
                                        );
                                        if (picked != null) {
                                          setState(
                                            () => _reminderTime = picked,
                                          );
                                        }
                                      },
                                      child: Text(_reminderTime.format(context)),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.primaryAccent,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  ),
                ),
                onPressed:
                    _saving ? null : () => _save(accounts, allCategories),
                child: Text(
                  _saving
                      ? 'Saving...'
                      : (_isEdit ? 'Update Schedule' : 'Save Schedule'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickCategory(List<CategoryEntity> cats) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
        child: GlassCard(
          elevated: true,
          borderRadius: VaultaRadii.sheet,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Select Category', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.45,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in cats)
                      ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Color(c.color).withValues(alpha: 0.18),
                          child: Icon(
                            categoryIconFor(c.icon),
                            color: Color(c.color),
                          ),
                        ),
                        title: Text(c.name),
                        onTap: () {
                          setState(() => _categoryId = c.id);
                          Navigator.pop(ctx);
                        },
                      ),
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

class _KindPill extends StatelessWidget {
  const _KindPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.16) : colors.surface,
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          border: Border.all(
            color: selected ? accent : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? accent : colors.textSecondary,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? accent : colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
