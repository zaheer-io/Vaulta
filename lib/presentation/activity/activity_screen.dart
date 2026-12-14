import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/category_icons.dart';
import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/split_iou.dart';
import '../../domain/entities/tag.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/history_filter.dart';
import '../recurring/recurring_screen.dart';
import '../splits/split_management_screen.dart';
import '../transactions/transaction_detail_screen.dart';
import '../widgets/glass_card.dart';

enum _ActivitySection { history, calendar, recurring }

class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  _ActivitySection _section = _ActivitySection.history;
  late final PageController _pageCtrl;
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  bool _bulkMode = false;
  final Set<String> _selectedIds = {};
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _selectedDay = VaultaDateUtils.startOfDay(DateTime.now());

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController(initialPage: _section.index);
    _searchCtrl.text = ref.read(historyFilterProvider).query;
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _selectSection(_ActivitySection target) {
    if (_section == target) return;
    setState(() => _section = target);
    _pageCtrl.animateToPage(
      target.index,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      final cur = ref.read(historyFilterProvider);
      ref.read(historyFilterProvider.notifier).update(
            cur.copyWith(query: value),
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: GlassCard(
            padding: const EdgeInsets.all(4),
            borderRadius: VaultaRadii.pill,
            child: SizedBox(
              height: 38,
              child: Stack(
                children: [
                  AnimatedAlign(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    alignment: _section == _ActivitySection.history
                        ? Alignment.centerLeft
                        : (_section == _ActivitySection.calendar
                            ? Alignment.center
                            : Alignment.centerRight),
                    child: FractionallySizedBox(
                      widthFactor: 1 / 3,
                      heightFactor: 1,
                      child: Container(
                        decoration: BoxDecoration(
                          color: colors.primaryAccent,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  colors.primaryAccent.withValues(alpha: 0.28),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      _SegmentBtn(
                        label: 'History',
                        selected: _section == _ActivitySection.history,
                        onTap: () => _selectSection(_ActivitySection.history),
                      ),
                      _SegmentBtn(
                        label: 'Calendar',
                        selected: _section == _ActivitySection.calendar,
                        onTap: () => _selectSection(_ActivitySection.calendar),
                      ),
                      _SegmentBtn(
                        label: 'Recurring',
                        selected: _section == _ActivitySection.recurring,
                        onTap: () => _selectSection(_ActivitySection.recurring),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: (_bulkMode && _section == _ActivitySection.history)
              ? Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  child: GlassCard(
                    elevated: true,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    child: Row(
                      children: [
                        Text(
                          '${_selectedIds.length} selected',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Bulk Categorize',
                          onPressed:
                              _selectedIds.isEmpty ? null : _bulkCategorize,
                          icon: const Icon(Icons.category_outlined),
                        ),
                        IconButton(
                          tooltip: 'Bulk Delete',
                          onPressed: _selectedIds.isEmpty ? null : _bulkDelete,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: colors.expense,
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _bulkMode = false;
                            _selectedIds.clear();
                          }),
                          child: const Text('Done'),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        Expanded(
          child: PageView(
            controller: _pageCtrl,
            onPageChanged: (idx) {
              final next = _ActivitySection.values[idx];
              if (_section != next) {
                setState(() => _section = next);
              }
            },
            children: [
              _buildHistory(context),
              _buildCalendar(context),
              const RecurringScreen(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHistory(BuildContext context) {
    final colors = context.vaultaColors;
    final allTxs = ref.watch(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final catById = {for (final c in categories) c.id: c};
    final criteria = ref.watch(historyFilterProvider);
    final tags = ref.watch(tagsStreamProvider).value ?? const <TagEntity>[];
    final txTagIds =
        ref.watch(transactionTagIdsStreamProvider).value ?? const {};
    final allSplits =
        ref.watch(splitIousStreamProvider).value ?? const <SplitIou>[];
    final splitsByTxId = <String, List<SplitIou>>{};
    var pendingSplitsCount = 0;
    for (final s in allSplits) {
      if (!s.isSettled && s.owedMinor > 0) pendingSplitsCount++;
      if (s.transactionId.isNotEmpty) {
        splitsByTxId.putIfAbsent(s.transactionId, () => []).add(s);
      }
    }
    final hideBalances = ref.watch(privacyHideBalancesProvider);

    final tagById = {for (final t in tags) t.id: t};
    final txTags = <String, List<TagEntity>>{};
    for (final entry in txTagIds.entries) {
      txTags[entry.key] =
          entry.value.map((id) => tagById[id]).whereType<TagEntity>().toList();
    }

    final filtered = HistoryFilterEngine.apply(
      allTxs,
      criteria,
      transactionTags: txTags,
    );
    final groups = HistoryFilterEngine.groupByDay(filtered);

    final now = DateTime.now();
    final todayStart = VaultaDateUtils.startOfDay(now);
    final todayEnd = VaultaDateUtils.endOfDay(now);
    final monthStart = VaultaDateUtils.startOfMonth(now);
    final monthEnd = VaultaDateUtils.endOfMonth(now);
    final activeTxs = allTxs.where((t) => !t.isDeleted).toList();
    final allCount = activeTxs.length;
    final expenseCount =
        activeTxs.where((t) => t.type == TransactionType.expense).length;
    final incomeCount =
        activeTxs.where((t) => t.type == TransactionType.income).length;
    final transferCount =
        activeTxs.where((t) => t.type == TransactionType.transfer).length;
    final todayCount = activeTxs
        .where(
          (t) =>
              !t.transactionAt.isBefore(todayStart) &&
              !t.transactionAt.isAfter(todayEnd),
        )
        .length;
    final monthCount = activeTxs
        .where(
          (t) =>
              !t.transactionAt.isBefore(monthStart) &&
              !t.transactionAt.isAfter(monthEnd),
        )
        .length;

    final isTodaySelected = criteria.startDate != null &&
        criteria.endDate != null &&
        VaultaDateUtils.startOfDay(criteria.startDate!) == todayStart &&
        VaultaDateUtils.startOfDay(criteria.endDate!) == todayStart;
    final isMonthSelected = criteria.startDate != null &&
        criteria.startDate!.day == 1 &&
        criteria.startDate!.month == now.month &&
        VaultaDateUtils.startOfDay(criteria.startDate!) !=
            VaultaDateUtils.startOfDay(criteria.endDate ?? now);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 120),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Search merchant, notes, or tags',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            _onSearchChanged('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        )
                      : null,
                  filled: true,
                  fillColor: colors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _HistoryActionIconButton(
              tooltip: 'Filters',
              active: criteria.hasActiveFilters,
              showBadge: criteria.hasActiveFilters,
              icon: criteria.hasActiveFilters
                  ? Icons.filter_alt_rounded
                  : Icons.filter_list_rounded,
              onTap: () => _openFilterSheet(context),
            ),
            const SizedBox(width: 6),
            _HistoryActionIconButton(
              tooltip: _bulkMode ? 'Exit Select' : 'Select',
              active: _bulkMode,
              icon: _bulkMode
                  ? Icons.check_circle_rounded
                  : Icons.check_circle_outline_rounded,
              onTap: () => setState(() {
                _bulkMode = !_bulkMode;
                _selectedIds.clear();
              }),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _HistoryFilterPill(
                label: 'All',
                count: allCount,
                selected: criteria.type == null && criteria.startDate == null,
                onTap: () => ref.read(historyFilterProvider.notifier).update(
                      criteria.copyWith(
                        type: () => null,
                        startDate: () => null,
                        endDate: () => null,
                      ),
                    ),
              ),
              const SizedBox(width: 8),
              _HistoryFilterPill(
                label: 'Expense',
                count: expenseCount,
                selected: criteria.type == TransactionType.expense,
                onTap: () {
                  final sel = criteria.type != TransactionType.expense;
                  ref.read(historyFilterProvider.notifier).update(
                        criteria.copyWith(
                          type: () => sel ? TransactionType.expense : null,
                        ),
                      );
                },
              ),
              const SizedBox(width: 8),
              _HistoryFilterPill(
                label: 'Income',
                count: incomeCount,
                selected: criteria.type == TransactionType.income,
                onTap: () {
                  final sel = criteria.type != TransactionType.income;
                  ref.read(historyFilterProvider.notifier).update(
                        criteria.copyWith(
                          type: () => sel ? TransactionType.income : null,
                        ),
                      );
                },
              ),
              const SizedBox(width: 8),
              _HistoryFilterPill(
                label: 'Transfer',
                count: transferCount,
                selected: criteria.type == TransactionType.transfer,
                onTap: () {
                  final sel = criteria.type != TransactionType.transfer;
                  ref.read(historyFilterProvider.notifier).update(
                        criteria.copyWith(
                          type: () => sel ? TransactionType.transfer : null,
                        ),
                      );
                },
              ),
              const SizedBox(width: 8),
              _HistoryFilterPill(
                label: 'Today',
                count: todayCount,
                selected: isTodaySelected,
                onTap: () {
                  final sel = !isTodaySelected;
                  ref.read(historyFilterProvider.notifier).update(
                        criteria.copyWith(
                          startDate: () => sel ? todayStart : null,
                          endDate: () => sel ? todayEnd : null,
                        ),
                      );
                },
              ),
              const SizedBox(width: 8),
              _HistoryFilterPill(
                label: 'Splits',
                count: pendingSplitsCount,
                selected: false,
                onTap: () {
                  Navigator.of(context).push(
                    VaultaPageRoute(
                      builder: (_) => const SplitManagementScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
              _HistoryFilterPill(
                label: 'Month',
                count: monthCount,
                selected: isMonthSelected,
                onTap: () {
                  final sel = !isMonthSelected;
                  ref.read(historyFilterProvider.notifier).update(
                        criteria.copyWith(
                          startDate: () => sel ? monthStart : null,
                          endDate: () => sel ? monthEnd : null,
                        ),
                      );
                },
              ),
              if (_bulkMode && filtered.isNotEmpty) ...[
                const SizedBox(width: 6),
                ActionChip(
                  avatar: Icon(
                    _selectedIds.length == filtered.length
                        ? Icons.deselect_rounded
                        : Icons.select_all_rounded,
                    size: 16,
                  ),
                  label: Text(
                    _selectedIds.length == filtered.length
                        ? 'Deselect All'
                        : 'Select All (${filtered.length})',
                  ),
                  onPressed: () {
                    setState(() {
                      if (_selectedIds.length == filtered.length) {
                        _selectedIds.clear();
                      } else {
                        _selectedIds
                          ..clear()
                          ..addAll(filtered.map((t) => t.id));
                      }
                    });
                  },
                ),
              ],
            ],
          ),
        ),
        if (criteria.hasActiveFilters) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              avatar: const Icon(Icons.clear_all_rounded, size: 16),
              label: const Text('Clear active filters'),
              onPressed: () {
                _searchCtrl.clear();
                ref.read(historyFilterProvider.notifier).reset();
              },
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (groups.isEmpty)
          GlassCard(
            level: GlassSurfaceLevel.standard,
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                Icon(
                  Icons.search_off_rounded,
                  size: 38,
                  color: colors.textSecondary,
                ),
                const SizedBox(height: 8),
                Text(
                  criteria.hasActiveFilters
                      ? 'No matching transactions'
                      : 'No transactions yet',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          )
        else
          for (final group in groups) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    DateFormat('EEE, dd MMM yyyy').format(group.day),
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  Text(
                    hideBalances
                        ? Money.masked()
                        : '+${Money.format(group.incomeMinor, trimTrailingZeroDecimals: true)}  -${Money.format(group.expenseMinor, trimTrailingZeroDecimals: true)}',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
              ),
            ),
            for (final tx in group.transactions) ...[
              _HistoryTxRow(
                tx: tx,
                category: tx.categoryId != null ? catById[tx.categoryId] : null,
                splits: splitsByTxId[tx.id] ?? const [],
                hideBalances: hideBalances,
                bulkMode: _bulkMode,
                selected: _selectedIds.contains(tx.id),
                onTap: () {
                  if (_bulkMode) {
                    setState(() {
                      if (_selectedIds.contains(tx.id)) {
                        _selectedIds.remove(tx.id);
                      } else {
                        _selectedIds.add(tx.id);
                      }
                    });
                  } else {
                    Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) =>
                            TransactionDetailScreen(transaction: tx),
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 8),
            ],
          ],
      ],
    );
  }

  Widget _buildCalendar(BuildContext context) {
    final colors = context.vaultaColors;
    final allTxs = ref.watch(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final catById = {for (final c in categories) c.id: c};
    final hideBalances = ref.watch(privacyHideBalancesProvider);

    final dayMap = HistoryFilterEngine.buildCalendarMonth(allTxs, _calendarMonth);
    final daysInMonth =
        VaultaDateUtils.daysInMonth(_calendarMonth.year, _calendarMonth.month);
    final firstWeekdayOffset =
        DateTime(_calendarMonth.year, _calendarMonth.month, 1).weekday % 7;

    final selectedSummary =
        (_selectedDay.year == _calendarMonth.year &&
                _selectedDay.month == _calendarMonth.month)
            ? dayMap[_selectedDay.day]
            : null;
    final selectedDayTxs = allTxs
        .where(
          (t) =>
              !t.isDeleted &&
              VaultaDateUtils.isSameLocalDay(t.transactionAt, _selectedDay),
        )
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 120),
      children: [
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => setState(() {
                      _calendarMonth = VaultaDateUtils.addMonthsClamped(
                        _calendarMonth,
                        -1,
                      );
                    }),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: Text(
                      DateFormat('MMMM yyyy').format(_calendarMonth),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      final now = DateTime.now();
                      setState(() {
                        _calendarMonth = DateTime(now.year, now.month);
                        _selectedDay = VaultaDateUtils.startOfDay(now);
                      });
                    },
                    child: const Text('Today'),
                  ),
                  IconButton(
                    onPressed: () => setState(() {
                      _calendarMonth = VaultaDateUtils.addMonthsClamped(
                        _calendarMonth,
                        1,
                      );
                    }),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: const [
                  Text('Sun', style: TextStyle(fontSize: 11)),
                  Text('Mon', style: TextStyle(fontSize: 11)),
                  Text('Tue', style: TextStyle(fontSize: 11)),
                  Text('Wed', style: TextStyle(fontSize: 11)),
                  Text('Thu', style: TextStyle(fontSize: 11)),
                  Text('Fri', style: TextStyle(fontSize: 11)),
                  Text('Sat', style: TextStyle(fontSize: 11)),
                ],
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: firstWeekdayOffset + daysInMonth,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemBuilder: (ctx, idx) {
                  if (idx < firstWeekdayOffset) return const SizedBox.shrink();
                  final dayNum = idx - firstWeekdayOffset + 1;
                  final date = DateTime(
                    _calendarMonth.year,
                    _calendarMonth.month,
                    dayNum,
                  );
                  final isSelected =
                      VaultaDateUtils.isSameLocalDay(date, _selectedDay);
                  final info = dayMap[dayNum];

                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _selectedDay = date),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isSelected
                            ? colors.primaryAccent
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '$dayNum',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected
                                  ? Colors.white
                                  : colors.textPrimary,
                            ),
                          ),
                          if (info != null)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (info.incomeMinor > 0)
                                  Container(
                                    width: 5,
                                    height: 5,
                                    margin: const EdgeInsets.only(right: 2),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? Colors.white
                                          : colors.income,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                if (info.expenseMinor > 0)
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? Colors.white
                                          : colors.expense,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          level: GlassSurfaceLevel.standard,
          padding: const EdgeInsets.all(16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                DateFormat('dd MMM yyyy').format(_selectedDay),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                hideBalances
                    ? Money.masked()
                    : '+${Money.format(selectedSummary?.incomeMinor ?? 0, trimTrailingZeroDecimals: true)}  -${Money.format(selectedSummary?.expenseMinor ?? 0, trimTrailingZeroDecimals: true)}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (final tx in selectedDayTxs) ...[
          _HistoryTxRow(
            tx: tx,
            category: tx.categoryId != null ? catById[tx.categoryId] : null,
            hideBalances: hideBalances,
            bulkMode: false,
            selected: false,
            onTap: () => Navigator.of(context).push(
              VaultaPageRoute(
                builder: (_) => TransactionDetailScreen(transaction: tx),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Future<void> _openFilterSheet(BuildContext context) async {
    final accounts =
        ref.read(accountsStreamProvider).value ?? const <Account>[];
    final categories =
        ref.read(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final tags = ref.read(tagsStreamProvider).value ?? const <TagEntity>[];
    var draft = ref.read(historyFilterProvider);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final colors = ctx.vaultaColors;
          final now = DateTime.now();
          return Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              0,
              14,
              MediaQuery.of(ctx).viewInsets.bottom + 18,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
              ),
              child: GlassCard(
                elevated: true,
                borderRadius: VaultaRadii.sheet,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: colors.textSecondary.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Filter & Sort',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                        TextButton(
                          onPressed: () {
                            setModalState(
                              () => draft = const HistoryFilterCriteria(),
                            );
                          },
                          child: const Text('Reset'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Transaction Type',
                      style: Theme.of(ctx).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _FilterPill(
                            label: 'All',
                            selected: draft.type == null,
                            onTap: () => setModalState(
                              () => draft = draft.copyWith(type: () => null),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'Income',
                            selected: draft.type == TransactionType.income,
                            onTap: () => setModalState(
                              () => draft = draft.copyWith(
                                type: () => TransactionType.income,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'Expense',
                            selected: draft.type == TransactionType.expense,
                            onTap: () => setModalState(
                              () => draft = draft.copyWith(
                                type: () => TransactionType.expense,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'Transfer',
                            selected: draft.type == TransactionType.transfer,
                            onTap: () => setModalState(
                              () => draft = draft.copyWith(
                                type: () => TransactionType.transfer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Date Range',
                      style: Theme.of(ctx).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _FilterPill(
                            label: 'All Time',
                            selected: draft.startDate == null,
                            onTap: () => setModalState(
                              () => draft = draft.copyWith(
                                startDate: () => null,
                                endDate: () => null,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'Today',
                            selected: draft.startDate != null &&
                                draft.endDate != null &&
                                VaultaDateUtils.startOfDay(draft.startDate!) ==
                                    VaultaDateUtils.startOfDay(now) &&
                                VaultaDateUtils.startOfDay(draft.endDate!) ==
                                    VaultaDateUtils.startOfDay(now),
                            onTap: () => setModalState(
                              () => draft = draft.copyWith(
                                startDate: () => VaultaDateUtils.startOfDay(now),
                                endDate: () => VaultaDateUtils.endOfDay(now),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'This Month',
                            selected: draft.startDate != null &&
                                draft.startDate!.day == 1 &&
                                draft.startDate!.month == now.month &&
                                VaultaDateUtils.startOfDay(draft.startDate!) !=
                                    VaultaDateUtils.startOfDay(
                                      draft.endDate ?? now,
                                    ),
                            onTap: () => setModalState(
                              () => draft = draft.copyWith(
                                startDate: () =>
                                    VaultaDateUtils.startOfMonth(now),
                                endDate: () => VaultaDateUtils.endOfMonth(now),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'Last 30 Days',
                            selected: draft.startDate != null &&
                                !(draft.startDate!.day == 1 &&
                                    draft.startDate!.month == now.month) &&
                                now.difference(draft.startDate!).inDays == 30,
                            onTap: () => setModalState(
                              () => draft = draft.copyWith(
                                startDate: () =>
                                    now.subtract(const Duration(days: 30)),
                                endDate: () => now,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'Custom Range',
                            icon: Icons.date_range_rounded,
                            selected: false,
                            onTap: () async {
                              final range = await showDateRangePicker(
                                context: ctx,
                                firstDate: DateTime(2018),
                                lastDate: DateTime(2100),
                                initialDateRange: draft.startDate != null &&
                                        draft.endDate != null
                                    ? DateTimeRange(
                                        start: draft.startDate!,
                                        end: draft.endDate!,
                                      )
                                    : null,
                              );
                              if (range != null) {
                                setModalState(
                                  () => draft = draft.copyWith(
                                    startDate: () =>
                                        VaultaDateUtils.startOfDay(range.start),
                                    endDate: () =>
                                        VaultaDateUtils.endOfDay(range.end),
                                  ),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Wallet, Category & Label',
                      style: Theme.of(ctx).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 8),
                    Material(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(20),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          ListTile(
                            leading: CircleAvatar(
                              radius: 17,
                              backgroundColor:
                                  colors.primaryAccent.withValues(alpha: 0.14),
                              child: Icon(
                                Icons.account_balance_wallet_rounded,
                                size: 18,
                                color: colors.primaryAccent,
                              ),
                            ),
                            title: const Text('Account / Wallet'),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  accounts
                                          .where((a) => a.id == draft.accountId)
                                          .firstOrNull
                                          ?.name ??
                                      'All Accounts',
                                  style: Theme.of(ctx).textTheme.bodyMedium,
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                            onTap: () async {
                              final picked = await _pickOptionSheet<String?>(
                                context: ctx,
                                title: 'Select Wallet',
                                currentValue: draft.accountId,
                                options: [
                                  _SheetOption<String?>(
                                    value: null,
                                    label: 'All Accounts',
                                    icon: Icons.all_inclusive_rounded,
                                    color: colors.primaryAccent,
                                  ),
                                  for (final a in accounts)
                                    _SheetOption<String?>(
                                      value: a.id,
                                      label: a.name,
                                      icon: _walletIcon(a.type),
                                      color: Color(a.colorValue),
                                    ),
                                ],
                              );
                              if (picked != null) {
                                setModalState(
                                  () => draft = draft.copyWith(
                                    accountId: () => picked.value,
                                  ),
                                );
                              }
                            },
                          ),
                          const Divider(height: 1, indent: 60, endIndent: 16),
                          ListTile(
                            leading: CircleAvatar(
                              radius: 17,
                              backgroundColor:
                                  colors.primaryAccent.withValues(alpha: 0.14),
                              child: Icon(
                                draft.categoryId != null
                                    ? categoryIconFor(
                                        categories
                                            .where(
                                              (c) => c.id == draft.categoryId,
                                            )
                                            .firstOrNull
                                            ?.icon,
                                      )
                                    : Icons.category_rounded,
                                size: 18,
                                color: colors.primaryAccent,
                              ),
                            ),
                            title: const Text('Category'),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  categories
                                          .where(
                                            (c) => c.id == draft.categoryId,
                                          )
                                          .firstOrNull
                                          ?.name ??
                                      'All Categories',
                                  style: Theme.of(ctx).textTheme.bodyMedium,
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                            onTap: () async {
                              final picked = await _pickOptionSheet<String?>(
                                context: ctx,
                                title: 'Select Category',
                                currentValue: draft.categoryId,
                                options: [
                                  _SheetOption<String?>(
                                    value: null,
                                    label: 'All Categories',
                                    icon: Icons.all_inclusive_rounded,
                                    color: colors.primaryAccent,
                                  ),
                                  for (final c in categories)
                                    _SheetOption<String?>(
                                      value: c.id,
                                      label: c.name,
                                      icon: categoryIconFor(c.icon),
                                      color: Color(c.color),
                                    ),
                                ],
                              );
                              if (picked != null) {
                                setModalState(
                                  () => draft = draft.copyWith(
                                    categoryId: () => picked.value,
                                  ),
                                );
                              }
                            },
                          ),
                          if (tags.isNotEmpty) ...[
                            const Divider(height: 1, indent: 60, endIndent: 16),
                            ListTile(
                              leading: CircleAvatar(
                                radius: 17,
                                backgroundColor:
                                    colors.primaryAccent.withValues(alpha: 0.14),
                                child: Icon(
                                  Icons.tag_rounded,
                                  size: 18,
                                  color: colors.primaryAccent,
                                ),
                              ),
                              title: const Text('Label'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    tags
                                                .where(
                                                  (t) => t.id == draft.tagId,
                                                )
                                                .firstOrNull !=
                                            null
                                        ? '#${tags.where((t) => t.id == draft.tagId).first.name}'
                                        : 'All Labels',
                                    style: Theme.of(ctx).textTheme.bodyMedium,
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.chevron_right_rounded),
                                ],
                              ),
                              onTap: () async {
                                final picked = await _pickOptionSheet<String?>(
                                  context: ctx,
                                  title: 'Select Label',
                                  currentValue: draft.tagId,
                                  options: [
                                    _SheetOption<String?>(
                                      value: null,
                                      label: 'All Labels',
                                      icon: Icons.all_inclusive_rounded,
                                      color: colors.primaryAccent,
                                    ),
                                    for (final t in tags)
                                      _SheetOption<String?>(
                                        value: t.id,
                                        label: '#${t.name}',
                                        icon: Icons.tag_rounded,
                                        color: Color(t.color),
                                      ),
                                  ],
                                );
                                if (picked != null) {
                                  setModalState(
                                    () => draft = draft.copyWith(
                                      tagId: () => picked.value,
                                    ),
                                  );
                                }
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Sort By',
                      style: Theme.of(ctx).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final order in TransactionSortOrder.values) ...[
                            _FilterPill(
                              label: _sortLabel(order),
                              selected: draft.sortOrder == order,
                              onTap: () => setModalState(
                                () => draft = draft.copyWith(sortOrder: order),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primaryAccent,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        ),
                      ),
                      onPressed: () {
                        ref.read(historyFilterProvider.notifier).update(draft);
                        Navigator.pop(ctx);
                      },
                      child: const Text('Apply Filters'),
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
  }

  String _sortLabel(TransactionSortOrder order) {
    switch (order) {
      case TransactionSortOrder.newestFirst:
        return 'Newest';
      case TransactionSortOrder.oldestFirst:
        return 'Oldest';
      case TransactionSortOrder.amountHighToLow:
        return 'Highest ₹';
      case TransactionSortOrder.amountLowToHigh:
        return 'Lowest ₹';
    }
  }

  Future<void> _bulkCategorize() async {
    final cats = (ref.read(categoriesStreamProvider).value ??
            const <CategoryEntity>[])
        .where((c) => c.type == 'expense')
        .toList();
    if (cats.isEmpty) return;
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Assign Expense Category'),
        children: [
          for (final c in cats)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, c.id),
              child: Text(c.name),
            ),
        ],
      ),
    );
    if (picked != null) {
      await ref
          .read(walletRepositoryProvider)
          .bulkCategorize(_selectedIds.toList(), picked);
      setState(() {
        _bulkMode = false;
        _selectedIds.clear();
      });
    }
  }

  Future<void> _bulkDelete() async {
    final count = _selectedIds.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $count transactions?'),
        content: const Text(
          'Selected transactions will be removed and account balances recalculated.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await ref
          .read(walletRepositoryProvider)
          .bulkSoftDelete(_selectedIds.toList());
      setState(() {
        _bulkMode = false;
        _selectedIds.clear();
      });
    }
  }
}

class _SegmentBtn extends StatelessWidget {
  const _SegmentBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : colors.textSecondary,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            alignment: Alignment.center,
            child: Text(
              label,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryTxRow extends StatelessWidget {
  const _HistoryTxRow({
    required this.tx,
    this.category,
    this.splits = const [],
    required this.hideBalances,
    required this.bulkMode,
    required this.selected,
    required this.onTap,
  });

  final TransactionRecord tx;
  final CategoryEntity? category;
  final List<SplitIou> splits;
  final bool hideBalances;
  final bool bulkMode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final color = tx.type == TransactionType.income
        ? colors.income
        : (tx.type == TransactionType.expense
            ? colors.expense
            : colors.transfer);
    final prefix = tx.type == TransactionType.income
        ? '+'
        : (tx.type == TransactionType.expense ? '-' : '');
    final title = tx.description?.isNotEmpty == true
        ? tx.description!
        : (category?.name ??
            (tx.type == TransactionType.transfer ||
                    tx.type == TransactionType.creditCardSettlement
                ? 'Transfer'
                : 'Transaction'));
    final badgeColor = category != null ? Color(category!.color) : color;

    return GlassCard(
      level: GlassSurfaceLevel.standard,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          if (bulkMode)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? colors.primaryAccent : colors.textSecondary,
              ),
            )
          else
            Container(
              width: 38,
              height: 38,
              margin: const EdgeInsets.only(right: 12),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                category != null
                    ? categoryIconFor(category!.icon)
                    : (tx.type == TransactionType.income
                        ? Icons.arrow_downward_rounded
                        : (tx.type == TransactionType.expense
                            ? Icons.arrow_upward_rounded
                            : Icons.swap_horiz_rounded)),
                color: badgeColor,
                size: 19,
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  category != null && tx.description?.isNotEmpty == true
                      ? '${category!.name} • ${DateFormat('hh:mm a').format(tx.transactionAt)}'
                      : DateFormat('hh:mm a').format(tx.transactionAt),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                if (splits.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Builder(
                    builder: (context) {
                      final pending = splits.where((s) => !s.isSettled).toList();
                      final pendingOwed = pending.fold<int>(
                        0,
                        (sum, s) => sum + s.owedMinor,
                      );
                      final isPending = pending.isNotEmpty && pendingOwed > 0;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: (isPending
                                  ? colors.income
                                  : colors.textSecondary)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          isPending
                              ? 'Split • ${hideBalances ? Money.masked() : Money.format(pendingOwed, trimTrailingZeroDecimals: true)} owed (${pending.length})'
                              : 'Split settled',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isPending
                                ? colors.income
                                : colors.textSecondary,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          Text(
            hideBalances
                ? Money.masked()
                : '$prefix${Money.format(tx.amountMinor)}',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    );
  }
}

IconData _walletIcon(AccountType type) {
  switch (type) {
    case AccountType.bank:
      return Icons.account_balance_rounded;
    case AccountType.cash:
      return Icons.payments_rounded;
    case AccountType.creditCard:
      return Icons.credit_card_rounded;
    case AccountType.debitLinked:
      return Icons.credit_score_rounded;
    case AccountType.other:
      return Icons.account_balance_wallet_rounded;
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? colors.primaryAccent.withValues(alpha: 0.16)
              : colors.surface,
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 15,
                color: selected ? colors.primaryAccent : colors.textSecondary,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? colors.primaryAccent : colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryActionIconButton extends StatelessWidget {
  const _HistoryActionIconButton({
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.onTap,
    this.showBadge = false,
  });

  final String tooltip;
  final IconData icon;
  final bool active;
  final bool showBadge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    const royalBlue = Color(0xFF2563EB);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? royalBlue : colors.surface,
        borderRadius: BorderRadius.circular(VaultaRadii.pill),
        child: InkWell(
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(VaultaRadii.pill),
              border: Border.all(
                color: active
                    ? royalBlue
                    : colors.glassBorder.withValues(alpha: 0.75),
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: active ? Colors.white : colors.textPrimary,
                ),
                if (showBadge)
                  Positioned(
                    top: 9,
                    right: 9,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: active ? Colors.white : royalBlue,
                        shape: BoxShape.circle,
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
}

class _SheetOption<T> {
  const _SheetOption({
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
  });

  final T value;
  final String label;
  final IconData icon;
  final Color color;
}

Future<_SheetOption<T>?> _pickOptionSheet<T>({
  required BuildContext context,
  required String title,
  required T currentValue,
  required List<_SheetOption<T>> options,
}) {
  return showModalBottomSheet<_SheetOption<T>>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    isScrollControlled: true,
    builder: (ctx) {
      final colors = ctx.vaultaColors;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
            ),
            child: GlassCard(
              elevated: true,
              borderRadius: VaultaRadii.sheet,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: colors.textSecondary.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      title,
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: options.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final opt = options[idx];
                        final isSelected = opt.value == currentValue;
                        return InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => Navigator.pop(ctx, opt),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? colors.primaryAccent
                                      .withValues(alpha: 0.12)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor:
                                      opt.color.withValues(alpha: 0.16),
                                  child: Icon(
                                    opt.icon,
                                    size: 18,
                                    color: opt.color,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    opt.label,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? colors.primaryAccent
                                          : colors.textPrimary,
                                    ),
                                  ),
                                ),
                                if (isSelected)
                                  Icon(
                                    Icons.check_rounded,
                                    color: colors.primaryAccent,
                                    size: 20,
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
  );
}

class _HistoryFilterPill extends StatelessWidget {
  const _HistoryFilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colors.primaryAccent : colors.glassSurface,
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          border: Border.all(
            color: selected ? colors.primaryAccent : colors.glassBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : colors.textPrimary,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white.withValues(alpha: 0.22)
                    : colors.glassBorder.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(VaultaRadii.pill),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

