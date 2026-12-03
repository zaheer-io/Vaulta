import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';

class _BuiltInAvatarOption {
  const _BuiltInAvatarOption({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int color;
}

class UserProfileScreen extends ConsumerStatefulWidget {
  const UserProfileScreen({super.key});

  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends ConsumerState<UserProfileScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _taglineCtrl;
  late final TextEditingController _goalCtrl;
  late final AnimationController _entranceCtrl;

  late int _avatarIconIndex;
  bool _saving = false;

  static const List<_BuiltInAvatarOption> _builtInAvatars = [
    _BuiltInAvatarOption(
      icon: Icons.person_rounded,
      label: 'Classic',
      color: 0xFF2878F0,
    ),
    _BuiltInAvatarOption(
      icon: Icons.face_rounded,
      label: 'Smile',
      color: 0xFF0EA5E9,
    ),
    _BuiltInAvatarOption(
      icon: Icons.account_balance_wallet_rounded,
      label: 'Wallet',
      color: 0xFF21C997,
    ),
    _BuiltInAvatarOption(
      icon: Icons.savings_rounded,
      label: 'Saver',
      color: 0xFF7957F5,
    ),
    _BuiltInAvatarOption(
      icon: Icons.trending_up_rounded,
      label: 'Growth',
      color: 0xFF10B981,
    ),
    _BuiltInAvatarOption(
      icon: Icons.workspace_premium_rounded,
      label: 'Pro',
      color: 0xFFF59E0B,
    ),
    _BuiltInAvatarOption(
      icon: Icons.bolt_rounded,
      label: 'Spark',
      color: 0xFFF04475,
    ),
    _BuiltInAvatarOption(
      icon: Icons.shield_rounded,
      label: 'Vault',
      color: 0xFF6366F1,
    ),
  ];

  static const _taglinePresets = [
    'Personal Finance',
    'Smart Saver',
    'Freelancer',
    'Family Budget',
    'Student',
  ];

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..forward();

    final profile = ref.read(userProfileProvider);
    _nameCtrl = TextEditingController(text: profile.displayName);
    _taglineCtrl = TextEditingController(text: profile.tagline);
    _goalCtrl = TextEditingController(
      text: profile.monthlySavingsGoalMinor > 0
          ? (profile.monthlySavingsGoalMinor / 100).toStringAsFixed(0)
          : '',
    );
    _avatarIconIndex =
        profile.avatarIconIndex.clamp(0, _builtInAvatars.length - 1);
  }

  @override
  void dispose() {
    _entranceCtrl.dispose();
    _nameCtrl.dispose();
    _taglineCtrl.dispose();
    _goalCtrl.dispose();
    super.dispose();
  }

  Animation<double> _stagger(double begin, double end) {
    return CurvedAnimation(
      parent: _entranceCtrl,
      curve: Interval(begin, end, curve: Curves.easeOutCubic),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      var goalMinor = 0;
      final goalRaw = _goalCtrl.text.trim();
      if (goalRaw.isNotEmpty) {
        goalMinor = Money.parseToMinor(goalRaw);
      }
      final current = ref.read(userProfileProvider);
      final selectedAvatar = _builtInAvatars[_avatarIconIndex];
      final updated = current.copyWith(
        displayName: _nameCtrl.text.trim(),
        tagline: _taglineCtrl.text.trim().isEmpty
            ? 'Personal Finance'
            : _taglineCtrl.text.trim(),
        avatarColor: selectedAvatar.color,
        avatarIconIndex: _avatarIconIndex,
        monthlySavingsGoalMinor: goalMinor,
      );
      await ref.read(userProfileProvider.notifier).updateProfile(updated);
      if (mounted) {
        VaultaToast.success(context, 'Profile saved on device');
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final accountsCount = (ref.watch(accountsStreamProvider).value ?? const [])
        .where((a) => !a.isArchived)
        .length;
    final txCount =
        (ref.watch(transactionsStreamProvider).value ?? const []).length;
    final budgetCount =
        (ref.watch(budgetsStreamProvider).value ?? const []).length;

    final previewName = _nameCtrl.text.trim().isEmpty
        ? 'Vaulta User'
        : _nameCtrl.text.trim();
    final previewTagline = _taglineCtrl.text.trim().isEmpty
        ? 'Personal Finance'
        : _taglineCtrl.text.trim();
    final selectedAvatar = _builtInAvatars[_avatarIconIndex];

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Your Profile')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                // 1. Animated Hero Profile Card
                _StaggeredSlideFade(
                  animation: _stagger(0.0, 0.55),
                  disableAnimations: disableAnimations,
                  child: AnimatedContainer(
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      borderRadius:
                          BorderRadius.circular(VaultaRadii.featureCard),
                      color: Color(selectedAvatar.color),
                      boxShadow: [
                        BoxShadow(
                          color: Color(selectedAvatar.color)
                              .withValues(alpha: 0.26),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.20),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  width: 2,
                                ),
                              ),
                              child: AnimatedSwitcher(
                                duration: disableAnimations
                                    ? Duration.zero
                                    : const Duration(milliseconds: 260),
                                transitionBuilder: (child, anim) =>
                                    ScaleTransition(
                                  scale: anim,
                                  child: FadeTransition(
                                    opacity: anim,
                                    child: child,
                                  ),
                                ),
                                child: Icon(
                                  selectedAvatar.icon,
                                  key: ValueKey(_avatarIconIndex),
                                  color: Colors.white,
                                  size: 34,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    previewName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    previewTagline,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.86),
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      'On-Device Profile • Private',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _StatPill(
                                label: 'Wallets',
                                value: '$accountsCount',
                              ),
                              _StatPill(label: 'Entries', value: '$txCount'),
                              _StatPill(
                                label: 'Budgets',
                                value: '$budgetCount',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // 2. Built-in Flutter Avatar Selector
                _StaggeredSlideFade(
                  animation: _stagger(0.15, 0.72),
                  disableAnimations: disableAnimations,
                  child: GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Choose Avatar',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              selectedAvatar.label,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    color: Color(selectedAvatar.color),
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _builtInAvatars.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.92,
                          ),
                          itemBuilder: (context, index) {
                            final item = _builtInAvatars[index];
                            final selected = _avatarIconIndex == index;
                            final itemColor = Color(item.color);
                            return GestureDetector(
                              onTap: () {
                                if (ref.read(hapticFeedbackProvider)) {
                                  HapticFeedback.selectionClick();
                                }
                                setState(() => _avatarIconIndex = index);
                              },
                              child: AnimatedContainer(
                                duration: disableAnimations
                                    ? Duration.zero
                                    : const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? itemColor.withValues(alpha: 0.16)
                                      : colors.backgroundStart
                                          .withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: selected
                                        ? itemColor
                                        : colors.glassBorder,
                                    width: selected ? 1.8 : 1.0,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    AnimatedScale(
                                      duration: disableAnimations
                                          ? Duration.zero
                                          : const Duration(milliseconds: 220),
                                      scale: selected ? 1.12 : 1.0,
                                      child: CircleAvatar(
                                        radius: 20,
                                        backgroundColor: selected
                                            ? itemColor
                                            : itemColor.withValues(alpha: 0.18),
                                        child: Icon(
                                          item.icon,
                                          size: 20,
                                          color: selected
                                              ? Colors.white
                                              : itemColor,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      item.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: selected
                                            ? colors.textPrimary
                                            : colors.textSecondary,
                                      ),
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
                ),
                const SizedBox(height: 16),

                // 3. Profile Details Card
                _StaggeredSlideFade(
                  animation: _stagger(0.30, 0.88),
                  disableAnimations: disableAnimations,
                  child: GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Display Name',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _nameCtrl,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            hintText: 'Your display name',
                            prefixIcon: Icon(Icons.badge_outlined),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Enter your name'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Profile Tagline / Role',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _taglineCtrl,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            hintText: 'e.g. Personal Finance',
                            prefixIcon: Icon(Icons.auto_awesome_outlined),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final preset in _taglinePresets)
                              ChoiceChip(
                                label: Text(preset),
                                selected: _taglineCtrl.text.trim() == preset,
                                onSelected: (_) => setState(() {
                                  _taglineCtrl.text = preset;
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Monthly Savings Goal (optional)',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _goalCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            hintText: '0',
                            prefixText: '₹ ',
                            prefixIcon: Icon(Icons.flag_outlined),
                          ),
                          validator: (v) {
                            final trimmed = (v ?? '').trim();
                            if (trimmed.isEmpty) return null;
                            try {
                              final m = Money.parseToMinor(trimmed);
                              if (m < 0) return 'Cannot be negative';
                              return null;
                            } catch (_) {
                              return 'Invalid amount';
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),

                // 4. Save Profile CTA
                _StaggeredSlideFade(
                  animation: _stagger(0.45, 1.0),
                  disableAnimations: disableAnimations,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      color: Color(selectedAvatar.color),
                      boxShadow: [
                        BoxShadow(
                          color: Color(selectedAvatar.color)
                              .withValues(alpha: 0.28),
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
                        _saving ? 'Saving...' : 'Save Profile',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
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
    );
  }
}

class _StaggeredSlideFade extends StatelessWidget {
  const _StaggeredSlideFade({
    required this.animation,
    required this.disableAnimations,
    required this.child,
  });

  final Animation<double> animation;
  final bool disableAnimations;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (disableAnimations) return child;
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.78),
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}
