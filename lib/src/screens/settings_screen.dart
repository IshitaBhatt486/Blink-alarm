import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final model = ModelScope.of(context);
    final p = model.prefs;
    final android = defaultTargetPlatform == TargetPlatform.android;
    final problems = model.problems;
    final small = Theme.of(context).textTheme.bodySmall;
    void set(Prefs v) => attempt(context, () => model.savePrefs(v));
    return Scaffold(
      appBar: AppBar(toolbarHeight: 72, title: const Padding(padding: EdgeInsets.only(left: 4), child: Text('Settings'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Card(
            child: Column(
              children: [
                if (problems.isEmpty)
                  const ListTile(leading: Icon(Icons.check_circle_outline), title: Text('Your phone allows everything alarms need'))
                else
                  for (final q in problems)
                    ListTile(
                      leading: Icon(q.critical ? Icons.warning_amber_rounded : Icons.info_outline, color: q.critical ? Theme.of(context).colorScheme.error : null),
                      title: Text(q.title),
                      subtitle: Text(q.effect),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => attempt(context, () => model.api.openSetting(q.key)),
                    ),
                const Divider(indent: 16, endIndent: 16),
                ListTile(
                  leading: const Icon(Icons.alarm),
                  title: const Text('Test an alarm'),
                  subtitle: const Text('Rings in 15 seconds. Lock your phone to see the full screen'),
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final spec = AlarmSpec(id: newId(), label: 'Test alarm', hour: 0, minute: 0, sound: p.alarmSound, volume: p.alarmVolume);
                    if (await attempt(context, () => model.api.testAlarm(spec))) messenger.showSnackBar(const SnackBar(content: Text('Ringing in 15 seconds')));
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              android
                  ? 'If you force stop this app in Android settings, nothing rings until you open it again. Android gives apps no way around that.'
                  : 'On iPhone, alarms arrive as notifications. They follow silent mode and Focus, and each sounds once rather than ringing until you stop it.',
              style: small,
            ),
          ),
          const SectionTitle('New nudges'),
          SoundSettings(alarm: false, sound: p.nudgeSound, volume: p.nudgeVolume, onSound: (v) => set(p.copyWith(nudgeSound: v)), onVolume: (v) => set(p.copyWith(nudgeVolume: v))),
          const SizedBox(height: 12),
          Card(
            child: MinutesTile(title: 'Time to reply', minutes: p.windowMinutes, stops: windowStops, onChanged: (m) => set(p.copyWith(windowMinutes: m))),
          ),
          const SectionTitle('New alarms'),
          SoundSettings(alarm: true, sound: p.alarmSound, volume: p.alarmVolume, onSound: (v) => set(p.copyWith(alarmSound: v)), onVolume: (v) => set(p.copyWith(alarmVolume: v))),
          if (android) ...[
            const SectionTitle('Notifications'),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Hear nudges in silent mode'),
                    subtitle: Text(p.nudgeOnSilent ? 'Nudges use your alarm volume' : 'Nudges use your notification volume, so silent mode mutes them'),
                    value: p.nudgeOnSilent,
                    onChanged: (v) => set(p.copyWith(nudgeOnSilent: v)),
                  ),
                  ListTile(title: const Text('Android notification settings'), trailing: const Icon(Icons.chevron_right), onTap: () => attempt(context, () => model.api.openSetting('channels'))),
                ],
              ),
            ),
          ],
          const SectionTitle('Theme'),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 'system', label: Text('Phone')), ButtonSegment(value: 'light', label: Text('Light')), ButtonSegment(value: 'dark', label: Text('Dark'))],
            selected: {p.theme},
            onSelectionChanged: (v) => set(p.copyWith(theme: v.first)),
          ),
        ],
      ),
    );
  }
}
