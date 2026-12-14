import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dial.dart';
import 'diary.dart';
import 'diary_editor.dart';
import 'number_picker.dart';
import 'rating_picker.dart';
import 'ui.dart';

/// Manual logging uses the full plan. A stopped clock includes only the
/// completed prefix and the elapsed portion of the current step.
List<PracticeStep> performedSteps(List<PracticeStep> plan, int? elapsed) {
  if (elapsed == null) return plan;
  var remaining = elapsed;
  final performed = <PracticeStep>[];
  for (final step in plan) {
    if (remaining == 0 && performed.isNotEmpty) break;
    performed.add(
      PracticeStep(step.practiceId, math.min(step.seconds, remaining)),
    );
    if (remaining <= step.seconds) break;
    remaining -= step.seconds;
  }
  return performed;
}

class _StepEntry {
  _StepEntry(this.practice, int seconds) : minutes = roundedMinutes(seconds);
  final Practice practice;
  int minutes;
  int rating = defaultRating;
  int? amount;

  Map<String, Object?> row(DateTime? day, bool measured) => {
    'practice_id': practice.id,
    if (day != null) 'day': dayKey(day),
    'duration_seconds': minutes * 60,
    'measured': measured,
    'rating': rating,
    if (practice.metric == PointsSource.kilometers) 'distance_km': amount,
    if (practice.metric == PointsSource.quantity) ...{
      'quantity': amount,
      'unit_label': practice.unitLabel,
    },
  };
}

class CompositeScreen extends StatefulWidget {
  const CompositeScreen({
    required this.practice,
    required this.catalog,
    required this.store,
    required this.manual,
    required this.settingsFor,
    this.day,
    this.initialElapsed,
    super.key,
  });

  final Practice practice;
  final Map<String, Practice> catalog;
  final DiaryStore store;
  final bool manual;
  final TimerSettings Function(Practice) settingsFor;
  final DateTime? day;
  final int? initialElapsed;

  @override
  State<CompositeScreen> createState() => _CompositeScreenState();
}

class _CompositeScreenState extends State<CompositeScreen>
    with WidgetsBindingObserver {
  late final _plan = widget.practice.steps;
  late final _total = widget.practice.totalSeconds;
  late int _elapsed = widget.initialElapsed ?? 0;
  late bool _running = widget.initialElapsed != null;
  bool _busy = false;
  bool _reading = false;
  Timer? _pulse;
  List<_StepEntry>? _entries;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.manual) _entries = _drafts(null);
    if (_running) _watch();
  }

  @override
  void dispose() {
    _pulse?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  List<_StepEntry> _drafts(int? seconds) => [
    for (final step in performedSteps(_plan, seconds))
      _StepEntry(widget.catalog[step.practiceId]!, step.seconds),
  ];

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

  Future<void> _poll() async {
    if (_reading || _busy || !_running) return;
    _reading = true;
    try {
      final seconds = await widget.store.timerElapsed();
      if (!mounted || !_running || _busy) return;
      if (seconds != _elapsed) setState(() => _elapsed = seconds);
      if (seconds >= _total) {
        // Wait for the final spoken message, with a fallback if Android
        // terminated playback or the speech engine failed to call back.
        final ready =
            seconds >= _total + 18 ||
            (await widget.store.timerSession())?['announced'] == true;
        if (ready && mounted && _running && !_busy) await _stop();
      }
    } on PlatformException {
      // The next pulse retries after a transient channel error.
    } finally {
      _reading = false;
    }
  }

  Map<String, Object?> _timerStep(PracticeStep step) {
    final member = widget.catalog[step.practiceId]!;
    final settings = widget.settingsFor(member);
    return {
      ...step.toMap(),
      'title': context.practiceTitle(member),
      if (member.supportsTicks && settings.ticksEnabled)
        'intervalSeconds': settings.intervalSeconds,
    };
  }

  Future<void> _start() async {
    if (_busy || _running) return;
    setState(() => _busy = true);
    try {
      await widget.store.startTimer(
        practiceId: widget.practice.id,
        intervalSeconds: null,
        wakeSeconds: null,
        russian: context.russian,
        steps: _plan.map(_timerStep).toList(),
      );
      if (!mounted) return;
      setState(() => _running = true);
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

  Future<void> _stop({bool discard = false}) async {
    if (!_running || _busy) return;
    setState(() => _busy = true);
    try {
      final elapsed = await widget.store.finishTimer();
      if (!mounted) return;
      _pulse?.cancel();
      if (discard) {
        Navigator.pop(context, false);
        return;
      }
      setState(() {
        _running = false;
        _entries = _drafts(elapsed);
      });
    } on PlatformException {
      if (mounted) showTimerError(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    if (_busy) return;
    setState(() => _busy = true);
    final discard = await confirmDestructive(
      context,
      title: context.textFor('Отменить выполнение?', 'Discard this session?'),
      message: context.textFor(
        'Ни один этап не сохранится в дневнике.',
        'No steps will be saved to the diary.',
      ),
      confirm: context.textFor('Не сохранять', 'Discard'),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!discard) return;
    if (_running) {
      await _stop(discard: true);
    } else {
      Navigator.pop(context, false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.store.saveComposite(widget.practice.id, [
        for (final entry in _entries!) entry.row(widget.day, !widget.manual),
      ]);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showStorageError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final preview = entries == null && !_running;
    return PopScope<bool>(
      canPop: preview && !_busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !preview) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          title: OneLine(Text(context.practiceTitle(widget.practice))),
        ),
        bottomNavigationBar: BottomActionBar(
          children: [
            if (!preview)
              OutlinedButton(
                onPressed: _busy ? null : _cancel,
                child: Text(context.textFor('Отмена', 'Cancel')),
              ),
            FilledButton(
              onPressed: _busy
                  ? null
                  : preview
                  ? _start
                  : _running
                  ? _stop
                  : _save,
              child: Text(
                preview
                    ? context.textFor('Старт', 'Start')
                    : _running
                    ? context.textFor('Стоп', 'Stop')
                    : context.textFor('Сохранить', 'Save'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: entries == null ? _timer() : _review(entries),
        ),
      ),
    );
  }

  Widget _timer() {
    var index = 0;
    var left = _elapsed;
    while (index < _plan.length - 1 && left >= _plan[index].seconds) {
      left -= _plan[index].seconds;
      index++;
    }
    final current = _plan[index];
    final remaining = math.max(0, current.seconds - left);
    final clock =
        '${(remaining ~/ 60).toString().padLeft(2, '0')}:${(remaining % 60).toString().padLeft(2, '0')}';
    final title = context.practiceTitle(widget.catalog[current.practiceId]!);
    final side = math.min(272.0, MediaQuery.sizeOf(context).width * .68);
    return ListView(
      key: ValueKey(_running ? 'running' : 'plan'),
      padding: Space.page,
      children: [
        PageHeading(
          remaining == 0
              ? context.textFor('Практика завершена', 'Practice complete')
              : _running
              ? title
              : context.textFor('План занятия', 'Session plan'),
          detail: _running
              ? context.textFor(
                  'Этап ${index + 1} из ${_plan.length}',
                  'Step ${index + 1} of ${_plan.length}',
                )
              : context.minutesText(_total ~/ 60),
        ),
        if (_running) ...[
          const SizedBox(height: Space.l),
          Center(
            child: DialFace(
              side: side,
              arc: remaining / current.seconds,
              child: SizedBox(
                width: side * .62,
                child: FittedBox(child: HandNumber(clock, size: 60)),
              ),
            ),
          ),
          const SizedBox(height: Space.l),
        ],
        for (final (i, step) in _plan.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: i < index
                ? const Icon(Icons.check_rounded)
                : HandNumber('${i + 1}', size: 28),
            selected: _running && i == index,
            title: Text(
              context.practiceTitle(widget.catalog[step.practiceId]!),
            ),
            trailing: Text(context.minutesText(step.seconds ~/ 60)),
          ),
      ],
    );
  }

  Widget _review(List<_StepEntry> entries) => ListView(
    key: const ValueKey('review'),
    padding: Space.page,
    children: [
      PageHeading(
        context.textFor('Сохранить занятия', 'Review entries'),
        detail: widget.day == null
            ? context.textFor('Сегодня', 'Today')
            : context.fullDate(widget.day!),
      ),
      for (final (index, entry) in entries.indexed)
        Padding(
          padding: const EdgeInsets.only(top: Space.m),
          child: Sheet(
            padding: const EdgeInsets.all(Space.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${index + 1}. ${context.practiceTitle(entry.practice)}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: Space.s),
                NumberPickerField(
                  label: context.textFor('Длительность', 'Duration'),
                  value: entry.minutes,
                  suffix: context.textFor('мин', 'min'),
                  maximum: 0x7fffffff ~/ 60,
                  enabled: !_busy,
                  onChanged: (value) =>
                      setState(() => entry.minutes = value!.toInt()),
                ),
                if (entry.practice.metric == PointsSource.quantity ||
                    entry.practice.metric == PointsSource.kilometers) ...[
                  const SizedBox(height: Space.s),
                  NumberPickerField(
                    label:
                        entry.practice.unitLabel ??
                        context.textFor('Расстояние, км', 'Distance, km'),
                    value: entry.amount,
                    maximum: 99999999,
                    optional: true,
                    enabled: !_busy,
                    onChanged: (value) =>
                        setState(() => entry.amount = value?.toInt()),
                  ),
                ],
                const SizedBox(height: Space.s),
                RatingPicker(
                  value: entry.rating,
                  onChanged: _busy
                      ? null
                      : (rating) => setState(() => entry.rating = rating),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
