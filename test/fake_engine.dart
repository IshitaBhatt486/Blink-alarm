import 'package:blink/src/engine_api.dart';
import 'package:blink/src/models.dart';

/// Records what the interface asks for. Scheduling itself is covered by the Kotlin engine tests.
class FakeEngine implements EngineApi {
  FakeEngine({this.nudges = const [], this.pending = const [], this.rings = const [], this.past = const []});
  List<Nudge> nudges;
  List<Session> pending, past;
  List<Ring> rings;
  Map<String, dynamic> phone = {'notifications': true};
  Prefs stored = const Prefs();
  EngineProblem? refuse;
  final saved = <Nudge>[];
  final calls = <String>[];
  void Function()? _listener;

  void _did(String call) {
    if (refuse != null) throw refuse!;
    calls.add(call);
    _listener?.call();
  }

  @override
  void onChanged(void Function() listener) => _listener = listener;
  @override
  Future<EngineState> state() async => EngineState(nudges: nudges, pending: pending, rings: rings);
  @override
  Future<List<Session>> history() async => past;
  @override
  Future<void> clearHistory() async => _did('clearHistory');
  @override
  Future<void> save(Nudge n) async {
    _did('save');
    saved.add(n);
  }

  @override
  Future<void> setEnabled(String id, bool enabled) async => _did('setEnabled $id $enabled');
  @override
  Future<void> delete(String id) async => _did('delete $id');
  @override
  Future<String?> accept(int sessionId) async {
    pending = [];
    _did('accept $sessionId');
    return 'ACCEPTED';
  }

  @override
  Future<void> dismiss(int ringId) async => _did('dismiss $ringId');
  @override
  Future<void> snooze(int ringId) async => _did('snooze $ringId');
  @override
  Future<void> skip(int ringId) async => _did('skip $ringId');
  @override
  Future<Prefs> prefs() async => stored;
  @override
  Future<void> savePrefs(Prefs p) async {
    stored = p;
    _did('savePrefs');
  }

  @override
  Future<Map<String, dynamic>> diagnostics() async => phone;
  @override
  Future<void> openSetting(String what) async => _did('openSetting $what');
  @override
  Future<void> testAlarm(AlarmSpec spec) async => _did('testAlarm');
  @override
  Future<void> preview(String sound, int volume) async {}
  @override
  Future<void> stopPreview() async {}
  @override
  Future<String?> pickSound(String current, {required bool alarm}) async => null;
}

AlarmSpec alarm(String id, int hour, {String label = '', bool enabled = true}) =>
    AlarmSpec(id: id, hour: hour, minute: 0, label: label, sound: 'builtin:sunrise', volume: 80, enabled: enabled);

Nudge nudge({String id = 'n1', String name = 'Bedtime check'}) =>
    Nudge(id: id, name: name, hour: 23, minute: 0, sound: 'builtin:drop', volume: 40, windowMinutes: 10, accepted: [alarm('a', 8)], missed: [alarm('m', 6)]);

Ring ring({int id = 1, String state = 'SCHEDULED', bool repeats = false}) => Ring.fromJson({
  'id': id,
  'nudgeId': 'n1',
  'branch': 'ACCEPTED',
  'label': 'Get up',
  'fireAt': DateTime.now().add(const Duration(hours: 9)).millisecondsSinceEpoch,
  'state': state,
  'repeats': repeats,
  'snooze': true,
});

Session session({int id = 5, String state = 'PENDING', bool shown = true, List<Map<String, dynamic>> alarms = const []}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return Session.fromJson({
    'id': id,
    'nudgeId': 'n1',
    'name': 'Bedtime check',
    'state': state,
    'scheduledAt': now,
    'deadline': now + 300000,
    'resolvedAt': state == 'PENDING' ? null : now,
    'shown': shown,
    'alarms': alarms,
  });
}
