import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'alarm_editor.dart';

class NudgeEditor extends StatefulWidget {
  const NudgeEditor({super.key, this.existing});
  final Nudge? existing;
  @override
  State<NudgeEditor> createState() => _NudgeEditorState();
}

class _NudgeEditorState extends State<NudgeEditor> {
  late Nudge _n;
  late final TextEditingController _name;
  final _scroll = ScrollController();
  final _keys = {for (final b in Branch.values) b: GlobalKey()};
  final _nameKey = GlobalKey();
  bool _ready = false, _dirty = false, _tried = false, _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    final p = ModelScope.read(context).prefs;
    _n = widget.existing ?? Nudge(id: newId(), name: 'Bedtime check', hour: 23, minute: 0, sound: p.nudgeSound, volume: p.nudgeVolume, windowMinutes: p.windowMinutes);
    _name = TextEditingController(text: _n.name);
  }

  @override
  void dispose() {
    _name.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _set(Nudge n) => setState(() {
    _n = n;
    _dirty = true;
  });

  DateTime get _chosenDate => _n.date == null ? _nextDate() : DateTime.parse(_n.date!);
  DateTime _nextDate() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, _n.hour, _n.minute);
    return today.isAfter(now) ? today : DateTime(now.year, now.month, now.day + 1);
  }

  bool get _past {
    final d = _n.date == null ? null : DateTime.parse(_n.date!);
    final e = widget.existing;
    final unchanged = e != null && e.date == _n.date && e.hour == _n.hour && e.minute == _n.minute && e.nextFire == null;
    return d != null && !unchanged && !DateTime(d.year, d.month, d.day, _n.hour, _n.minute).isAfter(DateTime.now());
  }

  Future<void> _save() async {
    setState(() => _tried = true);
    final wrong = _name.text.trim().isEmpty
        ? _nameKey
        : _past || (_n.date == null && _n.days == 0)
        ? _nameKey
        : _n.accepted.isEmpty
        ? _keys[Branch.accepted]!
        : _n.missed.isEmpty
        ? _keys[Branch.missed]!
        : null;
    if (wrong != null) {
      await Scrollable.ensureVisible(wrong.currentContext!, duration: const Duration(milliseconds: 300), alignment: 0.1);
      return;
    }
    setState(() => _saving = true);
    final model = ModelScope.read(context);
    final ok = await attempt(context, () => model.api.save(_n.copyWith(name: _name.text.trim())));
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    model.api.stopPreview();
    final needsNotifications = model.diagnostics['notifications'] == false;
    Navigator.pop(context);
    // Asked here, where the reason is obvious, rather than at first launch.
    if (needsNotifications) model.api.openSetting('notifications');
  }

  Future<void> _leave() async {
    final ok = !_dirty || await confirm(context, title: 'Discard your changes?', body: "This nudge hasn't been saved.", action: 'Discard changes', keep: 'Keep editing');
    if (ok && mounted) {
      ModelScope.read(context).api.stopPreview();
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final once = _n.date != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.existing == null ? 'New nudge' : 'Edit nudge')),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: FilledButton(onPressed: _saving ? null : _save, child: const Text('Save nudge')),
          ),
        ),
        body: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BigTime(hour: _n.hour, minute: _n.minute, onChanged: (h, m) => _set(_n.copyWith(hour: h, minute: m))),
              const SizedBox(height: 16),
              TextField(
                key: _nameKey,
                controller: _name,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: 'Name', counterText: '', errorText: _tried && _name.text.trim().isEmpty ? 'Give the nudge a name' : null),
                onChanged: (_) => setState(() => _dirty = true),
              ),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [ButtonSegment(value: false, label: Text('Repeats')), ButtonSegment(value: true, label: Text('One time'))],
                selected: {once},
                onSelectionChanged: (v) => _set(v.first ? _n.copyWith(date: () => isoDate(_nextDate()), days: 0) : _n.copyWith(date: () => null, days: everyDay)),
              ),
              const SizedBox(height: 14),
              if (once)
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined, size: 20),
                  label: Text(MaterialLocalizations.of(context).formatFullDate(_chosenDate)),
                  onPressed: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(context: context, initialDate: _chosenDate.isBefore(now) ? now : _chosenDate, firstDate: now, lastDate: DateTime(now.year + 2, now.month, now.day));
                    if (d != null) _set(_n.copyWith(date: () => isoDate(d)));
                  },
                )
              else
                DayPicker(days: _n.days, onChanged: (d) => _set(_n.copyWith(days: d))),
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 4),
                child: _past
                    ? Text('That time has passed. Pick a later one', style: TextStyle(color: error))
                    : !once && _n.days == 0
                    ? Text('Pick at least one day', style: TextStyle(color: error))
                    : Text(once ? 'Nudges you once' : daysText(_n.days), style: Theme.of(context).textTheme.bodySmall),
              ),
              const SectionTitle('Nudge sound'),
              SoundSettings(
                alarm: false,
                sound: _n.sound,
                volume: _n.volume,
                vibrate: _n.vibrate,
                onSound: (v) => _set(_n.copyWith(sound: v)),
                onVolume: (v) => _set(_n.copyWith(volume: v)),
                onVibrate: (v) => _set(_n.copyWith(vibrate: v)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
                child: Text('Plays once and never repeats', style: Theme.of(context).textTheme.bodySmall),
              ),
              Card(
                child: MinutesTile(
                  title: 'Time to reply',
                  minutes: _n.windowMinutes,
                  stops: windowStops,
                  onChanged: (m) => _set(_n.copyWith(windowMinutes: m)),
                ),
              ),
              for (final b in Branch.values)
                BranchSection(
                  key: _keys[b],
                  branch: b,
                  alarms: _n.branch(b),
                  windowMinutes: _n.windowMinutes,
                  showMissing: _tried,
                  onChanged: (alarms) => _set(_n.withBranch(b, alarms)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The alarm schedule for one outcome.
class BranchSection extends StatelessWidget {
  const BranchSection({super.key, required this.branch, required this.alarms, required this.windowMinutes, required this.showMissing, required this.onChanged});
  final Branch branch;
  final List<AlarmSpec> alarms;
  final int windowMinutes;
  final bool showMissing;
  final ValueChanged<List<AlarmSpec>> onChanged;

  Future<void> _edit(BuildContext context, [AlarmSpec? alarm]) async {
    final p = ModelScope.read(context).prefs;
    final start = alarm ?? AlarmSpec(id: newId(), hour: branch == Branch.accepted ? 8 : 7, minute: 0, sound: p.alarmSound, volume: p.alarmVolume);
    final result = await Navigator.of(context).push(MaterialPageRoute<AlarmResult>(builder: (_) => AlarmEditor(alarm: start, isNew: alarm == null)));
    if (result == null) return;
    onChanged([
      for (final a in alarms)
        if (a.id != start.id) a,
      ?result.alarm,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tones = Tones.of(context);
    final awake = branch == Branch.accepted;
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: awake ? tones.awakeSoft : tones.asleepSoft,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Row(
                children: [
                  Eyes(openness: awake ? 1 : 0, size: 24, blink: awake),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(header: true, child: Text(awake ? "If you're awake" : "If you don't reply", style: text.titleMedium)),
                        Text(awake ? 'Set when you tap "I\'m awake"' : 'Set after $windowMinutes ${windowMinutes == 1 ? 'minute' : 'minutes'} of silence', style: text.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            for (final a in alarms) ...[
              ListTile(
                contentPadding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
                onTap: () => _edit(context, a),
                title: Text(clockText(context, a.hour, a.minute), style: text.titleLarge),
                subtitle: Text([if (a.label.isNotEmpty) a.label, daysText(a.days)].join(' · ')),
                trailing: NamedSwitch(
                  name: 'Alarm at ${clockText(context, a.hour, a.minute)}',
                  value: a.enabled,
                  onChanged: (on) => onChanged([for (final o in alarms) o.id == a.id ? a.copyWith(enabled: on) : o]),
                ),
              ),
              const Divider(indent: 20, endIndent: 20),
            ],
            if (alarms.isEmpty && showMissing)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: Semantics(liveRegion: true, child: Text('Add at least one alarm here to save', style: TextStyle(color: Theme.of(context).colorScheme.error))),
              ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: TextButton.icon(onPressed: () => _edit(context), icon: const Icon(Icons.add), label: const Text('Add alarm')),
            ),
          ],
        ),
      ),
    );
  }
}
