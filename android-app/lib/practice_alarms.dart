import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'dial.dart';
import 'number_picker.dart';
import 'diary.dart';
import 'sound_settings.dart';
import 'ui.dart';
import 'step_ticks.dart';

class PracticeAlarmStore {
  const PracticeAlarmStore();

  static const _database = MethodChannel('dev.sadhana.diary/database');
  static const navigation = OptionalMethodChannel('dev.sadhana.diary/alarms');

  Future<List<PracticeAlarm>> change(
    String method, [
    Map<String, Object?>? arguments,
  ]) async => [
    for (final row
        in await _database.invokeListMethod<Map<Object?, Object?>>(
              method,
              arguments,
            ) ??
            const <Map<Object?, Object?>>[])
      PracticeAlarm.from(row),
  ];

  Future<({bool exact, bool notifications})> permissions(bool russian) async {
    final result = (await navigation.invokeMapMethod<String, bool>(
      'permissions',
      {'russian': russian},
    ))!;
    return (exact: result['exact']!, notifications: result['notifications']!);
  }
}

class PracticeAlarm {
  PracticeAlarm.from(Map<Object?, Object?> row)
    : id = row['id'] as String,
      minute = row['minute'] as int,
      weekdays = row['weekdays'] as int,
      enabled = row['enabled'] as bool,
      ringMinutes = row['ringMinutes'] as int? ?? _defaultRingMinutes,
      sound = row['sound'] as String? ?? practiceFinishSounds.first.id,
      _practiceIds = row['practiceIds'] as List<Object?>;

  final String id;
  final int minute;
  final int weekdays;
  final bool enabled;
  final int ringMinutes;
  final String sound;
  final List<Object?> _practiceIds;

  List<String> get practiceIds => _practiceIds.cast<String>();

  Iterable<Practice> practices(Map<String, Practice> catalog) => _practiceIds
      .map((id) => catalog[id])
      .whereType<Practice>()
      .where((practice) => !practice.archived)
      .compositesFirst;
}

const _everyDay = 127;
const _defaultRingMinutes = 1;
const _ringMinuteOptions = [1, 2, 3, 5, 10];
final _monday = DateTime.utc(2024, 1, 1);

String _daysLabel(BuildContext context, int weekdays) => weekdays == _everyDay
    ? context.textFor('Ежедневно', 'Every day')
    : [
        for (var index = 0; index < 7; index++)
          if (weekdays & (1 << index) != 0)
            DateFormat.E(
              context.language,
            ).format(_monday.add(Duration(days: index))),
      ].join(', ');

/// A session on the schedule: a set of practices in a row and the alarm
/// that starts it. A set without an alarm is kept, switched off.
class ScheduledSession {
  const ScheduledSession(this.practice, this.alarm);

  final Practice practice;
  final PracticeAlarm? alarm;

  bool get enabled => alarm?.enabled ?? false;
  int? get minute => alarm?.minute;

  bool isOn(DateTime day) =>
      enabled && alarm!.weekdays & (1 << (day.weekday - 1)) != 0;
}

List<ScheduledSession> scheduledSessions(
  Map<String, Practice> catalog,
  List<PracticeAlarm> alarms,
) {
  final sessions = [
    for (final practice in catalog.values)
      if (practice.isComposite && !practice.archived)
        ScheduledSession(
          practice,
          alarms
              .where((alarm) => alarm.practiceIds.contains(practice.id))
              .firstOrNull,
        ),
  ];
  sessions.sort((a, b) => (a.minute ?? 24 * 60).compareTo(b.minute ?? 24 * 60));
  return sessions;
}

/// What a session is made of, in a few words: «Киртан 20 · Асаны 25».
String sessionSteps(
  BuildContext context,
  Practice session,
  Map<String, Practice> catalog,
) => [
  for (final step in session.steps)
    if (catalog[step.practiceId] case final member?)
      step.seconds == 0
          ? context.practiceTitle(member)
          : '${context.practiceTitle(member)} ${step.seconds ~/ 60}',
].join(' · ');

/// The time of a session written by hand in a ring: the hours large, the
/// minutes small beside them.
class TimeRing extends StatelessWidget {
  const TimeRing({
    required this.minute,
    this.done = false,
    this.due = false,
    this.size = 54,
    super.key,
  });

  final int? minute;
  final bool done;
  final bool due;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final ink = done
        ? const Color(0xFFFFF8EE)
        : due && !dark
        ? colors.accentInk
        : colors.onSurface;
    TextStyle hand(double size) => TextStyle(
      fontFamily: handFont,
      fontWeight: FontWeight.w700,
      fontSize: size,
      height: 1,
      color: ink,
    );
    final minute = this.minute;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          color: done
              ? (dark ? const Color(0xFF6E7A3C) : Kraft.olive)
              : colors.surfaceContainerHighest,
          shape: SketchBorder(
            side: due
                ? BorderSide(color: colors.accentInk, width: 2)
                : inkLine(colors, width: 1.1),
            radius: size / 2,
            wobble: 1,
            seed: (minute ?? 7) % 50,
          ),
        ),
        alignment: Alignment.center,
        child: MediaQuery.withNoTextScaling(
          child: minute == null
              ? Text('—', style: hand(size * 0.44))
              : Padding(
                  padding: EdgeInsets.symmetric(horizontal: size * 0.1),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${minute ~/ 60}', style: hand(size * 0.44)),
                        Padding(
                          padding: EdgeInsets.only(left: size * 0.02),
                          child: Text(
                            (minute % 60).toString().padLeft(2, '0'),
                            style: hand(size * 0.26),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// The «Расписание» tab: every session with its time, days and switch.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({
    required this.sessions,
    required this.catalog,
    required this.onEdit,
    required this.onSwitch,
    super.key,
  });

  final List<ScheduledSession> sessions;
  final Map<String, Practice> catalog;

  /// Opens the editor; null makes a new session.
  final ValueChanged<ScheduledSession?> onEdit;
  final Future<void> Function(ScheduledSession, bool) onSwitch;

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen>
    with WidgetsBindingObserver {
  ({bool exact, bool notifications})? _permissions;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _checkPermissions();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermissions();
  }

  @override
  void didUpdateWidget(ScheduleScreen old) {
    super.didUpdateWidget(old);
    if (old.sessions != widget.sessions) _checkPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkPermissions() async {
    if (!widget.sessions.any((session) => session.enabled)) return;
    try {
      final permissions = await const PracticeAlarmStore().permissions(
        context.russian,
      );
      if (mounted) setState(() => _permissions = permissions);
    } catch (_) {
      // The cards stay hidden; alarms still work where they can.
    }
  }

  Future<void> _permissionAction(String action) async {
    try {
      await PracticeAlarmStore.navigation.invokeMethod<void>(action);
      if (mounted) await _checkPermissions();
    } on PlatformException {
      if (mounted) showStorageError(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sessions = widget.sessions;
    return Stack(
      children: [
        ListView(
          key: const PageStorageKey('schedule'),
          padding: Space.page.copyWith(top: 0, bottom: 104),
          children: [
            if (sessions.any((session) => session.enabled)) ...[
              if (_permissions?.exact == false)
                _PermissionCard(
                  title: context.textFor(
                    'Разрешите точные будильники',
                    'Allow exact alarms',
                  ),
                  onPressed: () => _permissionAction('openExactSettings'),
                ),
              if (_permissions?.notifications == false)
                _PermissionCard(
                  title: context.textFor(
                    'Разрешите уведомления будильников',
                    'Allow alarm notifications',
                  ),
                  onPressed: () => _permissionAction('enableNotifications'),
                ),
            ],
            if (sessions.isEmpty)
              EmptyState(
                doodle: Doodle.alarm,
                title: context.textFor(
                  'Расписание пока пустое',
                  'Nothing scheduled yet',
                ),
                detail: context.textFor(
                  'Соберите занятие из нескольких практик и поставьте ему время. '
                      'Будильник позовёт, а голос проведёт по практикам.',
                  'Put a few practices together and give them a time. The alarm '
                      'calls you and a voice leads you through them.',
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: Space.xl),
                child: Text(
                  context.textFor(
                    'Занятие звонит в своё время и появляется на «Сегодня». '
                        'Практики из расписания получают коэффициент регулярности.',
                    'A session rings at its time and shows on Today. Scheduled '
                        'practices earn the regularity coefficient.',
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            for (final session in sessions)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.s),
                child: _SessionCard(
                  session: session,
                  catalog: widget.catalog,
                  onTap: _busy ? null : () => widget.onEdit(session),
                  onSwitch: _busy
                      ? null
                      : (on) async {
                          setState(() => _busy = true);
                          try {
                            await widget.onSwitch(session, on);
                          } finally {
                            if (mounted) setState(() => _busy = false);
                          }
                        },
                ),
              ),
          ],
        ),
        Positioned(
          left: Space.l,
          right: Space.l,
          bottom: Space.l,
          child: LayoutBuilder(
            builder: (context, constraints) => Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FloatingActionButton.extended(
                heroTag: 'new-session',
                onPressed: _busy ? null : () => widget.onEdit(null),
                // The extended FAB otherwise lays out its label at unlimited width.
                extendedPadding: EdgeInsets.zero,
                label: ConstrainedBox(
                  constraints: constraints.loosen(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.l),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.add_rounded),
                        const SizedBox(width: Space.s),
                        Flexible(
                          child: ButtonLabel(
                            context.textFor('Новое занятие', 'New session'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.catalog,
    required this.onTap,
    required this.onSwitch,
  });

  final ScheduledSession session;
  final Map<String, Practice> catalog;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onSwitch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final alarm = session.alarm;
    final muted = !session.enabled;
    final minutes = session.practice.totalSeconds ~/ 60;
    return Sheet(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.m,
            Space.m,
            Space.s,
            Space.m,
          ),
          child: Row(
            children: [
              Opacity(
                opacity: muted ? 0.55 : 1,
                child: TimeRing(minute: alarm?.minute),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OneLine(
                      Text(
                        context.practiceTitle(session.practice),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: muted ? colors.onSurfaceVariant : null,
                        ),
                      ),
                    ),
                    Text(
                      [
                        alarm == null
                            ? context.textFor('без будильника', 'no alarm')
                            : _daysLabel(context, alarm.weekdays),
                        if (alarm != null && !alarm.enabled)
                          context.textFor('выключено', 'off'),
                        if (minutes > 0) context.minutesText(minutes),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      sessionSteps(context, session.practice, catalog),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Switch(value: session.enabled, onChanged: onSwitch),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionPracticePicker extends StatefulWidget {
  const _SessionPracticePicker({
    required this.groups,
    required this.sets,
    required this.initialSet,
    required this.audioButton,
  });

  final Map<String, List<Practice>> groups;
  final Map<String, PracticeSet> sets;
  final String? initialSet;
  final Widget Function(Practice)? audioButton;

  @override
  State<_SessionPracticePicker> createState() => _SessionPracticePickerState();
}

class _SessionPracticePickerState extends State<_SessionPracticePicker> {
  late String? _selected = widget.initialSet;

  @override
  Widget build(BuildContext context) {
    final practices = widget.groups[_selected] ?? const <Practice>[];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeading(context.textFor('Добавить практику', 'Add a practice')),
            const SizedBox(height: Space.m),
            if (widget.groups.length > 1) ...[
              DropdownButtonFormField<String>(
                initialValue: _selected,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.textFor('Набор практик', 'Practice set'),
                  prefixIcon: const Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: DoodleIcon(Doodle.box, size: 24),
                  ),
                ),
                icon: const DoodleIcon(Doodle.chevron, size: 20),
                items: [
                  for (final group in widget.groups.entries)
                    DropdownMenuItem(
                      value: group.key,
                      child: Row(
                        children: [
                          Expanded(
                            child: ButtonLabel(
                              widget.sets[group.key]?.name ??
                                  context.textFor(
                                    'Мои практики',
                                    'My practices',
                                  ),
                            ),
                          ),
                          const SizedBox(width: Space.s),
                          Text(
                            '${group.value.length}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(width: Space.s),
                        ],
                      ),
                    ),
                ],
                onChanged: (id) => setState(() => _selected = id),
              ),
              const SizedBox(height: Space.s),
            ],
            if (practices.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.l),
                child: Text(
                  context.textFor(
                    'Нет доступных практик для этого занятия.',
                    'No practices available for this session.',
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  key: ValueKey(_selected),
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: Space.l),
                  itemCount: practices.length,
                  itemBuilder: (context, index) {
                    final practice = practices[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: PracticeMark(practice),
                      title: Text(context.practiceTitle(practice)),
                      trailing: widget.audioButton?.call(practice),
                      subtitle: Text(
                        practice.timed
                            ? context.minutesText(10)
                            : context.textFor('по готовности', 'until done'),
                      ),
                      onTap: () => Navigator.pop(context, practice),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// What the editor returns: the saved set, its alarm, or that it was
/// deleted; [start] when «Начать сейчас» was chosen.
class SessionEdit {
  const SessionEdit({this.practice, this.alarms, this.start = false});

  final Practice? practice;
  final List<PracticeAlarm>? alarms;
  final bool start;
}

/// Name, time, days, the practices in order and the alarm's sound: one
/// screen for everything a session is.
class SessionEditor extends StatefulWidget {
  const SessionEditor({
    required this.session,
    required this.catalog,
    required this.store,
    required this.sets,
    this.audioButton,
    this.copy = false,
    this.settingsFor,
    super.key,
  });

  final ScheduledSession? session;
  final Map<String, Practice> catalog;
  final DiaryStore store;
  final Widget Function(Practice)? audioButton;
  final Map<String, PracticeSet> sets;

  final TimerSettings Function(Practice)? settingsFor;

  /// Edits a new copy of [session].
  final bool copy;

  @override
  State<SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends State<SessionEditor> {
  late final _existing = widget.copy ? null : widget.session;
  late final _alarm = _existing?.alarm;
  late final _name = TextEditingController(
    text: widget.session == null
        ? ''
        : context.practiceTitle(widget.session!.practice),
  );
  late TimeOfDay _time = switch (widget.session?.alarm?.minute) {
    final minute? => TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    null => const TimeOfDay(hour: 7, minute: 0),
  };
  late int _weekdays = widget.session?.alarm?.weekdays ?? _everyDay;
  late int _ringMinutes =
      widget.session?.alarm?.ringMinutes ?? _defaultRingMinutes;
  late String _sound =
      widget.session?.alarm?.sound ?? practiceFinishSounds.first.id;
  late final List<({Key key, PracticeStep step})> _steps = [
    for (final step in widget.session?.practice.steps ?? const <PracticeStep>[])
      (key: UniqueKey(), step: step),
  ];
  bool _busy = false;
  bool _showDial = false;
  TimerFocus _clockFocus = TimerFocus.minutes;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _defaultName(BuildContext context) {
    final hour = _time.hour;
    return switch (hour) {
      >= 4 && < 11 => context.textFor('Утреннее занятие', 'Morning session'),
      >= 11 && < 17 => context.textFor('Дневное занятие', 'Afternoon session'),
      >= 17 && < 23 => context.textFor('Вечернее занятие', 'Evening session'),
      _ => context.textFor('Ночное занятие', 'Night session'),
    };
  }

  int get _totalSeconds =>
      _steps.fold(0, (total, item) => total + item.step.seconds);

  Future<void> _addStep() async {
    final setId = _existing?.practice.setId ?? scheduleSetId;
    final groups = widget.catalog.values
        .where(
          (practice) => setId == scheduleSetId
              ? practice.canBeSessionStep
              : practice.setId == setId && practice.canBeStep,
        )
        .groupedBySet(widget.sets);
    final lastSet = widget.catalog[_steps.lastOrNull?.step.practiceId]?.setId;
    final picked = await showModalBottomSheet<Practice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => FractionallySizedBox(
        // Keep the selector in place when switching to a shorter list.
        heightFactor: groups.length > 1 ? .85 : null,
        child: _SessionPracticePicker(
          groups: groups,
          audioButton: widget.audioButton,
          sets: widget.sets,
          initialSet: groups.containsKey(lastSet)
              ? lastSet
              : groups.keys.firstOrNull,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _steps.add((
        key: UniqueKey(),
        step: PracticeStep(picked.id, picked.timed ? 600 : 0),
      )),
    );
  }

  Future<void> _pickRingMinutes() async {
    final minutes = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: OneLine(
          Text(context.textFor('Длительность звонка', 'Ring duration')),
        ),
        children: [
          for (final option in _ringMinuteOptions)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: _DialogChoice(
                label: context.minutesText(option),
                selected: option == _ringMinutes,
              ),
            ),
        ],
      ),
    );
    if (mounted && minutes != null) setState(() => _ringMinutes = minutes);
  }

  Future<void> _pickSound() async {
    final sound = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: OneLine(Text(context.textFor('Звук будильника', 'Alarm sound'))),
        children: [
          for (final option in practiceFinishSounds)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option.id),
              child: _DialogChoice(
                label: context.textFor(option.ru, option.en),
                selected: option.id == _sound,
              ),
            ),
        ],
      ),
    );
    if (mounted && sound != null) setState(() => _sound = sound);
  }

  Future<void> _previewSound() async {
    try {
      await const MethodChannel(
        'dev.sadhana.diary/sounds',
      ).invokeMethod<void>('preview', {'id': _sound, 'alarm': true});
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.textFor(
                'Не удалось воспроизвести звук.',
                'Could not play the sound.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _save({bool start = false}) async {
    setState(() => _busy = true);
    try {
      final name = _name.text.trim().isEmpty
          ? _defaultName(context)
          : _name.text.trim();
      final old = _existing?.practice;
      final practice = await widget.store.savePractice(
        Practice(
          old?.id ?? '',
          name,
          name,
          setId: old?.setId ?? scheduleSetId,
          timed: true,
          steps: [for (final item in _steps) item.step],
        ),
      );
      final alarms = await const PracticeAlarmStore().change(
        'savePracticeAlarm',
        {
          'id': _alarm?.id,
          'minute': _time.hour * 60 + _time.minute,
          'weekdays': _weekdays,
          'enabled': _alarm?.enabled ?? true,
          'ringMinutes': _ringMinutes,
          'sound': _sound,
          'practices': [
            {'id': practice.id, 'ru': practice.ru, 'en': practice.en},
          ],
        },
      );
      if (mounted) {
        Navigator.of(
          context,
        ).pop(SessionEdit(practice: practice, alarms: alarms, start: start));
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        showStorageError(context, error);
      }
    }
  }

  Future<void> _delete() async {
    final session = _existing;
    if (session == null) return;
    if (!await confirmDestructive(
          context,
          title: context.textFor('Удалить занятие?', 'Delete this session?'),
          message: context.textFor(
            'Записи прошлых занятий останутся в дневнике.',
            'Entries of past sessions stay in the diary.',
          ),
          confirm: context.textFor('Удалить', 'Delete'),
        ) ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      List<PracticeAlarm>? alarms;
      if (session.alarm case final alarm?) {
        alarms = await const PracticeAlarmStore().change(
          'deletePracticeAlarm',
          {'id': alarm.id},
        );
      }
      final practice = await widget.store.savePractice(
        session.practice.asArchived(),
      );
      UiSounds.play(UiSound.delete);
      if (mounted) {
        Navigator.of(
          context,
        ).pop(SessionEdit(practice: practice, alarms: alarms));
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        showStorageError(context, error);
      }
    }
  }

  Future<void> _duplicate() async {
    final copy = await Navigator.of(context).push<SessionEdit>(
      MaterialPageRoute(
        builder: (_) => SessionEditor(
          session: ScheduledSession(
            Practice(
              '',
              _name.text,
              _name.text,
              timed: true,
              steps: [for (final item in _steps) item.step],
            ),
            widget.session?.alarm,
          ),
          catalog: widget.catalog,
          store: widget.store,
          sets: widget.sets,
          copy: true,
          audioButton: widget.audioButton,
          settingsFor: widget.settingsFor,
        ),
      ),
    );
    if (copy != null && mounted) Navigator.of(context).pop(copy);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final total = _totalSeconds ~/ 60;
    final end = (_time.hour * 60 + _time.minute + total) % (24 * 60);
    final endText = TimeOfDay(
      hour: end ~/ 60,
      minute: end % 60,
    ).format(context);
    final missing = _steps.isEmpty
        ? context.textFor(
            'Добавьте хотя бы одну практику',
            'Add at least one practice',
          )
        : _weekdays == 0
        ? context.textFor(
            'Выберите хотя бы один день',
            'Choose at least one day',
          )
        : null;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: OneLine(
            Text(
              _existing == null
                  ? context.textFor('Новое занятие', 'New session')
                  : context.textFor('Занятие', 'Session'),
            ),
          ),
          actions: [
            if (_existing != null)
              PopupMenuButton<String>(
                enabled: !_busy,
                tooltip: context.textFor('Ещё действия', 'More actions'),
                onSelected: (action) => switch (action) {
                  'start' => _save(start: true),
                  'copy' => _duplicate(),
                  _ => _delete(),
                },
                itemBuilder: (context) => [
                  if (missing == null)
                    PopupMenuItem(
                      value: 'start',
                      child: Text(
                        context.textFor('Начать сейчас', 'Start now'),
                      ),
                    ),
                  PopupMenuItem(
                    value: 'copy',
                    child: Text(context.textFor('Дублировать', 'Duplicate')),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(context.textFor('Удалить', 'Delete')),
                  ),
                ],
              ),
            const SizedBox(width: Space.xs),
          ],
        ),
        body: ListView(
          padding: Space.page,
          children: [
            TextField(
              controller: _name,
              enabled: !_busy,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.textFor('Название', 'Name'),
                hintText: _defaultName(context),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Space.m),
            Sheet(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: _busy
                        ? null
                        : () => setState(() => _showDial = !_showDial),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.l,
                        Space.m,
                        Space.m,
                        Space.xs,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                _time.format(context),
                                semanticsLabel: context.textFor(
                                  'Время занятия ${_time.format(context)}',
                                  'Session time ${_time.format(context)}',
                                ),
                                style: theme.textTheme.displaySmall?.copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: Space.m),
                          Flexible(
                            child: Text(
                              _weekdays == _everyDay
                                  ? context.textFor('каждый день', 'every day')
                                  : _daysLabel(context, _weekdays),
                              textAlign: TextAlign.end,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showDial)
                    Padding(
                      padding: const EdgeInsets.all(Space.m),
                      child: Center(
                        child: SizedBox.square(
                          dimension: math.min(
                            280,
                            MediaQuery.sizeOf(context).width - 4 * Space.l,
                          ),
                          child: _ClockDial(
                            time: _time,
                            focus: _clockFocus,
                            onToggleFocus: () => setState(
                              () => _clockFocus =
                                  _clockFocus == TimerFocus.minutes
                                  ? TimerFocus.seconds
                                  : TimerFocus.minutes,
                            ),
                            onChanged: _busy
                                ? null
                                : (time) => setState(() => _time = time),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.m,
                      Space.xs,
                      Space.m,
                      Space.m,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var index = 0; index < 7; index++)
                          _DayToggle(
                            label: DateFormat.E(
                              context.language,
                            ).format(_monday.add(Duration(days: index))),
                            selected: _weekdays & (1 << index) != 0,
                            onTap: _busy
                                ? null
                                : () => setState(() => _weekdays ^= 1 << index),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SectionLabel(
              context.textFor('Практики', 'Practices'),
              trailing: total == 0
                  ? null
                  : Text(
                      context.textFor(
                        '${context.minutesText(total)}, до $endText',
                        '${context.minutesText(total)}, until $endText',
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
            ),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorder: (from, to) => setState(() {
                if (to > from) to--;
                _steps.insert(to, _steps.removeAt(from));
              }),
              children: [
                for (final (index, item) in _steps.indexed)
                  _StepRow(
                    key: item.key,
                    index: index,
                    practice: widget.catalog[item.step.practiceId],
                    step: item.step,
                    enabled: !_busy,
                    settingsFor: widget.settingsFor,
                    onChanged: (step) => setState(
                      () => _steps[index] = (key: item.key, step: step),
                    ),
                    onRemove: () => setState(() => _steps.removeAt(index)),
                  ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _busy ? null : _addStep,
                icon: const Icon(Icons.add_rounded),
                label: Text(
                  context.textFor('Добавить практику', 'Add a practice'),
                ),
              ),
            ),
            const SizedBox(height: Space.s),
            Sheet(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Column(
                children: [
                  ListTile(
                    enabled: !_busy,
                    onTap: _pickSound,
                    contentPadding: const EdgeInsets.only(
                      left: Space.l,
                      right: Space.xs,
                    ),
                    leading: DoodleIcon(Doodle.bell, color: colors.accentInk),
                    title: OneLine(
                      Text(context.textFor('Звонок', 'Alarm sound')),
                    ),
                    subtitle: Text(_soundLabel(context)),
                    // The preview plays the sound itself, without a click.
                    trailing: QuietTaps(
                      child: IconButton(
                        onPressed: _busy ? null : _previewSound,
                        tooltip: context.textFor(
                          'Прослушать звук',
                          'Preview sound',
                        ),
                        color: colors.accentInk,
                        icon: const Icon(Icons.play_circle_outline_rounded),
                      ),
                    ),
                  ),
                  ListTile(
                    enabled: !_busy,
                    onTap: _pickRingMinutes,
                    leading: const Icon(Icons.timelapse_rounded),
                    title: OneLine(
                      Text(
                        context.textFor('Длительность звонка', 'Ring duration'),
                      ),
                    ),
                    subtitle: Text(context.minutesText(_ringMinutes)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: BottomActionBar(
          above: missing == null
              ? null
              : Text(
                  missing,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
          children: [
            FilledButton(
              onPressed: _busy || missing != null ? null : _save,
              child: Text(context.textFor('Сохранить', 'Save')),
            ),
          ],
        ),
      ),
    );
  }

  String _soundLabel(BuildContext context) {
    final selected = practiceFinishSounds.firstWhere(
      (option) => option.id == _sound,
      orElse: () => practiceFinishSounds.first,
    );
    return context.textFor(selected.ru, selected.en);
  }
}

class _DayToggle extends StatelessWidget {
  const _DayToggle({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? colors.primary : colors.surfaceContainerLow,
        shape: SketchBorder(
          side: inkLine(colors, width: 1),
          radius: 20,
          wobble: 0.9,
          seed: label.hashCode % 40,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 40,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? colors.onPrimary : colors.onSurface,
                    fontWeight: FontWeight.w600,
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

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.index,
    required this.practice,
    required this.step,
    required this.enabled,
    required this.settingsFor,
    required this.onChanged,
    required this.onRemove,
    super.key,
  });

  final int index;
  final Practice? practice;
  final PracticeStep step;
  final bool enabled;
  final TimerSettings Function(Practice)? settingsFor;
  final ValueChanged<PracticeStep> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final practice = this.practice;
    final title = practice == null
        ? context.textFor('Практика удалена', 'Practice deleted')
        : context.practiceTitle(practice);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            enabled: enabled,
            child: Padding(
              padding: const EdgeInsets.all(Space.s),
              child: Icon(
                Icons.drag_indicator_rounded,
                color: colors.onSurfaceVariant,
                semanticLabel: context.textFor('Перетащить', 'Drag'),
              ),
            ),
          ),
          Expanded(
            child: Column(
              children: [
                step.seconds == 0
                    ? Sheet(
                        padding: const EdgeInsets.fromLTRB(
                          Space.l,
                          Space.m,
                          Space.m,
                          Space.m,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              context.textFor('по готовности', 'until done'),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      )
                    : NumberPickerField(
                        label: title,
                        value: step.seconds ~/ 60,
                        suffix: context.textFor('мин', 'min'),
                        minimum: 1,
                        maximum: 240,
                        enabled: enabled,
                        onChanged: (value) =>
                            onChanged(step.withSeconds(value!.toInt() * 60)),
                      ),
                if (practice != null)
                  StepTicks(
                    step: step,
                    member: practice,
                    settingsFor: settingsFor,
                    enabled: enabled,
                    onChanged: onChanged,
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: enabled ? onRemove : null,
            tooltip: context.textFor('Убрать практику', 'Remove practice'),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({required this.title, required this.onPressed});

  final String title;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Material(
        color: colors.errorContainer,
        shape: sketch(colors, seed: 19),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onPressed,
          iconColor: colors.onErrorContainer,
          textColor: colors.onErrorContainer,
          leading: const Icon(Icons.warning_amber_rounded),
          title: OneLine(Text(title)),
          subtitle: Text(
            context.textFor(
              'Без этого будильник может не прозвенеть',
              'Without it the alarm may not ring',
            ),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
        ),
      ),
    );
  }
}

class _DialogChoice extends StatelessWidget {
  const _DialogChoice({required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(
        children: [
          Expanded(child: ButtonLabel(label)),
          if (selected) Icon(Icons.check_rounded, color: colors.accentInk),
        ],
      ),
    );
  }
}

/// The alarm's time on the timer's dial. With the hours leading a turn is
/// the whole day (midnight at the top, noon at the bottom); with the
/// minutes leading a turn is an hour, and going past twelve moves the hour.
class _ClockDial extends StatefulWidget {
  const _ClockDial({
    required this.time,
    required this.focus,
    required this.onToggleFocus,
    required this.onChanged,
  });

  final TimeOfDay time;

  /// [TimerFocus.minutes]: the hours (the part before the colon) lead.
  final TimerFocus focus;
  final VoidCallback onToggleFocus;

  /// Null while the dial is locked.
  final ValueChanged<TimeOfDay>? onChanged;

  @override
  State<_ClockDial> createState() => _ClockDialState();
}

class _ClockDialState extends State<_ClockDial> {
  /// Minutes of the day under the finger, unrounded, while turning.
  double? _turning;

  bool get _hours => widget.focus == TimerFocus.minutes;
  int get _minutes => widget.time.hour * 60 + widget.time.minute;

  static String _clock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';

  /// The time for [value] minutes of the day: whole hours keep the minutes
  /// when the hours turn; past midnight the day starts over.
  int _snap(double value) {
    if (_hours) {
      return (value / 60).round() % 24 * 60 + widget.time.minute;
    }
    return value.round() % (24 * 60);
  }

  void _emit(double value) {
    _turning = value;
    final minutes = _snap(value);
    if (minutes == _minutes) return;
    HapticFeedback.selectionClick();
    widget.onChanged?.call(
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
    );
  }

  void _start(double turns) {
    if (_hours) {
      _emit((turns * 24).round() * 60.0);
    } else {
      _emit(widget.time.hour * 60.0 + (turns * 60).round() % 60);
    }
  }

  void _turn(double delta) {
    final turning = _turning;
    if (turning != null) _emit(turning + delta * (_hours ? 24 * 60 : 60));
  }

  void _end() => setState(() => _turning = null);

  void _step(int by) {
    final minutes = (_minutes + by * (_hours ? 60 : 1)) % (24 * 60);
    widget.onChanged?.call(
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final minutes = _minutes;
    final turns = _hours ? minutes / (24 * 60) : widget.time.minute / 60;
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth, box.maxHeight);
        Widget dial = DialFace(
          side: side,
          arc: turns,
          handle: turns,
          numerals: [
            for (final (index, text)
                in (_hours
                        ? const ['0', '6', '12', '18']
                        : const ['00', '15', '30', '45'])
                    .indexed)
              (turns: index / 4, text: text),
          ],
          child: Padding(
            // Clear of the 18 and 6 written inside the track.
            padding: EdgeInsets.symmetric(horizontal: side * 0.27),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FocusedTime(
                  text: _clock(minutes),
                  focus: widget.focus,
                  onTap: widget.onToggleFocus,
                  swapLabel: _hours
                      ? context.textFor('Выделить минуты', 'Emphasise minutes')
                      : context.textFor('Выделить часы', 'Emphasise hours'),
                  style: theme.textTheme.displayLarge!.copyWith(
                    fontSize: side * 0.2,
                    height: 0.62,
                    leadingDistribution: TextLeadingDistribution.even,
                    color: colors.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                SizedBox(height: side * 0.02),
                Text(
                  _hours
                      ? context.textFor('Часы', 'Hours')
                      : context.textFor('Минуты', 'Minutes'),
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
        if (widget.onChanged != null) {
          String spoken(int value) => _clock(value % (24 * 60));
          final step = _hours ? 60 : 1;
          dial = Semantics(
            slider: true,
            label: context.textFor('Время будильника', 'Alarm time'),
            value: spoken(minutes),
            increasedValue: spoken(minutes + step),
            decreasedValue: spoken(minutes - step + 24 * 60),
            onIncrease: () => _step(1),
            onDecrease: () => _step(-1),
            child: RingTurn(
              onStart: _start,
              onTurn: _turn,
              onEnd: _end,
              child: dial,
            ),
          );
        }
        return SizedBox.square(dimension: side, child: dial);
      },
    );
  }
}
