import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../data/services/backup_service.dart';
import '../../data/services/currency_service.dart';
import '../../data/services/portability_service.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/budget.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/recurring_rule.dart';
import '../../domain/entities/transaction_record.dart';
import '../auth/cloud_auth_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../profile/user_profile_screen.dart';
import '../splash/splash_screen.dart';
import 'manage_categories_tags_screen.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/currency_fx_sheet.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_logo.dart';
import '../widgets/vaulta_toast.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _pinEnabled = false;
  bool _biometricEnabled = false;
  bool _busy = false;
  bool _isOnline = true;

  @override
  void initState() {
    super.initState();
    _loadPinState();
    _refreshConnectivity();
  }

  Future<bool> _hasNetwork() async {
    try {
      final result = await InternetAddress.lookup('firestore.googleapis.com')
          .timeout(const Duration(seconds: 2));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _refreshConnectivity() async {
    if (ref.read(cloudAuthServiceProvider).currentUser == null) return;
    try {
      final result = await InternetAddress.lookup('firestore.googleapis.com');
      final online = result.isNotEmpty && result.first.rawAddress.isNotEmpty;
      if (mounted && online != _isOnline) {
        setState(() => _isOnline = online);
      }
    } catch (_) {
      if (mounted && _isOnline) {
        setState(() => _isOnline = false);
      }
    }
  }

  Future<void> _loadPinState() async {
    final sec = ref.read(securityServiceProvider);
    final enabled = await sec.isPinEnabled();
    final bioEnabled = await sec.isBiometricLockEnabled();
    if (mounted) {
      setState(() {
        _pinEnabled = enabled;
        _biometricEnabled = bioEnabled;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final themeMode = ref.watch(themeModeProvider);
    final hideBalances = ref.watch(privacyHideBalancesProvider);
    final profile = ref.watch(userProfileProvider);
    final cloudUser = ref.watch(cloudUserStreamProvider).value;
    final lastSync = ref.watch(lastCloudSyncProvider);

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Settings & Privacy')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            // 1. Premium Royal Blue User, Vault & Sync Hero Card
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(VaultaRadii.featureCard),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF1E3A8A),
                    Color(0xFF2563EB),
                    Color(0xFF3B82F6),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.28),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) => const UserProfileScreen(),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: Color(profile.avatarColor)
                                .withValues(alpha: 0.90),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.55),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.18),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            profile.initials,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                profile.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                cloudUser?.email ?? profile.tagline,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.84),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius:
                                BorderRadius.circular(VaultaRadii.pill),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Profile',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(width: 3),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _showTrustExplainerSheet(context),
                            child: Row(
                              children: [
                                Icon(
                                  (cloudUser != null && _isOnline)
                                      ? Icons.verified_user_rounded
                                      : Icons.shield_outlined,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    cloudUser == null
                                        ? 'Offline Mode • Local Encrypted'
                                        : (lastSync == null
                                            ? 'E2E Encrypted • Sync On'
                                            : 'Synced • ${TimeOfDay.fromDateTime(lastSync).format(context)}'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (cloudUser == null)
                          GestureDetector(
                            onTap: () => Navigator.of(context).push(
                              VaultaPageRoute(
                                builder: (_) => const CloudAuthScreen(),
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius:
                                    BorderRadius.circular(VaultaRadii.pill),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.cloud_outlined,
                                    size: 14,
                                    color: Color(0xFF1E3A8A),
                                  ),
                                  SizedBox(width: 5),
                                  Text(
                                    'Cloud Sync',
                                    style: TextStyle(
                                      color: Color(0xFF1E3A8A),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          GestureDetector(
                            onTap: _busy
                                ? null
                                : () async {
                                    setState(() => _busy = true);
                                    try {
                                      final res = await ref
                                          .read(cloudSyncServiceProvider)
                                          .syncAll(cloudUser.uid);
                                      ref
                                          .read(lastCloudSyncProvider.notifier)
                                          .set(res.syncedAt);
                                      await ref
                                          .read(userProfileProvider.notifier)
                                          .reload();
                                      if (context.mounted) {
                                        VaultaToast.success(
                                          context,
                                          'Synced (${res.pushedCount} up, ${res.pulledCount} down)',
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        VaultaToast.error(
                                          context,
                                          'Sync failed: $e',
                                        );
                                      }
                                    } finally {
                                      if (mounted) {
                                        setState(() => _busy = false);
                                      }
                                    }
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius:
                                    BorderRadius.circular(VaultaRadii.pill),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _busy
                                        ? Icons.hourglass_top_rounded
                                        : Icons.sync_rounded,
                                    size: 14,
                                    color: const Color(0xFF1E3A8A),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    _busy ? 'Syncing' : 'Sync Now',
                                    style: const TextStyle(
                                      color: Color(0xFF1E3A8A),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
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
            ),
            const SizedBox(height: 20),

            // 3. Unified Segmented Pill Track (Appearance)
            _SectionLabel('Appearance'),
            const SizedBox(height: 8),
            _AppearanceSegmentedTrack(
              themeMode: themeMode,
              onChanged: (mode) =>
                  ref.read(themeModeProvider.notifier).setThemeMode(mode),
            ),
            const SizedBox(height: 20),

            // 4. Hub-and-Spoke Drill-Downs (Modern Grouped Menu Cards)
            _SectionLabel('Vault & Workspace'),
            const SizedBox(height: 8),
            GlassCard(
              level: GlassSurfaceLevel.standard,
              borderRadius: 20,
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _SettingsMenuRow(
                    icon: Icons.category_outlined,
                    iconColor: const Color(0xFF2563EB),
                    title: 'Categories, Labels & Locations',
                    subtitle: 'Icons, tags & time windows',
                    onTap: () => Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) => const ManageCategoriesTagsScreen(),
                      ),
                    ),
                  ),
                  _SettingsRowDivider(colors: colors),
                  _SettingsMenuRow(
                    icon: Icons.lock_outline_rounded,
                    iconColor: const Color(0xFF059669),
                    title: 'Security & Privacy',
                    subtitle: (_biometricEnabled || _pinEnabled)
                        ? 'App Lock enabled${hideBalances ? ' • Balances hidden' : ''}'
                        : (hideBalances
                            ? 'Balances hidden'
                            : 'PIN, biometrics & balance masking'),
                    onTap: () => Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) => _SecurityPrivacyPage(
                          initialBiometric: _biometricEnabled,
                          initialPin: _pinEnabled,
                          onToggleBiometric: _toggleBiometricLock,
                          onTogglePin: _togglePin,
                        ),
                      ),
                    ),
                  ),
                  _SettingsRowDivider(colors: colors),
                  _SettingsMenuRow(
                    icon: Icons.notifications_none_rounded,
                    iconColor: const Color(0xFFD97706),
                    title: 'Notifications & Reminders',
                    subtitle: 'Salary, bills & budget alerts',
                    onTap: () => Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) => _NotificationsSettingsPage(
                          onRequestPermission: _requestNotificationPermission,
                        ),
                      ),
                    ),
                  ),
                  _SettingsRowDivider(colors: colors),
                  _SettingsMenuRow(
                    icon: Icons.cloud_upload_outlined,
                    iconColor: const Color(0xFF4F46E5),
                    title: 'Backup, Restore & Export',
                    subtitle: 'Encrypted ZIP, JSON, CSV & PDF',
                    onTap: () => Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) => _BackupExportPage(
                          onExportJson: _exportJsonBackup,
                          onImportJson: _importJsonBackup,
                          onCreateBackup: _createBackup,
                          onRestoreBackup: _restoreBackup,
                          onExportCsv: _exportCsv,
                          onExportPdf: _exportPdf,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 5. Compact Preferences Card
            _SectionLabel('Preferences'),
            const SizedBox(height: 8),
            GlassCard(
              level: GlassSurfaceLevel.standard,
              borderRadius: 20,
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _SettingsToggleRow(
                    icon: Icons.vibration_rounded,
                    iconColor: const Color(0xFF2563EB),
                    title: 'Keypad Vibration',
                    subtitle: 'Haptic feedback when typing amounts',
                    value: ref.watch(hapticFeedbackProvider),
                    onChanged: (v) =>
                        ref.read(hapticFeedbackProvider.notifier).set(v),
                  ),
                  _SettingsRowDivider(colors: colors),
                  PopupMenuButton<int>(
                    initialValue: ref.watch(weekStartProvider),
                    onSelected: (v) =>
                        ref.read(weekStartProvider.notifier).set(v),
                    itemBuilder: (ctx) => const [
                      PopupMenuItem(
                        value: DateTime.monday,
                        child: Text('Monday'),
                      ),
                      PopupMenuItem(
                        value: DateTime.sunday,
                        child: Text('Sunday'),
                      ),
                    ],
                    child: _SettingsMenuRow(
                      icon: Icons.calendar_view_week_rounded,
                      iconColor: const Color(0xFF0D9488),
                      title: 'Week Starts On',
                      trailing: _TrailingValuePill(
                        label: ref.watch(weekStartProvider) == DateTime.sunday
                            ? 'Sunday'
                            : 'Monday',
                      ),
                    ),
                  ),
                  _SettingsRowDivider(colors: colors),
                  Builder(
                    builder: (ctx) {
                      final curCode = ref.watch(defaultCurrencyProvider);
                      final curInfo = CurrencyService.infoFor(curCode);
                      return _SettingsMenuRow(
                        icon: Icons.currency_exchange_rounded,
                        iconColor: const Color(0xFF0EA5E9),
                        title: 'Currency',
                        subtitle: 'Primary display currency',
                        trailing: _TrailingValuePill(
                          label: '${curInfo.code} (${curInfo.symbol})',
                        ),
                        onTap: () => showCurrencySheet(context, initialTab: 0),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 6. About & Legal
            _SectionLabel('About & Legal'),
            const SizedBox(height: 8),
            GlassCard(
              level: GlassSurfaceLevel.standard,
              borderRadius: 20,
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _SettingsMenuRow(
                    icon: Icons.policy_outlined,
                    iconColor: const Color(0xFF475569),
                    title: 'Privacy Policy & Terms',
                    subtitle: 'Offline-first storage, sync & data rights',
                    onTap: () => Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) => const _PrivacyPolicyPage(),
                      ),
                    ),
                  ),
                  _SettingsRowDivider(colors: colors),
                  _SettingsMenuRow(
                    icon: Icons.code_rounded,
                    iconColor: const Color(0xFF2563EB),
                    title: 'About & Developer',
                    subtitle: 'Muhammed Zaheer R • v1.0.8',
                    onTap: () => Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) => const _AboutDeveloperPage(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            _SectionLabel('Account'),
            const SizedBox(height: 8),
            GlassCard(
              level: GlassSurfaceLevel.standard,
              borderRadius: 20,
              padding: EdgeInsets.zero,
              child: _SettingsMenuRow(
                icon: Icons.manage_accounts_outlined,
                iconColor: const Color(0xFFE11D48),
                title: 'Account & Data Management',
                subtitle: cloudUser != null
                    ? 'Sign out, erase local data & delete account'
                    : 'Erase local device data',
                onTap: () => Navigator.of(context).push(
                  VaultaPageRoute(
                    builder: (_) => _AccountDataPage(
                      onSignOut: _handleSignOut,
                      onEraseLocal: _deleteAllData,
                      onDeleteCloud: _deleteCloudAccount,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Center(
              child: Text(
                'Vaulta v1.0.8 • Private & Offline-First',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.textSecondary.withValues(alpha: 0.7),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showTrustExplainerSheet(BuildContext context) async {
    final colors = context.vaultaColors;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: GlassCard(
            elevated: true,
            borderRadius: VaultaRadii.sheet,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: colors.textSecondary.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    const VaultaLogo(size: 40),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Privacy & Local Vault',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                        Text(
                          '100% Offline-First • Zero Ads',
                          style: Theme.of(ctx).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  '• All wallets, transactions, budgets, and locations are stored locally in an encrypted on-device SQLite database.\n'
                  '• Cloud Sync is strictly optional — only enabled if you sign in.\n'
                  '• Backups are protected in ZIP archives with integrity verification.',
                  style: TextStyle(height: 1.5),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Got it'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _requestNotificationPermission() async {
    try {
      final status = await Permission.notification.status;
      if (!status.isGranted) {
        await Permission.notification.request();
      }
    } catch (_) {
      // Ignore on unsupported platforms/tests
    }
  }

  Future<bool> _confirmSensitiveAction(String reason) async {
    final sec = ref.read(securityServiceProvider);
    if (await sec.isBiometricLockEnabled()) {
      return sec.authenticateWithDevice(reason: reason);
    }
    return true;
  }

  Future<void> _toggleBiometricLock(bool enable) async {
    final sec = ref.read(securityServiceProvider);
    if (!enable) {
      final ok = await _confirmSensitiveAction(
        'Authenticate to disable screen lock',
      );
      if (!ok) return;
      await sec.setBiometricLockEnabled(false);
      if (mounted) setState(() => _biometricEnabled = false);
      return;
    }
    final supported = await sec.isDeviceAuthSupported();
    if (!supported) {
      if (mounted) {
        VaultaToast.warning(
          context,
          'Set up a screen lock or biometric on this device first',
        );
      }
      return;
    }
    final confirmed = await sec.authenticateWithDevice(
      reason: 'Confirm device lock to protect Vaulta',
    );
    if (!confirmed) return;
    await sec.setBiometricLockEnabled(true);
    if (mounted) setState(() => _biometricEnabled = true);
  }

  Future<void> _togglePin(bool enable) async {
    final sec = ref.read(securityServiceProvider);
    if (!enable) {
      await sec.disablePin();
      setState(() => _pinEnabled = false);
      return;
    }
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set App Lock PIN'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Minimum 4 digits'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save PIN'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().length >= 4) {
      await sec.setPin(ctrl.text.trim());
      if (mounted) setState(() => _pinEnabled = true);
    }
  }

  Future<String?> _saveExportWithPicker({
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final savedUri = await FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      bytes: bytes,
    );
    if (savedUri == null) return null;
    if (savedUri.scheme == 'file' || savedUri.scheme.isEmpty) {
      try {
        final filePath = savedUri.scheme == 'file'
            ? savedUri.toFilePath()
            : savedUri.path;
        final outFile = File(filePath);
        if (!await outFile.exists() || await outFile.length() == 0) {
          await outFile.writeAsBytes(bytes, flush: true);
        }
        return filePath;
      } catch (_) {}
    }
    return fileName;
  }

  Future<void> _createBackup() async {
    setState(() => _busy = true);
    try {
      final dir = await getApplicationDocumentsDirectory();
      final dbFile = File(p.join(dir.path, 'vaulta_wallet.sqlite'));
      final receiptsDir =
          await ref.read(receiptStorageProvider).getReceiptsDirectory();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final tempZip = File(p.join(dir.path, 'vaulta_backup_$ts.zip'));
      await BackupService.createBackup(
        databaseFile: dbFile,
        receiptsDir: receiptsDir,
        destinationZip: tempZip,
        schemaVersion: ref.read(appDatabaseProvider).schemaVersion,
        database: ref.read(appDatabaseProvider),
      );
      final zipBytes = await tempZip.readAsBytes();
      if (await tempZip.exists()) {
        await tempZip.delete();
      }
      final savedPath = await _saveExportWithPicker(
        dialogTitle: 'Save Vaulta ZIP Backup',
        fileName: 'vaulta_backup_$ts.zip',
        bytes: zipBytes,
      );
      if (savedPath != null && mounted) {
        VaultaToast.success(
          context,
          'ZIP backup saved: ${p.basename(savedPath)}',
        );
      }
    } catch (e) {
      if (mounted) {
        VaultaToast.error(context, 'Backup failed: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackup() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (picked.isEmpty || picked.first.path == null) return;
    final zipFile = File(picked.first.path!);

    final check = await BackupService.verifyBackup(
      zipFile,
      maxSupportedSchemaVersion: ref.read(appDatabaseProvider).schemaVersion,
    );
    if (!check.isValid) {
      if (mounted) {
        VaultaToast.error(context, check.error ?? 'Invalid backup');
      }
      return;
    }

    if (!mounted) return;
    final cloudUser = ref.read(cloudAuthServiceProvider).currentUser;
    String? restoreMode;
    if (cloudUser != null) {
      restoreMode = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Restore Backup While Signed In'),
          content: const Text(
            'You are signed in to Cloud Sync. Should this backup overwrite your cloud data after restart, or sign out and restore locally?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'local_only'),
              child: const Text('Sign Out & Restore Locally'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'overwrite_cloud'),
              child: const Text('Overwrite Cloud with Backup'),
            ),
          ],
        ),
      );
      if (restoreMode == null) return;
    } else {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace Local Data?'),
          content: const Text(
            'Restoring this verified backup will replace your current local database and receipts.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      restoreMode = 'local_only';
    }

    if (!await _confirmSensitiveAction('Authenticate to restore backup')) {
      return;
    }

    final syncService = ref.read(cloudSyncServiceProvider);
    if (cloudUser != null && restoreMode == 'overwrite_cloud') {
      await syncService.setPendingCloudOverwriteUid(cloudUser.uid);
    } else {
      await syncService.setPendingCloudOverwriteUid(null);
      if (cloudUser != null) {
        await ref.read(cloudAuthServiceProvider).signOut();
      }
    }

    final dir = await getApplicationDocumentsDirectory();
    final dbFile = File(p.join(dir.path, 'vaulta_wallet.sqlite'));
    final receiptsDir =
        await ref.read(receiptStorageProvider).getReceiptsDirectory();
    await BackupService.restoreBackup(
      zipFile: zipFile,
      destinationDbFile: dbFile,
      destinationReceiptsDir: receiptsDir,
      maxSupportedSchemaVersion: ref.read(appDatabaseProvider).schemaVersion,
    );
    if (mounted) {
      VaultaToast.success(
        context,
        restoreMode == 'overwrite_cloud'
            ? 'Backup restored. Restart Vaulta to reload & sync to cloud.'
            : 'Backup restored. Restart Vaulta to reload data.',
      );
    }
  }

  Future<void> _exportCsv() async {
    final accounts = {
      for (final a
          in ref.read(accountsStreamProvider).value ?? const <Account>[])
        a.id: a,
    };
    final cats = {
      for (final c
          in ref.read(categoriesStreamProvider).value ??
              const <CategoryEntity>[])
        c.id: c,
    };
    final txs = ref.read(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final csv = PortabilityService.exportTransactionsCsv(
      txs,
      accountsById: accounts,
      categoriesById: cats,
    );
    final ts = DateTime.now().millisecondsSinceEpoch;
    final savedPath = await _saveExportWithPicker(
      dialogTitle: 'Save Transactions CSV',
      fileName: 'vaulta_transactions_$ts.csv',
      bytes: Uint8List.fromList(utf8.encode(csv)),
    );
    if (savedPath != null && mounted) {
      VaultaToast.success(context, 'CSV saved: ${p.basename(savedPath)}');
    }
  }

  Future<void> _exportJsonBackup() async {
    setState(() => _busy = true);
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final jsonStr = await BackupService.exportFullJsonBackup(
        ref.read(appDatabaseProvider),
      );
      final savedPath = await _saveExportWithPicker(
        dialogTitle: 'Save Full JSON Backup',
        fileName: 'vaulta_backup_$ts.json',
        bytes: Uint8List.fromList(utf8.encode(jsonStr)),
      );
      if (savedPath != null && mounted) {
        VaultaToast.success(
          context,
          'JSON backup saved: ${p.basename(savedPath)}',
        );
      }
    } catch (e) {
      if (mounted) {
        VaultaToast.error(context, 'JSON backup failed: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importJsonBackup() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked.isEmpty || picked.first.path == null) return;
    final jsonFile = File(picked.first.path!);
    final content = await jsonFile.readAsString();
    final db = ref.read(appDatabaseProvider);

    final preview = BackupService.previewFullJsonBackup(
      content,
      maxSupportedSchemaVersion: db.schemaVersion,
    );
    if (!preview.isValid) {
      if (mounted) {
        VaultaToast.error(context, preview.error ?? 'Invalid JSON backup.');
      }
      return;
    }

    if (!mounted) return;
    // Returns null = cancel, false = merge, true = replace all
    final replaceAll = await showDialog<bool?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import JSON Backup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Verified Vaulta JSON backup containing:',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Text('• Wallets / Accounts: ${preview.accountsCount}'),
            Text('• Categories: ${preview.categoriesCount}'),
            Text('• Tags: ${preview.tagsCount}'),
            Text('• Transactions: ${preview.transactionsCount}'),
            Text('• Budgets: ${preview.budgetsCount}'),
            Text('• Recurring Rules: ${preview.recurringRulesCount}'),
            Text('• Salary Schedules: ${preview.salarySchedulesCount}'),
            Text('• Settings & Locations: ${preview.appSettingsCount}'),
            const SizedBox(height: 12),
            const Text(
              'Choose Merge to keep existing records and update/add from backup, or Replace All to overwrite local data.',
              style: TextStyle(fontSize: 12.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Merge'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Replace All'),
          ),
        ],
      ),
    );
    if (replaceAll == null) return;

    if (!await _confirmSensitiveAction('Authenticate to import JSON backup')) {
      return;
    }

    setState(() => _busy = true);
    try {
      final result = await BackupService.importFullJsonBackup(
        db,
        content,
        maxSupportedSchemaVersion: db.schemaVersion,
        replaceExisting: replaceAll,
      );
      ref.invalidate(accountsStreamProvider);
      ref.invalidate(categoriesStreamProvider);
      ref.invalidate(tagsStreamProvider);
      ref.invalidate(transactionsStreamProvider);
      ref.invalidate(transactionTagIdsStreamProvider);
      ref.invalidate(budgetsStreamProvider);
      ref.invalidate(recurringRulesStreamProvider);
      ref.invalidate(recurringOccurrencesStreamProvider);
      ref.invalidate(salarySchedulesStreamProvider);
      ref.invalidate(savedLocationsStreamProvider);

      if (mounted) {
        VaultaToast.success(
          context,
          'Imported ${result.totalImported} records (${result.accountsImported} wallets, ${result.transactionsImported} txns, ${result.budgetsImported} budgets).',
        );
      }
    } catch (e) {
      if (mounted) {
        VaultaToast.error(context, 'JSON import failed: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportPdf() async {
    final accounts =
        ref.read(accountsStreamProvider).value ?? const <Account>[];
    final categories = {
      for (final c
          in ref.read(categoriesStreamProvider).value ??
              const <CategoryEntity>[])
        c.id: c,
    };
    final txs = ref.read(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final budgets =
        ref.read(budgetsStreamProvider).value ?? const <BudgetEntity>[];
    final rules = ref.read(recurringRulesStreamProvider).value ??
        const <RecurringRuleEntity>[];
    final salaries = ref.read(salarySchedulesStreamProvider).value ??
        const <SalaryScheduleEntity>[];

    final bytes = await PortabilityService.buildPdfReport(
      title: 'Complete Financial Summary',
      transactions: txs,
      accounts: accounts,
      categoriesById: categories,
      budgets: budgets,
      recurringRules: rules,
      salarySchedules: salaries,
    );
    final ts = DateTime.now().millisecondsSinceEpoch;
    final savedPath = await _saveExportWithPicker(
      dialogTitle: 'Save Financial Report PDF',
      fileName: 'vaulta_report_$ts.pdf',
      bytes: bytes,
    );
    if (savedPath != null && mounted) {
      VaultaToast.success(context, 'PDF saved: ${p.basename(savedPath)}');
    }
  }

  Future<void> _handleSignOut(String uid) async {
    final syncService = ref.read(cloudSyncServiceProvider);
    syncService.setAutoSyncSuppressed(true);
    try {
      final online = await _hasNetwork();
      if (mounted && online != _isOnline) {
        setState(() => _isOnline = online);
      }

      if (!online) {
        final hasUnsynced = await syncService.hasUnsyncedLocalChanges();
        if (!mounted) return;
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('No Internet Connection'),
            content: Text(
              hasUnsynced
                  ? 'You are offline and have unsynced local entries that cannot be backed up right now. Signing out will permanently clear unsynced local data from this device.'
                  : 'You are currently offline. Signing out will clear cached local data from this device (your synced cloud data remains safe).',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Sign Out & Clear'),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) return;
      } else {
        var syncFailed = false;
        try {
          await syncService.syncAll(uid).timeout(const Duration(seconds: 15));
        } catch (_) {
          syncFailed = true;
        }

        final hasUnsynced = await syncService.hasUnsyncedLocalChanges();
        if (syncFailed || hasUnsynced) {
          if (!mounted) return;
          final proceed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Unsynced Local Changes'),
              content: const Text(
                'Some local entries could not be synced right now. Signing out will clear local data from this device. Continue?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Sign Out & Clear'),
                ),
              ],
            ),
          );
          if (proceed != true || !mounted) return;
        }
      }

      await ref.read(walletRepositoryProvider).deleteAllLocalData();
      await ref.read(onboardingCompletedProvider.notifier).reset();
      await syncService.clearLastSuccessfulSyncAt();
      await ref.read(cloudAuthServiceProvider).signOut();
      if (mounted) {
        VaultaToast.info(context, 'Signed out & local session cleared.');
        Navigator.of(context).pushAndRemoveUntil(
          FadePageRoute<void>(page: const OnboardingScreen()),
          (_) => false,
        );
      }
    } finally {
      syncService.setAutoSyncSuppressed(false);
    }
  }

  Future<void> _deleteAllData() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete All Local Data?'),
        content: const Text(
          'This permanently erases all wallets, transactions, budgets, and schedules from this device and signs you out. Cloud data remains safe.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Everything'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      if (!await _confirmSensitiveAction(
        'Authenticate to delete all local data',
      )) {
        return;
      }
      final syncService = ref.read(cloudSyncServiceProvider);
      syncService.setAutoSyncSuppressed(true);
      try {
        await ref.read(walletRepositoryProvider).deleteAllLocalData();
        await ref.read(onboardingCompletedProvider.notifier).reset();
        await syncService.clearLastSuccessfulSyncAt();
        if (ref.read(cloudAuthServiceProvider).currentUser != null) {
          await ref.read(cloudAuthServiceProvider).signOut();
        }
        if (mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            FadePageRoute<void>(page: const OnboardingScreen()),
            (_) => false,
          );
        }
      } finally {
        syncService.setAutoSyncSuppressed(false);
      }
    }
  }

  Future<void> _deleteCloudAccount(String uid) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Cloud Account Permanently?'),
        content: const Text(
          'This will permanently delete your Firebase account, all cloud backups, all receipt files, and all local data on this device. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Permanently'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    final pwdCtrl = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Password'),
        content: TextField(
          controller: pwdCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Account Password',
            hintText: 'Enter your password to confirm',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, pwdCtrl.text),
            child: const Text('Confirm & Delete'),
          ),
        ],
      ),
    );
    Future<void>.delayed(
      const Duration(milliseconds: 400),
      pwdCtrl.dispose,
    );
    if (password == null || password.isEmpty) return;

    final syncService = ref.read(cloudSyncServiceProvider);
    syncService.setAutoSyncSuppressed(true);
    try {
      final auth = ref.read(cloudAuthServiceProvider);
      await auth.reauthenticateWithPassword(password);
      await syncService.deleteCloudUserData(uid);
      await auth.deleteCurrentUser();
      await ref.read(walletRepositoryProvider).deleteAllLocalData();
      await ref.read(onboardingCompletedProvider.notifier).reset();
      if (mounted) {
        VaultaToast.success(
          context,
          'Cloud account and local data permanently deleted.',
        );
        Navigator.of(context).pushAndRemoveUntil(
          FadePageRoute<void>(page: const OnboardingScreen()),
          (_) => false,
        );
      }
    } catch (e) {
      if (mounted) {
        VaultaToast.error(context, 'Could not delete account: $e');
      }
    } finally {
      syncService.setAutoSyncSuppressed(false);
    }
  }
}

class _AppearanceSegmentedTrack extends StatelessWidget {
  const _AppearanceSegmentedTrack({
    required this.themeMode,
    required this.onChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final alignment = switch (themeMode) {
      ThemeMode.system => Alignment.centerLeft,
      ThemeMode.light => Alignment.center,
      ThemeMode.dark => Alignment.centerRight,
    };

    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(VaultaRadii.pill),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: alignment,
            child: FractionallySizedBox(
              widthFactor: 1 / 3,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              _SegmentOption(
                label: 'System',
                icon: Icons.brightness_auto_rounded,
                selected: themeMode == ThemeMode.system,
                onTap: () => onChanged(ThemeMode.system),
              ),
              _SegmentOption(
                label: 'Light',
                icon: Icons.light_mode_rounded,
                selected: themeMode == ThemeMode.light,
                onTap: () => onChanged(ThemeMode.light),
              ),
              _SegmentOption(
                label: 'Dark',
                icon: Icons.dark_mode_rounded,
                selected: themeMode == ThemeMode.dark,
                onTap: () => onChanged(ThemeMode.dark),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SegmentOption extends StatelessWidget {
  const _SegmentOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? colors.primaryAccent : colors.textSecondary,
              ),
              const SizedBox(width: 6),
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
      ),
    );
  }
}

class _SettingsMenuRow extends StatelessWidget {
  const _SettingsMenuRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          _IconBadge(icon: icon, color: iconColor),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          trailing ??
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colors.textSecondary.withValues(alpha: 0.7),
              ),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      child: content,
    );
  }
}

class _SettingsToggleRow extends StatelessWidget {
  const _SettingsToggleRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            _IconBadge(icon: icon, color: iconColor),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Switch.adaptive(
              value: value,
              activeTrackColor: const Color(0xFF2563EB),
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsRowDivider extends StatelessWidget {
  const _SettingsRowDivider({required this.colors});

  final VaultaColors colors;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.5,
      indent: 68,
      endIndent: 16,
      color: colors.glassBorder.withValues(alpha: 0.55),
    );
  }
}

class _MonochromeIcon extends StatelessWidget {
  const _MonochromeIcon({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.12)),
      ),
      child: Icon(icon, color: color.withValues(alpha: 0.85), size: 18),
    );
  }
}

class _TrailingValuePill extends StatelessWidget {
  const _TrailingValuePill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: colors.textSecondary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(VaultaRadii.pill),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Icon(
          Icons.chevron_right_rounded,
          color: colors.textSecondary,
          size: 20,
        ),
      ],
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Icon(icon, color: color, size: 19),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

class _SecurityPrivacyPage extends ConsumerStatefulWidget {
  const _SecurityPrivacyPage({
    required this.initialBiometric,
    required this.initialPin,
    required this.onToggleBiometric,
    required this.onTogglePin,
  });

  final bool initialBiometric;
  final bool initialPin;
  final Future<void> Function(bool) onToggleBiometric;
  final Future<void> Function(bool) onTogglePin;

  @override
  ConsumerState<_SecurityPrivacyPage> createState() =>
      _SecurityPrivacyPageState();
}

class _SecurityPrivacyPageState extends ConsumerState<_SecurityPrivacyPage> {
  late bool _bio = widget.initialBiometric;
  late bool _pin = widget.initialPin;

  Future<void> _refresh() async {
    final sec = ref.read(securityServiceProvider);
    final b = await sec.isBiometricLockEnabled();
    final p = await sec.isPinEnabled();
    if (mounted) setState(() { _bio = b; _pin = p; });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final hideBalances = ref.watch(privacyHideBalancesProvider);
    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Security & Privacy')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: _IconBadge(
                      icon: Icons.visibility_off_outlined,
                      color: colors.primaryAccent,
                    ),
                    title: const Text('Hide Balances'),
                    subtitle: const Text(
                      'Mask amounts across Dashboard & Wallets',
                    ),
                    value: hideBalances,
                    onChanged: (_) =>
                        ref.read(privacyHideBalancesProvider.notifier).toggle(),
                  ),
                  const Divider(height: 1, indent: 52),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: _IconBadge(
                      icon: Icons.fingerprint_rounded,
                      color: colors.primaryAccent,
                    ),
                    title: const Text('Biometric / Screen Lock'),
                    subtitle: const Text(
                      'Unlock with fingerprint, face, or phone PIN',
                    ),
                    value: _bio,
                    onChanged: (v) async {
                      await widget.onToggleBiometric(v);
                      await _refresh();
                    },
                  ),
                  const Divider(height: 1, indent: 52),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: _IconBadge(
                      icon: Icons.lock_outline_rounded,
                      color: colors.transfer,
                    ),
                    title: const Text('PIN App Lock'),
                    subtitle: const Text('Encrypted on-device storage'),
                    value: _pin,
                    onChanged: (v) async {
                      await widget.onTogglePin(v);
                      await _refresh();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationsSettingsPage extends ConsumerWidget {
  const _NotificationsSettingsPage({required this.onRequestPermission});

  final Future<void> Function() onRequestPermission;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.vaultaColors;
    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Notifications & Reminders')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: _IconBadge(
                      icon: Icons.payments_outlined,
                      color: colors.income,
                    ),
                    title: const Text('Salary Reminders'),
                    subtitle: const Text('Alert on expected salary dates'),
                    value: ref.watch(salaryAlertsProvider),
                    onChanged: (v) async {
                      if (v) await onRequestPermission();
                      ref.read(salaryAlertsProvider.notifier).set(v);
                    },
                  ),
                  const Divider(height: 1, indent: 52),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: _IconBadge(
                      icon: Icons.receipt_long_outlined,
                      color: colors.expense,
                    ),
                    title: const Text('Upcoming Bills & Subscriptions'),
                    subtitle: const Text('Remind before recurring due dates'),
                    value: ref.watch(billAlertsProvider),
                    onChanged: (v) async {
                      if (v) await onRequestPermission();
                      ref.read(billAlertsProvider.notifier).set(v);
                    },
                  ),
                  const Divider(height: 1, indent: 52),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: _IconBadge(
                      icon: Icons.pie_chart_outline_rounded,
                      color: colors.warning,
                    ),
                    title: const Text('Budget Threshold Alerts'),
                    subtitle: const Text('Warn at 50%, 75%, 90% and 100%'),
                    value: ref.watch(budgetAlertsProvider),
                    onChanged: (v) async {
                      if (v) await onRequestPermission();
                      ref.read(budgetAlertsProvider.notifier).set(v);
                    },
                  ),
                  const Divider(height: 1, indent: 52),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: _IconBadge(
                      icon: Icons.bedtime_outlined,
                      color: colors.transfer,
                    ),
                    title: const Text('Quiet Hours'),
                    subtitle: const Text('Pause reminders from 10 PM to 7 AM'),
                    value: ref.watch(quietHoursProvider),
                    onChanged: (v) =>
                        ref.read(quietHoursProvider.notifier).set(v),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BackupExportPage extends ConsumerStatefulWidget {
  const _BackupExportPage({
    required this.onExportJson,
    required this.onImportJson,
    required this.onCreateBackup,
    required this.onRestoreBackup,
    required this.onExportCsv,
    required this.onExportPdf,
  });

  final Future<void> Function() onExportJson;
  final Future<void> Function() onImportJson;
  final Future<void> Function() onCreateBackup;
  final Future<void> Function() onRestoreBackup;
  final Future<void> Function() onExportCsv;
  final Future<void> Function() onExportPdf;

  @override
  ConsumerState<_BackupExportPage> createState() => _BackupExportPageState();
}

class _BackupExportPageState extends ConsumerState<_BackupExportPage> {
  String? _activeActionId;

  Future<void> _run(String actionId, Future<void> Function() action) async {
    if (_activeActionId != null) return;
    setState(() => _activeActionId = actionId);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _activeActionId = null);
    }
  }

  Widget _actionButton({
    required String actionId,
    required String label,
    required Color color,
    required Future<void> Function() action,
  }) {
    final isLoading = _activeActionId == actionId;
    return FilledButton.tonal(
      style: FilledButton.styleFrom(
        backgroundColor: color.withValues(alpha: 0.14),
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        minimumSize: const Size(76, 36),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
        ),
      ),
      onPressed: () => _run(actionId, action),
      child: isLoading
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: color,
              ),
            )
          : Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final accountsCount =
        ref.watch(accountsStreamProvider).value?.length ?? 0;
    final txCount =
        ref.watch(transactionsStreamProvider).value?.where((t) => !t.isDeleted).length ??
            0;
    final budgetsCount = ref.watch(budgetsStreamProvider).value?.length ?? 0;
    final schedulesCount =
        (ref.watch(recurringRulesStreamProvider).value?.length ?? 0) +
            (ref.watch(salarySchedulesStreamProvider).value?.length ?? 0);

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Backup, Restore & Export')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
          children: [
            // Hero Vault Status Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    colors.heroGradientStart,
                    colors.heroGradientMid,
                    colors.heroGradientEnd,
                  ],
                ),
                borderRadius: BorderRadius.circular(VaultaRadii.card),
                boxShadow: [
                  BoxShadow(
                    color: colors.primaryAccent.withValues(alpha: 0.24),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.shield_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Vaulta Portability Hub',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                            Text(
                              'Offline-first • Encrypted & verifiable',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Colors.white.withValues(alpha: 0.82),
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _VaultStatPill(label: '$accountsCount Wallets'),
                      _VaultStatPill(label: '$txCount Transactions'),
                      _VaultStatPill(label: '$budgetsCount Budgets'),
                      _VaultStatPill(label: '$schedulesCount Schedules'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Bento Quick Actions for Full JSON Backup & Import
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'PORTABLE JSON BACKUP',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: colors.textSecondary,
                    ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _BentoBackupCard(
                    icon: Icons.data_object_rounded,
                    color: colors.primaryAccent,
                    title: 'Export JSON',
                    subtitle: 'All data & settings',
                    isLoading: _activeActionId == 'json_export',
                    onTap: () => _run('json_export', widget.onExportJson),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _BentoBackupCard(
                    icon: Icons.file_upload_outlined,
                    color: colors.transfer,
                    title: 'Import JSON',
                    subtitle: 'Merge or replace all',
                    isLoading: _activeActionId == 'json_import',
                    onTap: () => _run('json_import', widget.onImportJson),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Encrypted ZIP Archive & Restore
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'ENCRYPTED ARCHIVE (WITH RECEIPTS)',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: colors.textSecondary,
                    ),
              ),
            ),
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  ListTile(
                    leading: _IconBadge(
                      icon: Icons.backup_rounded,
                      color: colors.income,
                    ),
                    title: const Text('Create ZIP Backup'),
                    subtitle: const Text(
                      'SQLite, JSON & receipt attachments',
                    ),
                    trailing: _actionButton(
                      actionId: 'zip_create',
                      label: 'Create',
                      color: colors.income,
                      action: widget.onCreateBackup,
                    ),
                    onTap: () => _run('zip_create', widget.onCreateBackup),
                  ),
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: _IconBadge(
                      icon: Icons.restore_rounded,
                      color: colors.primaryAccent,
                    ),
                    title: const Text('Restore ZIP Backup'),
                    subtitle: const Text('Verifies SHA-256 checksums'),
                    trailing: _actionButton(
                      actionId: 'zip_restore',
                      label: 'Restore',
                      color: colors.primaryAccent,
                      action: widget.onRestoreBackup,
                    ),
                    onTap: () => _run('zip_restore', widget.onRestoreBackup),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Reports & Spreadsheets
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'REPORTS & SPREADSHEETS',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: colors.textSecondary,
                    ),
              ),
            ),
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  ListTile(
                    leading: _IconBadge(
                      icon: Icons.picture_as_pdf_outlined,
                      color: colors.expense,
                    ),
                    title: const Text('Financial Report (PDF)'),
                    subtitle: const Text(
                      'KPIs, wallets, budgets, schedules & ledger',
                    ),
                    trailing: _actionButton(
                      actionId: 'pdf_export',
                      label: 'Export',
                      color: colors.expense,
                      action: widget.onExportPdf,
                    ),
                    onTap: () => _run('pdf_export', widget.onExportPdf),
                  ),
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: _IconBadge(
                      icon: Icons.table_chart_outlined,
                      color: colors.warning,
                    ),
                    title: const Text('Transactions (CSV)'),
                    subtitle: const Text('Excel-compatible spreadsheet export'),
                    trailing: _actionButton(
                      actionId: 'csv_export',
                      label: 'Export',
                      color: colors.warning,
                      action: widget.onExportCsv,
                    ),
                    onTap: () => _run('csv_export', widget.onExportCsv),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VaultStatPill extends StatelessWidget {
  const _VaultStatPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(VaultaRadii.pill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _BentoBackupCard extends StatelessWidget {
  const _BentoBackupCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.isLoading,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool isLoading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return GlassCard(
      level: GlassSurfaceLevel.standard,
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(VaultaRadii.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: isLoading
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: color,
                            ),
                          )
                        : Icon(icon, color: color, size: 20),
                  ),
                  Icon(
                    Icons.arrow_outward_rounded,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrivacyPolicyPage extends StatelessWidget {
  const _PrivacyPolicyPage();

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    const sections = [
      (
        icon: Icons.smartphone_rounded,
        title: '1. Offline-First Local Storage',
        body:
            'Vaulta stores your wallets, transactions, budgets, recurring schedules, categories, and receipt attachments locally on your device inside an SQLite database. The app works 100% offline without requiring an account.',
      ),
      (
        icon: Icons.cloud_done_outlined,
        title: '2. Optional Cloud Sync',
        body:
            'If you choose to sign in for Cloud Sync, your financial records are encrypted in transit (TLS) and stored under your private authenticated user scope in Firebase Firestore. We never sell, rent, or share your financial data with advertisers or third-party data brokers.',
      ),
      (
        icon: Icons.fingerprint_rounded,
        title: '3. Biometrics & App Lock',
        body:
            'App Lock and sensitive-action verification use your device\'s native biometric hardware and OS Keystore. Biometric templates never leave your device and are never readable by Vaulta.',
      ),
      (
        icon: Icons.location_on_outlined,
        title: '4. Location & Notifications',
        body:
            'Saved locations and reminder schedules are used strictly to help you tag transactions and receive local bill/salary alerts. Notifications are scheduled locally on your device.',
      ),
      (
        icon: Icons.download_done_rounded,
        title: '5. Your Data Rights & Portability',
        body:
            'You retain full ownership of your data. At any time, you can export all records as a portable JSON backup, encrypted ZIP archive, Excel-compatible CSV, or formatted PDF report, or permanently erase all local data from Settings.',
      ),
      (
        icon: Icons.gavel_rounded,
        title: '6. Terms of Use',
        body:
            'Vaulta is a personal finance tracking tool provided as-is for informational and budgeting purposes. Always verify critical tax, banking, and accounting figures independently.',
      ),
    ];

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Privacy Policy & Terms')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            GlassCard(
              level: GlassSurfaceLevel.glass,
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const VaultaLogo(size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Vaulta Privacy Commitment',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                        Text(
                          'Last updated: December 2026',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colors.textSecondary,
                                  ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            for (final s in sections) ...[
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(s.icon, size: 18, color: colors.primaryAccent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.title,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      s.body,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                            height: 1.45,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

class _AboutDeveloperPage extends StatelessWidget {
  const _AboutDeveloperPage();

  Future<void> _openLink(
    BuildContext context,
    String label,
    String url,
  ) async {
    final uri = Uri.parse(url);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (launched) return;
      final fallback = await launchUrl(uri, mode: LaunchMode.platformDefault);
      if (fallback) return;
    } catch (_) {
      // Handled by error toast below.
    }
    if (context.mounted) {
      VaultaToast.error(context, 'Could not open $label webpage.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('About & Developer')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            // Developer Showcase Card with Large Photo
            GlassCard(
              level: GlassSurfaceLevel.glass,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Column(
                children: [
                  Container(
                    width: 118,
                    height: 118,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          colors.primaryAccent,
                          colors.transfer,
                          colors.income,
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: colors.primaryAccent.withValues(alpha: 0.28),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: Image.asset(
                        'assets/images/zaheer.jpg',
                        width: 112,
                        height: 112,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => CircleAvatar(
                          radius: 56,
                          backgroundColor:
                              colors.primaryAccent.withValues(alpha: 0.14),
                          child: Text(
                            'MZ',
                            style: Theme.of(context)
                                .textTheme
                                .headlineMedium
                                ?.copyWith(
                                  color: colors.primaryAccent,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Muhammed Zaheer R',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                    child: Text(
                      'Creator & Lead Developer',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colors.primaryAccent,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Developer Links
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'CONNECT & LINKS',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: colors.textSecondary,
                    ),
              ),
            ),
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  ListTile(
                    leading: const _BrandSocialBadge.github(),
                    title: const Text('GitHub • zaheer-io'),
                    subtitle: const Text('https://github.com/zaheer-io'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => _openLink(
                      context,
                      'GitHub',
                      'https://github.com/zaheer-io',
                    ),
                  ),
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: const _BrandSocialBadge.linkedin(),
                    title: const Text('LinkedIn'),
                    subtitle: const Text(
                      'https://www.linkedin.com/in/muhammed-zaheer-r/',
                    ),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => _openLink(
                      context,
                      'LinkedIn',
                      'https://www.linkedin.com/in/muhammed-zaheer-r/',
                    ),
                  ),
                  const Divider(height: 1, indent: 68),
                  ListTile(
                    leading: _BrandSocialBadge.portfolio(colors.income),
                    title: const Text('Portfolio'),
                    subtitle: const Text('https://zaheerprofile.netlify.app/'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => _openLink(
                      context,
                      'Portfolio',
                      'https://zaheerprofile.netlify.app/',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // App Version Footer Card
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const VaultaLogo(size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Vaulta • v1.0.8',
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                        Text(
                          'Offline-First Personal Finance & Smart Ledger',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colors.textSecondary,
                                  ),
                        ),
                      ],
                    ),
                  ),
                  Consumer(
                    builder: (c, r, _) => TextButton(
                      onPressed: () async {
                        final info = await r
                            .read(appVersionServiceProvider)
                            .checkForUpdate();
                        if (!c.mounted) return;
                        if (info != null) {
                          await showAppUpdateDialog(c, info);
                        } else {
                          VaultaToast.info(
                            c,
                            'You are on the latest version (${r.read(appVersionServiceProvider).currentVersionLabel})',
                          );
                        }
                      },
                      child: const Text('Check'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _SocialBrand { github, linkedin, portfolio }

class _BrandSocialBadge extends StatelessWidget {
  const _BrandSocialBadge.github()
      : brand = _SocialBrand.github,
        accentColor = const Color(0xFF1F2937);

  const _BrandSocialBadge.linkedin()
      : brand = _SocialBrand.linkedin,
        accentColor = const Color(0xFF0A66C2);

  const _BrandSocialBadge.portfolio(this.accentColor)
      : brand = _SocialBrand.portfolio;

  final _SocialBrand brand;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: brand == _SocialBrand.portfolio
            ? accentColor.withValues(alpha: 0.14)
            : accentColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: switch (brand) {
          _SocialBrand.github => CustomPaint(
              size: const Size(22, 22),
              painter: _GitHubMarkPainter(),
            ),
          _SocialBrand.linkedin => const Text(
              'in',
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.6,
                height: 1,
              ),
            ),
          _SocialBrand.portfolio => Icon(
              Icons.public_rounded,
              size: 22,
              color: accentColor,
            ),
        },
      ),
    );
  }
}

class _GitHubMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final w = size.width;
    final h = size.height;
    final path = Path()
      // Head + ears silhouette
      ..moveTo(w * 0.50, h * 0.08)
      ..cubicTo(w * 0.25, h * 0.08, w * 0.08, h * 0.26, w * 0.08, h * 0.51)
      ..cubicTo(w * 0.08, h * 0.71, w * 0.21, h * 0.87, w * 0.38, h * 0.92)
      ..lineTo(w * 0.38, h * 0.79)
      ..cubicTo(w * 0.29, h * 0.81, w * 0.26, h * 0.75, w * 0.25, h * 0.72)
      ..cubicTo(w * 0.24, h * 0.69, w * 0.20, h * 0.66, w * 0.19, h * 0.65)
      ..cubicTo(w * 0.17, h * 0.64, w * 0.20, h * 0.63, w * 0.23, h * 0.64)
      ..cubicTo(w * 0.27, h * 0.65, w * 0.29, h * 0.70, w * 0.30, h * 0.72)
      ..cubicTo(w * 0.33, h * 0.77, w * 0.37, h * 0.76, w * 0.39, h * 0.75)
      ..cubicTo(w * 0.39, h * 0.71, w * 0.41, h * 0.68, w * 0.43, h * 0.67)
      ..cubicTo(w * 0.31, h * 0.65, w * 0.22, h * 0.60, w * 0.22, h * 0.44)
      ..cubicTo(w * 0.22, h * 0.38, w * 0.24, h * 0.34, w * 0.27, h * 0.30)
      ..cubicTo(w * 0.26, h * 0.28, w * 0.25, h * 0.22, w * 0.28, h * 0.15)
      ..cubicTo(w * 0.31, h * 0.14, w * 0.36, h * 0.18, w * 0.38, h * 0.19)
      ..cubicTo(w * 0.42, h * 0.18, w * 0.46, h * 0.17, w * 0.50, h * 0.17)
      ..cubicTo(w * 0.54, h * 0.17, w * 0.58, h * 0.18, w * 0.62, h * 0.19)
      ..cubicTo(w * 0.64, h * 0.18, w * 0.69, h * 0.14, w * 0.72, h * 0.15)
      ..cubicTo(w * 0.75, h * 0.22, w * 0.74, h * 0.28, w * 0.73, h * 0.30)
      ..cubicTo(w * 0.76, h * 0.34, w * 0.78, h * 0.38, w * 0.78, h * 0.44)
      ..cubicTo(w * 0.78, h * 0.60, w * 0.69, h * 0.65, w * 0.57, h * 0.67)
      ..cubicTo(w * 0.59, h * 0.69, w * 0.62, h * 0.73, w * 0.62, h * 0.79)
      ..lineTo(w * 0.62, h * 0.92)
      ..cubicTo(w * 0.79, h * 0.87, w * 0.92, h * 0.71, w * 0.92, h * 0.51)
      ..cubicTo(w * 0.92, h * 0.26, w * 0.75, h * 0.08, w * 0.50, h * 0.08)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AccountDataPage extends ConsumerStatefulWidget {
  const _AccountDataPage({
    required this.onSignOut,
    required this.onEraseLocal,
    required this.onDeleteCloud,
  });

  final Future<void> Function(String uid) onSignOut;
  final Future<void> Function() onEraseLocal;
  final Future<void> Function(String uid) onDeleteCloud;

  @override
  ConsumerState<_AccountDataPage> createState() => _AccountDataPageState();
}

class _AccountDataPageState extends ConsumerState<_AccountDataPage> {
  bool _signingOut = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cloudUser = ref.watch(cloudUserStreamProvider).value;
    final roseBg = isDark ? const Color(0xFF2B1218) : const Color(0xFFFFF1F2);
    final roseBorder = colors.danger.withValues(alpha: isDark ? 0.40 : 0.28);

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Account & Data')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            if (cloudUser != null) ...[
              _SectionLabel('Cloud Session'),
              const SizedBox(height: 8),
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _MonochromeIcon(
                          icon: Icons.cloud_done_outlined,
                          color: colors.textPrimary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Signed In',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                cloudUser.email ?? 'Active Cloud Account',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _signingOut
                            ? null
                            : () async {
                                setState(() => _signingOut = true);
                                try {
                                  await widget.onSignOut(cloudUser.uid);
                                } finally {
                                  if (mounted) {
                                    setState(() => _signingOut = false);
                                  }
                                }
                              },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.textPrimary,
                          side: BorderSide(
                            color: colors.glassBorder.withValues(alpha: 0.6),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(VaultaRadii.pill),
                          ),
                        ),
                        icon: _signingOut
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.textPrimary,
                                ),
                              )
                            : const Icon(Icons.logout_rounded, size: 18),
                        label: Text(
                          _signingOut ? 'Signing out...' : 'Sign Out',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              decoration: BoxDecoration(
                color: roseBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: roseBorder, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DANGER ZONE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                      color: colors.danger,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _IconBadge(
                      icon: Icons.delete_forever_rounded,
                      color: colors.danger,
                    ),
                    title: Text(
                      'Erase All Local Data',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: colors.danger,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    subtitle: const Text(
                      'Wipe this device & sign out',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: TextButton(
                      style:
                          TextButton.styleFrom(foregroundColor: colors.danger),
                      onPressed: widget.onEraseLocal,
                      child: const Text(
                        'Erase',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  if (cloudUser != null) ...[
                    Divider(
                      height: 1,
                      thickness: 0.5,
                      indent: 52,
                      color: roseBorder,
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: _IconBadge(
                        icon: Icons.no_accounts_rounded,
                        color: colors.danger,
                      ),
                      title: Text(
                        'Delete Cloud Account',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: colors.danger,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      subtitle: const Text(
                        'Permanently delete cloud backup & login',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: colors.danger,
                        ),
                        onPressed: () => widget.onDeleteCloud(cloudUser.uid),
                        child: const Text(
                          'Delete',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
