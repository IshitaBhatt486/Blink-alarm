import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:blink/src/models.dart';

import 'fake_engine.dart';

void main() {
  test('a nudge survives a JSON round trip', () {
    final n = nudge().copyWith(date: () => '2026-12-31', days: 0);
    final back = Nudge.fromJson(jsonDecode(jsonEncode(n.toJson())) as Map<String, dynamic>);
    expect(back.toJson(), n.toJson());
  });

  test('a duplicate shares no ids with the original', () {
    final n = nudge(), d = n.duplicate();
    expect({d.id, d.accepted.single.id, d.missed.single.id}.intersection({n.id, 'a', 'm'}), isEmpty);
  });

  test('branch alarms are kept in time order', () {
    final n = nudge().withBranch(Branch.missed, [alarm('late', 9), alarm('early', 5)]);
    expect(n.missed.map((a) => a.id), ['early', 'late']);
    expect(n.accepted.single.id, 'a');
  });

  test('day masks read naturally', () {
    expect([0, 127, 31, 96, 5].map(daysText), ['Once', 'Every day', 'Weekdays', 'Weekends', 'Mon, Wed']);
  });

  test('picked sounds show their title', () {
    expect(soundName('uri:Morning Dew|content://media/1'), 'Morning Dew');
    expect(soundName('builtin:chime'), 'Chime');
  });

  test('missing preferences fall back to defaults', () {
    expect(Prefs.fromJson({'windowMinutes': 3}).toJson(), const Prefs(windowMinutes: 3).toJson());
  });
}
