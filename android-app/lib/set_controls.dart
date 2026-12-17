import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'diary.dart';
import 'practice_sets.dart';
import 'ui.dart';

enum _Action { create, edit, export, import, upload, download, open, archive }

class SetControls extends StatefulWidget {
  const SetControls({
    required this.sets,
    required this.selected,
    required this.catalog,
    required this.onSelect,
    required this.onSaved,
    super.key,
  });
  final Map<String, PracticeSet> sets;
  final String selected;
  final Iterable<Practice> catalog;
  final ValueChanged<String> onSelect;
  final Future<void> Function(String) onSaved;

  @override
  State<SetControls> createState() => _SetControlsState();
}

String _error(BuildContext context, Object error) {
  final tr = context.textFor;
  return switch (error) {
    HttpException(message: 'configuration') => tr(
      'Сервер не настроен в этой сборке.',
      'Server not configured in this build.',
    ),
    HttpException(message: '404') => tr(
      'Набор не найден. Проверьте UID.',
      'Set not found. Check the UID.',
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

class _SetControlsState extends State<SetControls> {
  bool _busy = false;
  static const server = SetServer();

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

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

  Future<void> _act(_Action action, PracticeSet set) async {
    if (_busy) return;
    setState(() => _busy = true);
    final tr = context.textFor;
    try {
      switch (action) {
        case _Action.archive:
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
                  '«${set.name}» и его практики исчезнут из каталога. Записи и очки останутся в дневнике. Копии на сервере сохранятся.',
                  '“${set.name}” and its practices will disappear from the catalog. Entries, points and server copies will be kept.',
                ),
                confirm: tr('Удалить', 'Delete'),
              ) ||
              !mounted) {
            return;
          }
          await SetFiles.archive(set.id);
          await widget.onSaved(defaultSetId);
        case _Action.open:
          await SetFiles.open(set.url);
        case _Action.create:
        case _Action.edit:
          final edit = action == _Action.edit;
          final value = await showDialog<PracticeSet>(
            context: context,
            builder: (_) => _SetEditor(initial: edit ? set : null),
          );
          if (value == null || !mounted) return;
          final id = await SetFiles.save(
            jsonEncode(value.metadata),
            id: edit ? set.id : null,
          );
          await widget.onSaved(id);
        case _Action.export:
          if (await SetFiles.write(exportSet(set, widget.catalog)) && mounted) {
            _message(tr('Набор сохранён в файл.', 'Set saved to file.'));
          }
        case _Action.import:
        case _Action.download:
          String? data;
          if (action == _Action.import) {
            data = await SetFiles.read();
          } else {
            final code = await Navigator.push<String>(
              context,
              MaterialPageRoute(builder: (_) => const _BrowseSets()),
            );
            if (code == null || !mounted) return;
            data = await server.download(code);
          }
          if (data == null || !mounted) return;
          final doc = parseSet(data);
          final count = (doc['practices'] as List).length;
          final name = doc['name'];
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
          final id = await SetFiles.save(jsonEncode(doc));
          await widget.onSaved(id);
        case _Action.upload:
          final data = exportSet(set, widget.catalog);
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
          final uid = await server.upload(data);
          if (!mounted) return;
          await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              scrollable: true,
              title: Text(tr('UID частного набора', 'Private set UID')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr(
                      'Сохраните код и передайте тем, кому хотите дать копию.',
                      'Keep this code and send it to anyone who needs a copy.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(uid),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: uid));
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: Text(tr('Копировать UID', 'Copy UID')),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr('Закрыть', 'Close')),
                ),
              ],
            ),
          );
      }
    } catch (error) {
      if (mounted) _message(_error(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.textFor;
    final sets = {
      defaultSetId: PracticeSet(
        defaultSetId,
        tr('Мои практики', 'My practices'),
      ),
      ...widget.sets,
    };
    final set = sets[widget.selected] ?? sets[defaultSetId]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButton<String>(
                value: set.id,
                isExpanded: true,
                items: [
                  for (final s in sets.values)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text(
                        s.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _busy ? null : (id) => widget.onSelect(id!),
              ),
            ),
            if (_busy && ModalRoute.isCurrentOf(context) == true)
              const Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(),
                ),
              )
            else
              PopupMenuButton<_Action>(
                tooltip: tr('Управление наборами', 'Manage sets'),
                enabled: !_busy,
                onSelected: (action) => _act(action, set),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: _Action.create,
                    child: Text(tr('Создать набор', 'Create set')),
                  ),
                  PopupMenuItem(
                    value: _Action.edit,
                    child: Text(tr('Изменить набор', 'Edit set')),
                  ),
                  if (set.id != defaultSetId)
                    PopupMenuItem(
                      value: _Action.archive,
                      child: Text(tr('Удалить набор', 'Delete set')),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: _Action.export,
                    child: Text(tr('Сохранить в файл', 'Save to file')),
                  ),
                  PopupMenuItem(
                    value: _Action.import,
                    child: Text(tr('Загрузить из файла', 'Load from file')),
                  ),
                  PopupMenuItem(
                    value: _Action.upload,
                    child: Text(tr('Сохранить на сервер', 'Save to server')),
                  ),
                  PopupMenuItem(
                    value: _Action.download,
                    child: Text(
                      tr('Публичные наборы и UID', 'Public sets and UID'),
                    ),
                  ),
                ],
              ),
          ],
        ),
        if (set.description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(set.description),
          ),
        if (set.url.isNotEmpty)
          TextButton.icon(
            onPressed: _busy ? null : () => _act(_Action.open, set),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: Text(set.url, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        const SizedBox(height: 8),
      ],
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
  const _BrowseSets();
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
      final page = await const SetServer().published(items.length);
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
