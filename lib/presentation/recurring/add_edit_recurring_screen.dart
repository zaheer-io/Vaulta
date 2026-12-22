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
import '../widgets/segmented_pill_track.dart';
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
  static const _royalBlue = Color(0xFF2563EB);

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

  static const _cycleOptions = [
    (RecurrenceFrequency.monthly, 'Monthly'),
    (RecurrenceFrequency.customDays, 'Custom Days'),
    (RecurrenceFrequency.weekly, 'Weekly'),
    (RecurrenceFrequency.daily, 'Daily'),
    (RecurrenceFrequency.quarterly, 'Quarterly'),
    (RecurrenceFrequency.yearly, 'Yearly'),
  ];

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
      final amountMinor = Money.toBaseMinor(
        Money.parseToMinor(_amountCtrl.text.trim()),
      );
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

    final heroGradient = _kind == ScheduleKind.income
        ? const [Color(0xFF059669), Color(0xFF10B981)]
        : [colors.heroGradientMid, colors.heroGradientEnd];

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
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                // 1. Sliding Segmented Schedule Type Selector
                if (widget.existingSalary == null) ...[
                  SegmentedPillTrack<ScheduleKind>(
                    values: ScheduleKind.values,
                    selected: _kind,
                    labelOf: (k) {
                      switch (k) {
                        case ScheduleKind.expense:
                          return 'Bill / Expense';
                        case ScheduleKind.subscription:
                          return 'Subscription';
                        case ScheduleKind.income:
                          return 'Income';
                      }
                    },
                    onChanged: (k) {
                      setState(() {
                        _kind = k;
                        if (k == ScheduleKind.subscription &&
                            _frequency == RecurrenceFrequency.monthly) {
                          _frequency = RecurrenceFrequency.customDays;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                ],

                // 2. Interactive Hero Card with Direct Amount Input
                GestureDetector(
                  onTap: () => _amountFocus.requestFocus(),
                  child: GlassCard(
                    elevated: true,
                    borderRadius: VaultaRadii.featureCard,
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
                    gradientColors: heroGradient,
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _kind == ScheduleKind.subscription
                                  ? 'SUBSCRIPTION'
                                  : (_kind == ScheduleKind.income
                                      ? 'EXPECTED INCOME'
                                      : 'RECURRING BILL'),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.9,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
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
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              '${Money.displaySymbol} ',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.92),
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            IntrinsicWidth(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: 44),
                                child: TextFormField(
                                  controller: _amountCtrl,
                                  focusNode: _amountFocus,
                                  textAlign: TextAlign.center,
                                  cursorColor: Colors.white,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 38,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                  decoration: InputDecoration(
                                    hintText: '0',
                                    hintStyle: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.48),
                                      fontSize: 38,
                                      fontWeight: FontWeight.w800,
                                    ),
                                    filled: false,
                                    isDense: true,
                                    contentPadding: EdgeInsets.zero,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    errorBorder: InputBorder.none,
                                    focusedErrorBorder: InputBorder.none,
                                    errorStyle: const TextStyle(
                                      color: Color(0xFFFFE4E6),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  validator: (v) {
                                    try {
                                      final m = Money.parseToMinor(v ?? '');
                                      if (m <= 0) return 'Enter > 0';
                                      return null;
                                    } catch (_) {
                                      return 'Invalid';
                                    }
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _nameCtrl.text.trim().isEmpty
                              ? 'Tap ₹ 0 above to enter amount'
                              : '${_nameCtrl.text.trim()} • Due ${DateFormat('dd MMM yyyy').format(_startDate)}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Quick Subscription Presets
                if (_kind == ScheduleKind.subscription && !_isEdit) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final p in _subscriptionPresets) ...[
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _nameCtrl.text = p.$1;
                                _frequency = RecurrenceFrequency.customDays;
                                _customDaysCtrl.text = '${p.$2}';
                                _amountCtrl.text = '${p.$3}';
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius:
                                    BorderRadius.circular(VaultaRadii.pill),
                                border: Border.all(color: colors.glassBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.bolt_rounded,
                                    size: 15,
                                    color: _royalBlue,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${p.$1} (${p.$2}d)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // 3. Name & Repeat Cycle Card
                GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _kind == ScheduleKind.income
                            ? 'Income / Salary Name'
                            : (_kind == ScheduleKind.subscription
                                ? 'Subscription Name'
                                : 'Bill / Expense Name'),
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _nameCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          hintText: _kind == ScheduleKind.subscription
                              ? 'e.g. Jio 28-Day Plan, Netflix'
                              : (_kind == ScheduleKind.income
                                  ? 'e.g. Monthly Salary, Freelance'
                                  : 'e.g. House Rent, Electricity Bill'),
                          prefixIcon: const Icon(Icons.edit_note_rounded),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Repeat Cycle',
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                      ),
                      const SizedBox(height: 8),
                      GridView.count(
                        crossAxisCount: 3,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 2.65,
                        children: [
                          for (final opt in _cycleOptions)
                            GestureDetector(
                              onTap: () => setState(() => _frequency = opt.$1),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                alignment: Alignment.center,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color: _frequency == opt.$1
                                      ? _royalBlue.withValues(alpha: 0.14)
                                      : colors.surface,
                                  borderRadius:
                                      BorderRadius.circular(VaultaRadii.pill),
                                  border: Border.all(
                                    color: _frequency == opt.$1
                                        ? _royalBlue
                                        : colors.glassBorder,
                                    width: _frequency == opt.$1 ? 1.5 : 1.0,
                                  ),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    opt.$2,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: _frequency == opt.$1
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: _frequency == opt.$1
                                          ? _royalBlue
                                          : colors.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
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
                          runSpacing: 6,
                          children: [
                            for (final d in _quickDays)
                              GestureDetector(
                                onTap: () => setState(
                                  () => _customDaysCtrl.text = '$d',
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _customDaysCtrl.text.trim() == '$d'
                                        ? _royalBlue.withValues(alpha: 0.14)
                                        : colors.surface,
                                    borderRadius:
                                        BorderRadius.circular(VaultaRadii.pill),
                                    border: Border.all(
                                      color: _customDaysCtrl.text.trim() == '$d'
                                          ? _royalBlue
                                          : colors.glassBorder,
                                    ),
                                  ),
                                  child: Text(
                                    '${d}d',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: _customDaysCtrl.text.trim() == '$d'
                                          ? _royalBlue
                                          : colors.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 4. Primary Schedule Details (Date, Wallet, Category)
                GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(
                          Icons.calendar_today_rounded,
                          color: _royalBlue,
                        ),
                        title: const Text('Start / Next Due Date'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              DateFormat('dd MMM yyyy').format(_startDate),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _royalBlue,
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
                          if (picked != null) {
                            setState(() => _startDate = picked);
                          }
                        },
                      ),
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      ListTile(
                        leading: const Icon(
                          Icons.account_balance_wallet_outlined,
                          color: _royalBlue,
                        ),
                        title: const Text('Wallet / Account'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              selectedAccount?.name ?? 'Select',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                        onTap: accounts.isEmpty
                            ? null
                            : () => _pickAccount(accounts, selectedAccount?.id),
                      ),
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      ListTile(
                        leading: Icon(
                          selectedCat != null
                              ? categoryIconFor(selectedCat.icon)
                              : Icons.category_outlined,
                          color: selectedCat != null
                              ? Color(selectedCat.color)
                              : _royalBlue,
                        ),
                        title: const Text('Category'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              selectedCat?.name ?? 'Select',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                        onTap: filteredCats.isEmpty
                            ? null
                            : () => _pickCategory(filteredCats),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 5. Automation & Reminder Card
                GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      if (_kind != ScheduleKind.income) ...[
                        SwitchListTile.adaptive(
                          secondary: Icon(
                            Icons.bolt_rounded,
                            color: _autoCreateEnabled
                                ? _royalBlue
                                : colors.textSecondary,
                          ),
                          title: const Text('Auto-Debit on Due Date'),
                          subtitle: const Text(
                            'Automatically record entry when due',
                          ),
                          value: _autoCreateEnabled,
                          onChanged: (v) =>
                              setState(() => _autoCreateEnabled = v),
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                      ],
                      ListTile(
                        leading: const Icon(
                          Icons.notifications_active_outlined,
                          color: _royalBlue,
                        ),
                        title: const Text('Reminder Time'),
                        trailing: Text(
                          _reminderTime.format(context),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _royalBlue,
                          ),
                        ),
                        onTap: () async {
                          final picked = await showWheelTimePicker(
                            context: context,
                            initialTime: _reminderTime,
                            title: 'Reminder Time',
                          );
                          if (picked != null) {
                            setState(() => _reminderTime = picked);
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // 6. Save Schedule Button
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _royalBlue,
                    foregroundColor: Colors.white,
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
      ),
    );
  }

  Future<void> _pickAccount(List<Account> accounts, String? activeId) async {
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
              Text('Select Wallet', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.45,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final a in accounts)
                      ListTile(
                        leading: const Icon(
                          Icons.account_balance_wallet_outlined,
                          color: _royalBlue,
                        ),
                        title: Text(a.name),
                        trailing: a.id == activeId
                            ? const Icon(
                                Icons.check_circle_rounded,
                                color: _royalBlue,
                              )
                            : null,
                        onTap: () {
                          setState(() => _accountId = a.id);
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
                        trailing: c.id == _categoryId
                            ? const Icon(
                                Icons.check_circle_rounded,
                                color: _royalBlue,
                              )
                            : null,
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
