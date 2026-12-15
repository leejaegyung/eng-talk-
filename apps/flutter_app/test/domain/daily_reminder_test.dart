import 'package:flutter_test/flutter_test.dart';
import 'package:speaking_coach/domain/reminders/daily_reminder.dart';

void main() {
  const at = ReminderTime(20, 0);

  test('a week ahead, starting today while the time is still ahead', () {
    final r = upcomingReminders(
      now: DateTime(2026, 12, 15, 9),
      at: at,
      practicedToday: false,
    );
    expect(r, hasLength(7));
    expect(r.first, DateTime(2026, 12, 15, 20));
    expect(r.last, DateTime(2026, 12, 21, 20));
  });

  test('no reminder today once practised or past the time', () {
    for (final (now, practiced) in [
      (DateTime(2026, 12, 15, 9), true),
      (DateTime(2026, 12, 15, 21), false),
    ]) {
      final r = upcomingReminders(now: now, at: at, practicedToday: practiced);
      expect(r, hasLength(7));
      expect(r.first, DateTime(2026, 12, 16, 20));
    }
  });

  test('month and year ends roll over', () {
    final r = upcomingReminders(
      now: DateTime(2026, 12, 31, 22),
      at: at,
      practicedToday: false,
    );
    expect(r.first, DateTime(2027, 1, 1, 20));
  });

  test('time setting parses, with a fallback', () {
    expect(ReminderTime.parse('07:30'), const ReminderTime(7, 30));
    expect(ReminderTime.parse('7:05').toString(), '07:05');
    expect(ReminderTime.parse('25:00'), ReminderTime.fallback);
    expect(ReminderTime.parse(null), ReminderTime.fallback);
  });
}
