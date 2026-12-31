import 'dart:convert';

import '../core/catalog.dart';

List<String> _strings(Object? v) => v is List ? v.map((e) => '$e').toList() : const [];
String _s(Object? v) => v is String ? v : '';
int? _i(Object? v) => v is num ? v.toInt() : null;

/// Parâmetros de uma música. É o mesmo formato que o servidor recebe.
class Composition {
  const Composition({
    this.title = '', this.description = '', this.theme = '', this.lyrics = '', this.language = 'pt', this.genre = '', this.subgenre = '',
    this.mood = '', this.vocals = const [], this.instruments = const [], this.bpm, this.key, this.timeSignature, this.intensity = '',
    this.energy = '', this.production = '', this.avoid = const [], this.seed, this.quality = '', this.stylePrompt = '', this.durationS = 120,
    this.versions = 1,
  });

  final String title, description, theme, lyrics, language, genre, subgenre, mood, intensity, energy, production, quality, stylePrompt;
  final List<String> vocals, instruments, avoid;
  final int? bpm, timeSignature, seed;
  final String? key;
  final int durationS, versions;

  bool get instrumental => vocals.contains(noVocals) || genre == 'Instrumental';

  factory Composition.fromJson(Map<String, dynamic> j) => Composition(
        title: _s(j['title']), description: _s(j['description']), theme: _s(j['theme']), lyrics: _s(j['lyrics']),
        language: languages.containsKey(j['language']) ? j['language'] as String : 'pt',
        genre: _s(j['genre']), subgenre: _s(j['subgenre']), mood: _s(j['mood']), vocals: _strings(j['vocals']), instruments: _strings(j['instruments']),
        bpm: _i(j['bpm']), key: j['key'] is String && (j['key'] as String).isNotEmpty ? j['key'] as String : null, timeSignature: _i(j['time_signature']),
        intensity: _s(j['intensity']), energy: _s(j['energy']), production: _s(j['production']), avoid: _strings(j['avoid']), seed: _i(j['seed']),
        quality: _s(j['quality']), stylePrompt: _s(j['style_prompt']), durationS: _i(j['duration_s']) ?? 120, versions: _i(j['versions']) ?? 1,
      );

  Map<String, dynamic> toJson() => {
        'title': title, 'description': description, 'theme': theme, 'lyrics': lyrics, 'language': language, 'genre': genre, 'subgenre': subgenre,
        'mood': mood, 'vocals': vocals, 'instruments': instruments, 'bpm': bpm, 'key': key, 'time_signature': timeSignature, 'intensity': intensity,
        'energy': energy, 'production': production, 'avoid': avoid, 'seed': seed, 'quality': quality, 'style_prompt': stylePrompt,
        'duration_s': durationS, 'versions': versions,
      };

  /// Troca só os campos informados, pelos nomes do JSON. Permite limpar um campo com null.
  Composition withFields(Map<String, dynamic> changes) => Composition.fromJson({...toJson(), ...changes});
}

class Project {
  const Project({required this.id, required this.title, required this.draft, required this.createdAt, required this.updatedAt});
  final String id, title;
  final Composition draft;
  final int createdAt, updatedAt;

  factory Project.fromRow(Map<String, Object?> r) => Project(
        id: r['id'] as String, title: r['title'] as String, createdAt: r['created_at'] as int, updatedAt: r['updated_at'] as int,
        draft: Composition.fromJson(jsonDecode(r['draft'] as String) as Map<String, dynamic>),
      );
}

class LyricsVersion {
  const LyricsVersion({required this.id, required this.label, required this.content, required this.createdAt});
  final String id, label, content;
  final int createdAt;
  factory LyricsVersion.fromRow(Map<String, Object?> r) =>
      LyricsVersion(id: r['id'] as String, label: r['label'] as String, content: r['content'] as String, createdAt: r['created_at'] as int);
}

/// Mensagem do assistente. [role] é user, assistant, task (cartão de geração) ou error.
class ChatMessage {
  const ChatMessage({required this.id, required this.role, required this.content, this.draft, this.taskId, required this.createdAt});
  final String id, role, content;
  final Composition? draft;
  final String? taskId;
  final int createdAt;
  factory ChatMessage.fromRow(Map<String, Object?> r) => ChatMessage(
        id: r['id'] as String, role: r['role'] as String, content: r['content'] as String, taskId: r['task_id'] as String?,
        draft: r['draft'] == null ? null : Composition.fromJson(jsonDecode(r['draft'] as String) as Map<String, dynamic>),
        createdAt: r['created_at'] as int,
      );
}

class TimedLine {
  const TimedLine(this.ms, this.text);
  final int ms;
  final String text;
}

class Song {
  const Song({
    required this.id, required this.title, this.projectId = '', this.taskId = '', this.genre = '', this.lyrics = '', this.timed = const [],
    this.hasVocals = true, this.durationMs = 0, this.provider = '', this.model = '', this.params = const Composition(), this.file, this.cover,
    this.format = 'mp3', this.size = 0, this.favorite = false, this.version = 1, this.serverId = '', this.imported = false,
    required this.createdAt, this.playedAt, this.deletedAt,
  });
  final String id, title, projectId, taskId, genre, lyrics, provider, model, format, serverId;
  final List<TimedLine> timed;
  final bool hasVocals, favorite, imported;
  final int durationMs, size, version, createdAt;
  final Composition params;

  /// Nomes dos arquivos dentro da pasta do aplicativo. [file] nulo: ainda não foi baixada.
  final String? file, cover;
  final int? playedAt, deletedAt;

  bool get offline => file != null;

  factory Song.fromRow(Map<String, Object?> r) => Song(
        id: r['id'] as String, title: r['title'] as String, projectId: r['project_id'] as String, taskId: r['task_id'] as String,
        genre: r['genre'] as String, lyrics: r['lyrics'] as String,
        timed: [for (final x in jsonDecode(r['timed'] as String) as List) TimedLine((x as List)[0] as int, x[1] as String)],
        hasVocals: r['has_vocals'] == 1, durationMs: r['duration_ms'] as int, provider: r['provider'] as String, model: r['model'] as String,
        params: Composition.fromJson(jsonDecode(r['params'] as String) as Map<String, dynamic>), file: r['file'] as String?, cover: r['cover'] as String?,
        format: r['format'] as String, size: r['size'] as int, favorite: r['favorite'] == 1, version: r['version'] as int,
        serverId: r['server_id'] as String, imported: r['imported'] == 1, createdAt: r['created_at'] as int, playedAt: r['played_at'] as int?,
        deletedAt: r['deleted_at'] as int?,
      );

  Map<String, Object?> toRow() => {
        'id': id, 'title': title, 'project_id': projectId, 'task_id': taskId, 'genre': genre, 'lyrics': lyrics,
        'timed': jsonEncode([for (final t in timed) [t.ms, t.text]]), 'has_vocals': hasVocals ? 1 : 0, 'duration_ms': durationMs, 'provider': provider,
        'model': model, 'params': jsonEncode(params.toJson()), 'file': file, 'cover': cover, 'format': format, 'size': size,
        'favorite': favorite ? 1 : 0, 'version': version, 'server_id': serverId, 'imported': imported ? 1 : 0, 'created_at': createdAt,
        'played_at': playedAt, 'deleted_at': deletedAt,
      };

  /// Letra no formato LRC. Só existe quando a pessoa sincronizou as linhas.
  String? toLrc() {
    if (timed.isEmpty) return null;
    String stamp(int ms) =>
        '[${'${ms ~/ 60000}'.padLeft(2, '0')}:${'${ms ~/ 1000 % 60}'.padLeft(2, '0')}.${'${ms ~/ 10 % 100}'.padLeft(2, '0')}]';
    return ['[ti:$title]', '[length:${durationMs ~/ 60000}:${'${durationMs ~/ 1000 % 60}'.padLeft(2, '0')}]', '[by:Sonora AI]',
      for (final t in timed) '${stamp(t.ms)}${t.text}', ''].join('\n');
  }
}

const activeStatuses = {'sending', 'waiting', 'preparing', 'generating', 'processing'};
const statusLabels = {
  'sending': 'Enviando ao servidor', 'waiting': 'Aguardando', 'preparing': 'Preparando composição', 'generating': 'Gerando música',
  'processing': 'Processando áudio', 'completed': 'Concluído', 'cancelled': 'Cancelado', 'failed': 'Falhou',
};

class GenTask {
  const GenTask({
    required this.id, required this.projectId, required this.serverId, required this.provider, required this.status, this.error = '',
    this.warning = '', this.maybeCharged = false, required this.request, this.watchToken = '', required this.createdAt,
  });
  final String id, projectId, serverId, provider, status, error, warning, watchToken;
  final bool maybeCharged;
  final Composition request;
  final int createdAt;
  bool get active => activeStatuses.contains(status);

  factory GenTask.fromRow(Map<String, Object?> r) => GenTask(
        id: r['id'] as String, projectId: r['project_id'] as String, serverId: r['server_id'] as String, provider: r['provider'] as String,
        status: r['status'] as String, error: r['error'] as String, warning: r['warning'] as String, maybeCharged: r['maybe_charged'] == 1,
        request: Composition.fromJson(jsonDecode(r['request'] as String) as Map<String, dynamic>), watchToken: r['watch_token'] as String,
        createdAt: r['created_at'] as int,
      );

  Map<String, Object?> toRow() => {
        'id': id, 'project_id': projectId, 'server_id': serverId, 'provider': provider, 'status': status, 'error': error, 'warning': warning,
        'maybe_charged': maybeCharged ? 1 : 0, 'request': jsonEncode(request.toJson()), 'watch_token': watchToken, 'created_at': createdAt,
      };
}

class Playlist {
  const Playlist({required this.id, required this.name, required this.count});
  final String id, name;
  final int count;
}

class ServerConfig {
  const ServerConfig({required this.id, required this.name, required this.url, required this.kind, this.timeoutS = 30, this.isDefault = false});
  final String id, name, url;

  /// own (servidor próprio) ou cloud (hospedado na internet).
  final String kind;
  final int timeoutS;
  final bool isDefault;

  factory ServerConfig.fromRow(Map<String, Object?> r) => ServerConfig(id: r['id'] as String, name: r['name'] as String, url: r['url'] as String,
      kind: r['kind'] as String, timeoutS: r['timeout_s'] as int, isDefault: r['is_default'] == 1);
  Map<String, Object?> toRow() => {'id': id, 'name': name, 'url': url, 'kind': kind, 'timeout_s': timeoutS, 'is_default': isDefault ? 1 : 0};
}

/// Um provedor como o servidor o descreve.
class ProviderInfo {
  ProviderInfo(this.json);
  final Map<String, dynamic> json;
  String get id => json['id'] as String;
  String get category => json['category'] as String;
  String get name => json['name'] as String;
  bool get ready => json['configured'] == true && json['enabled'] == true;
  bool get paid => json['paid'] == true;
  bool get needsKey => json['needs_key'] == true;
  bool get needsUrl => json['needs_url'] == true;
  bool get hasKey => json['has_key'] == true;
  String get model => _s(json['model']);
  String get baseUrl => _s(json['base_url']);
  String get helpUrl => _s(json['help_url']);
  Map<String, dynamic> get options => (json['options'] as Map?)?.cast<String, dynamic>() ?? {};
  Map<String, dynamic> get capabilities => (json['capabilities'] as Map?)?.cast<String, dynamic>() ?? {};
  String? reason(String param) => (capabilities['reasons'] as Map?)?[param] as String?;

  /// exact, hint ou null quando o motor não aceita o parâmetro.
  bool supports(String param) => capabilities[param] != null && capabilities[param] != false;
  int get minDuration => ((capabilities['duration'] as Map?)?['min'] as int?) ?? 10;
  int get maxDuration => ((capabilities['duration'] as Map?)?['max'] as int?) ?? 600;
  int get maxVersions => (capabilities['max_versions'] as int?) ?? 1;
}
