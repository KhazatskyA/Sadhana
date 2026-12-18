import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show listEquals;

import 'diary.dart';

const maxSetBytes = 512 * 1024;

bool validSetUrl(String url) {
  if (url.isEmpty) return true;
  final uri = Uri.tryParse(url);
  return url.length <= 2048 &&
      !RegExp(r'[\s\\]').hasMatch(url) &&
      (url.startsWith('http://') || url.startsWith('https://')) &&
      uri != null &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

const _meta = ['name', 'description', 'url'];
const _practice = [
  'id',
  'ru',
  'en',
  'timed',
  'supportsTicks',
  'ticksByDefault',
  'source',
  'coefficient',
  'unitLabel',
];
const _step = ['parentId', 'practiceId', 'seconds'];
const _timedStep = [..._step, 'tickSeconds'];

List<Map<String, dynamic>> _rows(Map table, List<String> fields) {
  if (table.length != 2 || !listEquals(table['fields'] as List?, fields)) {
    throw const FormatException('Unknown columns');
  }
  return (table['rows'] as List).map((row) {
    if (row is! List || row.length != fields.length) {
      throw const FormatException('Invalid row');
    }
    return Map<String, dynamic>.fromIterables(fields, row);
  }).toList();
}

// Stable within this set, even after reordering or renaming a local practice.
String _remoteId(String uid, Practice practice) =>
    practice.remoteId ??
    sha256.convert(utf8.encode('$uid:${practice.id}')).toString();

// Never export local IDs, entries, alarms, audio, active flags or formula overrides.
String exportSet(
  PracticeSet set,
  Iterable<Practice> catalog, {
  bool forServer = false,
}) {
  final items = catalog.where((p) => p.setId == set.id && !p.archived).toList();
  final ids = {
    for (final (i, p) in items.indexed)
      p.id: forServer ? _remoteId(set.uid, p) : 'p$i',
  };
  final hasTicks = items.any((p) => p.steps.any((s) => s.tickSeconds != null));
  final data = jsonEncode({
    'version': hasTicks ? 2 : 1,
    'set': {
      'fields': _meta,
      'rows': [
        [set.name, set.description, set.url],
      ],
    },
    'practices': {
      'fields': _practice,
      'rows': [
        for (final p in items)
          [
            ids[p.id],
            p.ru,
            p.en,
            p.timed,
            p.supportsTicks,
            p.ticksByDefault,
            p.metric.name,
            p.defaultFormula.coefficient,
            p.unitLabel,
          ],
      ],
    },
    'steps': {
      'fields': hasTicks ? _timedStep : _step,
      'rows': [
        for (final p in items)
          for (final step in p.steps)
            [
              ids[p.id],
              ids[step.practiceId],
              step.seconds,
              if (hasTicks) step.tickSeconds,
            ],
      ],
    },
  });
  parseSet(data);
  return data;
}

Map<String, dynamic> parseSet(String data) {
  void check(bool valid) {
    if (!valid) throw const FormatException('Invalid practice set');
  }

  bool title(Object? s) =>
      s is String && s.trim().isNotEmpty && s.length <= 200;
  try {
    check(utf8.encode(data).length <= maxSetBytes);
    final wire = jsonDecode(data) as Map;
    final version = wire['version'];
    check(wire.length == 4 && version is int && (version == 1 || version == 2));
    final meta = _rows(wire['set'] as Map, _meta);
    check(meta.length == 1);
    final doc = meta.single;
    check(
      title(doc['name']) &&
          (doc['description'] as String).length <= 4000 &&
          validSetUrl(doc['url'] as String),
    );
    final items = _rows(wire['practices'] as Map, _practice);
    doc['practices'] = items;
    check(items.length <= 500);
    final byId = {for (final p in items) p['id'] as String: p};
    check(byId.length == items.length);
    for (final step in _rows(
      wire['steps'] as Map,
      version == 2 ? _timedStep : _step,
    )) {
      final parent = byId[step.remove('parentId')];
      check(parent != null);
      (parent!['steps'] ??= <Map>[]).add(step);
    }
    final members = <String, bool>{};
    final references = <String>[];
    for (final item in items) {
      final p = Practice.from({...item, 'archived': false});
      check(
        RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(p.id) &&
            !members.containsKey(p.id),
      );
      check(
        title(p.ru) &&
            title(p.en) &&
            (p.unitLabel == null || title(p.unitLabel)),
      );
      check(
        p.defaultFormula.coefficient >= 0 &&
            p.defaultFormula.coefficient <= 1000000,
      );
      check(p.metric != PointsSource.quantity || p.unitLabel != null);
      check(!p.supportsTicks || p.timed && !p.isComposite);
      check(!p.ticksByDefault || p.supportsTicks);
      check(!p.isComposite || p.timed && p.steps.length <= 500);
      members[p.id] = p.canBeStep;
      for (final step in p.steps) {
        check(
          step.seconds >= 60 &&
              step.seconds <= 2147483647 &&
              step.seconds % 60 == 0,
        );
        final ticks = step.tickSeconds;
        check(ticks == null || ticks >= 0 && ticks <= 0x7fffffff);
        references.add(step.practiceId);
      }
    }
    check(references.every((id) => members[id] == true));
    return doc;
  } on TypeError {
    throw const FormatException('Invalid types');
  } on ArgumentError {
    throw const FormatException('Unknown metric');
  }
}

class SetFiles {
  static const _db = MethodChannel('dev.sadhana.diary/database');

  static Future<String?> read() async {
    final uri = await _db.invokeMethod<String>('pickSetFile', {
      'export': false,
    });
    if (uri == null) return null;
    return utf8.decode(
      (await _db.invokeMethod<Uint8List>('readSetFile', {'uri': uri}))!,
    );
  }

  static Future<bool> write(String data) async {
    final uri = await _db.invokeMethod<String>('pickSetFile', {'export': true});
    if (uri == null) return false;
    await _db.invokeMethod<void>('writeSetFile', {
      'uri': uri,
      'bytes': utf8.encode(data),
    });
    return true;
  }

  static Future<String> save(
    String document, {
    String? id,
    String? uid,
    Iterable<Practice>? current,
  }) async => (await _db.invokeMethod<String>('saveSet', {
    'id': id,
    'document': document,
    'uid': ?uid,
    if (current != null)
      'current': [
        for (final p in current) {...p.toMap(), 'remoteId': _remoteId(uid!, p)},
      ],
  }))!;

  static Future<void> archive(String id) =>
      _db.invokeMethod<void>('archiveSet', {'id': id});

  static Future<void> open(String url) =>
      _db.invokeMethod<void>('openSetLink', {'url': url});
}

class SetServer {
  const SetServer({
    this.base = const String.fromEnvironment('SADHANA_URL'),
    this.key = const String.fromEnvironment('SADHANA_APP_KEY'),
  });
  final String base, key;

  Future<String> _request(String path, [String? body]) async {
    final uri = Uri.parse('$base/api/mobile/$path');
    if (key.isEmpty ||
        uri.host.isEmpty ||
        !(uri.scheme == 'https' ||
            uri.scheme == 'http' &&
                const ['127.0.0.1', 'localhost'].contains(uri.host))) {
      throw const HttpException('configuration');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.openUrl(body == null ? 'GET' : 'POST', uri);
      req.followRedirects = false;
      req.headers.set('X-App-Key', key);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        final raw = utf8.encode(body);
        if (path == 'sets') {
          req.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
          req.add(gzip.encode(raw));
        } else {
          req.add(raw);
        }
      }
      final response = await req.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw HttpException(response.statusCode.toString());
      }
      final bytes = BytesBuilder();
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        if (bytes.length + chunk.length > maxSetBytes) {
          throw const FormatException();
        }
        bytes.add(chunk);
      }
      return utf8.decode(bytes.takeBytes());
    } finally {
      client.close(force: true);
    }
  }

  Future<void> upload(String uid, String data) async {
    final body = jsonEncode({'uid': uid, 'document': jsonDecode(data)});
    final response = jsonDecode(await _request('sets', body));
    if (response['uid'] != uid) throw const FormatException('Unexpected UID');
  }

  Future<String> download(String uid) =>
      _request('download', jsonEncode({'uid': uid, 'maxVersion': 2}));
  Future<List<Map>> published(int offset) async => _rows(
    jsonDecode(await _request('sets?offset=$offset')) as Map,
    const ['uid', 'name', 'description', 'count'],
  );
}
