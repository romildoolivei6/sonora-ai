import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/util.dart';
import 'models.dart';

/// Banco local. Tudo o que a pessoa cria fica aqui e funciona sem servidor.
class AppDatabase {
  AppDatabase(this.db);
  final Database db;

  /// Chamado depois de cada alteração, para as telas se atualizarem.
  void Function()? onChange;
  void _changed() => onChange?.call();

  static const tables = ['projects', 'lyrics_versions', 'messages', 'songs', 'playlists', 'playlist_songs'];

  static Future<AppDatabase> open(String path, {DatabaseFactory? factory}) async {
    final db = await (factory ?? databaseFactory).openDatabase(path, options: OpenDatabaseOptions(
      version: 1,
      singleInstance: factory == null,
      onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
      onCreate: (d, _) async {
        for (final sql in _schema) {
          await d.execute(sql);
        }
      },
    ));
    return AppDatabase(db);
  }

  static const _schema = [
    '''CREATE TABLE projects(id TEXT PRIMARY KEY, title TEXT NOT NULL, draft TEXT NOT NULL, created_at INTEGER NOT NULL,
       updated_at INTEGER NOT NULL, deleted_at INTEGER)''',
    '''CREATE TABLE lyrics_versions(id TEXT PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE, label TEXT NOT NULL,
       content TEXT NOT NULL, created_at INTEGER NOT NULL)''',
    '''CREATE TABLE messages(id TEXT PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE, role TEXT NOT NULL,
       content TEXT NOT NULL, draft TEXT, task_id TEXT, created_at INTEGER NOT NULL)''',
    '''CREATE TABLE songs(id TEXT PRIMARY KEY, title TEXT NOT NULL, project_id TEXT NOT NULL, task_id TEXT NOT NULL, genre TEXT NOT NULL,
       lyrics TEXT NOT NULL, timed TEXT NOT NULL, has_vocals INTEGER NOT NULL, duration_ms INTEGER NOT NULL, provider TEXT NOT NULL, model TEXT NOT NULL,
       params TEXT NOT NULL, file TEXT, cover TEXT, format TEXT NOT NULL, size INTEGER NOT NULL, favorite INTEGER NOT NULL, version INTEGER NOT NULL,
       server_id TEXT NOT NULL, imported INTEGER NOT NULL, created_at INTEGER NOT NULL, played_at INTEGER, deleted_at INTEGER)''',
    '''CREATE TABLE tasks(id TEXT PRIMARY KEY, project_id TEXT NOT NULL, server_id TEXT NOT NULL, provider TEXT NOT NULL, status TEXT NOT NULL,
       error TEXT NOT NULL, warning TEXT NOT NULL, maybe_charged INTEGER NOT NULL, request TEXT NOT NULL, watch_token TEXT NOT NULL,
       created_at INTEGER NOT NULL)''',
    'CREATE TABLE playlists(id TEXT PRIMARY KEY, name TEXT NOT NULL, created_at INTEGER NOT NULL)',
    '''CREATE TABLE playlist_songs(playlist_id TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
       song_id TEXT NOT NULL REFERENCES songs(id) ON DELETE CASCADE, position INTEGER NOT NULL, PRIMARY KEY(playlist_id, song_id))''',
    '''CREATE TABLE servers(id TEXT PRIMARY KEY, name TEXT NOT NULL, url TEXT NOT NULL, kind TEXT NOT NULL, timeout_s INTEGER NOT NULL,
       is_default INTEGER NOT NULL)''',
    'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    'CREATE INDEX songs_project ON songs(project_id)',
    'CREATE INDEX messages_project ON messages(project_id, created_at)',
  ];

  // --- ajustes ---
  Future<Map<String, String>> settings() async =>
      {for (final r in await db.query('settings')) r['key'] as String: r['value'] as String};
  Future<void> setSetting(String key, String value) =>
      db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  // --- servidores ---
  Future<List<ServerConfig>> servers() async => (await db.query('servers', orderBy: 'is_default DESC, name')).map(ServerConfig.fromRow).toList();
  Future<void> saveServer(ServerConfig s) => db.transaction((t) async {
        if (s.isDefault) await t.update('servers', {'is_default': 0});
        await t.insert('servers', s.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
      });
  Future<void> deleteServer(String id) => db.transaction((t) async {
        await t.delete('servers', where: 'id = ?', whereArgs: [id]);
        final left = await t.query('servers', orderBy: 'is_default DESC, name', limit: 1);
        if (left.isNotEmpty) await t.update('servers', {'is_default': 1}, where: 'id = ?', whereArgs: [left.first['id']]);
      });

  // --- projetos ---
  Future<List<Project>> projects() async =>
      (await db.query('projects', where: 'deleted_at IS NULL', orderBy: 'updated_at DESC')).map(Project.fromRow).toList();

  Future<Project?> project(String id) async {
    final r = await db.query('projects', where: 'id = ? AND deleted_at IS NULL', whereArgs: [id]);
    return r.isEmpty ? null : Project.fromRow(r.first);
  }

  Future<Project> createProject({String title = 'Novo projeto', Composition draft = const Composition()}) async {
    final p = Project(id: newId(), title: title, draft: draft, createdAt: nowMs(), updatedAt: nowMs());
    await db.insert('projects', {'id': p.id, 'title': title, 'draft': jsonEncode(draft.toJson()), 'created_at': p.createdAt, 'updated_at': p.updatedAt});
    _changed();
    return p;
  }

  Future<void> renameProject(String id, String title) async {
    await db.update('projects', {'title': title, 'updated_at': nowMs()}, where: 'id = ?', whereArgs: [id]);
    _changed();
  }

  /// Salva a composição em andamento. Projeto ainda sem nome próprio recebe o título da música.
  Future<void> saveDraft(String id, Composition draft) async {
    await db.transaction((t) async {
      final r = await t.query('projects', columns: ['title'], where: 'id = ?', whereArgs: [id]);
      if (r.isEmpty) return;
      final rename = r.first['title'] == 'Novo projeto' && draft.title.trim().isNotEmpty;
      await t.update('projects', {'draft': jsonEncode(draft.toJson()), 'updated_at': nowMs(), if (rename) 'title': draft.title.trim()},
          where: 'id = ?', whereArgs: [id]);
    });
    _changed();
  }

  /// Marca como apagado para a exclusão chegar ao servidor. As músicas continuam na biblioteca.
  Future<void> deleteProject(String id) async {
    await db.transaction((t) async {
      final now = nowMs();
      await t.update('projects', {'deleted_at': now, 'updated_at': now, 'draft': '{}'}, where: 'id = ?', whereArgs: [id]);
      await t.delete('lyrics_versions', where: 'project_id = ?', whereArgs: [id]);
      await t.delete('messages', where: 'project_id = ?', whereArgs: [id]);
    });
    _changed();
  }

  Future<Project?> duplicateProject(String id) async {
    final p = await project(id);
    if (p == null) return null;
    final copy = await createProject(title: '${p.title} (cópia)', draft: p.draft);
    for (final v in (await lyricsVersions(id)).reversed) {
      await db.insert('lyrics_versions', {'id': newId(), 'project_id': copy.id, 'label': v.label, 'content': v.content, 'created_at': v.createdAt});
    }
    _changed();
    return copy;
  }

  // --- sincronização ---
  /// Todos os projetos, inclusive os apagados, com as versões da letra.
  Future<List<Map<String, dynamic>>> projectsForSync() async => [
        for (final r in await db.query('projects'))
          {
            'id': r['id'], 'title': r['title'], 'updated_at': r['updated_at'], 'deleted': r['deleted_at'] != null,
            'data': {
              'draft': jsonDecode(r['draft'] as String), 'created_at': r['created_at'],
              'lyrics': [
                for (final v in await db.query('lyrics_versions', where: 'project_id = ?', whereArgs: [r['id']], orderBy: 'created_at DESC', limit: 20))
                  {'id': v['id'], 'label': v['label'], 'content': v['content'], 'created_at': v['created_at']},
              ],
            },
          },
      ];

  Future<void> applyRemoteProject(Map<String, dynamic> j) async {
    final id = j['id'] as String, data = (j['data'] as Map).cast<String, dynamic>(), at = j['updated_at'] as int;
    await db.transaction((t) async {
      final row = {'title': j['title'], 'draft': jsonEncode(data['draft'] ?? {}), 'created_at': data['created_at'] ?? at, 'updated_at': at,
        'deleted_at': j['deleted'] == true ? at : null};
      if (await t.update('projects', row, where: 'id = ?', whereArgs: [id]) == 0) await t.insert('projects', {'id': id, ...row});
      if (j['deleted'] == true) {
        await t.delete('lyrics_versions', where: 'project_id = ?', whereArgs: [id]);
        await t.delete('messages', where: 'project_id = ?', whereArgs: [id]);
        return;
      }
      for (final v in (data['lyrics'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        await t.insert('lyrics_versions', {'id': v['id'], 'project_id': id, 'label': v['label'], 'content': v['content'], 'created_at': v['created_at']},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
    _changed();
  }

  // --- versões da letra ---
  Future<List<LyricsVersion>> lyricsVersions(String projectId) async =>
      (await db.query('lyrics_versions', where: 'project_id = ?', whereArgs: [projectId], orderBy: 'created_at DESC, rowid DESC'))
          .map(LyricsVersion.fromRow).toList();

  /// Guarda uma versão, a menos que seja igual à última.
  Future<void> addLyricsVersion(String projectId, String label, String content) async {
    if (content.trim().isEmpty) return;
    final last = await lyricsVersions(projectId);
    if (last.isNotEmpty && last.first.content == content) return;
    await db.insert('lyrics_versions', {'id': newId(), 'project_id': projectId, 'label': label, 'content': content, 'created_at': nowMs()});
    _changed();
  }

  Future<void> deleteLyricsVersion(String id) async {
    await db.delete('lyrics_versions', where: 'id = ?', whereArgs: [id]);
    _changed();
  }

  // --- conversa ---
  Future<List<ChatMessage>> messages(String projectId) async =>
      (await db.query('messages', where: 'project_id = ?', whereArgs: [projectId], orderBy: 'created_at, rowid')).map(ChatMessage.fromRow).toList();

  Future<void> addMessage(String projectId, String role, String content, {Composition? draft, String? taskId}) async {
    await db.insert('messages', {'id': newId(), 'project_id': projectId, 'role': role, 'content': content, 'task_id': taskId,
      'draft': draft == null ? null : jsonEncode(draft.toJson()), 'created_at': nowMs()});
    _changed();
  }

  Future<void> clearErrors(String projectId) => db.delete('messages', where: "project_id = ? AND role = 'error'", whereArgs: [projectId]);

  // --- músicas ---
  Future<List<Song>> songs() async => (await db.query('songs', orderBy: 'created_at DESC, version DESC')).map(Song.fromRow).toList();
  Future<Song?> song(String id) async {
    final r = await db.query('songs', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : Song.fromRow(r.first);
  }

  Future<void> insertSong(Song s) async {
    await db.insert('songs', s.toRow(), conflictAlgorithm: ConflictAlgorithm.ignore);
    _changed();
  }

  Future<void> updateSong(String id, Map<String, Object?> fields) async {
    await db.update('songs', fields, where: 'id = ?', whereArgs: [id]);
    _changed();
  }

  Future<void> removeSong(String id) async {
    await db.delete('songs', where: 'id = ?', whereArgs: [id]);
    _changed();
  }

  // --- tarefas ---
  Future<List<GenTask>> tasks() async => (await db.query('tasks', orderBy: 'created_at DESC')).map(GenTask.fromRow).toList();
  Future<GenTask?> task(String id) async {
    final r = await db.query('tasks', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : GenTask.fromRow(r.first);
  }

  Future<void> saveTask(GenTask t) async {
    await db.insert('tasks', t.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    _changed();
  }

  Future<void> updateTask(String id, Map<String, Object?> fields) async {
    await db.update('tasks', fields, where: 'id = ?', whereArgs: [id]);
    _changed();
  }

  // --- playlists ---
  Future<List<Playlist>> playlists() async => [
        for (final r in await db.rawQuery('''SELECT p.id, p.name, COUNT(s.id) n FROM playlists p LEFT JOIN playlist_songs x ON x.playlist_id = p.id
            LEFT JOIN songs s ON s.id = x.song_id AND s.deleted_at IS NULL GROUP BY p.id ORDER BY p.name COLLATE NOCASE'''))
          Playlist(id: r['id'] as String, name: r['name'] as String, count: r['n'] as int),
      ];
  Future<List<Song>> playlistSongs(String id) async => (await db.rawQuery('''SELECT s.* FROM playlist_songs x JOIN songs s ON s.id = x.song_id
        WHERE x.playlist_id = ? AND s.deleted_at IS NULL ORDER BY x.position''', [id])).map(Song.fromRow).toList();

  Future<String> savePlaylist(String name, {String? id}) async {
    final pid = id ?? newId();
    if (id == null) {
      await db.insert('playlists', {'id': pid, 'name': name, 'created_at': nowMs()});
    } else {
      await db.update('playlists', {'name': name}, where: 'id = ?', whereArgs: [id]);
    }
    _changed();
    return pid;
  }

  Future<void> deletePlaylist(String id) async {
    await db.delete('playlists', where: 'id = ?', whereArgs: [id]);
    _changed();
  }

  Future<void> addToPlaylist(String id, String songId) async {
    await db.rawInsert('''INSERT OR IGNORE INTO playlist_songs(playlist_id, song_id, position)
        VALUES(?, ?, (SELECT COALESCE(MAX(position), 0) + 1 FROM playlist_songs WHERE playlist_id = ?))''', [id, songId, id]);
    _changed();
  }

  Future<void> removeFromPlaylist(String id, String songId) async {
    await db.delete('playlist_songs', where: 'playlist_id = ? AND song_id = ?', whereArgs: [id, songId]);
    _changed();
  }

  Future<void> reorderPlaylist(String id, List<String> songIds) async {
    await db.transaction((t) async {
      for (final (i, s) in songIds.indexed) {
        await t.update('playlist_songs', {'position': i}, where: 'playlist_id = ? AND song_id = ?', whereArgs: [id, s]);
      }
    });
    _changed();
  }

  // --- backup ---
  Future<String> dump() async => jsonEncode({
        'format': 'sonora-backup', 'version': 1, 'created_at': nowMs(),
        for (final t in tables) t: await db.query(t, where: t == 'projects' ? 'deleted_at IS NULL' : null),
      });

  /// Junta o backup ao que já existe. O que está no aparelho não é sobrescrito.
  Future<int> restore(String json) async {
    final Object? data;
    try {
      data = jsonDecode(json);
    } on FormatException {
      throw const FormatException('Este arquivo não é um backup do Sonora AI.');
    }
    if (data is! Map || data['format'] != 'sonora-backup') throw const FormatException('Este arquivo não é um backup do Sonora AI.');
    if ((data['version'] as int) > 1) throw const FormatException('Este backup foi feito em uma versão mais nova do aplicativo.');
    var added = 0;
    await db.transaction((t) async {
      for (final table in tables) {
        final columns = {for (final c in await t.rawQuery('PRAGMA table_info($table)')) c['name'] as String};
        for (final row in (data as Map)[table] as List? ?? const []) {
          final r = (row as Map).cast<String, Object?>()..removeWhere((k, _) => !columns.contains(k));
          // Nomes de arquivo vindos de fora nunca podem apontar para outra pasta.
          for (final k in ['file', 'cover']) {
            final v = r[k];
            if (v is String && !RegExp(r'^[\w-]+\.\w{1,5}$').hasMatch(v)) r[k] = null;
          }
          if (table == 'projects') {
            // Projeto apagado neste aparelho volta com data nova, para não sumir de novo na sincronização.
            if (await t.delete('projects', where: 'id = ? AND deleted_at IS NOT NULL', whereArgs: [r['id']]) > 0) r['updated_at'] = nowMs();
          }
          // O valor devolvido por um insert ignorado muda entre Android e computador: confere antes.
          final counts = table == 'projects' || table == 'songs';
          if (counts && (await t.query(table, columns: ['id'], where: 'id = ?', whereArgs: [r['id']])).isNotEmpty) continue;
          await t.insert(table, r, conflictAlgorithm: ConflictAlgorithm.ignore);
          if (counts) added++;
        }
      }
    });
    _changed();
    return added;
  }
}
