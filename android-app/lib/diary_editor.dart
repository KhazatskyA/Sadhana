import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'diary.dart';
import 'number_picker.dart';
import 'ui.dart';

Future<bool> editEntry(
  BuildContext context,
  DiaryStore store,
  Practice practice, {
  DiaryEntry? existing,
  DateTime? newEntryDay,
  int? measuredMinutes,
}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EntryEditor(
          store: store,
          practice: practice,
          existing: existing,
          newEntryDay: newEntryDay,
          measuredMinutes: measuredMinutes,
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

class EntryEditor extends StatefulWidget {
  const EntryEditor({
    required this.store,
    required this.practice,
    this.existing,
    this.newEntryDay,
    this.measuredMinutes,
    super.key,
  });

  final DiaryStore store;
  final Practice practice;
  final DiaryEntry? existing;
  final DateTime? newEntryDay;
  final int? measuredMinutes;

  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor> {
  final _form = GlobalKey<FormState>();
  late int _rating = widget.existing?.rating ?? 4;
  late final bool _measured =
      widget.measuredMinutes != null || widget.existing?.measured == true;
  late int? _minutes =
      widget.measuredMinutes ?? widget.existing?.durationMinutes;
  late int? _distance = widget.existing?.distance;
  late int? _quantity = widget.existing?.quantity;
  late final _comment = TextEditingController(text: widget.existing?.comment);
  late final _entryDay = switch (widget.existing) {
    final entry? => DateTime.parse('${entry.day}T00:00:00Z'),
    null => widget.newEntryDay,
  };
  bool _busy = false;
  Timer? _dateCheck;

  String? get _unitLabel =>
      widget.existing?.unitLabel ?? widget.practice.unitLabel;

  bool get _readOnly {
    final day = _entryDay;
    return day != null &&
        !canEditEntryOn(dayKey(day), calendarDay(DateTime.now()));
  }

  @override
  void initState() {
    super.initState();
    if (_entryDay != null && !_readOnly) {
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
        newEntryDay: widget.newEntryDay,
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
          title: Text(
            widget.existing == null
                ? context.textFor('Новое выполнение', 'New entry')
                : readOnly
                ? context.textFor('Выполнение', 'Practice entry')
                : context.textFor('Редактирование', 'Edit entry'),
          ),
          actions: [
            if (widget.existing != null && !readOnly)
              IconButton(
                tooltip: context.textFor('Удалить запись', 'Delete entry'),
                onPressed: _busy ? null : _confirmDelete,
                icon: Icon(Icons.delete_outline_rounded, color: colors.error),
              ),
            const SizedBox(width: Space.xs),
          ],
        ),
        bottomNavigationBar: readOnly
            ? null
            : BottomActionBar(
                children: [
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
                        detail: day == null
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
                SectionLabel(context.textFor('Рейтинг', 'Rating')),
                if (readOnly)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '$_rating / 9',
                      style: theme.textTheme.headlineSmall,
                    ),
                  )
                else ...[
                  Row(
                    spacing: Space.xs,
                    children: [
                      for (var rating = 0; rating <= 9; rating++)
                        Expanded(
                          child: Semantics(
                            selected: rating == _rating,
                            child: OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() => _rating = rating),
                              style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size(0, 52),
                                textStyle: theme.textTheme.titleMedium,
                                backgroundColor: rating == _rating
                                    ? colors.primary
                                    : colors.surfaceContainerLow,
                                foregroundColor: rating == _rating
                                    ? colors.onPrimary
                                    : colors.onSurface,
                                side: BorderSide(
                                  color: rating == _rating
                                      ? colors.primary
                                      : colors.outlineVariant,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text('$rating'),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.s),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.textFor('0 — не получилось', '0 — didn’t go'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Text(
                        context.textFor('9 — превосходно', '9 — excellent'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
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

class TimerScreen extends StatefulWidget {
  const TimerScreen({
    required this.practice,
    required this.store,
    required this.settings,
    required this.onSettingsChanged,
    this.audioNames = const [],
    this.onAudioChanged,
    this.resuming = false,
    this.initialElapsed = 0,
    this.preserveSessionOnDispose,
    super.key,
  });

  final Practice practice;
  final DiaryStore store;
  final TimerSettings settings;
  final ValueChanged<TimerSettings> onSettingsChanged;
  final List<String> audioNames;
  final ValueChanged<List<String>>? onAudioChanged;
  final bool resuming;
  final int initialElapsed;
  final bool Function()? preserveSessionOnDispose;

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen> with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  late int _interval = widget.settings.intervalSeconds;
  late int _wakeMinutes = widget.settings.wakeMinutes;
  late bool _ticksEnabled =
      widget.practice.supportsTicks && widget.settings.ticksEnabled;
  late bool _wakeEnabled = widget.settings.wakeEnabled;
  late List<String> _audioNames = widget.audioNames;
  Timer? _pulse;
  late int _elapsedSeconds = widget.initialElapsed;
  late bool _running = widget.resuming;
  bool _busy = false;

  String get _elapsedText {
    final elapsed = Duration(seconds: _elapsedSeconds);
    final minutes = (elapsed.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    final hours = elapsed.inHours;
    return hours == 0
        ? '$minutes:$seconds'
        : '${hours.toString().padLeft(2, '0')}:$minutes:$seconds';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_running) _updateDisplay();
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
        intervalSeconds: settings.ticksEnabled
            ? settings.intervalSeconds
            : null,
        wakeMinutes: settings.wakeEnabled ? settings.wakeMinutes : null,
        russian: context.russian,
      );
      if (!mounted) {
        await widget.store.finishTimer();
        return;
      }
      setState(() {
        _running = true;
        _busy = false;
      });
      _updateDisplay();
    } on PlatformException catch (error) {
      if (!mounted) return;
      if (error.code == 'alarm_permission') {
        await _requestAlarmPermission();
      } else {
        _showTimerError();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestAlarmPermission() async {
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.textFor('Сигнал пробуждения', 'Wake-up alarm')),
        content: Text(
          context.textFor(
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
    if (open != true || !mounted) return;
    try {
      await widget.store.openAlarmSettings();
    } on PlatformException {
      if (mounted) _showTimerError();
    }
  }

  Future<void> _showAudio() {
    final onAudioChanged = widget.onAudioChanged;
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _PracticeAudioDialog(
        store: widget.store,
        practiceId: widget.practice.id,
        names: _audioNames,
        onChanged: (names) {
          onAudioChanged?.call(names);
          if (mounted) setState(() => _audioNames = names);
        },
      ),
    );
  }

  void _showTimerError() {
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

  Future<void> _finish({required bool save}) async {
    if (_busy) return;
    if (!_running) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _busy = true);
    try {
      final elapsed = await widget.store.finishTimer();
      if (!mounted) return;
      _running = false;
      _pulse?.cancel();
      Navigator.of(context).pop(save ? roundedMinutes(elapsed) : null);
    } on PlatformException {
      if (!mounted) return;
      setState(() => _busy = false);
      _showTimerError();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulse?.cancel();
    if (_running && widget.preserveSessionOnDispose?.call() != true) {
      unawaited(
        widget.store.finishTimer().then<void>((_) {}, onError: (Object _) {}),
      );
    }
    super.dispose();
  }

  Future<void> _cancel() async {
    if (_busy) return;
    if (_running && _elapsedSeconds >= 60) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) {
          final colors = Theme.of(context).colorScheme;
          return AlertDialog(
            title: Text(
              context.textFor('Сбросить замер?', 'Discard this session?'),
            ),
            content: Text(
              context.textFor(
                'Прошло $_elapsedText. Это время не сохранится в дневнике.',
                '$_elapsedText has passed. This time will not be saved.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(context.textFor('Продолжить', 'Keep timing')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                  minimumSize: const Size(64, 40),
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(context.textFor('Сбросить', 'Discard')),
              ),
            ],
          );
        },
      );
      if (discard != true || !mounted) return;
    }
    await _finish(save: false);
  }

  @override
  Widget build(BuildContext context) {
    final running = _running;
    final editable = !running && !_busy;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ticks = widget.practice.supportsTicks;
    final roomy = MediaQuery.sizeOf(context).height >= 700;

    Widget chip(IconData icon, String text) => Chip(
      avatar: Icon(icon, size: 18, color: colors.onPrimaryContainer),
      label: Text(text),
      labelStyle: theme.textTheme.labelMedium?.copyWith(
        color: colors.onPrimaryContainer,
      ),
      backgroundColor: colors.primaryContainer,
      side: BorderSide(color: colors.onPrimaryContainer.withValues(alpha: 0.3)),
      visualDensity: VisualDensity.compact,
    );

    return PopScope(
      canPop: editable,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: editable,
          title: Text(
            context.practiceTitle(widget.practice),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (!running)
              IconButton(
                tooltip: context.textFor('Аудио практики', 'Practice audio'),
                onPressed: editable ? _showAudio : null,
                icon: Badge(
                  isLabelVisible: _audioNames.isNotEmpty,
                  label: Text('${_audioNames.length}'),
                  child: const Icon(Icons.library_music_outlined),
                ),
              ),
            const SizedBox(width: Space.xs),
          ],
        ),
        bottomNavigationBar: BottomActionBar(
          children: [
            OutlinedButton(
              onPressed: _busy ? null : _cancel,
              child: Text(context.textFor('Отмена', 'Cancel')),
            ),
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : running
                  ? () => _finish(save: true)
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
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(
                              vertical: Space.m,
                              horizontal: Space.l,
                            ),
                            decoration: BoxDecoration(
                              color: running
                                  ? colors.primaryContainer
                                  : colors.surfaceContainerLow,
                              border: Border.all(
                                color: running
                                    ? colors.primaryContainer
                                    : colors.outlineVariant.withValues(
                                        alpha: 0.6,
                                      ),
                              ),
                              borderRadius: BorderRadius.circular(28),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (running || roomy) ...[
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        practiceIcon(widget.practice),
                                        semanticLabel: context.textFor(
                                          'Таймер',
                                          'Timer',
                                        ),
                                        color: colors.onPrimaryContainer,
                                        size: 18,
                                      ),
                                      const SizedBox(width: Space.s),
                                      Text(
                                        running
                                            ? context.textFor(
                                                'Идёт практика',
                                                'Practice in progress',
                                              )
                                            : context.textFor(
                                                'Готов к старту',
                                                'Ready to start',
                                              ),
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                              color: colors.onPrimaryContainer,
                                            ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: Space.xs),
                                ],
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _elapsedText,
                                    style:
                                        (running || roomy
                                                ? theme.textTheme.displayLarge
                                                : theme.textTheme.displaySmall)
                                            ?.copyWith(
                                              color: running
                                                  ? colors.onPrimaryContainer
                                                  : colors.primary,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                  ),
                                ),
                                if (running &&
                                    (_ticksEnabled || _wakeEnabled)) ...[
                                  const SizedBox(height: Space.m),
                                  Wrap(
                                    alignment: WrapAlignment.center,
                                    spacing: Space.s,
                                    runSpacing: Space.s,
                                    children: [
                                      if (_ticksEnabled)
                                        chip(
                                          Icons.graphic_eq_rounded,
                                          context.textFor(
                                            'Тики каждые $_interval с',
                                            'Ticks every $_interval s',
                                          ),
                                        ),
                                      if (_wakeEnabled)
                                        chip(
                                          Icons.notifications_active_outlined,
                                          context.textFor(
                                            'Сигнал через $_wakeMinutes мин',
                                            'Alarm after $_wakeMinutes min',
                                          ),
                                        ),
                                    ],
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
                                if (ticks) const Divider(indent: Space.l),
                                SwitchListTile(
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
                                      minimum: 1,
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

class _PracticeAudioDialog extends StatefulWidget {
  const _PracticeAudioDialog({
    required this.store,
    required this.practiceId,
    required this.names,
    required this.onChanged,
  });

  final DiaryStore store;
  final String practiceId;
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
          ? await widget.store.pickPracticeAudio(widget.practiceId)
          : await widget.store.removePracticeAudio(
              widget.practiceId,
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
      title: Text(context.textFor('Аудио практики', 'Practice audio')),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.textFor(
              'Файлы проигрываются по очереди и по кругу, пока работает таймер.',
              'Files play in order and repeat while the timer is running.',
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
