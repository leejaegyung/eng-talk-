import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/logging/app_logger.dart';
import '../../domain/reminders/daily_reminder.dart';
import '../../domain/sessions/progress_stats.dart';
import '../../domain/settings/settings_store.dart';

final class ReminderState {
  const ReminderState({
    this.supported = true,
    this.on = false,
    this.time = ReminderTime.fallback,
    this.denied = false,
  });

  final bool supported;
  final bool on;
  final ReminderTime time;

  /// The OS refused notifications when turning them on.
  final bool denied;

  ReminderState copyWith({bool? on, ReminderTime? time, bool? denied}) =>
      ReminderState(
        supported: supported,
        on: on ?? this.on,
        time: time ?? this.time,
        denied: denied ?? this.denied,
      );
}

/// Daily study reminder (user request 2026-12-15): on/off and time in
/// settings; the coming week is rescheduled whenever the app shows home or
/// a setting changes, skipping today once the learner has practised.
final reminderProvider = NotifierProvider<ReminderController, ReminderState>(
  ReminderController.new,
);

class ReminderController extends Notifier<ReminderState> {
  static const _log = AppLogger('reminders');

  @override
  ReminderState build() {
    final scheduler = ref.watch(reminderSchedulerProvider);
    if (!scheduler.supported) return const ReminderState(supported: false);
    unawaited(_load());
    return const ReminderState();
  }

  Future<void> _load() async {
    final store = ref.read(settingsStoreProvider);
    final on = await store.read(SettingKeys.reminderOn) == 'true';
    final time = ReminderTime.parse(await store.read(SettingKeys.reminderTime));
    if (ref.mounted) state = state.copyWith(on: on, time: time);
  }

  /// [title]/[body]: the notification text in the app's language.
  Future<void> setOn(
    bool on, {
    required String title,
    required String body,
  }) async {
    if (!state.supported) return;
    if (on && !await ref.read(reminderSchedulerProvider).requestPermission()) {
      if (ref.mounted) state = state.copyWith(on: false, denied: true);
      return;
    }
    if (!ref.mounted) return;
    state = state.copyWith(on: on, denied: false);
    await ref.read(settingsStoreProvider).write(SettingKeys.reminderOn, '$on');
    await sync(title: title, body: body);
  }

  Future<void> setTime(
    ReminderTime time, {
    required String title,
    required String body,
  }) async {
    state = state.copyWith(time: time);
    await ref
        .read(settingsStoreProvider)
        .write(SettingKeys.reminderTime, '$time');
    await sync(title: title, body: body);
  }

  /// Lays out the coming reminders again (or clears them when off).
  Future<void> sync({required String title, required String body}) async {
    if (!state.supported) return;
    final scheduler = ref.read(reminderSchedulerProvider);
    try {
      final store = ref.read(settingsStoreProvider);
      if (await store.read(SettingKeys.reminderOn) != 'true') {
        await scheduler.cancelAll();
        return;
      }
      final time = ReminderTime.parse(
        await store.read(SettingKeys.reminderTime),
      );
      final now = ref.read(clockProvider)();
      final sessions = await ref.read(sessionRepositoryProvider).list();
      final today = ProgressStats.from(sessions, now: now, reviewsDue: 0);
      await scheduler.scheduleAll(
        upcomingReminders(
          now: now,
          at: time,
          practicedToday: today.todayPractice > Duration.zero,
        ),
        title: title,
        body: body,
      );
    } on Object catch (e) {
      _log.warning('reminders not scheduled: ${e.runtimeType}');
    }
  }
}
