import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../navigation/vaulta_shell.dart';
import '../onboarding/onboarding_screen.dart';
import '../settings/app_lock_screen.dart';

/// Custom 450ms fade route that preserves Hero transitions.
class FadePageRoute<T> extends PageRouteBuilder<T> {
  FadePageRoute({required Widget page})
      : super(
          transitionDuration: const Duration(milliseconds: 450),
          reverseTransitionDuration: const Duration(milliseconds: 300),
          pageBuilder: (_, _, _) => page,
          transitionsBuilder: (_, animation, _, child) {
            return FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              ),
              child: child,
            );
          },
        );
}

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoOpacity;
  late final Animation<double> _contentOpacity;
  late final Animation<Offset> _contentSlide;

  Timer? _delayTimer;
  bool _minDelayDone = false;
  bool _lockChecked = false;
  bool _biometricEnabled = false;
  bool _pinEnabled = false;
  bool _locked = false;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );

    _logoScale = Tween<double>(begin: 0.88, end: 1.0).animate(
      CurvedAnimation(
        parent: _animCtrl,
        curve: const Interval(0.0, 0.78, curve: Curves.easeOutBack),
      ),
    );
    _logoOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _animCtrl,
        curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
      ),
    );

    // 150ms stagger -> 150 / 700 ≈ 0.214
    _contentOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _animCtrl,
        curve: const Interval(0.214, 1.0, curve: Curves.easeOutCubic),
      ),
    );
    _contentSlide = Tween<Offset>(
      begin: const Offset(0, 8),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _animCtrl,
        curve: const Interval(0.214, 1.0, curve: Curves.easeOutCubic),
      ),
    );

    _animCtrl.forward();
    _checkSecurityLock();

    _delayTimer = Timer(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      _minDelayDone = true;
      _tryNavigate();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _animCtrl.value = 1.0;
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _animCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkSecurityLock() async {
    try {
      final sec = ref.read(securityServiceProvider);
      final bio = await sec.isBiometricLockEnabled();
      final pin = await sec.isPinEnabled();
      if (!mounted) return;
      _biometricEnabled = bio;
      _pinEnabled = pin;
      _locked = bio || pin;
    } catch (_) {
      _biometricEnabled = false;
      _pinEnabled = false;
      _locked = false;
    } finally {
      if (mounted) {
        _lockChecked = true;
        _tryNavigate();
      }
    }
  }

  void _tryNavigate() {
    if (!mounted || _navigated || !_minDelayDone || !_lockChecked) return;
    final accountsAsync = ref.read(accountsStreamProvider);
    if (!accountsAsync.hasValue) return;

    final accounts = accountsAsync.value ?? const [];
    final onboardingCompleted = ref.read(onboardingCompletedProvider);

    _navigated = true;

    Widget target;
    if (accounts.isEmpty && !onboardingCompleted) {
      target = const OnboardingScreen();
    } else if (_locked) {
      target = _SplashLockWrapper(
        biometricEnabled: _biometricEnabled,
        pinEnabled: _pinEnabled,
      );
    } else {
      target = const VaultaShell();
    }

    Navigator.of(context).pushReplacement(FadePageRoute<void>(page: target));
  }

  @override
  Widget build(BuildContext context) {
    // Watch accounts stream so navigation triggers as soon as DB emits.
    ref.listen(accountsStreamProvider, (_, _) => _tryNavigate());

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF121212) : const Color(0xFFF9F8F6);
    final surfaceColor =
        isDark ? const Color(0xFF1E1E1E) : const Color(0xFFFFFFFF);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFE5E7EB);
    final titleColor =
        isDark ? const Color(0xFFF9FAFB) : const Color(0xFF111827);
    const mutedColor = Color(0xFF6B7280);
    final glowColor = isDark
        ? const Color(0xFF2878F0).withValues(alpha: 0.16)
        : const Color(0xFF2878F0).withValues(alpha: 0.10);

    return Scaffold(
      backgroundColor: bgColor,
      body: Stack(
        children: [
          // Subtle low-opacity radial gradient glow behind center icon
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.08),
                  radius: 0.65,
                  colors: [
                    glowColor,
                    bgColor.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                const Spacer(),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Centerpiece Logo with Hero tag 'vaulta_logo'
                      AnimatedBuilder(
                        animation: _animCtrl,
                        builder: (_, child) => Opacity(
                          opacity: _logoOpacity.value,
                          child: Transform.scale(
                            scale: _logoScale.value,
                            child: child,
                          ),
                        ),
                        child: Hero(
                          tag: 'vaulta_logo',
                          child: Container(
                            width: 112,
                            height: 112,
                            decoration: BoxDecoration(
                              color: surfaceColor,
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(color: borderColor, width: 1),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDark ? 0.38 : 0.08,
                                  ),
                                  blurRadius: 28,
                                  offset: const Offset(0, 12),
                                ),
                              ],
                            ),
                            padding: const EdgeInsets.all(18),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: Image.asset(
                                'assets/images/vaulta_logo.png',
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      // Title + Subtitle (staggered 150ms)
                      AnimatedBuilder(
                        animation: _animCtrl,
                        builder: (_, child) => Opacity(
                          opacity: _contentOpacity.value,
                          child: Transform.translate(
                            offset: _contentSlide.value,
                            child: child,
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'Vaulta',
                              style: TextStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1.0,
                                height: 1.1,
                                color: titleColor,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Private & Offline-First',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: mutedColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                // Bottom Footer pinned 32px above SafeArea bottom
                Padding(
                  padding: const EdgeInsets.only(bottom: 32),
                  child: AnimatedBuilder(
                    animation: _animCtrl,
                    builder: (_, child) => Opacity(
                      opacity: _contentOpacity.value,
                      child: Transform.translate(
                        offset: _contentSlide.value,
                        child: child,
                      ),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 14,
                          color: mutedColor,
                        ),
                        SizedBox(width: 6),
                        Text(
                          '100% On-Device Encrypted',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: mutedColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SplashLockWrapper extends StatelessWidget {
  const _SplashLockWrapper({
    required this.biometricEnabled,
    required this.pinEnabled,
  });

  final bool biometricEnabled;
  final bool pinEnabled;

  @override
  Widget build(BuildContext context) {
    return AppLockScreen(
      biometricEnabled: biometricEnabled,
      pinEnabled: pinEnabled,
      onUnlocked: () {
        Navigator.of(context).pushReplacement(
          FadePageRoute<void>(page: const VaultaShell()),
        );
      },
    );
  }
}
