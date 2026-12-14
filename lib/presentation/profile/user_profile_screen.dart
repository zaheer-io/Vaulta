import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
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
  late final AnimationController _entranceCtrl;

  late int _avatarIconIndex;
  bool _saving = false;
  bool _customRoleActive = false;
  static const Color _royalBlue = Color(0xFF2563EB);
  static const Color _royalBlueDeep = Color(0xFF1E40AF);

  static const List<_BuiltInAvatarOption> _builtInAvatars = [
    _BuiltInAvatarOption(
      icon: Icons.person_rounded,
      label: 'Royal Blue',
      color: 0xFF2563EB,
    ),
    _BuiltInAvatarOption(
      icon: Icons.person_rounded,
      label: 'Midnight',
      color: 0xFF1E3A8A,
    ),
    _BuiltInAvatarOption(
      icon: Icons.person_rounded,
      label: 'Slate',
      color: 0xFF334155,
    ),
    _BuiltInAvatarOption(
      icon: Icons.person_rounded,
      label: 'Emerald',
      color: 0xFF059669,
    ),
    _BuiltInAvatarOption(
      icon: Icons.person_rounded,
      label: 'Indigo',
      color: 0xFF4F46E5,
    ),
    _BuiltInAvatarOption(
      icon: Icons.person_rounded,
      label: 'Amber',
      color: 0xFFD97706,
    ),
    _BuiltInAvatarOption(
      icon: Icons.person_rounded,
      label: 'Crimson',
      color: 0xFFE11D48,
    ),
    _BuiltInAvatarOption(
      icon: Icons.person_rounded,
      label: 'Teal',
      color: 0xFF0D9488,
    ),
  ];

  String _computeInitials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'VU';
    if (parts.length == 1) {
      final word = parts.first;
      return word.substring(0, word.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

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
    _avatarIconIndex =
        profile.avatarIconIndex.clamp(0, _builtInAvatars.length - 1);
    final initialRole = profile.tagline.trim();
    _customRoleActive =
        initialRole.isNotEmpty && !_taglinePresets.contains(initialRole);
  }

  @override
  void dispose() {
    _entranceCtrl.dispose();
    _nameCtrl.dispose();
    _taglineCtrl.dispose();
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
      final current = ref.read(userProfileProvider);
      final selectedAvatar = _builtInAvatars[_avatarIconIndex];
      final updated = current.copyWith(
        displayName: _nameCtrl.text.trim(),
        tagline: _taglineCtrl.text.trim().isEmpty
            ? 'Personal Finance'
            : _taglineCtrl.text.trim(),
        avatarColor: selectedAvatar.color,
        avatarIconIndex: _avatarIconIndex,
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

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Your Profile')),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(VaultaRadii.pill),
                gradient: const LinearGradient(
                  colors: [_royalBlueDeep, _royalBlue],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _royalBlue.withValues(alpha: 0.28),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  ),
                ),
                onPressed: _saving ? null : _save,
                child: Text(
                  _saving ? 'Saving...' : 'Save Profile',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              // 1. Royal Blue Hero Profile Card
              _StaggeredSlideFade(
                animation: _stagger(0.0, 0.55),
                disableAnimations: disableAnimations,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius:
                        BorderRadius.circular(VaultaRadii.featureCard),
                    gradient: const LinearGradient(
                      colors: [_royalBlueDeep, _royalBlue, Color(0xFF3B82F6)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _royalBlue.withValues(alpha: 0.28),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 66,
                            height: 66,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              color: Color(selectedAvatar.color)
                                  .withValues(alpha: 0.92),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.60),
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.18),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: AnimatedSwitcher(
                              duration: disableAnimations
                                  ? Duration.zero
                                  : const Duration(milliseconds: 220),
                              child: Text(
                                _computeInitials(previewName),
                                key: ValueKey(
                                  '${_computeInitials(previewName)}-$_avatarIconIndex',
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 23,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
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
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                AnimatedSwitcher(
                                  duration: disableAnimations
                                      ? Duration.zero
                                      : const Duration(milliseconds: 200),
                                  child: Align(
                                    key: ValueKey(previewTagline),
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      previewTagline,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.88),
                                        fontSize: 13,
                                      ),
                                    ),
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
                      const SizedBox(height: 16),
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
              const SizedBox(height: 16),

              // 2. Monogram Accent Card
              _StaggeredSlideFade(
                animation: _stagger(0.15, 0.72),
                disableAnimations: disableAnimations,
                child: GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Monogram Accent',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Color(selectedAvatar.color)
                                  .withValues(alpha: 0.14),
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                            child: Text(
                              selectedAvatar.label,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(selectedAvatar.color),
                                fontWeight: FontWeight.w700,
                              ),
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
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 0.90,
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
                                  : const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? itemColor.withValues(
                                        alpha: isDark ? 0.22 : 0.10,
                                      )
                                    : colors.backgroundStart
                                        .withValues(alpha: 0.42),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selected
                                      ? itemColor
                                      : colors.glassBorder
                                          .withValues(alpha: 0.5),
                                  width: selected ? 1.6 : 1.0,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: itemColor,
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    alignment: Alignment.center,
                                    child: selected
                                        ? const Icon(
                                            Icons.check_rounded,
                                            size: 16,
                                            color: Colors.white,
                                          )
                                        : Text(
                                            _computeInitials(previewName),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                  ),
                                  const SizedBox(height: 5),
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
                                          ? (isDark
                                              ? Colors.white
                                              : itemColor)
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
                      const SizedBox(height: 16),
                      Text(
                        'Profile Role',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final preset in _taglinePresets)
                            _RolePill(
                              label: preset,
                              selected: !_customRoleActive &&
                                  _taglineCtrl.text.trim() == preset,
                              onTap: () => setState(() {
                                _customRoleActive = false;
                                _taglineCtrl.text = preset;
                              }),
                            ),
                          _RolePill(
                            label: '+ Custom',
                            selected: _customRoleActive,
                            onTap: () => setState(() {
                              _customRoleActive = true;
                              if (_taglinePresets
                                  .contains(_taglineCtrl.text.trim())) {
                                _taglineCtrl.clear();
                              }
                            }),
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: _customRoleActive
                            ? Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: TextFormField(
                                  controller: _taglineCtrl,
                                  textCapitalization: TextCapitalization.words,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    hintText: 'Enter custom role or tagline',
                                    prefixIcon:
                                        Icon(Icons.auto_awesome_outlined),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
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

class _RolePill extends StatelessWidget {
  const _RolePill({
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
    const royalBlue = Color(0xFF2563EB);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? royalBlue
              : colors.backgroundStart.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          border: Border.all(
            color: selected
                ? royalBlue
                : colors.glassBorder.withValues(alpha: 0.55),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const Icon(Icons.check_rounded, size: 14, color: Colors.white),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? Colors.white : colors.textPrimary,
              ),
            ),
          ],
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
