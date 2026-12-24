import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app_model.dart';
import 'engine_api.dart';
import 'models.dart';
import 'theme.dart';

/// Makes the [AppModel] available to every screen.
class ModelScope extends InheritedNotifier<AppModel> {
  const ModelScope({super.key, required AppModel model, required super.child}) : super(notifier: model);
  static AppModel of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<ModelScope>()!.notifier!;
  static AppModel read(BuildContext c) => c.getInheritedWidgetOfExactType<ModelScope>()!.notifier!;
}

String clockText(BuildContext c, int hour, int minute) => TimeOfDay(hour: hour, minute: minute).format(c);

String momentText(BuildContext c, DateTime t) {
  final now = DateTime.now();
  final days = DateTime.utc(t.year, t.month, t.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final day = switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    _ => MaterialLocalizations.of(c).formatMediumDate(t),
  };
  return '$day, ${clockText(c, t.hour, t.minute)}';
}

/// Runs an engine action; shows the engine's message if it is refused. Returns whether it worked.
Future<bool> attempt(BuildContext c, Future<void> Function() action) async {
  final messenger = ScaffoldMessenger.of(c);
  try {
    await action();
    return true;
  } on EngineProblem catch (e) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}

Future<bool> confirm(BuildContext c, {required String title, required String body, required String action, required String keep}) async =>
    await showDialog<bool>(
      context: c,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(keep)),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(c).colorScheme.error),
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// The app's character: a pair of eyes that is wide open, drowsy or shut.
class Eyes extends StatefulWidget {
  const Eyes({super.key, required this.openness, this.size = 28, this.blink = false});
  final double openness, size;
  final bool blink;

  @override
  State<Eyes> createState() => _EyesState();
}

class _EyesState extends State<Eyes> with SingleTickerProviderStateMixin {
  late final _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 170));
  Timer? _next;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(Eyes old) {
    super.didUpdateWidget(old);
    _schedule();
  }

  void _schedule() {
    _next?.cancel();
    if (!widget.blink || MediaQuery.disableAnimationsOf(context)) return;
    _next = Timer(Duration(milliseconds: 2400 + Random().nextInt(3600)), () async {
      try {
        await _blink.forward();
        await _blink.reverse();
      } on TickerCanceled {
        return;
      }
      if (mounted) _schedule();
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: widget.openness),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      builder: (_, open, _) => AnimatedBuilder(
        animation: _blink,
        builder: (_, _) => CustomPaint(
          size: Size(widget.size * 2.15, widget.size),
          painter: _EyesPainter(open * (1 - _blink.value), Theme.of(context).colorScheme.onSurface, Theme.of(context).colorScheme.surface),
        ),
      ),
    ),
  );
}

class _EyesPainter extends CustomPainter {
  _EyesPainter(this.open, this.ink, this.paper);
  final double open;
  final Color ink, paper;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.height / 2;
    for (final x in [r, size.width - r]) {
      if (open < 0.12) {
        // Shut: a soft downward curve.
        canvas.drawArc(
          Rect.fromCircle(center: Offset(x, r * 0.75), radius: r * 0.8),
          pi * 0.12,
          pi * 0.76,
          false,
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = r * 0.24,
        );
        continue;
      }
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(x - r, size.height * (1 - open), x + r, size.height))
        ..drawCircle(Offset(x, r), r, Paint()..color = ink)
        ..drawCircle(Offset(x, r * 1.15), r * 0.42, Paint()..color = paper)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_EyesPainter o) => o.open != open || o.ink != ink || o.paper != paper;
}

/// A switch that tells screen readers what it controls.
class NamedSwitch extends StatelessWidget {
  const NamedSwitch({super.key, required this.name, required this.value, required this.onChanged});
  final String name;
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      label: name,
      child: Switch(value: value, onChanged: onChanged),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 28, 4, 10),
    child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
  );
}

/// Seven day toggles. An empty selection means "once" where [days] may be 0.
class DayPicker extends StatelessWidget {
  const DayPicker({super.key, required this.days, required this.onChanged});
  final int days;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    const names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Semantics(
              button: true,
              selected: days & (1 << i) != 0,
              label: names[i],
              excludeSemantics: true,
              onTap: () => onChanged(days ^ (1 << i)),
              child: InkResponse(
                onTap: () => onChanged(days ^ (1 << i)),
                radius: 26,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 48,
                    width: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: days & (1 << i) != 0 ? s.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: days & (1 << i) != 0 ? s.primary : s.outlineVariant),
                    ),
                    child: Text(
                      names[i][0],
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: days & (1 << i) != 0 ? s.onPrimary : s.onSurface),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Sound, volume and vibration, shared by nudges, alarms and settings.
class SoundSettings extends StatelessWidget {
  const SoundSettings({super.key, required this.sound, required this.volume, this.vibrate, required this.alarm, required this.onSound, required this.onVolume, this.onVibrate});
  final String sound;
  final int volume;
  final bool? vibrate;
  final bool alarm;
  final ValueChanged<String> onSound;
  final ValueChanged<int> onVolume;
  final ValueChanged<bool>? onVibrate;

  @override
  Widget build(BuildContext context) {
    final api = ModelScope.read(context).api;
    final android = defaultTargetPlatform == TargetPlatform.android;
    void choose(String s) {
      onSound(s);
      api.preview(s, volume);
    }

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final name in alarm ? alarmSounds : nudgeSounds)
                  ChoiceChip(label: Text(soundName(name)), selected: sound == 'builtin:$name', showCheckmark: false, onSelected: (_) => choose('builtin:$name')),
                if (sound.startsWith('uri:')) ChoiceChip(label: Text(soundName(sound)), selected: true, showCheckmark: false, onSelected: (_) => choose(sound)),
                if (android)
                  ActionChip(
                    avatar: const Icon(Icons.library_music_outlined, size: 18),
                    label: const Text('From phone'),
                    onPressed: () => attempt(context, () async {
                      final picked = await api.pickSound(sound, alarm: alarm);
                      if (picked != null) onSound(picked);
                    }),
                  ),
              ],
            ),
          ),
          if (android)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.volume_up_outlined, size: 22),
                  Expanded(
                    child: Slider(
                      value: volume.toDouble(),
                      min: 5,
                      max: 100,
                      divisions: 19,
                      label: '$volume%',
                      semanticFormatterCallback: (v) => 'Volume ${v.round()} percent',
                      onChanged: (v) => onVolume(v.round()),
                      onChangeEnd: (v) => api.preview(sound, v.round()),
                    ),
                  ),
                  SizedBox(width: 48, child: Text('$volume%')),
                ],
              ),
            ),
          if (vibrate != null && android) ...[
            const Divider(indent: 16, endIndent: 16),
            SwitchListTile(title: const Text('Vibrate'), value: vibrate!, onChanged: onVibrate),
          ],
        ],
      ),
    );
  }
}

/// A labelled minutes stepper with sensible stops.
class MinutesTile extends StatelessWidget {
  const MinutesTile({super.key, required this.title, required this.minutes, required this.stops, required this.onChanged, this.subtitle});
  final String title;
  final String? subtitle;
  final int minutes;
  final List<int> stops;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Shorter',
          icon: const Icon(Icons.remove),
          onPressed: minutes <= stops.first ? null : () => onChanged(stops.lastWhere((s) => s < minutes)),
        ),
        SizedBox(width: 58, child: Text('$minutes min', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(
          tooltip: 'Longer',
          icon: const Icon(Icons.add),
          onPressed: minutes >= stops.last ? null : () => onChanged(stops.firstWhere((s) => s > minutes)),
        ),
      ],
    ),
  );
}

const windowStops = [1, 2, 3, 5, 10, 15, 20, 30, 45, 60, 90, 120];
const snoozeStops = [1, 3, 5, 9, 10, 15, 20, 30];

/// The large tappable time at the top of an editor.
class BigTime extends StatelessWidget {
  const BigTime({super.key, required this.hour, required this.minute, required this.onChanged});
  final int hour, minute;
  final void Function(int hour, int minute) onChanged;

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      button: true,
      hint: 'Change time',
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () async {
          final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: hour, minute: minute));
          if (t != null) onChanged(t.hour, t.minute);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: FittedBox(
                  child: Text(clockText(context, hour, minute), style: const TextStyle(fontSize: 60, fontWeight: FontWeight.w600, letterSpacing: -2, fontFeatures: [FontFeature.tabularFigures()])),
                ),
              ),
              const SizedBox(width: 12),
              Icon(Icons.edit_outlined, size: 20, color: Tones.of(context).muted),
            ],
          ),
        ),
      ),
    ),
  );
}
