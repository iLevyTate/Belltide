import 'package:material_ui/material_ui.dart';

import '../model/chime_sound.dart';
import '../model/timer_preset.dart';
import '../util/format.dart';
import 'duration_picker.dart';
import 'sound_picker.dart';

/// Common gaps between chimes inside a step.
const List<Duration> repeatQuickPicks = [
  Duration(seconds: 10),
  Duration(seconds: 15),
  Duration(seconds: 30),
  Duration(minutes: 1),
  Duration(minutes: 2),
  Duration(minutes: 5),
  Duration(minutes: 10),
];

/// What a step does between its start and the next step.
typedef StepRepeat = ({Duration every, ChimeSound sound});

/// Lets the user choose whether [step] rings while it runs, how often, and with
/// which sound. Returns null when the sheet is dismissed; a zero [StepRepeat.every]
/// keeps the step quiet.
Future<StepRepeat?> showRepeatPicker(
  BuildContext context, {
  required TimerStep step,
  required ValueChanged<ChimeSound> onPreview,
}) {
  return showModalBottomSheet<StepRepeat>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _RepeatSheet(step: step, onPreview: onPreview),
  );
}

class _RepeatSheet extends StatefulWidget {
  const _RepeatSheet({required this.step, required this.onPreview});

  final TimerStep step;
  final ValueChanged<ChimeSound> onPreview;

  @override
  State<_RepeatSheet> createState() => _RepeatSheetState();
}

class _RepeatSheetState extends State<_RepeatSheet> {
  late Duration _every = widget.step.repeatEvery;
  late ChimeSound _sound = widget.step.repeatSound.isSilent ? ChimeSound.bell : widget.step.repeatSound;

  TimerStep get _preview => widget.step.copyWith(repeatEvery: _every, repeatSound: _sound);

  bool get _quiet => _every == Duration.zero;

  /// A ringing gap that is too long to ever sound inside the step.
  bool get _tooLong => !_quiet && _preview.repeatCount == 0;

  /// The gaps that fit inside the step, plus the current one if it is custom.
  List<Duration> get _choices {
    final fits = repeatQuickPicks.where((d) => d < widget.step.duration).toList();
    if (!_quiet && !fits.contains(_every)) fits.add(_every);
    return fits..sort();
  }

  Future<void> _custom() async {
    final picked = await showDurationPicker(
      context,
      initial: _quiet ? const Duration(seconds: 30) : _every,
      title: 'Ring every',
      quickPicks: repeatQuickPicks,
    );
    if (picked != null && mounted) setState(() => _every = picked);
  }

  Future<void> _pickSound() async {
    final picked = await showSoundPicker(
      context,
      current: _sound,
      allowSilent: false,
      onPreview: widget.onPreview,
    );
    if (picked != null && mounted) setState(() => _sound = picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final step = widget.step;
    final name = step.displayLabel;
    final count = _preview.repeatCount;

    final String note;
    if (_quiet) {
      note = '$name stays quiet until the next step starts.';
    } else if (_tooLong) {
      note = '$name is only ${formatSpan(step.duration)} long, so this would never ring. Pick a shorter gap.';
    } else {
      note = 'Rings $count ${count == 1 ? 'time' : 'times'} during each ${formatSpan(step.duration)} $name.';
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('During $name', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Ring on a steady beat while this step runs, or keep it quiet.',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.notifications_off_outlined, size: 18),
                label: const Text('Quiet'),
                selected: _quiet,
                onSelected: (_) => setState(() => _every = Duration.zero),
              ),
              for (final d in _choices)
                ChoiceChip(
                  label: Text('Every ${formatSpan(d)}'),
                  selected: d == _every,
                  onSelected: (_) => setState(() => _every = d),
                ),
              ActionChip(
                avatar: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('Custom'),
                tooltip: 'Choose any gap',
                onPressed: _custom,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(
                _tooLong ? Icons.error_outline_rounded : Icons.info_outline_rounded,
                size: 18,
                color: _tooLong ? scheme.error : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  note,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: _tooLong ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _quiet
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.music_note_outlined),
                      title: const Text('Sound while running'),
                      subtitle: Text(_sound.label),
                      trailing: IconButton(
                        tooltip: 'Play ${_sound.label}',
                        icon: Icon(Icons.play_circle_outline, color: scheme.primary),
                        onPressed: () => widget.onPreview(_sound),
                      ),
                      onTap: _pickSound,
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _tooLong ? null : () => Navigator.pop(context, (every: _every, sound: _sound)),
                child: const Text('Set'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
