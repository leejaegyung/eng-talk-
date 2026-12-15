/// Time of day for the daily study reminder (settings `reminder.time`).
final class ReminderTime {
  const ReminderTime(this.hour, this.minute);

  static const fallback = ReminderTime(20, 0);

  final int hour;
  final int minute;

  /// "20:00"; [fallback] for anything else.
  static ReminderTime parse(String? text) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text?.trim() ?? '');
    if (m == null) return fallback;
    final h = int.parse(m[1]!);
    final min = int.parse(m[2]!);
    return h < 24 && min < 60 ? ReminderTime(h, min) : fallback;
  }

  @override
  String toString() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is ReminderTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

/// The next [days] reminders at [at], local time. Today is skipped once its
/// time has passed or the learner already practised (no nagging). Laid out
/// one by one, rescheduled whenever the app opens or a session ends, so a
/// day with practice gets no reminder.
List<DateTime> upcomingReminders({
  required DateTime now,
  required ReminderTime at,
  required bool practicedToday,
  int days = 7,
}) {
  final first = DateTime(now.year, now.month, now.day, at.hour, at.minute);
  final skipToday = practicedToday || !first.isAfter(now);
  return [
    for (var d = skipToday ? 1 : 0; d < days + (skipToday ? 1 : 0); d++)
      DateTime(now.year, now.month, now.day + d, at.hour, at.minute),
  ];
}

/// Local notifications on this device.
abstract interface class ReminderScheduler {
  /// False where reminders can't be scheduled (the web app).
  bool get supported;

  /// Asks the OS (Android 13+, Apple); false when refused.
  Future<bool> requestPermission();

  /// Replaces every scheduled reminder with these.
  Future<void> scheduleAll(
    List<DateTime> times, {
    required String title,
    required String body,
  });

  Future<void> cancelAll();
}
