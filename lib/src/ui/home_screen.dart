import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/sample_presets.dart';
import '../model/timer_preset.dart';
import '../state/belltide_scope.dart';
import '../state/clickup_scope.dart';
import 'brand_mark.dart';
import 'clickup/task_picker_screen.dart';
import 'editor_screen.dart';
import 'ocean_header.dart';
import 'settings_screen.dart';
import 'timer_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  StreamSubscription<String>? _finished;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  /// Brings ClickUp task details and the time-entry queue up to date.
  Future<void> _onResume() async {
    final clickUp = ClickUpScope.read(context);
    if (!clickUp.connected) return;
    final links = BelltideScope.read(context).presets.map((p) => p.task).nonNulls.toList();
    await clickUp.refreshSyncStatus();
    if (clickUp.syncStatus.pending > 0) await clickUp.syncNow();
    await clickUp.refreshLinked(links);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _finished ??= BelltideScope.read(context).finishedTimers.listen((name) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('$name finished')));
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _finished?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = BelltideScope.of(context);
    final clickUp = ClickUpScope.of(context);
    final presets = controller.presets;

    final Widget body;
    if (!controller.loaded) {
      body = const Center(child: CircularProgressIndicator());
    } else if (presets.isEmpty) {
      body = _EmptyState(onPomodoro: () => _pomodoro(context), onCreate: (kind) => _create(context, kind));
    } else {
      body = ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
        itemCount: presets.length,
        itemBuilder: (context, i) => TimerCard(key: ValueKey(presets[i].id), preset: presets[i]),
      );
    }

    final running = presets.where((p) => controller.runningTimer(p.id) != null).length;
    return Scaffold(
      appBar: OceanHeader(
        title: 'Belltide',
        subtitle: running == 0 ? 'Nothing running' : '$running ${running == 1 ? 'timer' : 'timers'} running',
        actions: [
          if (clickUp.connected)
            IconButton(
              tooltip: 'ClickUp tasks',
              icon: const Icon(Icons.task_alt_rounded),
              onPressed: () => browseClickUpTasks(context),
            ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: body,
      floatingActionButton: presets.isEmpty && controller.loaded
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _chooseKind(context),
              icon: const Icon(Icons.add),
              label: const Text('New timer'),
            ),
    );
  }

  Future<void> _pomodoro(BuildContext context) => openEditor(context, pomodoro(), isNew: true);

  Future<void> _chooseKind(BuildContext context) async {
    final draft = await showModalBottomSheet<TimerPreset>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('New timer', style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final kind in TimerKind.values)
              ListTile(
                leading: Icon(_kindIcon(kind)),
                title: Text(_kindTitle(kind)),
                subtitle: Text(_kindDescription(kind)),
                onTap: () => Navigator.pop(context, BelltideScope.read(context).draft(kind)),
              ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Pomodoro'),
              subtitle: const Text('Four 25-minute focus blocks with 5-minute breaks and a final 15-minute break.'),
              onTap: () => Navigator.pop(context, pomodoro()),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (draft != null && context.mounted) await openEditor(context, draft, isNew: true);
  }

  Future<void> _create(BuildContext context, TimerKind kind) {
    final draft = BelltideScope.read(context).draft(kind);
    return openEditor(context, draft, isNew: true);
  }
}

IconData _kindIcon(TimerKind kind) =>
    kind == TimerKind.interval ? Icons.notifications_active_outlined : Icons.waves_rounded;

String _kindTitle(TimerKind kind) => kind == TimerKind.interval ? 'Interval chime' : 'Sequence';

String _kindDescription(TimerKind kind) => kind == TimerKind.interval
    ? 'A chime every few minutes, until you stop it or for a set count.'
    : 'Steps like hold and rest, each with its own sound, repeated for rounds.';

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCreate, required this.onPomodoro});

  final VoidCallback onPomodoro;

  final ValueChanged<TimerKind> onCreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandMark(size: 96),
            const SizedBox(height: 20),
            Text('No timers yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Create a chime that rings on an interval, or a sequence of steps with their own sounds.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            for (final kind in TimerKind.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton.tonalIcon(
                  onPressed: () => onCreate(kind),
                  icon: Icon(_kindIcon(kind)),
                  label: Text(_kindTitle(kind)),
                ),
              ),
            FilledButton.tonalIcon(
              onPressed: onPomodoro,
              icon: const Icon(Icons.timer_outlined),
              label: const Text('Pomodoro'),
            ),
          ],
        ),
      ),
    );
  }
}
