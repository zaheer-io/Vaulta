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
import '../../data/services/currency_service.dart';
import '../../data/services/gemini_advisor_service.dart';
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

enum _SplitMode { equal, exact, percent }

class AddTransactionScreen extends ConsumerStatefulWidget {
  const AddTransactionScreen({
    super.key,
    this.initialType = TransactionType.expense,
    this.initialCategoryId,
    this.existingTransaction,
    this.existingTagIds = const [],
    this.initialReceiptFile,
    this.initialExtraction,
  });

  final TransactionType initialType;
  final String? initialCategoryId;
  final TransactionRecord? existingTransaction;
  final List<String> existingTagIds;
  final File? initialReceiptFile;
  final ReceiptExtractionResult? initialExtraction;

  @override
  ConsumerState<AddTransactionScreen> createState() =>
      _AddTransactionScreenState();
}

class _AddTransactionScreenState extends ConsumerState<AddTransactionScreen>
    with TickerProviderStateMixin {
  late TransactionType _type;
  late final AnimationController _calcCtrl;
  late final Animation<double> _calcAnim;
  final ValueNotifier<int> _detailsRevision = ValueNotifier<int>(0);
  bool _scanningReceipt = false;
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
  bool _splitEnabled = false;
  _SplitMode _splitMode = _SplitMode.equal;
  int _splitPeopleCount = 2;
  final List<String> _splitFriends = [];
  late TextEditingController _splitPersonCtrl;
  late TextEditingController _splitOwedCtrl;
  late TextEditingController _splitPercentCtrl;

  @override
  void initState() {
    super.initState();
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
      final displayMinor = Money.toDisplayMinor(existing.amountMinor);
      final whole = displayMinor ~/ 100;
      final frac = displayMinor % 100;
      _amountText = frac == 0
          ? '$whole'
          : '$whole.${frac.toString().padLeft(2, '0')}';
    }
    _accountId = existing?.accountId;
    _destinationAccountId = existing?.destinationAccountId;
    _categoryId = existing?.categoryId ?? widget.initialCategoryId;
    _selectedDate = existing?.transactionAt ?? DateTime.now();
    _noteCtrl = TextEditingController(text: existing?.description ?? '');
    _extraNotesCtrl = TextEditingController(text: existing?.notes ?? '');
    _transferAmountCtrl = TextEditingController(
      text: existing != null ? _amountText : '',
    );
    _locationCtrl = TextEditingController(text: existing?.locationText ?? '');
    _paymentMethod = existing?.paymentMethod ?? 'UPI';
    _selectedTagIds = {...widget.existingTagIds};
    _splitPersonCtrl = TextEditingController();
    _splitOwedCtrl = TextEditingController();
    _splitPercentCtrl = TextEditingController(text: '50');
    if (existing == null && widget.initialReceiptFile != null) {
      _pendingReceiptFile = widget.initialReceiptFile;
    }
    if (existing == null && widget.initialExtraction != null) {
      Future.microtask(() {
        if (!mounted) return;
        final allCats = ref.read(categoriesStreamProvider).value ?? const [];
        final catType = _type == TransactionType.income ? 'income' : 'expense';
        final typeCats = allCats.where((c) => c.type == catType).toList();
        _applyExtractedReceipt(widget.initialExtraction!, typeCats);
      });
    }
  }

  @override
  void dispose() {
    _detailsRevision.dispose();
    _calcCtrl.dispose();
    _noteCtrl.dispose();
    _extraNotesCtrl.dispose();
    _transferAmountCtrl.dispose();
    _locationCtrl.dispose();
    _splitPersonCtrl.dispose();
    _splitOwedCtrl.dispose();
    _splitPercentCtrl.dispose();
    super.dispose();
  }

  int _computeSplitOwedMinor(int totalMinor) {
    if (!_splitEnabled || totalMinor <= 1) return 0;
    switch (_splitMode) {
      case _SplitMode.equal:
        final people = _splitFriends.isNotEmpty
            ? (_splitFriends.length + 1).clamp(2, 50)
            : _splitPeopleCount.clamp(2, 50);
        final perPerson = totalMinor ~/ people;
        final owed = perPerson * (people - 1);
        return owed.clamp(0, totalMinor - 1);
      case _SplitMode.exact:
        final rawOwed = double.tryParse(_splitOwedCtrl.text.trim()) ?? 0;
        if (rawOwed <= 0) return 0;
        return (rawOwed * 100).round().clamp(0, totalMinor - 1);
      case _SplitMode.percent:
        final pct =
            (double.tryParse(_splitPercentCtrl.text.trim()) ?? 50).clamp(
          0.0,
          99.9,
        );
        if (pct <= 0) return 0;
        return ((totalMinor * pct) / 100).round().clamp(0, totalMinor - 1);
    }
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
      amountMinor = Money.toBaseMinor(
        Money.parseToMinor(
          rawAmount,
          decimalDigits: Money.displayDecimalDigits,
        ),
      );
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
        categoryId: categoryId,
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
      var splitOwedMinor = 0;
      if (type == TransactionType.expense &&
          _splitEnabled &&
          widget.existingTransaction == null) {
        splitOwedMinor = _computeSplitOwedMinor(amountMinor);
      }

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
      if (splitOwedMinor > 0) {
        final splitsRepo = ref.read(goalsAndSplitsRepositoryProvider);
        final splitTitle = _noteCtrl.text.trim().isNotEmpty
            ? _noteCtrl.text.trim()
            : 'Shared Expense';
        final friends = [..._splitFriends];
        final pendingName = _splitPersonCtrl.text.trim();
        if (pendingName.isNotEmpty &&
            !friends.any((f) => f.toLowerCase() == pendingName.toLowerCase())) {
          friends.add(pendingName);
        }
        // If user left friend names blank in Equal mode with N people,
        // create N-1 individual splits (Friend 1, Friend 2, ...).
        if (friends.isEmpty) {
          final unnamedCount =
              _splitMode == _SplitMode.equal ? (_splitPeopleCount - 1).clamp(1, 19) : 1;
          for (var i = 1; i <= unnamedCount; i++) {
            friends.add('Friend $i');
          }
        }
        if (friends.length > 1) {
          final baseShare = splitOwedMinor ~/ friends.length;
          final remainder = splitOwedMinor % friends.length;
          for (var i = 0; i < friends.length; i++) {
            final share = baseShare + (i < remainder ? 1 : 0);
            if (share <= 0) continue;
            await splitsRepo.addSplitIou(
              transactionId: saved.id,
              title: splitTitle,
              totalMinor: amountMinor,
              owedMinor: share,
              counterparty: friends[i],
            );
          }
        } else {
          await splitsRepo.addSplitIou(
            transactionId: saved.id,
            title: splitTitle,
            totalMinor: amountMinor,
            owedMinor: splitOwedMinor,
            counterparty: friends.first,
          );
        }
      }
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

  void _switchType(TransactionType next, bool hapticsEnabled) {
    if (_type == next) return;
    if (hapticsEnabled) {
      HapticFeedback.selectionClick();
    }
    setState(() {
      _type = next;
      if (next != TransactionType.transfer) {
        _categoryId = null;
      }
    });
  }

  Future<void> _openFxConvertDialog() async {
    final amtCtrl = TextEditingController(
      text: _amountText == '0' ? '10' : _amountText,
    );
    var fromCode = ref.read(defaultCurrencyProvider);
    if (fromCode == 'INR') fromCode = 'USD';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final colors = ctx.vaultaColors;
          final fx = ref.watch(fxRatesProvider);
          const royalBlue = Color(0xFF2563EB);
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final raw = double.tryParse(amtCtrl.text.trim()) ?? 0.0;
              final rate = CurrencyService.rateBetween(
                fromCode,
                'INR',
                fx.ratesFromInr,
              );
              final inrValue = raw * rate;
              final srcInfo = CurrencyService.infoFor(fromCode);

              return SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    14,
                    0,
                    14,
                    MediaQuery.of(ctx).viewInsets.bottom + 14,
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
                              color:
                                  colors.textSecondary.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        Text(
                          'Live FX Conversion',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          fx.isLive
                              ? '1 $fromCode = ₹${rate.toStringAsFixed(2)} (Live)'
                              : '1 $fromCode = ₹${rate.toStringAsFixed(2)} (Offline)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: amtCtrl,
                                autofocus: true,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                onChanged: (_) => setSheetState(() {}),
                                decoration: InputDecoration(
                                  hintText: 'Amount in $fromCode',
                                  prefixText: '${srcInfo.symbol} ',
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: colors.glassBorder),
                              ),
                              child: DropdownButton<String>(
                                value: fromCode,
                                underline: const SizedBox.shrink(),
                                items: [
                                  for (final c in CurrencyService.supported
                                      .where((c) => c.code != 'INR'))
                                    DropdownMenuItem(
                                      value: c.code,
                                      child: Text('${c.code} (${c.symbol})'),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setSheetState(() => fromCode = v);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: royalBlue.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Converted Amount',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textSecondary,
                                ),
                              ),
                              Text(
                                '₹${inrValue.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: royalBlue,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: royalBlue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                          ),
                          onPressed: () {
                            if (inrValue > 0) {
                              setState(() {
                                _amountText = inrValue.toStringAsFixed(2);
                                if (_noteCtrl.text.trim().isEmpty) {
                                  _noteCtrl.text =
                                      '${srcInfo.symbol}${raw.toStringAsFixed(srcInfo.decimalDigits)} $fromCode @ ${rate.toStringAsFixed(2)}';
                                }
                              });
                              _detailsRevision.value++;
                            }
                            Navigator.of(ctx).pop();
                          },
                          child: const Text('Apply Converted Amount'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
    Future<void>.delayed(
      const Duration(milliseconds: 400),
      amtCtrl.dispose,
    );
  }

  Future<void> _openMoreDetailsSheet(List<TagEntity> tags) async {
    final txs = ref.read(transactionsStreamProvider).value ?? const [];
    final seen = <String>{};
    final recentMerchants = <String>[];
    for (final tx in txs) {
      final desc = tx.description?.trim() ?? '';
      if (desc.isNotEmpty && seen.add(desc.toLowerCase())) {
        recentMerchants.add(desc);
        if (recentMerchants.length >= 4) break;
      }
    }
    if (recentMerchants.isEmpty) {
      recentMerchants.addAll(const ['Swiggy', 'Uber', 'Amazon']);
    }

    final existingSplits = ref.read(splitIousStreamProvider).value ?? const [];
    final seenFriends = <String>{};
    final recentSplitFriends = <String>[];
    for (final s in existingSplits) {
      final cp = s.counterparty?.trim() ?? '';
      if (cp.isNotEmpty && seenFriends.add(cp.toLowerCase())) {
        recentSplitFriends.add(cp);
        if (recentSplitFriends.length >= 6) break;
      }
    }

    var totalMinorForSplit = 0;
    try {
      if (_amountText.isNotEmpty) {
        totalMinorForSplit = Money.parseToMinor(_amountText);
      }
    } catch (_) {}

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (sheetCtx) {
        return ValueListenableBuilder<int>(
          valueListenable: _detailsRevision,
          builder: (_, _, _) {
            return _MoreDetailsBottomSheet(
              noteCtrl: _noteCtrl,
              extraNotesCtrl: _extraNotesCtrl,
              locationCtrl: _locationCtrl,
              recentMerchants: recentMerchants,
              paymentMethod: _paymentMethod,
              onPaymentMethodChanged: (m) {
                setState(() => _paymentMethod = m);
                _detailsRevision.value++;
              },
              selectedTagCount: _selectedTagIds.length,
              receiptFile: _pendingReceiptFile,
              scanningReceipt: _scanningReceipt,
              showSplitOption: _type == TransactionType.expense &&
                  widget.existingTransaction == null,
              splitEnabled: _splitEnabled,
              totalExpenseMinor: totalMinorForSplit,
              splitMode: _splitMode,
              splitPeopleCount: _splitPeopleCount,
              splitFriends: _splitFriends,
              recentSplitFriends: recentSplitFriends,
              splitOwedMinor: _computeSplitOwedMinor(totalMinorForSplit),
              splitPersonCtrl: _splitPersonCtrl,
              splitOwedCtrl: _splitOwedCtrl,
              splitPercentCtrl: _splitPercentCtrl,
              onSplitChanged: (v) {
                setState(() => _splitEnabled = v);
                _detailsRevision.value++;
              },
              onSplitModeChanged: (m) {
                setState(() => _splitMode = m);
                _detailsRevision.value++;
              },
              onSplitPeopleChanged: (count) {
                setState(() => _splitPeopleCount = count.clamp(2, 20));
                _detailsRevision.value++;
              },
              onAddSplitFriend: (name) {
                final trimmed = name.trim();
                if (trimmed.isEmpty) return;
                setState(() {
                  if (!_splitFriends.any(
                    (f) => f.toLowerCase() == trimmed.toLowerCase(),
                  )) {
                    _splitFriends.add(trimmed);
                  }
                });
                _detailsRevision.value++;
              },
              onRemoveSplitFriend: (name) {
                setState(() => _splitFriends.remove(name));
                _detailsRevision.value++;
              },
              onSplitValueChanged: () {
                setState(() {});
                _detailsRevision.value++;
              },
              onPickTags: () async {
                await _pickTags(tags);
                _detailsRevision.value++;
              },
              onPickReceipt: () async {
                await _pickReceipt();
                _detailsRevision.value++;
              },
              onRemoveReceipt: () {
                setState(() => _pendingReceiptFile = null);
                _detailsRevision.value++;
              },
              onEditLocation: () async {
                await _editLocation();
                _detailsRevision.value++;
              },
              onReset: () {
                setState(() {
                  _noteCtrl.clear();
                  _extraNotesCtrl.clear();
                  _locationCtrl.clear();
                  _paymentMethod = 'UPI';
                  _selectedTagIds.clear();
                  _pendingReceiptFile = null;
                  _splitEnabled = false;
                  _splitMode = _SplitMode.equal;
                  _splitPeopleCount = 2;
                  _splitFriends.clear();
                  _splitPersonCtrl.clear();
                  _splitOwedCtrl.clear();
                  _splitPercentCtrl.text = '50';
                });
                _detailsRevision.value++;
              },
              onDone: () => Navigator.of(sheetCtx).pop(),
            );
          },
        );
      },
    );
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

    return VaultaBackdrop(
      accentGlow: accent,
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
                                        : const Duration(milliseconds: 220),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    transitionBuilder: (child, animation) {
                                      if (disableAnimations) return child;
                                      return FadeTransition(
                                        opacity: animation,
                                        child: child,
                                      );
                                    },
                                    child: KeyedSubtree(
                                      key: ValueKey(
                                        _type == TransactionType.transfer,
                                      ),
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
                                              tags,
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
                        ],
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
    List<TagEntity> tags,
  ) {
    final detailsSummaryParts = <String>[
      if (_noteCtrl.text.trim().isNotEmpty) _noteCtrl.text.trim(),
      if (_pendingReceiptFile != null) 'Receipt',
      if (_selectedTagIds.isNotEmpty)
        '${_selectedTagIds.length} tag${_selectedTagIds.length == 1 ? '' : 's'}',
      if (_locationCtrl.text.trim().isNotEmpty) _locationCtrl.text.trim(),
    ];
    final detailsValue = detailsSummaryParts.isEmpty
        ? 'Note, receipt, tags'
        : detailsSummaryParts.join(' • ');
    return Column(
      children: [
        Expanded(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${Money.displaySymbol}$_amountText',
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
                  const SizedBox(height: 2),
                  GestureDetector(
                    onTap: _openFxConvertDialog,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryAccent.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        border: Border.all(
                          color: colors.primaryAccent.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.currency_exchange_rounded,
                            size: 13,
                            color: colors.primaryAccent,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'FX Convert',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: colors.primaryAccent,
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

            // Smooth height-morph + vertical slide/scale crossfade for metadata card <-> formula box
            const frontHeight = 136.0;
            const backHeight = 84.0;
            final easedT = Curves.easeInOutCubic.transform(t);
            final cardHeight =
                lerpDouble(frontHeight, backHeight, easedT) ?? frontHeight;
            final frontOpacity = (1.0 - (t / 0.55)).clamp(0.0, 1.0);
            final backOpacity = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
            final frontScale = lerpDouble(1.0, 0.96, t) ?? 1.0;
            final backScale = lerpDouble(0.96, 1.0, t) ?? 1.0;
            final frontOffsetY = -14.0 * t;
            final backOffsetY = 14.0 * (1.0 - t);

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: double.infinity,
                  height: cardHeight,
                  child: ClipRect(
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        if (frontOpacity > 0)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: frontHeight,
                            child: IgnorePointer(
                              ignoring: t >= 0.5,
                              child: Opacity(
                                opacity: frontOpacity,
                                child: Transform.translate(
                                  offset: Offset(0, frontOffsetY),
                                  child: Transform.scale(
                                    scale: frontScale,
                                    child: GlassCard(
                                      level: GlassSurfaceLevel.standard,
                                      padding: const EdgeInsets.all(10),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: _CompactSelector(
                                                  icon: selectedCat != null
                                                      ? categoryIconFor(
                                                          selectedCat.icon)
                                                      : Icons.category_rounded,
                                                  iconColor: selectedCat != null
                                                      ? Color(selectedCat.color)
                                                      : accent,
                                                  label: 'Category',
                                                  value: selectedCat?.name ??
                                                      'Select',
                                                  onTap: () => _pickCategory(
                                                      filteredCats),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: _CompactSelector(
                                                  icon: Icons
                                                      .account_balance_wallet_rounded,
                                                  iconColor:
                                                      colors.primaryAccent,
                                                  label: 'Account',
                                                  value:
                                                      selectedAccount?.name ??
                                                          'Select',
                                                  onTap: () => _pickAccount(
                                                      accounts, (id) {
                                                    setState(
                                                        () => _accountId = id);
                                                  }),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: _CompactSelector(
                                                  icon: Icons.schedule_rounded,
                                                  iconColor: colors.transfer,
                                                  label: 'Date & Time',
                                                  value: DateFormat(
                                                          'dd MMM, hh:mm a')
                                                      .format(_selectedDate),
                                                  onTap: _pickDateTime,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: _CompactSelector(
                                                  icon: Icons.tune_rounded,
                                                  iconColor:
                                                      colors.primaryAccent,
                                                  label: 'More Details',
                                                  value: detailsValue,
                                                  onTap: () =>
                                                      _openMoreDetailsSheet(
                                                          tags),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (backOpacity > 0)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: backHeight,
                            child: IgnorePointer(
                              ignoring: t < 0.5,
                              child: Opacity(
                                opacity: backOpacity,
                                child: Transform.translate(
                                  offset: Offset(0, backOffsetY),
                                  child: Transform.scale(
                                    scale: backScale,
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
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                onTap: () {
                                                  if (ref.read(
                                                      hapticFeedbackProvider)) {
                                                    HapticFeedback
                                                        .lightImpact();
                                                  }
                                                  _onCalcKey('%');
                                                },
                                                child: Container(
                                                  width: 44,
                                                  height: 48,
                                                  alignment: Alignment.center,
                                                  decoration: BoxDecoration(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            14),
                                                    border: Border.all(
                                                      color: colors
                                                          .primaryAccent
                                                          .withValues(
                                                              alpha: 0.30),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    '%',
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleMedium
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: colors
                                                              .primaryAccent,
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
                                                    scrollDirection:
                                                        Axis.horizontal,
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
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            letterSpacing: 0.5,
                                                            color: _calcExpr
                                                                    .isNotEmpty
                                                                ? colors
                                                                    .textPrimary
                                                                : colors
                                                                    .textSecondary
                                                                    .withValues(
                                                                        alpha:
                                                                            0.6),
                                                          ),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    previewText != null
                                                        ? '= ₹$previewText'
                                                        : '= ₹0',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .headlineSmall
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: previewText !=
                                                                  null
                                                              ? colors
                                                                  .primaryAccent
                                                              : colors
                                                                  .textSecondary
                                                                  .withValues(
                                                                      alpha:
                                                                          0.55),
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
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
                const SizedBox(height: 12),
                _TransformerMorphKeypad(
                  progress: t,
                  accent: colors.primaryAccent,
                  hapticsEnabled: ref.watch(hapticFeedbackProvider),
                  onKeypadKey: _onKeypadTap,
                  onCalcKey: _onCalcKey,
                  onClear: () => setState(() => _amountText = '0'),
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
            decoration: InputDecoration(
              labelText: 'Amount',
              prefixText: '${Money.displaySymbol} ',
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
                          if (name.isEmpty) {
                            Navigator.pop(ctx);
                            return;
                          }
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
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(
                      _selectedTagIds.isEmpty
                          ? 'Done'
                          : 'Done (${_selectedTagIds.length} selected)',
                    ),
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
        final file = File(images.first);
        setState(() => _pendingReceiptFile = file);
        _detailsRevision.value++;
        await _autoFillFromReceipt(file);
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
        final file = File(picked.path);
        setState(() => _pendingReceiptFile = file);
        _detailsRevision.value++;
        await _autoFillFromReceipt(file);
      }
    } catch (e) {
      if (mounted) _showError('Could not access ${source.name}: $e');
    }
  }

  bool _applyExtractedReceipt(
    ReceiptExtractionResult extracted,
    List<CategoryEntity> typeCats,
  ) {
    var updated = false;
    setState(() {
      if (extracted.merchant != null && _noteCtrl.text.trim().isEmpty) {
        _noteCtrl.text = extracted.merchant!;
        updated = true;
      }
      final commentParts = <String>[
        if (extracted.items != null) 'Items: ${extracted.items}',
        if (extracted.merchant != null) 'Shop: ${extracted.merchant}',
      ];
      if (commentParts.isNotEmpty && _extraNotesCtrl.text.trim().isEmpty) {
        _extraNotesCtrl.text = commentParts.join(' • ');
        updated = true;
      }
      if (extracted.category != null && typeCats.isNotEmpty) {
        final target = extracted.category!.toLowerCase();
        final matched = typeCats
                .where((c) => c.name.toLowerCase() == target)
                .firstOrNull ??
            typeCats
                .where(
                  (c) =>
                      c.name.toLowerCase().contains(target) ||
                      target.contains(c.name.toLowerCase()),
                )
                .firstOrNull;
        if (matched != null) {
          _categoryId = matched.id;
          updated = true;
        }
      }
      if (extracted.amount != null && extracted.amount! > 0) {
        final amt = extracted.amount!;
        final formatted = amt == amt.roundToDouble()
            ? amt.toInt().toString()
            : amt.toStringAsFixed(2);
        _amountText = formatted;
        if (_type == TransactionType.transfer) {
          _transferAmountCtrl.text = formatted;
        }
        updated = true;
      }
      if (extracted.date != null || extracted.timeHour != null) {
        final d = extracted.date ?? _selectedDate;
        _selectedDate = DateTime(
          d.year,
          d.month,
          d.day,
          extracted.timeHour ?? _selectedDate.hour,
          extracted.timeMinute ?? _selectedDate.minute,
        );
        updated = true;
      }
    });
    _detailsRevision.value++;
    return updated;
  }

  Future<void> _autoFillFromReceipt(File file) async {
    if (!mounted) return;
    final advisor = ref.read(geminiAdvisorServiceProvider);
    final activeModel = await advisor.getModel();
    if (!GeminiAdvisorService.modelSupportsVision(activeModel)) {
      if (mounted) {
        VaultaToast.warning(
          context,
          'Current AI model is text-only. Switch to Gemini Flash Lite or OpenRouter Auto Free for receipt OCR.',
        );
      }
      return;
    }
    setState(() => _scanningReceipt = true);
    _detailsRevision.value++;
    try {
      final allCats = ref.read(categoriesStreamProvider).value ?? const [];
      final catType = _type == TransactionType.income ? 'income' : 'expense';
      final typeCats = allCats.where((c) => c.type == catType).toList();
      final extracted = await advisor.extractReceiptDetails(
        file,
        categoryNames: typeCats.map((c) => c.name).toList(),
      );
      if (!mounted || extracted == null) return;
      final updated = _applyExtractedReceipt(extracted, typeCats);
      if (updated && mounted) {
        VaultaToast.info(context, 'Auto-filled details from receipt ✦');
      }
    } finally {
      if (mounted) {
        setState(() => _scanningReceipt = false);
        _detailsRevision.value++;
      }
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


class _MoreDetailsBottomSheet extends StatelessWidget {
  const _MoreDetailsBottomSheet({
    required this.noteCtrl,
    required this.extraNotesCtrl,
    required this.locationCtrl,
    required this.recentMerchants,
    required this.paymentMethod,
    required this.onPaymentMethodChanged,
    required this.selectedTagCount,
    required this.receiptFile,
    required this.scanningReceipt,
    required this.showSplitOption,
    required this.splitEnabled,
    required this.totalExpenseMinor,
    required this.splitMode,
    required this.splitPeopleCount,
    required this.splitFriends,
    required this.recentSplitFriends,
    required this.splitOwedMinor,
    required this.splitPersonCtrl,
    required this.splitOwedCtrl,
    required this.splitPercentCtrl,
    required this.onSplitChanged,
    required this.onSplitModeChanged,
    required this.onSplitPeopleChanged,
    required this.onAddSplitFriend,
    required this.onRemoveSplitFriend,
    required this.onSplitValueChanged,
    required this.onPickTags,
    required this.onPickReceipt,
    required this.onRemoveReceipt,
    required this.onEditLocation,
    required this.onReset,
    required this.onDone,
  });

  final TextEditingController noteCtrl;
  final TextEditingController extraNotesCtrl;
  final TextEditingController locationCtrl;
  final List<String> recentMerchants;
  final String? paymentMethod;
  final ValueChanged<String?> onPaymentMethodChanged;
  final int selectedTagCount;
  final File? receiptFile;
  final bool scanningReceipt;
  final bool showSplitOption;
  final bool splitEnabled;
  final int totalExpenseMinor;
  final _SplitMode splitMode;
  final int splitPeopleCount;
  final List<String> splitFriends;
  final List<String> recentSplitFriends;
  final int splitOwedMinor;
  final TextEditingController splitPersonCtrl;
  final TextEditingController splitOwedCtrl;
  final TextEditingController splitPercentCtrl;
  final ValueChanged<bool> onSplitChanged;
  final ValueChanged<_SplitMode> onSplitModeChanged;
  final ValueChanged<int> onSplitPeopleChanged;
  final ValueChanged<String> onAddSplitFriend;
  final ValueChanged<String> onRemoveSplitFriend;
  final VoidCallback onSplitValueChanged;
  final VoidCallback onPickTags;
  final VoidCallback onPickReceipt;
  final VoidCallback onRemoveReceipt;
  final VoidCallback onEditLocation;
  final VoidCallback onReset;
  final VoidCallback onDone;

  static const _paymentMethods = ['UPI', 'Card', 'Cash', 'Wallet', 'NetBanking'];

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final obsidianOrBlue = isDark ? colors.primaryAccent : const Color(0xFF111827);
    final surfaceBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFFAF9F7);
    final fieldBg = isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white;
    final borderCol =
        isDark ? Colors.white.withValues(alpha: 0.12) : const Color(0xFFE5E7EB);
    final locationText = locationCtrl.text.trim();

    return Container(
      decoration: BoxDecoration(
        color: surfaceBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: borderCol)),
      ),
      padding: EdgeInsets.fromLTRB(20, 10, 20, 18 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Centered 36x4 drag handle pill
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
            const SizedBox(height: 10),
            // Compact Header: More Details + Reset / X
            Row(
              children: [
                Expanded(
                  child: Text(
                    'More Details',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: colors.textSecondary,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onReset,
                  child: const Text(
                    'Reset',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDone,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Title / Merchant Input
            TextField(
              controller: noteCtrl,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                hintText: 'Where did you spend? e.g., Swiggy, Metro',
                prefixIcon: const Icon(Icons.storefront_outlined, size: 20),
                filled: true,
                fillColor: fieldBg,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: borderCol),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: borderCol),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: obsidianOrBlue, width: 1.4),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Quick-tap recent merchant pills
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: recentMerchants.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final merchant = recentMerchants[i];
                  return ActionChip(
                    label: Text(
                      merchant,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    backgroundColor: fieldBg,
                    side: BorderSide(color: borderCol),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                    onPressed: () {
                      noteCtrl.text = merchant;
                      noteCtrl.selection = TextSelection.fromPosition(
                        TextPosition(offset: merchant.length),
                      );
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 14),

            // Payment Method: Single horizontal scrollable pill row
            Text(
              'Payment Method',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.textSecondary,
                  ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _paymentMethods.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final method = _paymentMethods[i];
                  final selected = paymentMethod == method;
                  return InkWell(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    onTap: () =>
                        onPaymentMethodChanged(selected ? null : method),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? obsidianOrBlue : fieldBg,
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        border: Border.all(
                          color: selected ? obsidianOrBlue : borderCol,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        method,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: selected ? Colors.white : colors.textPrimary,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),

            // Compact 3-pill Attachments Bar: Tags, Scan Receipt ✦, Location
            Row(
              children: [
                Expanded(
                  child: _CompactActionPill(
                    icon: Icons.tag_rounded,
                    label: selectedTagCount > 0
                        ? '$selectedTagCount Tag${selectedTagCount == 1 ? '' : 's'}'
                        : 'Add Tags',
                    isActive: selectedTagCount > 0,
                    activeColor: obsidianOrBlue,
                    fieldBg: fieldBg,
                    borderCol: borderCol,
                    onTap: onPickTags,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _CompactActionPill(
                    icon: Icons.photo_camera_outlined,
                    label: scanningReceipt
                        ? 'Scanning...'
                        : (receiptFile != null ? '1 Photo' : 'Receipt ✦'),
                    isActive: receiptFile != null || scanningReceipt,
                    activeColor: colors.primaryAccent,
                    fieldBg: fieldBg,
                    borderCol: borderCol,
                    isLoading: scanningReceipt,
                    onTap: onPickReceipt,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _CompactActionPill(
                    icon: Icons.location_on_outlined,
                    label: locationText.isNotEmpty ? locationText : 'Location',
                    isActive: locationText.isNotEmpty,
                    activeColor: colors.transfer,
                    fieldBg: fieldBg,
                    borderCol: borderCol,
                    onTap: onEditLocation,
                  ),
                ),
              ],
            ),

            if (receiptFile != null) ...[
              const SizedBox(height: 10),
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.file(
                      receiptFile!,
                      height: 92,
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
                        minimumSize: const Size(28, 28),
                        padding: EdgeInsets.zero,
                      ),
                      tooltip: 'Remove Receipt',
                      onPressed: onRemoveReceipt,
                      icon: const Icon(Icons.close_rounded, size: 15),
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 12),
            // Compact single-line expandable Note input
            TextField(
              controller: extraNotesCtrl,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'Add a note...',
                prefixIcon: const Icon(Icons.notes_rounded, size: 20),
                filled: true,
                fillColor: fieldBg,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: borderCol),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: borderCol),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: obsidianOrBlue, width: 1.4),
                ),
              ),
            ),
            if (showSplitOption) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: fieldBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderCol),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.call_split_rounded,
                          size: 18,
                          color: splitEnabled
                              ? colors.income
                              : colors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Split Expense (Track Owed)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        Switch.adaptive(
                          value: splitEnabled,
                          onChanged: onSplitChanged,
                        ),
                      ],
                    ),
                    if (splitEnabled) ...[
                      const SizedBox(height: 10),
                      // 1. Split Mode Pills (Equal / Exact ₹ / %)
                      Row(
                        children: [
                          for (var i = 0; i < 3; i++) ...[
                            if (i > 0) const SizedBox(width: 6),
                            Expanded(
                              child: Builder(
                                builder: (context) {
                                  const modes = [
                                    (_SplitMode.equal, 'Equal'),
                                    (_SplitMode.exact, 'Exact ₹'),
                                    (_SplitMode.percent, 'Percent %'),
                                  ];
                                  final (mode, label) = modes[i];
                                  final selected = splitMode == mode;
                                  return GestureDetector(
                                    onTap: () => onSplitModeChanged(mode),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 160),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? colors.income
                                                .withValues(alpha: 0.14)
                                            : colors.surface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: selected
                                              ? colors.income
                                              : borderCol,
                                          width: selected ? 1.4 : 1.0,
                                        ),
                                      ),
                                      child: Text(
                                        label,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: selected
                                              ? colors.income
                                              : colors.textSecondary,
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
                      const SizedBox(height: 10),

                      // 2. Mode-specific input
                      if (splitMode == _SplitMode.equal) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: borderCol),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.group_outlined,
                                size: 17,
                                color: colors.textSecondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  splitFriends.isNotEmpty
                                      ? 'Split ${splitFriends.length + 1} ways (You + ${splitFriends.length})'
                                      : 'Split between $splitPeopleCount people',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                              if (splitFriends.isEmpty) ...[
                                GestureDetector(
                                  onTap: splitPeopleCount > 2
                                      ? () => onSplitPeopleChanged(
                                            splitPeopleCount - 1,
                                          )
                                      : null,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: splitPeopleCount > 2
                                          ? colors.income
                                              .withValues(alpha: 0.14)
                                          : colors.backgroundStart
                                              .withValues(alpha: 0.5),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: splitPeopleCount > 2
                                            ? colors.income
                                            : borderCol,
                                      ),
                                    ),
                                    child: Text(
                                      '−',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        height: 1.0,
                                        color: splitPeopleCount > 2
                                            ? colors.income
                                            : colors.textSecondary
                                                .withValues(alpha: 0.55),
                                      ),
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  child: Text(
                                    '$splitPeopleCount',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: splitPeopleCount < 20
                                      ? () => onSplitPeopleChanged(
                                            splitPeopleCount + 1,
                                          )
                                      : null,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: splitPeopleCount < 20
                                          ? colors.income
                                              .withValues(alpha: 0.14)
                                          : colors.backgroundStart
                                              .withValues(alpha: 0.5),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: splitPeopleCount < 20
                                            ? colors.income
                                            : borderCol,
                                      ),
                                    ),
                                    child: Text(
                                      '+',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        height: 1.0,
                                        color: splitPeopleCount < 20
                                            ? colors.income
                                            : colors.textSecondary
                                                .withValues(alpha: 0.55),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ] else if (splitMode == _SplitMode.exact) ...[
                        TextField(
                          controller: splitOwedCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => onSplitValueChanged(),
                          decoration: InputDecoration(
                            labelText: 'Amount owed to you',
                            hintText: 'e.g. 250',
                            prefixText: '${Money.displaySymbol} ',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: borderCol),
                            ),
                          ),
                        ),
                        if (totalExpenseMinor > 0) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (final frac in const [
                                ('50%', 0.50),
                                ('67%', 2 / 3),
                                ('75%', 0.75),
                              ]) ...[
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: GestureDetector(
                                    onTap: () {
                                      final owed =
                                          (totalExpenseMinor * frac.$2).round();
                                      final rupees = owed / 100.0;
                                      splitOwedCtrl.text = rupees ==
                                              rupees.roundToDouble()
                                          ? '${rupees.round()}'
                                          : rupees.toStringAsFixed(2);
                                      onSplitValueChanged();
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surface,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: borderCol),
                                      ),
                                      child: Text(
                                        frac.$1,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: splitPercentCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                onChanged: (_) => onSplitValueChanged(),
                                decoration: InputDecoration(
                                  labelText: '% owed to you',
                                  hintText: '50',
                                  suffixText: '%',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(color: borderCol),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            for (final pct in const ['25', '50', '75'])
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: GestureDetector(
                                  onTap: () {
                                    splitPercentCtrl.text = pct;
                                    onSplitValueChanged();
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: splitPercentCtrl.text.trim() == pct
                                          ? colors.income
                                              .withValues(alpha: 0.14)
                                          : colors.surface,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color:
                                            splitPercentCtrl.text.trim() == pct
                                                ? colors.income
                                                : borderCol,
                                      ),
                                    ),
                                    child: Text(
                                      '$pct%',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight:
                                            splitPercentCtrl.text.trim() == pct
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                        color:
                                            splitPercentCtrl.text.trim() == pct
                                                ? colors.income
                                                : colors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),

                      // 3. Friends / Participants input + chips + recent people
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: splitPersonCtrl,
                              textCapitalization: TextCapitalization.words,
                              onSubmitted: (val) {
                                if (val.trim().isNotEmpty) {
                                  onAddSplitFriend(val);
                                  splitPersonCtrl.clear();
                                }
                              },
                              decoration: InputDecoration(
                                hintText: 'Friend / Group (tap + to add many)',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(color: borderCol),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              final val = splitPersonCtrl.text.trim();
                              if (val.isNotEmpty) {
                                onAddSplitFriend(val);
                                splitPersonCtrl.clear();
                              }
                            },
                            child: Container(
                              width: 38,
                              height: 38,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: colors.income.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: colors.income.withValues(alpha: 0.55),
                                ),
                              ),
                              child: Icon(
                                Icons.add_rounded,
                                size: 20,
                                color: colors.income,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (splitFriends.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final f in splitFriends)
                              Container(
                                padding:
                                    const EdgeInsets.fromLTRB(9, 5, 6, 5),
                                decoration: BoxDecoration(
                                  color: colors.income.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color:
                                        colors.income.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.person_outline_rounded,
                                      size: 14,
                                      color: colors.income,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      f,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: colors.income,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    GestureDetector(
                                      onTap: () => onRemoveSplitFriend(f),
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 14,
                                        color: colors.income,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (recentSplitFriends.any(
                        (r) => !splitFriends.any(
                          (f) => f.toLowerCase() == r.toLowerCase(),
                        ),
                      )) ...[
                        const SizedBox(height: 6),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Text(
                                'Recent: ',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              for (final r in recentSplitFriends)
                                if (!splitFriends.any(
                                  (f) => f.toLowerCase() == r.toLowerCase(),
                                ))
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: GestureDetector(
                                      onTap: () => onAddSplitFriend(r),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.surface,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          border: Border.all(color: borderCol),
                                        ),
                                        child: Text(
                                          '+ $r',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                            ],
                          ),
                        ),
                      ],

                      // 4. Live Split Summary Banner
                      if (totalExpenseMinor > 0) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colors.income.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: colors.income.withValues(alpha: 0.28),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Your Share (Net)',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      Money.format(
                                        (totalExpenseMinor - splitOwedMinor)
                                            .clamp(0, totalExpenseMinor),
                                      ),
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 28,
                                color: borderCol,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      splitFriends.length > 1
                                          ? 'Owed (${splitFriends.length} people)'
                                          : 'Owed to You',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      Money.format(splitOwedMinor),
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: colors.income,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),

            // Primary CTA: Full-width Done pill in Obsidian Black / Vaulta Blue
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: obsidianOrBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                ),
              ),
              onPressed: onDone,
              child: const Text(
                'Done',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactActionPill extends StatelessWidget {
  const _CompactActionPill({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.activeColor,
    required this.fieldBg,
    required this.borderCol,
    required this.onTap,
    this.isLoading = false,
  });

  final IconData icon;
  final String label;
  final bool isActive;
  final Color activeColor;
  final Color fieldBg;
  final Color borderCol;
  final VoidCallback onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: isActive ? activeColor.withValues(alpha: 0.12) : fieldBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isActive ? activeColor.withValues(alpha: 0.45) : borderCol,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: activeColor,
                ),
              )
            else
              Icon(
                icon,
                size: 16,
                color: isActive ? activeColor : colors.textSecondary,
              ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isActive ? activeColor : colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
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
    required this.onClear,
  });

  final double progress;
  final Color accent;
  final bool hapticsEnabled;
  final ValueChanged<String> onKeypadKey;
  final ValueChanged<String> onCalcKey;
  final VoidCallback onClear;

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

              // 5. Tall 'AC' (Clear) morphing into '=' in calculator mode
              Positioned(
                left: eqX,
                top: eqY,
                width: colW,
                height: eqH,
                child: Material(
                  color: eqEased >= 0.5 ? accent : bsBg,
                  shape: RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.circular(lerpDouble(18, 16, eqEased)!),
                    side: eqEased >= 0.5
                        ? BorderSide.none
                        : BorderSide(color: bsBorder),
                  ),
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
                        onClear();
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
                            : Text(
                                'AC',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: colors.textSecondary,
                                    ),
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
