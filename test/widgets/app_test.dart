import 'package:belltide/src/app.dart';
import 'package:belltide/src/model/app_settings.dart';
import 'package:belltide/src/model/audio_status.dart';
import 'package:belltide/src/model/chime_sound.dart';
import 'package:belltide/src/model/running_timer.dart';
import 'package:belltide/src/model/timer_preset.dart';
import 'package:belltide/src/ui/brand_mark.dart';
import 'package:belltide/src/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fakes.dart';

Future<Harness> pumpApp(WidgetTester tester, {Harness? harness, bool connectClickUp = false}) async {
  final h = harness ?? Harness();
  h.engine.notificationsGranted = true;
  await h.load(connectClickUp: connectClickUp);
  await tester.pumpWidget(BelltideApp(controller: h.controller, clickUp: h.clickUp));
  await tester.pump();
  return h;
}

/// Lets route transitions finish without waiting on running tickers.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Opens Settings from the home screen.
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  await settle(tester);
}

/// Scrolls the screen's list until [finder] is on screen.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await tester.pump();
}

void main() {
  testWidgets('New timer saves a single Pomodoro cycle with a final long break', (tester) async {
    final h = await pumpApp(tester);
    await tester.tap(find.text('New timer'));
    await settle(tester);
    await tester.tap(find.text('Pomodoro'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    final p = h.controller.presets.last;
    expect(p.name, 'Pomodoro');
    expect(p.rounds, 1);
    expect(p.steps.map((s) => s.duration.inMinutes), [25, 5, 25, 5, 25, 5, 25, 15]);
    expect(p.steps.map((s) => s.id).toSet(), hasLength(8));
    expect(p.total, const Duration(minutes: 130));
  });

  testWidgets('manual start and a linked sequence can be saved together', (tester) async {
    final h = await pumpApp(tester);
    await tester.tap(find.text('Stretch holds'));
    await settle(tester);
    final toggle = find.text('Start each next step manually');
    await reveal(tester, toggle);
    await tester.tap(toggle);
    final next = find.text('After the last round');
    await reveal(tester, next);
    await tester.tap(next);
    await settle(tester);
    await tester.tap(find.text('Focus and break').last);
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    final saved = TimerPreset.fromJson(h.controller.presets[1].toJson());
    expect(saved.manualAdvance, isTrue);
    expect(saved.toEngineJson()['manualAdvance'], isTrue);
    expect(h.controller.following(saved).single.name, 'Focus and break');
  });

  testWidgets('home lists the sample timers with summaries', (tester) async {
    await pumpApp(tester);
    expect(find.text('Belltide'), findsOneWidget);
    expect(find.byType(BrandMark), findsOneWidget);
    expect(find.text('Mindful bell'), findsOneWidget);
    expect(find.text('Every 5 min · Singing bowl'), findsOneWidget);
    expect(find.text('Stretch holds'), findsOneWidget);
    expect(find.text('Hold 10 s · Rest 30 s'), findsOneWidget);
    expect(find.text('10 rounds · 6 min 45 s total'), findsOneWidget);
    expect(find.text('Focus 50 min · Break 10 min (rings every 30 s)'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(3));
  });

  testWidgets('turning a switch on starts that timer', (tester) async {
    final h = await pumpApp(tester);
    await tester.tap(find.byType(Switch).at(1));
    await tester.pump();
    expect(h.engine.started.single.name, 'Stretch holds');
    expect(tester.widget<Switch>(find.byType(Switch).at(1)).value, isTrue);
  });

  testWidgets('a running timer shows its step, countdown and controls', (tester) async {
    final h = await pumpApp(tester);
    final preset = h.controller.presets[1];
    h.engine.emit(
      EngineState(
        timers: [
          runningTimer(
            id: preset.id,
            stepLabel: 'Hold',
            stepRemaining: const Duration(seconds: 7),
            round: 2,
            rounds: 10,
            receivedAt: h.clock.now(),
          ),
        ],
      ),
    );
    await settle(tester);

    expect(find.text('Hold'), findsOneWidget);
    expect(find.text('0:07'), findsOneWidget);
    expect(find.text('Step 1 of 2 · Round 2 of 10'), findsOneWidget);
    expect(find.text('6:00 left'), findsOneWidget);

    // The countdown follows the monotonic clock between engine updates.
    h.clock.advance(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('0:05'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.tap(find.byIcon(Icons.skip_next_rounded));
    expect(h.engine.calls, containsAll(['pause:${preset.id}', 'skip:${preset.id}']));

    // Stop the ticker before the test ends.
    h.engine.emit(EngineState.empty);
    await settle(tester);
  });

  testWidgets('a paused sequence navigates using the running configuration', (tester) async {
    final h = await pumpApp(tester);
    final id = h.controller.presets[1].id;
    h.engine.emit(
      EngineState.fromJson('''
        {"timers":[{"id":"$id","kind":"sequence","status":"paused",
          "stepIndex":1,"stepCount":2,"stepLabel":"Rest","round":1,"rounds":2,
          "stepDurationMs":30000,"stepRemainingMs":25000,"totalRemainingMs":65000,
          "steps":[{"label":"Warm-up","durationMs":10000},{"label":"Rest","durationMs":30000}]}]}
      ''', h.clock.now()),
    );
    await settle(tester);

    await tester.tap(find.byTooltip('Previous section'));
    expect(h.engine.calls.last, 'navigate:$id:null');
    await tester.tap(find.text('Jump to section'));
    await settle(tester);
    expect(find.text('0:10'), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Rest')).selected, isTrue);
    await tester.tap(find.text('Warm-up'));
    await settle(tester);
    expect(h.engine.calls.last, 'navigate:$id:0');
  });

  testWidgets('a paused interval timer says so and offers resume', (tester) async {
    final h = await pumpApp(tester);
    final preset = h.controller.presets.first;
    h.engine.emit(
      EngineState(
        timers: [
          runningTimer(
            id: preset.id,
            kind: TimerKind.interval,
            paused: true,
            stepCount: 1,
            rounds: 0,
            stepDuration: const Duration(minutes: 5),
            stepRemaining: const Duration(minutes: 3, seconds: 12),
            totalRemaining: null,
          ),
        ],
      ),
    );
    await settle(tester);
    expect(find.text('Paused · Next chime in'), findsOneWidget);
    expect(find.text('3:12'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    expect(h.engine.calls.last, 'resume:${preset.id}');
  });

  testWidgets('finishing a timer shows a snackbar', (tester) async {
    final h = await pumpApp(tester);
    h.engine.emit(EngineState(finished: [h.controller.presets[1].id]));
    await tester.pump();
    await tester.pump();
    expect(find.text('Stretch holds finished'), findsOneWidget);
  });

  testWidgets('create an interval chime from the new timer sheet', (tester) async {
    final h = await pumpApp(tester);
    await tester.tap(find.text('New timer'));
    await settle(tester);
    await tester.tap(find.text('Interval chime'));
    await settle(tester);

    expect(find.text('New interval chime'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Water');
    await tester.tap(find.text('Repeat until stopped'));
    await tester.pump();
    expect(find.text('Number of chimes'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pump();

    await tester.tap(find.text('Save'));
    await settle(tester);

    final saved = h.controller.presets.last;
    expect(saved.name, 'Water');
    expect(saved.isInterval, isTrue);
    expect(saved.rounds, 13);
    expect(find.text('Water'), findsOneWidget);
  });

  testWidgets('build a sequence with an extra step', (tester) async {
    final h = await pumpApp(tester);
    await tester.tap(find.text('New timer'));
    await settle(tester);
    await tester.tap(find.text('Sequence'));
    await settle(tester);

    await tester.enterText(find.byType(TextField).first, 'Physio');
    await reveal(tester, find.text('Add step'));
    await tester.tap(find.text('Add step'));
    await tester.pump();
    expect(find.text('Step 3'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await settle(tester);

    final saved = h.controller.presets.last;
    expect(saved.name, 'Physio');
    expect(saved.steps.map((s) => s.label), ['Hold', 'Rest', 'Step 3']);
    expect(saved.steps[2].sound.id, 'chime');
  });

  testWidgets('each step sets its own chimes: a quiet step and one that rings on a beat', (tester) async {
    final h = await pumpApp(tester);
    await tester.tap(find.text('New timer'));
    await settle(tester);
    await tester.tap(find.text('Sequence'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Focus');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);

    // Both steps start out quiet while they run.
    final quiet = find.text('Quiet', skipOffstage: false);
    expect(quiet, findsNWidgets(2));
    await tester.ensureVisible(quiet.at(1));
    await settle(tester);
    await tester.tap(quiet.at(1));
    await settle(tester);
    expect(find.text('During Rest'), findsOneWidget);
    expect(find.text('Rest stays quiet until the next step starts.'), findsOneWidget);
    // Only gaps shorter than the 30 s step are offered.
    expect(find.text('Every 30 s'), findsNothing);

    await tester.tap(find.text('Every 10 s'));
    await settle(tester);
    expect(find.text('Rings 2 times during each 30 s Rest.'), findsOneWidget);

    await tester.tap(find.text('Sound while running'));
    await settle(tester);
    expect(find.text('Silent'), findsNothing);
    await tester.ensureVisible(find.text('Kalimba'));
    await tester.pump();
    await tester.tap(find.text('Kalimba'));
    await tester.pump();
    await tester.tap(find.text('Use Kalimba'));
    await settle(tester);
    await tester.tap(find.text('Set'));
    await settle(tester);
    expect(find.text('Every 10 s · Kalimba'), findsOneWidget);

    // The first step starts silently and stays quiet.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
    await settle(tester);
    await tester.tap(find.text('Bell').first);
    await settle(tester);
    await tester.ensureVisible(find.text('Silent'));
    await tester.pump();
    await tester.tap(find.text('Silent'));
    await tester.pump();
    await tester.tap(find.text('Use Silent'));
    await settle(tester);

    await tester.tap(find.text('Save'));
    await settle(tester);
    final saved = h.controller.presets.last;
    expect(saved.steps[0].sound, ChimeSound.none);
    expect(saved.steps[0].repeats, isFalse);
    expect(saved.steps[1].repeatEvery, const Duration(seconds: 10));
    expect(saved.steps[1].repeatSound, ChimeSound.kalimba);
    expect(h.engine.previewed, contains(ChimeSound.kalimba));
    expect(find.text('Hold 10 s · Rest 30 s (rings every 10 s)'), findsOneWidget);
  });

  testWidgets('a step too short for any preset gap offers quiet or a custom gap', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Stretch holds'));
    await settle(tester);
    await tester.tap(find.text('Quiet').first);
    await settle(tester);
    expect(find.text('During Hold'), findsOneWidget);
    expect(find.textContaining('Every '), findsNothing);
    expect(find.text('Custom'), findsOneWidget);

    // Dismissing the sheet changes nothing.
    await tester.tapAt(const Offset(400, 10));
    await settle(tester);
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Discard changes?'), findsNothing);
  });

  testWidgets('leaving the editor with changes asks first', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Stretch holds'));
    await settle(tester);
    expect(find.text('Edit timer'), findsOneWidget);

    // Editing only a step label still counts as a change.
    await tester.enterText(find.byType(TextField).at(1), 'Hold longer');
    await tester.pump();
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Discard changes?'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await settle(tester);
    expect(find.text('Edit timer'), findsNothing);
    expect(find.text('Stretch holds'), findsOneWidget);
  });

  testWidgets('delete from the menu can be undone', (tester) async {
    final h = await pumpApp(tester);
    await tester.tap(find.byTooltip('More for Mindful bell'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Mindful bell'), findsNothing);
    expect(h.controller.presets, hasLength(2));

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(h.controller.presets.first.name, 'Mindful bell');
  });

  testWidgets('the undo message goes away on its own', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('More for Mindful bell'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Undo'), findsOneWidget);

    await tester.pump(actionSnackBarDuration);
    await settle(tester);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('settings change the chime volume and vibration', (tester) async {
    final h = await pumpApp(tester);
    await openSettings(tester);

    await reveal(tester, find.text('Media volume'));
    await tester.tap(find.text('Media volume'));
    await tester.pump();
    await reveal(tester, find.text('Vibrate with each chime'));
    await tester.tap(find.text('Vibrate with each chime'));
    await tester.pump();
    await reveal(tester, find.text('Battery optimization'));
    expect(find.text('Battery optimization'), findsOneWidget);

    expect(h.controller.settings.volume.name, 'media');
    expect(h.controller.settings.vibrate, isTrue);
    expect(h.engine.appliedSettings?.vibrate, isTrue);
  });

  testWidgets('the chime volume slider sets the level and plays a bell', (tester) async {
    final h = await pumpApp(tester);
    await openSettings(tester);
    expect(find.text('100%'), findsOneWidget);

    await tester.drag(find.byType(Slider), const Offset(-150, 0));
    await settle(tester);

    final level = h.controller.settings.level;
    expect(level, inExclusiveRange(0, 1));
    expect(h.engine.appliedSettings?.level, level);
    expect(h.engine.previewed, [ChimeSound.bell]);
    expect(find.text('${(level * 100).round()}%'), findsOneWidget);
  });

  testWidgets('the chime volume slider can mute chimes without a preview', (tester) async {
    final h = await pumpApp(tester);
    await openSettings(tester);

    await tester.drag(find.byType(Slider), const Offset(-700, 0));
    await settle(tester);

    expect(h.controller.settings.level, 0);
    expect(h.engine.previewed, isEmpty);
    expect(find.text('Muted'), findsOneWidget);
  });

  testWidgets('settings show the phone volume and follow the volume buttons', (tester) async {
    final h = await pumpApp(tester);
    await openSettings(tester);

    expect(find.text('Phone alarm volume'), findsOneWidget);
    expect(find.textContaining('4 of 7'), findsOneWidget);
    await tester.tap(find.text('Adjust'));
    await tester.pump();
    expect(h.engine.calls, contains('openVolumeSettings'));

    h.engine.setAudio(const AudioStatus(volume: 0, maxVolume: 7, ringer: RingerMode.normal));
    await settle(tester);
    expect(find.textContaining('Chimes can\'t be heard'), findsOneWidget);

    await reveal(tester, find.text('Media volume'));
    await tester.tap(find.text('Media volume'));
    await settle(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
    await tester.pump();
    expect(find.text('Phone media volume'), findsOneWidget);
  });

  testWidgets('settings show the media volume while headphones are connected', (tester) async {
    final h = await pumpApp(tester);
    h.engine.audio = const AudioStatus(
      volume: 12,
      maxVolume: 25,
      ringer: RingerMode.vibrate,
      headphones: true,
    );
    await openSettings(tester);

    expect(h.controller.settings.volume, ChimeVolume.alarm);
    expect(find.text('Phone media volume'), findsOneWidget);
    expect(find.textContaining('12 of 25. Used while headphones'), findsOneWidget);
    await reveal(tester, find.text('Phone is on vibrate'));
    expect(find.text('Chimes still play, at your media volume.'), findsOneWidget);

    // Unplugged: back to the alarm volume that was chosen.
    h.engine.setAudio(const AudioStatus(volume: 4, maxVolume: 7, ringer: RingerMode.normal));
    await settle(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
    await tester.pump();
    expect(find.text('Phone alarm volume'), findsOneWidget);
    expect(find.textContaining('Used while headphones'), findsNothing);
  });

  testWidgets('lowering other audio can be turned off', (tester) async {
    final h = await pumpApp(tester);
    await openSettings(tester);
    expect(h.controller.settings.duckOthers, isTrue);

    await reveal(tester, find.text('Lower other audio during chimes'));
    await tester.tap(find.text('Lower other audio during chimes'));
    await tester.pump();
    expect(h.controller.settings.duckOthers, isFalse);
    expect(h.engine.appliedSettings?.duckOthers, isFalse);
  });

  testWidgets('settings say what chimes do while the phone is on vibrate', (tester) async {
    final h = await pumpApp(tester);
    h.engine.audio = const AudioStatus(volume: 4, maxVolume: 7, ringer: RingerMode.vibrate);
    await openSettings(tester);

    await reveal(tester, find.text('Phone is on vibrate'));
    expect(find.text('Chimes still play, at your alarm volume.'), findsOneWidget);

    await reveal(tester, find.text('Vibrate instead when silenced'));
    await tester.tap(find.text('Vibrate instead when silenced'));
    await tester.pump();
    expect(h.controller.settings.vibrateWhenSilenced, isTrue);
    expect(h.engine.appliedSettings?.vibrateWhenSilenced, isTrue);
    // The notice sits just above the switches.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 200));
    await tester.pump();
    expect(find.text('Chimes buzz and make no sound.'), findsOneWidget);

    h.engine.setAudio(const AudioStatus(volume: 4, maxVolume: 7, ringer: RingerMode.normal));
    await settle(tester);
    expect(find.text('Phone is on vibrate'), findsNothing);
  });

  testWidgets('the sound picker groups sounds and plays them before one is chosen', (tester) async {
    final h = await pumpApp(tester);
    await tester.tap(find.text('Mindful bell'));
    await settle(tester);
    await tester.tap(find.text('Sound'));
    await settle(tester);

    for (final group in ChimeGroup.values) {
      expect(find.text(group.label), findsOneWidget);
    }
    expect(find.text('Silent'), findsNothing);
    expect(find.text('Use Singing bowl'), findsOneWidget);

    await tester.ensureVisible(find.text('Gong'));
    await tester.pump();
    await tester.tap(find.text('Gong'));
    await tester.pump();
    expect(h.engine.previewed, [ChimeSound.gong]);
    expect(find.text('Use Gong'), findsOneWidget);

    await tester.ensureVisible(find.text('Kalimba'));
    await tester.pump();
    await tester.tap(find.text('Kalimba'));
    await tester.pump();
    expect(h.engine.previewed, [ChimeSound.gong, ChimeSound.kalimba]);

    await tester.tap(find.text('Use Kalimba'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    final saved = h.controller.presets.first;
    expect(saved.intervalSound, ChimeSound.kalimba);
    expect(saved.finishSound, ChimeSound.kalimba);
  });

  testWidgets('closing the sound picker without choosing keeps the sound', (tester) async {
    final h = await pumpApp(tester);
    final before = h.controller.presets[1].finishSound;
    await tester.tap(find.text('Stretch holds'));
    await settle(tester);
    await reveal(tester, find.text('Finish sound'));
    await tester.tap(find.text('Finish sound'));
    await settle(tester);

    expect(find.text('Silent'), findsOneWidget);
    await tester.ensureVisible(find.text('Temple bell'));
    await tester.pump();
    await tester.tap(find.text('Temple bell'));
    await tester.pump();
    expect(h.engine.previewed, [ChimeSound.temple]);
    expect(find.text('Use Temple bell'), findsOneWidget);

    // Tapping the scrim above the sheet dismisses it.
    await tester.tapAt(const Offset(400, 10));
    await settle(tester);
    expect(find.text('Use Temple bell'), findsNothing);
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Discard changes?'), findsNothing);
    expect(h.controller.presets[1].finishSound, before);
  });

  testWidgets('settings offer to turn notifications on when they are off', (tester) async {
    final h = Harness();
    await h.load();
    h.engine.notificationsGranted = false;
    h.engine.grantOnRequest = false;
    await tester.pumpWidget(BelltideApp(controller: h.controller, clickUp: h.clickUp));
    await openSettings(tester);

    await reveal(tester, find.text('Turn on'));
    await tester.tap(find.text('Turn on'));
    await settle(tester);
    expect(h.engine.calls, containsAll(['requestNotifications', 'openNotificationSettings']));
  });
}
