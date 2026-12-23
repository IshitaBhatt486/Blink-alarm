import 'package:flutter/widgets.dart';

import 'engine_api.dart';
import 'models.dart';

/// Holds the latest engine state for the interface and refreshes whenever the engine reports a change.
class AppModel extends ChangeNotifier with WidgetsBindingObserver {
  AppModel(this.api) {
    api.onChanged(refresh);
    WidgetsBinding.instance.addObserver(this);
  }

  final EngineApi api;
  EngineState state = const EngineState();
  List<Session> history = const [];
  Prefs prefs = const Prefs();
  Map<String, dynamic> diagnostics = const {};
  bool loaded = false;
  bool failed = false;

  Future<void> refresh() async {
    try {
      final result = await (api.state(), api.history(), api.prefs(), api.diagnostics()).wait;
      state = result.$1;
      history = result.$2;
      prefs = result.$3;
      diagnostics = result.$4;
      loaded = true;
      failed = false;
    } catch (_) {
      failed = !loaded;
    }
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
    if (state == AppLifecycleState.paused) api.stopPreview();
  }

  Future<void> savePrefs(Prefs p) async {
    prefs = p;
    notifyListeners();
    await api.savePrefs(p);
  }

  /// Settings that would stop a nudge or alarm from working, most serious first.
  List<Problem> get problems => [
    for (final p in Problem.all)
      if (p.applies(diagnostics)) p,
  ];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

/// One thing the phone currently blocks, and what it costs the user.
class Problem {
  const Problem(this.key, this.title, this.effect, this.applies, {this.critical = true});
  final String key, title, effect;
  final bool Function(Map<String, dynamic>) applies;
  final bool critical;

  static final all = [
    Problem('notifications', 'Notifications are off', "You won't see nudges or the alarm screen. Sounds still play.", (d) => d['notifications'] == false),
    Problem('channels', 'A notification type is off', 'Nudges or ringing alarms may not appear.', (d) => d['notifications'] == true && d['channels'] == false),
    Problem('exactAlarms', 'Exact alarms are off', 'Android may delay nudges and alarms by several minutes or more.', (d) => d['exactAlarms'] == false),
    Problem('backgroundRestricted', 'Background use is restricted', 'Android may stop alarms while the app is closed.', (d) => d['backgroundRestricted'] == true),
    Problem('alarmVolume', 'Alarm volume is very low', "Alarms use your phone's alarm volume, so you may not hear them.", (d) => (d['alarmVolume'] as int? ?? 100) < 20),
    Problem('dnd', 'Total silence is on', 'Do Not Disturb is blocking alarms too.', (d) => d['dnd'] == 'none'),
    Problem('fullScreen', 'Full-screen alarms are off', 'Alarms ring, but show only a notification on the lock screen.', (d) => d['fullScreen'] == false, critical: false),
    Problem('dnd', 'Do Not Disturb is on', 'Make sure it allows alarms, or nothing will sound.', (d) => d['dnd'] == 'priority', critical: false),
    Problem('battery', 'Battery optimisation is on', 'Some phone makers stop alarms for optimised apps.', (d) => d['battery'] == false, critical: false),
  ];
}
