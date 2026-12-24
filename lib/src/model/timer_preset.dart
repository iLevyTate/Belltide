import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'chime_sound.dart';
import 'task_link.dart';

/// How a timer is presented and edited. Both kinds run on the same engine:
/// an interval timer is a sequence with a single step.
enum TimerKind {
  interval,
  sequence;

  static TimerKind fromName(Object? name) =>
      name == 'interval' ? TimerKind.interval : TimerKind.sequence;
}

/// One step of a sequence, such as "Hold" for 10 seconds with a bell.
///
/// Each step sets its own chimes: [sound] when it starts, and optionally
/// [repeatSound] every [repeatEvery] while it runs. A "Focus" step can stay
/// silent while a "Break" step rings every 30 seconds.
@immutable
class TimerStep {
  const TimerStep({
    required this.id,
    required this.label,
    required this.duration,
    required this.sound,
    this.repeatEvery = Duration.zero,
    this.repeatSound = ChimeSound.bell,
  });

  /// The shortest gap between chimes inside a step.
  static const Duration minRepeat = Duration(seconds: 1);

  /// Stable id so the editor can keep track of steps while they are reordered.
  final String id;
  final String label;
  final Duration duration;

  /// Plays when this step starts.
  final ChimeSound sound;

  /// Gap between chimes while the step runs. [Duration.zero] keeps the step
  /// quiet between its start and the next step.
  final Duration repeatEvery;

  /// Plays every [repeatEvery] while the step runs. Kept when ringing is
  /// turned off, so turning it back on restores the sound.
  final ChimeSound repeatSound;

  /// Whether the step rings while it runs, not just when it starts.
  bool get repeats => repeatEvery > Duration.zero;

  /// How many chimes play inside one pass of the step. A chime that would land
  /// on the step's end is left out, since the next step's sound plays there.
  int get repeatCount {
    if (!repeats) return 0;
    return (duration.inMilliseconds - 1) ~/ repeatEvery.inMilliseconds;
  }

  /// A label to show when the user left the step name blank.
  String get displayLabel => label.trim().isEmpty ? 'Step' : label.trim();

  TimerStep copyWith({
    String? label,
    Duration? duration,
    ChimeSound? sound,
    Duration? repeatEvery,
    ChimeSound? repeatSound,
  }) {
    return TimerStep(
      id: id,
      label: label ?? this.label,
      duration: duration ?? this.duration,
      sound: sound ?? this.sound,
      repeatEvery: repeatEvery ?? this.repeatEvery,
      repeatSound: repeatSound ?? this.repeatSound,
    );
  }

  /// The same step under a new id, for a copy of a timer.
  TimerStep withId(String newId) => TimerStep(
    id: newId,
    label: label,
    duration: duration,
    sound: sound,
    repeatEvery: repeatEvery,
    repeatSound: repeatSound,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'durationMs': duration.inMilliseconds,
    'sound': sound.id,
    if (repeats) 'repeatEveryMs': repeatEvery.inMilliseconds,
    if (repeats) 'repeatSound': repeatSound.id,
  };

  factory TimerStep.fromJson(Map<String, Object?> json) {
    return TimerStep(
      id: json['id'] as String? ?? '',
      label: json['label'] as String? ?? '',
      duration: Duration(milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0),
      sound: ChimeSound.fromId(json['sound']),
      repeatEvery: Duration(milliseconds: (json['repeatEveryMs'] as num?)?.toInt() ?? 0),
      repeatSound: ChimeSound.fromId(json['repeatSound']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TimerStep &&
      other.id == id &&
      other.label == label &&
      other.duration == duration &&
      other.sound == sound &&
      other.repeatEvery == repeatEvery &&
      other.repeatSound == repeatSound;

  @override
  int get hashCode => Object.hash(id, label, duration, sound, repeatEvery, repeatSound);
}

/// A saved timer: an interval chime or a multi-step sequence.
@immutable
class TimerPreset {
  const TimerPreset({
    required this.id,
    required this.name,
    required this.kind,
    required this.steps,
    this.rounds = 0,
    this.leadIn = Duration.zero,
    this.startChime = false,
    this.finishSound = ChimeSound.none,
    this.manualAdvance = false,
    this.nextId,
    this.task,
  });

  /// An interval chime: [sound] every [every], forever or for [chimes] chimes.
  factory TimerPreset.interval({
    required String id,
    required String name,
    required Duration every,
    required ChimeSound sound,
    int chimes = 0,
    bool startChime = false,
  }) {
    return TimerPreset(
      id: id,
      name: name,
      kind: TimerKind.interval,
      steps: [TimerStep(id: '$id-interval', label: 'Interval', duration: every, sound: sound)],
      rounds: chimes,
      startChime: startChime,
      finishSound: sound,
    );
  }

  static const int maxRounds = 999;
  static const Duration minStep = Duration(seconds: 1);
  static const Duration maxStep = Duration(hours: 24);

  final String id;
  final String name;
  final TimerKind kind;
  final List<TimerStep> steps;

  /// How many times the steps run. 0 repeats until stopped. For an interval
  /// timer this is the number of chimes.
  final int rounds;

  /// A "get ready" countdown before the first step.
  final Duration leadIn;

  /// Whether the first step's sound plays as the first step starts.
  final bool startChime;

  /// Plays when the last round ends. Unused when the timer repeats forever.
  final ChimeSound finishSound;

  /// The ClickUp task this timer logs time to, if any.
  final TaskLink? task;
  final bool manualAdvance;
  final String? nextId;

  bool get isInterval => kind == TimerKind.interval;
  bool get repeatsForever => rounds == 0;

  /// The interval length of an interval timer.
  Duration get every => steps.first.duration;

  /// The sound of an interval timer.
  ChimeSound get intervalSound => steps.first.sound;

  /// Length of one pass through the steps.
  Duration get cycle => steps.fold(Duration.zero, (sum, s) => sum + s.duration);

  /// Total running time, or null when the timer repeats until stopped.
  Duration? get total => repeatsForever ? null : leadIn + cycle * rounds;

  /// A name to show when the user left the name blank.
  String get displayName => name.trim().isEmpty ? 'Untitled timer' : name.trim();

  /// Returns a problem to show the user, or null when the timer can run.
  String? validate() {
    if (steps.isEmpty) return 'Add at least one step.';
    for (final step in steps) {
      if (step.duration < minStep) return 'Each step needs to be at least 1 second long.';
      if (step.duration > maxStep) return 'Steps can be at most 24 hours long.';
      if (isInterval || !step.repeats) continue;
      if (step.repeatEvery < TimerStep.minRepeat) {
        return 'Chimes during a step need to be at least 1 second apart.';
      }
      if (step.repeatCount == 0) {
        return '${step.displayLabel} would never ring during the step. '
            'Make the gap between its chimes shorter than the step.';
      }
    }
    if (rounds < 0 || rounds > maxRounds) return 'Rounds must be between 1 and $maxRounds.';
    return null;
  }

  TimerPreset copyWith({
    String? id,
    String? name,
    TimerKind? kind,
    List<TimerStep>? steps,
    int? rounds,
    Duration? leadIn,
    bool? startChime,
    ChimeSound? finishSound,
    TaskLink? task,
    bool? manualAdvance,
    String? nextId,
    bool clearNext = false,
    bool clearTask = false,
  }) {
    return TimerPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      steps: steps ?? this.steps,
      rounds: rounds ?? this.rounds,
      leadIn: leadIn ?? this.leadIn,
      startChime: startChime ?? this.startChime,
      finishSound: finishSound ?? this.finishSound,
      manualAdvance: manualAdvance ?? this.manualAdvance,
      nextId: clearNext ? null : nextId ?? this.nextId,
      task: clearTask ? null : (task ?? this.task),
    );
  }

  /// The configuration the Android timer service runs (see EngineJson.kt).
  Map<String, Object?> toEngineJson() {
    final interval = isInterval;
    return {
      if (!interval && manualAdvance) 'manualAdvance': true,
      'id': id,
      'name': displayName,
      'kind': kind.name,
      'steps': [
        for (final step in interval ? steps.take(1) : steps)
          {
            'label': step.displayLabel,
            'durationMs': step.duration.inMilliseconds,
            'sound': step.sound.id,
            // An interval timer is its own repeating chime.
            if (!interval && step.repeats) 'repeatEveryMs': step.repeatEvery.inMilliseconds,
            if (!interval && step.repeats) 'repeatSound': step.repeatSound.id,
          },
      ],
      'rounds': rounds,
      'leadInMs': interval ? 0 : leadIn.inMilliseconds,
      'startChime': startChime,
      // An interval timer ends on its own chime.
      'finishSound': interval ? intervalSound.id : finishSound.id,
      if (task case final link?) 'task': {'id': link.taskId, 'teamId': link.teamId, 'name': link.name},
    };
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'steps': [for (final step in steps) step.toJson()],
    'rounds': rounds,
    'leadInMs': leadIn.inMilliseconds,
    'startChime': startChime,
    'finishSound': finishSound.id,
    if (manualAdvance) 'manualAdvance': true,
    if (nextId != null) 'nextId': nextId,
    if (task != null) 'task': task!.toJson(),
  };

  factory TimerPreset.fromJson(Map<String, Object?> json) {
    final steps = (json['steps'] as List<Object?>? ?? const [])
        .whereType<Map<String, Object?>>()
        .map(TimerStep.fromJson)
        .toList(growable: false);
    return TimerPreset(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      kind: TimerKind.fromName(json['kind']),
      steps: steps,
      rounds: (json['rounds'] as num?)?.toInt() ?? 0,
      leadIn: Duration(milliseconds: (json['leadInMs'] as num?)?.toInt() ?? 0),
      startChime: json['startChime'] as bool? ?? false,
      finishSound: ChimeSound.fromId(json['finishSound'], fallback: ChimeSound.none),
      manualAdvance: json['manualAdvance'] == true,
      nextId: json['nextId'] as String?,
      task: TaskLink.fromJson(json['task']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TimerPreset && jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}
