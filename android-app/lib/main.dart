import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'backup_screen.dart';
import 'composite_practice.dart';
import 'diary.dart';
import 'diary_editor.dart';
import 'diary_screens.dart';
import 'practice_alarms.dart';
import 'sound_settings.dart';
import 'set_controls.dart';
import 'ui.dart';
import 'more_screen.dart';
import 'progress_screen.dart';

void main() => runApp(const SadhanaApp());

class SadhanaApp extends StatefulWidget {
  const SadhanaApp({super.key});

  @override
  State<SadhanaApp> createState() => _SadhanaAppState();
}

class _SadhanaAppState extends State<SadhanaApp> {
  final _store = const DiaryStore();
  late Future<DiaryPreferences> _preferences = _store.preferences();
  Locale? _locale;
  ThemeMode? _themeMode;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _preferences,
    builder: (context, snapshot) => MaterialApp(
      title: 'Sadhana',
      debugShowCheckedModeBanner: false,
      locale:
          _locale ??
          switch (snapshot.data?.language) {
            final language? => Locale(language),
            null => null,
          },
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: diaryTheme(Brightness.light),
      darkTheme: diaryTheme(Brightness.dark),
      themeMode: _themeMode ?? snapshot.data?.themeMode ?? ThemeMode.system,
      home: switch (snapshot) {
        AsyncSnapshot(connectionState: ConnectionState.waiting) =>
          const Scaffold(body: BusyIndicator()),
        AsyncSnapshot(hasData: true) => DiaryHome(
          key: ObjectKey(snapshot.data!),
          store: _store,
          preferences: snapshot.data!,
          themeMode: _themeMode ?? snapshot.data!.themeMode,
          onLanguage: (language) async {
            await _store.setLanguage(language);
            if (mounted) setState(() => _locale = Locale(language));
          },
          onThemeMode: (mode) async {
            await _store.setThemeMode(mode);
            if (mounted) setState(() => _themeMode = mode);
          },
          onRestored: () => setState(() {
            _locale = null;
            _themeMode = null;
            _preferences = _store.preferences();
          }),
        ),
        AsyncSnapshot(hasError: true) => Scaffold(
          body: LoadError(
            onRetry: () => setState(() => _preferences = _store.preferences()),
          ),
        ),
        _ => const Scaffold(body: BusyIndicator()),
      },
    ),
  );
}

enum DiaryTab { today, schedule, progress, more }

class DiaryHome extends StatefulWidget {
  const DiaryHome({
    required this.store,
    required this.preferences,
    required this.onLanguage,
    required this.onRestored,
    this.themeMode = ThemeMode.system,
    this.onThemeMode,
    super.key,
  });

  final DiaryStore store;
  final DiaryPreferences preferences;
  final ThemeMode themeMode;
  final Future<void> Function(String) onLanguage;
  final Future<void> Function(ThemeMode)? onThemeMode;
  final VoidCallback onRestored;

  @override
  State<DiaryHome> createState() => _DiaryHomeState();
}

class _DiaryHomeState extends State<DiaryHome> with WidgetsBindingObserver {
  DiaryTab _tab = DiaryTab.today;
  late final Set<String> _active = {...widget.preferences.active};
  late final _timerSettings = {...widget.preferences.timerSettings};
  late final _audioFiles = ValueNotifier(widget.preferences.audioFiles);
  late final _formulas = {...widget.preferences.formulas};
  late TimerFocus _timerFocus = widget.preferences.timerFocus;
  late final _catalog = {...widget.preferences.catalog};
  late final _sets = {...widget.preferences.sets};
  DateTime _day = calendarDay(DateTime.now());
  TimeOfDay _clock = TimeOfDay.now();
  bool _showYesterday = false;
  late Future<DiaryProgress> _progress = widget.store.progress(_day);
  List<PracticeAlarm> _alarms = const [];

  /// «Записи за сегодня» start folded on every launch.
  final Set<TodaySection> _folded = {TodaySection.entries};
  late String? _expandedPracticeSet = widget.preferences.lastPracticeSet;
  Timer? _dateCheck;
  int _alarmOpens = 0;
  bool _timerMayBeDetached = false;
  bool _compositeOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updateDay();
    PracticeAlarmStore.navigation.setMethodCallHandler((call) async {
      if (call.method == 'openToday') await _openTodayFromAlarm();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadAlarms();
      if (!await _openTodayFromAlarm() && mounted && _alarmOpens == 0) {
        await _restoreTimer();
      }
    });
  }

  Future<void> _loadAlarms() async {
    try {
      final alarms = await const PracticeAlarmStore().change('practiceAlarms');
      if (!mounted) return;
      setState(() => _alarms = alarms);
      await _migrateAlarms();
    } on PlatformException {
      // Today still works; the schedule shows nothing until it loads.
    } on MissingPluginException {
      // Widget tests without the alarm channel.
    }
  }

  /// Reminders from before the schedule (any practices, not one session)
  /// become sessions of those practices.
  Future<void> _migrateAlarms() async {
    for (final alarm in _alarms) {
      final ids = alarm.practiceIds;
      if (ids.length == 1 && _catalog[ids.single]?.isComposite == true) {
        continue;
      }
      final steps = <PracticeStep>[];
      for (final id in ids) {
        final practice = _catalog[id];
        if (practice == null || practice.archived) continue;
        if (practice.isComposite) {
          steps.addAll(practice.steps);
        } else {
          final settings = _settingsFor(practice);
          steps.add(
            PracticeStep(id, practice.timed ? settings.wakeMinutes * 60 : 0),
          );
        }
      }
      if (steps.isEmpty) continue;
      final clock =
          '${alarm.minute ~/ 60}:${(alarm.minute % 60).toString().padLeft(2, '0')}';
      final saved = await widget.store.savePractice(
        Practice(
          '',
          'Занятие $clock',
          'Session $clock',
          setId: scheduleSetId,
          timed: true,
          steps: steps,
        ),
      );
      final alarms = await const PracticeAlarmStore().change(
        'savePracticeAlarm',
        {
          'id': alarm.id,
          'minute': alarm.minute,
          'weekdays': alarm.weekdays,
          'enabled': alarm.enabled,
          'ringMinutes': alarm.ringMinutes,
          'sound': alarm.sound,
          'practices': [
            {'id': saved.id, 'ru': saved.ru, 'en': saved.en},
          ],
        },
      );
      if (!mounted) return;
      setState(() {
        _catalog[saved.id] = saved;
        _alarms = alarms;
      });
    }
  }

  Future<bool> _openTodayFromAlarm() async {
    final session = await PracticeAlarmStore.navigation.invokeMethod<Object?>(
      'consumeStartSession',
    );
    if (!mounted) return false;
    final practice = session is String ? _catalog[session] : null;
    if (practice != null && practice.isComposite) {
      _alarmOpens++;
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() {
        _tab = DiaryTab.today;
        _showYesterday = false;
      });
      await _openComposite(practice, manual: false, autostart: true);
      return true;
    }
    final openToday = await PracticeAlarmStore.navigation.invokeMethod<bool>(
      'consumeOpenToday',
    );
    if (!mounted || openToday != true) return false;
    if (_compositeOpen) return true;
    _alarmOpens++;
    _timerMayBeDetached = true;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _tab = DiaryTab.today;
      _showYesterday = false;
    });
    _updateDay();
    return true;
  }

  Future<void> _restoreTimer() => _openTimer();

  Future<void> _openTimer([Practice? selected]) async {
    try {
      final alarmOpens = _alarmOpens;
      final session = selected == null || _timerMayBeDetached
          ? await widget.store.timerSession()
          : null;
      if (!mounted || alarmOpens != _alarmOpens) return;
      _timerMayBeDetached = false;
      final practice = session == null
          ? selected
          : _catalog[session['practiceId']];
      if (practice != null && practice.isComposite) {
        await _openComposite(
          practice,
          manual: false,
          initialElapsed: session?['elapsed'] as int?,
        );
      } else if (practice != null) {
        await _startTimer(
          practice,
          resuming: session != null,
          initialElapsed: session?['elapsed'] as int? ?? 0,
          sessionWake: session == null
              ? null
              : (seconds: session['wakeSeconds'] as int?),
        );
      }
    } catch (error) {
      if (mounted) showStorageError(context, error);
    }
  }

  @override
  void dispose() {
    _dateCheck?.cancel();
    _audioFiles.dispose();
    PracticeAlarmStore.navigation.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _updateDay();
  }

  void _updateDay() {
    final now = DateTime.now();
    _dateCheck?.cancel();
    _dateCheck = Timer(
      Duration(milliseconds: 60000 - now.millisecondsSinceEpoch % 60000),
      _updateDay,
    );
    final time = TimeOfDay.fromDateTime(now);
    if (calendarDay(now) != _day) {
      _refresh();
    } else if (time != _clock) {
      setState(() => _clock = time);
    }
  }

  void _refresh() => setState(() {
    final today = calendarDay(DateTime.now());
    if (today != _day) _showYesterday = false;
    _day = today;
    _clock = TimeOfDay.now();
    _progress = widget.store.progress(_day);
  });

  Future<void> _expandPracticeSet(String? id) async {
    setState(() => _expandedPracticeSet = id);
    // Folding the set only affects this session. Keep the last opened one.
    if (id == null) return;
    try {
      await widget.store.setLastPracticeSet(id);
    } on PlatformException catch (error) {
      if (mounted) showStorageError(context, error);
    }
  }

  Future<void> _setLanguage(String language) async {
    try {
      await widget.onLanguage(language);
    } catch (_) {
      if (mounted) showStorageError(context);
    }
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    try {
      await widget.onThemeMode?.call(mode);
    } catch (_) {
      if (mounted) showStorageError(context);
    }
  }

  Future<void> _showBackup() async {
    final result = await Navigator.of(context)
        .push<({int restored, int skipped})>(
          MaterialPageRoute(builder: (_) => BackupScreen(store: widget.store)),
        );
    if (!mounted || result == null) return;
    final restored = context.number(result.restored, decimals: 0);
    final skipped = context.number(result.skipped, decimals: 0);
    final message = result.skipped == 0
        ? context.textFor(
            'Восстановлено записей: $restored.',
            'Entries restored: $restored.',
          )
        : context.textFor(
            'Восстановлено записей: $restored. Пропущено строк: $skipped.',
            'Entries restored: $restored. Rows skipped: $skipped.',
          );
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    widget.onRestored();
  }

  TimerSettings _settingsFor(Practice practice) =>
      _timerSettings[practice.id] ??
      widget.preferences.defaultTimerSettings(practice);

  void _updateAudio(String id, List<String> names) {
    if (!mounted) return;
    final files = {..._audioFiles.value};
    if (names.isEmpty) {
      files.remove(id);
    } else {
      files[id] = names;
    }
    _audioFiles.value = files;
  }

  Widget _audioButton(Practice practice) => ValueListenableBuilder(
    valueListenable: _audioFiles,
    builder: (context, files, _) => PracticeAudioButton(
      store: widget.store,
      practice: practice,
      names: files[practice.id] ?? const [],
      onChanged: (names) => _updateAudio(practice.id, names),
    ),
  );

  Future<void> _showCatalog() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => CatalogScreen(
          sets: _sets,
          defaultUid: widget.preferences.defaultSetUid,
          catalog: _catalog.values,
          onSaved: () async {
            final data = await widget.store.preferences();
            if (!mounted) return;
            setState(() {
              _sets
                ..clear()
                ..addAll(data.sets);
              _active
                ..clear()
                ..addAll(data.active);
              _catalog.addAll(data.catalog);
              _progress = widget.store.progress(_day);
            });
          },
          detail: (set) => PracticeSetScreen(
            initial: _active,
            audioButton: _audioButton,
            settingsFor: _settingsFor,
            sets: _sets,
            set: set,
            catalog: _catalog,
            formulas: _formulas,
            onFormulaChanged: (id, formula) async {
              await widget.store.setFormula(id, formula);
              if (!mounted) return;
              setState(() {
                if (formula == null) {
                  _formulas.remove(id);
                } else {
                  _formulas[id] = formula;
                }
              });
            },
            onPracticeSaved: (changes) async {
              final saved = await widget.store.savePractice(changes);
              if (mounted) {
                setState(() {
                  if (saved.isComposite ||
                      (_catalog[saved.id]?.archived != saved.archived &&
                          changes.id.isNotEmpty)) {
                    _progress = widget.store.progress(_day);
                  }
                  _catalog[saved.id] = saved;
                  if (saved.archived) {
                    _active.remove(saved.id);
                  } else if (changes.id.isEmpty) {
                    _active.add(saved.id);
                  }
                });
              }
              return saved;
            },
            onChange: (id, active) async {
              await widget.store.setActive(id, active);
              if (!mounted) return;
              setState(() {
                if (active) {
                  _active.add(id);
                } else {
                  _active.remove(id);
                }
              });
            },
          ),
        ),
      ),
    );
  }

  List<ScheduledSession> get _sessions => scheduledSessions(_catalog, _alarms);

  Future<void> _editSession(ScheduledSession? session) async {
    final edit = await Navigator.of(context).push<SessionEdit>(
      MaterialPageRoute(
        builder: (_) => SessionEditor(
          session: session,
          audioButton: _audioButton,
          sets: _sets,
          settingsFor: _settingsFor,
          catalog: _catalog,
          store: widget.store,
        ),
      ),
    );
    if (!mounted || edit == null) return;
    setState(() {
      if (edit.practice case final practice?) _catalog[practice.id] = practice;
      if (edit.alarms case final alarms?) _alarms = alarms;
      _progress = widget.store.progress(_day);
    });
    if (edit.start && edit.practice != null) {
      await _openComposite(edit.practice!, manual: false, autostart: true);
    }
  }

  Future<void> _switchSession(ScheduledSession session, bool on) async {
    final alarm = session.alarm;
    if (alarm == null) return _editSession(session);
    try {
      final alarms = await const PracticeAlarmStore().change(
        'setPracticeAlarmEnabled',
        {'id': alarm.id, 'enabled': on},
      );
      if (!mounted) return;
      setState(() {
        _alarms = alarms;
        _progress = widget.store.progress(_day);
      });
    } on PlatformException {
      if (mounted) showStorageError(context);
    }
  }

  Future<void> _showHistory() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(
          title: OneLine(Text(context.textFor('История', 'History'))),
        ),
        body: AsyncContent(
          future: widget.store.days(),
          onRetry: _refresh,
          builder: (days) => HistoryScreen(
            days: days,
            catalog: _catalog,
            store: widget.store,
            onChange: _refresh,
          ),
        ),
      ),
    ),
  );

  Future<void> _showSettings() => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const SoundSettingsScreen()));

  Future<void> _openComposite(
    Practice practice, {
    required bool manual,
    DateTime? day,
    int? initialElapsed,
    bool autostart = false,
  }) async {
    if (_compositeOpen) return;
    if (practice.steps.any(
      (step) => _catalog[step.practiceId]?.canBeSessionStep != true,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.textFor(
              'Проверьте этапы составной практики в её наборе.',
              'Check the steps of this practice in its set.',
            ),
          ),
        ),
      );
      return;
    }
    _compositeOpen = true;
    try {
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => CompositeScreen(
            practice: practice,
            catalog: _catalog,
            store: widget.store,
            manual: manual,
            day: day,
            initialElapsed: initialElapsed,
            autostart: autostart,
            onPlanChanged: (practice) =>
                setState(() => _catalog[practice.id] = practice),
            settingsFor: _settingsFor,
          ),
        ),
      );
      if (mounted && saved == true) _refresh();
    } finally {
      _compositeOpen = false;
    }
  }

  Future<void> _newEntry(Practice practice, {DateTime? day}) async {
    if (practice.isComposite) {
      return _openComposite(practice, manual: true, day: day);
    }
    if (await editEntry(context, widget.store, practice, newEntryDay: day) &&
        mounted) {
      _refresh();
    }
  }

  Future<void> _startTimer(
    Practice practice, {
    bool resuming = false,
    int initialElapsed = 0,
    ({int? seconds})? sessionWake,
  }) async {
    final alarmOpens = _alarmOpens;
    final measurement = await Navigator.of(context)
        .push<({int minutes, DateTime started})>(
          MaterialPageRoute(
            builder: (context) => TimerScreen(
              resuming: resuming,
              initialElapsed: initialElapsed,
              sessionWake: sessionWake,
              preserveSessionOnDispose: () => alarmOpens != _alarmOpens,
              practice: practice,
              store: widget.store,
              settings: _settingsFor(practice),
              focus: _timerFocus,
              onFocusChanged: (focus) => _timerFocus = focus,
              onSettingsChanged: (settings) =>
                  _timerSettings[practice.id] = settings,
              audioNames: _audioFiles.value[practice.id] ?? const [],
              onAudioChanged: (names) => _updateAudio(practice.id, names),
            ),
          ),
        );
    if (measurement == null || !mounted) return;
    if (await editEntry(
          context,
          widget.store,
          practice,
          measuredMinutes: measurement.minutes,
          started: measurement.started,
        ) &&
        mounted) {
      _refresh();
    }
  }

  Future<void> _showPracticeEntries(Practice practice) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PracticeEntriesScreen(
            catalog: _catalog,
            store: widget.store,
            practice: practice,
            onChange: _refresh,
          ),
        ),
      );

  Future<void> _showEntry(DiaryEntry entry) async {
    final practice = _catalog[entry.practiceId];
    if (practice == null) return;
    if (await editEntry(context, widget.store, practice, existing: entry) &&
        mounted) {
      _refresh();
    }
  }

  PreferredSizeWidget _appBar(BuildContext context) {
    final theme = Theme.of(context);
    if (_tab != DiaryTab.today) {
      return AppBar(
        title: OneLine(
          Text(switch (_tab) {
            DiaryTab.schedule => context.textFor('Расписание', 'Schedule'),
            DiaryTab.progress => context.textFor('Прогресс', 'Progress'),
            _ => context.textFor('Ещё', 'More'),
          }),
        ),
      );
    }
    final day = _showYesterday ? previousDay(_day) : _day;
    return AppBar(
      toolbarHeight: 64,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OneLine(
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _showYesterday
                      ? context.textFor('Вчера', 'Yesterday')
                      : context.textFor('Сегодня', 'Today'),
                ),
                if (!_showYesterday) ...[
                  const SizedBox(width: Space.m),
                  Text(
                    _clock.format(context),
                    style: theme.textTheme.titleLarge,
                  ),
                ],
              ],
            ),
          ),
          OneLine(
            Text(
              context.dayDate(day),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: context.textFor(
            'Показать вчерашний день',
            'Go to yesterday',
          ),
          onPressed: _showYesterday
              ? null
              : () => setState(() => _showYesterday = true),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        IconButton(
          tooltip: context.textFor(
            'Показать сегодняшний день',
            'Return to today',
          ),
          onPressed: _showYesterday
              ? () => setState(() => _showYesterday = false)
              : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
        const SizedBox(width: Space.xs),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _appBar(context),
    body: SafeArea(
      top: false,
      bottom: false,
      child: IndexedStack(
        index: _tab.index,
        children: [
          AsyncContent(
            future: _progress,
            onRetry: _refresh,
            builder: (progress) {
              final isYesterday = _showYesterday;
              final day = isYesterday ? previousDay(_day) : _day;
              final selected = dayKey(day);
              final entries = progress.entries
                  .where((entry) => entry.day == selected)
                  .toList();
              return TodayScreen(
                day: day,
                isYesterday: isYesterday,
                entries: entries,
                points:
                    dailyPoints(
                      entries,
                      _formulas,
                      catalog: _catalog,
                      regularity: progress.regularity.forEntries,
                    )[selected] ??
                    0,
                regularity: isYesterday
                    ? const {}
                    : progress.regularity.current,
                active: _active,
                catalog: _catalog,
                sets: _sets,
                expandedSet: _expandedPracticeSet,
                onExpandSet: _expandPracticeSet,
                onCatalog: _showCatalog,
                onNew: (practice) =>
                    _newEntry(practice, day: isYesterday ? day : null),
                onTimer: _openTimer,
                onPracticeEntries: _showPracticeEntries,
                onEntry: _showEntry,
                sessions: [
                  for (final session in _sessions)
                    if (session.isOn(day)) session,
                ],
                folded: _folded,
                onFold: (section) => setState(() {
                  if (!_folded.remove(section)) _folded.add(section);
                }),
                onSchedule: () => setState(() => _tab = DiaryTab.schedule),
                onSession: (practice) => isYesterday
                    ? _openComposite(practice, manual: true, day: day)
                    : _openComposite(practice, manual: false),
                onHistory: _showHistory,
              );
            },
          ),
          ScheduleScreen(
            sessions: _sessions,
            catalog: _catalog,
            onEdit: _editSession,
            onSwitch: _switchSession,
          ),
          AsyncContent(
            future: _progress,
            onRetry: _refresh,
            builder: (progress) => ProgressScreen(
              day: progress.day,
              entries: progress.entries,
              regularity: progress.regularity.forEntries,
              formulas: _formulas,
              catalog: _catalog,
            ),
          ),
          MoreScreen(
            onCatalog: _showCatalog,
            onHistory: _showHistory,
            onSounds: _showSettings,
            onLanguage: _setLanguage,
            themeMode: widget.themeMode,
            onThemeMode: _setThemeMode,
            onBackup: _showBackup,
          ),
        ],
      ),
    ),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SketchDivider(),
        NavigationBar(
          selectedIndex: _tab.index,
          onDestinationSelected: (index) =>
              setState(() => _tab = DiaryTab.values[index]),
          destinations: [
            NavigationDestination(
              icon: const DoodleIcon(Doodle.sun),
              label: context.textFor('Сегодня', 'Today'),
            ),
            DefaultTextStyle.merge(
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              child: NavigationDestination(
                icon: const DoodleIcon(Doodle.alarm),
                label: context.textFor('Расписание', 'Schedule'),
              ),
            ),
            NavigationDestination(
              icon: const DoodleIcon(Doodle.sprout),
              label: context.textFor('Прогресс', 'Progress'),
            ),
            NavigationDestination(
              icon: const DoodleIcon(Doodle.more),
              label: context.textFor('Ещё', 'More'),
            ),
          ],
        ),
      ],
    ),
  );
}
