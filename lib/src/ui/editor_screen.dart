import 'package:material_ui/material_ui.dart';

import '../model/chime_sound.dart';
import '../model/timer_preset.dart';
import '../state/belltide_controller.dart';
import '../state/belltide_scope.dart';
import '../state/clickup_scope.dart';
import 'clickup/task_picker_screen.dart';
import 'clickup/task_widgets.dart';
import '../util/format.dart';
import 'common.dart';
import 'duration_picker.dart';
import 'repeat_picker.dart';
import 'schedule_strip.dart';
import 'sound_picker.dart';
import 'theme.dart';

Future<void> openEditor(BuildContext context, TimerPreset preset, {bool isNew = false}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => EditorScreen(initial: preset, isNew: isNew)),
  );
}

/// Creates or edits an interval chime or a sequence.
class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.initial, this.isNew = false});

  final TimerPreset initial;
  final bool isNew;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late final TextEditingController _name = TextEditingController(text: widget.initial.name);
  late TimerPreset _draft = widget.initial;
  final Map<String, TextEditingController> _labels = {};

  static const List<ChimeSound> _stepSoundRotation = [
    ChimeSound.bell,
    ChimeSound.wood,
    ChimeSound.chime,
    ChimeSound.doubleBell,
    ChimeSound.bowl,
    ChimeSound.beep,
  ];

  static const List<Duration> _leadInChoices = [
    Duration.zero,
    Duration(seconds: 3),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  /// Whether the back button should ask before discarding; see [_onTextChanged].
  bool _shownDirty = false;

  BelltideController get _controller => BelltideScope.read(context);

  @override
  void initState() {
    super.initState();
    _name.addListener(_onTextChanged);
  }

  /// Text edits don't go through [_update], so rebuild when they first make the
  /// draft differ from the saved timer (or stop doing so).
  void _onTextChanged() {
    final dirty = _dirty;
    if (dirty != _shownDirty) setState(() => _shownDirty = dirty);
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _labels.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _labelFor(TimerStep step) => _labels.putIfAbsent(
    step.id,
    () => TextEditingController(text: step.label)..addListener(_onTextChanged),
  );

  /// The draft with the latest text from the name and step label fields.
  TimerPreset get _current => _draft.copyWith(
    name: _name.text.trim(),
    steps: [for (final s in _draft.steps) s.copyWith(label: _labels[s.id]?.text.trim() ?? s.label)],
  );

  bool get _dirty => _current != widget.initial;

  void _update(TimerPreset Function(TimerPreset p) change) => setState(() {
    _draft = change(_draft);
    _shownDirty = _dirty;
  });

  void _updateStep(int index, TimerStep Function(TimerStep s) change) => _update(
    (p) => p.copyWith(steps: [...p.steps]..[index] = change(p.steps[index])),
  );

  void _preview(ChimeSound sound) => _controller.preview(sound);

  @override
  Widget build(BuildContext context) {
    final p = _draft;
    final title = widget.isNew
        ? (p.isInterval ? 'New interval chime' : 'New sequence')
        : 'Edit timer';

    return PopScope(
      canPop: !_shownDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _confirmDiscard()) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
            if (!widget.isNew)
              IconButton(
                tooltip: 'Delete timer',
                icon: const Icon(Icons.delete_outline),
                onPressed: _delete,
              ),
          ],
        ),
        body: p.isInterval ? _intervalBody(p) : _sequenceBody(p),
        bottomNavigationBar: _SaveBar(summary: _summary(p), onSave: _save),
      ),
    );
  }

  Widget _nameField(String hint) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: TextField(
      controller: _name,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(labelText: 'Name', hintText: hint),
    ),
  );

  Widget _intervalBody(TimerPreset p) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _nameField('Mindful bell'),
        const SectionHeader('Chime'),
        ValueTile(
          icon: Icons.timer_outlined,
          title: 'Every',
          value: formatSpan(p.every),
          onTap: () async {
            final picked = await showDurationPicker(
              context,
              initial: p.every,
              title: 'Chime every',
              quickPicks: intervalQuickPicks,
            );
            if (picked != null) _updateStep(0, (s) => s.copyWith(duration: picked));
          },
        ),
        SoundTile(
          title: 'Sound',
          sound: p.intervalSound,
          allowSilent: false,
          onPreview: _preview,
          onChanged: (sound) => _update(
            (p) => p.copyWith(steps: [p.steps.first.copyWith(sound: sound)], finishSound: sound),
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.play_circle_outline),
          title: const Text('Chime when started'),
          subtitle: const Text('Ring once as soon as you turn it on'),
          value: p.startChime,
          onChanged: (v) => _update((p) => p.copyWith(startChime: v)),
        ),
        const SectionHeader('Length'),
        SwitchListTile(
          secondary: const Icon(Icons.all_inclusive),
          title: const Text('Repeat until stopped'),
          value: p.repeatsForever,
          onChanged: (v) => _update((p) => p.copyWith(rounds: v ? 0 : 12)),
        ),
        if (!p.repeatsForever)
          CountTile(
            icon: Icons.tag,
            title: 'Number of chimes',
            value: p.rounds,
            max: TimerPreset.maxRounds,
            onChanged: (v) => _update((p) => p.copyWith(rounds: v)),
          ),
        ..._clickUpSection(p),
      ],
    );
  }

  /// Link or unlink a ClickUp task. Shown once ClickUp is connected, or when the
  /// timer already has a link.
  List<Widget> _clickUpSection(TimerPreset p) {
    final clickUp = ClickUpScope.of(context);
    final link = p.task;
    if (!clickUp.connected && link == null) return const [];
    final task = link == null ? null : clickUp.linkedTask(link.taskId);
    final String subtitle;
    if (link == null) {
      subtitle = 'Log this timer\'s running time to a task';
    } else if (!clickUp.connected) {
      subtitle = 'ClickUp is disconnected, so no time is logged';
    } else if (!clickUp.logTime) {
      subtitle = 'Time logging is off in ClickUp settings';
    } else {
      subtitle = 'Time is logged when the timer pauses, stops or finishes';
    }
    return [
      const SectionHeader('ClickUp'),
      ListTile(
        leading: Icon(link == null ? Icons.add_task_rounded : Icons.task_alt_rounded),
        title: Text(link == null ? 'Link a task' : (task?.name ?? link.name)),
        subtitle: Text(subtitle),
        trailing: link == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (task != null && task.status.isNotEmpty) StatusChip(status: task.status, color: task.statusColor, dense: true),
                  IconButton(
                    tooltip: 'Unlink task',
                    icon: const Icon(Icons.link_off_rounded),
                    onPressed: () => _update((p) => p.copyWith(clearTask: true)),
                  ),
                ],
              ),
        onTap: clickUp.connected ? _pickTask : null,
      ),
    ];
  }

  Future<void> _pickTask() async {
    final task = await pickClickUpTask(context);
    if (task == null || !mounted) return;
    _update((p) => p.copyWith(task: task.toLink()));
    // Name a new, unnamed timer after its task.
    if (_name.text.trim().isEmpty) _name.text = task.name;
  }

  Widget _sequenceBody(TimerPreset p) {
    final theme = Theme.of(context);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _nameField('Stretch holds'),
              SectionHeader('Steps', trailing: '${formatSpan(p.cycle)} per round'),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: ScheduleStrip(preset: p, height: 32),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Each step has its own chimes: one as it starts, and an optional beat while it runs.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverReorderableList(
            itemCount: p.steps.length,
            onReorderItem: (from, to) => _update((p) {
              final steps = [...p.steps];
              steps.insert(to, steps.removeAt(from));
              return p.copyWith(steps: steps);
            }),
            proxyDecorator: (child, index, animation) => Material(
              elevation: 4,
              color: Colors.transparent,
              shadowColor: theme.colorScheme.shadow,
              borderRadius: BorderRadius.circular(20),
              child: child,
            ),
            itemBuilder: (context, i) {
              final step = p.steps[i];
              return _StepCard(
                key: ValueKey(step.id),
                index: i,
                step: step,
                label: _labelFor(step),
                canRemove: p.steps.length > 1,
                onPickDuration: () async {
                  final picked = await showDurationPicker(
                    context,
                    initial: step.duration,
                    title: '${_labelFor(step).text.trim().isEmpty ? 'Step' : _labelFor(step).text.trim()} length',
                  );
                  if (picked != null) _updateStep(i, (s) => s.copyWith(duration: picked));
                },
                onSoundChanged: (sound) => _updateStep(i, (s) => s.copyWith(sound: sound)),
                onPickRepeat: () async {
                  final current = _draft.steps[i].copyWith(label: _labelFor(step).text);
                  final picked = await showRepeatPicker(context, step: current, onPreview: _preview);
                  if (picked != null) {
                    _updateStep(i, (s) => s.copyWith(repeatEvery: picked.every, repeatSound: picked.sound));
                  }
                },
                onPreview: _preview,
                onRemove: () => _update((p) => p.copyWith(steps: [...p.steps]..removeAt(i))),
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: OutlinedButton.icon(
              onPressed: _addStep,
              icon: const Icon(Icons.add),
              label: const Text('Add step'),
            ),
          ),
        ),
        SliverList.list(
          children: [
            const SectionHeader('Rounds'),
            SwitchListTile(
              secondary: const Icon(Icons.all_inclusive),
              title: const Text('Repeat until stopped'),
              value: p.repeatsForever,
              onChanged: (v) => _update((p) => p.copyWith(clearNext: v, rounds: v ? 0 : 10)),
            ),
            if (!p.repeatsForever)
              CountTile(
                icon: Icons.repeat_rounded,
                title: 'Rounds',
                value: p.rounds,
                max: TimerPreset.maxRounds,
                onChanged: (v) => _update((p) => p.copyWith(rounds: v)),
              ),
            SwitchListTile(
              secondary: const Icon(Icons.pause_circle_outline),
              title: const Text('Start each next step manually'),
              subtitle: const Text('Wait between steps and rounds. Press play to start or skip to bypass.'),
              value: p.manualAdvance,
              onChanged: (v) => _update((p) => p.copyWith(manualAdvance: v)),
            ),
            if (!p.repeatsForever)
              ValueTile(
                icon: Icons.link,
                title: 'After the last round',
                value: p.nextId == null ? 'Finish' : _controller.presetById(p.nextId!)?.displayName ?? 'Missing · Finish',
                onTap: _pickNext,
              ),
            const SectionHeader('Start and finish'),
            ValueTile(
              icon: Icons.hourglass_top_rounded,
              title: 'Get ready countdown',
              value: p.leadIn == Duration.zero ? 'Off' : formatSpan(p.leadIn),
              onTap: _pickLeadIn,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.play_circle_outline),
              title: const Text('Chime when the first step starts'),
              value: p.startChime,
              onChanged: (v) => _update((p) => p.copyWith(startChime: v)),
            ),
            if (!p.repeatsForever && (p.nextId == null || _controller.presetById(p.nextId!) == null))
              SoundTile(
                title: 'Finish sound',
                sound: p.finishSound,
                onPreview: _preview,
                onChanged: (sound) => _update((p) => p.copyWith(finishSound: sound)),
              ),
            ..._clickUpSection(p),
            const SizedBox(height: 24),
          ],
        ),
      ],
    );
  }

  Future<void> _pickNext() async {
    final choices = _controller.presets.where((p) =>
      !p.isInterval && p.id != _draft.id && !_controller.following(p).any((next) => next.id == _draft.id));
    final id = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('After the last round'),
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Continue with another saved sequence. The entire run uses the first timer’s ClickUp task.'),
          ),
          ListTile(title: const Text('Finish'), onTap: () => Navigator.pop(context, '')),
          for (final p in choices)
            ListTile(title: Text(p.displayName), onTap: () => Navigator.pop(context, p.id)),
          if (choices.isEmpty) const ListTile(title: Text('Save another sequence to link it here.')),
        ],
      ),
    );
    if (mounted && id != null) _update((p) => p.copyWith(nextId: id, clearNext: id.isEmpty));
  }

  void _addStep() {
    final steps = _draft.steps;
    final last = steps.last;
    final sound = _stepSoundRotation[steps.length % _stepSoundRotation.length];
    _update(
      (p) => p.copyWith(
        steps: [
          ...p.steps,
          TimerStep(
            id: _controller.newStepId(),
            label: 'Step ${steps.length + 1}',
            duration: last.duration,
            sound: sound,
          ),
        ],
      ),
    );
  }

  Future<void> _pickLeadIn() async {
    final picked = await showModalBottomSheet<Duration>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('Get ready countdown', style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final d in _leadInChoices)
              ListTile(
                leading: Icon(
                  d == _draft.leadIn ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                ),
                title: Text(d == Duration.zero ? 'Off' : formatSpan(d)),
                onTap: () => Navigator.pop(context, d),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked != null) _update((p) => p.copyWith(leadIn: picked));
  }

  String _summary(TimerPreset p) {
    if (p.isInterval) {
      return p.repeatsForever
          ? 'Rings every ${formatSpan(p.every)} until you stop it'
          : '${p.rounds} ${p.rounds == 1 ? 'chime' : 'chimes'} · ${formatSpan(p.total!)} total';
    }
    if (p.repeatsForever) return '${formatSpan(p.cycle)} per round · repeats until stopped';
    return presetDetail(p);
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your changes to this timer will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep editing')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
        ],
      ),
    );
    return discard ?? false;
  }

  Future<void> _save() async {
    final preset = _current;
    final messenger = ScaffoldMessenger.of(context);
    final error = preset.validate();
    if (error != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    final controller = _controller;
    final navigator = Navigator.of(context);
    final wasRunning = controller.isOn(preset.id);
    final changed = preset != widget.initial;
    await controller.savePreset(preset);
    if (!mounted) return;
    // Navigator.pop is not blocked by PopScope, so no discard prompt appears.
    navigator.pop();
    if (wasRunning && changed) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: actionSnackBarDuration,
            persist: false,
            content: Text('Saved. ${preset.displayName} keeps its old pattern until restarted.'),
            action: SnackBarAction(label: 'Restart', onPressed: () => controller.start(preset)),
          ),
        );
    }
  }

  Future<void> _delete() async {
    final preset = widget.initial;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${preset.displayName}?'),
        content: const Text('If it is running, it stops.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final controller = _controller;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final index = await controller.deletePreset(preset.id);
    if (!mounted) return;
    navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: actionSnackBarDuration,
          persist: false,
          content: Text('Deleted ${preset.displayName}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => controller.restorePreset(preset, index),
          ),
        ),
      );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    super.key,
    required this.index,
    required this.step,
    required this.label,
    required this.canRemove,
    required this.onPickDuration,
    required this.onSoundChanged,
    required this.onPickRepeat,
    required this.onPreview,
    required this.onRemove,
  });

  final int index;
  final TimerStep step;
  final TextEditingController label;
  final bool canRemove;
  final VoidCallback onPickDuration;
  final ValueChanged<ChimeSound> onSoundChanged;
  final VoidCallback onPickRepeat;
  final ValueChanged<ChimeSound> onPreview;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // A gap as long as the step never rings; the chip says so before Save does.
    final repeatTooLong = step.repeats && step.repeatCount == 0;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Semantics(
                    label: 'Reorder step ${index + 1}',
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.drag_indicator),
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: label,
                    textCapitalization: TextCapitalization.sentences,
                    style: theme.textTheme.titleMedium,
                    decoration: InputDecoration(
                      hintText: 'Step ${index + 1} name',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.timer_outlined, size: 18),
                  label: Text(formatSpan(step.duration)),
                  tooltip: 'Change length',
                  onPressed: onPickDuration,
                ),
                if (canRemove)
                  IconButton(
                    tooltip: 'Remove step',
                    icon: const Icon(Icons.close),
                    onPressed: onRemove,
                  )
                else
                  const SizedBox(width: 12),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 48, right: 12),
              child: Table(
                columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  _row(
                    context,
                    'At start',
                    ActionChip(
                      avatar: Icon(
                        step.sound.isSilent ? Icons.volume_off_outlined : Icons.music_note_outlined,
                        size: 18,
                      ),
                      label: Text(step.sound.label),
                      tooltip: 'Change sound',
                      onPressed: () async {
                        final picked = await showSoundPickerFor(context, step.sound, onPreview);
                        if (picked != null) onSoundChanged(picked);
                      },
                    ),
                  ),
                  _row(
                    context,
                    'During',
                    ActionChip(
                      avatar: Icon(
                        repeatTooLong
                            ? Icons.error_outline_rounded
                            : step.repeats
                            ? Icons.notifications_active_outlined
                            : Icons.notifications_off_outlined,
                        size: 18,
                        color: repeatTooLong ? scheme.error : null,
                      ),
                      label: Text(
                        repeatTooLong ? 'Gap longer than step' : formatStepRepeat(step),
                        overflow: TextOverflow.ellipsis,
                      ),
                      tooltip: 'Chimes while this step runs',
                      onPressed: onPickRepeat,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  TableRow _row(BuildContext context, String title, Widget chip) {
    final theme = Theme.of(context);
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: chip,
        ),
      ],
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.summary, required this.onSave});

  final String summary;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  summary,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: onSave,
                icon: const Icon(Icons.check),
                label: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
