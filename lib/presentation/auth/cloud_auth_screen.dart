import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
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
    final syncService = ref.read(cloudSyncServiceProvider);
    syncService.setAutoSyncSuppressed(true);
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
        if (!_isCreateMode && await syncService.hasLocalGuestData()) {
          if (!mounted) return;
          final choice = await _showLocalDataConflictDialog();
          if (choice == 'merge') {
            await syncService.remapDuplicateDefaultCategories();
            final result = await syncService.syncAll(uid);
            ref.read(lastCloudSyncProvider.notifier).set(result.syncedAt);
          } else if (choice == 'replace') {
            await ref.read(walletRepositoryProvider).deleteAllLocalData();
            await syncService.clearLastSuccessfulSyncAt();
            final result = await syncService.syncAll(uid);
            ref.read(lastCloudSyncProvider.notifier).set(result.syncedAt);
          } else {
            await auth.signOut();
            if (mounted) {
              VaultaToast.info(
                context,
                'Sign-in cancelled. Staying in local guest mode.',
              );
            }
            return;
          }
        } else {
          final result = await syncService.syncAll(uid);
          ref.read(lastCloudSyncProvider.notifier).set(result.syncedAt);
        }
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
      syncService.setAutoSyncSuppressed(false);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _showLocalDataConflictDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor =
        isDark ? const Color(0xFF131A26) : const Color(0xFFFFFFFF);
    final surfaceAlt =
        isDark ? const Color(0xFF1B2434) : const Color(0xFFF3F4F6);
    final inkColor = isDark ? const Color(0xFFF9FAFB) : const Color(0xFF111827);
    final mutedColor =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final borderColor =
        isDark ? const Color(0xFF232B3A) : const Color(0xFFE5E7EB);
    const royalBlue = Color(0xFF2563EB);
    const dangerRed = Color(0xFFEF4444);

    return showModalBottomSheet<String>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: mutedColor.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: royalBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.cloud_sync_rounded,
                      color: royalBlue,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Local Records Found',
                          style: TextStyle(
                            color: inkColor,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Choose how to handle existing device data.',
                          style: TextStyle(
                            color: mutedColor,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.pop(ctx, 'merge'),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: royalBlue.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: royalBlue.withValues(alpha: 0.35),
                        width: 1.3,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: royalBlue,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(
                            Icons.merge_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'Merge Both',
                                    style: TextStyle(
                                      color: inkColor,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: royalBlue.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Text(
                                      'Recommended',
                                      style: TextStyle(
                                        color: royalBlue,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Keep your local wallets & transactions and combine them with cloud data.',
                                style: TextStyle(
                                  color: mutedColor,
                                  fontSize: 12.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: royalBlue,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.pop(ctx, 'replace'),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: surfaceAlt,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: dangerRed.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(
                            Icons.cloud_download_rounded,
                            color: dangerRed,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Replace Local with Cloud',
                                style: TextStyle(
                                  color: inkColor,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Clear local device entries and restore only your cloud backup.',
                                style: TextStyle(
                                  color: mutedColor,
                                  fontSize: 12.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: mutedColor,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'cancel'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  'Cancel Sign-In',
                  style: TextStyle(
                    color: mutedColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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

  InputDecoration _fieldDecoration({
    required String label,
    String? hint,
    required IconData icon,
    required Color fillColor,
    required Color borderColor,
    required Color inkColor,
    required Color mutedColor,
    Widget? suffix,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(color: mutedColor, fontWeight: FontWeight.w500),
      hintStyle: TextStyle(color: mutedColor.withValues(alpha: 0.7)),
      prefixIcon: Icon(icon, size: 20, color: mutedColor),
      suffixIcon: suffix,
      filled: true,
      fillColor: fillColor,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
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
        borderSide: BorderSide(color: inkColor, width: 1.4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0B0F17) : const Color(0xFFF9F8F6);
    final cardColor = isDark ? const Color(0xFF131A26) : const Color(0xFFFFFFFF);
    final inkColor = isDark ? const Color(0xFFF9FAFB) : const Color(0xFF111827);
    final mutedColor =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final borderColor =
        isDark ? const Color(0xFF232B3A) : const Color(0xFFE5E7EB);
    final solidBtnBg =
        isDark ? const Color(0xFFF9FAFB) : const Color(0xFF111827);
    final solidBtnFg =
        isDark ? const Color(0xFF111827) : const Color(0xFFFFFFFF);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          icon: Icon(Icons.arrow_back_rounded, color: inkColor),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const VaultaLogo(size: 24),
            const SizedBox(width: 8),
            Text(
              'Vaulta Cloud',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: inkColor,
              ),
            ),
          ],
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _isCreateMode
                      ? 'Create your\ncloud backup.'
                      : 'Welcome back\nto Vaulta.',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    height: 1.14,
                    letterSpacing: -0.7,
                    color: inkColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _isCreateMode
                      ? 'Keep wallets, budgets, and recurring schedules synced across devices.'
                      : 'Sign in to restore your wallets, budgets, and transaction history.',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: mutedColor,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),

                // Segmented Mode Toggle (Sign In | Register)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      _AuthModePill(
                        label: 'Sign In',
                        selected: !_isCreateMode,
                        selectedBg: solidBtnBg,
                        selectedFg: solidBtnFg,
                        mutedColor: mutedColor,
                        onTap: _busy
                            ? null
                            : () => setState(() => _isCreateMode = false),
                      ),
                      _AuthModePill(
                        label: 'Create Account',
                        selected: _isCreateMode,
                        selectedBg: solidBtnBg,
                        selectedFg: solidBtnFg,
                        mutedColor: mutedColor,
                        onTap: _busy
                            ? null
                            : () => setState(() => _isCreateMode = true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // Form Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_isCreateMode) ...[
                        TextFormField(
                          controller: _nameCtrl,
                          textCapitalization: TextCapitalization.words,
                          style: TextStyle(
                            color: inkColor,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: _fieldDecoration(
                            label: 'Your Name',
                            icon: Icons.person_outline_rounded,
                            fillColor: bgColor,
                            borderColor: borderColor,
                            inkColor: inkColor,
                            mutedColor: mutedColor,
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      TextFormField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        style: TextStyle(
                          color: inkColor,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: _fieldDecoration(
                          label: 'Email Address',
                          hint: 'you@example.com',
                          icon: Icons.email_outlined,
                          fillColor: bgColor,
                          borderColor: borderColor,
                          inkColor: inkColor,
                          mutedColor: mutedColor,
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
                        style: TextStyle(
                          color: inkColor,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: _fieldDecoration(
                          label: 'Password',
                          icon: Icons.lock_outline_rounded,
                          fillColor: bgColor,
                          borderColor: borderColor,
                          inkColor: inkColor,
                          mutedColor: mutedColor,
                          suffix: IconButton(
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 19,
                              color: mutedColor,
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
                            style: TextButton.styleFrom(
                              foregroundColor: inkColor,
                            ),
                            child: const Text(
                              'Forgot password?',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                        )
                      else
                        const SizedBox(height: 16),
                      SizedBox(
                        height: 52,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: solidBtnBg,
                            foregroundColor: solidBtnFg,
                            elevation: 0,
                            shape: const StadiumBorder(),
                          ),
                          onPressed: _busy ? null : _submit,
                          child: _busy
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: solidBtnFg,
                                  ),
                                )
                              : Text(
                                  _isCreateMode
                                      ? 'Create Account & Sync'
                                      : 'Sign In & Sync',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Subtle security & privacy footer pill
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 18,
                        color: isDark
                            ? const Color(0xFF34D399)
                            : const Color(0xFF059669),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Private per-user Firestore sync. Your local SQLite data stays available offline anytime.',
                          style: TextStyle(
                            fontSize: 12,
                            color: mutedColor,
                            height: 1.35,
                          ),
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
    );
  }
}

class _AuthModePill extends StatelessWidget {
  const _AuthModePill({
    required this.label,
    required this.selected,
    required this.selectedBg,
    required this.selectedFg,
    required this.mutedColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color selectedBg;
  final Color selectedFg;
  final Color mutedColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? selectedBg : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: selected ? selectedFg : mutedColor,
            ),
          ),
        ),
      ),
    );
  }
}
