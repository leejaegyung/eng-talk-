import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/logging/app_logger.dart';
import '../../core/platform/platform_info.dart';
import '../../domain/reminders/daily_reminder.dart';

/// [ReminderScheduler] through the OS notification center (Android, Apple,
/// Windows). Inexact on Android, so no exact-alarm permission is needed.
class LocalReminderScheduler implements ReminderScheduler {
  static const _log = AppLogger('reminders');
  static const _firstId = 100;

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  @override
  bool get supported => !PlatformInfo.isWeb;

  Future<void> _init() => _ready ??= () async {
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } on Object catch (e) {
      // UTC would shift the time; keep going with the offset we know.
      _log.warning('time zone unknown: ${e.runtimeType}');
    }
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: darwin,
        macOS: darwin,
        windows: WindowsInitializationSettings(
          appName: 'Speaking Coach',
          appUserModelId: 'dev.leejk.SpeakingCoach',
          guid: '6f1c2b8e-5a3d-4c7e-9b21-8d4e0f3a7c55',
        ),
      ),
    );
  }();

  @override
  Future<bool> requestPermission() async {
    await _init();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(alert: true, sound: true) ?? false;
    }
    final mac = _plugin
        .resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin
        >();
    if (mac != null) {
      return await mac.requestPermissions(alert: true, sound: true) ?? false;
    }
    return true;
  }

  @override
  Future<void> scheduleAll(
    List<DateTime> times, {
    required String title,
    required String body,
  }) async {
    await _init();
    await _plugin.cancelAll();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'daily_practice',
        'Daily practice',
        importance: Importance.defaultImportance,
      ),
      iOS: DarwinNotificationDetails(),
      macOS: DarwinNotificationDetails(),
      windows: WindowsNotificationDetails(),
    );
    for (final (i, t) in times.indexed) {
      await _plugin.zonedSchedule(
        id: _firstId + i,
        scheduledDate: tz.TZDateTime.from(t, tz.local),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: title,
        body: body,
      );
    }
  }

  @override
  Future<void> cancelAll() async {
    await _init();
    await _plugin.cancelAll();
  }
}

/// The web app: browsers can't wake a closed page at a set time.
class UnsupportedReminderScheduler implements ReminderScheduler {
  @override
  bool get supported => false;

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> scheduleAll(
    List<DateTime> times, {
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> cancelAll() async {}
}
