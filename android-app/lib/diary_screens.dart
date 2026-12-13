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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final visible = _catalog.values
        .where((practice) => !practice.archived)
        .toList();
    final activeCount = visible
        .where((practice) => _selection.contains(practice.id))
        .length;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.textFor('Каталог практик', 'Practice catalog')),
      ),
      bottomNavigationBar: BottomActionBar(
        children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
            icon: const Icon(Icons.add_rounded),
            onPressed: _editPractice,
            label: Text(context.textFor('Добавить практику', 'Add practice')),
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
              return Text(
                visible.isEmpty
                    ? context.textFor(
                        'Каталог пуст. Добавьте свою практику.',
                        'The catalog is empty. Add your own practice.',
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
                      formulaText(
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
                      64,
                      0,
                      Space.xs,
                      Space.xs,
                    ),
                    child: Row(
                      children: [
                        TextButton.icon(
                          onPressed: pending
                              ? null
                              : () => _editFormula(practice),
                          icon: const Icon(Icons.calculate_outlined, size: 18),
                          label: Text(context.textFor('Очки', 'Points')),
                        ),
                        TextButton.icon(
                          onPressed: pending
                              ? null
                              : () => _editPractice(practice),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: Text(context.textFor('Изменить', 'Edit')),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: context.textFor(
                            'Удалить практику',
                            'Delete practice',
                          ),
                          icon: const Icon(Icons.delete_outline_rounded),
                          color: colors.error,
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

class TodayScreen extends StatelessWidget {
  const TodayScreen({
    required this.day,
    required this.isYesterday,
    required this.entries,
    required this.regularity,
    required this.active,
    required this.catalog,
    required this.onCatalog,
    required this.onNew,
    required this.onTimer,
    required this.onPracticeEntries,
    required this.onEntry,
    this.points = 0,
    super.key,
  });

  final DateTime day;
  final bool isYesterday;
  final List<DiaryEntry> entries;
  final int points;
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
    final enabled = catalog.values
        .where((practice) => !practice.archived && active.contains(practice.id))
        .toList();
    final byPractice = <String, List<DiaryEntry>>{};
    for (final entry in entries) {
      (byPractice[entry.practiceId] ??= []).add(entry);
    }
    final theme = Theme.of(context);
    final done = enabled
        .where((practice) => byPractice.containsKey(practice.id))
        .length;
    final minutes = entries.fold(
      0,
      (total, entry) => total + (entry.durationMinutes ?? 0),
    );

    return ListView(
      key: const PageStorageKey('today'),
      padding: Space.page,
      children: [
        if (enabled.isEmpty)
          EmptyState(
            icon: Icons.spa_outlined,
            title: context.textFor(
              'Выберите, что практикуете',
              'Choose what you practice',
            ),
            detail: context.textFor(
              'Включите практики в каталоге, и они появятся здесь.',
              'Turn practices on in the catalog and they will appear here.',
            ),
            action: FilledButton.icon(
              onPressed: onCatalog,
              icon: const Icon(Icons.checklist_rounded),
              label: Text(
                context.textFor('Выбрать практики', 'Choose practices'),
              ),
            ),
          )
        else ...[
          _DaySummary(
            done: done,
            total: enabled.length,
            minutes: minutes,
            points: points,
          ),
          SectionLabel(
            context.textFor('Практики', 'Practices'),
            padding: const EdgeInsets.fromLTRB(0, Space.xl, 0, Space.xs),
            trailing: TextButton(
              onPressed: onCatalog,
              child: Text(context.textFor('Изменить список', 'Edit list')),
            ),
          ),
          for (final practice in enabled)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: _PracticeRow(
                practice: practice,
                entries: byPractice[practice.id] ?? const [],
                isYesterday: isYesterday,
                regularity: regularity[practice.id],
                onEntries: () => onPracticeEntries(practice),
                onTimer: !isYesterday && practice.timed
                    ? () => onTimer(practice)
                    : null,
                onNew: () => onNew(practice),
              ),
            ),
        ],
        SectionLabel(
          isYesterday
              ? context.textFor('Записи за вчера', 'Yesterday’s entries')
              : context.textFor('Записи за сегодня', 'Today’s entries'),
        ),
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
        ...entryCards(context, entries, catalog, onEntry),
      ],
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
    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onPrimaryContainer,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onPrimaryContainer.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
    Widget divider() => Container(
      width: 1,
      height: 32,
      color: colors.onPrimaryContainer.withValues(alpha: 0.15),
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: Space.l),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(cardRadius),
      ),
      child: Row(
        children: [
          stat('$done/$total', context.textFor('отмечено', 'logged')),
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
    required this.onTimer,
    required this.onNew,
  });

  final Practice practice;
  final List<DiaryEntry> entries;
  final bool isYesterday;
  final int? regularity;
  final VoidCallback onEntries;
  final VoidCallback? onTimer;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final count = entries.length;
    final minutes = entries.fold(0, (sum, e) => sum + (e.durationMinutes ?? 0));
    final km = entries.fold(0, (sum, e) => sum + (e.distance ?? 0));
    final quantity = entries.fold(0, (sum, e) => sum + (e.quantity ?? 0));
    final unit = practice.unitLabel ?? context.textFor('ед.', 'units');
    final status = count == 0
        ? context.textFor('Не отмечено', 'Not logged yet')
        : [
            context.timesText(count),
            if (minutes > 0) context.minutesText(minutes),
            if (km > 0) '${context.number(km)} ${context.textFor('км', 'km')}',
            if (quantity > 0) '${context.number(quantity)} $unit',
          ].join(' · ');
    return Sheet(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onEntries,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.m,
            Space.m,
            Space.s,
            Space.m,
          ),
          child: Row(
            children: [
              _PracticeStatus(
                practice: practice,
                count: count,
                isYesterday: isYesterday,
                regularity: regularity,
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.practiceTitle(practice),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      status,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: count == 0
                            ? colors.onSurfaceVariant
                            : colors.primary,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTimer case final onTimer?)
                IconButton(
                  tooltip: context.textFor('Открыть таймер', 'Open timer'),
                  onPressed: onTimer,
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              IconButton.filledTonal(
                tooltip: context.textFor('Добавить выполнение', 'Log practice'),
                onPressed: onNew,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The practice icon in a ring. The fill shows whether the practice is logged
/// for the day, the ring colour the regularity coefficient (red → green).
class _PracticeStatus extends StatelessWidget {
  const _PracticeStatus({
    required this.practice,
    required this.count,
    required this.isYesterday,
    required this.regularity,
  });

  final Practice practice;
  final int count;
  final bool isYesterday;
  final int? regularity;

  static Color ringColor(int coefficient) =>
      HSLColor.fromAHSL(1, (coefficient - 1) * 120 / 9, 0.82, 0.42).toColor();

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
    final logged = count > 0;
    return Tooltip(
      message: value == null
          ? context.textFor('Записи практики', 'Practice entries')
          : context.textFor(
              'Записи практики\nКоэффициент регулярности — $value',
              'Practice entries\nRegularity coefficient — $value',
            ),
      child: Semantics(
        container: true,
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
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  width: 3,
                  color: coefficient == null
                      ? Colors.transparent
                      : ringColor(coefficient),
                ),
              ),
              child: Badge(
                isLabelVisible: count > 1,
                backgroundColor: colors.primary,
                textColor: colors.onPrimary,
                label: Text('$count'),
                offset: const Offset(2, -4),
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: logged
                        ? colors.primary
                        : colors.surfaceContainerHighest,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    logged ? Icons.check_rounded : practiceIcon(practice),
                    size: 20,
                    color: logged ? colors.onPrimary : colors.onSurfaceVariant,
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

/// The rating of an entry as a compact pill: "8 / 9".
class RatingPill extends StatelessWidget {
  const RatingPill(this.rating, {super.key});
  final int rating;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: context.textFor('Рейтинг', 'Rating'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            Icon(
              Icons.star_rounded,
              size: 14,
              color: theme.colorScheme.onSecondaryContainer,
            ),
            Text(
              '$rating / 9',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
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
          title: Text(context.practiceTitle(practice)),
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
          title: Text(
            context.practiceTitle(widget.practice),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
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
                    icon: Icons.history_rounded,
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
                          title: Text(
                            _entryDetails(context, entry).join(' · '),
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
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    color: theme.colorScheme.error,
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
            icon: Icons.calendar_month_outlined,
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
                    decoration: BoxDecoration(
                      color: colors.secondaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${item.day.day}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            height: 1.1,
                            fontWeight: FontWeight.w600,
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                        Text(
                          DateFormat.E(context.language).format(item.day),
                          style: theme.textTheme.labelSmall?.copyWith(
                            height: 1.1,
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  title: Text(capitalized(context.dayDate(item.day))),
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
    appBar: AppBar(title: Text(capitalized(context.dayDate(widget.day)))),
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
                icon: Icons.event_busy_outlined,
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
