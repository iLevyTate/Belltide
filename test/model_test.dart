import 'dart:convert';
import 'dart:io';

import 'package:belltide/src/data/sample_presets.dart';
import 'package:belltide/src/model/app_settings.dart';
import 'package:belltide/src/model/audio_status.dart';
import 'package:belltide/src/model/chime_sound.dart';
import 'package:belltide/src/model/running_timer.dart';
import 'package:belltide/src/model/task_link.dart';
import 'package:belltide/src/model/timer_preset.dart';
import 'package:flutter_test/flutter_test.dart';

TimerPreset stretchHolds() => const TimerPreset(
  id: 'stretch-holds',
  name: 'Stretch holds',
  kind: TimerKind.sequence,
  steps: [
    TimerStep(id: 's1', label: 'Hold', duration: Duration(seconds: 10), sound: ChimeSound.bell),
    TimerStep(id: 's2', label: 'Rest', duration: Duration(seconds: 30), sound: ChimeSound.wood),
  ],
  rounds: 10,
  leadIn: Duration(seconds: 5),
  startChime: true,
  finishSound: ChimeSound.rise,
);

void main() {
  group('ChimeSound', () {
    test('looks sounds up by id with a fallback', () {
      expect(ChimeSound.fromId('double'), ChimeSound.doubleBell);
      expect(ChimeSound.fromId('nope'), ChimeSound.bell);
      expect(ChimeSound.fromId(null, fallback: ChimeSound.none), ChimeSound.none);
    });

    test('audible list excludes silence', () {
      expect(ChimeSound.audible, isNot(contains(ChimeSound.none)));
      expect(ChimeSound.audible, hasLength(ChimeSound.values.length - 1));
    });

    test('every audible sound has a file, and every file has a sound', () {
      final files = Directory('android/app/src/main/res/raw')
          .listSync()
          .map((f) => f.uri.pathSegments.last)
          .where((name) => name.startsWith('chime_') && name.endsWith('.ogg'))
          .map((name) => name.substring('chime_'.length, name.length - '.ogg'.length))
          .toSet();
      expect(ChimeSound.audible.map((s) => s.id).toSet(), files);
    });

    test('every audible sound is in exactly one picker group', () {
      final grouped = [for (final group in ChimeGroup.values) ...ChimeSound.inGroup(group)];
      expect(grouped, ChimeSound.audible);
      expect(ChimeSound.none.group, isNull);
      for (final group in ChimeGroup.values) {
        expect(ChimeSound.inGroup(group), isNotEmpty, reason: group.label);
      }
    });

    test('ids and labels are unique, and ids from v0.1 still resolve', () {
      expect(ChimeSound.values.map((s) => s.id).toSet(), hasLength(ChimeSound.values.length));
      expect(ChimeSound.values.map((s) => s.label).toSet(), hasLength(ChimeSound.values.length));
      for (final id in ['bell', 'double', 'rise', 'bowl', 'gong', 'chime', 'wood', 'beep', 'none']) {
        expect(ChimeSound.fromId(id).id, id);
      }
    });
  });

  group('TimerPreset', () {
    test('computes cycle and total including the lead-in', () {
      final p = stretchHolds();
      expect(p.cycle, const Duration(seconds: 40));
      expect(p.total, const Duration(seconds: 405));
      expect(p.copyWith(rounds: 0).total, isNull);
    });

    test('round-trips through JSON', () {
      final p = stretchHolds();
      final decoded = TimerPreset.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>);
      expect(decoded, p);
      expect(decoded.steps[1].sound, ChimeSound.wood);
    });

    test('engine JSON matches the shared wire-format fixture', () {
      final fixture = jsonDecode(File('test/fixtures/engine_config.json').readAsStringSync());
      expect(jsonDecode(jsonEncode(stretchHolds().toEngineJson())), fixture);
    });

    test('a linked task is sent to the engine as in the shared fixture', () {
      final linked = stretchHolds().copyWith(
        id: 'knee-rehab',
        name: 'Knee rehab',
        task: const TaskLink(
          taskId: '86b1x2y3z',
          teamId: '9001',
          name: 'Knee rehab',
          url: 'https://app.clickup.com/t/86b1x2y3z',
        ),
      );
      final fixture = jsonDecode(File('test/fixtures/engine_config_task.json').readAsStringSync());
      expect(jsonDecode(jsonEncode(linked.toEngineJson())), fixture);
    });

    test('task links round-trip and can be cleared', () {
      final linked = stretchHolds().copyWith(
        task: const TaskLink(taskId: 't1', teamId: '9', name: 'Task', customId: 'DEV-1'),
      );
      final decoded = TimerPreset.fromJson(jsonDecode(jsonEncode(linked.toJson())) as Map<String, Object?>);
      expect(decoded.task, linked.task);
      expect(decoded, linked);
      expect(linked.copyWith(clearTask: true).task, isNull);
      expect(linked.copyWith(name: 'x').task, linked.task);
      expect(TaskLink.fromJson({'taskId': '', 'teamId': '1'}), isNull);
    });

    test('interval engine JSON finishes on its own chime and ignores lead-in', () {
      final p = TimerPreset.interval(
        id: 'i',
        name: 'Bell',
        every: const Duration(minutes: 5),
        sound: ChimeSound.bowl,
        chimes: 12,
      ).copyWith(leadIn: const Duration(seconds: 10), finishSound: ChimeSound.gong);
      final json = p.toEngineJson();
      expect(json['kind'], 'interval');
      expect(json['finishSound'], 'bowl');
      expect(json['leadInMs'], 0);
      expect(json['rounds'], 12);
      expect((json['steps'] as List).single, {'label': 'Interval', 'durationMs': 300000, 'sound': 'bowl'});
    });

    test('engine JSON fills in blank names and labels', () {
      final p = stretchHolds().copyWith(
        name: '  ',
        steps: [stretchHolds().steps.first.copyWith(label: '')],
      );
      final json = p.toEngineJson();
      expect(json['name'], 'Untitled timer');
      expect((json['steps'] as List).single['label'], 'Step');
    });

    test('validates step lengths and rounds', () {
      expect(stretchHolds().validate(), isNull);
      expect(stretchHolds().copyWith(steps: []).validate(), isNotNull);
      final tooShort = stretchHolds().copyWith(
        steps: [stretchHolds().steps.first.copyWith(duration: const Duration(milliseconds: 500))],
      );
      expect(tooShort.validate(), contains('at least 1 second'));
      expect(stretchHolds().copyWith(rounds: 1000).validate(), isNotNull);
    });

    group('chimes during a step', () {
      TimerPreset focusBreak() {
        final ids = ['focus-break', 'focus', 'break'].iterator;
        return focusAndBreak(id: () => (ids..moveNext()).current);
      }

      test('the Focus and break sample matches the shared wire-format fixture', () {
        final fixture = jsonDecode(File('test/fixtures/engine_config_repeat.json').readAsStringSync());
        expect(jsonDecode(jsonEncode(focusBreak().toEngineJson())), fixture);
      });

      test('a quiet focus and a ringing break', () {
        final p = focusBreak();
        expect(p.steps[0].sound, ChimeSound.none);
        expect(p.steps[0].repeats, isFalse);
        expect(p.steps[0].repeatCount, 0);
        expect(p.steps[1].repeats, isTrue);
        // 30 s gaps in a 10 min break: the 20th would land on the break's end.
        expect(p.steps[1].repeatCount, 19);
        expect(p.validate(), isNull);
      });

      test('the gap is set per step, not fixed at 30 seconds', () {
        final step = focusBreak().steps[1];
        expect(step.copyWith(repeatEvery: const Duration(seconds: 45)).repeatCount, 13);
        expect(step.copyWith(repeatEvery: const Duration(minutes: 2)).repeatCount, 4);
        expect(
          step.copyWith(duration: const Duration(seconds: 61), repeatEvery: const Duration(seconds: 30)).repeatCount,
          2,
        );
      });

      test('round-trip through JSON, and quiet steps store no repeat keys', () {
        final p = focusBreak();
        final json = jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>;
        expect(TimerPreset.fromJson(json), p);
        final steps = json['steps'] as List;
        expect((steps[0] as Map).containsKey('repeatEveryMs'), isFalse);
        expect((steps[1] as Map)['repeatEveryMs'], 30000);
        expect((steps[1] as Map)['repeatSound'], 'soft');
      });

      test('turning ringing off keeps the sound for later but is not stored', () {
        final step = focusBreak().steps[1];
        final off = step.copyWith(repeatEvery: Duration.zero);
        expect(off.repeats, isFalse);
        expect(off.repeatSound, ChimeSound.soft);
        expect(off.toJson().containsKey('repeatSound'), isFalse);
      });

      test('a gap the step can never reach, or under a second, does not validate', () {
        final p = focusBreak();
        final tooLong = p.copyWith(
          steps: [p.steps[0], p.steps[1].copyWith(repeatEvery: const Duration(minutes: 10))],
        );
        expect(tooLong.validate(), contains('Break would never ring'));
        final tooShort = p.copyWith(
          steps: [p.steps[0], p.steps[1].copyWith(repeatEvery: const Duration(milliseconds: 400))],
        );
        expect(tooShort.validate(), contains('at least 1 second apart'));
      });

      test('interval timers never send in-step chimes to the engine', () {
        final p = TimerPreset.interval(
          id: 'i',
          name: 'Bell',
          every: const Duration(minutes: 5),
          sound: ChimeSound.bowl,
        );
        final ringing = p.copyWith(
          steps: [p.steps.single.copyWith(repeatEvery: const Duration(minutes: 10))],
        );
        expect(ringing.validate(), isNull);
        expect((ringing.toEngineJson()['steps'] as List).single, {
          'label': 'Interval',
          'durationMs': 300000,
          'sound': 'bowl',
        });
      });
    });

    test('reads older or partial JSON with defaults', () {
      final p = TimerPreset.fromJson({
        'id': 'x',
        'steps': [
          {'durationMs': 1000},
        ],
      });
      expect(p.kind, TimerKind.sequence);
      expect(p.rounds, 0);
      expect(p.finishSound, ChimeSound.none);
      expect(p.steps.single.sound, ChimeSound.bell);
      expect(p.steps.single.repeats, isFalse);
    });
  });

  group('RunningTimer', () {
    final state = EngineState.fromJson(
      File('test/fixtures/engine_state.json').readAsStringSync(),
      const Duration(seconds: 50),
    );
    final timer = state.timers.single;

    test('parses the shared wire-format fixture', () {
      expect(timer.id, 'stretch-holds');
      expect(timer.paused, isFalse);
      expect(timer.stepLabel, 'Rest');
      expect(timer.stepIndex, 1);
      expect(timer.round, 1);
      expect(timer.rounds, 10);
      expect(timer.stepRemaining, const Duration(seconds: 28));
      expect(timer.steps, [
        (label: 'Hold', duration: const Duration(seconds: 10)),
        (label: 'Rest', duration: const Duration(seconds: 30)),
      ]);
      expect(timer.totalRemaining, const Duration(seconds: 388));
      expect(state.finished, isEmpty);
    });

    test('counts down locally between updates', () {
      const later = Duration(seconds: 53);
      expect(timer.stepRemainingAt(later), const Duration(seconds: 25));
      expect(timer.totalRemainingAt(later), const Duration(seconds: 385));
      expect(timer.stepProgressAt(later), closeTo(5 / 30, 1e-9));
      expect(timer.stepRemainingAt(const Duration(hours: 1)), Duration.zero);
    });

    test('does not count down while paused', () {
      final paused = EngineState.fromJson(
        '{"timers":[{"id":"a","status":"paused","stepRemainingMs":4000,"stepDurationMs":10000,"totalRemainingMs":-1}]}',
        Duration.zero,
      ).timers.single;
      expect(paused.paused, isTrue);
      expect(paused.stepRemainingAt(const Duration(minutes: 5)), const Duration(seconds: 4));
      expect(paused.totalRemaining, isNull);
    });
  });

  test('AppSettings round-trips and defaults to the alarm stream', () {
    const settings = AppSettings(
      volume: ChimeVolume.media,
      vibrate: true,
      level: 0.35,
      duckOthers: false,
      vibrateWhenSilenced: true,
    );
    expect(AppSettings.fromJson(settings.toJson()), settings);
    expect(AppSettings.fromJson(const {}), const AppSettings());
    expect(const AppSettings().volume, ChimeVolume.alarm);
  });

  test('AppSettings saved by v0.1 load at full volume with ducking on', () {
    final old = AppSettings.fromJson(const {'volume': 'media', 'vibrate': true});
    expect(old, const AppSettings(volume: ChimeVolume.media, vibrate: true));
    expect(old.level, 1.0);
    expect(old.duckOthers, isTrue);
    expect(old.vibrateWhenSilenced, isFalse);
  });

  test('AppSettings keeps a stored level between silent and full', () {
    expect(AppSettings.fromJson(const {'level': 7}).level, 1.0);
    expect(AppSettings.fromJson(const {'level': -1}).level, 0.0);
    expect(AppSettings.fromJson(const {'level': 'loud'}).level, 1.0);
  });

  test('AudioStatus reads what Android reports', () {
    final status = AudioStatus.fromJson(const {'volume': 0, 'maxVolume': 15, 'ringer': 'silent'});
    expect(status.muted, isTrue);
    expect(status.silenced, isTrue);
    expect(status.headphones, isFalse);
    expect(AudioStatus.fromJson(const {}).ringer, RingerMode.normal);
  });

  test('chimes follow the media volume while headphones are connected', () {
    final speaker = AudioStatus.fromJson(const {'volume': 3, 'maxVolume': 7});
    expect(speaker.volumeFor(ChimeVolume.alarm), ChimeVolume.alarm);
    expect(speaker.volumeFor(ChimeVolume.media), ChimeVolume.media);

    final headphones = AudioStatus.fromJson(const {'volume': 12, 'maxVolume': 25, 'headphones': true});
    expect(headphones.headphones, isTrue);
    expect(headphones.volumeFor(ChimeVolume.alarm), ChimeVolume.media);
    expect(headphones.volumeFor(ChimeVolume.media), ChimeVolume.media);
  });
}
