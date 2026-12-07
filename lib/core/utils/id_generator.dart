import 'dart:math';

/// Generates collision-resistant local identifiers without platform dependencies.
abstract final class IdGenerator {
  static final Random _random = Random();
  static int _sequence = 0;

  static String nextId([String prefix = 'tm']) {
    _sequence = (_sequence + 1) % 100000;
    final micros = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final seq = _sequence.toRadixString(36).padLeft(3, '0');
    final rand = _random.nextInt(36 * 36 * 36).toRadixString(36).padLeft(3, '0');
    return '${prefix}_$micros$seq$rand';
  }
}
