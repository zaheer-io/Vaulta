import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/category_icons.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/budget.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/tag.dart';
import '../widgets/glass_card.dart';
import '../widgets/segmented_pill_track.dart';

class AddBudgetScreen extends ConsumerStatefulWidget {
  const AddBudgetScreen({super.key});

  @override
  ConsumerState<AddBudgetScreen> createState() => _AddBudgetScreenState();
}

class _AddBudgetScreenState extends ConsumerState<AddBudgetScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountFocus = FocusNode();
  final _nameCtrl = TextEditingController(text: 'Monthly Budget');
  final _amountCtrl = TextEditingController();
  final _dailyTargetCtrl = TextEditingController();
  final _merchantCtrl = TextEditingController();
  final _capCtrl = TextEditingController();

  static const _royalBlue = Color(0xFF2563EB);

  BudgetType _type = BudgetType.monthlyOverall;
  bool _specificCategoryScope = false;
  final Set<String> _selectedCategoryIds = {};
  final Set<String> _selectedAccountIds = {};
  final Set<String> _selectedTagIds = {};
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now().add(const Duration(days: 30));
  bool _rollover = false;
  bool _includeRefunds = true;
  bool _autoArchiveExpired = true;
  bool _showMoreOptions = false;
  final Set<int> _thresholds = {50, 75, 90, 100};
  bool _saving = false;
  String _lastAutoName = 'Monthly Budget';

  static const _selectablePeriods = [
    BudgetType.monthlyOverall,
    BudgetType.weekly,
    BudgetType.daily,
    BudgetType.custom,
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl.addListener(_refreshPreview);
    _amountCtrl.addListener(_refreshPreview);
  }

  void _refreshPreview() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_refreshPreview);
    _amountCtrl.removeListener(_refreshPreview);
    _amountFocus.dispose();
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _dailyTargetCtrl.dispose();
    _merchantCtrl.dispose();
    _capCtrl.dispose();
    super.dispose();
  }

  String _periodSuffix(BudgetType type) {
    switch (type) {
      case BudgetType.monthlyOverall:
      case BudgetType.categorySpecific:
        return 'Budget';
      case BudgetType.weekly:
        return 'Weekly';
      case BudgetType.daily:
        return 'Daily';
      case BudgetType.custom:
        return 'Trip';
    }
  }

  String _defaultNameFor(BudgetType type, List<CategoryEntity> selectedCats) {
    if (selectedCats.isEmpty) {
      switch (type) {
        case BudgetType.monthlyOverall:
        case BudgetType.categorySpecific:
          return 'Monthly Budget';
        case BudgetType.weekly:
          return 'Weekly Budget';
        case BudgetType.daily:
          return 'Daily Budget';
        case BudgetType.custom:
          return 'Trip / Event Budget';
      }
    }
    final suffix = _periodSuffix(type);
    if (selectedCats.length == 1) {
      return '${selectedCats.first.name} $suffix';
    }
    if (selectedCats.length == 2) {
      return '${selectedCats[0].name} & ${selectedCats[1].name} $suffix';
    }
    return '${selectedCats[0].name}, ${selectedCats[1].name} +${selectedCats.length - 2} $suffix';
  }

  void _syncAutoName(List<CategoryEntity> expenseCats) {
    final current = _nameCtrl.text.trim();
    if (current.isNotEmpty && current != _lastAutoName) return;
    final selectedCats = expenseCats
        .where((c) => _selectedCategoryIds.contains(c.id))
        .toList();
    final next = _defaultNameFor(_type, selectedCats);
    _lastAutoName = next;
    _nameCtrl.text = next;
  }

  String _scopeSummary(List<CategoryEntity> expenseCats) {
    if (_selectedCategoryIds.isEmpty) return 'All Categories';
    final names = expenseCats
        .where((c) => _selectedCategoryIds.contains(c.id))
        .map((c) => c.name)
        .toList();
    if (names.isEmpty) return 'All Categories';
    if (names.length == 1) return names.first;
    if (names.length == 2) return '${names[0]} & ${names[1]}';
    return '${names[0]}, ${names[1]} +${names.length - 2}';
  }

  List<int> _quickAmountsForType(BudgetType type) {
    switch (type) {
      case BudgetType.daily:
        return const [150, 300, 500, 1000];
      case BudgetType.weekly:
        return const [1500, 3000, 5000, 10000];
      case BudgetType.monthlyOverall:
      case BudgetType.categorySpecific:
        return const [2000, 5000, 12000, 25000];
      case BudgetType.custom:
        return const [5000, 15000, 30000, 50000];
    }
  }

  String? _paceBreakdownText() {
    int minor = 0;
    try {
      minor = Money.parseToMinor(_amountCtrl.text.trim());
    } catch (_) {
      return null;
    }
    if (minor <= 0) return null;
    switch (_type) {
      case BudgetType.daily:
        return '~${Money.format(minor * 7)} / week  •  ~${Money.format(minor * 30)} / month';
      case BudgetType.weekly:
        return '~${Money.format((minor / 7).round())} / day  •  ~${Money.format((minor * 4.33).round())} / month';
      case BudgetType.monthlyOverall:
      case BudgetType.categorySpecific:
        return '~${Money.format((minor / 30).round())} / day  •  ~${Money.format((minor / 4.33).round())} / week';
      case BudgetType.custom:
        final days = (_endDate.difference(_startDate).inDays + 1).clamp(1, 3650);
        return '~${Money.format((minor / days).round())} / day across $days day${days == 1 ? '' : 's'}';
    }
  }

  String _typeHint(BudgetType t) {
    switch (t) {
      case BudgetType.monthlyOverall:
      case BudgetType.categorySpecific:
        return 'Resets every calendar month. Leave categories empty for a total monthly budget, or pick specific ones.';
      case BudgetType.weekly:
        return 'Resets every week. Track all spending or only selected categories.';
      case BudgetType.daily:
        return 'Resets every midnight — great for daily caps like ₹150/day (all or specific categories).';
      case BudgetType.custom:
        return 'Fixed date-range budget for trips, events, or projects.';
    }
  }

  Future<void> _save(List<CategoryEntity> expenseCats) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final amountMinor = Money.toBaseMinor(
        Money.parseToMinor(_amountCtrl.text.trim()),
      );
      int? dailyTargetMinor;
      if (_dailyTargetCtrl.text.trim().isNotEmpty) {
        dailyTargetMinor = Money.toBaseMinor(
          Money.parseToMinor(_dailyTargetCtrl.text.trim()),
        );
      }
      int? capMinor;
      if (_rollover && _capCtrl.text.trim().isNotEmpty) {
        capMinor = Money.toBaseMinor(
          Money.parseToMinor(_capCtrl.text.trim()),
        );
      }
      final selectedCats = _selectedCategoryIds.toList();
      final scope = BudgetScopeConfig(
        categoryIds: selectedCats,
        accountIds: _selectedAccountIds.toList(),
        merchantQuery: _merchantCtrl.text.trim().isEmpty
            ? null
            : _merchantCtrl.text.trim(),
        tagIds: _selectedTagIds.toList(),
        dailyTargetMinor: dailyTargetMinor,
        includeRefunds: _includeRefunds,
        autoArchiveExpired: _autoArchiveExpired,
      );
      final sortedThresholds = _thresholds.toList()..sort();
      await ref.read(budgetRepositoryProvider).createBudget(
            name: _nameCtrl.text.trim(),
            budgetType: _type,
            amountMinor: amountMinor,
            categoryId: selectedCats.length == 1 ? selectedCats.first : null,
            startDate: _startDate,
            endDate: _type == BudgetType.custom ? _endDate : null,
            recurrenceRule: scope.encode(),
            rolloverEnabled: _rollover,
            rolloverCapMinor: capMinor,
            notificationThresholds:
                sortedThresholds.isEmpty ? const [100] : sortedThresholds,
          );
      if (ref.read(budgetAlertsProvider)) {
        await ref.read(notificationServiceProvider).requestPermission();
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final expenseCats = (ref.watch(categoriesStreamProvider).value ??
            const <CategoryEntity>[])
        .where((c) => c.type == 'expense')
        .toList();
    final accounts = (ref.watch(accountsStreamProvider).value ??
            const <Account>[])
        .where((a) => !a.isArchived)
        .toList();
    final tags = ref.watch(tagsStreamProvider).value ?? const <TagEntity>[];

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Create Budget')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                // 1. Sliding Segmented Budget Period Selector
                SegmentedPillTrack<BudgetType>(
                  values: _selectablePeriods,
                  selected: _type,
                  labelOf: _typeLabel,
                  onChanged: (t) {
                    setState(() {
                      _type = t;
                      _syncAutoName(expenseCats);
                    });
                  },
                ),
                const SizedBox(height: 14),

                // 2. Interactive Hero Card with direct Focus Number Input
                GestureDetector(
                  onTap: () => _amountFocus.requestFocus(),
                  child: GlassCard(
                    elevated: true,
                    borderRadius: VaultaRadii.featureCard,
                    padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
                    gradientColors: [
                      colors.heroGradientMid,
                      colors.heroGradientEnd,
                    ],
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                _typeIcon(_type),
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _nameCtrl.text.trim().isEmpty
                                        ? 'Budget Name'
                                        : _nameCtrl.text.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${_typeLabel(_type)} • ${_scopeSummary(expenseCats)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.80),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_rollover)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Text(
                                  'Rollover ON',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'SPENDING LIMIT',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(height: 4),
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
                                    fontFeatures: [FontFeature.tabularFigures()],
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
                          _paceBreakdownText() ?? 'Tap ₹ 0 above to enter limit',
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

                // Quick Rupee Preset Pills
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final preset in _quickAmountsForType(_type)) ...[
                        GestureDetector(
                          onTap: () => _amountCtrl.text = '$preset',
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: _amountCtrl.text.trim() == '$preset'
                                  ? colors.primaryAccent.withValues(alpha: 0.16)
                                  : colors.surface,
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                            child: Text(
                              '${Money.displaySymbol}$preset',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: _amountCtrl.text.trim() == '$preset'
                                    ? colors.primaryAccent
                                    : colors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _typeHint(_type),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),

                GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Budget Name',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _nameCtrl,
                        decoration: InputDecoration(
                          hintText: 'e.g. Monthly Budget',
                          prefixIcon: const Icon(Icons.label_outline_rounded),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Required'
                            : null,
                      ),
                    ],
                  ),
                ),

                if (_type == BudgetType.custom) ...[
                  const SizedBox(height: 16),
                  GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        ListTile(
                          title: const Text('Start Date'),
                          subtitle: Text(
                            DateFormat('dd MMM yyyy').format(_startDate),
                          ),
                          trailing: const Icon(Icons.calendar_today_rounded),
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
                        const Divider(height: 1),
                        ListTile(
                          title: const Text('End Date'),
                          subtitle: Text(
                            DateFormat('dd MMM yyyy').format(_endDate),
                          ),
                          trailing: const Icon(Icons.event_rounded),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _endDate,
                              firstDate: _startDate,
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              setState(() => _endDate = picked);
                            }
                          },
                        ),
                        const Divider(height: 1),
                        SwitchListTile.adaptive(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          title: const Text('Auto-archive after end date'),
                          subtitle: const Text(
                            'Automatically pauses trip/event budget once ended',
                          ),
                          value: _autoArchiveExpired,
                          onChanged: (v) =>
                              setState(() => _autoArchiveExpired = v),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // Progressive Disclosure: Scope, Rollover & Alert Thresholds
                GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.tune_rounded,
                          color: colors.primaryAccent,
                        ),
                        title: const Text(
                          'Categories, Wallets & Advanced Filters',
                        ),
                        subtitle: Text(
                          '${_selectedCategoryIds.isEmpty ? 'All categories' : '${_selectedCategoryIds.length} categories'} • ${_thresholds.length} alerts • ${_rollover ? 'Rollover ON' : 'No rollover'}${_selectedAccountIds.isNotEmpty ? ' • ${_selectedAccountIds.length} wallets' : ''}',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        trailing: Icon(
                          _showMoreOptions
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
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
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  16,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Divider(height: 1),
                                    const SizedBox(height: 14),
                                    _buildOptionalCategorySelector(
                                      context,
                                      colors,
                                      expenseCats,
                                    ),
                                    const SizedBox(height: 14),
                                    if (_type != BudgetType.daily) ...[
                                      TextFormField(
                                        controller: _dailyTargetCtrl,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: InputDecoration(
                                          labelText:
                                              'Daily limit target (optional)',
                                          hintText: 'Auto-calculated if empty',
                                          prefixText: '${Money.displaySymbol} ',
                                          prefixIcon:
                                              const Icon(Icons.today_rounded),
                                        ),
                                        validator: (v) {
                                          final trimmed = (v ?? '').trim();
                                          if (trimmed.isEmpty) return null;
                                          try {
                                            final m =
                                                Money.parseToMinor(trimmed);
                                            if (m <= 0) {
                                              return 'Enter amount > 0';
                                            }
                                            return null;
                                          } catch (_) {
                                            return 'Invalid amount';
                                          }
                                        },
                                      ),
                                      const SizedBox(height: 14),
                                    ],
                                    if (accounts.isNotEmpty) ...[
                                      Text(
                                        'Limit to Specific Wallets (optional)',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelLarge,
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          for (final a in accounts)
                                            _buildRoyalChip(
                                              colors: colors,
                                              label: a.name,
                                              selected: _selectedAccountIds
                                                  .contains(a.id),
                                              onTap: () {
                                                setState(() {
                                                  if (_selectedAccountIds
                                                      .contains(a.id)) {
                                                    _selectedAccountIds
                                                        .remove(a.id);
                                                  } else {
                                                    _selectedAccountIds
                                                        .add(a.id);
                                                  }
                                                });
                                              },
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 14),
                                    ],
                                    TextFormField(
                                      controller: _merchantCtrl,
                                      decoration: const InputDecoration(
                                        labelText:
                                            'Merchant / keyword (e.g. Zomato)',
                                        hintText: 'e.g. Swiggy, Amazon',
                                        prefixIcon:
                                            Icon(Icons.storefront_outlined),
                                      ),
                                    ),
                                    if (tags.isNotEmpty) ...[
                                      const SizedBox(height: 14),
                                      Text(
                                        'Filter by Tags (optional)',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelLarge,
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          for (final t in tags)
                                            _buildRoyalChip(
                                              colors: colors,
                                              label: '#${t.name}',
                                              selected: _selectedTagIds
                                                  .contains(t.id),
                                              onTap: () {
                                                setState(() {
                                                  if (_selectedTagIds
                                                      .contains(t.id)) {
                                                    _selectedTagIds
                                                        .remove(t.id);
                                                  } else {
                                                    _selectedTagIds.add(t.id);
                                                  }
                                                });
                                              },
                                            ),
                                        ],
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text(
                                        'Subtract Refunds & Cashbacks',
                                      ),
                                      subtitle: const Text(
                                        'Deduct matching refund/cashback entries from spent',
                                      ),
                                      value: _includeRefunds,
                                      onChanged: (v) =>
                                          setState(() => _includeRefunds = v),
                                    ),
                                    const Divider(height: 18),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text(
                                        'Rollover Unused Budget',
                                      ),
                                      subtitle: const Text(
                                        'Carry unspent positive allowance into next period',
                                      ),
                                      value: _rollover,
                                      onChanged: (v) =>
                                          setState(() => _rollover = v),
                                    ),
                                    if (_rollover) ...[
                                      const SizedBox(height: 8),
                                      TextFormField(
                                        controller: _capCtrl,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: InputDecoration(
                                          labelText:
                                              'Max Rollover Cap (optional)',
                                          prefixText: '${Money.displaySymbol} ',
                                        ),
                                      ),
                                    ],
                                    const Divider(height: 20),
                                    Text(
                                      'Alert Thresholds',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        for (var i = 0; i < 4; i++) ...[
                                          if (i > 0) const SizedBox(width: 8),
                                          Expanded(
                                            child: Builder(
                                              builder: (context) {
                                                const values = [
                                                  50,
                                                  75,
                                                  90,
                                                  100,
                                                ];
                                                final t = values[i];
                                                final selected =
                                                    _thresholds.contains(t);
                                                return GestureDetector(
                                                  onTap: () {
                                                    setState(() {
                                                      if (selected) {
                                                        _thresholds.remove(t);
                                                      } else {
                                                        _thresholds.add(t);
                                                      }
                                                    });
                                                  },
                                                  child: AnimatedContainer(
                                                    duration: const Duration(
                                                      milliseconds: 180,
                                                    ),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      vertical: 10,
                                                    ),
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                      color: selected
                                                          ? _royalBlue
                                                              .withValues(
                                                              alpha: 0.14,
                                                            )
                                                          : colors.surface,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        VaultaRadii.pill,
                                                      ),
                                                      border: Border.all(
                                                        color: selected
                                                            ? _royalBlue
                                                            : colors
                                                                .glassBorder,
                                                        width: 1.5,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      '$t%',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight: selected
                                                            ? FontWeight.w700
                                                            : FontWeight.w500,
                                                        color: selected
                                                            ? _royalBlue
                                                            : colors
                                                                .textPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                        ],
                                      ],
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

                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    color: colors.primaryAccent,
                    boxShadow: [
                      BoxShadow(
                        color: colors.primaryAccent.withValues(alpha: 0.28),
                        blurRadius: 14,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                    ),
                    onPressed: _saving ? null : () => _save(expenseCats),
                    child: Text(
                      _saving ? 'Saving...' : 'Save Budget',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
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

  Widget _buildRoyalChip({
    required VaultaColors colors,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? _royalBlue.withValues(alpha: 0.14)
              : colors.surface,
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          border: Border.all(
            color: selected ? _royalBlue : colors.glassBorder,
            width: 1.3,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const Icon(Icons.check_rounded, size: 15, color: _royalBlue),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? _royalBlue : colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionalCategorySelector(
    BuildContext context,
    VaultaColors colors,
    List<CategoryEntity> expenseCats,
  ) {
    final selectedCats = expenseCats
        .where((c) => _selectedCategoryIds.contains(c.id))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Categories (Optional)',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 8),
        SegmentedPillTrack<bool>(
          values: const [false, true],
          selected: _specificCategoryScope,
          labelOf: (isSpecific) => isSpecific
              ? 'Specific Categories'
              : 'All Categories (Total)',
          onChanged: (isSpecific) {
            setState(() {
              _specificCategoryScope = isSpecific;
              if (!isSpecific) {
                _selectedCategoryIds.clear();
                _syncAutoName(expenseCats);
              }
            });
          },
        ),
        if (_specificCategoryScope) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in selectedCats)
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                  decoration: BoxDecoration(
                    color: _royalBlue.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    border: Border.all(
                      color: _royalBlue.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        categoryIconFor(c.icon),
                        size: 15,
                        color: _royalBlue,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        c.name,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: _royalBlue,
                        ),
                      ),
                      const SizedBox(width: 4),
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedCategoryIds.remove(c.id);
                            _syncAutoName(expenseCats);
                          });
                        },
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: _royalBlue,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              GestureDetector(
                onTap: () => _openCategoryPickerSheet(expenseCats),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    border: Border.all(color: _royalBlue),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 16, color: _royalBlue),
                      SizedBox(width: 4),
                      Text(
                        'Choose Categories',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: _royalBlue,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            selectedCats.isEmpty
                ? 'No categories selected yet — tap + Choose Categories above.'
                : 'Only counts spending in: ${selectedCats.map((c) => c.name).join(', ')}',
            style: TextStyle(
              fontSize: 11.5,
              color: selectedCats.isEmpty ? colors.textSecondary : _royalBlue,
              fontWeight:
                  selectedCats.isEmpty ? FontWeight.w400 : FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _openCategoryPickerSheet(
    List<CategoryEntity> expenseCats,
  ) async {
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CategoryPickerBottomSheet(
        initialSelectedIds: _selectedCategoryIds,
        initialCategories: expenseCats,
        onCreateCategory: () async {
          return showDialog<CategoryEntity>(
            context: context,
            builder: (_) => const _NewExpenseCategoryDialog(),
          );
        },
      ),
    );
    if (result != null && mounted) {
      final latestCats = (ref.read(categoriesStreamProvider).value ??
              expenseCats)
          .where((c) => c.type == 'expense')
          .toList();
      setState(() {
        _selectedCategoryIds
          ..clear()
          ..addAll(result);
        _specificCategoryScope = _selectedCategoryIds.isNotEmpty;
        _syncAutoName(latestCats);
      });
    }
  }

  IconData _typeIcon(BudgetType t) {
    switch (t) {
      case BudgetType.monthlyOverall:
        return Icons.calendar_month_rounded;
      case BudgetType.categorySpecific:
        return Icons.category_rounded;
      case BudgetType.weekly:
        return Icons.view_week_rounded;
      case BudgetType.daily:
        return Icons.today_rounded;
      case BudgetType.custom:
        return Icons.date_range_rounded;
    }
  }

  String _typeLabel(BudgetType t) {
    switch (t) {
      case BudgetType.monthlyOverall:
        return 'Monthly';
      case BudgetType.categorySpecific:
        return 'Category';
      case BudgetType.weekly:
        return 'Weekly';
      case BudgetType.daily:
        return 'Daily';
      case BudgetType.custom:
        return 'Custom';
    }
  }
}

class _CategoryPickerBottomSheet extends StatefulWidget {
  const _CategoryPickerBottomSheet({
    required this.initialSelectedIds,
    required this.initialCategories,
    required this.onCreateCategory,
  });

  final Set<String> initialSelectedIds;
  final List<CategoryEntity> initialCategories;
  final Future<CategoryEntity?> Function() onCreateCategory;

  @override
  State<_CategoryPickerBottomSheet> createState() =>
      _CategoryPickerBottomSheetState();
}

class _CategoryPickerBottomSheetState
    extends State<_CategoryPickerBottomSheet> {
  static const _royalBlue = Color(0xFF2563EB);

  final _searchCtrl = TextEditingController();
  late final Set<String> _selectedIds;
  late List<CategoryEntity> _categories;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selectedIds = Set<String>.from(widget.initialSelectedIds);
    _categories = List<CategoryEntity>.from(widget.initialCategories);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final filtered = _query.isEmpty
        ? _categories
        : _categories
            .where((c) => c.name.toLowerCase().contains(_query))
            .toList();
    final allSelected =
        _categories.isNotEmpty && _selectedIds.length == _categories.length;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: colors.glassBorder)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.textSecondary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Choose Categories',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          if (allSelected) {
                            _selectedIds.clear();
                          } else {
                            _selectedIds.addAll(_categories.map((c) => c.id));
                          }
                        });
                      },
                      child: Text(
                        allSelected ? 'Clear' : 'Select All',
                        style: const TextStyle(
                          color: _royalBlue,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    hintText: 'Search categories...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: colors.glassBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(color: colors.glassBorder),
                    ),
                  ),
                ),
              ),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 2.65,
                  ),
                  itemCount: filtered.length + 1,
                  itemBuilder: (ctx, index) {
                    if (index == filtered.length) {
                      return GestureDetector(
                        onTap: () async {
                          final created = await widget.onCreateCategory();
                          if (created != null && mounted) {
                            setState(() {
                              _categories = [..._categories, created];
                              _selectedIds.add(created.id);
                            });
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: _royalBlue.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _royalBlue.withValues(alpha: 0.45),
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_rounded,
                                size: 18,
                                color: _royalBlue,
                              ),
                              SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'New Category',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: _royalBlue,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final c = filtered[index];
                    final selected = _selectedIds.contains(c.id);
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          if (selected) {
                            _selectedIds.remove(c.id);
                          } else {
                            _selectedIds.add(c.id);
                          }
                        });
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: selected
                              ? _royalBlue.withValues(alpha: 0.12)
                              : colors.backgroundStart.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected ? _royalBlue : colors.glassBorder,
                            width: selected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: selected
                                  ? _royalBlue.withValues(alpha: 0.18)
                                  : Color(c.color).withValues(alpha: 0.18),
                              child: Icon(
                                categoryIconFor(c.icon),
                                size: 15,
                                color: selected ? _royalBlue : Color(c.color),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                c.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: selected
                                      ? _royalBlue
                                      : colors.textPrimary,
                                ),
                              ),
                            ),
                            Icon(
                              selected
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              size: 18,
                              color: selected
                                  ? _royalBlue
                                  : colors.textSecondary.withValues(alpha: 0.5),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.glassBorder)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _royalBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                    ),
                    onPressed: () => Navigator.pop(context, _selectedIds),
                    child: Text(
                      'Apply Selection (${_selectedIds.length})',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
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

class _NewExpenseCategoryDialog extends ConsumerStatefulWidget {
  const _NewExpenseCategoryDialog();

  @override
  ConsumerState<_NewExpenseCategoryDialog> createState() =>
      _NewExpenseCategoryDialogState();
}

class _NewExpenseCategoryDialogState
    extends ConsumerState<_NewExpenseCategoryDialog> {
  final _nameCtrl = TextEditingController();
  static const _swatches = [
    0xFF2878F0,
    0xFF21C997,
    0xFFF04475,
    0xFF7957F5,
    0xFFF6B94A,
    0xFF0EA5E9,
  ];
  int _selectedColor = 0xFFF04475;
  bool _creating = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _creating) return;
    setState(() => _creating = true);
    try {
      final cat = await ref.read(walletRepositoryProvider).createCategory(
            name: name,
            type: 'expense',
            color: _selectedColor,
          );
      if (mounted) Navigator.pop(context, cat);
    } catch (_) {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Expense Category'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Category Name',
              hintText: 'e.g. Fuel, Groceries',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            children: [
              for (final c in _swatches)
                GestureDetector(
                  onTap: () => setState(() => _selectedColor = c),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: _selectedColor == c
                          ? Border.all(color: Colors.white, width: 2.5)
                          : null,
                    ),
                    child: _selectedColor == c
                        ? const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 16,
                          )
                        : null,
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _creating ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _creating ? null : _submit,
          child: Text(_creating ? 'Creating...' : 'Create'),
        ),
      ],
    );
  }
}
