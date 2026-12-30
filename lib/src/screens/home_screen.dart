import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'nudge_editor.dart';

void openEditor(BuildContext c, {Nudge? nudge}) =>
    Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => NudgeEditor(existing: nudge)));

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.openSettings});
  final VoidCallback openSettings;

  @override
  Widget build(BuildContext context) {
    final model = ModelScope.of(context);
    final s = model.state;
    final ringing = s.rings.where((r) => r.ringing).toList();
    final upcoming = s.rings.where((r) => !r.ringing).toList();
    final next = s.nudges.where((n) => n.enabled && n.nextFire != null).map((n) => n.nextFire!).fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    final critical = model.problems.where((p) => p.critical).toList();
    final alert = ringing.isNotEmpty || s.pending.isNotEmpty;
    final headline = ringing.isNotEmpty
        ? 'Time to get up'
        : s.pending.isNotEmpty
        ? 'Still awake?'
        : next != null
        ? 'Next nudge\n${momentText(context, next)}'
        : s.nudges.isEmpty
        ? 'Still up?'
        : 'No nudges coming up';

    return Scaffold(
      floatingActionButton: s.nudges.isEmpty || alert
          ? null
          : FloatingActionButton.extended(onPressed: () => openEditor(context), icon: const Icon(Icons.add), label: const Text('New nudge')),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 112),
          children: [
            Align(alignment: Alignment.centerLeft, child: Eyes(openness: alert ? 1 : 0.55, size: 40, blink: true)),
            const SizedBox(height: 18),
            Semantics(liveRegion: true, header: true, child: Text(headline, style: Theme.of(context).textTheme.headlineMedium)),
            const SizedBox(height: 20),
            if (critical.isNotEmpty) _Warning(critical, openSettings),
            if (alert && s.nudges.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(onPressed: () => openEditor(context), icon: const Icon(Icons.add), label: const Text('New nudge')),
              ),
            if (s.nudges.isEmpty) const _Empty() else for (final n in s.nudges) NudgeCard(n),
            if (upcoming.isNotEmpty) ...[
              const SectionTitle('Alarms set'),
              Card(
                child: Column(
                  children: [
                    for (final (i, r) in upcoming.indexed) ...[
                      if (i > 0) const Divider(indent: 16, endIndent: 16),
                      _UpcomingAlarm(r, s.nudges.where((n) => n.id == r.nudgeId).firstOrNull?.name),
                    ],
                  ],
                ),
              ),
            ],
          ],
              ),
            ),
            // At the bottom, where a thumb reaches with one hand.
            if (alert)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Column(
                    children: [
                      for (final r in ringing) RingingCard(r),
                      for (final p in s.pending) PendingCard(key: ValueKey(p.id), session: p),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Large enough to hit half asleep.
final _big = ButtonStyle(
  minimumSize: const WidgetStatePropertyAll(Size.fromHeight(72)),
  textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Figtree', fontSize: 20, fontWeight: FontWeight.w600)),
);

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        "At a time you choose, one quiet sound asks if you're still up. Your reply, or your silence, decides which alarms ring.",
        style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Tones.of(context).muted, fontSize: 17),
      ),
      const SizedBox(height: 24),
      FilledButton.icon(onPressed: () => openEditor(context), icon: const Icon(Icons.add), label: const Text('Create a nudge')),
    ],
  );
}

class _Warning extends StatelessWidget {
  const _Warning(this.problems, this.openSettings);
  final List<Problem> problems;
  final VoidCallback openSettings;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        color: s.errorContainer,
        child: ListTile(
          onTap: openSettings,
          iconColor: s.onErrorContainer,
          textColor: s.onErrorContainer,
          leading: const Icon(Icons.warning_amber_rounded),
          title: Text(problems.first.title),
          subtitle: Text(problems.length == 1 ? problems.first.effect : '${problems.first.effect} ${problems.length - 1} more to fix.', style: TextStyle(color: s.onErrorContainer)),
          trailing: const Icon(Icons.chevron_right),
        ),
      ),
    );
  }
}

class RingingCard extends StatelessWidget {
  const RingingCard(this.ring, {super.key});
  final Ring ring;

  @override
  Widget build(BuildContext context) {
    final api = ModelScope.read(context).api;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        color: Tones.of(context).awakeSoft,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(ring.label.isEmpty ? 'Alarm ringing' : '${ring.label} is ringing', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              if (ring.snooze) ...[
                OutlinedButton(style: _big, onPressed: () => attempt(context, () => api.snooze(ring.id)), child: const Text('Snooze')),
                const SizedBox(height: 12),
              ],
              FilledButton(style: _big, onPressed: () => attempt(context, () => api.dismiss(ring.id)), child: const Text('Dismiss')),
            ],
          ),
        ),
      ),
    );
  }
}

/// A nudge waiting for an answer, counting down its response window.
class PendingCard extends StatefulWidget {
  const PendingCard({super.key, required this.session});
  final Session session;
  @override
  State<PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends State<PendingCard> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.session.deadline.difference(DateTime.now());
    final seconds = left.isNegative ? 0 : left.inSeconds;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        color: Tones.of(context).awakeSoft,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.session.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 2),
              Text('${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')} left to reply'),
              const SizedBox(height: 16),
              FilledButton(
                style: _big,
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  attempt(context, () => ModelScope.read(context).api.accept(widget.session.id));
                },
                child: const Text("I'm awake"),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NudgeCard extends StatelessWidget {
  const NudgeCard(this.nudge, {super.key});
  final Nudge nudge;

  Future<void> _delete(BuildContext context) async {
    final model = ModelScope.read(context);
    final live = model.state.rings.where((r) => r.nudgeId == nudge.id).length;
    final ok = await confirm(
      context,
      title: 'Delete "${nudge.name}"?',
      body: live == 0 ? 'Its settings are removed. Past results stay in your history.' : 'This also cancels ${live == 1 ? 'the alarm' : 'the $live alarms'} it has set. Past results stay in your history.',
      action: 'Delete nudge',
      keep: 'Keep it',
    );
    if (ok && context.mounted) await attempt(context, () => model.api.delete(nudge.id));
  }

  @override
  Widget build(BuildContext context) {
    final model = ModelScope.read(context);
    final text = Theme.of(context).textTheme;
    final tones = Tones.of(context);
    final done = nudge.enabled && nudge.nextFire == null;
    final date = nudge.date == null ? null : DateTime.parse(nudge.date!);
    final when = date == null ? daysText(nudge.days) : MaterialLocalizations.of(context).formatMediumDate(date);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: InkWell(
          onTap: () => openEditor(context, nudge: nudge),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(nudge.name, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    NamedSwitch(
                      name: nudge.name,
                      value: nudge.enabled,
                      onChanged: (on) => attempt(context, () => model.api.setEnabled(nudge.id, on)),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'More for ${nudge.name}',
                      onSelected: (v) => v == 'delete' ? _delete(context) : attempt(context, () => model.api.save(nudge.duplicate())),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                  ],
                ),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: nudge.enabled ? 1 : 0.55,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(clockText(context, nudge.hour, nudge.minute), style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w600, letterSpacing: -1.2, height: 1.1)),
                      Text(
                        !nudge.enabled
                            ? 'Paused · $when'
                            : done
                            ? 'Finished · $when'
                            : when,
                        style: text.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _Outcome('Awake', nudge.accepted, tones.awake, tones.awakeSoft, 1),
                          _Outcome('No reply', nudge.missed, tones.asleep, tones.asleepSoft, 0),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Outcome extends StatelessWidget {
  const _Outcome(this.label, this.alarms, this.ink, this.fill, this.openness);
  final String label;
  final List<AlarmSpec> alarms;
  final Color ink, fill;
  final double openness;

  @override
  Widget build(BuildContext context) {
    final on = alarms.where((a) => a.enabled).toList();
    final first = on.isEmpty ? 'no alarms' : clockText(context, on.first.hour, on.first.minute);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Eyes(openness: openness, size: 12),
          const SizedBox(width: 8),
          Flexible(
            child: Text('$label: $first${on.length > 1 ? ' +${on.length - 1}' : ''}', style: TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 14)),
          ),
        ],
      ),
    );
  }
}

class _UpcomingAlarm extends StatelessWidget {
  const _UpcomingAlarm(this.ring, this.nudgeName);
  final Ring ring;
  final String? nudgeName;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
    title: Text(momentText(context, ring.at), style: Theme.of(context).textTheme.titleMedium),
    subtitle: Text([
      if (ring.state == 'SNOOZED') 'Snoozed',
      if (ring.label.isNotEmpty) ring.label,
      nudgeName ?? 'Test alarm',
    ].join(' · ')),
    trailing: TextButton(
      onPressed: () => attempt(context, () => ModelScope.read(context).api.skip(ring.id)),
      child: Text(ring.repeats && ring.state == 'SCHEDULED' ? 'Skip once' : 'Cancel'),
    ),
  );
}
