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

  group('a better time is suggested', () {
    List<Session> nights(String answers, {int hour = 23}) => [
      for (final (i, a) in answers.split('').indexed)
        Session.fromJson({
          'id': i,
          'nudgeId': 'n1',
          'name': 'x',
          'state': a == 'A' ? 'ACCEPTED' : 'MISSED',
          'scheduledAt': DateTime(2026, 1, i + 1, hour).millisecondsSinceEpoch,
          'deadline': DateTime(2026, 1, i + 1, hour, 10).millisecondsSinceEpoch,
          'resolvedAt': null,
          'shown': true,
        }),
    ];

    test('only when the answer is nearly always the same', () {
      expect(Suggestion.of(nudge(), nights('AAAAAAA'))!.better.toJson(), containsPair('minute', 30));
      final early = Suggestion.of(nudge(), nights('MMMMMMM'))!.better;
      expect((early.hour, early.minute), (22, 30));
      expect(Suggestion.of(nudge(), nights('AAMAMMA')), isNull);
      expect(Suggestion.of(nudge(), nights('AAAAA')), isNull, reason: 'too few nights');
    });

    test('not from nights at another time, and not onto the wrong weekday', () {
      expect(Suggestion.of(nudge(), nights('AAAAAAA', hour: 22)), isNull);
      final late = nudge().copyWith(minute: 0, hour: 0, days: 31);
      expect(Suggestion.of(late, nights('MMMMMMM', hour: 0)), isNull);
      final daily = Suggestion.of(late.copyWith(days: everyDay), nights('MMMMMMM', hour: 0))!.better;
      expect((daily.hour, daily.minute), (23, 30));
    });
  });
}
