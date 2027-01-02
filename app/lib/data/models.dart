import 'dart:convert';

import '../core/catalog.dart';

List<String> _strings(Object? v) => v is List ? v.map((e) => '$e').toList() : const [];
String _s(Object? v) => v is String ? v : '';
int? _i(Object? v) => v is num ? v.toInt() : null;

/// Uma música pronta para gerar. Os nomes do JSON são os da versão 1, para aproveitar o que já estava salvo.
class Draft {
  const Draft({this.title = '', this.lyrics = '', this.genre = '', this.mood = '', this.voice = '', this.bpm, this.extra = '', this.durationS = 0, this.seed, this.key = '', this.time = '', this.quality = 1, this.fixedSeed, this.edit, this.sound = ''});
  final String title, lyrics, genre, mood, voice, extra;

  /// Instrumentos, clima e andamento que a pessoa descreveu, em português e separados por vírgula.
  final String sound;
  final int? bpm, seed;

  /// Tom, como "A minor", e compasso, como "3". Vazios: o modelo escolhe.
  final String key, time;

  /// 0 rápida, 1 padrão, 2 máxima: muda o número de etapas de criação.
  final int quality;

  /// Semente escolhida pela pessoa, para repetir um resultado.
  final int? fixedSeed;

  /// Alteração em uma música pronta: {task: repaint ou cover-nofsq, song: id, ...}.
  final Map<String, dynamic>? edit;

  /// Zero: o aplicativo escolhe pelo tamanho da letra.
  final int durationS;

  bool get instrumental => voice == noVoice;

  factory Draft.fromJson(Map<String, dynamic> j) {
    final old = _strings(j['vocals']).join(' ').toLowerCase();
    final voice = voices.containsKey(j['voice']) ? j['voice'] as String
        : old.contains('sem vocais') ? noVoice : old.contains('dueto') ? 'Dueto' : old.contains('feminina') ? 'Feminina' : old.contains('masculina') ? 'Masculina' : '';
    return Draft(title: _s(j['title']), lyrics: _s(j['lyrics']), genre: _s(j['genre']) == 'Funk brasileiro' ? 'Funk' : _s(j['genre']), mood: _s(j['mood']), voice: voice,
        bpm: _i(j['bpm']), extra: _s(j['style_prompt']), durationS: _i(j['duration_s']) ?? 0, seed: _i(j['seed']),
        key: _s(j['key']), time: _s(j['time']), quality: _i(j['quality']) ?? 1, fixedSeed: _i(j['fixed_seed']), sound: _s(j['sound']), edit: (j['edit'] as Map?)?.cast<String, dynamic>());
  }

  Map<String, dynamic> toJson() => {'title': title, 'lyrics': lyrics, 'genre': genre, 'mood': mood, 'voice': voice, 'bpm': bpm, 'style_prompt': extra, 'duration_s': durationS, 'seed': seed,
        'key': key, 'time': time, 'quality': quality, 'fixed_seed': fixedSeed, 'sound': sound, 'edit': edit};
  Draft withFields(Map<String, dynamic> changes) => Draft.fromJson({...toJson(), ...changes});
}

/// Uma conversa, com a música que está sendo feita nela.
class Project {
  const Project({required this.id, required this.title, required this.draft, required this.updatedAt});
  final String id, title;
  final Draft draft;
  final int updatedAt;
  factory Project.fromRow(Map<String, Object?> r) => Project(id: r['id'] as String, title: r['title'] as String, updatedAt: r['updated_at'] as int,
      draft: Draft.fromJson(jsonDecode(r['draft'] as String) as Map<String, dynamic>));
}

/// [role]: user, assistant, task (geração), model (falta baixar um modelo) ou error.
class ChatMessage {
  const ChatMessage({required this.id, required this.role, required this.content, this.draft, this.taskId, required this.createdAt});
  final String id, role, content;
  final Draft? draft;
  final String? taskId;
  final int createdAt;
  factory ChatMessage.fromRow(Map<String, Object?> r) => ChatMessage(id: r['id'] as String, role: r['role'] as String, content: r['content'] as String, taskId: r['task_id'] as String?,
      draft: r['draft'] == null ? null : Draft.fromJson(jsonDecode(r['draft'] as String) as Map<String, dynamic>), createdAt: r['created_at'] as int);
}

class Song {
  const Song({required this.id, required this.title, this.projectId = '', this.taskId = '', this.genre = '', this.lyrics = '', this.durationMs = 0, this.model = '', this.params = const Draft(),
    this.file, this.cover, this.size = 0, required this.createdAt});
  final String id, title, projectId, taskId, genre, lyrics, model;
  final int durationMs, size, createdAt;
  final Draft params;

  /// Nomes dos arquivos dentro da pasta do aplicativo.
  final String? file, cover;

  factory Song.fromRow(Map<String, Object?> r) => Song(id: r['id'] as String, title: r['title'] as String, projectId: r['project_id'] as String, taskId: r['task_id'] as String, genre: r['genre'] as String,
      lyrics: r['lyrics'] as String, durationMs: r['duration_ms'] as int, model: r['model'] as String, params: Draft.fromJson(jsonDecode(r['params'] as String) as Map<String, dynamic>),
      file: r['file'] as String?, cover: r['cover'] as String?, size: r['size'] as int, createdAt: r['created_at'] as int);

  Map<String, Object?> toRow() => {'id': id, 'title': title, 'project_id': projectId, 'task_id': taskId, 'genre': genre, 'lyrics': lyrics, 'timed': '[]', 'has_vocals': params.instrumental ? 0 : 1,
        'duration_ms': durationMs, 'provider': 'local', 'model': model, 'params': jsonEncode(params.toJson()), 'file': file, 'cover': cover, 'format': 'mp3', 'size': size, 'favorite': 0, 'version': 1,
        'server_id': '', 'imported': 0, 'created_at': createdAt, 'played_at': null, 'deleted_at': null};
}

class GenTask {
  const GenTask({required this.id, required this.projectId, required this.status, this.error = '', required this.request, required this.createdAt});
  final String id, projectId, status, error;
  final Draft request;
  final int createdAt;
  bool get active => !const {'completed', 'cancelled', 'failed'}.contains(status);
  factory GenTask.fromRow(Map<String, Object?> r) => GenTask(id: r['id'] as String, projectId: r['project_id'] as String, status: r['status'] as String, error: r['error'] as String,
      request: Draft.fromJson(jsonDecode(r['request'] as String) as Map<String, dynamic>), createdAt: r['created_at'] as int);
  Map<String, Object?> toRow() => {'id': id, 'project_id': projectId, 'server_id': '', 'provider': 'local', 'status': status, 'error': error, 'warning': '', 'maybe_charged': 0,
        'request': jsonEncode(request.toJson()), 'watch_token': '', 'created_at': createdAt};
}
