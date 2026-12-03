import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../domain/entities/user_profile.dart';
import '../auth/cloud_auth_screen.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_logo.dart';

class _OnboardingAvatarOption {
  const _OnboardingAvatarOption({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int color;
}

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with SingleTickerProviderStateMixin {
  final _userNameController = TextEditingController();
  late final AnimationController _entranceCtrl;

  int _avatarIndex = 0;
  String _selectedTagline = 'Personal Finance';
  bool _saving = false;

  static const List<_OnboardingAvatarOption> _builtInAvatars = [
    _OnboardingAvatarOption(
      icon: Icons.person_rounded,
      label: 'Classic',
      color: 0xFF2878F0,
    ),
    _OnboardingAvatarOption(
      icon: Icons.face_rounded,
      label: 'Smile',
      color: 0xFF0EA5E9,
    ),
    _OnboardingAvatarOption(
      icon: Icons.account_balance_wallet_rounded,
      label: 'Wallet',
      color: 0xFF21C997,
    ),
    _OnboardingAvatarOption(
      icon: Icons.savings_rounded,
      label: 'Saver',
      color: 0xFF7957F5,
    ),
    _OnboardingAvatarOption(
      icon: Icons.trending_up_rounded,
      label: 'Growth',
      color: 0xFF10B981,
    ),
    _OnboardingAvatarOption(
      icon: Icons.workspace_premium_rounded,
      label: 'Pro',
      color: 0xFFF59E0B,
    ),
    _OnboardingAvatarOption(
      icon: Icons.bolt_rounded,
      label: 'Spark',
      color: 0xFFF04475,
    ),
    _OnboardingAvatarOption(
      icon: Icons.shield_rounded,
      label: 'Vault',
      color: 0xFF6366F1,
    ),
  ];

  static const _taglines = [
    'Personal Finance',
    'Smart Saver',
    'Freelancer',
    'Family Budget',
  ];

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    )..forward();
  }

  @override
  void dispose() {
    _entranceCtrl.dispose();
    _userNameController.dispose();
    super.dispose();
  }

  Animation<double> _stagger(double begin, double end) {
    return CurvedAnimation(
      parent: _entranceCtrl,
      curve: Interval(begin, end, curve: Curves.easeOutCubic),
    );
  }

  Future<void> _completeSetup() async {
    setState(() => _saving = true);
    try {
      final displayName = _userNameController.text.trim().isEmpty
          ? 'Vaulta User'
          : _userNameController.text.trim();
      final selectedAvatar = _builtInAvatars[_avatarIndex];
      await ref.read(userProfileProvider.notifier).updateProfile(
            UserProfile(
              displayName: displayName,
              tagline: _selectedTagline,
              avatarColor: selectedAvatar.color,
              avatarIconIndex: _avatarIndex,
            ),
          );

      await ref.read(onboardingCompletedProvider.notifier).markCompleted();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final themeMode = ref.watch(themeModeProvider);
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final selectedAvatar = _builtInAvatars[_avatarIndex];
    final avatarColor = Color(selectedAvatar.color);

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Top Brand Bar
                _StaggeredEntrance(
                  animation: _stagger(0.0, 0.45),
                  disableAnimations: disableAnimations,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const VaultaLogo(size: 44),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Vaulta',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              Text(
                                'Private & Offline-First',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      IconButton(
                        tooltip: 'Toggle theme',
                        onPressed: () {
                          ref.read(themeModeProvider.notifier).toggle();
                        },
                        icon: Icon(
                          themeMode == ThemeMode.dark
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // 2. Hero Welcome Section
                _StaggeredEntrance(
                  animation: _stagger(0.08, 0.55),
                  disableAnimations: disableAnimations,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your money,\nprivately organized.',
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                              letterSpacing: -0.5,
                            ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Track expenses, set daily or monthly budgets, and sync across devices only when you choose.',
                        style: TextStyle(
                          fontSize: 14,
                          color: colors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // 3. Key Highlights Card
                _StaggeredEntrance(
                  animation: _stagger(0.16, 0.65),
                  disableAnimations: disableAnimations,
                  child: GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _FeatureRow(
                          icon: Icons.lock_outline_rounded,
                          color: colors.primaryAccent,
                          title: 'On-Device Privacy',
                          subtitle: 'All financial records stay encrypted locally.',
                        ),
                        const SizedBox(height: 12),
                        _FeatureRow(
                          icon: Icons.bolt_rounded,
                          color: colors.income,
                          title: 'Smart Daily & Monthly Budgets',
                          subtitle: 'Stay on track with instant safe-to-spend alerts.',
                        ),
                        const SizedBox(height: 12),
                        _FeatureRow(
                          icon: Icons.cloud_sync_outlined,
                          color: colors.brandViolet,
                          title: 'Optional Multi-Device Sync',
                          subtitle: 'Sign in anytime to back up or restore your data.',
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 4. Quick Profile Card
                _StaggeredEntrance(
                  animation: _stagger(0.24, 0.78),
                  disableAnimations: disableAnimations,
                  child: GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            AnimatedContainer(
                              duration: disableAnimations
                                  ? Duration.zero
                                  : const Duration(milliseconds: 220),
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: avatarColor.withValues(alpha: 0.16),
                                border: Border.all(
                                  color: avatarColor.withValues(alpha: 0.45),
                                  width: 1.5,
                                ),
                              ),
                              child: Icon(
                                selectedAvatar.icon,
                                color: avatarColor,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Personalize Profile',
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                  Text(
                                    'Optional — change anytime in Settings',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 44,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _builtInAvatars.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, idx) {
                              final option = _builtInAvatars[idx];
                              final selected = _avatarIndex == idx;
                              final c = Color(option.color);
                              return GestureDetector(
                                onTap: () {
                                  if (ref.read(hapticFeedbackProvider)) {
                                    HapticFeedback.selectionClick();
                                  }
                                  setState(() => _avatarIndex = idx);
                                },
                                child: AnimatedContainer(
                                  duration: disableAnimations
                                      ? Duration.zero
                                      : const Duration(milliseconds: 180),
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: selected
                                        ? c.withValues(alpha: 0.22)
                                        : colors.glassSurface,
                                    border: Border.all(
                                      color: selected ? c : colors.glassBorder,
                                      width: selected ? 2 : 1,
                                    ),
                                  ),
                                  child: Icon(
                                    option.icon,
                                    size: 20,
                                    color: selected ? c : colors.textSecondary,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _userNameController,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Your Name (optional)',
                            hintText: 'e.g. Zaheer',
                            prefixIcon: Icon(Icons.person_outline_rounded),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _taglines.map((tag) {
                            final selected = _selectedTagline == tag;
                            return ChoiceChip(
                              label: Text(tag),
                              selected: selected,
                              onSelected: (_) =>
                                  setState(() => _selectedTagline = tag),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // 5. Primary CTA
                _StaggeredEntrance(
                  animation: _stagger(0.36, 0.92),
                  disableAnimations: disableAnimations,
                  child: AnimatedContainer(
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 260),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      color: avatarColor,
                      boxShadow: [
                        BoxShadow(
                          color: avatarColor.withValues(alpha: 0.28),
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
                          borderRadius:
                              BorderRadius.circular(VaultaRadii.pill),
                        ),
                      ),
                      onPressed: _saving ? null : _completeSetup,
                      child: Text(
                        _saving ? 'Setting up...' : 'Start Using Vaulta',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 6. Optional Account Sign-In & Restore Card
                _StaggeredEntrance(
                  animation: _stagger(0.45, 1.0),
                  disableAnimations: disableAnimations,
                  child: GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: colors.primaryAccent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.cloud_download_outlined,
                            color: colors.primaryAccent,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Cloud Account (Optional)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                'Sign in to restore your wallets & history',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(context).push(
                                    VaultaPageRoute(
                                      builder: (_) => const CloudAuthScreen(),
                                    ),
                                  ),
                          child: const Text('Sign In'),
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
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StaggeredEntrance extends StatelessWidget {
  const _StaggeredEntrance({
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
