import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dial.dart';
import 'diary.dart';
import 'diary_editor.dart';
import 'number_picker.dart';
import 'rating_picker.dart';
import 'step_ticks.dart';
import 'ui.dart';

/// One step of a running session as the clock sees it: [open] steps last
/// until completed or skipped. Both transitions keep the elapsed time.
class SessionStep {
  const SessionStep(
    this.seconds, {
    this.open = false,
    this.skipped = false,
    this.intervalSeconds,
  });

  final int seconds;
  final bool open;
  final bool skipped;
  final int? intervalSeconds;

  static List<SessionStep> fromSession(Object? items) => [
    for (final item in (items as List? ?? const []).cast<Map>())
      SessionStep(
        item['seconds'] as int,
        open: item['open'] == true,
        skipped: item['skipped'] == true,
        intervalSeconds: item['intervalSeconds'] as int?,
      ),
  ];
}

/// Where [elapsed] seconds fall in [steps]: the step index (steps.length
/// once all are over) and the second that step started at.
({int index, int offset}) sessionPosition(
  List<SessionStep> steps,
  int elapsed,
) {
  var offset = 0;
  for (final (index, step) in steps.indexed) {
    if (step.open || elapsed < offset + step.seconds) {
      return (index: index, offset: offset);
    }
    offset += step.seconds;
  }
  return (index: steps.length, offset: offset);
}

/// Seconds each step took, for the steps that were reached; the rest are
/// null. Without a clock ([elapsed] null) every step counts as planned.
List<int?> performedSeconds(List<SessionStep> steps, int? elapsed) {
  if (elapsed == null) return [for (final step in steps) step.seconds];
  final (:index, :offset) = sessionPosition(steps, elapsed);
  return [
    for (final (i, step) in steps.indexed)
      i < index
          ? step.seconds
          : i == index
          ? elapsed - offset
          : null,
  ];
}

/// Each occurrence has its own editable values, even for repeated practices.
class _Done {
  _Done(this.step, this.practice, this.values, {required this.included});

  final int step;
  final Practice practice;
  _StepEdit values;
  bool included;

  Map<String, Object?> toRow(String day, {required bool measured}) => {
    'practice_id': practice.id,
    'day': day,
    'start_minute': values.startTime.hour * 60 + values.startTime.minute,
    'duration_seconds': (values.minutes ?? 0) * 60,
    'measured': measured,
    'rating': values.rating,
    'comment': ?values.comment,
    if (practice.metric == PointsSource.kilometers)
      'distance_km': values.amount,
    if (practice.metric == PointsSource.quantity) ...{
      'quantity': values.amount,
      'unit_label': practice.unitLabel,
    },
  };
}

typedef _SessionDraft = ({String day, bool measured, List<_Done> items});

extension on _SessionDraft {
  Iterable<_Done> get selected => items.where((item) => item.included);
}

class CompositeScreen extends StatefulWidget {
  const CompositeScreen({
    required this.practice,
    required this.catalog,
    required this.store,
    required this.manual,
    required this.settingsFor,
    this.onPlanChanged,
    this.day,
    this.initialElapsed,
    this.autostart = false,
    super.key,
  });

  final Practice practice;
  final Map<String, Practice> catalog;
  final DiaryStore store;

  /// Opens the plan as a draft without starting the clock.
  final bool manual;
  final TimerSettings Function(Practice) settingsFor;
  final ValueChanged<Practice>? onPlanChanged;
  final DateTime? day;
  final int? initialElapsed;

  /// Starts the clock as soon as the screen opens (from the alarm).
  final bool autostart;

  @override
  State<CompositeScreen> createState() => _CompositeScreenState();
}

enum _StepAction { complete, skip }

class _CompositeScreenState extends State<CompositeScreen>
    with WidgetsBindingObserver {
  late Practice _practice = widget.practice;
  late List<SessionStep> _steps = [
    for (final step in _practice.steps)
      SessionStep(
        step.seconds,
        open: step.seconds == 0,
        intervalSeconds: _interval(step),
      ),
  ];
  late int _elapsed = widget.initialElapsed ?? 0;
  late bool _running = widget.initialElapsed != null;
  bool _paused = false;
  bool _busy = false;
  bool _reading = false;
  Timer? _pulse;
  _SessionDraft? _draft;
  ({int step, ModalRoute<dynamic> route})? _stepMenu;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.manual) {
      _draft = _makeDraft(DateTime.now());
    } else if (_running) {
      _watch();
    } else {
      _attach();
    }
  }

  @override
  void dispose() {
    _pulse?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A session already running for this set takes over the screen.
  Future<void> _attach() async {
    try {
      final session = await widget.store.timerSession();
      if (!mounted || _draft != null) return;
      if (session != null && session['practiceId'] == _practice.id) {
        setState(() => _running = true);
        _apply(session);
        _watch();
      } else if (widget.autostart && session == null) {
        await _start();
      }
    } on PlatformException {
      // Preview stays; «Начать» reports a real problem.
    } on MissingPluginException {
      // Widget tests run without the platform side.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _watch();

  void _watch() {
    _pulse?.cancel();
    if (!_running ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _poll();
    _pulse = Timer.periodic(const Duration(milliseconds: 250), (_) => _poll());
  }

  void _apply(Map<Object?, Object?> session) {
    final steps = SessionStep.fromSession(session['steps']);
    setState(() {
      _elapsed = session['elapsed'] as int;
      _paused = session['paused'] == true;
      if (steps.length == _steps.length) _steps = steps;
    });
  }

  Future<void> _poll() async {
    if (_reading || _busy || !_running) return;
    _reading = true;
    try {
      final session = await widget.store.timerSession();
      if (!mounted || !_running || _busy) return;
      if (session == null) {
        // Finished elsewhere: nothing more to show.
        _dismissStepMenu();
        Navigator.pop(context, true);
        return;
      }
      _apply(session);
      final position = sessionPosition(_steps, _elapsed);
      if (_stepMenu != null && _stepMenu!.step != position.index) {
        _dismissStepMenu();
      }
      if (position.index == _steps.length) {
        // Wait for the final spoken message, with a fallback if Android
        // terminated playback or the speech engine failed to call back.
        final ready =
            session['announced'] == true || _elapsed >= position.offset + 18;
        if (ready) await _finish();
      }
    } on PlatformException {
      // The next pulse retries after a transient channel error.
    } finally {
      _reading = false;
    }
  }

  int? _interval(PracticeStep step) {
    final ticks = step.ticksFor(
      widget.catalog[step.practiceId]!,
      widget.settingsFor,
    );
    return ticks > 0 ? ticks : null;
  }

  Map<String, Object?> _timerStep(PracticeStep step) => {
    'practiceId': step.practiceId,
    'seconds': step.seconds,
    'title': context.practiceTitle(widget.catalog[step.practiceId]!),
    'open': step.seconds == 0,
    'intervalSeconds': ?_interval(step),
  };

  Future<void> _saveStep(int index, PracticeStep step) async {
    final steps = [..._practice.steps]..[index] = step;
    _practice = await widget.store.savePractice(_practice.withSteps(steps));
    if (mounted) widget.onPlanChanged?.call(_practice);
  }

  Future<void> _editTicks(int index) async {
    final original = _practice.steps[index];
    final member = widget.catalog[original.practiceId]!;
    var draft = original;
    final result = await showModalBottomSheet<PracticeStep>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: Space.page,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeading('${index + 1}. ${context.practiceTitle(member)}'),
                StepTicks(
                  step: draft,
                  member: member,
                  settingsFor: widget.settingsFor,
                  onChanged: (step) => update(() => draft = step),
                ),
                const SizedBox(height: Space.m),
                FilledButton(
                  onPressed: () => Navigator.pop(context, draft),
                  child: Text(context.textFor('Сохранить', 'Save')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted ||
        _running ||
        result == null ||
        result.tickSeconds == original.tickSeconds) {
      return;
    }
    setState(() => _busy = true);
    try {
      await _saveStep(index, result);
    } catch (error) {
      if (mounted) showStorageError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    if (_busy || _running) return;
    setState(() => _busy = true);
    try {
      await widget.store.startTimer(
        practiceId: _practice.id,
        intervalSeconds: null,
        wakeSeconds: null,
        russian: context.russian,
        steps: _practice.steps.map(_timerStep).toList(),
      );
      if (!mounted) return;
      setState(() {
        _running = true;
        _elapsed = 0;
      });
      _watch();
    } on PlatformException catch (error) {
      if (!mounted) return;
      if (error.code == 'alarm_permission') {
        await requestAlarmPermission(context, widget.store, composite: true);
      } else {
        showTimerError(context);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _dismissStepMenu() {
    final route = _stepMenu?.route;
    if (route != null && route.isCurrent) route.navigator?.pop();
  }

  Future<void> _chooseStepAction(int index) async {
    final practice = widget.catalog[_practice.steps[index].practiceId]!;
    final open = _steps[index].open;
    final action = await showModalBottomSheet<_StepAction>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) {
        _stepMenu = (step: index, route: ModalRoute.of(context)!);
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: Space.page,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeading(context.practiceTitle(practice)),
                const SizedBox(height: Space.s),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check_circle_outline_rounded),
                  title: OneLine(
                    Text(
                      open
                          ? context.textFor('Завершить этап', 'Complete step')
                          : context.textFor(
                              'Завершить досрочно',
                              'Finish early',
                            ),
                    ),
                  ),
                  subtitle: Text(
                    context.textFor(
                      'Засчитать этап с фактическим временем.',
                      'Count the time spent on this step.',
                    ),
                  ),
                  onTap: () => Navigator.pop(context, _StepAction.complete),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.skip_next_rounded),
                  title: OneLine(Text(context.textFor('Пропустить', 'Skip'))),
                  subtitle: Text(
                    context.textFor(
                      'Этап останется в итогах без галочки.',
                      'The step will be unchecked in the summary.',
                    ),
                  ),
                  onTap: () => Navigator.pop(context, _StepAction.skip),
                ),
                const SizedBox(height: Space.s),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(context.textFor('Отмена', 'Cancel')),
                ),
              ],
            ),
          ),
        );
      },
    );
    _stepMenu = null;
    if (!mounted ||
        action == null ||
        _paused ||
        !_running ||
        sessionPosition(_steps, _elapsed).index != index) {
      return;
    }
    await _control(
      action == _StepAction.complete ? 'completeStep' : 'next',
      step: index,
    );
  }

  Future<void> _control(String method, {int? step}) async {
    if (_busy || !_running) return;
    setState(() => _busy = true);
    try {
      await widget.store.timerControl(method, step: step);
      final session = await widget.store.timerSession();
      if (mounted && session != null) _apply(session);
    } on PlatformException {
      if (mounted) showTimerError(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Stops the clock and prepares the measured steps for review.
  Future<void> _finish() async {
    if (!_running || _busy) return;
    setState(() => _busy = true);
    try {
      final session = await widget.store.timerSession();
      final elapsed = await widget.store.finishTimer();
      if (!mounted) return;
      _pulse?.cancel();
      final steps = SessionStep.fromSession(session?['steps']);
      if (steps.length == _steps.length) _steps = steps;
      final wall = session?['startedWall'] as int? ?? 0;
      final started = wall > 0
          ? DateTime.fromMillisecondsSinceEpoch(wall)
          : DateTime.now().subtract(Duration(seconds: elapsed));
      setState(() {
        _running = false;
        _busy = false;
        _draft = _makeDraft(started, elapsed: elapsed);
      });
    } on PlatformException {
      if (mounted) {
        setState(() => _busy = false);
        showTimerError(context);
      }
    }
  }

  Future<void> _confirmFinish() async {
    final finish = await confirmDestructive(
      context,
      title: context.textFor('Завершить занятие сейчас?', 'Finish now?'),
      message: context.textFor(
        'Таймер остановится. Вы сможете проверить результаты и решить, сохранять ли их.',
        'The timer will stop. You can review the results and decide whether to save them.',
      ),
      confirm: context.textFor('Завершить', 'Finish'),
    );
    if (finish && mounted) await _finish();
  }

  _SessionDraft _makeDraft(DateTime start, {int? elapsed}) {
    final day = dayKey(widget.day ?? calendarDay(start));
    final seconds = performedSeconds(_steps, elapsed);
    final results = <_Done>[];
    for (final (index, step) in _practice.steps.indexed) {
      final taken = seconds[index];
      if (taken == null) continue;
      final time = TimeOfDay.fromDateTime(start);
      start = start.add(Duration(seconds: taken));
      // Only an unfinished step is subject to the 30-second cutoff.
      final skipped = elapsed != null && _steps[index].skipped;
      final finished = !_steps[index].open && taken == _steps[index].seconds;
      if (elapsed != null && !finished && taken < 30) continue;
      results.add(
        _Done(
          index,
          widget.catalog[step.practiceId]!,
          _StepEdit(startTime: time, minutes: roundedMinutes(taken)),
          included: !skipped,
        ),
      );
    }
    return (day: day, measured: elapsed != null, items: results);
  }

  Future<void> _saveDraft(_SessionDraft draft) async {
    final selected = draft.selected.toList();
    if (_busy || selected.isEmpty) return;
    setState(() => _busy = true);
    List<PracticeStep>? steps;
    for (final item in selected) {
      if (!item.values.makePlan) continue;
      steps ??= [..._practice.steps];
      steps[item.step] = steps[item.step].withSeconds(
        item.values.minutes! * 60,
      );
    }
    final updatedPlan = steps == null ? null : _practice.withSteps(steps);
    try {
      await widget.store.saveComposite(_practice.id, [
        for (final item in selected)
          item.toRow(draft.day, measured: draft.measured),
      ], updatedPlan: updatedPlan);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showStorageError(context, error);
      return;
    }
    if (!mounted) return;
    if (updatedPlan != null) widget.onPlanChanged?.call(updatedPlan);
    Navigator.pop(context, true);
  }

  Future<void> _edit(_Done item) async {
    final planned = _practice.steps[item.step].seconds;
    final result = await showModalBottomSheet<_StepEdit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _StepSheet(item: item, plannedSeconds: planned),
    );
    if (result == null || !mounted) return;
    setState(() => item.values = result);
  }

  @override
  Widget build(BuildContext context) {
    if (_draft case final draft?) {
      return PopScope(canPop: !_busy, child: _summary(draft));
    }
    final title = OneLine(Text(context.practiceTitle(_practice)));
    final running = _running;
    final position = running ? sessionPosition(_steps, _elapsed) : null;
    final current = position?.index;
    final canAdvance =
        !_busy && !_paused && current != null && current < _steps.length;
    return PopScope(
      // While the clock runs, leaving the screen keeps the session going.
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: title,
          actions: [
            if (running)
              TextButton(
                onPressed: _busy ? null : _confirmFinish,
                child: Text(context.textFor('Завершить', 'Finish')),
              ),
            const SizedBox(width: Space.xs),
          ],
        ),
        bottomNavigationBar: BottomActionBar(
          above:
              current != null && current < _steps.length && _steps[current].open
              ? FilledButton.icon(
                  onPressed: canAdvance
                      ? () => _control('completeStep', step: current)
                      : null,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(context.textFor('Выполнено', 'Done')),
                )
              : null,
          children: running
              ? [
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _control(_paused ? 'resume' : 'pause'),
                    icon: Icon(
                      _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    ),
                    label: Text(
                      _paused
                          ? context.textFor('Продолжить', 'Resume')
                          : context.textFor('Пауза', 'Pause'),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: canAdvance
                        ? () => _chooseStepAction(current)
                        : null,
                    icon: const Icon(Icons.skip_next_rounded),
                    label: Text(context.textFor('Дальше', 'Next')),
                  ),
                ]
              : [
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => setState(
                            () => _draft = _makeDraft(DateTime.now()),
                          ),
                    child: Text(context.textFor('Без таймера', 'No timer')),
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : _start,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(context.textFor('Начать', 'Start')),
                  ),
                ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: position == null ? _plan() : _clock(position),
        ),
      ),
    );
  }

  Widget _stepList({int? current}) => Sheet(
    padding: const EdgeInsets.symmetric(horizontal: Space.m),
    child: Column(
      children: [
        for (final (i, step) in _practice.steps.indexed)
          _PlanRow(
            number: i + 1,
            interval: current == null
                ? _interval(step)
                : _steps[i].intervalSeconds,
            editable: current == null,
            onEditTicks: _busy ? null : () => _editTicks(i),
            practice: widget.catalog[step.practiceId]!,
            seconds: current != null && i < current
                ? _steps[i].seconds
                : step.seconds,
            state: current == null
                ? _RowState.plan
                : i < current
                ? (_steps[i].skipped ? _RowState.skipped : _RowState.done)
                : i == current
                ? _RowState.current
                : _RowState.plan,
            last: i == _practice.steps.length - 1,
          ),
      ],
    ),
  );

  Widget _plan() {
    final theme = Theme.of(context);
    final total = _practice.totalSeconds ~/ 60;
    final now = DateTime.now().add(Duration(minutes: total));
    return ListView(
      key: const ValueKey('plan'),
      padding: Space.page,
      children: [
        PageHeading(
          context.textFor('План занятия', 'Session plan'),
          detail: total == 0 ? null : context.minutesText(total),
        ),
        const SizedBox(height: Space.m),
        _stepList(),
        if (total > 0) ...[
          const SizedBox(height: Space.m),
          Text(
            context.textFor(
              'Если начать сейчас, закончится в ${TimeOfDay.fromDateTime(now).format(context)}.',
              'Started now, it ends at ${TimeOfDay.fromDateTime(now).format(context)}.',
            ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _clock(({int index, int offset}) position) {
    final (:index, :offset) = position;
    final current = math.min(index, _steps.length - 1);
    final step = _steps[current];
    final into = _elapsed - offset;
    final over = index == _steps.length;
    final remaining = over || step.open
        ? into
        : math.max(0, step.seconds - into);
    final clock =
        '${(remaining ~/ 60).toString().padLeft(2, '0')}:${(remaining % 60).toString().padLeft(2, '0')}';
    final member = widget.catalog[_practice.steps[current].practiceId]!;
    final next = current + 1 < _practice.steps.length
        ? widget.catalog[_practice.steps[current + 1].practiceId]
        : null;
    final side = math.min(260.0, MediaQuery.sizeOf(context).width * .66);
    final theme = Theme.of(context);
    return ListView(
      key: const ValueKey('running'),
      padding: Space.page,
      children: [
        PageHeading(
          over
              ? context.textFor('Занятие завершено', 'Session complete')
              : context.practiceTitle(member),
          detail: _paused
              ? context.textFor('Пауза', 'Paused')
              : context.textFor(
                  'Практика ${current + 1} из ${_steps.length}',
                  'Practice ${current + 1} of ${_steps.length}',
                ),
        ),
        const SizedBox(height: Space.l),
        Center(
          child: DialFace(
            side: side,
            arc: step.open || over || step.seconds == 0
                ? 0
                : remaining / step.seconds,
            child: SizedBox(
              width: side * .62,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(child: HandNumber(clock, size: 60)),
                  Text(
                    step.open
                        ? context.textFor('по готовности', 'until done')
                        : context.textFor('осталось', 'left'),
                    style: TextStyle(
                      fontFamily: handFont,
                      fontWeight: FontWeight.w700,
                      fontSize: 20,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (next != null && !over) ...[
          const SizedBox(height: Space.m),
          Text(
            context.textFor(
              'Дальше: ${context.practiceTitle(next)}',
              'Next: ${context.practiceTitle(next)}',
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: Space.l),
        _stepList(current: index),
      ],
    );
  }

  Widget _summary(_SessionDraft draft) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final minutes = draft.selected.fold(
      0,
      (total, item) => total + (item.values.minutes ?? 0),
    );
    return Scaffold(
      appBar: AppBar(
        title: OneLine(
          Text(context.textFor('Итог занятия', 'Session summary')),
        ),
      ),
      bottomNavigationBar: BottomActionBar(
        children: [
          OutlinedButton(
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: Text(context.textFor('Отмена', 'Cancel')),
          ),
          FilledButton(
            onPressed: _busy || draft.selected.isEmpty
                ? null
                : () => _saveDraft(draft),
            child: Text(context.textFor('Сохранить', 'Save')),
          ),
        ],
      ),
      body: ListView(
        key: const ValueKey('summary'),
        padding: Space.page,
        children: [
          PageHeading(
            context.practiceTitle(_practice),
            detail: context.minutesText(minutes),
          ),
          const SizedBox(height: Space.m),
          Container(
            padding: const EdgeInsets.all(Space.m),
            decoration: ShapeDecoration(
              color: colors.brightness == Brightness.dark
                  ? const Color(0xFF434A23)
                  : Kraft.olivePale,
              shape: SketchBorder(
                side: BorderSide(color: colors.secondary, width: 1.1),
                radius: 12,
                wobble: 1,
                seed: 5,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  draft.items.isEmpty
                      ? Icons.info_outline
                      : Icons.checklist_rounded,
                  color: colors.secondary,
                ),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Text(
                    draft.items.isEmpty
                        ? context.textFor(
                            'Нет этапов для сохранения. Каждый этап должен длиться хотя бы 30 секунд.',
                            'No steps to save. Each step must last at least 30 seconds.',
                          )
                        : context.textFor(
                            'В дневник попадут только отмеченные этапы. Нажмите на название, чтобы изменить данные.',
                            'Only checked steps will be saved. Tap a practice name to edit its details.',
                          ),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.m),
          for (final item in draft.items)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: Sheet(
                padding: EdgeInsets.zero,
                child: ListTile(
                  enabled: !_busy,
                  onTap: item.included ? () => _edit(item) : null,
                  textColor: item.included ? null : colors.onSurfaceVariant,
                  contentPadding: const EdgeInsetsDirectional.fromSTEB(
                    Space.m,
                    Space.xs,
                    Space.xs,
                    Space.xs,
                  ),
                  horizontalTitleGap: Space.s,
                  leading: PracticeMark(item.practice),
                  title: OneLine(Text(context.practiceTitle(item.practice))),
                  subtitle: Text(
                    [
                      item.values.startTime.format(context),
                      if (item.values.minutes case final minutes?)
                        context.minutesText(minutes),
                      if (item.values.amount case final amount?)
                        '${context.number(amount)} ${item.practice.metric == PointsSource.kilometers ? context.textFor('км', 'km') : item.practice.unitLabel ?? ''}',
                      ?item.values.comment,
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${item.values.rating}/9',
                        style: theme.textTheme.titleMedium,
                      ),
                      Checkbox(
                        value: item.included,
                        semanticLabel: context.textFor(
                          'Сохранить этап ${item.step + 1}, ${context.practiceTitle(item.practice)}',
                          'Save step ${item.step + 1}, ${context.practiceTitle(item.practice)}',
                        ),
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => item.included = value!),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum _RowState { plan, current, done, skipped }

class _PlanRow extends StatelessWidget {
  const _PlanRow({
    required this.number,
    required this.interval,
    required this.editable,
    required this.onEditTicks,
    required this.practice,
    required this.seconds,
    required this.state,
    required this.last,
  });

  final int number;
  final int? interval;
  final bool editable;
  final VoidCallback? onEditTicks;
  final Practice practice;
  final int seconds;
  final _RowState state;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = switch (state) {
      _RowState.current => colors.accentInk,
      _RowState.done || _RowState.skipped => colors.onSurfaceVariant,
      _RowState.plan => colors.onSurface,
    };
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(
                bottom: BorderSide(color: colors.outlineVariant, width: 1),
              ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: switch (state) {
              _RowState.done => Icon(
                Icons.check_rounded,
                color: colors.secondary,
                size: 22,
              ),
              _RowState.skipped => Icon(
                Icons.skip_next_rounded,
                color: color,
                size: 22,
              ),
              _ => HandNumber('$number', size: 26, color: color),
            },
          ),
          const SizedBox(width: Space.s),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.practiceTitle(practice),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: color,
                    decoration: state == _RowState.done
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                if (interval != null)
                  Text(
                    context.textFor(
                      'Тики каждые $interval с',
                      'Ticks every $interval s',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: Space.xs),
          Text(
            state == _RowState.skipped
                ? context.textFor('Пропущено', 'Skipped')
                : seconds == 0 && state != _RowState.done
                ? context.textFor('по готовности', 'until done')
                : context.minutesText(roundedMinutes(seconds)),
            style: theme.textTheme.bodyMedium?.copyWith(color: color),
          ),
          if (editable)
            IconButton(
              tooltip: context.textFor(
                'Тики этапа $number',
                'Step $number ticks',
              ),
              onPressed: onEditTicks,
              icon: Icon(
                interval == null
                    ? Icons.volume_off_outlined
                    : Icons.volume_up_outlined,
              ),
            ),
        ],
      ),
    );
  }
}

class _StepEdit {
  const _StepEdit({
    required this.minutes,
    required this.startTime,
    this.amount,
    this.rating = defaultRating,
    this.comment,
    this.makePlan = false,
  });

  final int? minutes;
  final int? amount;
  final int rating;
  final String? comment;
  final bool makePlan;
  final TimeOfDay startTime;
}

/// Corrections of one step: its time, rating, amount and comment.
class _StepSheet extends StatefulWidget {
  const _StepSheet({required this.item, required this.plannedSeconds});

  final _Done item;
  final int plannedSeconds;

  @override
  State<_StepSheet> createState() => _StepSheetState();
}

class _StepSheetState extends State<_StepSheet> {
  late TimeOfDay _startTime = widget.item.values.startTime;
  late int? _minutes = widget.item.values.minutes;
  late int? _amount = widget.item.values.amount;
  late int _rating = widget.item.values.rating;
  late final _comment = TextEditingController(text: widget.item.values.comment);
  late bool _makePlan = widget.item.values.makePlan;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final practice = widget.item.practice;
    final planned = widget.plannedSeconds ~/ 60;
    final changed = _minutes != null && _minutes! > 0 && _minutes != planned;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.l,
        0,
        Space.l,
        Space.l + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeading(
              context.practiceTitle(practice),
              detail: planned == 0
                  ? context.textFor('по готовности', 'until done')
                  : context.textFor(
                      'по плану ${context.minutesText(planned)}',
                      'planned ${context.minutesText(planned)}',
                    ),
            ),
            const SizedBox(height: Space.m),
            StartTimeField(
              time: _startTime,
              onChanged: (time) => setState(() => _startTime = time),
            ),
            NumberPickerField(
              label: context.textFor('Длительность', 'Duration'),
              value: _minutes,
              suffix: context.textFor('мин', 'min'),
              maximum: 0x7fffffff ~/ 60,
              onChanged: (value) => setState(() => _minutes = value?.toInt()),
            ),
            if (practice.metric == PointsSource.quantity ||
                practice.metric == PointsSource.kilometers) ...[
              const SizedBox(height: Space.s),
              NumberPickerField(
                label:
                    practice.unitLabel ??
                    context.textFor('Расстояние, км', 'Distance, km'),
                value: _amount,
                maximum: 99999999,
                optional: true,
                onChanged: (value) => setState(() => _amount = value?.toInt()),
              ),
            ],
            SectionLabel(context.textFor('Оценка', 'Rating')),
            RatingPicker(
              value: _rating,
              onChanged: (value) => setState(() => _rating = value),
            ),
            const SizedBox(height: Space.m),
            TextField(
              controller: _comment,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: context.textFor('Комментарий', 'Comment'),
              ),
            ),
            if (changed && planned > 0)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _makePlan,
                onChanged: (value) => setState(() => _makePlan = value!),
                title: Text(
                  context.textFor(
                    'Сделать ${context.minutesText(_minutes!)} планом занятия',
                    'Make ${context.minutesText(_minutes!)} the plan',
                  ),
                ),
              ),
            const SizedBox(height: Space.m),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                _StepEdit(
                  minutes: _minutes,
                  startTime: _startTime,
                  amount: _amount,
                  rating: _rating,
                  comment: _comment.text.trim().isEmpty
                      ? null
                      : _comment.text.trim(),
                  makePlan: changed && _makePlan,
                ),
              ),
              child: Text(context.textFor('Готово', 'Done')),
            ),
          ],
        ),
      ),
    );
  }
}
