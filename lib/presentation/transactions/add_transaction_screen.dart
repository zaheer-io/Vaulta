import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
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
import '../../domain/entities/account.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/saved_location.dart';
import '../../domain/entities/tag.dart';
import '../../domain/entities/transaction_record.dart';
import '../settings/manage_categories_tags_screen.dart';
import '../wallets/add_edit_account_screen.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';
import '../widgets/wheel_time_picker.dart';

class AddTransactionScreen extends ConsumerStatefulWidget {
  const AddTransactionScreen({
    super.key,
    this.initialType = TransactionType.expense,
    this.existingTransaction,
    this.existingTagIds = const [],
  });

  final TransactionType initialType;
  final TransactionRecord? existingTransaction;
  final List<String> existingTagIds;

  @override
  ConsumerState<AddTransactionScreen> createState() =>
      _AddTransactionScreenState();
}

class _AddTransactionScreenState extends ConsumerState<AddTransactionScreen>
    with TickerProviderStateMixin {
  late TransactionType _type;
  int _typeSlideDir = 1;
  bool _sidePanelOpen = false;
  late final AnimationController _panelCtrl;
  late final Animation<double> _panelAnim;
  late final AnimationController _calcCtrl;
  late final Animation<double> _calcAnim;
  bool _calcMode = false;
  String _calcExpr = '';
  String _amountText = '0';
  String? _accountId;
  String? _destinationAccountId;
  String? _categoryId;
  late DateTime _selectedDate;
  late TextEditingController _noteCtrl;
  late TextEditingController _extraNotesCtrl;
  late TextEditingController _transferAmountCtrl;
  late TextEditingController _locationCtrl;
  String? _paymentMethod;
  late Set<String> _selectedTagIds;
  File? _pendingReceiptFile;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _panelCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      reverseDuration: const Duration(milliseconds: 280),
    );
    _panelAnim = CurvedAnimation(
      parent: _panelCtrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOutCubic,
    );
    _calcCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
      reverseDuration: const Duration(milliseconds: 540),
    );
    _calcAnim = CurvedAnimation(
      parent: _calcCtrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    _calcCtrl.addStatusListener((status) {
      if (!mounted) return;
      if ((status == AnimationStatus.completed ||
              status == AnimationStatus.dismissed) &&
          ref.read(hapticFeedbackProvider)) {
        HapticFeedback.selectionClick();
      }
    });
    final existing = widget.existingTransaction;
    _type = existing?.type ?? widget.initialType;
    if (_type == TransactionType.creditCardSettlement) {
      _type = TransactionType.transfer;
    }
    if (existing != null) {
      final whole = existing.amountMinor ~/ 100;
      final frac = existing.amountMinor % 100;
      _amountText = frac == 0
          ? '$whole'
          : '$whole.${frac.toString().padLeft(2, '0')}';
    }
    _accountId = existing?.accountId;
    _destinationAccountId = existing?.destinationAccountId;
    _categoryId = existing?.categoryId;
    _selectedDate = existing?.transactionAt ?? DateTime.now();
    _noteCtrl = TextEditingController(text: existing?.description ?? '');
    _extraNotesCtrl = TextEditingController(text: existing?.notes ?? '');
    _transferAmountCtrl = TextEditingController(
      text: existing != null ? _amountText : '',
    );
    _locationCtrl = TextEditingController(text: existing?.locationText ?? '');
    _paymentMethod = existing?.paymentMethod;
    _selectedTagIds = {...widget.existingTagIds};
  }

  @override
  void dispose() {
    _panelCtrl.dispose();
    _calcCtrl.dispose();
    _noteCtrl.dispose();
    _extraNotesCtrl.dispose();
    _transferAmountCtrl.dispose();
    _locationCtrl.dispose();
    super.dispose();
  }

  Color _accentForType(VaultaColors colors) {
    switch (_type) {
      case TransactionType.income:
        return colors.income;
      case TransactionType.expense:
        return colors.expense;
      case TransactionType.transfer:
      case TransactionType.creditCardSettlement:
      case TransactionType.adjustment:
        return colors.transfer;
    }
  }

  void _toggleCalculator() {
    final haptics = ref.read(hapticFeedbackProvider);
    if (haptics) {
      HapticFeedback.mediumImpact();
    }
    setState(() {
      _calcMode = !_calcMode;
      if (_calcMode) {
        _calcExpr = _amountText != '0' ? _amountText : '';
        _calcCtrl.forward();
        if (haptics) {
          Future<void>.delayed(const Duration(milliseconds: 140), () {
            if (mounted && _calcMode) HapticFeedback.lightImpact();
          });
          Future<void>.delayed(const Duration(milliseconds: 280), () {
            if (mounted && _calcMode) HapticFeedback.lightImpact();
          });
        }
      } else {
        _calcCtrl.reverse();
      }
    });
  }

  void _onCalcKey(String key) {
    setState(() {
      if (key == 'AC') {
        _calcExpr = '';
        return;
      }
      if (key == '⌫') {
        if (_calcExpr.isNotEmpty) {
          _calcExpr = _calcExpr.substring(0, _calcExpr.length - 1);
        }
        return;
      }
      if (key == '=') {
        final val = _evaluateCalcExpression(_calcExpr);
        if (val != null) {
          _calcExpr = _formatCalcResult(val);
        }
        return;
      }
      const ops = ['+', '−', '×', '÷'];
      if (ops.contains(key)) {
        if (_calcExpr.isEmpty) {
          if (key == '−') _calcExpr = '−';
          return;
        }
        final last = _calcExpr[_calcExpr.length - 1];
        if (ops.contains(last)) {
          _calcExpr = '${_calcExpr.substring(0, _calcExpr.length - 1)}$key';
        } else {
          _calcExpr = '$_calcExpr$key';
        }
        return;
      }
      if (key == '%') {
        if (_calcExpr.isEmpty) return;
        final last = _calcExpr[_calcExpr.length - 1];
        if (!ops.contains(last) && last != '%') {
          _calcExpr = '$_calcExpr%';
        }
        return;
      }
      if (key == '.') {
        final lastOpIdx = _calcExpr.lastIndexOf(RegExp(r'[+\−×÷%]'));
        final currentNum =
            lastOpIdx == -1 ? _calcExpr : _calcExpr.substring(lastOpIdx + 1);
        if (currentNum.contains('.')) return;
        _calcExpr = currentNum.isEmpty ? '${_calcExpr}0.' : '$_calcExpr.';
        return;
      }
      _calcExpr = '$_calcExpr$key';
    });
  }

  String _formatCalcResult(double v) {
    final clamped = v < 0 ? 0.0 : v;
    final rounded = (clamped * 100).round() / 100.0;
    if ((rounded - rounded.roundToDouble()).abs() < 0.0001) {
      return rounded.round().toString();
    }
    final fixed = rounded.toStringAsFixed(2);
    return fixed.endsWith('0') ? fixed.substring(0, fixed.length - 1) : fixed;
  }

  double? _evaluateCalcExpression(String raw) {
    final s = raw.trim().replaceAll('×', '*').replaceAll('÷', '/').replaceAll('−', '-');
    if (s.isEmpty) return null;
    try {
      final tokens = <String>[];
      var i = 0;
      while (i < s.length) {
        final ch = s[i];
        if (ch == ' ') {
          i++;
          continue;
        }
        if ((ch == '-' && (tokens.isEmpty || '+-*/'.contains(tokens.last))) ||
            RegExp(r'[0-9.]').hasMatch(ch)) {
          final buf = StringBuffer(ch);
          i++;
          while (i < s.length && RegExp(r'[0-9.]').hasMatch(s[i])) {
            buf.write(s[i]);
            i++;
          }
          tokens.add(buf.toString());
        } else if ('+-*/%'.contains(ch)) {
          tokens.add(ch);
          i++;
        } else {
          return null;
        }
      }
      if (tokens.isEmpty) return null;
      // Resolve % first
      final afterPct = <String>[];
      for (final tok in tokens) {
        if (tok == '%' && afterPct.isNotEmpty) {
          final prev = double.tryParse(afterPct.removeLast());
          if (prev == null) return null;
          afterPct.add((prev / 100.0).toString());
        } else {
          afterPct.add(tok);
        }
      }
      while (afterPct.isNotEmpty && '+-*/'.contains(afterPct.last)) {
        afterPct.removeLast();
      }
      if (afterPct.isEmpty) return null;
      // Pass 1: * and /
      final pass1 = <String>[afterPct.first];
      for (var j = 1; j < afterPct.length - 1; j += 2) {
        final op = afterPct[j];
        final rhs = double.tryParse(afterPct[j + 1]);
        if (rhs == null) return null;
        if (op == '*' || op == '/') {
          final lhs = double.tryParse(pass1.removeLast());
          if (lhs == null) return null;
          if (op == '/' && rhs.abs() < 1e-12) return null;
          pass1.add((op == '*' ? lhs * rhs : lhs / rhs).toString());
        } else {
          pass1.add(op);
          pass1.add(rhs.toString());
        }
      }
      // Pass 2: + and -
      final firstAcc = double.tryParse(pass1.first);
      if (firstAcc == null) return null;
      double acc = firstAcc;
      for (var j = 1; j < pass1.length - 1; j += 2) {
        final op = pass1[j];
        final rhs = double.tryParse(pass1[j + 1]);
        if (rhs == null) return null;
        if (op == '+') acc += rhs;
        if (op == '-') acc -= rhs;
      }
      if (acc.isNaN || acc.isInfinite) return null;
      return acc;
    } catch (_) {
      return null;
    }
  }

  void _applyCalculatorToTransaction() {
    final evaluated = _evaluateCalcExpression(_calcExpr);
    if (ref.read(hapticFeedbackProvider)) {
      HapticFeedback.mediumImpact();
    }
    setState(() {
      if (evaluated != null && evaluated > 0) {
        _amountText = _formatCalcResult(evaluated);
      } else if (_calcExpr.trim().isEmpty) {
        _amountText = '0';
      }
      _calcMode = false;
      _calcCtrl.reverse();
    });
  }

  void _onKeypadTap(String key) {
    setState(() {
      if (key == '⌫') {
        if (_amountText.length <= 1) {
          _amountText = '0';
        } else {
          _amountText = _amountText.substring(0, _amountText.length - 1);
        }
        return;
      }
      if (key == '.') {
        if (!_amountText.contains('.')) {
          _amountText = '$_amountText.';
        }
        return;
      }
      if (_amountText.contains('.')) {
        final parts = _amountText.split('.');
        if (parts[1].length >= 2) return;
      }
      if (_amountText == '0') {
        _amountText = key;
      } else if (_amountText.length < 10) {
        _amountText = '$_amountText$key';
      }
    });
  }

  Future<void> _save(List<Account> accounts, List<CategoryEntity> categories) async {
    final rawAmount =
        _type == TransactionType.transfer ? _transferAmountCtrl.text : _amountText;
    int amountMinor;
    try {
      amountMinor = Money.parseToMinor(rawAmount);
    } catch (_) {
      _showError('Enter a valid amount');
      return;
    }
    if (amountMinor <= 0) {
      _showError('Amount must be greater than zero');
      return;
    }

    final activeAccounts = accounts.where((a) => !a.isArchived).toList();
    if (activeAccounts.isEmpty) {
      _showError('Create an account first');
      return;
    }

    final sourceId = _accountId ?? activeAccounts.first.id;

    if (_type == TransactionType.transfer) {
      final destCandidates =
          activeAccounts.where((a) => a.id != sourceId).toList();
      if (destCandidates.isEmpty) {
        _showError('Add a second account to make a transfer');
        return;
      }
      final destId = _destinationAccountId ?? destCandidates.first.id;
      if (destId == sourceId) {
        _showError('Source and destination accounts must be different');
        return;
      }
      final destAcc = activeAccounts.firstWhere((a) => a.id == destId);
      final effectiveType = destAcc.type.isLiability
          ? TransactionType.creditCardSettlement
          : TransactionType.transfer;

      await _commitSave(
        type: effectiveType,
        amountMinor: amountMinor,
        accountId: sourceId,
        destinationAccountId: destId,
        categoryId: null,
      );
      return;
    }

    final catType = _type == TransactionType.income ? 'income' : 'expense';
    final filteredCats = categories.where((c) => c.type == catType).toList();
    final catId = _categoryId != null && filteredCats.any((c) => c.id == _categoryId)
        ? _categoryId!
        : (filteredCats.isNotEmpty ? filteredCats.first.id : null);

    if (catId == null) {
      _showError('Select a category');
      return;
    }

    await _commitSave(
      type: _type,
      amountMinor: amountMinor,
      accountId: sourceId,
      destinationAccountId: null,
      categoryId: catId,
    );
  }

  Future<void> _commitSave({
    required TransactionType type,
    required int amountMinor,
    required String accountId,
    required String? destinationAccountId,
    required String? categoryId,
  }) async {
    final repo = ref.read(walletRepositoryProvider);
    if (widget.existingTransaction == null) {
      final likelyDup = await repo.hasLikelyDuplicate(
        type: type,
        amountMinor: amountMinor,
        accountId: accountId,
        transactionAt: _selectedDate,
        description: _noteCtrl.text,
      );
      if (likelyDup && mounted) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Possible Duplicate'),
            content: const Text(
              'A matching transaction for this account and date already exists. Save anyway?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save Anyway'),
              ),
            ],
          ),
        );
        if (proceed != true) return;
      }
    }

    setState(() => _saving = true);
    try {
      final saved = await repo.saveTransaction(
        existingId: widget.existingTransaction?.id,
        type: type,
        amountMinor: amountMinor,
        accountId: accountId,
        destinationAccountId: destinationAccountId,
        categoryId: categoryId,
        description: _noteCtrl.text,
        notes: _extraNotesCtrl.text.trim().isEmpty
            ? null
            : _extraNotesCtrl.text.trim(),
        paymentMethod: _paymentMethod,
        transactionAt: _selectedDate,
        locationText:
            _locationCtrl.text.trim().isEmpty ? null : _locationCtrl.text.trim(),
        tagIds: _selectedTagIds.toList(),
      );
      if (_pendingReceiptFile != null) {
        final stored = await ref
            .read(receiptStorageProvider)
            .saveReceiptFile(_pendingReceiptFile!);
        await repo.addAttachment(
          transactionId: saved.id,
          localPath: stored.relativeName,
          mimeType: 'image/jpeg',
          fileSize: stored.fileSize,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _showError(e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String message) {
    VaultaToast.warning(context, message);
  }

  void _setSidePanelOpen(bool open) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() => _sidePanelOpen = open);
    if (disableAnimations) {
      _panelCtrl.value = open ? 1.0 : 0.0;
    } else if (open) {
      _panelCtrl.forward();
    } else {
      _panelCtrl.reverse();
    }
  }

  void _switchType(TransactionType next, bool hapticsEnabled) {
    if (_type == next) return;
    if (hapticsEnabled) {
      HapticFeedback.selectionClick();
    }
    _setSidePanelOpen(false);
    setState(() {
      _typeSlideDir = next.index >= _type.index ? 1 : -1;
      _type = next;
      if (next != TransactionType.transfer) {
        _categoryId = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final accent = _accentForType(colors);
    final accounts = (ref.watch(accountsStreamProvider).value ?? [])
        .where((a) => !a.isArchived)
        .toList();
    final categories = ref.watch(categoriesStreamProvider).value ?? [];
    final tags = ref.watch(tagsStreamProvider).value ?? [];

    final selectedAccount = accounts.isEmpty
        ? null
        : accounts.firstWhere(
            (a) => a.id == _accountId,
            orElse: () => accounts.first,
          );

    final catType = _type == TransactionType.income ? 'income' : 'expense';
    final filteredCats = categories.where((c) => c.type == catType).toList();
    final selectedCat = filteredCats.isEmpty
        ? null
        : filteredCats.firstWhere(
            (c) => c.id == _categoryId,
            orElse: () => filteredCats.first,
          );

    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final panelWidth = (screenWidth * 0.80).clamp(264.0, 344.0);
    final allowSidePanel = _type != TransactionType.transfer;

    return VaultaBackdrop(
      accentGlow: accent,
      child: ClipRect(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: !allowSidePanel
              ? null
              : (details) {
                  final delta = -details.delta.dx / panelWidth;
                  _panelCtrl.value =
                      (_panelCtrl.value + delta).clamp(0.0, 1.0);
                },
          onHorizontalDragEnd: !allowSidePanel
              ? null
              : (details) {
                  final vx = details.primaryVelocity ?? 0;
                  if (vx < -220) {
                    _setSidePanelOpen(true);
                  } else if (vx > 220) {
                    _setSidePanelOpen(false);
                  } else {
                    _setSidePanelOpen(_panelCtrl.value >= 0.42);
                  }
                },
          child: AnimatedBuilder(
            animation: _panelAnim,
            builder: (context, child) {
              final t = allowSidePanel ? _panelAnim.value : 0.0;
              final mainScale = 1.0 - (0.06 * t);
              final mainOffsetX = -panelWidth * 0.86 * t;
              final mainRadius = 26.0 * t;
              final panelOffsetX = panelWidth * (1.0 - t);
              final panelScale = 0.96 + (0.04 * t);
              final panelOpacity = (0.35 + (0.65 * t)).clamp(0.0, 1.0);

              return Stack(
                children: [
                  // Main Transaction Screen with GPU depth, scale & rounded corners
                  Positioned.fill(
                    child: Transform.translate(
                      offset: Offset(mainOffsetX, 0),
                      child: Transform.scale(
                        scale: mainScale,
                        alignment: Alignment.centerRight,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(mainRadius),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              GestureDetector(
                                onTap: _sidePanelOpen
                                    ? () => _setSidePanelOpen(false)
                                    : null,
                                child: AbsorbPointer(
                                  absorbing: _sidePanelOpen,
                                  child: child,
                                ),
                              ),
                              if (t > 0.01)
                                IgnorePointer(
                                  ignoring: !_sidePanelOpen,
                                  child: GestureDetector(
                                    onTap: () => _setSidePanelOpen(false),
                                    child: Container(
                                      color: Colors.black
                                          .withValues(alpha: 0.16 * t),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Side Panel slides & scales smoothly from the right
                  if (allowSidePanel && (t > 0.001 || _sidePanelOpen))
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: panelWidth,
                      child: IgnorePointer(
                        ignoring: !_sidePanelOpen && t < 0.5,
                        child: Transform.translate(
                          offset: Offset(panelOffsetX, 0),
                          child: Transform.scale(
                            scale: panelScale,
                            alignment: Alignment.centerLeft,
                            child: Opacity(
                              opacity: panelOpacity,
                              child: Material(
                                color: Colors.transparent,
                                child: _DetailsSidePanel(
                                  accent: accent,
                                  noteCtrl: _noteCtrl,
                                  extraNotesCtrl: _extraNotesCtrl,
                                  locationCtrl: _locationCtrl,
                                  paymentMethod: _paymentMethod,
                                  onPaymentMethodChanged: (m) =>
                                      setState(() => _paymentMethod = m),
                                  selectedTagCount: _selectedTagIds.length,
                                  selectedTagNames: tags
                                      .where(
                                        (t) => _selectedTagIds.contains(t.id),
                                      )
                                      .map((t) => '#${t.name}')
                                      .toList(),
                                  receiptFile: _pendingReceiptFile,
                                  onPickTags: () => _pickTags(tags),
                                  onPickReceipt: _pickReceipt,
                                  onRemoveReceipt: () => setState(
                                    () => _pendingReceiptFile = null,
                                  ),
                                  onEditLocation: _editLocation,
                                  onClose: () => _setSidePanelOpen(false),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
            child: Scaffold(
                    backgroundColor: Colors.transparent,
                    appBar: AppBar(
                      title: Text(
                        widget.existingTransaction == null
                            ? 'Add Transaction'
                            : 'Edit Transaction',
                      ),
                    ),
                    body: SafeArea(
                      child: Stack(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _TypeSegmentedBar(
                                  selected: _type,
                                  incomeColor: colors.income,
                                  expenseColor: colors.expense,
                                  transferColor: colors.transfer,
                                  disableAnimations: disableAnimations,
                                  onChanged: (next) => _switchType(
                                    next,
                                    ref.read(hapticFeedbackProvider),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Expanded(
                                  child: AnimatedSwitcher(
                                    duration: disableAnimations
                                        ? Duration.zero
                                        : const Duration(milliseconds: 340),
                                    switchInCurve: Curves.easeOutQuart,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, animation) {
                                      if (disableAnimations) return child;
                                      final beginOffset = Offset(
                                        0.14 * _typeSlideDir,
                                        0,
                                      );
                                      return FadeTransition(
                                        opacity: animation,
                                        child: SlideTransition(
                                          position: Tween<Offset>(
                                            begin: beginOffset,
                                            end: Offset.zero,
                                          ).animate(animation),
                                          child: ScaleTransition(
                                            scale: Tween<double>(
                                              begin: 0.96,
                                              end: 1.0,
                                            ).animate(animation),
                                            child: child,
                                          ),
                                        ),
                                      );
                                    },
                                    child: KeyedSubtree(
                                      key: ValueKey(_type),
                                      child: _type == TransactionType.transfer
                                          ? SingleChildScrollView(
                                              child: _buildTransferBody(
                                                context,
                                                colors,
                                                accounts,
                                                selectedAccount,
                                              ),
                                            )
                                          : _buildIncomeExpenseBody(
                                              context,
                                              colors,
                                              accent,
                                              accounts,
                                              selectedAccount,
                                              filteredCats,
                                              selectedCat,
                                            ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                AnimatedBuilder(
                                  animation: _calcAnim,
                                  builder: (context, _) {
                                    final t = disableAnimations
                                        ? (_calcMode ? 1.0 : 0.0)
                                        : _calcAnim.value.clamp(0.0, 1.0);
                                    final btnColor = Color.lerp(
                                          accent,
                                          colors.primaryAccent,
                                          t,
                                        ) ??
                                        accent;
                                    final showAddFace = t >= 0.5;
                                    final flipX = t * math.pi;
                                    final calcVal = showAddFace
                                        ? _evaluateCalcExpression(_calcExpr)
                                        : null;
                                    final saveLabel = _saving
                                        ? 'Saving...'
                                        : (_type == TransactionType.income
                                            ? 'Save Income'
                                            : (_type == TransactionType.expense
                                                ? 'Save Expense'
                                                : 'Save Transfer'));
                                    final addLabel =
                                        calcVal != null && calcVal > 0
                                            ? 'Add ₹${_formatCalcResult(calcVal)} to Transaction'
                                            : 'Add to Transaction';

                                    return Transform(
                                      alignment: Alignment.center,
                                      transform: Matrix4.identity()
                                        ..setEntry(3, 2, 0.0012)
                                        ..rotateX(flipX),
                                      child: Transform(
                                        alignment: Alignment.center,
                                        transform: showAddFace
                                            ? (Matrix4.identity()
                                              ..rotateX(math.pi))
                                            : Matrix4.identity(),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: btnColor,
                                            borderRadius: BorderRadius.circular(
                                              VaultaRadii.pill,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: btnColor.withValues(
                                                  alpha: 0.32,
                                                ),
                                                blurRadius: 14,
                                                offset: const Offset(0, 5),
                                              ),
                                            ],
                                          ),
                                          child: FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  Colors.transparent,
                                              shadowColor: Colors.transparent,
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                vertical: 16,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                  VaultaRadii.pill,
                                                ),
                                              ),
                                            ),
                                            onPressed: _saving
                                                ? null
                                                : (_calcMode
                                                    ? _applyCalculatorToTransaction
                                                    : () => _save(
                                                        accounts, categories)),
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Icon(
                                                  showAddFace
                                                      ? Icons.add_circle_outline_rounded
                                                      : Icons.check_circle_outline_rounded,
                                                  size: 20,
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  showAddFace
                                                      ? addLabel
                                                      : saveLabel,
                                                  style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w700,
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
                              ],
                            ),
                          ),
                          // Static-color right-edge tab button (clear in both Light & Dark)
                          if (allowSidePanel)
                            Positioned(
                              right: 0,
                              top: 132,
                              child: _StaticEdgeTab(
                                isOpen: _sidePanelOpen,
                                color: colors.primaryAccent,
                                onTap: () => _setSidePanelOpen(!_sidePanelOpen),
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
  }

  Widget _buildIncomeExpenseBody(
    BuildContext context,
    VaultaColors colors,
    Color accent,
    List<Account> accounts,
    Account? selectedAccount,
    List<CategoryEntity> filteredCats,
    CategoryEntity? selectedCat,
  ) {
    return Column(
      children: [
        Expanded(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '₹$_amountText',
                        style: Theme.of(context)
                            .textTheme
                            .headlineLarge
                            ?.copyWith(
                              fontSize: 68,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      if (!_amountText.contains('.'))
                        TextSpan(
                          text: '.00',
                          style: Theme.of(context)
                              .textTheme
                              .headlineLarge
                              ?.copyWith(
                                fontSize: 38,
                                fontWeight: FontWeight.w600,
                                color: colors.textSecondary
                                    .withValues(alpha: 0.55),
                              ),
                        ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
        // Morphing Toggle Pill (rotates icon 90° and smoothly shifts color)
        Center(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: AnimatedBuilder(
              animation: _calcAnim,
              builder: (context, _) {
                final t = _calcAnim.value.clamp(0.0, 1.0);
                final pillBg = Color.lerp(
                      colors.glassSurface,
                      colors.primaryAccent.withValues(alpha: 0.14),
                      t,
                    ) ??
                    colors.glassSurface;
                final pillBorder = Color.lerp(
                      colors.glassBorder,
                      colors.primaryAccent.withValues(alpha: 0.55),
                      t,
                    ) ??
                    colors.glassBorder;
                final iconColor = Color.lerp(
                      colors.textSecondary,
                      colors.primaryAccent,
                      t,
                    ) ??
                    colors.textSecondary;
                final textColor = Color.lerp(
                      colors.textPrimary,
                      colors.primaryAccent,
                      t,
                    ) ??
                    colors.textPrimary;

                return InkWell(
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  onTap: _toggleCalculator,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: pillBg,
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      border: Border.all(color: pillBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.rotate(
                          angle: t * (math.pi / 2),
                          child: Icon(
                            t >= 0.5
                                ? Icons.dialpad_rounded
                                : Icons.calculate_rounded,
                            size: 16,
                            color: iconColor,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          t >= 0.5 ? 'Back to Keypad' : 'Calculator',
                          style:
                              Theme.of(context).textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: textColor,
                                  ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        // Transformer Choreography: 3D Split-Flap Top Card + FLIP Voxel Keypad
        AnimatedBuilder(
          animation: _calcAnim,
          builder: (context, _) {
            final t = _calcAnim.value.clamp(0.0, 1.0);
            final calcResult = _calcExpr.isEmpty
                ? null
                : _evaluateCalcExpression(_calcExpr);
            final previewText =
                calcResult != null ? _formatCalcResult(calcResult) : null;

            // 3D Y-axis Split-Flap flip for the top metadata card <-> formula box
            final flipAngle = t * math.pi;
            final showBack = t >= 0.5;
            final frontHeight = 136.0;
            final backHeight = 84.0;
            final cardHeight =
                lerpDouble(frontHeight, backHeight, Curves.easeInOutCubic.transform(t)) ??
                    frontHeight;

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: double.infinity,
                  height: cardHeight,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.001)
                      ..rotateY(flipAngle),
                    child: showBack
                        ? Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()..rotateY(math.pi),
                            child: GlassCard(
                              level: GlassSurfaceLevel.glass,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: SizedBox(
                                width: double.infinity,
                                child: Row(
                                  children: [
                                    // Quick '%' operator pill on the left
                                    Material(
                                      color: colors.primaryAccent
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(14),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: () {
                                          if (ref.read(hapticFeedbackProvider)) {
                                            HapticFeedback.lightImpact();
                                          }
                                          _onCalcKey('%');
                                        },
                                        child: Container(
                                          width: 44,
                                          height: 48,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            border: Border.all(
                                              color: colors.primaryAccent
                                                  .withValues(alpha: 0.30),
                                            ),
                                          ),
                                          child: Text(
                                            '%',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                  color: colors.primaryAccent,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            reverse: true,
                                            child: Text(
                                              _calcExpr.isNotEmpty
                                                  ? _calcExpr
                                                  : '0',
                                              maxLines: 1,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                    letterSpacing: 0.5,
                                                    color: _calcExpr.isNotEmpty
                                                        ? colors.textPrimary
                                                        : colors.textSecondary
                                                            .withValues(
                                                                alpha: 0.6),
                                                  ),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            previewText != null
                                                ? '= ₹$previewText'
                                                : '= ₹0',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .headlineSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                  color: previewText != null
                                                      ? colors.primaryAccent
                                                      : colors.textSecondary
                                                          .withValues(
                                                              alpha: 0.55),
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : GlassCard(
                            level: GlassSurfaceLevel.standard,
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: _CompactSelector(
                                        icon: selectedCat != null
                                            ? categoryIconFor(selectedCat.icon)
                                            : Icons.category_rounded,
                                        iconColor: selectedCat != null
                                            ? Color(selectedCat.color)
                                            : accent,
                                        label: 'Category',
                                        value: selectedCat?.name ?? 'Select',
                                        onTap: () =>
                                            _pickCategory(filteredCats),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _CompactSelector(
                                        icon: Icons
                                            .account_balance_wallet_rounded,
                                        iconColor: colors.primaryAccent,
                                        label: 'Account',
                                        value:
                                            selectedAccount?.name ?? 'Select',
                                        onTap: () =>
                                            _pickAccount(accounts, (id) {
                                          setState(() => _accountId = id);
                                        }),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                _CompactSelector(
                                  icon: Icons.schedule_rounded,
                                  iconColor: colors.transfer,
                                  label: 'Date & Time',
                                  value: DateFormat('dd MMM yyyy • hh:mm a')
                                      .format(_selectedDate),
                                  onTap: _pickDateTime,
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                _TransformerMorphKeypad(
                  progress: t,
                  accent: colors.primaryAccent,
                  hapticsEnabled: ref.watch(hapticFeedbackProvider),
                  onKeypadKey: _onKeypadTap,
                  onCalcKey: _onCalcKey,
                  onConfirm: () => _save(accounts, filteredCats),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildTransferBody(
    BuildContext context,
    VaultaColors colors,
    List<Account> accounts,
    Account? sourceAccount,
  ) {
    final destCandidates =
        accounts.where((a) => a.id != sourceAccount?.id).toList();
    final destAccount = destCandidates.isEmpty
        ? null
        : destCandidates.firstWhere(
            (a) => a.id == _destinationAccountId,
            orElse: () => destCandidates.first,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              _DetailRow(
                icon: Icons.account_balance_rounded,
                iconColor: colors.primaryAccent,
                label: 'From Account',
                value: sourceAccount?.name ?? 'Select',
                onTap: () => _pickAccount(accounts, (id) {
                  setState(() => _accountId = id);
                }),
              ),
              const SizedBox(height: 4),
              IconButton.filledTonal(
                tooltip: 'Swap accounts',
                onPressed: sourceAccount != null && destAccount != null
                    ? () {
                        setState(() {
                          final oldSource = sourceAccount.id;
                          _accountId = destAccount.id;
                          _destinationAccountId = oldSource;
                        });
                      }
                    : null,
                icon: const Icon(Icons.swap_vert_rounded),
              ),
              const SizedBox(height: 4),
              _DetailRow(
                icon: Icons.account_balance_wallet_rounded,
                iconColor: colors.transfer,
                label: 'To Account',
                value: destAccount?.name ?? 'Add 2nd wallet',
                onTap: () => _pickAccount(destCandidates, (id) {
                  setState(() => _destinationAccountId = id);
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: TextField(
            controller: _transferAmountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: Theme.of(context).textTheme.headlineMedium,
            decoration: const InputDecoration(
              labelText: 'Amount',
              prefixText: '₹ ',
              border: InputBorder.none,
            ),
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            children: [
              _DetailRow(
                icon: Icons.schedule_rounded,
                iconColor: colors.transfer,
                label: 'Date & Time',
                value: DateFormat('dd MMM yyyy • hh:mm a').format(_selectedDate),
                onTap: _pickDateTime,
              ),
              const Divider(height: 1),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  icon: Icon(Icons.edit_note_rounded),
                  hintText: 'Add note',
                  border: InputBorder.none,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _pickCategory(List<CategoryEntity> cats) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = ctx.vaultaColors;
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
            ),
            child: GlassCard(
              elevated: true,
              borderRadius: VaultaRadii.sheet,
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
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
                        color: colors.textSecondary.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Select Category',
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () {
                              Navigator.pop(ctx);
                              Navigator.of(context).push(
                                VaultaPageRoute(
                                  builder: (_) =>
                                      const ManageCategoriesTagsScreen(),
                                ),
                              );
                            },
                            child: const Text('Manage'),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _createNewCategory();
                            },
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('New'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: Consumer(
                      builder: (ctx, ref, _) {
                        final catType = _type == TransactionType.income
                            ? 'income'
                            : 'expense';
                        final liveCats = (ref
                                    .watch(categoriesStreamProvider)
                                    .value ??
                                cats)
                            .where((c) => c.type == catType)
                            .toList();
                        return ListView(
                          shrinkWrap: true,
                          children: [
                            for (final c in liveCats)
                              ListTile(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                leading: CircleAvatar(
                                  backgroundColor:
                                      Color(c.color).withValues(alpha: 0.2),
                                  child: Icon(
                                    categoryIconFor(c.icon),
                                    color: Color(c.color),
                                  ),
                                ),
                                title: Text(c.name),
                                trailing: _categoryId == c.id
                                    ? Icon(
                                        Icons.check_circle_rounded,
                                        color: colors.primaryAccent,
                                      )
                                    : null,
                                onTap: () {
                                  setState(() => _categoryId = c.id);
                                  Navigator.pop(ctx);
                                },
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _createNewCategory() async {
    final nameCtrl = TextEditingController();
    const swatches = [
      0xFF2878F0,
      0xFF21C997,
      0xFFF04475,
      0xFF7957F5,
      0xFFF6B94A,
      0xFF0EA5E9,
    ];
    var selectedColor =
        _type == TransactionType.income ? 0xFF21C997 : 0xFFF04475;
    var selectedIcon = kCategoryIconOptions.first.key;

    final created = await showDialog<CategoryEntity>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            _type == TransactionType.income
                ? 'New Income Category'
                : 'New Expense Category',
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Category Name',
                      hintText: 'e.g. Fuel, Freelance',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    children: [
                      for (final c in swatches)
                        GestureDetector(
                          onTap: () => setDialogState(() => selectedColor = c),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: Color(c),
                              shape: BoxShape.circle,
                              border: selectedColor == c
                                  ? Border.all(color: Colors.white, width: 2.5)
                                  : null,
                            ),
                            child: selectedColor == c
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
                  const SizedBox(height: 14),
                  Text(
                    'Icon',
                    style: Theme.of(ctx).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 170,
                    child: GridView.builder(
                      shrinkWrap: true,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 5,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                      ),
                      itemCount: kCategoryIconOptions.length,
                      itemBuilder: (_, idx) {
                        final opt = kCategoryIconOptions[idx];
                        final isSel = selectedIcon == opt.key;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () =>
                              setDialogState(() => selectedIcon = opt.key),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: isSel
                                  ? Color(selectedColor).withValues(alpha: 0.18)
                                  : Colors.transparent,
                              border: Border.all(
                                color: isSel
                                    ? Color(selectedColor)
                                    : Theme.of(ctx).dividerColor,
                              ),
                            ),
                            child: Icon(
                              opt.icon,
                              size: 20,
                              color: isSel ? Color(selectedColor) : null,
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
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final catType =
                    _type == TransactionType.income ? 'income' : 'expense';
                final cat = await ref
                    .read(walletRepositoryProvider)
                    .createCategory(
                      name: name,
                      type: catType,
                      icon: selectedIcon,
                      color: selectedColor,
                    );
                if (ctx.mounted) Navigator.pop(ctx, cat);
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (created != null && mounted) {
      setState(() => _categoryId = created.id);
    }
  }

  Future<void> _pickAccount(
    List<Account> accounts,
    ValueChanged<String> onSelected,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = ctx.vaultaColors;
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
            ),
            child: GlassCard(
              elevated: true,
              borderRadius: VaultaRadii.sheet,
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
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
                        color: colors.textSecondary.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Select Wallet',
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const AddEditAccountScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('New'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (accounts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        children: [
                          Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 36,
                            color: colors.textSecondary,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Add a second wallet to transfer between accounts.',
                            textAlign: TextAlign.center,
                            style: Theme.of(ctx).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const AddEditAccountScreen(),
                                ),
                              );
                            },
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Add Second Wallet'),
                          ),
                        ],
                      ),
                    )
                  else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final a in accounts)
                            ListTile(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              leading: CircleAvatar(
                                backgroundColor: Color(a.colorValue)
                                    .withValues(alpha: 0.18),
                                child: Icon(
                                  Icons.account_balance_wallet_rounded,
                                  color: Color(a.colorValue),
                                ),
                              ),
                              title: Text(a.name),
                              subtitle: Text(a.type.name),
                              trailing: _accountId == a.id
                                  ? Icon(
                                      Icons.check_circle_rounded,
                                      color: colors.primaryAccent,
                                    )
                                  : null,
                              onTap: () {
                                onSelected(a.id);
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
      },
    );
  }

  Future<void> _pickDateTime() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showWheelTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_selectedDate),
      title: 'Transaction Time',
    );
    setState(() {
      _selectedDate = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime?.hour ?? _selectedDate.hour,
        pickedTime?.minute ?? _selectedDate.minute,
      );
    });
  }

  Future<void> _pickTags(List<TagEntity> existingTags) async {
    final newTagCtrl = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final colors = ctx.vaultaColors;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              0,
              14,
              MediaQuery.of(ctx).viewInsets.bottom + 18,
            ),
            child: GlassCard(
              elevated: true,
              borderRadius: VaultaRadii.sheet,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                        'Labels & Tags',
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.of(context).push(
                            VaultaPageRoute(
                              builder: (_) =>
                                  const ManageCategoriesTagsScreen(),
                            ),
                          );
                        },
                        child: const Text('Manage'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Consumer(
                    builder: (ctx, ref, _) {
                      final liveTags =
                          ref.watch(tagsStreamProvider).value ?? existingTags;
                      if (liveTags.isEmpty) {
                        return Text(
                          'No labels yet. Create your first label below.',
                          style: Theme.of(ctx).textTheme.bodyMedium,
                        );
                      }
                      return Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final tag in liveTags)
                            Builder(
                              builder: (context) {
                                final isSel = _selectedTagIds.contains(tag.id);
                                final tc = Color(tag.color);
                                return GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      if (isSel) {
                                        _selectedTagIds.remove(tag.id);
                                      } else {
                                        _selectedTagIds.add(tag.id);
                                      }
                                    });
                                    setModalState(() {});
                                  },
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tc.withValues(
                                        alpha: isSel ? 0.22 : 0.10,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        VaultaRadii.pill,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isSel) ...[
                                          Icon(
                                            Icons.check_rounded,
                                            size: 15,
                                            color: tc,
                                          ),
                                          const SizedBox(width: 5),
                                        ],
                                        Text(
                                          '#${tag.name}',
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: tc,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: newTagCtrl,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            hintText: 'Create new label',
                            prefixIcon: const Icon(Icons.tag_rounded, size: 18),
                            filled: true,
                            fillColor: Theme.of(ctx).brightness ==
                                    Brightness.dark
                                ? Colors.white.withValues(alpha: 0.08)
                                : const Color(0xFFF1F3F5),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final name = newTagCtrl.text
                              .trim()
                              .replaceFirst(RegExp(r'^#+'), '');
                          if (name.isEmpty) return;
                          final created = await ref
                              .read(walletRepositoryProvider)
                              .createTag(name: name);
                          newTagCtrl.clear();
                          setState(() => _selectedTagIds.add(created.id));
                          setModalState(() {});
                        },
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<bool> _ensureCameraPermission() async {
    try {
      var status = await Permission.camera.status;
      if (status.isGranted) return true;
      status = await Permission.camera.request();
      if (status.isGranted) return true;
      if (status.isPermanentlyDenied && mounted) {
        final open = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Camera Permission Needed'),
            content: const Text(
              'Allow camera access in Settings to scan or photograph receipts.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Open Settings'),
              ),
            ],
          ),
        );
        if (open == true) await openAppSettings();
      } else if (mounted) {
        _showError('Camera permission is required to scan receipts.');
      }
      return false;
    } on MissingPluginException {
      if (mounted) {
        _showError(
          'Please stop and re-run the app (full rebuild) to activate camera permissions.',
        );
      }
      return false;
    } catch (e) {
      if (mounted) _showError('Camera permission error: $e');
      return false;
    }
  }

  Future<void> _scanReceiptWithGoogle() async {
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
      if (images != null && images.isNotEmpty && mounted) {
        setState(() => _pendingReceiptFile = File(images.first));
      }
    } on MissingPluginException {
      if (mounted) {
        _showError(
          'Please stop and re-run the app (full rebuild) to enable receipt scanning.',
        );
      }
    } catch (e) {
      // Fallback to standard camera capture if ML Kit Play Services is unavailable
      if (mounted) {
        _showError('Smart scanner unavailable ($e). Opening camera...');
        await _pickReceiptImage(ImageSource.camera);
      }
    } finally {
      await scanner.close();
    }
  }

  Future<void> _pickReceiptImage(ImageSource source) async {
    if (source == ImageSource.camera && !await _ensureCameraPermission()) {
      return;
    }
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked != null && mounted) {
        setState(() => _pendingReceiptFile = File(picked.path));
      }
    } catch (e) {
      if (mounted) _showError('Could not access ${source.name}: $e');
    }
  }

  void _showReceiptLightbox(File file) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.center,
          children: [
            InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.file(file, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickReceipt() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = ctx.vaultaColors;
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
          child: GlassCard(
            elevated: true,
            borderRadius: VaultaRadii.sheet,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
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
                      color: colors.textSecondary.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: colors.primaryAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.receipt_long_rounded,
                        color: colors.primaryAccent,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bill & Receipt Attachment',
                            style: Theme.of(ctx).textTheme.titleLarge,
                          ),
                          Text(
                            _pendingReceiptFile != null
                                ? 'Tap image to zoom full screen'
                                : 'Scan or attach a photo of your bill',
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                  color: colors.textSecondary,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_pendingReceiptFile != null) ...[
                  GestureDetector(
                    onTap: () => _showReceiptLightbox(_pendingReceiptFile!),
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.file(
                            _pendingReceiptFile!,
                            height: 170,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                        ),
                        Positioned(
                          bottom: 10,
                          left: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.zoom_in_rounded,
                                  color: Colors.white,
                                  size: 15,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Preview',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.primaryAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.document_scanner_rounded,
                      color: colors.primaryAccent,
                      size: 20,
                    ),
                  ),
                  title: const Text('Scan Receipt (Auto-Crop)'),
                  subtitle: const Text('Smart paper edge detection & crop'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _scanReceiptWithGoogle();
                  },
                ),
                ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.income.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.photo_camera_rounded,
                      color: colors.income,
                      size: 20,
                    ),
                  ),
                  title: const Text('Take Photo'),
                  subtitle: const Text('Capture with camera'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickReceiptImage(ImageSource.camera);
                  },
                ),
                ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.transfer.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.photo_library_rounded,
                      color: colors.transfer,
                      size: 20,
                    ),
                  ),
                  title: const Text('Upload from Gallery'),
                  subtitle: const Text('Choose an existing photo'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickReceiptImage(ImageSource.gallery);
                  },
                ),
                if (_pendingReceiptFile != null)
                  ListTile(
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: colors.expense.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        color: colors.expense,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      'Remove Receipt',
                      style: TextStyle(color: colors.expense),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() => _pendingReceiptFile = null);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _editLocation() async {
    final newLocCtrl = TextEditingController();
    var saveToList = true;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = ctx.vaultaColors;
        return StatefulBuilder(
          builder: (ctx, setModalState) => Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              0,
              14,
              MediaQuery.of(ctx).viewInsets.bottom + 18,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
              ),
              child: GlassCard(
                elevated: true,
                borderRadius: VaultaRadii.sheet,
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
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
                          color: colors.textSecondary.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Select Location',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_locationCtrl.text.trim().isNotEmpty)
                              TextButton(
                                onPressed: () {
                                  _locationCtrl.clear();
                                  Navigator.pop(ctx);
                                },
                                child: const Text('Clear'),
                              ),
                            TextButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                                Navigator.of(context).push(
                                  VaultaPageRoute(
                                    builder: (_) =>
                                        const ManageCategoriesTagsScreen(
                                      initialTab: 2,
                                    ),
                                  ),
                                );
                              },
                              child: const Text('Manage'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: Consumer(
                        builder: (ctx, ref, _) {
                          final rawLocs =
                              ref.watch(savedLocationsStreamProvider).value ??
                                  const <SavedLocation>[];
                          final savedLocs = List<SavedLocation>.from(rawLocs)
                            ..sort((a, b) {
                              final am = a.matchesTime(_selectedDate) ? 0 : 1;
                              final bm = b.matchesTime(_selectedDate) ? 0 : 1;
                              if (am != bm) return am.compareTo(bm);
                              return a.name
                                  .toLowerCase()
                                  .compareTo(b.name.toLowerCase());
                            });
                          final activeName = _locationCtrl.text.trim();
                          return ListView(
                            shrinkWrap: true,
                            children: [
                              for (final loc in savedLocs)
                                ListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  leading: CircleAvatar(
                                    backgroundColor: Color(loc.color)
                                        .withValues(alpha: 0.18),
                                    child: Icon(
                                      Icons.location_on_rounded,
                                      color: Color(loc.color),
                                    ),
                                  ),
                                  title: Row(
                                    children: [
                                      Flexible(child: Text(loc.name)),
                                      if (loc.matchesTime(_selectedDate)) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Color(loc.color)
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'Suggested now',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(loc.color),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  subtitle: (loc.address != null &&
                                          loc.address!.isNotEmpty)
                                      ? Text(loc.address!)
                                      : (loc.formattedTimeWindow() != null
                                          ? Text(loc.formattedTimeWindow()!)
                                          : null),
                                  trailing: activeName == loc.name
                                      ? Icon(
                                          Icons.check_circle_rounded,
                                          color: colors.primaryAccent,
                                        )
                                      : null,
                                  onTap: () {
                                    _locationCtrl.text = loc.name;
                                    Navigator.pop(ctx);
                                  },
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: newLocCtrl,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              hintText: 'Add or enter location...',
                              prefixIcon: const Icon(
                                Icons.add_location_alt_outlined,
                              ),
                              filled: true,
                              fillColor: Theme.of(ctx).brightness ==
                                      Brightness.dark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : const Color(0xFFF1F3F5),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            final name = newLocCtrl.text.trim();
                            if (name.isEmpty) return;
                            if (saveToList) {
                              await ref
                                  .read(walletRepositoryProvider)
                                  .createSavedLocation(name: name);
                            }
                            _locationCtrl.text = name;
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                          child: const Text('Use'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: () => setModalState(() => saveToList = !saveToList),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: saveToList
                              ? colors.primaryAccent.withValues(alpha: 0.12)
                              : colors.textSecondary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              saveToList
                                  ? Icons.bookmark_added_rounded
                                  : Icons.bookmark_border_rounded,
                              size: 16,
                              color: saveToList
                                  ? colors.primaryAccent
                                  : colors.textSecondary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Save to my locations list',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: saveToList
                                    ? colors.primaryAccent
                                    : colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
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
    setState(() {});
  }
}

class _TypeSegmentedBar extends StatelessWidget {
  const _TypeSegmentedBar({
    required this.selected,
    required this.incomeColor,
    required this.expenseColor,
    required this.transferColor,
    required this.disableAnimations,
    required this.onChanged,
  });

  final TransactionType selected;
  final Color incomeColor;
  final Color expenseColor;
  final Color transferColor;
  final bool disableAnimations;
  final ValueChanged<TransactionType> onChanged;

  Color get _activeColor {
    switch (selected) {
      case TransactionType.income:
        return incomeColor;
      case TransactionType.expense:
        return expenseColor;
      case TransactionType.transfer:
      default:
        return transferColor;
    }
  }

  double get _alignX {
    switch (selected) {
      case TransactionType.income:
        return -1.0;
      case TransactionType.expense:
        return 0.0;
      case TransactionType.transfer:
      default:
        return 1.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final activeColor = _activeColor;
    final duration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 280);

    return GlassCard(
      padding: const EdgeInsets.all(5),
      borderRadius: VaultaRadii.pill,
      child: SizedBox(
        height: 46,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final segmentWidth = constraints.maxWidth / 3;
            return Stack(
              children: [
                AnimatedAlign(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment(_alignX, 0),
                  child: AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    width: segmentWidth,
                    height: double.infinity,
                    decoration: BoxDecoration(
                      color: activeColor,
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      boxShadow: [
                        BoxShadow(
                          color: activeColor.withValues(alpha: 0.30),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    _SegmentItem(
                      label: 'Income',
                      icon: Icons.arrow_upward_rounded,
                      color: incomeColor,
                      selected: selected == TransactionType.income,
                      inactiveColor: colors.textSecondary,
                      duration: duration,
                      onTap: () => onChanged(TransactionType.income),
                    ),
                    _SegmentItem(
                      label: 'Expense',
                      icon: Icons.arrow_downward_rounded,
                      color: expenseColor,
                      selected: selected == TransactionType.expense,
                      inactiveColor: colors.textSecondary,
                      duration: duration,
                      onTap: () => onChanged(TransactionType.expense),
                    ),
                    _SegmentItem(
                      label: 'Transfer',
                      icon: Icons.swap_horiz_rounded,
                      color: transferColor,
                      selected: selected == TransactionType.transfer,
                      inactiveColor: colors.textSecondary,
                      duration: duration,
                      onTap: () => onChanged(TransactionType.transfer),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SegmentItem extends StatelessWidget {
  const _SegmentItem({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.inactiveColor,
    required this.duration,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final Color inactiveColor;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedDefaultTextStyle(
            duration: duration,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : inactiveColor,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  duration: duration,
                  scale: selected ? 1.08 : 0.95,
                  child: Icon(
                    icon,
                    size: 16,
                    color: selected ? Colors.white : color,
                  ),
                ),
                const SizedBox(width: 5),
                Text(label),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StaticEdgeTab extends StatelessWidget {
  const _StaticEdgeTab({
    required this.isOpen,
    required this.color,
    required this.onTap,
  });

  final bool isOpen;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Open tag, receipt and location panel',
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: ClipPath(
          clipper: const _AngledTabClipper(),
          child: Container(
            width: 22,
            height: 74,
            color: color,
            alignment: const Alignment(0.1, 0),
            child: Icon(
              isOpen ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
              size: 18,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// Angled `\ | /` trapezoid tab silhouette.
class _AngledTabClipper extends CustomClipper<Path> {
  const _AngledTabClipper();

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    const bevel = 16.0;
    return Path()
      ..moveTo(w, 0)
      ..lineTo(4, bevel)
      ..quadraticBezierTo(0, bevel + 4, 0, bevel + 8)
      ..lineTo(0, h - bevel - 8)
      ..quadraticBezierTo(0, h - bevel - 4, 4, h - bevel)
      ..lineTo(w, h)
      ..close();
  }

  @override
  bool shouldReclip(_AngledTabClipper oldClipper) => false;
}

class _DetailsSidePanel extends StatelessWidget {
  const _DetailsSidePanel({
    required this.accent,
    required this.noteCtrl,
    required this.extraNotesCtrl,
    required this.locationCtrl,
    required this.paymentMethod,
    required this.onPaymentMethodChanged,
    required this.selectedTagCount,
    this.selectedTagNames = const [],
    required this.receiptFile,
    required this.onPickTags,
    required this.onPickReceipt,
    required this.onRemoveReceipt,
    required this.onEditLocation,
    required this.onClose,
  });

  final Color accent;
  final TextEditingController noteCtrl;
  final TextEditingController extraNotesCtrl;
  final TextEditingController locationCtrl;
  final String? paymentMethod;
  final ValueChanged<String?> onPaymentMethodChanged;
  final int selectedTagCount;
  final List<String> selectedTagNames;
  final File? receiptFile;
  final VoidCallback onPickTags;
  final VoidCallback onPickReceipt;
  final VoidCallback onRemoveReceipt;
  final VoidCallback onEditLocation;
  final VoidCallback onClose;

  static const _paymentMethods = ['UPI', 'Card', 'Cash', 'NetBanking', 'Wallet'];

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0B1224) : const Color(0xFFF6F8FC),
        border: Border(left: BorderSide(color: colors.glassBorder)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.auto_awesome_rounded, color: accent, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Extra Details',
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Note, tags, receipt & location',
                          style: Theme.of(context).textTheme.labelMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: noteCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'Merchant or note (e.g. Swiggy, Metro)',
                  prefixIcon: const Icon(Icons.edit_note_rounded),
                  filled: true,
                  fillColor: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView(
                  children: [
                    _SideActionCard(
                      icon: Icons.label_outline_rounded,
                      color: accent,
                      title: 'Tags',
                      subtitle: selectedTagCount == 0
                          ? 'Add labels to organize'
                          : selectedTagNames.join(', '),
                      isActive: selectedTagCount > 0,
                      onTap: onPickTags,
                    ),
                    const SizedBox(height: 10),
                    _SideActionCard(
                      icon: Icons.photo_camera_outlined,
                      color: colors.primaryAccent,
                      title: 'Receipt',
                      subtitle: receiptFile != null
                          ? 'Receipt attached ✓'
                          : 'Attach bill or photo',
                      isActive: receiptFile != null,
                      onTap: onPickReceipt,
                    ),
                    if (receiptFile != null) ...[
                      const SizedBox(height: 8),
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.file(
                              receiptFile!,
                              height: 110,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned(
                            top: 6,
                            right: 6,
                            child: IconButton.filled(
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black54,
                                foregroundColor: Colors.white,
                              ),
                              tooltip: 'Remove Receipt',
                              onPressed: onRemoveReceipt,
                              icon: const Icon(Icons.close_rounded, size: 16),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    _SideActionCard(
                      icon: Icons.location_on_outlined,
                      color: colors.transfer,
                      title: 'Location',
                      subtitle: locationCtrl.text.trim().isEmpty
                          ? 'Select saved or enter place'
                          : locationCtrl.text.trim(),
                      isActive: locationCtrl.text.trim().isNotEmpty,
                      onTap: onEditLocation,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Payment Method',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.textSecondary,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final method in _paymentMethods)
                          ChoiceChip(
                            label: Text(method),
                            selected: paymentMethod == method,
                            onSelected: (selected) => onPaymentMethodChanged(
                              selected ? method : null,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: extraNotesCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'Additional notes (optional)',
                        prefixIcon: const Icon(Icons.notes_rounded),
                        filled: true,
                        fillColor: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  color: accent,
                ),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                  ),
                  onPressed: onClose,
                  child: const Text(
                    'Done',
                    style: TextStyle(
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
    );
  }
}

class _SideActionCard extends StatelessWidget {
  const _SideActionCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.isActive,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return GlassCard(
      level: GlassSurfaceLevel.standard,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: isActive ? 0.24 : 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                if (isActive) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                    child: Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ] else
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
        ],
      ),
    );
  }
}

class _CompactSelector extends StatelessWidget {
  const _CompactSelector({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: colors.backgroundStart.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.glassBorder),
        ),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 17),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: Theme.of(context)
                        .textTheme
                        .labelMedium
                        ?.copyWith(fontSize: 10),
                  ),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontSize: 13),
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

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 20),
            const SizedBox(width: 12),
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}


class _SpringPhysicsCurve extends Curve {
  _SpringPhysicsCurve()
      : _sim = SpringSimulation(
          const SpringDescription(mass: 0.8, stiffness: 380, damping: 24),
          0.0,
          1.0,
          0.0,
        );

  final SpringSimulation _sim;

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    // Map normalized [0, 1] over 0.45s spring settle duration
    return _sim.x(t * 0.45);
  }
}

class _TransformerMorphKeypad extends StatelessWidget {
  const _TransformerMorphKeypad({
    required this.progress,
    required this.accent,
    required this.hapticsEnabled,
    required this.onKeypadKey,
    required this.onCalcKey,
    required this.onConfirm,
  });

  final double progress;
  final Color accent;
  final bool hapticsEnabled;
  final ValueChanged<String> onKeypadKey;
  final ValueChanged<String> onCalcKey;
  final VoidCallback onConfirm;

  static final Curve _spring = _SpringPhysicsCurve();

  double _waveLocal(int waveIndex) {
    // 15-20ms staggered diagonal wave mapped onto normalized [0, 1]
    final start = (waveIndex * 0.045).clamp(0.0, 0.45);
    final end = (start + 0.55).clamp(start + 0.1, 1.0);
    return ((progress - start) / (end - start)).clamp(0.0, 1.0);
  }

  void _handleTap(String key) {
    if (hapticsEnabled) {
      HapticFeedback.lightImpact();
    }
    if (progress >= 0.5) {
      onCalcKey(key);
    } else {
      onKeypadKey(key);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final t = progress.clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final w = constraints.maxWidth;
        final colW = (w - 3 * gap) / 4;

        const keyH0 = 44.0;
        const keyH1 = 46.0;
        final totalH0 = 4 * keyH0 + 3 * gap; // 194
        final totalH1 = 5 * keyH1 + 4 * gap; // 254
        final totalH = lerpDouble(totalH0, totalH1, Curves.easeInOutCubic.transform(t))!;

        double colX(int col) => col * (colW + gap);
        double rowY0(int row) => row * (keyH0 + gap);
        double rowY1(int row) => row * (keyH1 + gap);

        // Digit bounce: dips to 0.92 mid-morph and springs back to 1.0
        double digitScale(double localT) {
          final dip = math.sin(localT * math.pi);
          return 1.0 - 0.08 * dip;
        }

        // Digit 3D Y-axis micro-flip ripple
        double digitTiltY(double localT) {
          return math.sin(localT * math.pi) * 0.42;
        }

        Widget buildSharedDigit(
          String label,
          int kRow,
          int kCol,
          int cRow,
          int cCol,
        ) {
          final wave = _waveLocal(cRow + cCol);
          final eased = Curves.easeInOutCubic.transform(wave);
          final x = lerpDouble(colX(kCol), colX(cCol), eased)!;
          final y = lerpDouble(rowY0(kRow), rowY1(cRow), eased)!;
          final h = lerpDouble(keyH0, keyH1, eased)!;
          final scale = digitScale(wave);
          final tiltY = digitTiltY(wave);

          return Positioned(
            left: x,
            top: y,
            width: colW,
            height: h,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.001)
                ..rotateY(tiltY)
                ..scaleByDouble(scale, scale, 1.0, 1.0),
              child: _buildKeyTile(
                context: context,
                colors: colors,
                isDark: isDark,
                label: label,
                bgColor: isDark ? colors.surfaceElevated : const Color(0xFFF8FAFC),
                fgColor: colors.textPrimary,
                borderColor:
                    isDark ? colors.glassBorder : const Color(0xFFE2E8F0),
                onTap: () => _handleTap(label),
              ),
            ),
          );
        }

        Widget buildOperatorSnapIn({
          required String label,
          required int row,
          required int col,
          required Offset entryOffset,
          bool isAction = false,
          bool isNeutral = false,
        }) {
          final wave = _waveLocal(row + col);
          if (wave <= 0.02) return const SizedBox.shrink();
          final springVal = _spring.transform(wave);
          final opacity = ((wave - 0.15) / 0.45).clamp(0.0, 1.0);
          final flipAngle = (1.0 - springVal.clamp(0.0, 1.0)) * (math.pi * 0.85);
          final dx = entryOffset.dx * (1.0 - springVal);
          final dy = entryOffset.dy * (1.0 - springVal);
          final scale = (0.72 + 0.28 * springVal).clamp(0.5, 1.12);

          final bg = isAction
              ? colors.expense.withValues(alpha: 0.12)
              : isNeutral
                  ? (isDark ? colors.surfaceElevated : const Color(0xFFF8FAFC))
                  : accent.withValues(alpha: 0.14);
          final fg = isAction
              ? colors.expense
              : isNeutral
                  ? colors.textPrimary
                  : accent;
          final border = isAction
              ? colors.expense.withValues(alpha: 0.24)
              : isNeutral
                  ? (isDark ? colors.glassBorder : const Color(0xFFE2E8F0))
                  : accent.withValues(alpha: 0.28);

          return Positioned(
            left: colX(col),
            top: rowY1(row),
            width: colW,
            height: keyH1,
            child: IgnorePointer(
              ignoring: t < 0.5,
              child: Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(dx, dy),
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.001)
                      ..rotateY(flipAngle)
                      ..scaleByDouble(scale, scale, 1.0, 1.0),
                    child: _buildKeyTile(
                      context: context,
                      colors: colors,
                      isDark: isDark,
                      label: label,
                      bgColor: bg,
                      fgColor: fg,
                      borderColor: border,
                      bold: !isNeutral,
                      onTap: () => _handleTap(label),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        // Wide '0' splitting cleanly into '00' (left) and '0' (right)
        final zeroWave = _waveLocal(4);
        final zeroEased = Curves.easeInOutCubic.transform(zeroWave);
        final zeroX = lerpDouble(0.0, colX(1), zeroEased)!;
        final zeroY = lerpDouble(rowY0(3), rowY1(4), zeroEased)!;
        final zeroW = lerpDouble(colW * 2 + gap, colW, zeroEased)!;
        final zeroH = lerpDouble(keyH0, keyH1, zeroEased)!;

        // Tall '⌫' sliding & shrinking to row 0, col 1
        final bsWave = _waveLocal(1);
        final bsEased = Curves.easeInOutCubic.transform(bsWave);
        final bsX = lerpDouble(colX(3), colX(1), bsEased)!;
        final bsY = lerpDouble(rowY0(0), rowY1(0), bsEased)!;
        final bsH = lerpDouble(keyH0 * 2 + gap, keyH1, bsEased)!;
        final bsBg = Color.lerp(
              isDark ? colors.surfaceElevated : const Color(0xFFF8FAFC),
              colors.expense.withValues(alpha: 0.12),
              bsEased,
            ) ??
            colors.surfaceElevated;
        final bsFg = Color.lerp(colors.textPrimary, colors.expense, bsEased) ??
            colors.textPrimary;
        final bsBorder = Color.lerp(
              isDark ? colors.glassBorder : const Color(0xFFE2E8F0),
              colors.expense.withValues(alpha: 0.24),
              bsEased,
            ) ??
            colors.glassBorder;

        // Tall blue '✓' morphing into tall 2-row '=' at rows 3..4, col 3
        final eqWave = _waveLocal(7);
        final eqEased = Curves.easeInOutCubic.transform(eqWave);
        final eqX = colX(3);
        final eqY = lerpDouble(rowY0(2), rowY1(3), eqEased)!;
        final eqH = lerpDouble(keyH0 * 2 + gap, keyH1 * 2 + gap, eqEased)!;
        final eqFlip = eqEased * math.pi;

        return SizedBox(
          height: totalH,
          width: w,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // 1. New operator tiles (snap in with 3D flip + spring bounce)
              buildOperatorSnapIn(
                label: 'AC',
                row: 0,
                col: 0,
                entryOffset: const Offset(0, -22),
                isAction: true,
              ),
              buildOperatorSnapIn(
                label: '÷',
                row: 0,
                col: 2,
                entryOffset: const Offset(0, -22),
              ),
              buildOperatorSnapIn(
                label: '×',
                row: 0,
                col: 3,
                entryOffset: const Offset(18, -18),
              ),
              buildOperatorSnapIn(
                label: '−',
                row: 1,
                col: 3,
                entryOffset: const Offset(22, 0),
              ),
              buildOperatorSnapIn(
                label: '+',
                row: 2,
                col: 3,
                entryOffset: const Offset(22, 0),
              ),
              buildOperatorSnapIn(
                label: '00',
                row: 4,
                col: 0,
                entryOffset: const Offset(-16, 0),
                isNeutral: true,
              ),

              // 2. Shared digits + '.' (FLIP slide + staggered bounce)
              buildSharedDigit('7', 0, 0, 1, 0),
              buildSharedDigit('8', 0, 1, 1, 1),
              buildSharedDigit('9', 0, 2, 1, 2),
              buildSharedDigit('4', 1, 0, 2, 0),
              buildSharedDigit('5', 1, 1, 2, 1),
              buildSharedDigit('6', 1, 2, 2, 2),
              buildSharedDigit('1', 2, 0, 3, 0),
              buildSharedDigit('2', 2, 1, 3, 1),
              buildSharedDigit('3', 2, 2, 3, 2),
              buildSharedDigit('.', 3, 2, 4, 2),

              // 3. Wide '0' splitting into '0'
              Positioned(
                left: zeroX,
                top: zeroY,
                width: zeroW,
                height: zeroH,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.001)
                    ..scaleByDouble(
                      digitScale(zeroWave),
                      digitScale(zeroWave),
                      1.0,
                      1.0,
                    ),
                  child: _buildKeyTile(
                    context: context,
                    colors: colors,
                    isDark: isDark,
                    label: '0',
                    bgColor:
                        isDark ? colors.surfaceElevated : const Color(0xFFF8FAFC),
                    fgColor: colors.textPrimary,
                    borderColor:
                        isDark ? colors.glassBorder : const Color(0xFFE2E8F0),
                    onTap: () => _handleTap('0'),
                  ),
                ),
              ),

              // 4. Tall '⌫' morphing into top-row '⌫'
              Positioned(
                left: bsX,
                top: bsY,
                width: colW,
                height: bsH,
                child: _buildKeyTile(
                  context: context,
                  colors: colors,
                  isDark: isDark,
                  label: '⌫',
                  bgColor: bsBg,
                  fgColor: bsFg,
                  borderColor: bsBorder,
                  icon: Icons.backspace_rounded,
                  onTap: () => _handleTap('⌫'),
                ),
              ),

              // 5. Tall blue '✓' morphing into '='
              Positioned(
                left: eqX,
                top: eqY,
                width: colW,
                height: eqH,
                child: Material(
                  color: accent,
                  borderRadius: BorderRadius.circular(lerpDouble(18, 16, eqEased)!),
                  child: InkWell(
                    borderRadius:
                        BorderRadius.circular(lerpDouble(18, 16, eqEased)!),
                    onTap: () {
                      if (hapticsEnabled) {
                        HapticFeedback.lightImpact();
                      }
                      if (t >= 0.5) {
                        onCalcKey('=');
                      } else {
                        onConfirm();
                      }
                    },
                    child: Center(
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.001)
                          ..rotateY(eqFlip),
                        child: eqEased >= 0.5
                            ? Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()..rotateY(math.pi),
                                child: Text(
                                  '=',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                ),
                              )
                            : const Icon(
                                Icons.check_rounded,
                                size: 26,
                                color: Colors.white,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildKeyTile({
    required BuildContext context,
    required VaultaColors colors,
    required bool isDark,
    required String label,
    required Color bgColor,
    required Color fgColor,
    required Color borderColor,
    required VoidCallback onTap,
    IconData? icon,
    bool bold = false,
  }) {
    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: icon != null
              ? Icon(icon, size: 20, color: fgColor)
              : Text(
                  label,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                        color: fgColor,
                      ),
                ),
        ),
      ),
    );
  }
}
