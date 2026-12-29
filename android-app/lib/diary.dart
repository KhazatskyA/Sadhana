import 'package:flutter/material.dart' show ThemeMode, TimeOfDay;
import 'package:flutter/services.dart';

import 'ui_sounds.dart';

/// The order in the list defines the step number, even for repeated practices.
class PracticeStep {
  const PracticeStep(this.practiceId, this.seconds, {this.tickSeconds});

  final String practiceId;
  final int seconds;

  /// Null inherits the individual timer. Zero silences only this occurrence.
  final int? tickSeconds;

  int ticksFor(Practice member, TimerSettings Function(Practice)? settingsFor) {
    if (tickSeconds != null) return tickSeconds!;
    if (!member.supportsTicks) return 0;
    final settings =
        settingsFor?.call(member) ??
        TimerSettings(ticksEnabled: member.ticksByDefault);
    return settings.ticksEnabled ? settings.intervalSeconds : 0;
  }

  PracticeStep withSeconds(int value) =>
      PracticeStep(practiceId, value, tickSeconds: tickSeconds);
  PracticeStep withTicks(int? value) =>
      PracticeStep(practiceId, seconds, tickSeconds: value);

  static List<PracticeStep> fromList(Object? items) => [
    for (final item in (items as List? ?? const []).cast<Map>())
      PracticeStep(
        item['practiceId'] as String,
        item['seconds'] as int,
        tickSeconds: item['tickSeconds'] as int?,
      ),
  ];

  Map<String, Object> toMap() => {
    'practiceId': practiceId,
    'seconds': seconds,
    'tickSeconds': ?tickSeconds,
  };
}

enum PracticeTimerMode { none, timer, reminder }

class Practice {
  const Practice(
    this.id,
    this.ru,
    this.en, {
    this.setId = defaultSetId,
    this.remoteId,
    this.timed = false,
    this.manualOnly = false,
    this.reminder,
    this.supportsTicks = false,
    this.ticksByDefault = false,
    this.defaultFormula = const PointsFormula(
      source: PointsSource.completion,
      coefficient: 1,
    ),
    this.unitLabel,
    this.archived = false,
    this.steps = const [],
  });

  const Practice.timed(
    String id,
    String ru,
    String en, {
    bool supportsTicks = false,
    bool ticksByDefault = false,
  }) : this(
         id,
         ru,
         en,
         timed: true,
         supportsTicks: supportsTicks,
         ticksByDefault: ticksByDefault,
         defaultFormula: const PointsFormula(
           source: PointsSource.minutes,
           coefficient: 0.1,
         ),
       );

  factory Practice.from(Map<Object?, Object?> row) => Practice(
    row['id'] as String,
    row['ru'] as String,
    row['en'] as String,
    setId: row['setId'] as String? ?? defaultSetId,
    remoteId: row['remoteId'] as String?,
    timed: row['timed'] as bool,
    manualOnly: row['manualOnly'] == true,
    reminder: row['reminder'] is Map
        ? PracticeReminder.from(row['reminder'] as Map)
        : null,
    supportsTicks: row['supportsTicks'] as bool,
    ticksByDefault: row['ticksByDefault'] as bool,
    defaultFormula: PointsFormula.from(row),
    unitLabel: row['unitLabel'] as String?,
    archived: row['archived'] as bool,
    steps: PracticeStep.fromList(row['steps']),
  );

  final String id;
  final String setId;
  final String? remoteId;
  final String ru;
  final String en;
  // A step can still have a duration inside a composite when its own
  // standalone action is a bell or manual logging.
  final bool timed;
  final bool manualOnly;
  final PracticeReminder? reminder;
  PracticeTimerMode get timerMode => reminder != null
      ? PracticeTimerMode.reminder
      : timed && !manualOnly
      ? PracticeTimerMode.timer
      : PracticeTimerMode.none;
  bool get hasTimer => timerMode == PracticeTimerMode.timer;
  final bool supportsTicks;
  final bool ticksByDefault;
  final PointsFormula defaultFormula;
  final String? unitLabel;
  final bool archived;
  final List<PracticeStep> steps;

  bool get isComposite => steps.isNotEmpty;
  bool get canBeSessionStep => !archived && !isComposite;
  bool get canBeStep => timed && canBeSessionStep;
  int get totalSeconds => steps.fold(0, (total, step) => total + step.seconds);

  String title(bool russian) => russian ? ru : en;
  PointsSource get metric => defaultFormula.source;
  bool get usesMinutes => hasTimer || metric == PointsSource.minutes;

  Map<String, Object?> toMap() => {
    'id': id.isEmpty ? null : id,
    'setId': setId,
    'ru': ru,
    'en': en,
    'timed': timed,
    if (manualOnly) 'manualOnly': true,
    'reminder': reminder?.settings,
    'supportsTicks': supportsTicks,
    'ticksByDefault': ticksByDefault,
    'source': metric.name,
    'coefficient': defaultFormula.coefficient,
    'unitLabel': unitLabel,
    'archived': archived,
    if (isComposite) 'steps': steps.map((step) => step.toMap()).toList(),
  };

  Practice withSteps(List<PracticeStep> steps) => _copy(steps: steps);
  Practice withReminder(PracticeReminder reminder) => _copy(reminder: reminder);
  Practice asArchived() => _copy(archived: true);

  Practice _copy({
    List<PracticeStep>? steps,
    PracticeReminder? reminder,
    bool? archived,
  }) => Practice(
    id,
    ru,
    en,
    setId: setId,
    remoteId: remoteId,
    timed: timed,
    manualOnly: manualOnly,
    reminder: reminder ?? this.reminder,
    supportsTicks: supportsTicks,
    ticksByDefault: ticksByDefault,
    defaultFormula: defaultFormula,
    unitLabel: unitLabel,
    archived: archived ?? this.archived,
    steps: steps ?? this.steps,
  );
}

extension PracticeOrder on Iterable<Practice> {
  /// Keep the original order within both groups.
  Iterable<Practice> get compositesFirst =>
      where((p) => p.isComposite).followedBy(where((p) => !p.isComposite));

  /// Nonempty sets in catalog order, preserving the order of their practices.
  Map<String, List<Practice>> groupedBySet(Map<String, PracticeSet> sets) {
    final groups = <String, List<Practice>>{
      defaultSetId: [],
      scheduleSetId: [],
      for (final id in sets.keys) id: [],
    };
    for (final practice in this) {
      // The catalog shows legacy practices with no known set under My practices.
      (groups[practice.setId] ?? groups[defaultSetId]!).add(practice);
    }
    groups.removeWhere((_, practices) => practices.isEmpty);
    return groups;
  }
}

enum PointsSource { completion, minutes, kilometers, quantity }

/// Every entry is rounded before daily totals are added together.
class PointsFormula {
  const PointsFormula({required this.source, required this.coefficient});

  final PointsSource source;
  final double coefficient;

  factory PointsFormula.from(Map<Object?, Object?> row) => PointsFormula(
    source: PointsSource.values.byName(row['source'] as String),
    coefficient: (row['coefficient'] as num).toDouble(),
  );

  int points(DiaryEntry entry, {int regularity = 10}) {
    final number = switch (source) {
      PointsSource.completion => 1,
      PointsSource.minutes => entry.durationMinutes ?? 0,
      PointsSource.kilometers => entry.distance ?? 0,
      PointsSource.quantity => entry.quantity ?? 0,
    };
    final points = number * coefficient * entry.rating;
    return (regularity == 10 ? points : points * regularity / 10).round();
  }
}

Map<String, int> dailyPoints(
  Iterable<DiaryEntry> entries,
  Map<String, PointsFormula> formulas, {
  String? practiceId,
  Map<String, Practice>? catalog,
  Map<(String, String), int> regularity = const {},
}) {
  final byId = catalog ?? practicesById;
  return _dailyTotals(entries, practiceId, (entry) {
    final practice = byId[entry.practiceId];
    if (practice == null) return null;
    return (formulas[practice.id] ?? practice.defaultFormula).points(
      entry,
      regularity: regularity[(entry.practiceId, entry.day)] ?? 10,
    );
  });
}

// Keep recorded durations even if the practice's timer was later disabled.
Map<String, int> dailyMinutes(
  Iterable<DiaryEntry> entries, {
  String? practiceId,
}) => _dailyTotals(entries, practiceId, (entry) => entry.durationMinutes);

Map<String, int> _dailyTotals(
  Iterable<DiaryEntry> entries,
  String? practiceId,
  int? Function(DiaryEntry) valueOf,
) {
  final totals = <String, int>{};
  for (final entry in entries) {
    if (practiceId != null &&
        entry.practiceId != practiceId &&
        entry.compositeId != practiceId) {
      continue;
    }
    final value = valueOf(entry);
    if (value != null) totals[entry.day] = (totals[entry.day] ?? 0) + value;
  }
  return totals;
}

const practices = [
  Practice.timed('guru_sakash', 'Гуру сакаш', 'Guru Sakash'),
  Practice.timed('kirtan', 'Киртан', 'Kirtan'),
  Practice.timed('lesson_1', 'Первый урок', 'First Lesson'),
  Practice('lesson_2', 'Второй урок', 'Second Lesson'),
  Practice.timed(
    'lesson_3',
    'Третий урок',
    'Third Lesson',
    supportsTicks: true,
  ),
  Practice.timed(
    'lesson_4',
    'Четвёртый урок',
    'Fourth Lesson',
    supportsTicks: true,
    ticksByDefault: true,
  ),
  Practice.timed('lesson_5', 'Пятый урок', 'Fifth Lesson'),
  Practice.timed('lesson_6', 'Шестой урок', 'Sixth Lesson'),
  Practice.timed('asanas', 'Асаны', 'Asanas'),
  Practice('svadhyaya', 'Свадхьяя', 'Svadhyaya'),
  Practice('self_massage', 'Самомассаж', 'Self-Massage'),
  Practice.timed('kaoshikii', 'Каушики', 'Kaoshikii'),
  Practice.timed('tandava', 'Тандава', 'Tandava'),
  Practice.timed('guru_puja', 'Гуру пуджа', 'Guru Puja'),
  Practice(
    'running',
    'Бег',
    'Running',
    defaultFormula: PointsFormula(
      source: PointsSource.kilometers,
      coefficient: 0.5,
    ),
  ),
  Practice(
    'swimming',
    'Плавание',
    'Swimming',
    defaultFormula: PointsFormula(
      source: PointsSource.kilometers,
      coefficient: 2,
    ),
  ),
  Practice('laughter', 'Смех', 'Laughter'),
];

final practicesById = {for (final practice in practices) practice.id: practice};

DateTime calendarDay(DateTime local) =>
    DateTime.utc(local.year, local.month, local.day);
String dayKey(DateTime day) => day.toIso8601String().substring(0, 10);

DateTime previousDay(DateTime day) => day.subtract(const Duration(days: 1));

bool canEditEntryOn(String entryDay, DateTime today) =>
    entryDay == dayKey(today) || entryDay == dayKey(previousDay(today));

int roundedMinutes(int seconds) => seconds ~/ 60 + (seconds % 60 >= 30 ? 1 : 0);

class DiaryEntry {
  DiaryEntry(Map<Object?, Object?> row)
    : id = row['id'] as int,
      practiceId = row['practice_id'] as String,
      compositeId = row['composite_id'] as String?,
      alarmId = row['alarm_id'] as String?,
      runId = row['run_id'] as String?,
      day = row['day'] as String,
      startTime = switch (row['start_minute']) {
        final int minute => TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
        _ => TimeOfDay.fromDateTime(
          DateTime.fromMillisecondsSinceEpoch(
            row['saved_at'] as int,
            isUtc: true,
          ).add(Duration(minutes: row['offset_minutes'] as int)),
        ),
      },
      rating = row['rating'] as int,
      durationMinutes = switch (row['duration_seconds']) {
        final int seconds => roundedMinutes(seconds),
        _ => null,
      },
      measured = row['measured'] == 1,
      distance = (row['distance_km'] as num?)?.round(),
      quantity = row['quantity'] as int?,
      unitLabel = row['unit_label'] as String?,
      comment = row['comment'] as String?;

  final int id;
  final String practiceId;
  final String? compositeId;
  final String? alarmId;
  final String? runId;
  final String day;
  final TimeOfDay startTime;
  final int rating;
  final int? durationMinutes;
  final bool measured;
  final int? distance;
  final int? quantity;
  final String? unitLabel;
  final String? comment;
}

class DiaryDay {
  DiaryDay(Map<Object?, Object?> row)
    : day = DateTime.parse('${row['day']}T00:00:00Z'),
      count = row['count'] as int;

  final DateTime day;
  final int count;
}

class PracticeReminder {
  const PracticeReminder({
    this.minutes = 30,
    this.sound = 'soft_bell',
    this.enabled = false,
  });

  PracticeReminder.from(Map row)
    : minutes = row['minutes'] as int,
      sound = row['sound'] as String,
      enabled = (row['startedAt'] as int? ?? 0) > 0;

  final int minutes;
  final String sound;
  final bool enabled;

  Map<String, Object> get settings => {'minutes': minutes, 'sound': sound};
}

class TimerSettings {
  const TimerSettings({
    this.ticksEnabled = false,
    this.intervalSeconds = 30,
    this.wakeEnabled = false,
    this.wakeMinutes = 10,
    this.wakeSeconds = 0,
  });

  TimerSettings.from(Map<Object?, Object?> row)
    : ticksEnabled = row['ticksEnabled'] as bool,
      intervalSeconds = row['intervalSeconds'] as int,
      wakeEnabled = row['wakeEnabled'] as bool,
      wakeMinutes = row['wakeMinutes'] as int,
      wakeSeconds = row['wakeSeconds'] as int? ?? 0;

  final bool ticksEnabled;
  final int intervalSeconds;
  final bool wakeEnabled;

  /// The countdown on the dial: whole minutes, plus [wakeSeconds] (0–59).
  final int wakeMinutes;
  final int wakeSeconds;

  /// The countdown in seconds; the wake-up alarm rings at its end.
  int get wakeTotalSeconds => wakeMinutes * 60 + wakeSeconds;

  Map<String, Object> toMap() => {
    'ticksEnabled': ticksEnabled,
    'intervalSeconds': intervalSeconds,
    'wakeEnabled': wakeEnabled,
    'wakeMinutes': wakeMinutes,
    'wakeSeconds': wakeSeconds,
  };
}

/// Which part of the running time the timer writes in full ink; the other
/// part is pencilled in lighter.
enum TimerFocus { minutes, seconds }

const defaultSetId = 'default';

/// Persisted id of the built-in personal composites, including older sessions.
const scheduleSetId = 'schedule';

class PracticeSet {
  const PracticeSet(
    this.id,
    this.name, {
    this.uid = '',
    this.description = '',
    this.url = '',
  });

  factory PracticeSet.from(Map row) => PracticeSet(
    row['id'] as String,
    row['name'] as String,
    uid: row['uid'] as String? ?? '',
    description: row['description'] as String? ?? '',
    url: row['url'] as String? ?? '',
  );

  final String id, uid, name, description, url;

  Map<String, String> get metadata => {
    'name': name,
    'description': description,
    'url': url,
  };
}

class DiaryPreferences {
  DiaryPreferences(Map<Object?, Object?> row)
    : active = (row['active'] as List<Object?>).cast<String>().toSet(),
      language = row['language'] as String?,
      lastPracticeSet = row['lastPracticeSet'] as String? ?? defaultSetId,
      timerFocus = row['timerFocus'] == 'seconds'
          ? TimerFocus.seconds
          : TimerFocus.minutes,
      themeMode = ThemeMode.values.firstWhere(
        (mode) => mode.name == row['theme'],
        orElse: () => ThemeMode.system,
      ),
      _legacyInterval = row['interval'] as int? ?? 30,
      audioFiles = {
        for (final entry
            in (row['audioFiles'] as Map<Object?, Object?>? ?? const {})
                .entries)
          entry.key as String: (entry.value as List<Object?>).cast<String>(),
      },
      defaultSetUid = row['defaultSetUid'] as String? ?? '',
      sets = {
        for (final item in (row['sets'] as List? ?? const []).cast<Map>())
          item['id'] as String: PracticeSet.from(item),
      },
      catalog = {
        ...practicesById,
        for (final item in row['catalog'] as List<Object?>? ?? const [])
          (item as Map<Object?, Object?>)['id'] as String: Practice.from(item),
      },
      _legacyWakeMinutes =
          (row['wakeMinutes'] as Map<Object?, Object?>? ?? const {})
              .cast<String, int>(),
      timerSettings = {
        for (final entry
            in (row['timerSettings'] as Map<Object?, Object?>? ?? const {})
                .entries)
          entry.key as String: TimerSettings.from(
            entry.value as Map<Object?, Object?>,
          ),
      },
      formulas = {
        for (final entry
            in (row['formulas'] as Map<Object?, Object?>? ?? const {}).entries)
          entry.key as String: PointsFormula.from(
            entry.value as Map<Object?, Object?>,
          ),
      } {
    // Includes reminders for built-ins without a saved practice override.
    for (final item in (row['reminders'] as List? ?? const []).cast<Map>()) {
      final id = item['practiceId'] as String;
      final practice = catalog[id];
      if (practice != null) {
        catalog[id] = practice.withReminder(PracticeReminder.from(item));
      }
    }
  }

  final Set<String> active;
  final String? language;
  final String lastPracticeSet;
  final TimerFocus timerFocus;
  final ThemeMode themeMode;
  final Map<String, List<String>> audioFiles;
  final int _legacyInterval;
  final Map<String, int> _legacyWakeMinutes;
  final String defaultSetUid;
  final Map<String, PracticeSet> sets;
  final Map<String, Practice> catalog;
  final Map<String, TimerSettings> timerSettings;
  final Map<String, PointsFormula> formulas;

  TimerSettings defaultTimerSettings(Practice practice) => TimerSettings(
    ticksEnabled: practice.ticksByDefault,
    intervalSeconds: _legacyInterval,
    wakeMinutes: _legacyWakeMinutes[practice.id] ?? 10,
  );
}

class DiaryStore {
  const DiaryStore();

  static const _database = MethodChannel('dev.sadhana.diary/database');
  static const _timer = MethodChannel('dev.sadhana.diary/timer');

  Future<DiaryPreferences> preferences() async {
    return DiaryPreferences((await _database.invokeMapMethod('preferences'))!);
  }

  Future<String?> pickBackupFile({required bool export}) =>
      _database.invokeMethod<String>('pickBackupFile', {'export': export});

  Future<void> exportBackup(String uri) async {
    await _database.invokeMethod('exportBackup', {'uri': uri});
    UiSounds.play(UiSound.save);
  }

  Future<({int restored, int skipped})> importBackup(String uri) async {
    final counts = (await _database.invokeMapMethod<String, int>(
      'importBackup',
      {'uri': uri},
    ))!;
    UiSounds.play(UiSound.save);
    return (restored: counts['restored']!, skipped: counts['skipped']!);
  }

  Future<void> setActive(String id, bool active) =>
      _database.invokeMethod('setActive', {'id': id, 'active': active});

  Future<Practice> savePractice(Practice practice) async {
    final row = (await _database.invokeMapMethod(
      'savePractice',
      practice.toMap(),
    ))!;
    UiSounds.play(UiSound.save);
    return Practice.from(row);
  }

  Future<void> setLanguage(String language) =>
      _database.invokeMethod('setLanguage', {'language': language});

  Future<void> setThemeMode(ThemeMode mode) =>
      _database.invokeMethod('setTheme', {'theme': mode.name});

  Future<void> setLastPracticeSet(String id) =>
      _database.invokeMethod('setLastPracticeSet', {'id': id});

  Future<void> setTimerFocus(TimerFocus focus) =>
      _database.invokeMethod('setTimerFocus', {'focus': focus.name});

  Future<PracticeReminder> setPracticeReminder(String id, bool enabled) async {
    final row = await _database.invokeMapMethod('setPracticeReminder', {
      'practiceId': id,
      'enabled': enabled,
    });
    return PracticeReminder.from(row!);
  }

  Future<void> setTimerSettings(String id, TimerSettings settings) =>
      _database.invokeMethod('setTimerSettings', {
        'id': id,
        'settings': settings.toMap(),
      });

  Future<List<String>?> pickPracticeAudio(String id) async {
    final uris = await _database.invokeListMethod<String>('pickAudioFile');
    if (uris == null || uris.isEmpty) return null;
    return _database.invokeListMethod<String>('addPracticeAudio', {
      'id': id,
      'uris': uris,
    });
  }

  Future<List<String>> removePracticeAudio(String id, int index) async =>
      (await _database.invokeListMethod<String>('removePracticeAudio', {
        'id': id,
        'index': index,
      }))!;

  Future<void> setFormula(String id, PointsFormula? formula) =>
      _database.invokeMethod('setFormula', {
        'id': id,
        'source': formula?.source.name,
        'coefficient': formula?.coefficient,
      });

  Future<List<DiaryDay>> days() async {
    final rows = (await _database.invokeListMethod<Map<Object?, Object?>>(
      'days',
    ))!;
    return rows.map(DiaryDay.new).toList();
  }

  Future<List<DiaryEntry>> entries(DateTime first, DateTime last) async {
    final rows = (await _database.invokeListMethod<Map<Object?, Object?>>(
      'entries',
      {'first': dayKey(first), 'last': dayKey(last)},
    ))!;
    return rows.map(DiaryEntry.new).toList();
  }

  Future<DiaryProgress> progress(DateTime day) async {
    final row = (await _database.invokeMapMethod<Object?, Object?>('progress', {
      'through': dayKey(day),
    }))!;
    final entries = (row['entries'] as List<Object?>)
        .cast<Map<Object?, Object?>>()
        .map(DiaryEntry.new)
        .toList();
    final schedules = (row['schedules'] as Map<Object?, Object?>)
        .cast<String, Map<Object?, Object?>>()
        .map((day, weekdays) => MapEntry(day, weekdays.cast<String, int>()));
    return DiaryProgress(day, entries, schedules);
  }

  Future<List<DiaryEntry>> practiceEntries(Practice practice) async {
    final rows = (await _database.invokeListMethod<Map<Object?, Object?>>(
      'practiceEntries',
      {'id': practice.id},
    ))!;
    return rows.map(DiaryEntry.new).toList();
  }

  Future<void> save({
    required Practice practice,
    required int rating,
    required TimeOfDay startTime,
    DiaryEntry? editing,
    String? alarmId,
    DateTime? newEntryDay,
    int? durationMinutes,
    bool measured = false,
    int? distance,
    int? quantity,
    String? unitLabel,
    String? comment,
  }) async {
    await _database.invokeMethod('save', {
      'id': editing?.id,
      'alarm_id': ?alarmId,
      'start_minute': startTime.hour * 60 + startTime.minute,
      if (newEntryDay != null) 'day': dayKey(newEntryDay),
      'practice_id': practice.id,
      'rating': rating,
      'duration_seconds': durationMinutes == null ? null : durationMinutes * 60,
      'measured': measured,
      'distance_km': distance,
      'quantity': quantity,
      'unit_label': unitLabel,
      'comment': comment,
    });
    UiSounds.play(UiSound.check);
  }

  /// Returns the run that groups the saved entries.
  Future<String> saveComposite(
    String practiceId,
    List<Map<String, Object?>> entries, {
    Practice? updatedPlan,
    String? alarmId,
  }) async {
    final run = await _database.invokeMethod<String>('saveComposite', {
      'practiceId': practiceId,
      'entries': entries,
      'updatedPlan': ?updatedPlan?.toMap(),
      'alarm_id': ?alarmId,
    });
    UiSounds.play(UiSound.check);
    return run!;
  }

  Future<void> delete(DiaryEntry entry) async {
    await _database.invokeMethod('delete', {'id': entry.id});
    UiSounds.play(UiSound.delete);
  }

  Future<void> startTimer({
    required String practiceId,
    required int? intervalSeconds,
    required int? wakeSeconds,
    required bool russian,
    String? alarmId,
    List<Map<String, Object?>>? steps,
  }) => _timer.invokeMethod('start', {
    'steps': ?steps,
    'alarmId': ?alarmId,
    'practiceId': practiceId,
    'intervalSeconds': intervalSeconds,
    'wakeSeconds': wakeSeconds,
    'russian': russian,
  });

  Future<Map<Object?, Object?>?> timerSession() =>
      _timer.invokeMapMethod<Object?, Object?>('session');

  /// Moves the wake-up alarm of the running session (the end of the
  /// countdown) to [seconds] after its start, or clears it.
  Future<void> setTimerWake(int? seconds) =>
      _timer.invokeMethod('setWake', {'seconds': seconds});

  /// Target the displayed step so a late tap cannot skip the following one.
  Future<void> timerControl(String method, {int? step}) =>
      _timer.invokeMethod(method, step == null ? null : {'step': step});

  Future<int> timerElapsed() async =>
      (await _timer.invokeMethod<int>('elapsed'))!;

  Future<int> finishTimer() async =>
      (await _timer.invokeMethod<int>('finish'))!;

  Future<void> openAlarmSettings() => _timer.invokeMethod('openAlarmSettings');
}

class DiaryProgress {
  DiaryProgress(this.day, this.entries, Map<String, Map<String, int>> schedules)
    : regularity = PracticeRegularity(day, entries, schedules);

  final DateTime day;
  final List<DiaryEntry> entries;
  final PracticeRegularity regularity;
}

/// A practice has one scheduled completion per calendar day. Store the
/// coefficient in tenths so repeated changes have no rounding drift.
class PracticeRegularity {
  static const _initialCoefficient = 5;

  PracticeRegularity(
    DateTime today,
    Iterable<DiaryEntry> entries,
    Map<String, Map<String, int>> schedules,
  ) {
    if (schedules.isEmpty) return;
    final todayKey = dayKey(today);
    final changes =
        schedules.keys.where((day) => day.compareTo(todayKey) <= 0).toList()
          ..sort();
    if (changes.isEmpty) return;

    final completed = {
      for (final entry in entries) (entry.practiceId, entry.day),
    };
    final coefficients = <String, int>{};
    for (var index = 0; index < changes.length; index++) {
      final schedule = schedules[changes[index]]!;
      if (schedule.isEmpty) continue;
      final end = index + 1 < changes.length
          ? DateTime.parse('${changes[index + 1]}T00:00:00Z')
          : today.add(const Duration(days: 1));
      for (
        var day = DateTime.parse('${changes[index]}T00:00:00Z');
        day.isBefore(end);
        day = day.add(const Duration(days: 1))
      ) {
        final key = dayKey(day);
        final weekday = 1 << (day.weekday - 1);
        for (final MapEntry(key: id, value: weekdays) in schedule.entries) {
          if (weekdays & weekday == 0) continue;
          final coefficient = coefficients[id] ?? _initialCoefficient;
          if (completed.contains((id, key))) {
            final earned = (coefficient + 1).clamp(1, 10);
            coefficients[id] = earned;
            forEntries[(id, key)] = earned;
          } else if (day != today) {
            coefficients[id] = (coefficient - 1).clamp(1, 10);
          }
        }
      }
    }
    for (final id in schedules[changes.last]!.keys) {
      current[id] = coefficients[id] ?? _initialCoefficient;
    }
  }

  final current = <String, int>{};
  final forEntries = <(String, String), int>{};
}

class ComparisonPeriod {
  ComparisonPeriod(this.from, this.through);

  final DateTime from;
  final DateTime through;

  Iterable<DiaryEntry> select(Iterable<DiaryEntry> entries) {
    final lower = dayKey(from);
    final upper = dayKey(through);
    return entries.where(
      (entry) =>
          entry.day.compareTo(lower) >= 0 && entry.day.compareTo(upper) <= 0,
    );
  }
}

class PeriodStats {
  const PeriodStats(this.count, this.average, this.minutes, this.distance);

  factory PeriodStats.from(Iterable<DiaryEntry> entries) {
    var count = 0;
    var ratings = 0;
    int? minutes;
    int? distance;
    for (final entry in entries) {
      count++;
      ratings += entry.rating;
      final duration = entry.durationMinutes;
      final km = entry.distance;
      if (duration != null) minutes = (minutes ?? 0) + duration;
      if (km != null) distance = (distance ?? 0) + km;
    }
    return PeriodStats(
      count,
      count == 0 ? null : (ratings / count).round(),
      minutes,
      distance,
    );
  }

  final int count;
  final int? average;
  final int? minutes;
  final int? distance;
}
