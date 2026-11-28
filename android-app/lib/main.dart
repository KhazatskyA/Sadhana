import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'backup_screen.dart';
import 'diary.dart';
import 'diary_editor.dart';
import 'diary_screens.dart';
import 'ui.dart';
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
      home: switch (snapshot) {
        AsyncSnapshot(connectionState: ConnectionState.waiting) =>
          const Scaffold(body: BusyIndicator()),
        AsyncSnapshot(hasData: true) => DiaryHome(
          key: ObjectKey(snapshot.data!),
          store: _store,
          preferences: snapshot.data!,
          onLanguage: (language) async {
            await _store.setLanguage(language);
            if (mounted) setState(() => _locale = Locale(language));
          },
          onRestored: () => setState(() {
            _locale = null;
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

enum DiaryTab { today, history, progress }

class DiaryHome extends StatefulWidget {
  const DiaryHome({
    required this.store,
    required this.preferences,
    required this.onLanguage,
    required this.onRestored,
    super.key,
  });

  final DiaryStore store;
  final DiaryPreferences preferences;
  final Future<void> Function(String) onLanguage;
  final VoidCallback onRestored;

  @override
  State<DiaryHome> createState() => _DiaryHomeState();
}

class _DiaryHomeState extends State<DiaryHome> with WidgetsBindingObserver {
  DiaryTab _tab = DiaryTab.today;
  late final Set<String> _active = {...widget.preferences.active};
  late final _timerSettings = {...widget.preferences.timerSettings};
  late final _formulas = {...widget.preferences.formulas};
  late final _catalog = {...widget.preferences.catalog};
  DateTime _day = calendarDay(DateTime.now());
  late Future<List<DiaryEntry>> _recent = _loadRecent();
  late Future<List<DiaryDay>> _days = widget.store.days();
  late Future<List<DiaryEntry>> _progress = _loadProgress();
  late final Timer _dateCheck;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dateCheck = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _updateDay(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreTimer());
  }

  Future<void> _restoreTimer() async {
    try {
      final session = await widget.store.timerSession();
      if (!mounted || session == null) return;
      final practice = _catalog[session['practiceId']];
      if (practice != null) {
        await _startTimer(
          practice,
          resuming: true,
          initialElapsed: session['elapsed'] as int,
        );
      }
    } catch (error) {
      if (mounted) showStorageError(context, error);
    }
  }

  @override
  void dispose() {
    _dateCheck.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _updateDay();
  }

  void _updateDay() {
    if (calendarDay(DateTime.now()) != _day) _refresh();
  }

  Future<List<DiaryEntry>> _loadRecent() =>
      widget.store.entries(_day.subtract(const Duration(days: 14)), _day);

  Future<List<DiaryEntry>> _loadProgress() async {
    final days = await _days;
    return widget.store.entries(days.isEmpty ? _day : days.last.day, _day);
  }

  void _refresh() => setState(() {
    _day = calendarDay(DateTime.now());
    _recent = _loadRecent();
    _days = widget.store.days();
    _progress = _loadProgress();
  });

  Future<void> _setLanguage(String language) async {
    try {
      await widget.onLanguage(language);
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

  Future<void> _showCatalog() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => CatalogScreen(
          initial: _active,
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
    );
  }

  Future<void> _newEntry(Practice practice) async {
    if (await editEntry(context, widget.store, practice) && mounted) _refresh();
  }

  Future<void> _startTimer(
    Practice practice, {
    bool resuming = false,
    int initialElapsed = 0,
  }) async {
    final measuredMinutes = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (context) => TimerScreen(
          resuming: resuming,
          initialElapsed: initialElapsed,
          practice: practice,
          store: widget.store,
          settings:
              _timerSettings[practice.id] ??
              widget.preferences.defaultTimerSettings(practice),
          onSettingsChanged: (settings) =>
              _timerSettings[practice.id] = settings,
        ),
      ),
    );
    if (measuredMinutes == null || !mounted) return;
    if (await editEntry(
          context,
          widget.store,
          practice,
          measuredMinutes: measuredMinutes,
        ) &&
        mounted) {
      _refresh();
    }
  }

  Future<void> _showPracticeEntries(Practice practice) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PracticeEntriesScreen(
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

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sadhana'),
        actions: [
          IconButton(
            tooltip: context.textFor('Каталог практик', 'Practice catalog'),
            onPressed: _showCatalog,
            icon: const Icon(Icons.tune_rounded),
          ),
          PopupMenuButton<String>(
            tooltip: context.textFor('Язык приложения', 'App language'),
            icon: const Icon(Icons.language_rounded),
            onSelected: _setLanguage,
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: 'ru',
                checked: context.russian,
                child: const Text('Русский'),
              ),
              CheckedPopupMenuItem(
                value: 'en',
                checked: !context.russian,
                child: const Text('English'),
              ),
            ],
          ),
          IconButton(
            tooltip: context.textFor('Резервная копия', 'Backup'),
            onPressed: _showBackup,
            icon: const Icon(Icons.backup_outlined),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: IndexedStack(
          index: _tab.index,
          children: [
            AsyncContent(
              future: _recent,
              onRetry: _refresh,
              builder: (entries) => TodayScreen(
                day: _day,
                entries: entries
                    .where((entry) => entry.day == dayKey(_day))
                    .toList(),
                active: _active,
                catalog: _catalog,
                onCatalog: _showCatalog,
                onNew: _newEntry,
                onTimer: _startTimer,
                onPracticeEntries: _showPracticeEntries,
                onEntry: _showEntry,
              ),
            ),
            AsyncContent(
              future: _days,
              onRetry: _refresh,
              builder: (days) => HistoryScreen(
                days: days,
                catalog: _catalog,
                store: widget.store,
                onChange: _refresh,
              ),
            ),
            AsyncContent(
              future: _progress,
              onRetry: _refresh,
              builder: (entries) => ProgressScreen(
                day: _day,
                entries: entries,
                formulas: _formulas,
                catalog: _catalog,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab.index,
        backgroundColor: colors.surfaceContainerLow,
        onDestinationSelected: (index) =>
            setState(() => _tab = DiaryTab.values[index]),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.today_outlined),
            selectedIcon: const Icon(Icons.today_rounded),
            label: context.textFor('Сегодня', 'Today'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_rounded),
            label: context.textFor('История', 'History'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.insights_outlined),
            label: context.textFor('Прогресс', 'Progress'),
          ),
        ],
      ),
    );
  }
}
