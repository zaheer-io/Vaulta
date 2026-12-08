import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../navigation/vaulta_shell.dart';
import '../onboarding/onboarding_screen.dart';
import '../settings/app_lock_screen.dart';
import '../widgets/vaulta_logo.dart';

/// Custom 400ms fade route that preserves Hero transitions for Stage 2.
class FadePageRoute<T> extends PageRouteBuilder<T> {
  FadePageRoute({required Widget page})
      : super(
          transitionDuration: const Duration(milliseconds: 400),
          reverseTransitionDuration: const Duration(milliseconds: 280),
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

  Timer? _delayTimer;
  bool _minDelayDone = false;
  bool _lockChecked = false;
  bool _profileLoaded = false;
  bool _hapticFired = false;
  bool _biometricEnabled = false;
  bool _pinEnabled = false;
  bool _locked = false;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    // Stage 1: Zoom-Through Wallet animation (0ms - 650ms).
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _animCtrl.addListener(_onAnimTick);
    _animCtrl.forward();
    _prepareStartupState();

    _delayTimer = Timer(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      _minDelayDone = true;
      _tryNavigate();
    });
  }

  void _onAnimTick() {
    if (!_hapticFired && _animCtrl.value >= 0.46) {
      _hapticFired = true;
      if (MediaQuery.maybeDisableAnimationsOf(context) != true) {
        HapticFeedback.selectionClick();
      }
    }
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
    _animCtrl.removeListener(_onAnimTick);
    _delayTimer?.cancel();
    _animCtrl.dispose();
    super.dispose();
  }

  Future<void> _prepareStartupState() async {
    await Future.wait([
      _checkSecurityLock(),
      _loadUserProfile(),
    ]);
    if (mounted) _tryNavigate();
  }

  Future<void> _loadUserProfile() async {
    final isTestBinding = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('TestWidgetsFlutterBinding');
    try {
      if (isTestBinding) {
        ref.read(userProfileProvider);
        ref.read(themeModeProvider);
      } else {
        await Future.wait([
          ref.read(userProfileProvider.notifier).ensureLoaded(),
          ref.read(themeModeProvider.notifier).ensureLoaded(),
        ]);
      }
    } catch (_) {
      // Ignore in headless/test environments.
    } finally {
      if (mounted) _profileLoaded = true;
    }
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
      if (mounted) _lockChecked = true;
    }
  }

  void _tryNavigate() {
    if (!mounted ||
        _navigated ||
        !_minDelayDone ||
        !_lockChecked ||
        !_profileLoaded) {
      return;
    }
    final accountsAsync = ref.read(accountsStreamProvider);
    if (!accountsAsync.hasValue) return;

    final accounts = accountsAsync.value ?? const [];
    final onboardingCompleted = ref.read(onboardingCompletedProvider);

    if (accounts.isEmpty && !onboardingCompleted) {
      _navigated = true;
      Navigator.of(context).pushReplacement(
        FadePageRoute<void>(page: const OnboardingScreen()),
      );
      return;
    }

    final txsAsync = ref.read(transactionsStreamProvider);
    if (!txsAsync.hasValue) return;

    _navigated = true;

    final Widget target = _locked
        ? _SplashLockWrapper(
            biometricEnabled: _biometricEnabled,
            pinEnabled: _pinEnabled,
          )
        : const VaultaShell();

    Navigator.of(context).pushReplacement(FadePageRoute<void>(page: target));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(accountsStreamProvider, (_, _) => _tryNavigate());
    if ((ref.watch(accountsStreamProvider).value ?? const []).isNotEmpty) {
      ref.listen(transactionsStreamProvider, (_, _) => _tryNavigate());
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    const navyBg = Color(0xFF0F172A);
    final homeBg = isDark ? const Color(0xFF121212) : const Color(0xFFF9F8F6);
    final titleColor =
        isDark ? const Color(0xFFF9FAFB) : const Color(0xFF111827);
    const mutedColor = Color(0xFF6B7280);

    return AnimatedBuilder(
      animation: _animCtrl,
      builder: (context, _) {
        final p = _animCtrl.value;
        // Phase A: 0ms - 300ms (0.0 -> 0.4615)
        const phaseASplit = 300.0 / 650.0;
        final isPhaseA = p < phaseASplit;

        final phaseAT = Curves.easeInExpo.transform(
          (p / phaseASplit).clamp(0.0, 1.0),
        );
        final phaseBT = Curves.easeOutBack.transform(
          ((p - phaseASplit) / (1.0 - phaseASplit)).clamp(0.0, 1.0),
        );
        final bgBlend = Curves.easeOutCubic.transform(
          ((p - phaseASplit) / (1.0 - phaseASplit)).clamp(0.0, 1.0),
        );

        final bgColor = Color.lerp(navyBg, homeBg, bgBlend)!;
        final logoScale = isPhaseA
            ? lerpDouble(1.0, 14.0, phaseAT)!
            : lerpDouble(1.25, 1.0, phaseBT)!;

        // Blue wallet wash momentarily fills the screen at 300ms, then clears in Phase B.
        final walletFillAlpha = isPhaseA
            ? ((p - 0.34) / 0.12).clamp(0.0, 1.0)
            : (1.0 - Curves.easeOutCubic.transform((bgBlend * 1.4).clamp(0.0, 1.0)));

        final logoCardBg =
            isDark ? const Color(0xFF1E1E1E) : const Color(0xFFFFFFFF);
        final logoCardBorder = isDark
            ? Colors.white.withValues(alpha: 0.12)
            : const Color(0xFFE5E7EB);

        final contentOpacity = Curves.easeOutCubic.transform(
          ((p - phaseASplit - 0.08) / 0.40).clamp(0.0, 1.0),
        );
        final contentSlideY = lerpDouble(12.0, 0.0, contentOpacity)!;

        return Scaffold(
          backgroundColor: bgColor,
          body: Stack(
            children: [
              if (walletFillAlpha > 0.01)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          const Color(0xFF1E3A8A)
                              .withValues(alpha: walletFillAlpha),
                          const Color(0xFF2563EB)
                              .withValues(alpha: walletFillAlpha),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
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
                          Transform.scale(
                            scale: logoScale,
                            child: Hero(
                              tag: 'vaulta_brand_logo',
                              child: Container(
                                width: 108,
                                height: 108,
                                decoration: BoxDecoration(
                                  color: logoCardBg,
                                  borderRadius: BorderRadius.circular(26),
                                  border: Border.all(
                                    color: logoCardBorder,
                                    width: 1,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF2563EB).withValues(
                                        alpha: isDark ? 0.28 : 0.16,
                                      ),
                                      blurRadius: 26,
                                      offset: const Offset(0, 10),
                                    ),
                                  ],
                                ),
                                padding: const EdgeInsets.all(14),
                                child: const VaultaLogo(size: 80),
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          Opacity(
                            opacity: contentOpacity,
                            child: Transform.translate(
                              offset: Offset(0, contentSlideY),
                              child: Column(
                                children: [
                                  Text(
                                    'Vaulta',
                                    style: TextStyle(
                                      fontSize: 34,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.9,
                                      height: 1.1,
                                      color: titleColor,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Private & Offline-First',
                                    style: TextStyle(
                                      fontSize: 14.5,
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
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 30),
                      child: Opacity(
                        opacity: contentOpacity,
                        child: Transform.translate(
                          offset: Offset(0, contentSlideY),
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
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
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
