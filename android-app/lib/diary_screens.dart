import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'diary.dart';
import 'diary_editor.dart';
import 'practice_editor.dart';
import 'practice_sets.dart';
import 'practice_alarms.dart';
import 'ui.dart';
import 'points_settings.dart';

class PracticeSetScreen extends StatefulWidget {
  const PracticeSetScreen({
    required this.initial,
    required this.audioButton,
    required this.settingsFor,
    required this.sets,
    required this.set,
    required this.catalog,
    required this.onChange,
    required this.onPracticeSaved,
    required this.onLaunch,
    required this.formulas,
    required this.onFormulaChanged,
    super.key,
  });

  final Map<String, PointsFormula> formulas;
  final Future<void> Function(String, PointsFormula?) onFormulaChanged;
  final Map<String, Practice> catalog;
  final Map<String, PracticeSet> sets;
  final PracticeSet set;
  final Set<String> initial;
  final Widget Function(Practice) audioButton;
  final TimerSettings Function(Practice) settingsFor;
  final Future<void> Function(String, bool) onChange;
  final Future<Practice> Function(Practice) onPracticeSaved;
  final Future<void> Function(Practice) onLaunch;

  @override
  State<PracticeSetScreen> createState() => _PracticeSetScreenState();
}

class _PracticeSetScreenState extends State<PracticeSetScreen> {
  late final Set<String> _selection = {...widget.initial};
  final Set<String> _pending = {};
  late final _formulas = {...widget.formulas};
  bool get _personal => widget.set.id == scheduleSetId;
  Map<String, Practice> get _current => {
    for (final p in widget.catalog.values)
      if (p.setId == widget.set.id ||
          widget.set.id == defaultSetId &&
              p.setId != scheduleSetId &&
              !widget.sets.containsKey(p.setId))
        p.id: p,
  };

  void _editPractice([Practice? practice]) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PracticeEditor(
          catalog: _personal ? widget.catalog : _current,
          audioButton: widget.audioButton,
          settingsFor: widget.settingsFor,
          setId: widget.set.id,
          sets: widget.sets,
          practice: practice,
          hasFormulaOverride: _formulas.containsKey(practice?.id),
          onSave: _savePractice,
        ),
      ),
    );
  }

  Future<void> _savePractice(Practice changes) async {
    final saved = await widget.onPracticeSaved(changes);
    if (!mounted) return;
    setState(() {
      if (saved.archived) {
        _selection.remove(saved.id);
      } else if (changes.id.isEmpty) {
        _selection.add(saved.id);
      }
    });
  }

  Future<void> _launch(Practice practice) async {
    await widget.onLaunch(practice);
    // The timer can save a revised plan.
    if (mounted) setState(() {});
  }

  Future<void> _deletePractice(Practice practice) async {
    if (!await confirmPracticeDeletion(context, practice, widget.catalog) ||
        !mounted) {
      return;
    }
    setState(() => _pending.add(practice.id));
    try {
      await _savePractice(practice.asArchived());
    } catch (error) {
      if (mounted) showStorageError(context, error);
    } finally {
      if (mounted) setState(() => _pending.remove(practice.id));
    }
  }

  Future<void> _editFormula(Practice practice) async {
    await Navigator.of(context).push<PointsFormula>(
      MaterialPageRoute(
        builder: (_) => PointsSettingsScreen(
          practice: practice,
          initial: _formulas[practice.id] ?? practice.defaultFormula,
          onSave: (formula) async {
            final defaults = practice.defaultFormula;
            final usesDefaults =
                formula.source == defaults.source &&
                formula.coefficient == defaults.coefficient;
            await widget.onFormulaChanged(
              practice.id,
              usesDefaults ? null : formula,
            );
            if (!mounted) return;
            setState(() {
              if (usesDefaults) {
                _formulas.remove(practice.id);
              } else {
                _formulas[practice.id] = formula;
              }
            });
          },
        ),
      ),
    );
  }

  Future<void> _change(Practice practice, bool active) async {
    if (_pending.contains(practice.id)) return;
    setState(() {
      _pending.add(practice.id);
      if (active) {
        _selection.add(practice.id);
      } else {
        _selection.remove(practice.id);
      }
    });
    try {
      await widget.onChange(practice.id, active);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (active) {
          _selection.remove(practice.id);
        } else {
          _selection.add(practice.id);
        }
      });
      showStorageError(context);
    } finally {
      if (mounted) setState(() => _pending.remove(practice.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final visible = _current.values.compositesFirst
        .where((practice) => !practice.archived)
        .toList();
    final activeCount = visible
        .where((practice) => _selection.contains(practice.id))
        .length;
    return Scaffold(
      appBar: AppBar(
        title: OneLine(
          Text(widget.set.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
      bottomNavigationBar: BottomActionBar(
        children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
            icon: const Icon(Icons.add_rounded),
            onPressed: _editPractice,
            label: OneLine(
              Text(
                _personal
                    ? context.textFor(
                        'Создать составную практику',
                        'Create composite practice',
                      )
                    : context.textFor('Добавить практику', 'Add practice'),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: ListView.separated(
          padding: Space.page,
          itemCount: visible.length + 1,
          separatorBuilder: (_, index) =>
              SizedBox(height: index == 0 ? Space.l : Space.s),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.set.description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.s),
                      child: Text(widget.set.description),
                    ),
                  if (widget.set.url.isNotEmpty)
                    TextButton.icon(
                      onPressed: () async {
                        try {
                          await SetFiles.open(widget.set.url);
                        } catch (error) {
                          if (context.mounted) showStorageError(context, error);
                        }
                      },
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(widget.set.url),
                    ),
                  Text(
                    visible.isEmpty
                        ? context.textFor(
                            'В наборе пока нет практик. Добавьте свою.',
                            'The set is empty. Add your own practice.',
                          )
                        : context.textFor(
                            'Включённые практики показываются на экране «Сегодня». '
                                'Активно: $activeCount из ${visible.length}.',
                            'Enabled practices appear on Today. '
                                'Active: $activeCount of ${visible.length}.',
                          ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              );
            }
            final practice = visible[index - 1];
            final pending = _pending.contains(practice.id);
            return Sheet(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: const EdgeInsets.fromLTRB(
                      Space.l,
                      Space.xs,
                      Space.m,
                      0,
                    ),
                    secondary: PracticeMark(practice),
                    title: Text(context.practiceTitle(practice)),
                    subtitle: Text(
                      practice.reminder != null
                          ? context.timerDescription(practice)
                          : _personal
                          ? sessionSteps(context, practice, widget.catalog)
                          : practice.isComposite
                          ? context.textFor(
                              'Этапов — ${practice.steps.length} · ${context.minutesText(practice.totalSeconds ~/ 60)}',
                              'Steps — ${practice.steps.length} · ${context.minutesText(practice.totalSeconds ~/ 60)}',
                            )
                          : formulaText(
                              context,
                              _formulas[practice.id] ?? practice.defaultFormula,
                              practice,
                            ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    value: _selection.contains(practice.id),
                    onChanged: pending
                        ? null
                        : (active) => _change(practice, active),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.s,
                      0,
                      Space.xs,
                      Space.xs,
                    ),
                    child: Row(
                      children: [
                        // The links wrap under each other on a narrow
                        // screen instead of running off it.
                        Expanded(
                          child: Wrap(
                            children: [
                              if (!practice.isComposite)
                                InkLink(
                                  context.textFor('Очки', 'Points'),
                                  onPressed: pending
                                      ? null
                                      : () => _editFormula(practice),
                                  leading: DoodleIcon(
                                    Doodle.star,
                                    size: 18,
                                    color: colors.accentInk,
                                  ),
                                ),
                              InkLink(
                                context.textFor('Изменить', 'Edit'),
                                onPressed: pending
                                    ? null
                                    : () => _editPractice(practice),
                                leading: DoodleIcon(
                                  Doodle.pencil,
                                  size: 18,
                                  color: colors.accentInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (practice.isComposite && practice.hasTimer)
                          IconButton(
                            tooltip: context.textFor(
                              'Открыть таймер',
                              'Open timer',
                            ),
                            icon: const Icon(Icons.play_arrow_rounded),
                            onPressed: pending ? null : () => _launch(practice),
                          )
                        else if (!practice.isComposite)
                          widget.audioButton(practice),
                        IconButton(
                          tooltip: context.textFor(
                            'Удалить практику',
                            'Delete practice',
                          ),
                          icon: const DoodleIcon(Doodle.trash),
                          color: colors.accentInk,
                          onPressed: pending
                              ? null
                              : () => _deletePractice(practice),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The three parts of «Сегодня» that fold away.
enum TodaySection { schedule, practices, entries }

class TodayScreen extends StatelessWidget {
  const TodayScreen({
    required this.day,
    required this.isYesterday,
    required this.entries,
    required this.regularity,
    required this.active,
    required this.sets,
    required this.expandedSet,
    required this.onExpandSet,
    required this.catalog,
    required this.onCatalog,
    required this.onReminder,
    required this.pendingReminders,
    required this.exactAllowed,
    required this.onNew,
    required this.onTimer,
    required this.onPracticeEntries,
    required this.onEntry,
    this.sessions = const [],
    this.folded = const {},
    this.onFold,
    this.onSchedule,
    this.onSession,
    this.onHistory,
    this.points = 0,
    this.now,
    super.key,
  });

  final DateTime day;
  final bool isYesterday;
  final List<DiaryEntry> entries;
  final int points;
  final Map<String, int> regularity;
  final Set<String> active;
  final Map<String, PracticeSet> sets;
  final String? expandedSet;
  final ValueChanged<String?> onExpandSet;
  final Map<String, Practice> catalog;
  final VoidCallback onCatalog;
  final ValueChanged<Practice> onReminder;
  final Set<String> pendingReminders;
  final bool exactAllowed;
  final ValueChanged<Practice> onNew;
  final ValueChanged<Practice> onTimer;
  final ValueChanged<Practice> onPracticeEntries;
  final ValueChanged<DiaryEntry> onEntry;

  /// Sessions scheduled for [day], in order of time.
  final List<ScheduledSession> sessions;
  final Set<TodaySection> folded;
  final ValueChanged<TodaySection>? onFold;
  final VoidCallback? onSchedule;

  /// Opens a session's plan (or, yesterday, logs it).
  final void Function(ScheduledSession, bool manual)? onSession;
  final VoidCallback? onHistory;

  /// The time of day the schedule is compared with; now if null.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final scheduledIds = sessions.map((s) => s.practice.id).toSet();
    final enabled = catalog.values.compositesFirst
        .where(
          (practice) =>
              !practice.archived &&
              !scheduledIds.contains(practice.id) &&
              (active.contains(practice.id) ||
                  (!isYesterday && practice.reminder?.enabled == true)),
        )
        .toList();
    final groups = enabled.groupedBySet(sets);
    final openSet = expandedSet == null || groups.containsKey(expandedSet)
        ? expandedSet
        : groups.keys.firstOrNull;
    final byPractice = <String, List<DiaryEntry>>{};
    for (final entry in entries) {
      (byPractice[entry.practiceId] ??= []).add(entry);
      if (entry.compositeId case final id?) {
        (byPractice[id] ??= []).add(entry);
      }
    }
    final theme = Theme.of(context);
    final minutes = entries.fold(
      0,
      (total, entry) => total + (entry.durationMinutes ?? 0),
    );
    // Older entries have no alarm id. Count them only for the first
    // occurrence that day, never for every alarm of the same practice.
    final firstAlarm = <String, String>{};
    final targets = <String, String>{};
    for (final session in sessions) {
      final id = session.practice.id;
      firstAlarm.putIfAbsent(id, () => session.alarm.id);
      targets[session.alarm.id] = id;
    }
    final byAlarm = <String, List<DiaryEntry>>{};
    for (final entry in entries) {
      final id = entry.compositeId ?? entry.practiceId;
      final alarm = entry.alarmId ?? firstAlarm[id];
      if (alarm != null && targets[alarm] == id) {
        (byAlarm[alarm] ??= []).add(entry);
      }
    }
    final doneSessions = byAlarm.length;
    final clock = now ?? DateTime.now();
    final minuteNow = clock.hour * 60 + clock.minute;

    Widget? bell(Practice practice) {
      final reminder = practice.reminder;
      if (isYesterday || reminder == null) return null;
      final running = reminder.enabled && exactAllowed;
      final color = running
          ? theme.colorScheme.secondary
          : theme.colorScheme.onSurfaceVariant;
      final interval = context.minutesText(reminder.minutes);
      return Semantics(
        toggled: running,
        child: IconButton(
          tooltip: running
              ? context.textFor(
                  'Выключить напоминание · $interval',
                  'Turn off reminder · $interval',
                )
              : context.textFor(
                  'Включить напоминание · $interval',
                  'Turn on reminder · $interval',
                ),
          style: IconButton.styleFrom(
            foregroundColor: color,
            side: BorderSide(color: color, width: 1.2),
          ),
          onPressed: pendingReminders.contains(practice.id)
              ? null
              : () => onReminder(practice),
          icon: Icon(
            running
                ? Icons.notifications_active_rounded
                : Icons.notifications_none_rounded,
            color: color,
          ),
        ),
      );
    }

    Widget section(
      TodaySection key,
      String title,
      String count,
      List<Widget> children, {
      Widget? trailing,
    }) => _FoldSection(
      title: title,
      count: count,
      folded: folded.contains(key),
      onToggle: onFold == null ? null : () => onFold!(key),
      trailing: trailing,
      children: children,
    );

    return ListView(
      key: const PageStorageKey('today'),
      padding: Space.page,
      children: [
        _DaySummary(
          done: doneSessions,
          total: sessions.length,
          minutes: minutes,
          points: points,
        ),
        section(
          TodaySection.schedule,
          context.textFor('Расписание', 'Schedule'),
          sessions.isEmpty
              ? ''
              : context.textFor(
                  '$doneSessions из ${sessions.length}',
                  '$doneSessions of ${sessions.length}',
                ),
          [
            if (sessions.isEmpty)
              Text(
                isYesterday
                    ? context.textFor(
                        'Вчера занятий по расписанию не было.',
                        'Nothing was scheduled yesterday.',
                      )
                    : context.textFor(
                        'На сегодня занятий нет. Соберите занятие во вкладке «Расписание».',
                        'Nothing scheduled today. Put a session together in Schedule.',
                      ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            for (final session in sessions)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.s),
                child: _SessionRow(
                  session: session,
                  bell: bell(session.practice),
                  entries: byAlarm[session.alarm.id] ?? const [],
                  isYesterday: isYesterday,
                  due: !isYesterday && session.minute <= minuteNow,
                  onOpen: onSession == null
                      ? null
                      : () => onSession!(session, false),
                  onLog: onSession == null
                      ? null
                      : () => onSession!(session, true),
                  onEntries: () => onPracticeEntries(session.practice),
                ),
              ),
          ],
        ),
        section(
          TodaySection.practices,
          context.textFor('Практики', 'Practices'),
          '${enabled.length}',
          trailing: IconButton(
            tooltip: context.textFor('Изменить список', 'Edit list'),
            onPressed: onCatalog,
            icon: DoodleIcon(
              Doodle.pencil,
              size: 22,
              color: theme.colorScheme.accentInk,
            ),
          ),
          [
            if (enabled.isEmpty)
              EmptyState(
                doodle: Doodle.lotus,
                title: context.textFor(
                  'Выберите, что практикуете',
                  'Choose what you practice',
                ),
                detail: context.textFor(
                  'Откройте набор и включите практики, чтобы они появились здесь.',
                  'Open a set and turn on practices to show them here.',
                ),
                action: FilledButton.icon(
                  onPressed: onCatalog,
                  icon: const DoodleIcon(Doodle.checklist, size: 22),
                  label: Text(
                    context.textFor('Выбрать практики', 'Choose practices'),
                  ),
                ),
              ),
            for (final group in groups.entries) ...[
              if (groups.length > 1)
                _PracticeSetHeader(
                  key: ValueKey(group.key),
                  name: context.setTitle(group.key, sets),
                  done: group.value
                      .where((p) => byPractice.containsKey(p.id))
                      .length,
                  total: group.value.length,
                  expanded: group.key == openSet,
                  onToggle: () =>
                      onExpandSet(group.key == openSet ? null : group.key),
                ),
              if (groups.length == 1 || group.key == openSet)
                for (final practice in group.value)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.s),
                    child: _PracticeRow(
                      practice: practice,
                      entries: byPractice[practice.id] ?? const [],
                      isYesterday: isYesterday,
                      regularity: regularity[practice.id],
                      onEntries: () => onPracticeEntries(practice),
                      bell: bell(practice),
                      onTimer: !isYesterday && practice.hasTimer
                          ? () => onTimer(practice)
                          : null,
                      onNew: () => onNew(practice),
                    ),
                  ),
            ],
          ],
        ),
        section(
          TodaySection.entries,
          isYesterday
              ? context.textFor('Записи за вчера', 'Yesterday’s entries')
              : context.textFor('Записи за сегодня', 'Today’s entries'),
          '${entries.length}',
          [
            if (entries.isEmpty)
              Text(
                isYesterday
                    ? context.textFor(
                        'За вчера записей нет.',
                        'No entries yesterday.',
                      )
                    : context.textFor(
                        'За сегодня записей пока нет. Нажмите «+» у практики, чтобы отметить выполнение.',
                        'No entries today. Tap “+” next to a practice to log it.',
                      ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ..._groupedEntries(context),
            if (onHistory != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: onHistory,
                  child: Text(
                    context.textFor('Вся история →', 'All history →'),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// Entries of one session under its name, the rest after them.
  Iterable<Widget> _groupedEntries(BuildContext context) sync* {
    final runs = <String, List<DiaryEntry>>{};
    final single = <DiaryEntry>[];
    for (final entry in entries) {
      if (entry.runId case final run?) {
        (runs[run] ??= []).add(entry);
      } else {
        single.add(entry);
      }
    }
    final theme = Theme.of(context);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.xs, Space.s, 0, Space.s),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: handFont,
          fontWeight: FontWeight.w700,
          fontSize: 21,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    for (final run in runs.values) {
      final ordered = [...run]..sort((a, b) => b.id.compareTo(a.id));
      final parent = catalog[ordered.first.compositeId];
      final time = ordered.first.startTime;
      yield heading(
        [
          if (parent != null) context.practiceTitle(parent),
          time.format(context),
        ].join(' · '),
      );
      yield* entryCards(context, ordered, catalog, onEntry);
    }
    if (single.isNotEmpty) {
      if (runs.isNotEmpty) {
        yield heading(context.textFor('Отдельно', 'On their own'));
      }
      yield* entryCards(context, single, catalog, onEntry);
    }
  }
}

/// A heading that folds its part of the screen away; folded, it keeps a
/// short count beside the title.
class _FoldSection extends StatelessWidget {
  const _FoldSection({
    required this.title,
    required this.count,
    required this.folded,
    required this.onToggle,
    required this.children,
    this.trailing,
  });

  final String title;
  final String count;
  final bool folded;
  final VoidCallback? onToggle;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: Space.l),
          child: Semantics(
            button: true,
            expanded: !folded,
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(cardRadius),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Flexible(
                      flex: 6,
                      child: Semantics(
                        header: true,
                        child: ButtonLabel(
                          title,
                          style: TextStyle(
                            fontFamily: handFont,
                            fontWeight: FontWeight.w700,
                            fontSize: 30,
                            height: 1.1,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ),
                    if (folded && count.isNotEmpty) ...[
                      const SizedBox(width: Space.s),
                      Text(
                        count,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (!folded && trailing != null) trailing!,
                    const Spacer(),
                    AnimatedRotation(
                      turns: folded ? 0 : 0.5,
                      duration: const Duration(milliseconds: 200),
                      child: Padding(
                        // Flush with the right edge of the cards below.
                        padding: const EdgeInsets.symmetric(vertical: Space.s),
                        child: DoodleIcon(
                          Doodle.chevron,
                          size: 24,
                          label: folded
                              ? context.textFor('Развернуть', 'Expand')
                              : context.textFor('Свернуть', 'Collapse'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.xs),
        if (!folded) ...children,
      ],
    );
  }
}

class _PracticeSetHeader extends StatelessWidget {
  const _PracticeSetHeader({
    required this.name,
    required this.done,
    required this.total,
    required this.expanded,
    required this.onToggle,
    super.key,
  });

  final String name;
  final int done;
  final int total;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = expanded ? colors.accentInk : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      expanded: expanded,
      child: InkWell(
        borderRadius: BorderRadius.circular(cardRadius),
        onTap: () {
          onToggle();
          if (expanded) return;
          // Closing a long set above can move this heading off screen.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              Scrollable.ensureVisible(
                context,
                alignmentPolicy:
                    ScrollPositionAlignmentPolicy.keepVisibleAtStart,
              );
            }
          });
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              DoodleIcon(Doodle.box, color: ink, size: 22),
              const SizedBox(width: Space.s),
              Expanded(
                child: ButtonLabel(
                  name,
                  style: theme.textTheme.titleMedium?.copyWith(color: ink),
                ),
              ),
              const SizedBox(width: Space.s),
              Text(
                '$done/$total',
                style: theme.textTheme.bodyMedium?.copyWith(color: ink),
              ),
              const SizedBox(width: Space.s),
              AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: DoodleIcon(Doodle.chevron, color: ink, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

ButtonStyle _todayActionStyle(ColorScheme colors) => IconButton.styleFrom(
  foregroundColor: colors.accentInk,
  side: BorderSide(color: colors.accentInk, width: 1.2),
);

/// A session on today's schedule: its time in a ring, its name and one
/// line of state; a ▶ while it is still to be done.
class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.session,
    required this.entries,
    required this.isYesterday,
    required this.due,
    required this.onOpen,
    required this.onLog,
    required this.onEntries,
    required this.bell,
  });

  final ScheduledSession session;
  final List<DiaryEntry> entries;
  final bool isYesterday;
  final bool due;
  final VoidCallback? onOpen;
  final VoidCallback? onLog;
  final VoidCallback onEntries;
  final Widget? bell;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final done = entries.isNotEmpty;
    final timeRing = TimeRing(
      minute: session.minute,
      done: done,
      due: due && !done,
    );
    final practice = session.practice;
    final planned = practice.totalSeconds ~/ 60;
    final canStart = !isYesterday && practice.hasTimer;
    final spent = entries.fold(0, (sum, e) => sum + (e.durationMinutes ?? 0));
    final status = done
        ? spent == 0
              ? context.textFor('Выполнено', 'Done')
              : context.minutesText(spent)
        : isYesterday
        ? context.textFor('пропущено', 'missed')
        : practice.reminder != null
        ? context.timerDescription(practice)
        : due
        ? [
            context.textFor('пора', 'time now'),
            if (planned > 0) context.minutesText(planned),
          ].join(' · ')
        : planned > 0
        ? context.minutesText(planned)
        : practice.isComposite
        ? context.textFor('по готовности', 'until done')
        : practice.hasTimer
        ? context.textFor('С таймером', 'Timed practice')
        : context.textFor('Без таймера', 'No timer');
    final statusColor = done
        ? colors.secondary
        : due || isYesterday
        ? colors.accentInk
        : colors.onSurfaceVariant;
    return Sheet(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: done
            ? null
            : bell != null
            ? onLog
            : onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.m,
            Space.m,
            Space.s,
            Space.m,
          ),
          child: Row(
            children: [
              if (done)
                IconButton(
                  tooltip: context.textFor('Записи занятия', 'Session entries'),
                  padding: EdgeInsets.zero,
                  onPressed: onEntries,
                  icon: timeRing,
                )
              else
                timeRing,
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        context.practiceTitle(session.practice),
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: done ? colors.onSurfaceVariant : null,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (done) ...[
                          Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: statusColor,
                          ),
                          const SizedBox(width: 2),
                        ],
                        Flexible(
                          child: Text(
                            status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: statusColor,
                              fontWeight: due && !done ? FontWeight.w600 : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (bell != null)
                bell!
              else if (!done && canStart && onOpen != null)
                IconButton(
                  tooltip: practice.isComposite
                      ? context.textFor('Открыть занятие', 'Open session')
                      : context.textFor('Открыть таймер', 'Open timer'),
                  style: due || !practice.isComposite
                      ? _todayActionStyle(colors)
                      : null,
                  onPressed: onOpen,
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              if (!done &&
                  (isYesterday ||
                      !practice.isComposite ||
                      !practice.hasTimer) &&
                  onLog != null)
                IconButton(
                  tooltip: practice.isComposite
                      ? context.textFor('Отметить занятие', 'Log the session')
                      : context.textFor('Добавить выполнение', 'Log practice'),
                  style: _todayActionStyle(colors),
                  onPressed: onLog,
                  icon: const Icon(Icons.add_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DaySummary extends StatelessWidget {
  const _DaySummary({
    required this.done,
    required this.total,
    required this.minutes,
    required this.points,
  });

  final int done;
  final int total;
  final int minutes;
  final int points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = colors.brightness == Brightness.dark;
    // Manila writing paper on kraft, deep terracotta on the dark sheet.
    final ink = dark ? colors.onPrimaryContainer : colors.onSurface;
    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              color: ink,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium?.copyWith(
              color: ink.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
    Widget divider() => SketchTick(color: ink.withValues(alpha: 0.3));
    return PaperNote(
      color: dark ? colors.primaryContainer : Kraft.manila,
      padding: const EdgeInsets.symmetric(vertical: Space.l),
      child: Row(
        children: [
          stat('$done/$total', context.textFor('занятий', 'sessions')),
          divider(),
          stat(context.number(minutes), context.textFor('минут', 'minutes')),
          divider(),
          stat(context.number(points), context.pointsWord(points)),
        ],
      ),
    );
  }
}

class _PracticeRow extends StatelessWidget {
  const _PracticeRow({
    required this.practice,
    required this.entries,
    required this.isYesterday,
    required this.regularity,
    required this.onEntries,
    required this.bell,
    required this.onTimer,
    required this.onNew,
  });

  final Practice practice;
  final List<DiaryEntry> entries;
  final bool isYesterday;
  final int? regularity;
  final VoidCallback onEntries;
  final Widget? bell;
  final VoidCallback? onTimer;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final count = practice.isComposite
        ? entries.map((e) => e.runId).toSet().length
        : entries.length;
    final minutes = entries.fold(0, (sum, e) => sum + (e.durationMinutes ?? 0));
    final km = entries.fold(0, (sum, e) => sum + (e.distance ?? 0));
    final quantity = entries.fold(0, (sum, e) => sum + (e.quantity ?? 0));
    final unit = practice.unitLabel ?? context.textFor('ед.', 'units');
    final status = count == 0
        ? bell != null
              ? context.timerDescription(practice)
              : context.textFor('Не отмечено', 'Not logged yet')
        : [
            context.timesText(count),
            if (minutes > 0) context.minutesText(minutes),
            if (!practice.isComposite && km > 0)
              '${context.number(km)} ${context.textFor('км', 'km')}',
            if (!practice.isComposite && quantity > 0)
              '${context.number(quantity)} $unit',
          ].join(' · ');
    return Sheet(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.s, Space.m),
      child: Row(
        children: [
          InkWell(
            customBorder: const CircleBorder(),
            onTap: onEntries,
            child: PracticeStatus(
              practice: practice,
              count: count,
              isYesterday: isYesterday,
              regularity: regularity,
            ),
          ),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    context.practiceTitle(practice),
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: 2),
                // One line on every screen: a narrow one shrinks it
                // rather than wrapping or cutting it.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    status,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: count == 0
                          ? colors.onSurfaceVariant
                          : colors.accentInk,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (bell != null)
            bell!
          else if (onTimer case final onTimer?)
            IconButton(
              style: _todayActionStyle(colors),
              tooltip: context.textFor('Открыть таймер', 'Open timer'),
              onPressed: onTimer,
              icon: const Icon(Icons.play_arrow_rounded),
            ),
          IconButton(
            style: _todayActionStyle(colors),
            tooltip: context.textFor('Добавить выполнение', 'Log practice'),
            onPressed: onNew,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
    );
  }
}

class _RegularityRing extends CustomPainter {
  const _RegularityRing(this.coefficient, this.active, this.inactive);

  final int coefficient;
  final Color active;
  final Color inactive;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 4.0;
    final ring = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    if (coefficient == 10) {
      canvas.drawOval(ring, paint..color = active);
      return;
    }
    const step = 2 * math.pi / 10;
    const gap = step / 6;
    for (var i = 0; i < 10; i++) {
      canvas.drawArc(
        ring,
        -math.pi / 2 + i * step + gap / 2,
        step - gap,
        false,
        paint..color = i < coefficient ? active : inactive,
      );
    }
  }

  @override
  bool shouldRepaint(_RegularityRing oldDelegate) =>
      coefficient != oldDelegate.coefficient ||
      active != oldDelegate.active ||
      inactive != oldDelegate.inactive;
}

/// The centre counts today's or yesterday's completions. The outer ring
/// shows regularity independently, once per scheduled day.
class PracticeStatus extends StatelessWidget {
  const PracticeStatus({
    required this.practice,
    required this.count,
    required this.isYesterday,
    required this.regularity,
    super.key,
  });

  final Practice practice;
  final int count;
  final bool isYesterday;
  final int? regularity;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final coefficient = regularity;
    final value = coefficient == null
        ? null
        : NumberFormat.decimalPatternDigits(
            locale: context.language,
            decimalDigits: 1,
          ).format(coefficient / 10);
    final dark = colors.brightness == Brightness.dark;
    final fill = switch (count) {
      0 => colors.surfaceContainerHighest,
      1 => dark ? const Color(0xFF6E7A3C) : Kraft.olive,
      _ => dark ? const Color(0xFF506595) : Kraft.indigo,
    };
    const chalk = Color(0xFFFFF8EE);
    return Tooltip(
      message: value == null
          ? context.textFor('Записи практики', 'Practice entries')
          : context.textFor(
              'Записи практики\nКоэффициент регулярности — $value',
              'Practice entries\nRegularity coefficient — $value',
            ),
      child: Semantics(
        button: true,
        label: isYesterday
            ? context.textFor(
                'Выполнений вчера — $count',
                'Completions yesterday — $count',
              )
            : context.textFor(
                'Выполнений сегодня — $count',
                'Completions today — $count',
              ),
        child: ExcludeSemantics(
          child: SizedBox.square(
            dimension: 48,
            child: CustomPaint(
              painter: coefficient == null
                  ? null
                  : _RegularityRing(
                      coefficient,
                      regularityColor(coefficient, colors.brightness),
                      dark ? Kraft.pencilDark : const Color(0xFFDFD1BB),
                    ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Container(
                  decoration: ShapeDecoration(
                    color: fill,
                    shape: SketchBorder(
                      side: inkLine(colors, width: 1.1),
                      radius: 18,
                      wobble: 1,
                      seed: practice.id.hashCode % 50,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: switch (count) {
                    0 => PracticeGlyph(
                      practice,
                      color: dark
                          ? colors.onSecondaryContainer
                          : colors.onSurfaceVariant,
                    ),
                    1 => const DoodleIcon(Doodle.check, size: 24, color: chalk),
                    _ => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const DoodleIcon(
                              Doodle.check,
                              size: 14,
                              color: chalk,
                            ),
                            const SizedBox(width: 1),
                            Text(
                              '$count',
                              style: const TextStyle(
                                color: chalk,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                height: 1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

List<String> _entryDetails(BuildContext context, DiaryEntry entry) => [
  entry.startTime.format(context),
  if (entry.durationMinutes case final minutes?) context.minutesText(minutes),
  if (entry.distance case final km?)
    '${context.number(km)} ${context.textFor('км', 'km')}',
  if (entry.quantity case final quantity?)
    '${context.number(quantity)} ${entry.unitLabel ?? context.textFor('ед.', 'units')}',
];

/// The rating of an entry as a teacher's mark: the number written by hand
/// and circled in olive pen, with a pencilled "/9" beside it.
class RatingPill extends StatelessWidget {
  const RatingPill(this.rating, {super.key});
  final int rating;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: context.textFor('Рейтинг', 'Rating'),
      child: Semantics(
        label: context.textFor('Рейтинг $rating из 9', 'Rating $rating of 9'),
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  shape: SketchBorder(
                    side: BorderSide(color: colors.secondary, width: 1.6),
                    radius: 17,
                    wobble: 1.4,
                    seed: rating * 7 + 3,
                  ),
                ),
                child: SizedBox.square(
                  dimension: 34,
                  child: Center(
                    child: HandNumber(
                      '$rating',
                      size: 24,
                      color: colors.secondary,
                      scaled: false,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 1),
                child: Text(
                  '/9',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontFamily: handFont,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    height: 1,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Iterable<Widget> entryCards(
  BuildContext context,
  List<DiaryEntry> entries,
  Map<String, Practice> catalog,
  ValueChanged<DiaryEntry> onTap,
) sync* {
  for (final entry in entries) {
    final practice = catalog[entry.practiceId];
    if (practice == null) continue;
    yield Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Sheet(
        padding: EdgeInsets.zero,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: Space.m,
            vertical: Space.xs,
          ),
          horizontalTitleGap: Space.m,
          leading: PracticeMark(practice),
          title: OneLine(Text(context.practiceTitle(practice))),
          subtitle: Text(
            [
              _entryDetails(context, entry).join(' · '),
              ?entry.comment,
            ].join('\n'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: RatingPill(entry.rating),
          onTap: () => onTap(entry),
        ),
      ),
    );
  }
}

class PracticeEntriesScreen extends StatefulWidget {
  final Map<String, Practice> catalog;
  const PracticeEntriesScreen({
    this.catalog = const {},
    required this.store,
    required this.practice,
    required this.onChange,
    super.key,
  });

  final DiaryStore store;
  final Practice practice;
  final VoidCallback onChange;

  @override
  State<PracticeEntriesScreen> createState() => _PracticeEntriesScreenState();
}

class _PracticeEntriesScreenState extends State<PracticeEntriesScreen> {
  late Future<List<DiaryEntry>> _entries = widget.store.practiceEntries(
    widget.practice,
  );
  DateTime _today = calendarDay(DateTime.now());
  late final Timer _dateCheck;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _dateCheck = Timer.periodic(const Duration(seconds: 3), (_) {
      final today = calendarDay(DateTime.now());
      if (today != _today) setState(() => _today = today);
    });
  }

  @override
  void dispose() {
    _dateCheck.cancel();
    super.dispose();
  }

  void _refresh() => setState(() {
    _entries = widget.store.practiceEntries(widget.practice);
  });

  void _changed() {
    _refresh();
    widget.onChange();
  }

  Future<void> _open(DiaryEntry entry) async {
    if (await editEntry(
          context,
          widget.store,
          widget.catalog[entry.practiceId] ?? widget.practice,
          existing: entry,
        ) &&
        mounted) {
      _changed();
    }
  }

  Future<void> _delete(DiaryEntry entry) async {
    if (_deleting) return;
    setState(() => _deleting = true);
    try {
      if (!await confirmEntryDeletion(context) || !mounted) return;
      await widget.store.delete(entry);
      if (mounted) _changed();
    } catch (error) {
      if (mounted) showStorageError(context, error);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  String _dayTitle(String day) => switch (day) {
    final day when day == dayKey(_today) => context.textFor('Сегодня', 'Today'),
    final day when day == dayKey(previousDay(_today)) => context.textFor(
      'Вчера',
      'Yesterday',
    ),
    _ => capitalized(context.fullDate(DateTime.parse('${day}T00:00:00Z'))),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_deleting,
      child: Scaffold(
        appBar: AppBar(
          title: OneLine(
            Text(
              context.practiceTitle(widget.practice),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: AsyncContent(
            future: _entries,
            onRetry: _refresh,
            builder: (entries) => ListView.builder(
              padding: Space.page,
              itemCount: entries.isEmpty ? 1 : entries.length,
              itemBuilder: (context, index) {
                if (entries.isEmpty) {
                  return EmptyState(
                    doodle: Doodle.pencil,
                    title: context.textFor(
                      'Записей пока нет',
                      'No entries yet',
                    ),
                    detail: context.textFor(
                      'Выполнения этой практики появятся здесь.',
                      'Logged sessions of this practice will appear here.',
                    ),
                  );
                }
                final entry = entries[index];
                final editable = canEditEntryOn(entry.day, _today);
                final startsDay =
                    index == 0 || entry.day != entries[index - 1].day;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (startsDay)
                      SectionLabel(
                        _dayTitle(entry.day),
                        padding: EdgeInsets.only(
                          top: index == 0 ? 0 : Space.l,
                          bottom: Space.s,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.s),
                      child: Sheet(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          key: ValueKey(entry.id),
                          contentPadding: const EdgeInsets.fromLTRB(
                            Space.l,
                            Space.xs,
                            Space.xs,
                            Space.xs,
                          ),
                          title: OneLine(
                            Text(
                              [
                                if (widget.practice.isComposite)
                                  widget.catalog[entry.practiceId]?.title(
                                        context.russian,
                                      ) ??
                                      entry.practiceId,
                                ..._entryDetails(context, entry),
                              ].join(' · '),
                            ),
                          ),
                          subtitle: entry.comment == null
                              ? null
                              : Text(
                                  entry.comment!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          onTap: _deleting ? null : () => _open(entry),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              RatingPill(entry.rating),
                              if (editable)
                                IconButton(
                                  tooltip: context.textFor(
                                    'Удалить запись',
                                    'Delete entry',
                                  ),
                                  onPressed: _deleting
                                      ? null
                                      : () => _delete(entry),
                                  icon: DoodleIcon(
                                    Doodle.trash,
                                    color: theme.colorScheme.accentInk,
                                  ),
                                )
                              else
                                Tooltip(
                                  message: context.textFor(
                                    'Изменять можно только записи за сегодня и вчера',
                                    'Only today’s and yesterday’s entries can be changed',
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(Space.m),
                                    child: Icon(
                                      Icons.lock_outline_rounded,
                                      size: 20,
                                      color: theme.colorScheme.outline,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({
    required this.days,
    required this.catalog,
    required this.store,
    required this.onChange,
    super.key,
  });

  final List<DiaryDay> days;
  final Map<String, Practice> catalog;
  final DiaryStore store;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (days.isEmpty) {
      return ListView(
        key: const PageStorageKey('history'),
        padding: Space.page,
        children: [
          EmptyState(
            doodle: Doodle.calendar,
            title: context.textFor('Записей пока нет', 'No entries yet'),
            detail: context.textFor(
              'Сохранённые выполнения появятся здесь.',
              'Saved practice entries will appear here.',
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      key: const PageStorageKey('history'),
      padding: Space.page,
      itemCount: days.length,
      itemBuilder: (context, index) {
        final item = days[index];
        final startsMonth =
            index == 0 ||
            days[index - 1].day.month != item.day.month ||
            days[index - 1].day.year != item.day.year;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (startsMonth)
              SectionLabel(
                capitalized(
                  DateFormat.yMMMM(context.language).format(item.day),
                ),
                padding: EdgeInsets.only(
                  top: index == 0 ? 0 : Space.l,
                  bottom: Space.s,
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: Sheet(
                padding: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(
                    Space.m,
                    Space.xs,
                    Space.s,
                    Space.xs,
                  ),
                  horizontalTitleGap: Space.m,
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: ShapeDecoration(
                      color: colors.surfaceContainerHighest,
                      shape: SketchBorder(
                        side: inkLine(colors, width: 1),
                        radius: 12,
                        wobble: 1,
                        seed: 7,
                      ),
                    ),
                    // Large text shrinks to fit the little date card.
                    padding: const EdgeInsets.all(3),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${item.day.day}',
                            style: theme.textTheme.titleMedium?.copyWith(
                              height: 1.1,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                          Text(
                            DateFormat.E(context.language).format(item.day),
                            style: theme.textTheme.labelSmall?.copyWith(
                              height: 1.1,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  title: OneLine(Text(capitalized(context.dayDate(item.day)))),
                  subtitle: Text(context.entriesText(item.count)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => _HistoryDayScreen(
                        day: item.day,
                        catalog: catalog,
                        store: store,
                        onChange: onChange,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HistoryDayScreen extends StatefulWidget {
  const _HistoryDayScreen({
    required this.day,
    required this.catalog,
    required this.store,
    required this.onChange,
  });

  final DateTime day;
  final Map<String, Practice> catalog;
  final DiaryStore store;
  final VoidCallback onChange;

  @override
  State<_HistoryDayScreen> createState() => _HistoryDayScreenState();
}

class _HistoryDayScreenState extends State<_HistoryDayScreen> {
  late Future<List<DiaryEntry>> _entries = widget.store.entries(
    widget.day,
    widget.day,
  );

  void _refresh() =>
      setState(() => _entries = widget.store.entries(widget.day, widget.day));

  Future<void> _open(DiaryEntry entry) async {
    final practice = widget.catalog[entry.practiceId];
    if (practice == null) return;
    if (await editEntry(context, widget.store, practice, existing: entry) &&
        mounted) {
      _refresh();
      widget.onChange();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: OneLine(Text(capitalized(context.dayDate(widget.day)))),
    ),
    body: SafeArea(
      top: false,
      child: AsyncContent(
        future: _entries,
        onRetry: _refresh,
        builder: (entries) => ListView(
          padding: Space.page,
          children: [
            if (entries.isEmpty)
              EmptyState(
                doodle: Doodle.calendar,
                title: context.textFor(
                  'Записей за этот день нет',
                  'No entries for this day',
                ),
              ),
            ...entryCards(context, entries, widget.catalog, _open),
          ],
        ),
      ),
    ),
  );
}
