import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../widgets.dart';

/// What the editor returns: the edited alarm, or null inside the result when it was removed.
class AlarmResult {
  const AlarmResult(this.alarm);
  final AlarmSpec? alarm;
}

class AlarmEditor extends StatefulWidget {
  const AlarmEditor({super.key, required this.alarm, required this.isNew});
  final AlarmSpec alarm;
  final bool isNew;
  @override
  State<AlarmEditor> createState() => _AlarmEditorState();
}

class _AlarmEditorState extends State<AlarmEditor> {
  late AlarmSpec _a = widget.alarm;
  late final _label = TextEditingController(text: _a.label);
  bool _dirty = false;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _set(AlarmSpec a) => setState(() {
    _a = a;
    _dirty = true;
  });

  void _close([AlarmResult? r]) {
    ModelScope.read(context).api.stopPreview();
    Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) async {
      if (popped) return;
      if (!_dirty || await confirm(context, title: 'Discard your changes?', body: "This alarm hasn't been kept.", action: 'Discard changes', keep: 'Keep editing')) {
        if (mounted) _close();
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? 'New alarm' : 'Edit alarm'),
        actions: [
          if (!widget.isNew) IconButton(tooltip: 'Remove alarm', icon: const Icon(Icons.delete_outline), onPressed: () => _close(const AlarmResult(null))),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            onPressed: () => _close(AlarmResult(_a.copyWith(label: _label.text.trim()))),
            child: Text(widget.isNew ? 'Add alarm' : 'Update alarm'),
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BigTime(hour: _a.hour, minute: _a.minute, onChanged: (h, m) => _set(_a.copyWith(hour: h, minute: m))),
            const SizedBox(height: 16),
            TextField(
              controller: _label,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Label (optional)', counterText: ''),
              onChanged: (_) => _dirty = true,
            ),
            const SectionTitle('Repeat on'),
            DayPicker(days: _a.days, onChanged: (d) => _set(_a.copyWith(days: d))),
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                _a.days == 0 ? 'Rings once, the next time it reaches this time' : '${daysText(_a.days)}, until the next nudge decides again',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SectionTitle('Sound'),
            SoundSettings(
              alarm: true,
              sound: _a.sound,
              volume: _a.volume,
              vibrate: _a.vibrate,
              onSound: (v) => _set(_a.copyWith(sound: v)),
              onVolume: (v) => _set(_a.copyWith(volume: v)),
              onVibrate: (v) => _set(_a.copyWith(vibrate: v)),
            ),
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  SwitchListTile(title: const Text('Snooze'), value: _a.snooze, onChanged: (v) => _set(_a.copyWith(snooze: v))),
                  if (_a.snooze) MinutesTile(title: 'Ring again after', minutes: _a.snoozeMinutes, stops: snoozeStops, onChanged: (m) => _set(_a.copyWith(snoozeMinutes: m))),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
