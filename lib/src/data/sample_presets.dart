import '../model/chime_sound.dart';
import '../model/timer_preset.dart';
import '../util/ids.dart';

/// Timers added on first launch, one for each kind of rhythm Belltide is for.
List<TimerPreset> samplePresets({String Function() id = newId}) {
  TimerStep step(String label, Duration duration, ChimeSound sound) =>
      TimerStep(id: id(), label: label, duration: duration, sound: sound);

  return [
    TimerPreset.interval(
      id: id(),
      name: 'Mindful bell',
      every: const Duration(minutes: 5),
      sound: ChimeSound.bowl,
    ),
    TimerPreset(
      id: id(),
      name: 'Stretch holds',
      kind: TimerKind.sequence,
      steps: [
        step('Hold', const Duration(seconds: 10), ChimeSound.bell),
        step('Rest', const Duration(seconds: 30), ChimeSound.wood),
      ],
      rounds: 10,
      leadIn: const Duration(seconds: 5),
      startChime: true,
      finishSound: ChimeSound.rise,
    ),
    focusAndBreak(id: id),
  ];
}

/// A quiet 50-minute focus block, then a 10-minute break that opens with a
/// double bell and rings a soft tone every 30 seconds until focus resumes.
TimerPreset focusAndBreak({String Function() id = newId}) => TimerPreset(
  id: id(),
  name: 'Focus and break',
  kind: TimerKind.sequence,
  steps: [
    TimerStep(id: id(), label: 'Focus', duration: const Duration(minutes: 50), sound: ChimeSound.none),
    TimerStep(
      id: id(),
      label: 'Break',
      duration: const Duration(minutes: 10),
      sound: ChimeSound.doubleBell,
      repeatEvery: const Duration(seconds: 30),
      repeatSound: ChimeSound.soft,
    ),
  ],
  startChime: true,
  finishSound: ChimeSound.gong,
);
