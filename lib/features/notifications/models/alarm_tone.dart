/// Selectable alarm tones.
///
/// The [key] matches the `res/raw` file name consumed by the native
/// `AlarmForegroundService`, so changing the selection here changes which sound
/// the looping alarm plays. [label] is what the user sees in Settings.
enum AlarmTone {
  pulseChime('pulse_chime', 'Pulse Chime (Default)'),
  crystalBell('crystal_bell', 'Crystal Bell'),
  urgentBeacon('urgent_beacon', 'Urgent Beacon'),
  softHorizon('soft_horizon', 'Soft Horizon');

  const AlarmTone(this.key, this.label);

  /// Native `res/raw` resource name.
  final String key;

  /// Human readable name shown in the settings UI.
  final String label;

  static AlarmTone fromKey(String? key) => AlarmTone.values.firstWhere(
    (tone) => tone.key == key,
    orElse: () => AlarmTone.pulseChime,
  );

  static AlarmTone fromLabel(String? label) => AlarmTone.values.firstWhere(
    (tone) => tone.label == label,
    orElse: () => AlarmTone.pulseChime,
  );
}

/// How an alarm should present itself when it fires.
class AlarmBehavior {
  const AlarmBehavior({
    this.playSound = true,
    this.vibrate = true,
    this.useFullScreen = true,
    this.maxDurationMinutes = 5,
  });

  final bool playSound;
  final bool vibrate;

  /// Ask Android for a full-screen alarm activity when the screen is locked.
  ///
  /// Android may ignore this (user setting, notification permission, or the
  /// full-screen-intent permission on Android 14+), in which case a heads-up
  /// notification is shown instead.
  final bool useFullScreen;

  /// Safety cap for continuous playback, so an unattended device does not
  /// drain the battery forever. 1..30 minutes.
  final int maxDurationMinutes;

  AlarmBehavior copyWith({
    bool? playSound,
    bool? vibrate,
    bool? useFullScreen,
    int? maxDurationMinutes,
  }) {
    return AlarmBehavior(
      playSound: playSound ?? this.playSound,
      vibrate: vibrate ?? this.vibrate,
      useFullScreen: useFullScreen ?? this.useFullScreen,
      maxDurationMinutes: maxDurationMinutes ?? this.maxDurationMinutes,
    );
  }

  Map<String, dynamic> toJson() => {
    'playSound': playSound,
    'vibrate': vibrate,
    'useFullScreen': useFullScreen,
    'maxDurationMinutes': maxDurationMinutes,
  };

  factory AlarmBehavior.fromJson(Map<String, dynamic> json) {
    final maxDuration = (json['maxDurationMinutes'] as num?)?.toInt() ?? 5;
    return AlarmBehavior(
      playSound: json['playSound'] as bool? ?? true,
      vibrate: json['vibrate'] as bool? ?? true,
      useFullScreen: json['useFullScreen'] as bool? ?? true,
      maxDurationMinutes: maxDuration.clamp(1, 30),
    );
  }
}
