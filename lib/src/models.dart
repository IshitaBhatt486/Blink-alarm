import 'dart:math';

/// Mirrors the JSON the native engine reads and writes. Weekday masks use Monday = 1.
const everyDay = 127;

String newId() => List.generate(16, (_) => Random.secure().nextInt(16).toRadixString(16)).join();

enum Branch { accepted, missed }

class AlarmSpec {
  const AlarmSpec({
    required this.id,
    this.label = '',
    required this.hour,
    required this.minute,
    this.days = 0,
    required this.sound,
    required this.volume,
    this.vibrate = true,
    this.snooze = true,
    this.snoozeMinutes = 9,
    this.enabled = true,
  });

  final String id, label, sound;
  final int hour, minute, days, volume, snoozeMinutes;
  final bool vibrate, snooze, enabled;

  int get minuteOfDay => hour * 60 + minute;

  AlarmSpec copyWith({
    String? id,
    String? label,
    int? hour,
    int? minute,
    int? days,
    String? sound,
    int? volume,
    bool? vibrate,
    bool? snooze,
    int? snoozeMinutes,
    bool? enabled,
  }) => AlarmSpec(
    id: id ?? this.id,
    label: label ?? this.label,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    days: days ?? this.days,
    sound: sound ?? this.sound,
    volume: volume ?? this.volume,
    vibrate: vibrate ?? this.vibrate,
    snooze: snooze ?? this.snooze,
    snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
    enabled: enabled ?? this.enabled,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'hour': hour,
    'minute': minute,
    'days': days,
    'sound': sound,
    'volume': volume,
    'vibrate': vibrate,
    'snooze': snooze,
    'snoozeMinutes': snoozeMinutes,
    'enabled': enabled,
  };

  factory AlarmSpec.fromJson(Map<String, dynamic> j) => AlarmSpec(
    id: j['id'] as String,
    label: j['label'] as String? ?? '',
    hour: j['hour'] as int,
    minute: j['minute'] as int,
    days: j['days'] as int,
    sound: j['sound'] as String,
    volume: j['volume'] as int,
    vibrate: j['vibrate'] as bool,
    snooze: j['snooze'] as bool,
    snoozeMinutes: j['snoozeMinutes'] as int,
    enabled: j['enabled'] as bool,
  );
}

class Nudge {
  const Nudge({
    required this.id,
    required this.name,
    required this.hour,
    required this.minute,
    this.date,
    this.days = everyDay,
    required this.sound,
    required this.volume,
    this.vibrate = false,
    required this.windowMinutes,
    this.enabled = true,
    this.accepted = const [],
    this.missed = const [],
    this.nextFire,
  });

  final String id, name, sound;
  final int hour, minute, days, volume, windowMinutes;

  /// yyyy-MM-dd for a one-time nudge, null for a repeating one.
  final String? date;
  final bool vibrate, enabled;
  final List<AlarmSpec> accepted, missed;
  final DateTime? nextFire;

  List<AlarmSpec> branch(Branch b) => b == Branch.accepted ? accepted : missed;

  Nudge copyWith({
    String? id,
    String? name,
    int? hour,
    int? minute,
    String? Function()? date,
    int? days,
    String? sound,
    int? volume,
    bool? vibrate,
    int? windowMinutes,
    bool? enabled,
    List<AlarmSpec>? accepted,
    List<AlarmSpec>? missed,
  }) => Nudge(
    id: id ?? this.id,
    name: name ?? this.name,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    date: date == null ? this.date : date(),
    days: days ?? this.days,
    sound: sound ?? this.sound,
    volume: volume ?? this.volume,
    vibrate: vibrate ?? this.vibrate,
    windowMinutes: windowMinutes ?? this.windowMinutes,
    enabled: enabled ?? this.enabled,
    accepted: accepted ?? this.accepted,
    missed: missed ?? this.missed,
    nextFire: nextFire,
  );

  Nudge withBranch(Branch b, List<AlarmSpec> alarms) {
    final sorted = [...alarms]..sort((a, c) => a.minuteOfDay.compareTo(c.minuteOfDay));
    return b == Branch.accepted ? copyWith(accepted: sorted) : copyWith(missed: sorted);
  }

  /// A separate nudge with the same settings. New ids keep the two from sharing alarms.
  Nudge duplicate() => copyWith(
    id: newId(),
    name: '$name copy',
    accepted: [for (final a in accepted) a.copyWith(id: newId())],
    missed: [for (final a in missed) a.copyWith(id: newId())],
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'hour': hour,
    'minute': minute,
    'date': date,
    'days': days,
    'sound': sound,
    'volume': volume,
    'vibrate': vibrate,
    'windowMinutes': windowMinutes,
    'enabled': enabled,
    'accepted': [for (final a in accepted) a.toJson()],
    'missed': [for (final a in missed) a.toJson()],
  };

  factory Nudge.fromJson(Map<String, dynamic> j) {
    List<AlarmSpec> alarms(String k) => [
      for (final a in j[k] as List) AlarmSpec.fromJson(a as Map<String, dynamic>),
    ];
    return Nudge(
      id: j['id'] as String,
      name: j['name'] as String,
      hour: j['hour'] as int,
      minute: j['minute'] as int,
      date: j['date'] as String?,
      days: j['days'] as int,
      sound: j['sound'] as String,
      volume: j['volume'] as int,
      vibrate: j['vibrate'] as bool,
      windowMinutes: j['windowMinutes'] as int,
      enabled: j['enabled'] as bool,
      accepted: alarms('accepted'),
      missed: alarms('missed'),
      nextFire: _time(j['nextFire']),
    );
  }
}

DateTime? _time(Object? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms as int);

/// One concrete ring of an alarm.
class Ring {
  Ring.fromJson(Map<String, dynamic> j)
    : id = j['id'] as int,
      nudgeId = j['nudgeId'] as String?,
      label = j['label'] as String,
      branch = switch (j['branch']) {
        'ACCEPTED' => Branch.accepted,
        'MISSED' => Branch.missed,
        _ => null,
      },
      at = _time(j['fireAt'])!,
      state = j['state'] as String,
      repeats = j['repeats'] as bool,
      snooze = j['snooze'] as bool;

  final int id;
  final String? nudgeId;
  final String label, state;
  final Branch? branch;
  final DateTime at;
  final bool repeats, snooze;

  bool get ringing => state == 'RINGING';
}

/// One firing of a nudge.
class Session {
  Session.fromJson(Map<String, dynamic> j)
    : id = j['id'] as int,
      nudgeId = j['nudgeId'] as String,
      name = j['name'] as String,
      state = j['state'] as String,
      scheduledAt = _time(j['scheduledAt'])!,
      deadline = _time(j['deadline'])!,
      resolvedAt = _time(j['resolvedAt']),
      shown = j['shown'] as bool,
      rings = [for (final r in j['alarms'] as List? ?? const []) Ring.fromJson(r as Map<String, dynamic>)];

  final int id;
  final String nudgeId, name, state;
  final DateTime scheduledAt, deadline;
  final DateTime? resolvedAt;
  final bool shown;
  final List<Ring> rings;
}

/// A better time for a nudge that always gets the same answer.
///
/// A nudge is useful when the answer is open. If you are awake nearly every time, it should
/// come later; if you never answer, earlier. The share is pulled towards your overall share, so
/// a few nights in a row don't decide (a Bayesian average, worth four nights).
class Suggestion {
  const Suggestion(this.nudge, this.awake, this.nights, this.better);
  final Nudge nudge, better;
  final int awake, nights;

  static const _minNights = 6, _weight = 4, _step = 30;

  static Suggestion? of(Nudge n, List<Session> history) {
    if (!n.enabled || n.date != null) return null;
    final answered = history.where((s) => s.shown && (s.state == 'ACCEPTED' || s.state == 'MISSED')).toList();
    final mine = answered.where((s) => s.nudgeId == n.id && s.scheduledAt.hour == n.hour && s.scheduledAt.minute == n.minute);
    final nights = mine.length, awake = mine.where((s) => s.state == 'ACCEPTED').length;
    if (nights < _minNights) return null;
    final overall = answered.where((s) => s.state == 'ACCEPTED').length / answered.length;
    final share = (awake + _weight * overall) / (nights + _weight);
    final shift = share > 0.85 ? _step : share < 0.15 ? -_step : 0;
    final at = n.hour * 60 + n.minute + shift;
    final wraps = at < 0 || at >= 1440;
    if (shift == 0 || (wraps && n.days != everyDay)) return null; // the weekdays would be wrong
    return Suggestion(n, awake, nights, n.copyWith(hour: at % 1440 ~/ 60, minute: at % 60));
  }
}

class Prefs {
  const Prefs({
    this.nudgeSound = 'builtin:drop',
    this.alarmSound = 'builtin:sunrise',
    this.nudgeVolume = 40,
    this.alarmVolume = 80,
    this.windowMinutes = 10,
    this.theme = 'system',
    this.nudgeOnSilent = true,
  });

  final String nudgeSound, alarmSound, theme;
  final int nudgeVolume, alarmVolume, windowMinutes;
  final bool nudgeOnSilent;

  Prefs copyWith({
    String? nudgeSound,
    String? alarmSound,
    int? nudgeVolume,
    int? alarmVolume,
    int? windowMinutes,
    String? theme,
    bool? nudgeOnSilent,
  }) => Prefs(
    nudgeSound: nudgeSound ?? this.nudgeSound,
    alarmSound: alarmSound ?? this.alarmSound,
    nudgeVolume: nudgeVolume ?? this.nudgeVolume,
    alarmVolume: alarmVolume ?? this.alarmVolume,
    windowMinutes: windowMinutes ?? this.windowMinutes,
    theme: theme ?? this.theme,
    nudgeOnSilent: nudgeOnSilent ?? this.nudgeOnSilent,
  );

  Map<String, Object?> toJson() => {
    'nudgeSound': nudgeSound,
    'alarmSound': alarmSound,
    'nudgeVolume': nudgeVolume,
    'alarmVolume': alarmVolume,
    'windowMinutes': windowMinutes,
    'theme': theme,
    'nudgeOnSilent': nudgeOnSilent,
  };

  factory Prefs.fromJson(Map<String, dynamic> j) {
    const d = Prefs();
    return Prefs(
      nudgeSound: j['nudgeSound'] as String? ?? d.nudgeSound,
      alarmSound: j['alarmSound'] as String? ?? d.alarmSound,
      nudgeVolume: j['nudgeVolume'] as int? ?? d.nudgeVolume,
      alarmVolume: j['alarmVolume'] as int? ?? d.alarmVolume,
      windowMinutes: j['windowMinutes'] as int? ?? d.windowMinutes,
      theme: j['theme'] as String? ?? d.theme,
      nudgeOnSilent: j['nudgeOnSilent'] as bool? ?? d.nudgeOnSilent,
    );
  }
}

const nudgeSounds = ['drop', 'chime', 'bubble', 'hum'];
const alarmSounds = ['sunrise', 'marimba', 'bells', 'pulse'];

String soundName(String sound) {
  if (sound.startsWith('uri:')) return sound.substring(4).split('|').first;
  final name = sound.split(':').last;
  return name.isEmpty ? 'Sound' : name[0].toUpperCase() + name.substring(1);
}

String daysText(int days) => switch (days) {
  0 => 'Once',
  everyDay => 'Every day',
  31 => 'Weekdays',
  96 => 'Weekends',
  _ => [
    for (var i = 0; i < 7; i++)
      if (days & (1 << i) != 0) const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i],
  ].join(', '),
};

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
