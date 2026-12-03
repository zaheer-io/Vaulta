import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../widgets/glass_card.dart';

class AddEditAccountScreen extends ConsumerStatefulWidget {
  const AddEditAccountScreen({super.key, this.existingAccount});

  final Account? existingAccount;

  @override
  ConsumerState<AddEditAccountScreen> createState() =>
      _AddEditAccountScreenState();
}

class _AddEditAccountScreenState extends ConsumerState<AddEditAccountScreen> {
  final _formKey = GlobalKey<FormState>();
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
      final opening =
          openingRaw.isEmpty ? 0 : Money.parseToMinor(openingRaw);
      int? limit;
      int? billingDay;
      int? dueDay;

      if (_type == AccountType.creditCard) {
        if (_limitCtrl.text.trim().isNotEmpty) {
          limit = Money.parseToMinor(_limitCtrl.text.trim());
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

  String _formattedPreviewBalance() {
    try {
      final minor = Money.parseToMinor(_openingCtrl.text.trim());
      return Money.format(minor);
    } catch (_) {
      return '₹0.00';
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
                // Live Interactive Glassmorphic Card Preview
                _LiveWalletPreviewCard(
                  name: _nameCtrl.text.trim().isEmpty
                      ? 'Wallet Name'
                      : _nameCtrl.text.trim(),
                  institution: _institutionCtrl.text.trim(),
                  typeLabel: _labelForType(_type),
                  icon: _iconForType(_type),
                  balanceText: _formattedPreviewBalance(),
                  suffix: _suffixCtrl.text.trim(),
                  accent: accent,
                  isLiability: _type.isLiability,
                ),
                const SizedBox(height: 20),

                // Sleek Horizontal Account Type Selector
                Text(
                  'Account Type',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final t in AccountType.values) ...[
                        _TypeSelectorTile(
                          label: _labelForType(t),
                          icon: _iconForType(t),
                          selected: _type == t,
                          accent: accent,
                          onTap: () => setState(() {
                            _type = t;
                            if (widget.existingAccount == null) {
                              _selectedColor = _defaultColorForType(t);
                            }
                          }),
                        ),
                        const SizedBox(width: 10),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Core Details Glass Card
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
                        controller: _openingCtrl,
                        label: _type == AccountType.creditCard
                            ? 'Current Outstanding Liability'
                            : 'Opening Balance (INR)',
                        hint: '0.00',
                        prefixText: '₹ ',
                        icon: Icons.currency_rupee_rounded,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (v) {
                          final trimmed = (v ?? '').trim();
                          if (trimmed.isEmpty) return null;
                          try {
                            Money.parseToMinor(trimmed);
                            return null;
                          } catch (_) {
                            return 'Enter a valid amount';
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final preset in _balancePresets)
                            ActionChip(
                              label: Text('₹$preset'),
                              onPressed: () =>
                                  setState(() => _openingCtrl.text = preset),
                            ),
                        ],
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
                          prefixText: '₹ ',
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

class _LiveWalletPreviewCard extends StatelessWidget {
  const _LiveWalletPreviewCard({
    required this.name,
    required this.institution,
    required this.typeLabel,
    required this.icon,
    required this.balanceText,
    required this.suffix,
    required this.accent,
    required this.isLiability,
  });

  final String name;
  final String institution;
  final String typeLabel;
  final IconData icon;
  final String balanceText;
  final String suffix;
  final Color accent;
  final bool isLiability;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      elevated: true,
      borderRadius: VaultaRadii.featureCard,
      padding: const EdgeInsets.all(22),
      gradientColors: [
        accent.withValues(alpha: 0.92),
        const Color(0xFF0E172E),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      institution.isEmpty ? typeLabel : '$institution • $typeLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (suffix.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '•••• $suffix',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            isLiability ? 'Outstanding Liability' : 'Opening Balance',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.76),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            balanceText,
            style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                  color: Colors.white,
                  fontSize: 30,
                ),
          ),
        ],
      ),
    );
  }
}

class _TypeSelectorTile extends StatelessWidget {
  const _TypeSelectorTile({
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
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.18) : colors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? accent : colors.glassBorder,
            width: selected ? 1.5 : 1.0,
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
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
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
