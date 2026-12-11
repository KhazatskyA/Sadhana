import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'diary.dart';
import 'diary_editor.dart';
import 'practice_editor.dart';
import 'ui.dart';
import 'points_settings.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({
    required this.initial,
    required this.catalog,
    required this.onChange,
    required this.onPracticeSaved,
    required this.formulas,
    required this.onFormulaChanged,
    super.key,
  });

  final Map<String, PointsFormula> formulas;
  final Future<void> Function(String, PointsFormula?) onFormulaChanged;
  final Map<String, Practice> catalog;
  final Set<String> initial;
  final Future<void> Function(String, bool) onChange;
  final Future<Practice> Function(Practice) onPracticeSaved;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  late final Set<String> _selection = {...widget.initial};
  final Set<String> _pending = {};
  late final _formulas = {...widget.formulas};
  late final _catalog = {...widget.catalog};

  void _editPractice([Practice? practice]) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PracticeEditor(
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
      _catalog[saved.id] = saved;
      if (saved.archived) {
        _selection.remove(saved.id);
      } else if (changes.id.isEmpty) {
        _selection.add(saved.id);
      }
    });
  }

  Future<void> _deletePractice(Practice practice) async {
    if (!await confirmPracticeDeletion(context, practice) || !mounted) return;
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
    final visible = _catalog.values
        .where((practice) => !practice.archived)
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(context.textFor('Практики', 'Practices'))),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
            icon: const Icon(Icons.add_rounded),
            onPressed: _editPractice,
            label: Text(context.textFor('Добавить практику', 'Add practice')),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          itemCount: visible.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PageHeading(
                  context.textFor(
                    visible.isEmpty
                        ? 'Каталог пуст'
                        : 'Выберите активные практики',
                    visible.isEmpty
                        ? 'The catalog is empty'
                        : 'Choose active practices',
                  ),
                ),
              );
            }
            final practice = visible[index - 1];
            final pending = _pending.contains(practice.id);
            return Sheet(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  SwitchListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    secondary: PracticeMark(practice),
                    title: Text(context.practiceTitle(practice)),
                    value: _selection.contains(practice.id),
                    onChanged: pending
                        ? null
                        : (active) => _change(practice, active),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.calculate_outlined),
                    title: Text(
                      context.textFor('Расчёт очков', 'Points formula'),
                    ),
                    subtitle: Text(
                      formulaText(
                        context,
                        _formulas[practice.id] ?? practice.defaultFormula,
                        practice,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: context.textFor(
                            'Редактировать практику',
                            'Edit practice',
                          ),
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: pending
                              ? null
                              : () => _editPractice(practice),
                        ),
                        IconButton(
                          tooltip: context.textFor(
                            'Удалить практику',
                            'Delete practice',
                          ),
                          icon: const Icon(Icons.delete_outline_rounded),
                          color: Theme.of(context).colorScheme.error,
                          onPressed: pending
                              ? null
                              : () => _deletePractice(practice),
                        ),
                      ],
                    ),
                    onTap: pending ? null : () => _editFormula(practice),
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

class TodayScreen extends StatelessWidget {
  const TodayScreen({
    required this.day,
    required this.isYesterday,
    required this.onSwitchDay,
    required this.entries,
    required this.regularity,
    required this.active,
    required this.catalog,
    required this.onCatalog,
    required this.onNew,
    required this.onTimer,
    required this.onPracticeEntries,
    required this.onEntry,
    super.key,
  });

  final DateTime day;
  final bool isYesterday;
  final VoidCallback onSwitchDay;
  final List<DiaryEntry> entries;
  final Map<String, int> regularity;
  final Set<String> active;
  final Map<String, Practice> catalog;
  final VoidCallback onCatalog;
  final ValueChanged<Practice> onNew;
  final ValueChanged<Practice> onTimer;
  final ValueChanged<Practice> onPracticeEntries;
  final ValueChanged<DiaryEntry> onEntry;

  @override
  Widget build(BuildContext context) {
    final enabled = catalog.values.where(
      (practice) => !practice.archived && active.contains(practice.id),
    );
    final counts = <String, int>{};
    for (final entry in entries) {
      counts.update(entry.practiceId, (count) => count + 1, ifAbsent: () => 1);
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListView(
      key: const PageStorageKey('today'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Row(
              children: [
                if (!isYesterday)
                  IconButton(
                    tooltip: context.textFor(
                      'Показать вчерашний день',
                      'Go to yesterday',
                    ),
                    onPressed: onSwitchDay,
                    color: colors.onPrimaryContainer,
                    iconSize: 32,
                    icon: const Icon(Icons.chevron_left_rounded),
                  )
                else
                  const SizedBox(width: 48),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isYesterday
                            ? context.textFor('Вчера', 'Yesterday')
                            : context.textFor('Сегодня', 'Today'),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        context.fullDate(day),
                        style: TextStyle(color: colors.onPrimaryContainer),
                      ),
                    ],
                  ),
                ),
                if (isYesterday)
                  IconButton(
                    tooltip: context.textFor(
                      'Показать сегодняшний день',
                      'Return to today',
                    ),
                    onPressed: onSwitchDay,
                    color: colors.onPrimaryContainer,
                    iconSize: 32,
                    icon: const Icon(Icons.chevron_right_rounded),
                  )
                else
                  const SizedBox(width: 48),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (enabled.isEmpty)
          EmptyState(
            icon: Icons.spa_outlined,
            title: context.textFor(
              'Выберите, что практикуете',
              'Choose what you practice',
            ),
            action: FilledButton.icon(
              onPressed: onCatalog,
              icon: const Icon(Icons.add),
              label: Text(
                context.textFor('Выбрать практики', 'Choose practices'),
              ),
            ),
          )
        else ...[
          Text(
            context.textFor('Активные практики', 'Active practices'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final practice in enabled)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Sheet(
                padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                child: Row(
                  children: [
                    Icon(practiceIcon(practice), color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.practiceTitle(practice),
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    if (!isYesterday && practice.timed)
                      IconButton(
                        tooltip: context.textFor(
                          'Открыть таймер',
                          'Open timer',
                        ),
                        onPressed: () => onTimer(practice),
                        icon: Icon(
                          Icons.play_circle_outline_rounded,
                          color: colors.primary,
                        ),
                      ),
                    IconButton(
                      tooltip: context.textFor(
                        'Добавить выполнение',
                        'Log practice',
                      ),
                      onPressed: () => onNew(practice),
                      icon: Icon(Icons.add_rounded, color: colors.primary),
                    ),
                    _PracticeCount(
                      count: counts[practice.id] ?? 0,
                      isYesterday: isYesterday,
                      regularity: regularity[practice.id],
                      onPressed: () => onPracticeEntries(practice),
                    ),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 16),
        Text(
          isYesterday
              ? context.textFor('Записи за вчера', 'Yesterday’s entries')
              : context.textFor('Записи за сегодня', 'Today’s entries'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (entries.isEmpty)
          Text(
            isYesterday
                ? context.textFor(
                    'За вчера записей нет.',
                    'No entries yesterday.',
                  )
                : context.textFor(
                    'За сегодня записей пока нет.',
                    'No entries today.',
                  ),
          ),
        ...entryCards(context, entries, catalog, onEntry),
      ],
    );
  }
}

class _PracticeCount extends StatelessWidget {
  const _PracticeCount({
    required this.count,
    required this.isYesterday,
    required this.regularity,
    required this.onPressed,
  });

  final int count;
  final bool isYesterday;
  final int? regularity;
  final VoidCallback onPressed;

  Color _ringColor(int coefficient) =>
      HSLColor.fromAHSL(1, (coefficient - 1) * 120 / 9, 0.82, 0.42).toColor();

  @override
  Widget build(BuildContext context) {
    final coefficient = regularity;
    final value = coefficient == null
        ? null
        : NumberFormat.decimalPatternDigits(
            locale: context.language,
            decimalDigits: 1,
          ).format(coefficient / 10);
    final badge = Container(
      width: 31,
      height: 31,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: switch (count) {
          0 => Colors.red.shade700,
          1 => Colors.yellow.shade600,
          _ => Colors.green.shade700,
        },
      ),
      child: Text(
        '$count',
        semanticsLabel: isYesterday
            ? context.textFor(
                'Выполнений вчера — $count',
                'Completions yesterday — $count',
              )
            : context.textFor(
                'Выполнений сегодня — $count',
                'Completions today — $count',
              ),
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: count == 1 ? Colors.black : Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return IconButton(
      tooltip: value == null
          ? context.textFor('Записи практики', 'Practice entries')
          : context.textFor(
              'Записи практики\nКоэффициент регулярности — $value',
              'Practice entries\nRegularity coefficient — $value',
            ),
      onPressed: onPressed,
      icon: SizedBox.square(
        dimension: 44,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              width: 4,
              color: coefficient == null
                  ? Colors.transparent
                  : _ringColor(coefficient),
            ),
          ),
          child: badge,
        ),
      ),
    );
  }
}

List<String> _entryDetails(BuildContext context, DiaryEntry entry) => [
  TimeOfDay(
    hour: entry.savedAt.hour,
    minute: entry.savedAt.minute,
  ).format(context),
  if (entry.durationMinutes case final minutes?) context.minutesText(minutes),
  if (entry.distance case final km?)
    '${context.number(km)} ${context.textFor('км', 'km')}',
  if (entry.quantity case final quantity?)
    '${context.number(quantity)} ${entry.unitLabel ?? context.textFor('ед.', 'units')}',
];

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
      padding: const EdgeInsets.only(bottom: 8),
      child: Sheet(
        padding: EdgeInsets.zero,
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          leading: PracticeMark(practice),
          title: Text(context.practiceTitle(practice)),
          subtitle: Text(_entryDetails(context, entry).join(' · ')),
          trailing: Tooltip(
            message: context.textFor('Рейтинг', 'Rating'),
            child: Text(
              '${entry.rating} / 9',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          onTap: () => onTap(entry),
        ),
      ),
    );
  }
}

class PracticeEntriesScreen extends StatefulWidget {
  const PracticeEntriesScreen({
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
          widget.practice,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_deleting,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.textFor('Записи практики', 'Practice entries')),
        ),
        body: SafeArea(
          top: false,
          child: AsyncContent(
            future: _entries,
            onRetry: _refresh,
            builder: (entries) => ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: 1 + (entries.isEmpty ? 1 : entries.length),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: PageHeading(context.practiceTitle(widget.practice)),
                  );
                }
                if (entries.isEmpty) {
                  return EmptyState(
                    icon: Icons.history_rounded,
                    title: context.textFor(
                      'Записей пока нет',
                      'No entries yet',
                    ),
                  );
                }
                final entry = entries[index - 1];
                final editable = canEditEntryOn(entry.day, _today);
                final startsDay =
                    index == 1 || entry.day != entries[index - 2].day;
                final details = _entryDetails(context, entry);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (startsDay)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8, top: 4),
                        child: Text(switch (entry.day) {
                          final day when day == dayKey(_today) =>
                            context.textFor('Сегодня', 'Today'),
                          final day when day == dayKey(previousDay(_today)) =>
                            context.textFor('Вчера', 'Yesterday'),
                          _ => context.fullDate(
                            DateTime.parse('${entry.day}T00:00:00Z'),
                          ),
                        }, style: theme.textTheme.titleSmall),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Sheet(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          key: ValueKey(entry.id),
                          title: Text(details.join(' · ')),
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
                              Text(
                                '${entry.rating} / 9',
                                style: theme.textTheme.labelLarge,
                              ),
                              if (editable) ...[
                                IconButton(
                                  tooltip: context.textFor(
                                    'Редактировать запись',
                                    'Edit entry',
                                  ),
                                  onPressed: _deleting
                                      ? null
                                      : () => _open(entry),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: context.textFor(
                                    'Удалить запись',
                                    'Delete entry',
                                  ),
                                  onPressed: _deleting
                                      ? null
                                      : () => _delete(entry),
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    color: theme.colorScheme.error,
                                  ),
                                ),
                              ],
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
  Widget build(BuildContext context) => ListView.separated(
    key: const PageStorageKey('history'),
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
    itemCount: 1 + (days.isEmpty ? 1 : days.length),
    separatorBuilder: (_, _) => const SizedBox(height: 10),
    itemBuilder: (context, index) {
      if (index == 0) return PageHeading(context.textFor('История', 'History'));
      if (days.isEmpty) {
        return EmptyState(
          icon: Icons.history_rounded,
          title: context.textFor('Записей пока нет', 'No entries yet'),
          detail: context.textFor(
            'Сохранённые выполнения появятся здесь.',
            'Saved practice entries will appear here.',
          ),
        );
      }
      final item = days[index - 1];
      return Sheet(
        padding: EdgeInsets.zero,
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(context.fullDate(item.day)),
          subtitle: Text(
            context.textFor(
              'Записей — ${item.count}',
              'Entries — ${item.count}',
            ),
          ),
          leading: const Icon(Icons.calendar_today_outlined),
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
      );
    },
  );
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
    appBar: AppBar(title: Text(context.textFor('История', 'History'))),
    body: SafeArea(
      top: false,
      child: AsyncContent(
        future: _entries,
        onRetry: _refresh,
        builder: (entries) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            PageHeading(context.fullDate(widget.day)),
            const SizedBox(height: 16),
            if (entries.isEmpty)
              Text(
                context.textFor(
                  'Записей за этот день нет.',
                  'No entries for this day.',
                ),
              ),
            ...entryCards(context, entries, widget.catalog, _open),
          ],
        ),
      ),
    ),
  );
}
