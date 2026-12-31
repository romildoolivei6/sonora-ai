import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonora_ai/core/util.dart';
import 'package:sonora_ai/data/api.dart';
import 'package:sonora_ai/data/database.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/services/player.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const lyrics = '[Verso 1]\nO chamado tocou, eu já fui embora\nO servidor caiu, mas não é minha hora\n\n[Refrão]\nFérias do TI, reinicia agora';
const draft = Composition(title: 'Férias do TI', genre: 'Funk brasileiro', mood: 'Engraçado', vocals: ['Voz masculina'], instruments: ['Percussão'], lyrics: lyrics, bpm: 130, durationS: 60);

class MemoryTokens implements TokenStore {
  final data = <String, String>{};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String? value) async => value == null ? data.remove(key) : data[key] = value;
}

/// Plugins de áudio não existem no computador que roda os testes: respondem vazio.
void mockPlugins() {
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final c in ['com.ryanheise.just_audio.methods', 'com.ryanheise.audio_session', 'com.ryanheise.android_audio_manager', 'com.ryanheise.audio_service.client.methods', 'com.ryanheise.audio_service.handler.methods']) {
    m.setMockMethodCallHandler(MethodChannel(c), (_) async => <String, dynamic>{});
  }
}

Future<AppDatabase> memoryDb() {
  sqfliteFfiInit();
  return AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
}

Song song(String id, {String title = 'Música', String genre = 'Pop', int daysAgo = 0, bool favorite = false, bool vocals = true, String? file = 'x.mp3', int ms = 120000, bool imported = false, int? played, String project = '', int version = 1, String text = lyrics}) =>
    Song(id: id, title: title, genre: genre, lyrics: text, createdAt: nowMs() - daysAgo * 86400000, favorite: favorite, hasVocals: vocals, file: file, durationMs: ms, imported: imported, playedAt: played, projectId: project, version: version, provider: 'ace_step', model: 'acestep-v15-turbo', params: draft);

Future<Boot> testBoot({Map<String, String> settings = const {'onboarded': '1'}, List<ServerConfig> servers = const [], Session? session, AppDatabase? db}) async {
  final dir = Directory.systemTemp.createTempSync('sonora');
  final paths = Paths('${dir.path}/d', (Directory('${dir.path}/c')..createSync()).path);
  return Boot(db: db ?? await memoryDb(), paths: paths, player: SonoraPlayer((s) => paths.audio(s.file!), (_) => null), tokens: MemoryTokens(), settings: {...settings}, servers: servers, session: session);
}

ProviderContainer containerFor(Boot b) => ProviderContainer(retry: (_, _) => null, overrides: [bootProvider.overrideWithValue(b)]);

/// Servidor Sonora de mentira, com o mesmo formato de respostas do backend.
class FakeServer {
  late HttpServer http;
  final calls = <String>[];
  final tasks = <String, Map<String, dynamic>>{};
  final projects = <String, Map<String, dynamic>>{};
  var access = 'a1', refresh = 'r1', refreshes = 0, status = 'completed', dropPosts = 0, truncate = false;
  final deleted = <String>{};
  Map<String, dynamic>? chat;
  int? failWith;

  static Future<FakeServer> start() async {
    final f = FakeServer()..http = await HttpServer.bind('127.0.0.1', 0);
    f.http.listen(f.handle);
    return f;
  }

  ServerConfig get config => ServerConfig(id: 's1', name: 'Teste', url: 'http://127.0.0.1:${http.port}', kind: 'own', isDefault: true, timeoutS: 5);
  Session get session => Session(access: access, refresh: refresh, name: 'Ana Lima', email: 'ana@x.co', isAdmin: true);

  Map<String, dynamic> _task(Map<String, dynamic> b) => {
        'id': b['id'], 'project_id': b['project_id'], 'provider': b['provider'], 'model': '', 'status': status, 'error': status == 'failed' ? 'Falhou lá' : '', 'warning': '', 'maybe_charged': false, 'watch_token': 'w', 'request': b['composition'], 'created_at': 5, 'updated_at': 5,
        'songs': [if (status == 'completed') _song(b)],
      };
  Map<String, dynamic> _song(Map<String, dynamic> b) => {
        'id': 'musica-${b['id']}', 'project_id': b['project_id'], 'task_id': b['id'], 'title': (b['composition'] as Map)['title'], 'genre': 'Funk brasileiro', 'lyrics': lyrics, 'has_vocals': true, 'duration_ms': 5000, 'provider': 'ace_step', 'model': 'turbo', 'params': b['composition'], 'format': 'mp3', 'size': 4, 'has_cover': false, 'version': 1, 'created_at': 6,
      };

  Future<void> handle(HttpRequest r) async {
    final path = r.uri.path, key = '${r.method} $path', out = r.response, raw = await utf8.decodeStream(r).catchError((_) => '');
    calls.add(key);
    Future<void> json(Object? v, [int code = 200]) async {
      out.statusCode = code;
      out.headers.contentType = ContentType.json;
      out.write(jsonEncode(v));
      await out.close();
    }

    if (path == '/health') return json({'status': 'ok', 'service': 'sonora-ai', 'version': '1.0.0', 'needs_setup': false, 'allow_registration': false});
    if (path == '/auth/refresh') {
      refreshes++;
      if ((jsonDecode(raw) as Map)['refresh_token'] != refresh) return json({'detail': 'Sessão expirada.'}, 401);
      access = 'a${refreshes + 1}';
      refresh = 'r${refreshes + 1}';
      return json({'access_token': access, 'refresh_token': refresh, 'user': {'name': 'Ana Lima', 'email': 'ana@x.co', 'is_admin': true}});
    }
    if (r.headers.value('authorization') != 'Bearer $access') return json({'detail': 'Sessão expirada.'}, 401);
    if (failWith != null && r.method == 'POST') return json({'detail': 'Recusado'}, failWith!);
    if (path == '/providers') {
      return json([
        {'id': 'ollama', 'category': 'lyrics', 'name': 'Ollama', 'configured': true, 'enabled': true, 'paid': false, 'needs_url': true, 'model': 'qwen', 'capabilities': <String, dynamic>{}},
        {'id': 'ace_step', 'category': 'music', 'name': 'ACE-Step 1.5', 'configured': true, 'enabled': true, 'paid': false, 'needs_url': true, 'model': '', 'capabilities': {'duration': {'min': 10, 'max': 600}, 'max_versions': 4, 'bpm': 'exact', 'quality': ['Rápida', 'Padrão', 'Alta'], 'avoid': null, 'reasons': {'avoid': 'A API do ACE-Step não tem um campo para estilos a evitar.'}}},
        {'id': 'ffmpeg', 'category': 'audio', 'name': 'FFmpeg', 'configured': true, 'enabled': true, 'model': '', 'capabilities': <String, dynamic>{}},
      ]);
    }
    if (path.endsWith('/test')) return json({'ok': true, 'detail': 'Servidor pronto', 'models': ['m'], 'extra': <String, dynamic>{}});
    if (path == '/events') {
      out.headers.contentType = ContentType('text', 'event-stream');
      out.write('retry: 3000\n\n');
      return out.flush();
    }
    if (key == 'POST /generations') {
      final b = jsonDecode(raw) as Map<String, dynamic>;
      tasks['${b['id']}'] ??= b;
      if (dropPosts > 0) {
        dropPosts--;
        final s = await out.detachSocket(writeHeaders: false);
        return s.destroy();
      }
      return json(_task(b), 202);
    }
    if (path == '/generations/estimate') return json({'uses_credits': false, 'text': 'Sem cobrança por música: usa o seu servidor.'});
    if (path == '/generations') return json([for (final b in tasks.values) _task(b)]);
    if (path == '/library') return json([for (final b in tasks.values) if (status == 'completed' && !deleted.contains('musica-${b['id']}')) _song(b)]);
    if (path.endsWith('/audio')) {
      out.contentLength = 4;
      if (truncate) {
        final s = await out.detachSocket();
        s.add([1, 2]);
        await s.flush();
        return s.destroy();
      }
      out.add([1, 2, 3, 4]);
      return out.close();
    }
    if (r.method == 'DELETE') {
      deleted.add(path.split('/').last);
      out.statusCode = 204;
      return out.close();
    }
    if (key == 'GET /projects') return json(projects.values.toList());
    if (r.method == 'PUT' && path.startsWith('/projects/')) {
      final id = path.split('/').last;
      projects[id] = {'id': id, ...jsonDecode(raw) as Map<String, dynamic>};
      return json(projects[id]);
    }
    if (path == '/assistant/chat') return json(chat ?? {'reply': 'Fiz uma versão.', 'draft': draft.toJson()..remove('versions')});
    return json({'detail': 'não existe'}, 404);
  }
}
