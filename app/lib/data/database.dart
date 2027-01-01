import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/util.dart';
import 'models.dart';

/// Banco local. As tabelas são as da versão 1: quem atualiza mantém músicas e conversas.
class AppDatabase {
  AppDatabase(this.db);
  final Database db;

  /// Chamado depois de cada alteração, para as telas se atualizarem.
  void Function()? onChange;
  void _changed() => onChange?.call();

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

  /// Arruma o que ficou da execução anterior.
  Future<void> cleanUp() async {
    await db.delete('servers'); // endereços da versão 1, que usava servidor
    await db.update('tasks', {'status': 'failed', 'error': 'O aplicativo foi fechado durante a geração.'}, where: "status NOT IN ('completed', 'cancelled', 'failed')");
  }

  Future<Map<String, String>> settings() async => {for (final r in await db.query('settings')) r['key'] as String: r['value'] as String};
  Future<void> setSetting(String key, String value) => db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  // --- conversas ---
  Future<List<Project>> projects() async => (await db.query('projects', where: 'deleted_at IS NULL', orderBy: 'updated_at DESC')).map(Project.fromRow).toList();
  Future<Project?> project(String id) async {
    final r = await db.query('projects', where: 'id = ? AND deleted_at IS NULL', whereArgs: [id]);
    return r.isEmpty ? null : Project.fromRow(r.first);
  }

  Future<String> createProject(String title) async {
    final id = newId(), now = nowMs();
    await db.insert('projects', {'id': id, 'title': title, 'draft': '{}', 'created_at': now, 'updated_at': now});
    _changed();
    return id;
  }

  Future<void> saveDraft(String id, Draft d) async {
    await db.update('projects', {'draft': jsonEncode(d.toJson()), 'updated_at': nowMs(), if (d.title.isNotEmpty) 'title': d.title}, where: 'id = ?', whereArgs: [id]);
    _changed();
  }

  /// Apaga a conversa. As músicas dela continuam em Minhas músicas.
  Future<void> deleteProject(String id) async {
    await db.delete('projects', where: 'id = ?', whereArgs: [id]);
    _changed();
  }

  Future<List<ChatMessage>> messages(String projectId) async =>
      (await db.query('messages', where: 'project_id = ?', whereArgs: [projectId], orderBy: 'created_at, rowid')).map(ChatMessage.fromRow).toList();
  Future<void> addMessage(String projectId, String role, String content, {Draft? draft, String? taskId}) async {
    await db.insert('messages', {'id': newId(), 'project_id': projectId, 'role': role, 'content': content, 'task_id': taskId, 'draft': draft == null ? null : jsonEncode(draft.toJson()), 'created_at': nowMs()});
    _changed();
  }

  /// Atualiza o cartão da música mais recente da conversa.
  Future<void> updateLastDraft(String projectId, Draft d) async {
    await db.rawUpdate('UPDATE messages SET draft = ? WHERE id = (SELECT id FROM messages WHERE project_id = ? AND draft IS NOT NULL ORDER BY created_at DESC, rowid DESC LIMIT 1)', [jsonEncode(d.toJson()), projectId]);
    await saveDraft(projectId, d);
  }

  Future<void> clearErrors(String projectId) => db.delete('messages', where: "project_id = ? AND role IN ('error', 'model')", whereArgs: [projectId]);

  // --- músicas ---
  Future<List<Song>> songs() async => (await db.query('songs', where: 'deleted_at IS NULL AND file IS NOT NULL', orderBy: 'created_at DESC')).map(Song.fromRow).toList();
  Future<void> insertSong(Song s) async {
    await db.insert('songs', s.toRow());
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

  // --- gerações ---
  Future<List<GenTask>> tasks() async => (await db.query('tasks', orderBy: 'created_at DESC')).map(GenTask.fromRow).toList();
  Future<void> saveTask(GenTask t) async {
    await db.insert('tasks', t.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    _changed();
  }

  Future<void> updateTask(String id, String status, [String error = '']) async {
    await db.update('tasks', {'status': status, 'error': error}, where: 'id = ?', whereArgs: [id]);
    _changed();
  }
}
