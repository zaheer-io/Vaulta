import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_logo.dart';
import '../widgets/vaulta_toast.dart';

/// Optional Cloud Account Sign-In / Sign-Up screen for multi-device sync.
class CloudAuthScreen extends ConsumerStatefulWidget {
  const CloudAuthScreen({super.key, this.onAuthenticated});

  final VoidCallback? onAuthenticated;

  @override
  ConsumerState<CloudAuthScreen> createState() => _CloudAuthScreenState();
}

class _CloudAuthScreenState extends ConsumerState<CloudAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _isCreateMode = false;
  bool _obscurePassword = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(userProfileProvider);
    if (profile.displayName != 'Vaulta User') {
      _nameCtrl.text = profile.displayName;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = ref.read(cloudAuthServiceProvider);
    if (!auth.isAvailable) {
      VaultaToast.error(
        context,
        'Firebase is not initialized yet. Check google-services.json.',
      );
      return;
    }

    setState(() => _busy = true);
    try {
      final UserCredential cred;
      if (_isCreateMode) {
        cred = await auth.registerWithEmail(
          email: _emailCtrl.text,
          password: _passwordCtrl.text,
          displayName: _nameCtrl.text,
        );
      } else {
        cred = await auth.signInWithEmail(
          email: _emailCtrl.text,
          password: _passwordCtrl.text,
        );
      }

      final uid = cred.user?.uid;
      if (uid != null) {
        await cred.user?.getIdToken(true);
        final result = await ref.read(cloudSyncServiceProvider).syncAll(uid);
        ref.read(lastCloudSyncProvider.notifier).set(result.syncedAt);
        await ref.read(userProfileProvider.notifier).reload();
      }

      if (mounted) {
        VaultaToast.success(
          context,
          _isCreateMode
              ? 'Account created & data synced!'
              : 'Signed in & data synced!',
        );
        widget.onAuthenticated?.call();
        Navigator.pop(context, true);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        VaultaToast.error(context, e.message ?? 'Authentication failed');
      }
    } catch (e) {
      if (mounted) {
        VaultaToast.error(context, 'Sync error: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      VaultaToast.warning(context, 'Enter your email address first');
      return;
    }
    try {
      await ref.read(cloudAuthServiceProvider).sendPasswordReset(email);
      if (mounted) {
        VaultaToast.info(context, 'Password reset email sent to $email');
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        VaultaToast.error(context, e.message ?? 'Could not send reset email');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(_isCreateMode ? 'Create Cloud Account' : 'Cloud Sign In'),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GlassCard(
                    elevated: true,
                    borderRadius: VaultaRadii.featureCard,
                    padding: const EdgeInsets.all(20),
                    gradientColors: [colors.primaryAccent],
                    child: Row(
                      children: [
                        const VaultaLogo(size: 48),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Optional Cloud Sync',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Sign in to sync wallets, transactions, budgets, and schedules across all your devices.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_isCreateMode) ...[
                          TextFormField(
                            controller: _nameCtrl,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Your Name',
                              prefixIcon: Icon(Icons.person_outline_rounded),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        TextFormField(
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Email Address',
                            hintText: 'you@example.com',
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          validator: (v) {
                            final t = (v ?? '').trim();
                            if (t.isEmpty || !t.contains('@')) {
                              return 'Enter a valid email';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordCtrl,
                          obscureText: _obscurePassword,
                          decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: const Icon(Icons.lock_outline_rounded),
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                          validator: (v) {
                            if ((v ?? '').length < 6) {
                              return 'Minimum 6 characters';
                            }
                            return null;
                          },
                        ),
                        if (!_isCreateMode)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _busy ? null : _resetPassword,
                              child: const Text('Forgot Password?'),
                            ),
                          )
                        else
                          const SizedBox(height: 16),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primaryAccent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                          ),
                          onPressed: _busy ? null : _submit,
                          child: Text(
                            _busy
                                ? 'Syncing...'
                                : (_isCreateMode
                                    ? 'Create Account & Sync'
                                    : 'Sign In & Sync'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(
                                    () => _isCreateMode = !_isCreateMode,
                                  ),
                          child: Text(
                            _isCreateMode
                                ? 'Already have an account? Sign In'
                                : 'New to Cloud Sync? Create an Account',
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
    );
  }
}

