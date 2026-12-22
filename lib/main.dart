import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/providers/app_providers.dart';
import 'core/theme/vaulta_theme.dart';
import 'core/utils/money.dart';
import 'data/services/cloud_sync_service.dart';
import 'data/services/currency_service.dart';
import 'presentation/settings/app_lock_screen.dart';
import 'presentation/splash/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Allow offline/test environments without Firebase platform initialization.
  }
  runApp(const ProviderScope(child: VaultaApp()));
}

class VaultaApp extends ConsumerStatefulWidget {
  const VaultaApp({super.key});

  @override
  ConsumerState<VaultaApp> createState() => _VaultaAppState();
}

class _VaultaAppState extends ConsumerState<VaultaApp>
    with WidgetsBindingObserver {
  bool? _locked;
  bool _biometricEnabled = false;
  bool _pinEnabled = false;
  DateTime? _pausedAt;
  CloudSyncService? _cloudSync;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cloudSync = ref.read(cloudSyncServiceProvider);
    Future.microtask(() {
      if (!mounted) return;
      _cloudSync?.startAutoSync(
        ref.read(cloudAuthServiceProvider),
        onSynced: (ts) {
          if (mounted) {
            ref.read(lastCloudSyncProvider.notifier).set(ts);
          }
        },
      );
      _syncIfSignedIn();
      _rescheduleBackgroundReminders();
    });
  }

  Future<void> _rescheduleBackgroundReminders() async {
    try {
      final notif = ref.read(notificationServiceProvider);
      await notif.initialize();
      final recurringRepo = ref.read(recurringRepositoryProvider);
      final rules = await recurringRepo.getRules();
      for (final r in rules) {
        if (r.status.name != 'active') continue;
        final due = DateTime(
          r.nextDueDate.year,
          r.nextDueDate.month,
          r.nextDueDate.day,
          9,
          0,
        );
        await notif.scheduleReminder(
          id: r.id.hashCode & 0x7fffffff,
          title: r.type.name == 'expectedIncome'
              ? 'Expected Income: ${r.name}'
              : 'Upcoming Bill: ${r.name}',
          body: 'Due today — tap to review & mark paid',
          scheduledAt: due,
        );
      }
      final salaries = await recurringRepo.getSalarySchedules();
      for (final s in salaries) {
        if (s.status.name != 'active') continue;
        final due = DateTime(
          s.nextDueDate.year,
          s.nextDueDate.month,
          s.nextDueDate.day,
          9,
          0,
        );
        await notif.scheduleReminder(
          id: s.id.hashCode & 0x7fffffff,
          title: 'Salary Expected: ${s.name}',
          body: 'Expected today — tap to confirm receipt',
          scheduledAt: due,
        );
      }
    } catch (_) {
      // Ignore in test/unsupported environments.
    }
  }

  Future<void> _syncIfSignedIn() async {
    try {
      final user = ref.read(cloudAuthServiceProvider).currentUser;
      if (user != null) {
        final syncService = ref.read(cloudSyncServiceProvider);
        final pendingUid = await syncService.takePendingCloudOverwriteUid();
        if (pendingUid != null && pendingUid == user.uid) {
          await syncService.bumpAllUpdatedAt();
        }
        final res = await syncService.syncAll(user.uid);
        if (mounted) {
          ref.read(lastCloudSyncProvider.notifier).set(res.syncedAt);
          await ref.read(userProfileProvider.notifier).reload();
        }
      }
    } catch (_) {
      // Offline or unconfigured Firestore: keep working seamlessly offline.
    }
  }

  @override
  void dispose() {
    _cloudSync?.stopAutoSync();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final sec = ref.read(securityServiceProvider);
    if (state == AppLifecycleState.paused) {
      if (!sec.isAuthenticating) {
        _pausedAt = DateTime.now();
      }
    } else if (state == AppLifecycleState.resumed) {
      _syncIfSignedIn();
      final pausedAt = _pausedAt;
      _pausedAt = null;
      if (!sec.isAuthenticating &&
          pausedAt != null &&
          DateTime.now().difference(pausedAt) >= const Duration(minutes: 2)) {
        _checkLock();
      }
    }
  }

  Future<void> _checkLock() async {
    try {
      final sec = ref.read(securityServiceProvider);
      final bio = await sec.isBiometricLockEnabled();
      final pin = await sec.isPinEnabled();
      if (mounted) {
        setState(() {
          _biometricEnabled = bio;
          _pinEnabled = pin;
          _locked = bio || pin;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _biometricEnabled = false;
          _pinEnabled = false;
          _locked = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final curCode = ref.watch(defaultCurrencyProvider);
    final fx = ref.watch(fxRatesProvider);
    final curInfo = CurrencyService.infoFor(curCode);
    Money.configureDisplay(
      currencyCode: curInfo.code,
      symbol: curInfo.symbol,
      decimalDigits: curInfo.decimalDigits,
      inrToDisplayRate: CurrencyService.rateBetween(
        'INR',
        curInfo.code,
        fx.ratesFromInr,
      ),
    );

    return MaterialApp(
      title: 'Vaulta',
      debugShowCheckedModeBanner: false,
      theme: VaultaTheme.light(),
      darkTheme: VaultaTheme.dark(),
      themeMode: themeMode,
      home: const SplashScreen(),
      builder: (context, child) {
        if (_locked == true) {
          return AppLockScreen(
            biometricEnabled: _biometricEnabled,
            pinEnabled: _pinEnabled,
            onUnlocked: () => setState(() => _locked = false),
          );
        }
        return child ?? const SizedBox.shrink();
      },
    );
  }
}
