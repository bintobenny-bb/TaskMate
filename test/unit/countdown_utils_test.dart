import 'package:flutter_test/flutter_test.dart';

import 'package:taskmate/core/utils/countdown_utils.dart';

void main() {
  group('CountdownUtils.compute', () {
    final baseNow = DateTime(2026, 12, 3, 12, 0, 0);

    test('formats days, hours, and minutes when more than 24h remain', () {
      final due = baseNow.add(const Duration(days: 1, hours: 5, minutes: 32));
      final info = CountdownUtils.compute(dueDateTime: due, now: baseNow);

      expect(info.isOverdue, isFalse);
      expect(info.urgency, CountdownUrgency.normal);
      expect(info.formattedText, '1 Day 5 Hours 32 Minutes Remaining');
      expect(info.compactText, '1d 5h 32m');
    });

    test('marks approaching urgency within 24 hours', () {
      final due = baseNow.add(const Duration(hours: 10, minutes: 15, seconds: 8));
      final info = CountdownUtils.compute(dueDateTime: due, now: baseNow);

      expect(info.urgency, CountdownUrgency.approaching);
      expect(info.formattedText, '10 Hours 15 Minutes 8 Seconds Remaining');
    });

    test('marks critical urgency within 2 hours', () {
      final due = baseNow.add(const Duration(minutes: 45, seconds: 20));
      final info = CountdownUtils.compute(dueDateTime: due, now: baseNow);

      expect(info.urgency, CountdownUrgency.critical);
      expect(info.formattedText, '45 Minutes 20 Seconds Remaining');
    });

    test('marks overdue when deadline has passed', () {
      final due = baseNow.subtract(const Duration(hours: 3, minutes: 12));
      final info = CountdownUtils.compute(dueDateTime: due, now: baseNow);

      expect(info.isOverdue, isTrue);
      expect(info.urgency, CountdownUrgency.overdue);
      expect(info.formattedText, 'Overdue by 3 Hours 12 Minutes 0 Seconds');
    });

    test('returns completed state when task is completed even if past due', () {
      final due = baseNow.subtract(const Duration(days: 2));
      final info = CountdownUtils.compute(
        dueDateTime: due,
        now: baseNow,
        isCompleted: true,
      );

      expect(info.isOverdue, isFalse);
      expect(info.urgency, CountdownUrgency.completed);
      expect(info.formattedText, 'Completed');
    });
  });
}
