import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_logo.dart';

class AppLockScreen extends ConsumerStatefulWidget {
  const AppLockScreen({
    super.key,
    required this.onUnlocked,
    this.biometricEnabled = false,
    this.pinEnabled = true,
    this.shouldAutoPrompt = true,
  });

  final VoidCallback onUnlocked;
  final bool biometricEnabled;
  final bool pinEnabled;
  final bool shouldAutoPrompt;

  @override
  ConsumerState<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends ConsumerState<AppLockScreen> {
  final _pinCtrl = TextEditingController();
  String? _error;
  bool _prompting = false;

  @override
  void initState() {
    super.initState();
    if (widget.biometricEnabled && widget.shouldAutoPrompt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _unlockWithDevice();
      });
    }
  }

  @override
  void didUpdateWidget(covariant AppLockScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.biometricEnabled &&
        widget.shouldAutoPrompt &&
        !oldWidget.shouldAutoPrompt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _unlockWithDevice();
      });
    }
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _unlockWithDevice() async {
    if (_prompting || !mounted) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    setState(() {
      _prompting = true;
      _error = null;
    });
    final ok =
        await ref.read(securityServiceProvider).authenticateWithDevice();
    if (!mounted) return;
    setState(() => _prompting = false);
    if (ok) {
      widget.onUnlocked();
    } else if (!widget.pinEnabled) {
      setState(() => _error = 'Authentication cancelled. Tap below to unlock.');
    }
  }

  Future<void> _unlockWithPin() async {
    final ok = await ref
        .read(securityServiceProvider)
        .verifyPin(_pinCtrl.text.trim());
    if (ok) {
      widget.onUnlocked();
    } else {
      setState(() => _error = 'Incorrect PIN');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: GlassCard(
                  elevated: true,
                  borderRadius: VaultaRadii.featureCard,
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.bottomRight,
                        children: [
                          const VaultaLogo(size: 72),
                          Positioned(
                            right: -6,
                            bottom: -6,
                            child: Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: colors.primaryAccent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colors.surfaceElevated,
                                  width: 2.5,
                                ),
                              ),
                              child: const Icon(
                                Icons.lock_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Vaulta is Locked',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.biometricEnabled
                            ? 'Use your fingerprint, face, or device screen lock to continue'
                            : 'Enter your Vaulta PIN to view your finances',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 22),
                      if (widget.biometricEnabled) ...[
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primaryAccent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(VaultaRadii.pill),
                              ),
                            ),
                            onPressed: _prompting ? null : _unlockWithDevice,
                            icon: const Icon(
                              Icons.fingerprint_rounded,
                              size: 22,
                            ),
                            label: Text(
                              _prompting
                                  ? 'Verifying...'
                                  : 'Unlock with Device Lock',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        if (_error != null && !widget.pinEnabled) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style:
                                TextStyle(color: colors.danger, fontSize: 12.5),
                          ),
                        ],
                      ],
                      if (widget.pinEnabled) ...[
                        if (widget.biometricEnabled) ...[
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              const Expanded(child: Divider()),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                child: Text(
                                  'OR PIN',
                                  style:
                                      Theme.of(context).textTheme.labelMedium,
                                ),
                              ),
                              const Expanded(child: Divider()),
                            ],
                          ),
                          const SizedBox(height: 14),
                        ],
                        TextField(
                          controller: _pinCtrl,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Enter Vaulta PIN',
                            prefixIcon: const Icon(Icons.pin_outlined),
                            errorText: _error,
                            border: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.input),
                            ),
                          ),
                          onSubmitted: (_) => _unlockWithPin(),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(VaultaRadii.pill),
                              ),
                            ),
                            onPressed: _unlockWithPin,
                            child: const Text(
                              'Unlock with PIN',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
