import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../widgets/glass_card.dart';
import '../widgets/segmented_pill_track.dart';

class AddEditAccountScreen extends ConsumerStatefulWidget {
  const AddEditAccountScreen({super.key, this.existingAccount});

  final Account? existingAccount;

  @override
  ConsumerState<AddEditAccountScreen> createState() =>
      _AddEditAccountScreenState();
}

class _AddEditAccountScreenState extends ConsumerState<AddEditAccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _balanceFocus = FocusNode();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _institutionCtrl;
  late final TextEditingController _openingCtrl;
  late final TextEditingController _limitCtrl;
  late final TextEditingController _suffixCtrl;
  late final TextEditingController _billingDayCtrl;
  late final TextEditingController _dueDayCtrl;

  late AccountType _type;
  late int _selectedColor;
  late bool _includeInTotal;
  bool _saving = false;

  static const _colorSwatches = [
    0xFF2878F0,
    0xFF21C997,
    0xFFF04475,
    0xFF7957F5,
    0xFFF6B94A,
    0xFF21D4FD,
  ];

  static const _balancePresets = ['0', '5000', '25000', '100000'];

  static int _defaultColorForType(AccountType type) {
    switch (type) {
      case AccountType.bank:
        return 0xFF1E40AF;
      case AccountType.cash:
        return 0xFF0F766E;
      case AccountType.creditCard:
        return 0xFF9F1239;
      case AccountType.debitLinked:
        return 0xFF0369A1;
      case AccountType.other:
        return 0xFF5B21B6;
    }
  }

  @override
  void initState() {
    super.initState();
    final acc = widget.existingAccount;
    _type = acc?.type ?? AccountType.bank;
    _selectedColor = acc?.colorValue ?? _defaultColorForType(_type);
    _includeInTotal = acc?.includeInTotal ?? true;

    _nameCtrl = TextEditingController(text: acc?.name ?? '');
    _institutionCtrl = TextEditingController(text: acc?.institutionName ?? '');
    _openingCtrl = TextEditingController(
      text: acc != null
          ? (acc.openingBalanceMinor / 100).toStringAsFixed(2)
          : '',
    );
    _limitCtrl = TextEditingController(
      text: acc?.creditLimitMinor != null
          ? (acc!.creditLimitMinor! / 100).toStringAsFixed(2)
          : '',
    );
    _suffixCtrl = TextEditingController(text: acc?.cardSuffix ?? '');
    _billingDayCtrl = TextEditingController(
      text: acc?.billingDay != null ? '${acc!.billingDay}' : '',
    );
    _dueDayCtrl = TextEditingController(
      text: acc?.dueDay != null ? '${acc!.dueDay}' : '',
    );

    for (final c in [_nameCtrl, _institutionCtrl, _openingCtrl, _suffixCtrl]) {
      c.addListener(_onPreviewChanged);
    }
  }

  void _onPreviewChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_nameCtrl, _institutionCtrl, _openingCtrl, _suffixCtrl]) {
      c.removeListener(_onPreviewChanged);
    }
    _balanceFocus.dispose();
    _nameCtrl.dispose();
    _institutionCtrl.dispose();
    _openingCtrl.dispose();
    _limitCtrl.dispose();
    _suffixCtrl.dispose();
    _billingDayCtrl.dispose();
    _dueDayCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final openingRaw = _openingCtrl.text.trim();
      final opening = openingRaw.isEmpty
          ? 0
          : Money.toBaseMinor(Money.parseToMinor(openingRaw));
      int? limit;
      int? billingDay;
      int? dueDay;

      if (_type == AccountType.creditCard) {
        if (_limitCtrl.text.trim().isNotEmpty) {
          limit = Money.toBaseMinor(
            Money.parseToMinor(_limitCtrl.text.trim()),
          );
        }
        billingDay = int.tryParse(_billingDayCtrl.text.trim());
        dueDay = int.tryParse(_dueDayCtrl.text.trim());
      }

      final repo = ref.read(walletRepositoryProvider);
      final existing = widget.existingAccount;
      if (existing == null) {
        await repo.createAccount(
          name: _nameCtrl.text.trim(),
          type: _type,
          openingBalanceMinor: opening,
          institutionName: _institutionCtrl.text.trim().isEmpty
              ? null
              : _institutionCtrl.text.trim(),
          cardSuffix: _suffixCtrl.text.trim().isEmpty
              ? null
              : _suffixCtrl.text.trim(),
          creditLimitMinor: limit,
          billingDay: billingDay,
          dueDay: dueDay,
          colorValue: _selectedColor,
          includeInTotal: _includeInTotal,
        );
      } else {
        await repo.updateAccount(
          Account(
            id: existing.id,
            name: _nameCtrl.text.trim(),
            type: _type,
            openingBalanceMinor: opening,
            currencyCode: existing.currencyCode,
            institutionName: _institutionCtrl.text.trim().isEmpty
                ? null
                : _institutionCtrl.text.trim(),
            cardSuffix: _suffixCtrl.text.trim().isEmpty
                ? null
                : _suffixCtrl.text.trim(),
            creditLimitMinor: limit,
            billingDay: billingDay,
            dueDay: dueDay,
            colorValue: _selectedColor,
            iconName: existing.iconName,
            includeInTotal: _includeInTotal,
            isArchived: existing.isArchived,
            createdAt: existing.createdAt,
            updatedAt: DateTime.now(),
          ),
        );
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existingAccount != null;
    final accent = Color(_selectedColor);

    return VaultaBackdrop(
      accentGlow: accent,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(isEdit ? 'Edit Wallet' : 'New Wallet / Account'),
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                // 1. Sliding Segmented Account Type Selector
                SegmentedPillTrack<AccountType>(
                  values: AccountType.values,
                  selected: _type,
                  labelOf: (t) {
                    switch (t) {
                      case AccountType.bank:
                        return 'Bank';
                      case AccountType.cash:
                        return 'Cash';
                      case AccountType.creditCard:
                        return 'Card';
                      case AccountType.debitLinked:
                        return 'Debit';
                      case AccountType.other:
                        return 'Other';
                    }
                  },
                  onChanged: (t) => setState(() {
                    _type = t;
                    if (widget.existingAccount == null) {
                      _selectedColor = _defaultColorForType(t);
                    }
                  }),
                ),
                const SizedBox(height: 14),

                // 2. Interactive Hero Card with Direct Balance Input
                GestureDetector(
                  onTap: () => _balanceFocus.requestFocus(),
                  child: GlassCard(
                    elevated: true,
                    borderRadius: VaultaRadii.featureCard,
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
                    gradientColors: [
                      accent.withValues(alpha: 0.92),
                      const Color(0xFF0F172A),
                    ],
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  _iconForType(_type),
                                  color: Colors.white,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _nameCtrl.text.trim().isEmpty
                                      ? 'Wallet Name'
                                      : _nameCtrl.text.trim(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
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
                                _labelForType(_type),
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
                        Text(
                          _type == AccountType.creditCard
                              ? 'CURRENT OUTSTANDING'
                              : 'OPENING BALANCE',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 10.5,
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
                                  controller: _openingCtrl,
                                  focusNode: _balanceFocus,
                                  textAlign: TextAlign.center,
                                  cursorColor: Colors.white,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 36,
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
                                      fontSize: 36,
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
                                  ),
                                  validator: (v) {
                                    final trimmed = (v ?? '').trim();
                                    if (trimmed.isEmpty) return null;
                                    try {
                                      Money.parseToMinor(trimmed);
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
                        const SizedBox(height: 4),
                        Text(
                          _institutionCtrl.text.trim().isNotEmpty
                              ? '${_institutionCtrl.text.trim()}${_suffixCtrl.text.trim().isNotEmpty ? ' • •••• ${_suffixCtrl.text.trim()}' : ''}'
                              : 'Tap ₹ 0 above to enter balance',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.82),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Quick Balance Presets
                Row(
                  children: [
                    for (var i = 0; i < _balancePresets.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            final preset = _balancePresets[i];
                            final selected = _openingCtrl.text.trim() == preset;
                            return GestureDetector(
                              onTap: () =>
                                  setState(() => _openingCtrl.text = preset),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 9),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? const Color(0xFF2563EB)
                                          .withValues(alpha: 0.14)
                                      : context.vaultaColors.surface,
                                  borderRadius:
                                      BorderRadius.circular(VaultaRadii.pill),
                                  border: Border.all(
                                    color: selected
                                        ? const Color(0xFF2563EB)
                                        : context.vaultaColors.glassBorder,
                                  ),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${Money.displaySymbol}$preset',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: selected
                                          ? const Color(0xFF2563EB)
                                          : context.vaultaColors.textPrimary,
                                    ),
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
                const SizedBox(height: 16),

                // 3. Core Details Glass Card
                GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CleanField(
                        controller: _nameCtrl,
                        label: 'Account Name',
                        hint: 'e.g. SBI Savings, Cash Wallet',
                        icon: Icons.badge_outlined,
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Enter account name'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      _CleanField(
                        controller: _institutionCtrl,
                        label: 'Bank / Institution (optional)',
                        hint: 'e.g. State Bank of India',
                        icon: Icons.account_balance_outlined,
                      ),
                      const SizedBox(height: 14),
                      _CleanField(
                        controller: _suffixCtrl,
                        label: 'Last 4 digits (optional)',
                        hint: '1234',
                        icon: Icons.pin_outlined,
                        maxLength: 4,
                        keyboardType: TextInputType.number,
                      ),
                    ],
                  ),
                ),

                if (_type == AccountType.creditCard) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Credit Card Billing',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      children: [
                        _CleanField(
                          controller: _limitCtrl,
                          label: 'Credit Limit',
                          hint: '100000',
                          prefixText: '${Money.displaySymbol} ',
                          icon: Icons.speed_rounded,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _CleanField(
                                controller: _billingDayCtrl,
                                label: 'Billing Day',
                                hint: '1–31',
                                icon: Icons.receipt_long_outlined,
                                keyboardType: TextInputType.number,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _CleanField(
                                controller: _dueDayCtrl,
                                label: 'Due Day',
                                hint: '1–31',
                                icon: Icons.event_outlined,
                                keyboardType: TextInputType.number,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 18),
                GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Card Accent',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final c in _colorSwatches)
                            GestureDetector(
                              onTap: () => setState(() => _selectedColor = c),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: Color(c),
                                  shape: BoxShape.circle,
                                  border: _selectedColor == c
                                      ? Border.all(
                                          color: Colors.white,
                                          width: 3,
                                        )
                                      : null,
                                  boxShadow: _selectedColor == c
                                      ? [
                                          BoxShadow(
                                            color: Color(c).withValues(alpha: 0.5),
                                            blurRadius: 12,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: _selectedColor == c
                                    ? const Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      )
                                    : null,
                              ),
                            ),
                        ],
                      ),
                      const Divider(height: 24),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Include in Total Balance'),
                        subtitle: const Text(
                          'Include this wallet in Dashboard totals',
                        ),
                        value: _includeInTotal,
                        onChanged: (v) => setState(() => _includeInTotal = v),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // Gradient Primary CTA
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    color: accent,
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.28),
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
                    onPressed: _saving ? null : _save,
                    child: Text(
                      _saving
                          ? 'Saving...'
                          : (isEdit ? 'Save Changes' : 'Create Wallet'),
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

  IconData _iconForType(AccountType type) {
    switch (type) {
      case AccountType.bank:
        return Icons.account_balance_rounded;
      case AccountType.cash:
        return Icons.wallet_rounded;
      case AccountType.creditCard:
        return Icons.credit_card_rounded;
      case AccountType.debitLinked:
        return Icons.payment_rounded;
      case AccountType.other:
        return Icons.account_balance_wallet_rounded;
    }
  }

  String _labelForType(AccountType type) {
    switch (type) {
      case AccountType.bank:
        return 'Bank';
      case AccountType.cash:
        return 'Cash';
      case AccountType.creditCard:
        return 'Credit Card';
      case AccountType.debitLinked:
        return 'Debit Card';
      case AccountType.other:
        return 'Other';
    }
  }
}

class _CleanField extends StatelessWidget {
  const _CleanField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.prefixText,
    this.keyboardType,
    this.maxLength,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final String? prefixText;
  final TextInputType? keyboardType;
  final int? maxLength;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      maxLength: maxLength,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixText: prefixText,
        prefixIcon: Icon(icon, size: 20),
      ),
    );
  }
}
