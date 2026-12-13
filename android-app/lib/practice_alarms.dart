import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'diary.dart';
import 'sound_settings.dart';
import 'ui.dart';

class PracticeAlarmStore {
  const PracticeAlarmStore();

  static const _database = MethodChannel('dev.sadhana.diary/database');
  static const navigation = OptionalMethodChannel('dev.sadhana.diary/alarms');

  Future<List<PracticeAlarm>> change(
    String method, [
    Map<String, Object?>? arguments,
  ]) async => [
    for (final row in (await _database.invokeListMethod<Map<Object?, Object?>>(
      method,
      arguments,
    ))!)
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

  Iterable<Practice> practices(Map<String, Practice> catalog) => _practiceIds
      .map((id) => catalog[id])
      .whereType<Practice>()
      .where((practice) => !practice.archived);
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

class PracticeAlarmsScreen extends StatefulWidget {
  const PracticeAlarmsScreen({required this.catalog, super.key});

  final Map<String, Practice> catalog;

  @override
  State<PracticeAlarmsScreen> createState() => _PracticeAlarmsScreenState();
}

class _PracticeAlarmsScreenState extends State<PracticeAlarmsScreen>
    with WidgetsBindingObserver {
  static const _store = PracticeAlarmStore();
  late Future<List<PracticeAlarm>> _alarms = _store.change('practiceAlarms');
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
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkPermissions() async {
    try {
      final permissions = await _store.permissions(context.russian);
      if (mounted) setState(() => _permissions = permissions);
    } on PlatformException {
      if (mounted) showStorageError(context);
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

  Future<void> _change(String method, Map<String, Object?> arguments) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final alarms = await _store.change(method, arguments);
      if (mounted)
        setState(() {
          _alarms = Future.value(alarms);
        });
    } on PlatformException {
      if (mounted) {
        setState(() {
          _alarms = _store.change('practiceAlarms');
        });
        showStorageError(context);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([PracticeAlarm? alarm]) async {
    final saved = await Navigator.of(context).push<List<PracticeAlarm>>(
      MaterialPageRoute(
        builder: (_) => _AlarmEditor(alarm: alarm, catalog: widget.catalog),
      ),
    );
    if (mounted && saved != null) {
      setState(() {
        _alarms = Future.value(saved);
      });
      await _checkPermissions();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(context.textFor('Будильники', 'Alarms'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : () => _edit(),
        icon: const Icon(Icons.add_alarm_rounded),
        label: Text(context.textFor('Добавить', 'Add alarm')),
      ),
      body: AsyncContent(
        future: _alarms,
        onRetry: () => setState(() {
          _alarms = _store.change('practiceAlarms');
        }),
        builder: (alarms) => ListView(
          padding: Space.page.copyWith(bottom: 96),
          children: [
            if (alarms.any((alarm) => alarm.enabled)) ...[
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
            if (alarms.isEmpty)
              EmptyState(
                icon: Icons.alarm_rounded,
                title: context.textFor('Будильников пока нет', 'No alarms yet'),
                detail: context.textFor(
                  'Будильник напомнит о практике в нужное время. '
                      'Практики по расписанию получают коэффициент регулярности, '
                      'который увеличивает очки.',
                  'An alarm reminds you to practice on time. Scheduled practices '
                      'earn a regularity coefficient that increases points.',
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: Space.m),
                child: Text(
                  context.textFor(
                    'Расписание будильников влияет на коэффициент регулярности и очки.',
                    'The alarm schedule sets the regularity coefficient and points.',
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            for (final alarm in alarms)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.s),
                child: Sheet(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(
                      Space.l,
                      Space.s,
                      Space.m,
                      Space.s,
                    ),
                    onTap: _busy ? null : () => _edit(alarm),
                    title: Text(
                      TimeOfDay(
                        hour: alarm.minute ~/ 60,
                        minute: alarm.minute % 60,
                      ).format(context),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: alarm.enabled
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    subtitle: Text(
                      [
                        _daysLabel(context, alarm.weekdays),
                        if (alarm.practices(widget.catalog).isEmpty)
                          context.textFor(
                            'Выберите практики',
                            'Select practices',
                          )
                        else
                          alarm
                              .practices(widget.catalog)
                              .map(context.practiceTitle)
                              .join(', '),
                      ].join('\n'),
                    ),
                    trailing: Switch(
                      value: alarm.enabled,
                      onChanged: _busy
                          ? null
                          : (enabled) => _change('setPracticeAlarmEnabled', {
                              'id': alarm.id,
                              'enabled': enabled,
                            }),
                    ),
                  ),
                ),
              ),
          ],
        ),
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
        borderRadius: BorderRadius.circular(cardRadius),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onPressed,
          iconColor: colors.onErrorContainer,
          textColor: colors.onErrorContainer,
          leading: const Icon(Icons.warning_amber_rounded),
          title: Text(title),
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

class _AlarmEditor extends StatefulWidget {
  const _AlarmEditor({required this.alarm, required this.catalog});

  final PracticeAlarm? alarm;
  final Map<String, Practice> catalog;

  @override
  State<_AlarmEditor> createState() => _AlarmEditorState();
}

class _AlarmEditorState extends State<_AlarmEditor> {
  late TimeOfDay _time = switch (widget.alarm?.minute) {
    final minute? => TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    null => TimeOfDay.now(),
  };
  late bool _daily = (widget.alarm?.weekdays ?? _everyDay) == _everyDay;
  late int _weekdays = widget.alarm?.weekdays == _everyDay
      ? 0
      : widget.alarm?.weekdays ?? 0;
  late int _ringMinutes = widget.alarm?.ringMinutes ?? _defaultRingMinutes;
  late String _sound = widget.alarm?.sound ?? practiceFinishSounds.first.id;
  late final _practices = {
    for (final practice
        in widget.alarm?.practices(widget.catalog) ?? const <Practice>[])
      practice.id,
  };
  bool _busy = false;

  Future<void> _pickTime() async {
    final time = await showTimePicker(context: context, initialTime: _time);
    if (mounted && time != null) setState(() => _time = time);
  }

  Future<void> _pickRingMinutes() async {
    final minutes = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.textFor('Длительность звонка', 'Ring duration')),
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
        title: Text(context.textFor('Звук будильника', 'Alarm sound')),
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
      ).invokeMethod<void>('preview', {'id': _sound});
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

  Future<void> _submit({bool delete = false}) async {
    setState(() => _busy = true);
    try {
      final result = await const PracticeAlarmStore().change(
        delete ? 'deletePracticeAlarm' : 'savePracticeAlarm',
        {
          'id': widget.alarm?.id,
          if (!delete) ...{
            'minute': _time.hour * 60 + _time.minute,
            'weekdays': _daily ? _everyDay : _weekdays,
            'enabled': widget.alarm?.enabled ?? true,
            'ringMinutes': _ringMinutes,
            'sound': _sound,
            'practices': [
              for (final id in _practices)
                {
                  'id': id,
                  'ru': widget.catalog[id]!.ru,
                  'en': widget.catalog[id]!.en,
                },
            ],
          },
        },
      );
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(result);
      }
    } on PlatformException {
      if (mounted) {
        setState(() => _busy = false);
        showStorageError(context);
      }
    }
  }

  Future<void> _delete() async {
    if (await confirmDestructive(
          context,
          title: context.textFor('Удалить будильник?', 'Delete this alarm?'),
          confirm: context.textFor('Удалить', 'Delete'),
        ) &&
        mounted) {
      await _submit(delete: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final missing = _practices.isEmpty
        ? context.textFor(
            'Выберите хотя бы одну практику',
            'Select at least one practice',
          )
        : !_daily && _weekdays == 0
        ? context.textFor(
            'Выберите хотя бы один день недели',
            'Select at least one weekday',
          )
        : null;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.alarm == null
                ? context.textFor('Новый будильник', 'New alarm')
                : context.textFor('Будильник', 'Edit alarm'),
          ),
          actions: [
            if (widget.alarm != null)
              IconButton(
                tooltip: context.textFor('Удалить будильник', 'Delete alarm'),
                onPressed: _busy ? null : _delete,
                icon: Icon(Icons.delete_outline_rounded, color: colors.error),
              ),
            const SizedBox(width: Space.xs),
          ],
        ),
        body: ListView(
          padding: Space.page,
          children: [
            Sheet(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    enabled: !_busy,
                    onTap: _pickTime,
                    leading: const Icon(Icons.schedule_rounded),
                    title: Text(context.textFor('Время', 'Time')),
                    trailing: Text(
                      _time.format(context),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const Divider(indent: 56),
                  SwitchListTile(
                    secondary: const Icon(Icons.event_repeat_rounded),
                    title: Text(context.textFor('Ежедневно', 'Every day')),
                    value: _daily,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _daily = value),
                  ),
                  if (!_daily)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.l,
                        0,
                        Space.l,
                        Space.s,
                      ),
                      child: Wrap(
                        spacing: Space.s,
                        runSpacing: Space.s,
                        children: [
                          for (var index = 0; index < 7; index++)
                            FilterChip(
                              label: Text(
                                DateFormat.E(
                                  context.language,
                                ).format(_monday.add(Duration(days: index))),
                              ),
                              selected: _weekdays & (1 << index) != 0,
                              onSelected: _busy
                                  ? null
                                  : (_) =>
                                        setState(() => _weekdays ^= 1 << index),
                            ),
                        ],
                      ),
                    ),
                  const Divider(indent: 56),
                  ListTile(
                    enabled: !_busy,
                    onTap: _pickRingMinutes,
                    leading: const Icon(Icons.timelapse_rounded),
                    title: Text(
                      context.textFor('Длительность звонка', 'Ring duration'),
                    ),
                    subtitle: Text(context.minutesText(_ringMinutes)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                  ),
                  ListTile(
                    enabled: !_busy,
                    onTap: _pickSound,
                    contentPadding: const EdgeInsets.only(
                      left: Space.l,
                      right: Space.xs,
                    ),
                    leading: const Icon(Icons.music_note_outlined),
                    title: Text(
                      context.textFor('Звук будильника', 'Alarm sound'),
                    ),
                    subtitle: Text(_soundLabel(context)),
                    trailing: IconButton(
                      onPressed: _busy ? null : _previewSound,
                      tooltip: context.textFor(
                        'Прослушать звук',
                        'Preview sound',
                      ),
                      color: colors.primary,
                      icon: const Icon(Icons.play_circle_outline_rounded),
                    ),
                  ),
                ],
              ),
            ),
            SectionLabel(context.textFor('Практики', 'Practices')),
            Text(
              context.textFor(
                'В дни этого будильника выбранные практики считаются запланированными '
                    'и получают коэффициент регулярности.',
                'On this alarm’s days the selected practices count as scheduled '
                    'and earn the regularity coefficient.',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: Space.s),
            Sheet(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Column(
                children: [
                  for (final practice in widget.catalog.values)
                    if (!practice.archived)
                      CheckboxListTile(
                        enabled: !_busy,
                        secondary: Icon(
                          practiceIcon(practice),
                          color: colors.onSurfaceVariant,
                        ),
                        title: Text(context.practiceTitle(practice)),
                        value: _practices.contains(practice.id),
                        onChanged: (selected) => setState(() {
                          if (selected == true) {
                            _practices.add(practice.id);
                          } else {
                            _practices.remove(practice.id);
                          }
                        }),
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
              onPressed: _busy || missing != null ? null : _submit,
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
    );
    return context.textFor(selected.ru, selected.en);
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
          Expanded(child: Text(label)),
          if (selected) Icon(Icons.check_rounded, color: colors.primary),
        ],
      ),
    );
  }
}
