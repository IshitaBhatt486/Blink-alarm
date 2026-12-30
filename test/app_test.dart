import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:blink/main.dart';
import 'package:blink/src/app_model.dart';
import 'package:blink/src/engine_api.dart';

import 'fake_engine.dart';

Future<void> show(WidgetTester t, FakeEngine e, {Size size = const Size(390, 844), double scale = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  final model = AppModel(e);
  addTearDown(model.dispose);
  await model.refresh();
  await t.pumpWidget(BlinkApp(model: model));
  await t.pump();
}

Future<void> tapOn(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the first run explains the idea and offers one action', (t) async {
    await show(t, FakeEngine());
    expect(find.text('Create a nudge'), findsOneWidget);
    expect(find.text('New nudge'), findsNothing);
  });

  testWidgets('replying to a pending nudge accepts that session', (t) async {
    final e = FakeEngine(nudges: [nudge()], pending: [session(id: 42)]);
    await show(t, e);
    expect(find.text('Still awake?'), findsOneWidget);
    await t.tap(find.text("I'm awake"));
    await t.pumpAndSettle();
    expect(e.calls, contains('accept 42'));
    expect(find.text("I'm awake"), findsNothing);
  });

  testWidgets('a nudge cannot be saved until both branches have an alarm', (t) async {
    final e = FakeEngine();
    await show(t, e);
    await tapOn(t, find.text('Create a nudge'));
    await tapOn(t, find.text('Save nudge'));
    expect(e.saved, isEmpty);
    expect(find.text('Add at least one alarm here to save'), findsNWidgets(2));

    for (var i = 0; i < 2; i++) {
      await tapOn(t, find.text('Add alarm').at(i));
      await tapOn(t, find.widgetWithText(FilledButton, 'Add alarm'));
    }
    await tapOn(t, find.text('Save nudge'));
    expect(e.saved.single.accepted.length, 1);
    expect(e.saved.single.missed.length, 1);
    expect(find.text('Save nudge'), findsNothing);
  });

  testWidgets('a refused save keeps the editor open and says why', (t) async {
    final e = FakeEngine(nudges: [nudge()]);
    await show(t, e);
    await tapOn(t, find.text('Bedtime check'));
    e.refuse = const EngineProblem('Pick a date and time in the future');
    await tapOn(t, find.text('Save nudge'));
    expect(find.text('Pick a date and time in the future'), findsOneWidget);
    expect(find.text('Save nudge'), findsOneWidget);
  });

  testWidgets('leaving with unsaved changes asks first', (t) async {
    final e = FakeEngine(nudges: [nudge()]);
    await show(t, e);
    await tapOn(t, find.text('Bedtime check'));
    await t.enterText(find.byType(TextField), 'Late night');
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await tapOn(t, find.text('Keep editing'));
    expect(find.text('Late night'), findsOneWidget);
  });

  testWidgets('deleting names the consequence and needs a yes', (t) async {
    final e = FakeEngine(nudges: [nudge()], rings: [ring()]);
    await show(t, e);
    await tapOn(t, find.byTooltip('More for Bedtime check'));
    await tapOn(t, find.text('Delete'));
    expect(find.textContaining('cancels the alarm it has set'), findsOneWidget);
    await tapOn(t, find.text('Keep it'));
    expect(e.calls, isEmpty);
    await tapOn(t, find.byTooltip('More for Bedtime check'));
    await tapOn(t, find.text('Delete'));
    await tapOn(t, find.text('Delete nudge'));
    expect(e.calls, ['delete n1']);
  });

  testWidgets('pausing and duplicating reach the engine', (t) async {
    final e = FakeEngine(nudges: [nudge()]);
    await show(t, e);
    await tapOn(t, find.byType(Switch).first);
    expect(e.calls, ['setEnabled n1 false']);
    await tapOn(t, find.byTooltip('More for Bedtime check'));
    await tapOn(t, find.text('Duplicate'));
    expect(e.saved.single.name, 'Bedtime check copy');
  });

  testWidgets('a ringing alarm can be stopped from inside the app', (t) async {
    final e = FakeEngine(nudges: [nudge()], rings: [ring(id: 9, state: 'RINGING')]);
    await show(t, e);
    await tapOn(t, find.text('Dismiss'));
    expect(e.calls, ['dismiss 9']);
  });

  testWidgets('blocked permissions are shown on the home screen with a way to fix them', (t) async {
    final e = FakeEngine(nudges: [nudge()])..phone = {'notifications': false, 'exactAlarms': false};
    await show(t, e);
    await tapOn(t, find.text('Notifications are off'));
    await tapOn(t, find.text('Exact alarms are off'));
    expect(e.calls, ['openSetting exactAlarms']);
  });

  testWidgets('history shows outcomes and can be filtered', (t) async {
    final e = FakeEngine(past: [session(id: 1, state: 'ACCEPTED'), session(id: 2, state: 'MISSED', shown: false)]);
    await show(t, e);
    await tapOn(t, find.text('History'));
    expect(find.text('Phone was off, counted as no reply'), findsOneWidget);
    await tapOn(t, find.text('Awake 1'));
    expect(find.text('Phone was off, counted as no reply'), findsNothing);
    expect(find.textContaining('Awake, replied at'), findsOneWidget);
  });

  testWidgets('every screen fits a small phone with large text', (t) async {
    final e = FakeEngine(nudges: [nudge()], pending: [session()], rings: [ring(state: 'RINGING'), ring(id: 2, repeats: true)], past: [session(state: 'MISSED')])
      ..phone = {'notifications': false};
    await show(t, e, size: const Size(320, 640), scale: 1.6);
    for (final tab in ['History', 'Settings', 'Nudges']) {
      await tapOn(t, find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
    }
    await t.scrollUntilVisible(find.text('New nudge'), 120, scrollable: find.byType(Scrollable).first);
    await tapOn(t, find.text('New nudge'));
    await tapOn(t, find.text('Add alarm').first);
    expect(t.takeException(), isNull);
  });

  testWidgets('controls are labelled and large enough to tap', (t) async {
    final handle = t.ensureSemantics();
    await show(t, FakeEngine(nudges: [nudge()], rings: [ring()]));
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(t, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
