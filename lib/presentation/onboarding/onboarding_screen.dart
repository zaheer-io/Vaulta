import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../domain/entities/user_profile.dart';
import '../auth/cloud_auth_screen.dart';
import '../navigation/vaulta_shell.dart';
import '../splash/splash_screen.dart';
import '../widgets/vaulta_logo.dart';

class _FocusOption {
  const _FocusOption({
    required this.label,
    required this.icon,
    required this.avatarColor,
  });

  final String label;
  final IconData icon;
  final int avatarColor;
}

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _userNameController = TextEditingController();

  int _avatarIndex = 0;
  String _selectedTagline = 'Personal Finance';
  bool _saving = false;

  static const List<IconData> _avatarIcons = [
    Icons.person_outline_rounded,
    Icons.face_outlined,
    Icons.account_balance_wallet_outlined,
    Icons.savings_outlined,
  ];

  static const List<_FocusOption> _focusOptions = [
    _FocusOption(
      label: 'Personal Finance',
      icon: Icons.account_balance_wallet_outlined,
      avatarColor: 0xFF111827,
    ),
    _FocusOption(
      label: 'Smart Saver',
      icon: Icons.savings_outlined,
      avatarColor: 0xFF059669,
    ),
    _FocusOption(
      label: 'Freelancer',
      icon: Icons.work_outline_rounded,
      avatarColor: 0xFF2563EB,
    ),
    _FocusOption(
      label: 'Family Budget',
      icon: Icons.people_outline_rounded,
      avatarColor: 0xFF7C3AED,
    ),
  ];

  @override
  void dispose() {
    _userNameController.dispose();
    super.dispose();
  }

  Future<void> _completeSetup() async {
    setState(() => _saving = true);
    try {
      final displayName = _userNameController.text.trim().isEmpty
          ? 'Vaulta User'
          : _userNameController.text.trim();
      final focus = _focusOptions.firstWhere(
        (f) => f.label == _selectedTagline,
        orElse: () => _focusOptions.first,
      );
      await ref.read(userProfileProvider.notifier).updateProfile(
            UserProfile(
              displayName: displayName,
              tagline: _selectedTagline,
              avatarColor: focus.avatarColor,
              avatarIconIndex: _avatarIndex,
            ),
          );

      await ref.read(onboardingCompletedProvider.notifier).markCompleted();
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          FadePageRoute<void>(page: const VaultaShell()),
          (_) => false,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Flat editorial Copilot Money / Wise palette
    final bgColor = isDark ? const Color(0xFF0B0F17) : const Color(0xFFF9F8F6);
    final cardColor = isDark ? const Color(0xFF131A26) : const Color(0xFFFFFFFF);
    final inkColor = isDark ? const Color(0xFFF9FAFB) : const Color(0xFF111827);
    final mutedColor =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final borderColor =
        isDark ? const Color(0xFF232B3A) : const Color(0xFFE5E7EB);
    final selectedBg = isDark ? const Color(0xFFF9FAFB) : const Color(0xFF111827);
    final selectedFg = isDark ? const Color(0xFF111827) : const Color(0xFFFFFFFF);

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 32,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Section: Header + Editorial Hero + Live Preview Card
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Hero(
                                  tag: 'vaulta_brand_logo',
                                  child: VaultaLogo(size: 30),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Vaulta',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.4,
                                    color: inkColor,
                                  ),
                                ),
                              ],
                            ),
                            GestureDetector(
                              onTap: () =>
                                  ref.read(themeModeProvider.notifier).toggle(),
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: cardColor,
                                  border: Border.all(color: borderColor),
                                ),
                                child: Icon(
                                  themeMode == ThemeMode.dark
                                      ? Icons.light_mode_outlined
                                      : Icons.dark_mode_outlined,
                                  size: 18,
                                  color: inkColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Text(
                          'Your money,\nprivately organized.',
                          style: TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            height: 1.12,
                            letterSpacing: -0.8,
                            color: inkColor,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Flat 1px-bordered Personal Wallet Preview Card
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: cardColor,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: borderColor),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: bgColor,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 18,
                                  color: inkColor,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Personal Wallet',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: inkColor,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      'Private & Offline-First',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: mutedColor,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF064E3B)
                                      : const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'Stored Locally',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? const Color(0xFF34D399)
                                        : const Color(0xFF059669),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),

                    // Middle Section: 52px Avatar + Name Input + 2x2 Focus Grid
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _avatarIndex =
                                      (_avatarIndex + 1) % _avatarIcons.length;
                                });
                              },
                              child: Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: cardColor,
                                  border: Border.all(color: borderColor),
                                ),
                                child: Icon(
                                  _avatarIcons[_avatarIndex],
                                  size: 24,
                                  color: inkColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _userNameController,
                                textCapitalization: TextCapitalization.words,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: inkColor,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Your name (optional)',
                                  hintStyle: TextStyle(
                                    color: mutedColor,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  filled: true,
                                  fillColor: cardColor,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 15,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(color: borderColor),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(color: borderColor),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide(
                                      color: inkColor,
                                      width: 1.3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Choose your focus',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: mutedColor,
                          ),
                        ),
                        const SizedBox(height: 10),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _focusOptions.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 1.75,
                          ),
                          itemBuilder: (context, index) {
                            final item = _focusOptions[index];
                            final selected = _selectedTagline == item.label;
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _selectedTagline = item.label);
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: selected ? selectedBg : cardColor,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: selected ? selectedBg : borderColor,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Icon(
                                      item.icon,
                                      size: 20,
                                      color: selected ? selectedFg : inkColor,
                                    ),
                                    Text(
                                      item.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: selected ? selectedFg : inkColor,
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

                    const SizedBox(height: 20),

                    // Bottom Thumb Zone: Solid Obsidian Pill CTA + Centered Restore Link
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 54,
                          child: FilledButton(
                            onPressed: _saving ? null : _completeSetup,
                            style: FilledButton.styleFrom(
                              backgroundColor: selectedBg,
                              foregroundColor: selectedFg,
                              elevation: 0,
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              _saving ? 'Setting up...' : 'Start Using Vaulta',
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: TextButton(
                            onPressed: _saving
                                ? null
                                : () async {
                                    final nav = Navigator.of(context);
                                    final ok = await nav.push<bool>(
                                      VaultaPageRoute(
                                        builder: (_) => const CloudAuthScreen(),
                                      ),
                                    );
                                    if (ok == true && mounted) {
                                      await ref
                                          .read(
                                            onboardingCompletedProvider
                                                .notifier,
                                          )
                                          .markCompleted();
                                      if (mounted) {
                                        nav.pushAndRemoveUntil(
                                          FadePageRoute<void>(
                                            page: const VaultaShell(),
                                          ),
                                          (_) => false,
                                        );
                                      }
                                    }
                                  },
                            style: TextButton.styleFrom(
                              foregroundColor: mutedColor,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                            ),
                            child: RichText(
                              textAlign: TextAlign.center,
                              text: TextSpan(
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: mutedColor,
                                ),
                                children: [
                                  const TextSpan(
                                    text: 'Already have a backup? ',
                                  ),
                                  TextSpan(
                                    text: 'Restore or Sign In',
                                    style: TextStyle(
                                      color: inkColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
      ),
    );
  }
}
