import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'diary.dart';
import 'practice_sets.dart';
import 'ui.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({
    required this.sets,
    required this.defaultUid,
    required this.catalog,
    required this.detail,
    required this.onSaved,
    this.server = const SetServer(),
    super.key,
  });
  final Map<String, PracticeSet> sets;
  final String defaultUid;
  final Iterable<Practice> catalog;
  final Widget Function(PracticeSet) detail;
  final Future<void> Function() onSaved;
  final SetServer server;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

String _error(BuildContext context, Object error) {
  final tr = context.textFor;
  return switch (error) {
    HttpException(message: 'configuration') => tr(
      'Сервер не настроен в этой сборке.',
      'Server not configured in this build.',
    ),
    HttpException(message: '404') => tr(
      'Этого набора нет на сервере.',
      'This set is not on the server.',
    ),
    HttpException(message: '409') => tr(
      'Набор с таким UID уже есть на сервере. Изменить его можно в редакторе.',
      'This UID is already on the server. Use the web editor to make changes.',
    ),
    PlatformException(code: 'scheduled_member') => tr(
      'Обновление затрагивает практики из расписания. Сначала уберите их из занятий.',
      'This update affects scheduled practices. Remove them from sessions first.',
    ),
    HttpException(message: '429') => tr(
      'Много запросов. Повторите через минуту.',
      'Too many requests. Try again in a minute.',
    ),
    FormatException() => tr(
      'Проверьте формат набора, названия, этапы и размер до 512 КБ.',
      'Check the format, names, steps and 512 KB size limit.',
    ),
    PlatformException() => tr(
      'Не удалось выполнить операцию на устройстве.',
      'Could not complete the operation on this device.',
    ),
    _ => tr('Не удалось связаться с сервером.', 'Could not reach the server.'),
  };
}

class _CatalogScreenState extends State<CatalogScreen> {
  bool _busy = false;

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(ctx.textFor('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  VoidCallback? _run(Future<void> Function() action) => _busy
      ? null
      : () async {
          if (_busy) return;
          setState(() => _busy = true);
          try {
            await action();
          } catch (error) {
            if (mounted) _message(_error(context, error));
          } finally {
            if (mounted) setState(() => _busy = false);
          }
        };

  Future<void> _archive(PracticeSet set) async {
    final tr = context.textFor;
    final ids = widget.catalog
        .where((p) => p.setId == set.id)
        .map((p) => p.id)
        .toSet();
    for (final p in widget.catalog) {
      if (!p.archived &&
          p.setId == scheduleSetId &&
          p.steps.any((step) => ids.contains(step.practiceId))) {
        final name = context.practiceTitle(p);
        _message(
          tr(
            'Сначала уберите практики этого набора из занятия «$name».',
            'Remove this set’s practices from “$name” first.',
          ),
        );
        return;
      }
    }
    if (!await confirmDestructive(
          context,
          title: tr('Удалить набор?', 'Delete set?'),
          message: tr(
            '«${set.name}» и его практики исчезнут из списка наборов. Записи и очки останутся в дневнике. Копии на сервере сохранятся.',
            '“${set.name}” and its practices will be removed from the list. Entries, points and server copies will be kept.',
          ),
          confirm: tr('Удалить', 'Delete'),
        ) ||
        !mounted) {
      return;
    }
    await SetFiles.archive(set.id);
    await widget.onSaved();
  }

  Future<void> _edit([PracticeSet? set]) async {
    final value = await showDialog<PracticeSet>(
      context: context,
      builder: (_) => _SetEditor(initial: set),
    );
    if (value == null || !mounted) return;
    await SetFiles.save(jsonEncode(value.metadata), id: set?.id);
    await widget.onSaved();
  }

  Future<void> _download() async {
    final uid = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => _BrowseSets(widget.server)),
    );
    if (uid == null || !mounted) return;
    await _import(await widget.server.download(uid), uid: uid);
  }

  Future<void> _import(
    String? data, {
    String? uid,
    PracticeSet? replace,
  }) async {
    if (data == null || !mounted) return;
    final tr = context.textFor;
    final doc = parseSet(data);
    final count = (doc['practices'] as List).length;
    final name = doc['name'];
    if (replace == null) {
      if (!await _confirm(
            tr('Добавить набор?', 'Add set?'),
            tr(
              '«$name» · Практик: $count. Создастся отдельная копия.',
              '“$name” · Practices: $count. A separate copy will be created.',
            ),
            tr('Добавить', 'Add'),
          ) ||
          !mounted) {
        return;
      }
      await SetFiles.save(jsonEncode(doc), uid: uid);
    } else {
      if (!await _confirm(
            tr('Обновить набор?', 'Update set?'),
            tr(
              '«${replace.name}» будет заменён набором «$name» с сервера. Практик в нём: $count. Локальные изменения набора будут потеряны. Записи дневника сохранятся.',
              '“$name” from the server will replace “${replace.name}”. Practices: $count. Local changes to the set will be lost. Diary entries will be kept.',
            ),
            tr('Обновить', 'Update'),
          ) ||
          !mounted) {
        return;
      }
      await SetFiles.save(
        jsonEncode(doc),
        id: replace.id,
        uid: replace.uid,
        current: widget.catalog.where((p) => p.setId == replace.id),
      );
    }
    await widget.onSaved();
    if (mounted && replace != null) {
      _message(tr('Набор обновлён.', 'Set updated.'));
    }
  }

  Future<void> _upload(PracticeSet set) async {
    final tr = context.textFor;
    final data = exportSet(set, widget.catalog, forServer: true);
    if (!await _confirm(
          tr('Сохранить на сервер?', 'Save to server?'),
          tr(
            '«${set.name}» будет доступен по UID. Администратор с этим UID сможет изменить и опубликовать набор. Дневник и личные настройки останутся на устройстве.',
            '“${set.name}” will be accessible by UID. An administrator with this UID may edit and publish it. Your diary and personal settings stay on this device.',
          ),
          tr('Сохранить', 'Save'),
        ) ||
        !mounted) {
      return;
    }
    await widget.server.upload(set.uid, data);
    if (mounted) {
      _message(tr('Набор сохранён на сервере.', 'Set saved to server.'));
    }
  }

  Widget _card(PracticeSet set, int count) {
    final tr = context.textFor;
    final theme = Theme.of(context);
    return Sheet(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.s,
        vertical: Space.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: Space.s),
            title: Text(set.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(tr('Практик: $count', 'Practices: $count')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _busy
                ? null
                : () async {
                    await Navigator.push<void>(
                      context,
                      MaterialPageRoute(builder: (_) => widget.detail(set)),
                    );
                    if (mounted) setState(() {});
                  },
          ),
          if (set.id != scheduleSetId) ...[
            Row(
              children: [
                const SizedBox(width: Space.s),
                Expanded(
                  child: Text(
                    'UID  ${set.uid}',
                    style: theme.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: tr('Копировать UID', 'Copy UID'),
                  icon: const Icon(Icons.copy_rounded),
                  onPressed: _run(() async {
                    await Clipboard.setData(ClipboardData(text: set.uid));
                    if (mounted) _message(tr('UID скопирован.', 'UID copied.'));
                  }),
                ),
              ],
            ),
            const Divider(height: 1),
            Wrap(
              alignment: WrapAlignment.spaceEvenly,
              children: [
                IconButton(
                  tooltip: tr('Изменить набор', 'Edit set'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _run(() => _edit(set)),
                ),
                IconButton(
                  tooltip: tr('Сохранить в файл', 'Save to file'),
                  icon: const Icon(Icons.save_alt_rounded),
                  onPressed: _run(() async {
                    if (await SetFiles.write(exportSet(set, widget.catalog)) &&
                        mounted) {
                      _message(
                        tr('Набор сохранён в файл.', 'Set saved to file.'),
                      );
                    }
                  }),
                ),
                IconButton(
                  tooltip: tr('Сохранить на сервер', 'Save to server'),
                  icon: const Icon(Icons.cloud_upload_outlined),
                  onPressed: _run(() => _upload(set)),
                ),
                IconButton(
                  tooltip: tr('Обновить с сервера', 'Update from server'),
                  icon: const Icon(Icons.sync_rounded),
                  onPressed: _run(
                    () async => _import(
                      await widget.server.download(set.uid),
                      replace: set,
                    ),
                  ),
                ),
                if (set.id != defaultSetId)
                  IconButton(
                    tooltip: tr('Удалить набор', 'Delete set'),
                    icon: const Icon(Icons.delete_outline_rounded),
                    color: theme.colorScheme.error,
                    onPressed: _run(() => _archive(set)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.textFor;
    final sets = {
      defaultSetId: PracticeSet(
        defaultSetId,
        tr('Мои практики', 'My practices'),
        uid: widget.defaultUid,
      ),
      scheduleSetId: PracticeSet(scheduleSetId, context.personalSetName),
      ...widget.sets,
    }.values.toList();
    final counts = <String, int>{};
    for (final p in widget.catalog) {
      if (!p.archived) counts.update(p.setId, (n) => n + 1, ifAbsent: () => 1);
    }
    return Scaffold(
      appBar: AppBar(
        title: OneLine(Text(tr('Наборы практик', 'Practice sets'))),
      ),
      body: SafeArea(
        child: ListView.separated(
          padding: Space.page,
          itemCount: sets.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: Space.m),
          itemBuilder: (_, index) {
            if (index > 0) {
              final set = sets[index - 1];
              return _card(set, counts[set.id] ?? 0);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: _run(_edit),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(tr('Создать набор', 'Create set')),
                ),
                TextButton.icon(
                  onPressed: _run(() async => _import(await SetFiles.read())),
                  icon: const Icon(Icons.folder_open_rounded),
                  label: Text(tr('Загрузить из файла', 'Load from file')),
                ),
                TextButton.icon(
                  onPressed: _run(_download),
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: Text(
                    tr('Публичные наборы и UID', 'Public sets and UID'),
                  ),
                ),
                if (_busy && ModalRoute.isCurrentOf(context) == true)
                  const LinearProgressIndicator(),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SetEditor extends StatefulWidget {
  const _SetEditor({this.initial});
  final PracticeSet? initial;
  @override
  State<_SetEditor> createState() => _SetEditorState();
}

class _SetEditorState extends State<_SetEditor> {
  final form = GlobalKey<FormState>();
  String name = '', description = '', url = '';
  @override
  Widget build(BuildContext context) {
    final tr = context.textFor;
    return AlertDialog(
      scrollable: true,
      title: Text(tr('Набор практик', 'Practice set')),
      content: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: widget.initial?.name,
              maxLength: 200,
              decoration: InputDecoration(labelText: tr('Название', 'Name')),
              validator: (s) => s!.trim().isEmpty
                  ? tr('Введите название', 'Enter a name')
                  : null,
              onSaved: (s) => name = s!.trim(),
            ),
            TextFormField(
              initialValue: widget.initial?.description,
              maxLength: 4000,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: tr('Описание', 'Description'),
              ),
              onSaved: (s) => description = s!.trim(),
            ),
            TextFormField(
              initialValue: widget.initial?.url,
              maxLength: 2048,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: tr('Ссылка', 'Link'),
                hintText: 'https://',
              ),
              validator: (s) => validSetUrl(s!.trim())
                  ? null
                  : tr('Нужна ссылка HTTP или HTTPS', 'Use HTTP or HTTPS'),
              onSaved: (s) => url = s!.trim(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Отмена', 'Cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) return;
            form.currentState!.save();
            Navigator.pop(
              context,
              PracticeSet(
                widget.initial?.id ?? '',
                name,
                description: description,
                url: url,
              ),
            );
          },
          child: Text(tr('Сохранить', 'Save')),
        ),
      ],
    );
  }
}

class _BrowseSets extends StatefulWidget {
  const _BrowseSets(this.server);
  final SetServer server;
  @override
  State<_BrowseSets> createState() => _BrowseSetsState();
}

class _BrowseSetsState extends State<_BrowseSets> {
  final items = <Map>[];
  String code = '';
  bool busy = false, more = true;
  Object? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final page = await widget.server.published(items.length);
      items.addAll(page);
      more = page.length == 50;
    } catch (e) {
      error = e;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.textFor;
    return Scaffold(
      appBar: AppBar(
        title: OneLine(Text(tr('Загрузить набор', 'Download set'))),
      ),
      body: SafeArea(
        child: ListView(
          padding: Space.page,
          children: [
            TextField(
              autocorrect: false,
              onChanged: (s) => setState(() => code = s.trim()),
              decoration: InputDecoration(
                labelText: tr('UID набора', 'Set UID'),
                suffixIcon: IconButton(
                  tooltip: tr('Загрузить', 'Download'),
                  icon: const Icon(Icons.download),
                  onPressed: code.isEmpty
                      ? null
                      : () => Navigator.pop(context, code),
                ),
              ),
            ),
            SectionLabel(tr('Публичные наборы', 'Public sets')),
            for (final item in items)
              ListTile(
                title: Text(item['name']),
                subtitle: Text(
                  [
                    tr(
                      'Практик: ${item['count']}',
                      'Practices: ${item['count']}',
                    ),
                    if (item['description'] != '') item['description'],
                  ].join('\n'),
                ),
                trailing: const Icon(Icons.download),
                onTap: () => Navigator.pop(context, item['uid']),
              ),
            if (busy)
              const Center(child: CircularProgressIndicator())
            else if (error != null) ...[
              Text(_error(context, error!)),
              TextButton(
                onPressed: _load,
                child: Text(tr('Повторить', 'Retry')),
              ),
            ] else if (more)
              TextButton(onPressed: _load, child: Text(tr('Ещё', 'More')))
            else if (items.isEmpty)
              Text(tr('Пока нет публичных наборов.', 'No public sets yet.')),
          ],
        ),
      ),
    );
  }
}
