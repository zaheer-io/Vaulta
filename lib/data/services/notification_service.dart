import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Offline local device notification scheduler & instant alert dispatcher
/// for salary, bills, and budget threshold alerts.
class NotificationService {
  NotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    tz_data.initializeTimeZones();
    _configureLocalTimeZone();
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _plugin.initialize(settings: initSettings);
    _initialized = true;
  }

  void _configureLocalTimeZone() {
    try {
      final offsetMs = DateTime.now().timeZoneOffset.inMilliseconds;
      for (final entry in tz.timeZoneDatabase.locations.entries) {
        if (entry.value.currentTimeZone.offset.inMilliseconds == offsetMs) {
          tz.setLocalLocation(entry.value);
          return;
        }
      }
    } catch (_) {
      // Fallback to UTC if timezone lookup fails.
    }
  }

  Future<bool> hasPermission() async {
    try {
      return await Permission.notification.isGranted;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    try {
      await initialize();
      final status = await Permission.notification.status;
      if (status.isGranted) return true;
      final res = await Permission.notification.request();
      if (res.isGranted) return true;
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await androidPlugin?.requestNotificationsPermission();
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Displays an immediate local notification (e.g., budget threshold alert).
  Future<void> showInstantAlert({
    required int id,
    required String title,
    required String body,
    String channelId = 'vaulta_budget_alerts',
    String channelName = 'Budget Alerts',
    bool respectQuietHours = true,
  }) async {
    try {
      final now = DateTime.now();
      if (respectQuietHours && (now.hour >= 22 || now.hour < 7)) return;
      if (!await hasPermission()) return;
      await initialize();
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    } catch (_) {
      // Ignore in test/unsupported environments.
    }
  }

  /// Schedules a local reminder if [scheduledAt] is in the future and outside
  /// optional quiet hours (22:00–07:00 by default).
  Future<void> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    String channelId = 'vaulta_reminders',
    String channelName = 'Vaulta Reminders',
    bool respectQuietHours = true,
  }) async {
    try {
      await initialize();
      var target = scheduledAt;
      if (respectQuietHours && (target.hour >= 22 || target.hour < 7)) {
        target = DateTime(target.year, target.month, target.day, 9, 0);
        if (target.isBefore(scheduledAt)) {
          target = target.add(const Duration(days: 1));
        }
      }
      if (target.isBefore(DateTime.now())) return;

      final tzTarget = tz.TZDateTime.from(target, tz.local);
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tzTarget,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (_) {
      // Ignore in test/unsupported environments.
    }
  }

  Future<void> cancelReminder(int id) async {
    try {
      await initialize();
      await _plugin.cancel(id: id);
    } catch (_) {
      // Ignore in test/unsupported environments.
    }
  }
}
