// Renders the README screenshots from the real screens with sample data.
// Run: flutter test tool/screenshots_test.dart --dart-define=ICONS=<flutter>/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:blink/main.dart';
import 'package:blink/src/app_model.dart';
import 'package:blink/src/models.dart';

import '../test/fake_engine.dart';

int at(int daysAhead, int hour, [int minute = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + daysAhead, hour, minute).millisecondsSinceEpoch;
}

Map<String, dynamic> past(int id, String state, int day, {required int hour, required int minute, required int alarmHour, int alarmMinute = 0}) => {
  'id': id, 'nudgeId': 'n1', 'name': 'Bedtime check', 'state': state, 'shown': true,
  'scheduledAt': at(day, 23), 'deadline': at(day, 23, 10), 'resolvedAt': at(day, hour, minute),
  'alarms': [
    {'id': id, 'nudgeId': 'n1', 'branch': state, 'label': 'Get up', 'fireAt': at(day + 1, alarmHour, alarmMinute), 'state': 'DISMISSED', 'repeats': false, 'snooze': true},
  ],
};

void main() {
  final late = alarm('a', 9, label: 'Sleep in'), early = alarm('m', 6, label: 'Early start').copyWith(minute: 30);
  final main = Nudge.fromJson({...nudge().copyWith(accepted: [late], missed: [early]).toJson(), 'nextFire': at(1, 23)});
  final film = Nudge.fromJson({
    ...nudge(id: 'n2', name: 'Film night').copyWith(hour: 1, minute: 30, days: 96, accepted: [alarm('b', 11)], missed: [alarm('c', 9)]).toJson(),
    'nextFire': at(3, 1, 30),
  });

  setUpAll(() async {
    Future<void> load(String family, String file) =>
        (FontLoader(family)..addFont(File(file).readAsBytes().then((b) => ByteData.view(b.buffer)))).load();
    await load('Figtree', 'assets/fonts/Figtree.ttf');
    await load('MaterialIcons', const String.fromEnvironment('ICONS'));
  });

  Future<void> shoot(WidgetTester t, String name, String theme, FakeEngine e, [Future<void> Function()? go]) async {
    t.view.physicalSize = const Size(780, 1600);
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    e.stored = Prefs(theme: theme);
    final model = AppModel(e);
    addTearDown(model.dispose);
    await model.refresh();
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: key, child: BlinkApp(model: model)));
    await t.pump(const Duration(seconds: 1));
    await go?.call();
    await t.runAsync(() async {
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('assets/screenshots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('home', (t) => shoot(t, 'home', 'light', FakeEngine(nudges: [main, film])));
  testWidgets('nudge', (t) => shoot(t, 'nudge', 'dark', FakeEngine(nudges: [main, film], pending: [session()])));
  testWidgets('alarms', (t) => shoot(t, 'alarms', 'light', FakeEngine(nudges: [main]), () async {
    await t.tap(find.text('Bedtime check'));
    await t.pumpAndSettle();
    await t.drag(find.byType(SingleChildScrollView).first, const Offset(0, -1200));
    await t.pumpAndSettle();
  }));
  testWidgets('history', (t) => shoot(t, 'history', 'dark', FakeEngine(past: [
    for (final j in [
      past(4, 'ACCEPTED', -1, hour: 23, minute: 2, alarmHour: 9),
      past(3, 'MISSED', -2, hour: 23, minute: 10, alarmHour: 6, alarmMinute: 30),
      past(2, 'MISSED', -3, hour: 23, minute: 10, alarmHour: 6, alarmMinute: 30),
      past(1, 'ACCEPTED', -4, hour: 23, minute: 6, alarmHour: 9),
    ]) Session.fromJson(j),
  ]), () async {
    await t.tap(find.text('History'));
    await t.pumpAndSettle();
  }));
}
