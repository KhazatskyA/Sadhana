import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'dial.dart';
import 'diary.dart';
import 'number_picker.dart';
import 'rating_picker.dart';
import 'ui.dart';

Future<bool> editEntry(
  BuildContext context,
  DiaryStore store,
  Practice practice, {
  DiaryEntry? existing,
  String? alarmId,
  DateTime? newEntryDay,
  int? measuredMinutes,
  DateTime? started,
}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EntryEditor(
          store: store,
          practice: practice,
          existing: existing,
          alarmId: alarmId,
          newEntryDay: newEntryDay,
          measuredMinutes: measuredMinutes,
          started: started,
        ),
      ),
    ) ??
    false;

Future<bool> confirmEntryDeletion(BuildContext context) => confirmDestructive(
  context,
  title: context.textFor('Удалить запись?', 'Delete this entry?'),
  message: context.textFor(
    'Запись и её очки исчезнут из дневника.',
    'The entry and its points will be removed from the diary.',
  ),
  confirm: context.textFor('Удалить', 'Delete'),
);

class StartTimeField extends StatelessWidget {
  const StartTimeField({
    required this.time,
    required this.onChanged,
    super.key,
  });

  final TimeOfDay time;
  final ValueChanged<TimeOfDay>? onChanged;

  @override
  Widget build(BuildContext context) {
    final label = context.textFor('Время начала', 'Start time');
    return PickerFieldRow(
      label: label,
      value: time.format(context),
      onTap: onChanged == null
          ? null
          : () async {
              FocusScope.of(context).unfocus();
              final value = await showTimePicker(
                context: context,
                initialTime: time,
                helpText: label,
              );
              if (value != null && context.mounted) onChanged?.call(value);
            },
    );
  }
}

class EntryEditor extends StatefulWidget {
  const EntryEditor({
    required this.store,
    required this.practice,
    this.existing,
    this.alarmId,
    this.newEntryDay,
    this.measuredMinutes,
    this.started,
    super.key,
  });

  final DiaryStore store;
  final Practice practice;
  final DiaryEntry? existing;
  final String? alarmId;
  final DateTime? newEntryDay;
  final int? measuredMinutes;
  final DateTime? started;

  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor> {
  final _form = GlobalKey<FormState>();
  late final _started = widget.started ?? DateTime.now();
  late TimeOfDay _startTime =
      widget.existing?.startTime ?? TimeOfDay.fromDateTime(_started);
  late int _rating = widget.existing?.rating ?? defaultRating;
  late final bool _measured =
      widget.measuredMinutes != null || widget.existing?.measured == true;
  late int? _minutes =
      widget.measuredMinutes ?? widget.existing?.durationMinutes;
  late int? _distance = widget.existing?.distance;
  late int? _quantity = widget.existing?.quantity;
  late final _comment = TextEditingController(text: widget.existing?.comment);
  late final _entryDay = switch (widget.existing) {
    final entry? => DateTime.parse('${entry.day}T00:00:00Z'),
    null => widget.newEntryDay ?? calendarDay(_started),
  };
  bool _busy = false;
  Timer? _dateCheck;

  String? get _unitLabel =>
      widget.existing?.unitLabel ?? widget.practice.unitLabel;

  bool get _readOnly {
    return !canEditEntryOn(dayKey(_entryDay), calendarDay(DateTime.now()));
  }

  @override
  void initState() {
    super.initState();
    if (!_readOnly) {
      _dateCheck = Timer.periodic(const Duration(seconds: 3), (timer) {
        if (_readOnly) {
          timer.cancel();
          setState(() {});
        }
      });
    }
  }

  @override
  void dispose() {
    _dateCheck?.cancel();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() update) async {
    if (_busy || _readOnly) return;
    setState(() => _busy = true);
    try {
      await update();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showStorageError(context, error);
    }
  }

  Future<void> _save() async {
    if (_busy || _readOnly || !_form.currentState!.validate()) return;
    final comment = _comment.text.trim();
    await _run(
      () => widget.store.save(
        practice: widget.practice,
        rating: _rating,
        editing: widget.existing,
        alarmId: widget.alarmId,
        newEntryDay: _entryDay,
        startTime: _startTime,
        measured: _measured,
        durationMinutes: _minutes,
        distance: _distance,
        quantity: _quantity,
        unitLabel: _quantity == null ? null : _unitLabel,
        comment: comment.isEmpty ? null : comment,
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final confirmed = await confirmEntryDeletion(context);
    if (confirmed == true && mounted) {
      await _run(() => widget.store.delete(widget.existing!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final practice = widget.practice;
    final day = _entryDay;
    final readOnly = _readOnly;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: OneLine(
            Text(
              widget.existing == null
                  ? context.textFor('Новое выполнение', 'New entry')
                  : readOnly
                  ? context.textFor('Выполнение', 'Practice entry')
                  : context.textFor('Редактирование', 'Edit entry'),
            ),
          ),
          actions: [
            if (widget.existing != null && !readOnly)
              IconButton(
                tooltip: context.textFor('Удалить запись', 'Delete entry'),
                onPressed: _busy ? null : _confirmDelete,
                icon: DoodleIcon(Doodle.trash, color: colors.error),
              ),
            const SizedBox(width: Space.xs),
          ],
        ),
        bottomNavigationBar: readOnly
            ? null
            : BottomActionBar(
                children: [
                  if (widget.existing == null)
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.pop(context, false),
                      child: Text(context.textFor('Отмена', 'Cancel')),
                    ),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: Text(context.textFor('Сохранить', 'Save')),
                  ),
                ],
              ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Form(
            key: _form,
            child: ListView(
              padding: Space.page,
              children: [
                Row(
                  children: [
                    PracticeMark(practice, size: 48),
                    const SizedBox(width: Space.m),
                    Expanded(
                      child: PageHeading(
                        context.practiceTitle(practice),
                        detail: day == calendarDay(DateTime.now())
                            ? context.textFor('Сегодня', 'Today')
                            : context.fullDate(day),
                      ),
                    ),
                  ],
                ),
                if (readOnly) ...[
                  const SizedBox(height: Space.l),
                  Sheet(
                    padding: const EdgeInsets.all(Space.m),
                    child: Row(
                      children: [
                        Icon(Icons.lock_outline_rounded, color: colors.outline),
                        const SizedBox(width: Space.m),
                        Expanded(
                          child: Text(
                            context.textFor(
                              'Изменять можно только записи за сегодня и вчера.',
                              'Only today’s and yesterday’s entries can be changed.',
                            ),
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: Space.m),
                StartTimeField(
                  time: _startTime,
                  onChanged: readOnly || _busy
                      ? null
                      : (time) => setState(() => _startTime = time),
                ),
                SectionLabel(context.textFor('Оценка', 'Rating')),
                if (readOnly)
                  Text('$_rating / 9', style: theme.textTheme.headlineSmall)
                else
                  RatingPicker(
                    value: _rating,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _rating = value),
                  ),
                if (_minutes != null ||
                    _distance != null ||
                    _quantity != null ||
                    !readOnly &&
                        (practice.usesMinutes ||
                            practice.metric == PointsSource.kilometers ||
                            practice.metric == PointsSource.quantity))
                  SectionLabel(context.textFor('Детали', 'Details')),
                if (_minutes != null || !readOnly && practice.usesMinutes) ...[
                  if (readOnly)
                    Sheet(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        leading: const Icon(Icons.timer_outlined),
                        title: Text(
                          context.textFor('Длительность', 'Duration'),
                        ),
                        subtitle: Text(switch (_minutes) {
                          final int minutes => context.minutesText(minutes),
                          null => context.textFor('Нет данных', 'No data'),
                        }),
                      ),
                    )
                  else if (_measured ||
                      (widget.existing?.durationMinutes ?? 0) > 99)
                    NumberPickerField(
                      label: context.textFor('Длительность', 'Duration'),
                      suffix: context.textFor('мин', 'min'),
                      value: _minutes,
                      maximum: 0x7fffffff,
                      enabled: !_busy,
                      onChanged: (value) =>
                          setState(() => _minutes = value!.toInt()),
                    )
                  else
                    NumberPickerField.twoDigits(
                      label: context.textFor(
                        'Длительность, мин',
                        'Duration, min',
                      ),
                      value: _minutes,
                      enabled: !_busy,
                      onChanged: (value) =>
                          setState(() => _minutes = value?.toInt()),
                    ),
                  const SizedBox(height: Space.m),
                ],
                if (_distance != null ||
                    !readOnly &&
                        practice.metric == PointsSource.kilometers) ...[
                  NumberPickerField(
                    label: context.textFor('Расстояние', 'Distance'),
                    suffix: context.textFor('км', 'km'),
                    value: _distance,
                    maximum: 99999999,
                    optional: true,
                    enabled: !readOnly && !_busy,
                    onChanged: (value) =>
                        setState(() => _distance = value?.toInt()),
                  ),
                  const SizedBox(height: Space.m),
                ],
                if (_quantity != null ||
                    !readOnly && practice.metric == PointsSource.quantity) ...[
                  NumberPickerField(
                    label:
                        _unitLabel ?? context.textFor('Количество', 'Amount'),
                    value: _quantity,
                    maximum: 99999999,
                    optional: true,
                    enabled: !readOnly && !_busy,
                    onChanged: (value) =>
                        setState(() => _quantity = value?.toInt()),
                  ),
                  const SizedBox(height: Space.m),
                ],
                if (!readOnly || _comment.text.isNotEmpty) ...[
                  SectionLabel(
                    context.textFor('Заметка', 'Note'),
                    padding: const EdgeInsets.fromLTRB(0, Space.m, 0, Space.s),
                  ),
                  TextFormField(
                    controller: _comment,
                    readOnly: readOnly,
                    enabled: !_busy,
                    minLines: 3,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: context.textFor(
                        'Как прошла практика?',
                        'How did it go?',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> requestAlarmPermission(
  BuildContext context,
  DiaryStore store, {
  bool composite = false,
  bool reminder = false,
}) async {
  final open = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: OneLine(
        Text(
          reminder
              ? context.textFor('Напоминание', 'Reminder')
              : composite
              ? context.textFor('Сигналы этапов', 'Step alerts')
              : context.textFor('Сигнал пробуждения', 'Wake-up alarm'),
        ),
      ),
      content: Text(
        reminder
            ? context.textFor(
                'Разрешите точные будильники в настройках Android. Затем вернитесь и включите напоминание.',
                'Allow exact alarms in Android settings, then return and enable the reminder.',
              )
            : context.textFor(
                'Разрешите Sadhana устанавливать точные будильники в настройках Android. Затем вернитесь и нажмите «Старт».',
                'Allow Sadhana to set exact alarms in Android settings. Then return and tap Start.',
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.textFor('Отмена', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(context.textFor('Настройки', 'Settings')),
        ),
      ],
    ),
  );
  if (open != true || !context.mounted) return;
  try {
    await store.openAlarmSettings();
  } on PlatformException {
    if (context.mounted) showTimerError(context);
  }
}

void showTimerError(BuildContext context) {
  UiSounds.play(UiSound.error);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        context.textFor(
          'Ошибка таймера. Попробуйте ещё раз.',
          'Timer error. Try again.',
        ),
      ),
    ),
  );
}

/// Back, Cancel and navigation from an alarm all go through the same exit.
abstract class TimerPageState<T extends StatefulWidget> extends State<T> {
  bool get timerRunning;
  bool get timerBusy;
  DiaryStore get timerStore;

  bool _exiting = false;
  bool get exiting => _exiting;

  void onTimerPop(bool didPop, Object? result) {
    if (!didPop) unawaited(requestExit());
  }

  Future<bool> requestExit() async {
    final route = ModalRoute.of(context);
    if (_exiting || timerBusy || route == null || !route.isCurrent) {
      return false;
    }
    setState(() => _exiting = true);
    try {
      if (timerRunning) {
        final discard = await confirmDestructive(
          context,
          title: context.textFor('Отменить таймер?', 'Discard this session?'),
          message: context.textFor(
            'Таймер остановится. Результаты занятия не сохранятся в дневнике.',
            'The timer will stop. This session will not be saved to your diary.',
          ),
          cancel: context.textFor('Остаться', 'Stay'),
          confirm: context.textFor('Выйти', 'Discard'),
        );
        if (!mounted || !discard) return false;
        await timerStore.finishTimer();
        if (!mounted) return false;
      }
      // An alarm can push the next timer once the previous page has popped.
      Navigator.of(context).pop();
      await route.popped;
      return true;
    } on PlatformException {
      if (mounted) showTimerError(context);
      return false;
    } finally {
      // Keep polling suspended during the route’s exit animation.
      if (mounted && route.isCurrent) setState(() => _exiting = false);
    }
  }
}

class TimerScreen extends StatefulWidget {
  const TimerScreen({
    required this.practice,
    required this.store,
    required this.settings,
    required this.onSettingsChanged,
    this.audioNames = const [],
    this.onAudioChanged,
    this.resuming = false,
    this.alarmId,
    this.autostart = false,
    this.initialElapsed = 0,
    this.sessionWake,
    this.focus = TimerFocus.minutes,
    this.onFocusChanged,
    super.key,
  });

  final Practice practice;
  final DiaryStore store;
  final TimerFocus focus;
  final ValueChanged<TimerFocus>? onFocusChanged;
  final TimerSettings settings;
  final ValueChanged<TimerSettings> onSettingsChanged;
  final List<String> audioNames;
  final ValueChanged<List<String>>? onAudioChanged;
  final bool resuming;
  final String? alarmId;
  final bool autostart;
  final int initialElapsed;

  /// The end of the countdown of a resumed session (seconds after its
  /// start), as the session keeps it: it may have been moved since the
  /// practice's own settings were saved.
  final ({int? seconds})? sessionWake;

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends TimerPageState<TimerScreen>
    with WidgetsBindingObserver {
  @override
  bool get timerRunning => _running;
  @override
  bool get timerBusy => _busy;
  @override
  DiaryStore get timerStore => widget.store;

  final _form = GlobalKey<FormState>();
  late int _interval = widget.settings.intervalSeconds;

  /// The countdown set before the start: minutes and seconds (0–59).
  late int _wakeMinutes = widget.settings.wakeMinutes;
  late int _wakeSeconds = widget.settings.wakeSeconds;

  int get _wakeTotal => _wakeMinutes * 60 + _wakeSeconds;
  late bool _ticksEnabled =
      widget.practice.supportsTicks && widget.settings.ticksEnabled;
  late bool _wakeEnabled = widget.sessionWake == null
      ? widget.settings.wakeEnabled
      : widget.sessionWake!.seconds != null;

  /// While timing: when the countdown ends, in seconds after the start
  /// (the wake-up alarm rings then); null without a countdown.
  int? _target;

  /// The end the running session has in Android, to go back to if moving
  /// it fails.
  int? _sessionTarget;

  /// The dial is being turned before the start: the countdown shows even
  /// if it is not switched on yet (that happens when the finger lifts, so
  /// the form under the dial does not jump mid-turn).
  bool _turningDial = false;
  late List<String> _audioNames = widget.audioNames;
  Timer? _pulse;
  late int _elapsedSeconds = widget.initialElapsed;
  late bool _running = widget.resuming;
  late TimerFocus _focus = widget.focus;

  /// Swaps which part of the time is inked in full, and remembers it.
  void _toggleFocus() {
    final focus = _focus == TimerFocus.minutes
        ? TimerFocus.seconds
        : TimerFocus.minutes;
    setState(() => _focus = focus);
    widget.onFocusChanged?.call(focus);
    unawaited(
      widget.store.setTimerFocus(focus).catchError((Object error) {
        if (mounted) showStorageError(context, error);
      }),
    );
  }

  bool _busy = false;

  String get _elapsedText => _clock(_elapsedSeconds);

  static String _clock(int totalSeconds) {
    final time = Duration(seconds: totalSeconds);
    final minutes = (time.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (time.inSeconds % 60).toString().padLeft(2, '0');
    final hours = time.inHours;
    return hours == 0
        ? '$minutes:$seconds'
        : '${hours.toString().padLeft(2, '0')}:$minutes:$seconds';
  }

  /// The countdown as minutes and seconds only (75:00, not 01:15:00), as the
  /// dial sets it: the swap between the two parts keeps working past an
  /// hour.
  static String _countdown(int totalSeconds) =>
      '${(totalSeconds ~/ 60).toString().padLeft(2, '0')}:'
      '${(totalSeconds % 60).toString().padLeft(2, '0')}';

  /// Seconds left on the countdown (below zero once it has run out), or
  /// null when the timer simply counts up. Before the start: the time set.
  int? get _left => _running
      ? (_target == null ? null : _target! - _elapsedSeconds)
      : (_wakeEnabled || _turningDial ? _wakeTotal : null);

  /// What the dial shows: the countdown, then the time over it; or the time
  /// gone when nothing is set.
  String get _dialText {
    final left = _left;
    if (left == null) return _elapsedText;
    return left >= 0 ? _countdown(left) : '+${_clock(-left)}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_running) {
      _target =
          widget.sessionWake?.seconds ?? (_wakeEnabled ? _wakeTotal : null);
      _wakeEnabled = _target != null;
    }
    _sessionTarget = _target;
    if (_running) _updateDisplay();
    if (!_running && widget.autostart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) _start();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _updateDisplay();

  void _updateDisplay() {
    _pulse?.cancel();
    if (!_running ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    unawaited(_readElapsed());
    _pulse = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => unawaited(_readElapsed()),
    );
  }

  Future<void> _readElapsed() async {
    if (exiting) return;
    try {
      final elapsed = await widget.store.timerElapsed();
      if (mounted && _running && elapsed > _elapsedSeconds) {
        setState(() => _elapsedSeconds = elapsed);
      }
    } on PlatformException {
      // A later refresh or the final measurement can still succeed.
    }
  }

  Future<void> _start() async {
    if (_busy || _running || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final settings = TimerSettings(
      ticksEnabled: _ticksEnabled,
      intervalSeconds: _interval,
      wakeEnabled: _wakeEnabled,
      wakeMinutes: _wakeMinutes,
      wakeSeconds: _wakeSeconds,
    );
    setState(() => _busy = true);
    try {
      await widget.store.setTimerSettings(widget.practice.id, settings);
      if (!mounted) return;
      widget.onSettingsChanged(settings);
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        showStorageError(context, error);
      }
      return;
    }

    try {
      await widget.store.startTimer(
        practiceId: widget.practice.id,
        alarmId: widget.alarmId,
        intervalSeconds: settings.ticksEnabled
            ? settings.intervalSeconds
            : null,
        wakeSeconds: settings.wakeEnabled ? settings.wakeTotalSeconds : null,
        russian: context.russian,
      );
      if (!mounted) {
        await widget.store.finishTimer();
        return;
      }
      UiSounds.play(UiSound.start);
      setState(() {
        _running = true;
        _busy = false;
        _target = settings.wakeEnabled ? settings.wakeTotalSeconds : null;
        _sessionTarget = _target;
      });
      _updateDisplay();
    } on PlatformException catch (error) {
      if (!mounted) return;
      if (error.code == 'alarm_permission') {
        await requestAlarmPermission(context, widget.store);
      } else {
        showTimerError(context);
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The dial was turned to [seconds] left: before the start that is the
  /// countdown to set; while timing the countdown ends that far from now.
  void _turnWake(int seconds) => setState(() {
    if (_running) {
      _target = _elapsedSeconds + seconds;
      _wakeEnabled = true;
    } else {
      _wakeMinutes = seconds ~/ 60;
      _wakeSeconds = seconds % 60;
      _turningDial = true;
    }
  });

  /// Turning the dial ended: before the start it just switches the
  /// countdown on; while timing it moves the session's alarm in Android too.
  Future<void> _settleWake() async {
    if (!_running) {
      setState(() {
        _wakeEnabled = true;
        _turningDial = false;
      });
      return;
    }
    final target = _target;
    if (target == _sessionTarget) return;
    try {
      await widget.store.setTimerWake(target);
      _sessionTarget = target;
      UiSounds.play(UiSound.save);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _target = _sessionTarget;
        _wakeEnabled = _sessionTarget != null;
      });
      if (error.code == 'alarm_permission') {
        await requestAlarmPermission(context, widget.store);
      } else {
        showTimerError(context);
      }
    }
  }

  /// What the running signals do and when the alarm rings. They are set
  /// before the start, so here they are only explained.
  Future<void> _showSignals() => showModalBottomSheet<void>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final left = (_target ?? 0) - _elapsedSeconds;
      final at = TimeOfDay.fromDateTime(
        DateTime.now().add(Duration(seconds: left)),
      ).format(context);
      Widget row(Doodle doodle, String title, String detail) => ListTile(
        leading: DoodleIcon(doodle, size: 28, color: colors.accentInk),
        title: Text(title),
        subtitle: Text(detail),
      );
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: OneLine(
                Text(
                  context.textFor('Сигналы практики', 'Practice signals'),
                  style: theme.textTheme.headlineSmall,
                ),
              ),
            ),
            if (_ticksEnabled)
              row(
                Doodle.bell,
                context.textFor(
                  'Тики каждые $_interval с',
                  'Ticks every $_interval s',
                ),
                context.textFor(
                  'Слышны и при заблокированном экране.',
                  'They play while the screen is locked too.',
                ),
              ),
            if (_wakeEnabled)
              row(
                Doodle.alarm,
                context.textFor('Сигнал пробуждения', 'Wake-up alarm'),
                left > 0
                    ? context.textFor(
                        'Прозвенит в $at, через ${(left / 60).ceil()} мин.',
                        'Rings at $at, in ${(left / 60).ceil()} min.',
                      )
                    : context.textFor('Уже прозвенел.', 'It has already rung.'),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.l,
                Space.s,
                Space.l,
                Space.l,
              ),
              child: Text(
                context.textFor(
                  'Сигнал можно передвинуть, повернув циферблат. '
                      'Тики меняются перед следующим стартом.',
                  'Turn the dial to move the alarm. '
                      'Ticks change before the next start.',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Future<void> _finish() async {
    if (_busy || exiting || !_running) return;
    setState(() => _busy = true);
    try {
      final session = await widget.store.timerSession();
      final elapsed = await widget.store.finishTimer();
      final wall = session?['startedWall'] as int? ?? 0;
      final started = wall > 0
          ? DateTime.fromMillisecondsSinceEpoch(wall)
          : DateTime.now().subtract(Duration(seconds: elapsed));
      if (!mounted) return;
      _running = false;
      _pulse?.cancel();
      Navigator.of(
        context,
      ).pop((minutes: roundedMinutes(elapsed), started: started));
    } on PlatformException {
      if (!mounted) return;
      setState(() => _busy = false);
      showTimerError(context);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulse?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final running = _running;
    final onAudioChanged = widget.onAudioChanged;
    final editable = !running && !_busy;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ticks = widget.practice.supportsTicks;
    final roomy = MediaQuery.sizeOf(context).height >= 700;

    // A running setting under the dial, on its own strip of kraft paper;
    // tapping it shows the details.
    var strips = 0;
    Widget signal(Doodle doodle, String text) {
      final index = strips++;
      return Padding(
        padding: const EdgeInsets.only(top: Space.s),
        child: KraftStrip(
          onTap: _showSignals,
          angle: index.isEven ? -0.008 : 0.006,
          seed: 41 + index * 17,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.l,
              vertical: Space.m,
            ),
            child: Row(
              children: [
                DoodleIcon(doodle, size: 26, color: colors.onSurface),
                const SizedBox(width: Space.m),
                Expanded(
                  child: ButtonLabel(
                    text,
                    style: theme.textTheme.bodyLarge?.copyWith(fontSize: 17),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final wakeLeft = (_target ?? 0) - _elapsedSeconds;

    return PopScope(
      canPop: editable,
      onPopInvokedWithResult: onTimerPop,
      child: Scaffold(
        appBar: AppBar(
          title: OneLine(
            Text(
              context.practiceTitle(widget.practice),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          actions: [
            if (!running)
              PracticeAudioButton(
                store: widget.store,
                practice: widget.practice,
                names: _audioNames,
                enabled: editable,
                onChanged: (names) {
                  onAudioChanged?.call(names);
                  if (mounted) setState(() => _audioNames = names);
                },
              ),
            const SizedBox(width: Space.xs),
          ],
        ),
        bottomNavigationBar: BottomActionBar(
          children: [
            OutlinedButton(
              onPressed: _busy || exiting ? null : requestExit,
              child: Text(context.textFor('Отмена', 'Cancel')),
            ),
            FilledButton.icon(
              onPressed: _busy || exiting
                  ? null
                  : running
                  ? _finish
                  : _start,
              icon: Icon(
                running ? Icons.stop_rounded : Icons.play_arrow_rounded,
              ),
              label: Text(
                running
                    ? context.textFor('Стоп', 'Stop')
                    : context.textFor('Старт', 'Start'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Form(
            key: _form,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  Space.l,
                  Space.xs,
                  Space.l,
                  Space.s,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - Space.xs - Space.s,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _IntrinsicHeight(
                            height: roomy ? 240 : 88,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: _TimerDial(
                                    practice: widget.practice,
                                    elapsedSeconds: _elapsedSeconds,
                                    text: _dialText,
                                    leftSeconds: _left,
                                    focus: _focus,
                                    onToggleFocus: _toggleFocus,
                                    running: running,
                                    // Turning the dial sets the countdown,
                                    // before the start and while timing; the
                                    // wake-up alarm rings at its end.
                                    onWakeTurn: _busy ? null : _turnWake,
                                    // Before the start the dial turns the
                                    // part of the time inked in full.
                                    turnSeconds:
                                        !running &&
                                        _focus == TimerFocus.seconds,
                                    onWakeTurnEnd: _busy
                                        ? null
                                        : () => unawaited(_settleWake()),
                                  ),
                                ),
                                if (running &&
                                    (_ticksEnabled || _wakeEnabled)) ...[
                                  const SizedBox(height: Space.m),
                                  if (_ticksEnabled)
                                    signal(
                                      Doodle.bell,
                                      context.textFor(
                                        'Тики каждые $_interval с',
                                        'Ticks every $_interval s',
                                      ),
                                    ),
                                  if (_wakeEnabled)
                                    signal(
                                      Doodle.alarm,
                                      // The dial shows how long; the strip
                                      // says when, by the clock.
                                      wakeLeft > 0
                                          ? context.textFor(
                                              'Сигнал в ${TimeOfDay.fromDateTime(DateTime.now().add(Duration(seconds: wakeLeft))).format(context)}',
                                              'Alarm at ${TimeOfDay.fromDateTime(DateTime.now().add(Duration(seconds: wakeLeft))).format(context)}',
                                            )
                                          : context.textFor(
                                              'Сигнал прозвенел',
                                              'Alarm has rung',
                                            ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (!running) ...[
                          const SizedBox(height: Space.s),
                          Sheet(
                            padding: const EdgeInsets.symmetric(
                              vertical: Space.xs,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (ticks)
                                  SwitchListTile(
                                    secondary: DoodleIcon(
                                      Doodle.bell,
                                      size: 26,
                                      color: colors.accentInk,
                                    ),
                                    title: Text(
                                      context.textFor(
                                        'Интервальные тики',
                                        'Interval ticks',
                                      ),
                                    ),
                                    value: _ticksEnabled,
                                    onChanged: editable
                                        ? (value) => setState(
                                            () => _ticksEnabled = value,
                                          )
                                        : null,
                                  ),
                                if (_ticksEnabled)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      Space.l,
                                      Space.xs,
                                      Space.l,
                                      Space.s,
                                    ),
                                    child: NumberPickerField(
                                      label: context.textFor(
                                        'Интервал сигнала',
                                        'Sound interval',
                                      ),
                                      suffix: context.textFor('сек', 'sec'),
                                      value: _interval,
                                      minimum: 1,
                                      maximum: 0x7fffffff,
                                      enabled: editable,
                                      onChanged: (value) => setState(
                                        () => _interval = value!.toInt(),
                                      ),
                                    ),
                                  ),
                                if (_ticksEnabled)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      Space.l,
                                      0,
                                      Space.l,
                                      Space.s,
                                    ),
                                    child: Text(
                                      context.textFor(
                                        'Тики слышны при блокировке экрана и расходуют заряд.',
                                        'Ticks play when the screen is locked and use battery.',
                                      ),
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                if (ticks)
                                  const SketchDivider(
                                    indent: Space.l,
                                    endIndent: Space.l,
                                  ),
                                SwitchListTile(
                                  secondary: DoodleIcon(
                                    Doodle.alarm,
                                    size: 26,
                                    color: colors.accentInk,
                                  ),
                                  title: Text(
                                    context.textFor(
                                      'Сигнал пробуждения',
                                      'Wake-up alarm',
                                    ),
                                  ),
                                  value: _wakeEnabled,
                                  onChanged: editable
                                      ? (value) =>
                                            setState(() => _wakeEnabled = value)
                                      : null,
                                ),
                                if (_wakeEnabled)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      Space.l,
                                      Space.xs,
                                      Space.l,
                                      Space.s,
                                    ),
                                    child: NumberPickerField(
                                      label: context.textFor(
                                        'Подать сигнал через',
                                        'Sound alarm after',
                                      ),
                                      suffix: context.textFor('мин', 'min'),
                                      value: _wakeMinutes,
                                      // Seconds set on the dial allow zero
                                      // minutes; the alarm needs some time.
                                      minimum: _wakeSeconds > 0 ? 0 : 1,
                                      maximum: 0x7fffffff,
                                      enabled: editable,
                                      onChanged: (value) => setState(
                                        () => _wakeMinutes = value!.toInt(),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The same local playlist is used by the timer and every occurrence of a step.
class PracticeAudioButton extends StatelessWidget {
  const PracticeAudioButton({
    required this.store,
    required this.practice,
    required this.names,
    required this.onChanged,
    this.enabled = true,
    super.key,
  });

  final DiaryStore store;
  final Practice practice;
  final List<String> names;
  final ValueChanged<List<String>> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.textFor('Аудио практики', 'Practice audio'),
    onPressed: !enabled
        ? null
        : () => showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (context) => _PracticeAudioDialog(
              store: store,
              practice: practice,
              names: names,
              onChanged: onChanged,
            ),
          ),
    icon: Badge(
      isLabelVisible: names.isNotEmpty,
      label: Text('${names.length}'),
      child: const DoodleIcon(Doodle.music),
    ),
  );
}

class _PracticeAudioDialog extends StatefulWidget {
  const _PracticeAudioDialog({
    required this.store,
    required this.practice,
    required this.names,
    required this.onChanged,
  });

  final DiaryStore store;
  final Practice practice;
  final List<String> names;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_PracticeAudioDialog> createState() => _PracticeAudioDialogState();
}

class _PracticeAudioDialogState extends State<_PracticeAudioDialog> {
  late List<String> _names = widget.names;
  bool _busy = false;
  bool _failed = false;

  Future<void> _changeAudio({int? removeIndex}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final onChanged = widget.onChanged;
    try {
      final names = removeIndex == null
          ? await widget.store.pickPracticeAudio(widget.practice.id)
          : await widget.store.removePracticeAudio(
              widget.practice.id,
              removeIndex,
            );
      if (names == null) return;
      onChanged(names);
      if (mounted) setState(() => _names = names);
    } on PlatformException {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      scrollable: true,
      title: OneLine(Text(context.textFor('Аудио практики', 'Practice audio'))),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.practiceTitle(widget.practice),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: Space.s),
          Text(
            widget.practice.hasTimer
                ? context.textFor(
                    'Файлы проигрываются по кругу в таймере и во всех занятиях с этой практикой.',
                    'Files loop in the timer and in every session with this practice.',
                  )
                : context.textFor(
                    'Файлы проигрываются по кругу во время этой практики в занятиях по расписанию.',
                    'Files loop during this practice in scheduled sessions.',
                  ),
          ),
          for (final (index, name) in _names.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: context.textFor('Убрать $name', 'Remove $name'),
                onPressed: _busy
                    ? null
                    : () => _changeAudio(removeIndex: index),
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_failed)
            Text(
              context.textFor(
                'Не удалось обновить список аудиофайлов.',
                'Could not update the audio files.',
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => _changeAudio(),
          child: Text(context.textFor('Добавить файлы', 'Add files')),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(context.textFor('Готово', 'Done')),
        ),
      ],
    ),
  );
}

/// Reports a fixed intrinsic height so the dial can take whatever room the
/// screen has left without forcing the column to its full width.
class _IntrinsicHeight extends SingleChildRenderObjectWidget {
  const _IntrinsicHeight({required this.height, super.child});
  final double height;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderIntrinsicHeight(height);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderIntrinsicHeight renderObject,
  ) => renderObject.height = height;
}

class _RenderIntrinsicHeight extends RenderProxyBox {
  _RenderIntrinsicHeight(this._height);
  double _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicHeight(double width) => _height;

  @override
  double computeMaxIntrinsicHeight(double width) => _height;
}

/// The timer face: a disc of writing paper with an hour drawn round its
/// edge by hand. An ink arc fills as the minutes pass, a dot walks round
/// once a minute, and a small notch marks when the wake-up alarm will ring.
class _TimerDial extends StatefulWidget {
  const _TimerDial({
    required this.practice,
    required this.elapsedSeconds,
    required this.text,
    required this.leftSeconds,
    required this.focus,
    required this.onToggleFocus,
    required this.running,
    this.turnSeconds = false,
    this.onWakeTurn,
    this.onWakeTurnEnd,
  });

  /// The dial turns through at most four hours.
  static const maxMinutes = 240;

  final Practice practice;
  final int elapsedSeconds;

  /// The time in the middle: the countdown, the time over it, or the time
  /// gone when nothing is set.
  final String text;

  /// Seconds left on the countdown, below zero once it has run out; null
  /// when the timer counts up. Before the start: the countdown set.
  final int? leftSeconds;
  final TimerFocus focus;
  final VoidCallback onToggleFocus;
  final bool running;

  /// Turning sets seconds (a turn is a minute) instead of minutes (a turn
  /// is an hour).
  final bool turnSeconds;

  /// Called with the seconds left while the dial is turned; null when it is
  /// locked.
  final ValueChanged<int>? onWakeTurn;
  final VoidCallback? onWakeTurnEnd;

  @override
  State<_TimerDial> createState() => _TimerDialState();
}

/// A kitchen timer: the dial is turned to the minutes wanted, the
/// terracotta disc of time left shrinks back to twelve, and the alarm rings
/// when it is gone.
class _TimerDialState extends State<_TimerDial> {
  /// The value under the finger, in turning units (minutes, or seconds when
  /// [_TimerDial.turnSeconds]), unrounded, while the dial is turned.
  double? _turning;

  /// Seconds in one turning unit.
  int get _unit => widget.turnSeconds ? 1 : 60;

  /// Seconds kept aside while minutes are turned: those set before in the
  /// seconds mode, before the start.
  int get _keep {
    final left = widget.leftSeconds;
    return widget.turnSeconds || widget.running || left == null || left <= 0
        ? 0
        : left % 60;
  }

  /// The value set now in turning units (0 when nothing is set or the time
  /// has run out): whole minutes left, or all the seconds left.
  int get _current {
    final left = widget.leftSeconds;
    if (left == null || left <= 0) return 0;
    if (widget.turnSeconds) return left;
    return widget.running ? (left / 60).ceil() : left ~/ 60;
  }

  /// Seconds left for [units] turned, kept within one second (one minute
  /// when only minutes turn) and four hours.
  int _seconds(int units) {
    final least = _keep > 0 || widget.turnSeconds ? 1 : 60;
    return (units * _unit + _keep).clamp(least, _TimerDial.maxMinutes * 60);
  }

  void _emit(double units) {
    final most = _TimerDial.maxMinutes * 60 ~/ _unit;
    final value = units.clamp(0, most).toDouble();
    final before = (_turning ?? _current).round();
    _turning = value;
    if (value.round() != before) HapticFeedback.selectionClick();
    widget.onWakeTurn?.call(_seconds(value.round()));
  }

  void _turnStart(double turns) {
    // Touching the ring sets the value there, keeping the lap it is in: the
    // hour for minutes, the minute for seconds.
    final current = _current;
    final lap = widget.turnSeconds
        ? current ~/ 60
        : current > 0
        ? (current - 1) ~/ 60
        : 0;
    _turning = current.toDouble();
    _emit(lap * 60 + turns * 60);
  }

  void _turn(double delta) {
    final turning = _turning;
    if (turning != null) _emit(turning + delta * 60);
  }

  void _turnEnd() {
    if (_turning == null) return;
    setState(() => _turning = null);
    widget.onWakeTurnEnd?.call();
  }

  void _step(int by) {
    widget.onWakeTurn?.call(_seconds(_current + by));
    widget.onWakeTurnEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final running = widget.running;
    final left = widget.leftSeconds;
    final turnable = widget.onWakeTurn != null;
    String timeText(int seconds) {
      final m = seconds ~/ 60;
      final s = seconds % 60;
      final ru = [if (m > 0) '$m мин', if (s > 0) '$s с'].join(' ');
      final en = [if (m > 0) '$m min', if (s > 0) '$s s'].join(' ');
      return context.textFor('Таймер на $ru', 'Timer for $en');
    }

    final String status;
    if (!running) {
      status = context.textFor('Готов к старту', 'Ready to start');
    } else if (left != null && left <= 0) {
      status = context.textFor('Сигнал прозвенел', 'Alarm has rung');
    } else if (left != null) {
      status = context.textFor('Осталось', 'Time left');
    } else {
      status = context.textFor('Идёт практика', 'Practice in progress');
    }

    // What the face draws: the time left as a terracotta disc that shrinks
    // back to twelve (each further hour a pale ring under it), the seconds
    // part while seconds are set, the minutes over the alarm in pencil, the
    // hour filling up when nothing is set.
    var arc = 0.0;
    Color? arcColor;
    Color? ringColor;
    double? handle;
    Color? handleColor;
    if (left != null && left > 0 && widget.turnSeconds) {
      arc = handle = left % 60 / 60;
    } else if (left != null && left > 0) {
      final minutes = left / 60;
      final hours = (minutes - 1e-9) ~/ 60;
      arc = handle = (minutes - hours * 60) / 60;
      if (hours > 0) ringColor = colors.accentInk.withValues(alpha: 0.3);
    } else if (left != null) {
      arc = (-left % 3600) / 3600;
      arcColor = colors.outline.withValues(alpha: 0.7);
      handle = 0;
    } else if (running) {
      arc = (widget.elapsedSeconds % 3600) / 3600;
    } else {
      handle = 0;
      handleColor = colors.outline.withValues(alpha: 0.8);
    }

    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth, box.maxHeight);
        final compact = side < 200;
        final digits = side * (compact ? 0.3 : 0.2);
        Widget dial = DialFace(
          side: side,
          arc: arc,
          arcColor: arcColor,
          ringColor: ringColor,
          handle: handle,
          handleColor: handleColor,
          // The time and the status under it sit together in the middle.
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: side * 0.2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // While timing both parts are inked in full; the pale part
                // and the swap are for the resting dial.
                FocusedTime(
                  text: widget.text,
                  focus: running ? null : widget.focus,
                  onTap: running ? null : widget.onToggleFocus,
                  swapLabel: widget.focus == TimerFocus.minutes
                      ? context.textFor('Выделить секунды', 'Emphasise seconds')
                      : context.textFor('Выделить минуты', 'Emphasise minutes'),
                  style: theme.textTheme.displayLarge!.copyWith(
                    fontSize: digits,
                    height: 0.62,
                    leadingDistribution: TextLeadingDistribution.even,
                    color: !running
                        ? colors.onSurface
                        : left != null && left <= 0
                        ? colors.onSurfaceVariant
                        : colors.accentInk,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                SizedBox(height: side * 0.02),
                if (!compact)
                  Text(
                    status,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: handFont,
                      fontWeight: FontWeight.w700,
                      fontSize: side * 0.06,
                      height: 1,
                      leadingDistribution: TextLeadingDistribution.even,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        );
        if (turnable) {
          final current = _current;
          dial = Semantics(
            slider: true,
            label: context.textFor('Время таймера', 'Timer time'),
            value: current > 0
                ? timeText(_seconds(current))
                : context.textFor('Не задано', 'Not set'),
            increasedValue: timeText(_seconds(current + 1)),
            decreasedValue: timeText(_seconds(current - 1)),
            onIncrease: () => _step(1),
            onDecrease: () => _step(-1),
            child: RingTurn(
              onStart: _turnStart,
              onTurn: _turn,
              onEnd: _turnEnd,
              child: dial,
            ),
          );
        }
        return SizedBox.square(dimension: side, child: dial);
      },
    );
  }
}
