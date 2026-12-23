import 'dart:convert';

import 'package:flutter/services.dart';

import 'models.dart';

class EngineState {
  const EngineState({this.nudges = const [], this.pending = const [], this.rings = const []});

  factory EngineState.fromJson(Map<String, dynamic> j) => EngineState(
    nudges: [for (final n in j['nudges'] as List) Nudge.fromJson(n as Map<String, dynamic>)],
    pending: [for (final s in j['pending'] as List) Session.fromJson(s as Map<String, dynamic>)],
    rings: [for (final r in j['alarms'] as List) Ring.fromJson(r as Map<String, dynamic>)],
  );

  final List<Nudge> nudges;
  final List<Session> pending;
  final List<Ring> rings;
}

/// A problem the user can fix, worded for them by the engine.
class EngineProblem implements Exception {
  const EngineProblem(this.message);
  final String message;
}

/// Everything the interface can ask of the native engine. Scheduling never happens in Dart.
abstract class EngineApi {
  void onChanged(void Function() listener);
  Future<EngineState> state();
  Future<List<Session>> history();
  Future<void> clearHistory();
  Future<void> save(Nudge n);
  Future<void> setEnabled(String id, bool enabled);
  Future<void> delete(String id);
  Future<String?> accept(int sessionId);
  Future<void> dismiss(int ringId);
  Future<void> snooze(int ringId);
  Future<void> skip(int ringId);
  Future<Prefs> prefs();
  Future<void> savePrefs(Prefs p);
  Future<Map<String, dynamic>> diagnostics();
  Future<void> openSetting(String what);
  Future<void> testAlarm(AlarmSpec spec);
  Future<void> preview(String sound, int volume);
  Future<void> stopPreview();
  Future<String?> pickSound(String current, {required bool alarm});
}

class NativeEngine implements EngineApi {
  static const _channel = MethodChannel('blink/engine');

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw EngineProblem(e.code == 'invalid' ? e.message! : 'Something went wrong. Please try again');
    }
  }

  Future<Map<String, dynamic>> _json(String method) async =>
      jsonDecode((await _call<String>(method))!) as Map<String, dynamic>;

  @override
  void onChanged(void Function() listener) => _channel.setMethodCallHandler((call) async {
    if (call.method == 'changed') listener();
  });
  @override
  Future<EngineState> state() async => EngineState.fromJson(await _json('state'));
  @override
  Future<List<Session>> history() async => [
    for (final s in jsonDecode((await _call<String>('history'))!) as List) Session.fromJson(s as Map<String, dynamic>),
  ];
  @override
  Future<void> clearHistory() => _call('clearHistory');
  @override
  Future<void> save(Nudge n) => _call('save', jsonEncode(n.toJson()));
  @override
  Future<void> setEnabled(String id, bool enabled) => _call('setEnabled', {'id': id, 'enabled': enabled});
  @override
  Future<void> delete(String id) => _call('delete', id);
  @override
  Future<String?> accept(int sessionId) => _call('accept', sessionId);
  @override
  Future<void> dismiss(int ringId) => _call('dismiss', ringId);
  @override
  Future<void> snooze(int ringId) => _call('snooze', ringId);
  @override
  Future<void> skip(int ringId) => _call('skip', ringId);
  @override
  Future<Prefs> prefs() async => Prefs.fromJson(await _json('prefs'));
  @override
  Future<void> savePrefs(Prefs p) => _call('savePrefs', jsonEncode(p.toJson()));
  @override
  Future<Map<String, dynamic>> diagnostics() => _json('diagnostics');
  @override
  Future<void> openSetting(String what) => _call('openSetting', what);
  @override
  Future<void> testAlarm(AlarmSpec spec) => _call('testAlarm', jsonEncode(spec.toJson()));
  @override
  Future<void> preview(String sound, int volume) => _call('preview', {'sound': sound, 'volume': volume});
  @override
  Future<void> stopPreview() => _call('stopPreview');
  @override
  Future<String?> pickSound(String current, {required bool alarm}) =>
      _call('pickSound', {'current': current, 'alarm': alarm});
}
