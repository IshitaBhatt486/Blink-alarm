import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String? _only;

  @override
  Widget build(BuildContext context) {
    final model = ModelScope.of(context);
    final all = model.history;
    final shown = _only == null ? all : all.where((s) => s.state == _only).toList();
    int count(String s) => all.where((e) => e.state == s).length;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: const Padding(padding: EdgeInsets.only(left: 4), child: Text('History')),
        actions: [
          if (all.isNotEmpty)
            TextButton(
              onPressed: () async {
                final ok = await confirm(context, title: 'Clear your history?', body: "This can't be undone. Results whose alarms are still in force are kept.", action: 'Clear history', keep: 'Keep it');
                if (ok && context.mounted && await attempt(context, model.api.clearHistory)) await model.refresh();
              },
              child: const Text('Clear'),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: all.isEmpty
          ? const _Note("Once a nudge has gone off, you'll see here whether you replied and which alarms it set.")
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (label, state) in [('All ${all.length}', null), ('Awake ${count('ACCEPTED')}', 'ACCEPTED'), ('No reply ${count('MISSED')}', 'MISSED')])
                      ChoiceChip(label: Text(label), selected: _only == state, showCheckmark: false, onSelected: (_) => setState(() => _only = state)),
                  ],
                ),
                const SizedBox(height: 12),
                for (final n in model.state.nudges)
                  if (Suggestion.of(n, all) case final s?) _Better(s),
                if (shown.isEmpty) const _Note('No results of this kind yet.'),
                for (final s in shown) _Entry(s),
              ],
            ),
    );
  }
}

class _Better extends StatelessWidget {
  const _Better(this.s);
  final Suggestion s;

  @override
  Widget build(BuildContext context) {
    final time = clockText(context, s.better.hour, s.better.minute);
    final later = s.awake * 2 > s.nights;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        color: Tones.of(context).awakeSoft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Move "${s.nudge.name}" to $time?', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('You were awake ${s.awake} of ${s.nights} times. ${later ? 'A later' : 'An earlier'} nudge would tell it more about your night.'),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => attempt(context, () => ModelScope.read(context).api.save(s.better)), child: Text('Move to $time')),
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
    child: Text(text, style: TextStyle(fontSize: 17, height: 1.4, color: Tones.of(context).muted)),
  );
}

class _Entry extends StatelessWidget {
  const _Entry(this.session);
  final Session session;

  @override
  Widget build(BuildContext context) {
    final tones = Tones.of(context);
    final s = session;
    String at(DateTime t) => clockText(context, t.hour, t.minute);
    final (title, open, ink) = switch (s.state) {
      'ACCEPTED' => ('Awake, replied at ${at(s.resolvedAt!)}', 1.0, tones.awake),
      'MISSED' => (s.shown ? 'No reply by ${at(s.deadline)}' : 'Phone was off, counted as no reply', 0.0, tones.asleep),
      'PENDING' => ('Waiting for your reply', 0.6, tones.awake),
      _ => ('Cancelled', 0.0, tones.muted),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(padding: const EdgeInsets.only(top: 3), child: Eyes(openness: open, size: 18)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium!.copyWith(color: ink)),
                    Text('${s.name} · ${momentText(context, s.scheduledAt)}', style: Theme.of(context).textTheme.bodySmall),
                    if (s.rings.isNotEmpty) const SizedBox(height: 10),
                    for (final r in s.rings)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('${momentText(context, r.at)}${r.label.isEmpty ? '' : ' · ${r.label}'}: ${_ringText(r.state)}'),
                      ),
                    if (s.rings.isEmpty && (s.state == 'ACCEPTED' || s.state == 'MISSED')) Text('No alarms rang', style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _ringText(String state) => switch (state) {
    'SCHEDULED' => 'set',
    'SNOOZED' => 'snoozed',
    'RINGING' => 'ringing',
    'DISMISSED' => 'dismissed',
    'UNANSWERED' => 'rang, not answered',
    'SKIPPED' => 'missed, phone was off',
    _ => 'cancelled',
  };
}
