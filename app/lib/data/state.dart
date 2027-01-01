import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/util.dart';
import '../services/cover_art.dart';
import '../services/native.dart';
import '../services/player.dart';
import '../services/spectrum.dart';
import 'api.dart';
import 'database.dart';
import 'models.dart';

/// Pastas do aplicativo.
class Paths {
  Paths(this.docs, this.cache) {
    for (final d in ['audio', 'covers', 'spectrum']) {
      Directory('$docs/$d').createSync(recursive: true);
    }
  }
  final String docs, cache;
  String audio(String name) => '$docs/audio/$name';
  String cover(String name) => '$docs/covers/$name';
  String spectrum(String id) => '$docs/spectrum/$id.bin';
  Directory fresh(String name) {
    final d = Directory('$cache/$name');
    if (d.existsSync()) d.deleteSync(recursive: true);
    return d..createSync(recursive: true);
  }
}

/// Guarda as sessões. Nos aparelhos, cifradas com chave do Android Keystore.
abstract class TokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class SecureTokenStore implements TokenStore {
  const SecureTokenStore();
  static const _s = FlutterSecureStorage();
  @override
  Future<String?> read(String key) async {
    try {
      return await _s.read(key: key);
    } on PlatformException {
      // Chave do Keystore perdida (troca de aparelho, por exemplo): basta entrar de novo.
      await _s.deleteAll();
      return null;
    }
  }

  @override
  Future<void> write(String key, String? value) => value == null ? _s.delete(key: key) : _s.write(key: key, value: value);
}

/// O que precisa estar pronto antes da primeira tela.
class Boot {
  const Boot({required this.db, required this.paths, required this.player, required this.tokens, required this.settings, required this.servers, this.session, this.version = '1.0.0'});
  final AppDatabase db;
  final Paths paths;
  final SonoraPlayer player;
  final TokenStore tokens;
  final Map<String, String> settings;
  final List<ServerConfig> servers;
  final Session? session;
  final String version;
}

final bootProvider = Provider<Boot>((ref) => throw UnimplementedError());
final dbProvider = Provider((ref) => ref.watch(bootProvider).db);
final pathsProvider = Provider((ref) => ref.watch(bootProvider).paths);
final playerProvider = Provider((ref) => ref.watch(bootProvider).player);

class Revision extends Notifier<int> {
  @override
  int build() {
    final db = ref.watch(dbProvider)..onChange = () => state++;
    ref.onDispose(() => db.onChange = null);
    return 0;
  }
}

final revisionProvider = NotifierProvider<Revision, int>(Revision.new);

final allSongsProvider = FutureProvider<List<Song>>((ref) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).songs();
});
final songsProvider = Provider<List<Song>>((ref) => [...?ref.watch(allSongsProvider).value?.where((s) => s.deletedAt == null)]);
final trashProvider = Provider<List<Song>>((ref) => [...?ref.watch(allSongsProvider).value?.where((s) => s.deletedAt != null)]);
final projectsProvider = FutureProvider<List<Project>>((ref) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).projects();
});
final projectProvider = FutureProvider.family<Project?, String>((ref, id) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).project(id);
});
final versionsProvider = FutureProvider.family<List<LyricsVersion>, String>((ref, id) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).lyricsVersions(id);
});
final messagesProvider = FutureProvider.family<List<ChatMessage>, String>((ref, id) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).messages(id);
});
final tasksProvider = FutureProvider<List<GenTask>>((ref) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).tasks();
});
final playlistsProvider = FutureProvider<List<Playlist>>((ref) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).playlists();
});
final playlistSongsProvider = FutureProvider.family<List<Song>, String>((ref, id) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).playlistSongs(id);
});
final currentSongProvider = StreamProvider<Song?>((ref) async* {
  final p = ref.watch(playerProvider);
  yield p.current;
  yield* p.currentStream;
});
final playingProvider = StreamProvider<bool>((ref) => ref.watch(playerProvider).player.playingStream);

class SettingsNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => ref.watch(bootProvider).settings;
  Future<void> set(String key, String value) async {
    state = {...state, key: value};
    await ref.read(dbProvider).setSetting(key, value);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, Map<String, String>>(SettingsNotifier.new);

class ServerState {
  const ServerState({this.server, this.session, this.checking = false, this.error, this.needsSetup = false, this.allowRegistration = false,
    this.version = '', this.providers = const [], this.music = const {}});
  final ServerConfig? server;
  final Session? session;
  final bool checking, needsSetup, allowRegistration;
  final String? error;
  final String version;
  final List<ProviderInfo> providers;

  /// Resultado do teste de cada motor musical: id para (pronto, explicação).
  final Map<String, (bool, String)> music;
  bool get online => server != null && error == null && version.isNotEmpty;
  bool get ready => online && session != null;
  Iterable<ProviderInfo> category(String c) => providers.where((p) => p.category == c);

  ServerState copy({Session? Function()? session, bool? checking, String? Function()? error, bool? needsSetup, bool? allowRegistration, String? version,
    List<ProviderInfo>? providers, Map<String, (bool, String)>? music}) => ServerState(server: server, session: session == null ? this.session : session(),
      checking: checking ?? this.checking, error: error == null ? this.error : error(), needsSetup: needsSetup ?? this.needsSetup,
      allowRegistration: allowRegistration ?? this.allowRegistration, version: version ?? this.version, providers: providers ?? this.providers, music: music ?? this.music);
}

final serversProvider = FutureProvider<List<ServerConfig>>((ref) {
  ref.watch(serverProvider.select((s) => s.server));
  return ref.watch(dbProvider).servers();
});

class ServerNotifier extends Notifier<ServerState> {
  Api? api;

  @override
  ServerState build() {
    final boot = ref.watch(bootProvider);
    final server = boot.servers.where((s) => s.isDefault).firstOrNull ?? boot.servers.firstOrNull;
    ref.onDispose(() => api?.close());
    if (server != null) api = _client(server, boot.session);
    return ServerState(server: server, session: boot.session);
  }

  Api _client(ServerConfig s, Session? session) => Api(s, session: session, onSession: (x) async {
        await ref.read(bootProvider).tokens.write('sessao_${s.id}', x?.encode());
        if (state.server?.id == s.id) state = state.copy(session: () => x);
      });

  /// Usa este servidor a partir de agora. [session] vem do assistente, que já entrou na conta.
  Future<void> use(ServerConfig s, {Session? session}) async {
    final boot = ref.read(bootProvider), def = ServerConfig(id: s.id, name: s.name, url: s.url, kind: s.kind, timeoutS: s.timeoutS, isDefault: true);
    await boot.db.saveServer(def);
    if (session != null) await boot.tokens.write('sessao_${s.id}', session.encode());
    final saved = session ?? await _saved(boot, s.id);
    api?.close();
    api = _client(def, saved);
    state = ServerState(server: def, session: saved);
    await refresh();
  }

  static Future<Session?> _saved(Boot boot, String id) async {
    final raw = await boot.tokens.read('sessao_$id');
    return raw == null ? null : Session.decode(raw);
  }

  Future<void> remove(ServerConfig s) async {
    final boot = ref.read(bootProvider);
    await boot.tokens.write('sessao_${s.id}', null);
    await boot.db.deleteServer(s.id);
    final next = (await boot.db.servers()).firstOrNull;
    if (s.id != state.server?.id) return ref.invalidate(serversProvider);
    if (next != null) return use(next);
    api?.close();
    api = null;
    state = const ServerState();
  }

  /// Consulta o servidor e os motores. Não gera nada nem consome créditos.
  Future<void> refresh() async {
    final a = api;
    if (a == null) return;
    state = state.copy(checking: true);
    try {
      final h = await a.health();
      if (!identical(a, api)) return;
      state = state.copy(error: () => null, needsSetup: h['needs_setup'] == true, allowRegistration: h['allow_registration'] == true, version: '${h['version']}');
      if (a.session != null) {
        final list = await a.providers();
        if (!identical(a, api)) return;
        state = state.copy(providers: list);
        final checks = <String, (bool, String)>{};
        await Future.wait([
          for (final p in list.where((p) => p.category == 'music' && p.ready))
            a.testProvider(p.id).then((r) => checks[p.id] = (r['ok'] == true, '${r['detail']}')).catchError((Object e) => checks[p.id] = (false, '$e')),
        ]);
        if (!identical(a, api)) return;
        state = state.copy(music: checks);
      }
    } on ApiError catch (e) {
      // Sessão vencida não é falta de conexão: a tela já pede para entrar de novo.
      if (identical(a, api) && e.status != 401) state = state.copy(error: () => e.message);
    } finally {
      if (identical(a, api)) state = state.copy(checking: false);
    }
  }

  void replaceProvider(ProviderInfo p) => state = state.copy(providers: [for (final x in state.providers) x.id == p.id ? p : x]);
}

final serverProvider = NotifierProvider<ServerNotifier, ServerState>(ServerNotifier.new);

/// Provedor escolhido em cada categoria: o preferido, se estiver pronto; senão, o primeiro pronto.
final chosenProvider = Provider.family<ProviderInfo?, String>((ref, category) {
  final wanted = ref.watch(settingsProvider)['provider_$category'];
  final s = ref.watch(serverProvider);
  if (!s.ready) return null;
  final ready = s.category(category).where((p) => p.ready && (category != 'lyrics' || p.model.isNotEmpty)).toList();
  return ready.where((p) => p.id == wanted).firstOrNull ?? ready.firstOrNull;
});

/// Por que não dá para gerar música agora. Nulo quando está tudo pronto.
final musicProblemProvider = Provider<String?>((ref) {
  final s = ref.watch(serverProvider);
  if (s.server == null) return 'Conecte um servidor para gerar músicas. Letras e projetos já funcionam no aparelho.';
  if (s.error != null) return s.error;
  if (s.version.isEmpty) return s.checking ? null : 'O servidor ainda não foi verificado.';
  if (s.session == null) return 'Entre na sua conta do servidor para gerar músicas.';
  final p = ref.watch(chosenProvider('music'));
  if (p == null) return s.providers.isEmpty && s.checking ? null : 'Nenhum motor musical está configurado no servidor.';
  final check = s.music[p.id];
  return check != null && !check.$1 ? check.$2 : null;
});

/// Itens em andamento: downloads (0 a 1) por música e conversas esperando resposta.
class Progress extends Notifier<Map<String, double>> {
  @override
  Map<String, double> build() => {};
  void put(String id, double v) => state = {...state, id: v};
  void done(String id) => state = {...state}..remove(id);
}

final progressProvider = NotifierProvider<Progress, Map<String, double>>(Progress.new);

/// Aviso curto para a tela que estiver aberta.
class Notices extends Notifier<({int n, String text, String? songId})?> {
  @override
  ({int n, String text, String? songId})? build() => null;
  void show(String text, {String? songId}) => state = (n: (state?.n ?? 0) + 1, text: text, songId: songId);
}

final noticesProvider = NotifierProvider<Notices, ({int n, String text, String? songId})?>(Notices.new);

/// Regras do estúdio: geração, conversa, biblioteca, arquivos e sincronização.
class Studio {
  Studio(this.ref);
  final Ref ref;

  AppDatabase get db => ref.read(dbProvider);
  Paths get paths => ref.read(pathsProvider);
  Api? get api => ref.read(serverProvider.notifier).api;
  Map<String, String> get settings => ref.read(settingsProvider);
  Future<void> _lock = Future.value();
  CancelToken? _events;
  Timer? _retry;
  var _running = false;

  /// Executa um de cada vez: evento e consulta podem trazer a mesma tarefa ao mesmo tempo.
  Future<T> _serial<T>(Future<T> Function() job) {
    final done = Completer<T>();
    _lock = _lock.then((_) => job()).then(done.complete, onError: done.completeError);
    return done.future;
  }

  // --- ciclo do aplicativo ---
  Future<void> resume() async {
    if (_running) return;
    _running = true;
    await ref.read(serverProvider.notifier).refresh();
    await connect();
  }

  void pause() {
    _running = false;
    _retry?.cancel();
    _events?.cancel();
    _events = null;
  }

  /// Atualiza tudo e passa a receber os avisos do servidor.
  Future<void> connect() async {
    _retry?.cancel();
    _events?.cancel();
    _events = null;
    if (!_running) return;
    final a = api;
    if (a?.session == null) return;
    try {
      await syncTasks();
      _listen(a!);
      await syncLibrary();
      if (settings['sync_projects'] != 'off') await syncProjects();
    } on ApiError catch (e) {
      if (e.offline) _reconnect();
    }
  }

  void _reconnect() {
    _retry?.cancel();
    if (!_running) return;
    _retry = Timer(const Duration(seconds: 8), () async {
      await ref.read(serverProvider.notifier).refresh();
      if (ref.read(serverProvider).error != null) return _reconnect();
      await connect();
    });
  }

  void _listen(Api a) {
    final token = _events = CancelToken();
    a.events(token).listen((j) => applyTask(j), onError: (_) {
      if (identical(token, _events)) _reconnect();
    }, onDone: () {
      if (identical(token, _events)) _reconnect();
    }, cancelOnError: true);
  }

  // --- geração ---
  Future<GenTask> submit(String projectId, Composition c, ProviderInfo provider) async {
    final task = GenTask(id: newId(), projectId: projectId, serverId: ref.read(serverProvider).server!.id, provider: provider.id, status: 'sending', request: c, createdAt: nowMs());
    await db.saveTask(task);
    await db.saveDraft(projectId, c);
    await db.addLyricsVersion(projectId, 'Aprovada para gerar', c.lyrics);
    await db.addMessage(projectId, 'task', '', taskId: task.id);
    unawaited(_quiet(() => Native.askNotifications()));
    await _send(task);
    return await db.task(task.id) ?? task;
  }

  Future<void> _send(GenTask t) async {
    final a = api;
    if (a?.session == null) return;
    try {
      final j = await a!.generate(t.id, t.projectId, t.provider, t.request);
      await applyTask(j);
      await _quiet(() => Native.watchTask(t.id, '${a.server.url}/watch/${j['watch_token']}', t.request.title));
    } on ApiError catch (e) {
      // Sem resposta, o pedido pode ter chegado. Fica como "enviando" e é conferido na próxima conexão.
      if (e.offline || (e.status ?? 0) >= 500) return _reconnect();
      await db.updateTask(t.id, {'status': 'failed', 'error': e.message});
    }
  }

  Future<void> syncTasks() async {
    final a = api;
    if (a?.session == null) return;
    final remote = {for (final j in await a!.tasks()) j['id'] as String: j};
    for (final j in remote.values) {
      await applyTask(j);
    }
    for (final t in (await db.tasks()).where((t) => t.active && t.serverId == a.server.id && !remote.containsKey(t.id))) {
      if (t.status == 'sending' && nowMs() - t.createdAt < 10 * 60 * 1000) {
        await _send(t);
      } else {
        await db.updateTask(t.id, {'status': 'failed', 'error': t.status == 'sending' ? 'O pedido não chegou ao servidor. Nada foi cobrado.' : 'O servidor não tem mais esta tarefa.'});
      }
    }
  }

  Future<void> applyTask(Map<String, dynamic> j) => _serial(() async {
        final id = j['id'] as String, a = api;
        if (a == null) return;
        final old = await db.task(id);
        final t = GenTask(id: id, projectId: j['project_id'] as String, serverId: a.server.id, provider: j['provider'] as String, status: j['status'] as String,
            error: j['error'] as String, warning: j['warning'] as String, maybeCharged: j['maybe_charged'] == true,
            request: Composition.fromJson(j['request'] as Map<String, dynamic>), watchToken: j['watch_token'] as String, createdAt: old?.createdAt ?? j['created_at'] as int);
        final songs = (j['songs'] as List).cast<Map<String, dynamic>>();
        for (final s in songs) {
          await _import(s, a.server.id);
        }
        if (old == null || old.status != t.status || old.error != t.error || old.watchToken != t.watchToken) await db.saveTask(t);
        if (old != null && old.active && !t.active) {
          unawaited(_quiet(() => Native.unwatchTask(id)));
          final name = t.request.title.isEmpty ? 'Sua música' : '"${t.request.title}"';
          if (t.status == 'completed') ref.read(noticesProvider.notifier).show('$name está pronta', songId: songs.firstOrNull?['id'] as String?);
          if (t.status == 'failed') ref.read(noticesProvider.notifier).show('$name não pôde ser gerada');
        }
      });

  Future<void> cancelTask(GenTask t) async {
    if (t.status == 'sending') return db.updateTask(t.id, {'status': 'cancelled'});
    await applyTask(await api!.cancel(t.id));
  }

  // --- conversa ---
  Future<void> send(String projectId, String text) async {
    final progress = ref.read(progressProvider.notifier), key = 'chat_$projectId';
    if (ref.read(progressProvider).containsKey(key)) return;
    progress.put(key, 0);
    try {
      await db.clearErrors(projectId);
      if (text.isNotEmpty) await db.addMessage(projectId, 'user', text);
      final provider = ref.read(chosenProvider('lyrics')), a = api;
      if (provider == null || a == null) throw const ApiError('O assistente ainda não está configurado.');
      final project = await db.project(projectId);
      final history = [
        for (final m in await db.messages(projectId))
          if (m.role == 'user' || m.role == 'assistant') {'role': m.role, 'content': m.content.length > 8000 ? m.content.substring(0, 8000) : m.content},
      ];
      final before = project?.draft ?? const Composition();
      final r = await a.chat(provider.id, history.length > 40 ? history.sublist(history.length - 40) : history, before);
      final draft = r['draft'] == null ? null : Composition.fromJson({...r['draft'] as Map<String, dynamic>, 'versions': before.versions});
      if (draft != null) {
        await db.saveDraft(projectId, draft);
        if (draft.lyrics != before.lyrics) await db.addLyricsVersion(projectId, text.isEmpty ? 'Assistente' : _short(text), draft.lyrics);
      }
      await db.addMessage(projectId, 'assistant', r['reply'] as String, draft: draft);
    } on ApiError catch (e) {
      await db.addMessage(projectId, 'error', e.message);
    } finally {
      progress.done(key);
    }
  }

  static String _short(String s) => s.length > 40 ? '${s.substring(0, 40)}…' : s;

  // --- biblioteca ---
  Set<String> get _pendingDeletes => {...jsonDecode(settings['pending_deletes'] ?? '[]') as List}.cast<String>();
  Future<void> _setPending(Set<String> v) => ref.read(settingsProvider.notifier).set('pending_deletes', jsonEncode([...v]));

  Future<void> syncLibrary() async {
    final a = api;
    if (a?.session == null) return;
    for (final id in _pendingDeletes) {
      try {
        await a!.deleteSong(id);
      } on ApiError catch (e) {
        if (e.status != 404) continue;
      }
      await _setPending(_pendingDeletes..remove(id));
    }
    for (final j in await a!.library()) {
      await _serial(() => _import(j, a.server.id));
    }
    if (settings['auto_download'] != 'off') {
      for (final s in (await db.songs()).where((s) => !s.offline && s.deletedAt == null && s.serverId == a.server.id && s.playedAt == null)) {
        await download(s).catchError((_) => s);
      }
    }
  }

  Future<void> _import(Map<String, dynamic> j, String serverId) async {
    final id = j['id'] as String;
    final known = await db.song(id);
    if (known != null) {
      // Música restaurada de backup em outro aparelho: passa a apontar para este servidor.
      if (known.serverId != serverId) await db.updateSong(id, {'server_id': serverId});
      return;
    }
    if (_pendingDeletes.contains(id)) return;
    final cover = '$id.png';
    await File(paths.cover(cover)).writeAsBytes(await renderCover(coverSeed(id)));
    final song = Song(id: id, title: j['title'] as String, projectId: j['project_id'] as String, taskId: j['task_id'] as String, genre: j['genre'] as String,
        lyrics: j['lyrics'] as String, hasVocals: j['has_vocals'] == true, durationMs: j['duration_ms'] as int, provider: j['provider'] as String,
        model: j['model'] as String, params: Composition.fromJson(j['params'] as Map<String, dynamic>), cover: cover, format: j['format'] as String,
        size: j['size'] as int, version: j['version'] as int, serverId: serverId, createdAt: j['created_at'] as int);
    await db.insertSong(song);
    if (settings['auto_download'] != 'off') unawaited(download(song).then((_) {}, onError: (_) {}));
  }

  final _downloads = <String, Future<Song>>{};

  /// Garante o arquivo no aparelho e devolve a música atualizada.
  Future<Song> download(Song s) => _downloads[s.id] ??= _download(s).whenComplete(() {
        // Sem devolver o Future removido: o whenComplete esperaria por si mesmo para sempre.
        _downloads.remove(s.id);
      });
  Future<Song> _download(Song s) async {
    final now = await db.song(s.id) ?? s;
    if (now.offline && File(paths.audio(now.file!)).existsSync()) return now;
    final a = api;
    if (a?.session == null || a!.server.id != s.serverId) throw const ApiError('Esta música está em outro servidor. Conecte-se a ele para baixar.');
    final progress = ref.read(progressProvider.notifier), file = '${s.id}.${s.format}';
    progress.put(s.id, 0);
    try {
      var shown = 0.0;
      await a.downloadAudio(s.id, paths.audio(file), onProgress: (p) {
        if (p - shown >= 0.05 || p == 1) progress.put(s.id, shown = p);
      });
      await db.updateSong(s.id, {'file': file, 'size': File(paths.audio(file)).lengthSync()});
      unawaited(spectrum(s.id, file));
      return (await db.song(s.id))!;
    } finally {
      progress.done(s.id);
    }
  }

  Future<Spectrum?> spectrum(String id, String file) async {
    final out = paths.spectrum(id);
    if (!File(out).existsSync()) await _quiet(() => Native.analyze(paths.audio(file), out));
    return Spectrum.read(out);
  }

  Future<void> play(List<Song> list, {int index = 0, bool shuffle = false}) async {
    final wanted = await download(list[index]);
    await ref.read(playerProvider).playSongs([for (final s in list) s.id == wanted.id ? wanted : s], index: index, shuffle: shuffle);
  }

  Future<void> rename(Song s, String title) async {
    await db.updateSong(s.id, {'title': title});
    if (s.serverId == api?.server.id) unawaited(_quiet(() => api!.renameSong(s.id, title)));
  }

  Future<void> trash(Song s) async {
    await ref.read(playerProvider).removeSong(s.id);
    await db.updateSong(s.id, {'deleted_at': nowMs()});
  }

  Future<void> untrash(Song s) => db.updateSong(s.id, {'deleted_at': null});

  /// Apaga de vez, no aparelho e no servidor.
  Future<void> erase(Song s) async {
    await ref.read(playerProvider).removeSong(s.id);
    if (s.serverId.isNotEmpty) await _setPending(_pendingDeletes..add(s.id));
    await db.removeSong(s.id);
    _deleteFiles([if (s.file != null) paths.audio(s.file!), if (s.cover != null) paths.cover(s.cover!), paths.spectrum(s.id)]);
    if (s.serverId.isNotEmpty && s.serverId == api?.server.id && api?.session != null) {
      try {
        await api!.deleteSong(s.id);
        await _setPending(_pendingDeletes..remove(s.id));
      } on ApiError {/* tenta de novo na próxima conexão */}
    }
  }

  /// Esvazia da lixeira o que está lá há mais de 30 dias.
  Future<void> expireTrash() async {
    final limit = nowMs() - const Duration(days: 30).inMilliseconds;
    for (final s in (await db.songs()).where((s) => (s.deletedAt ?? limit) < limit)) {
      await erase(s);
    }
  }

  /// Libera espaço e mantém a música na biblioteca, disponível no servidor.
  Future<void> removeDownload(Song s) async {
    await ref.read(playerProvider).removeSong(s.id);
    await db.updateSong(s.id, {'file': null, 'played_at': s.playedAt ?? nowMs()});
    _deleteFiles([paths.audio(s.file!)]);
  }

  Future<Song> importAudio(String path, String name) async {
    final dot = name.lastIndexOf('.'), id = newId();
    final ext = dot > 0 ? name.substring(dot + 1).toLowerCase() : 'mp3';
    if (!RegExp(r'^\w{1,5}$').hasMatch(ext)) throw const ApiError('Este formato de áudio não é aceito.');
    final file = '$id.$ext', cover = '$id.png';
    await File(path).copy(paths.audio(file));
    File(path).deleteSync();
    final ms = await _quiet(() => Native.analyze(paths.audio(file), paths.spectrum(id))) ?? 0;
    if (ms <= 0) {
      _deleteFiles([paths.audio(file)]);
      throw const ApiError('Não consegui ler este arquivo de áudio.');
    }
    await File(paths.cover(cover)).writeAsBytes(await renderCover(coverSeed(id)));
    final song = Song(id: id, title: dot > 0 ? name.substring(0, dot) : name, durationMs: ms, file: file, cover: cover, format: ext, size: File(paths.audio(file)).lengthSync(), imported: true, createdAt: nowMs());
    await db.insertSong(song);
    return song;
  }

  Future<void> setCover(Song s, List<int> bytes, String ext) async {
    final name = '${s.id}-${nowMs()}.$ext';
    await File(paths.cover(name)).writeAsBytes(bytes);
    await db.updateSong(s.id, {'cover': name});
    if (s.cover != null) _deleteFiles([paths.cover(s.cover!)]);
  }

  // --- exportação ---
  /// Formatos possíveis agora. Conversão depende do servidor onde a música está.
  List<String> exportFormats(Song s) {
    final connected = s.serverId.isNotEmpty && s.serverId == api?.server.id && ref.read(serverProvider).ready;
    final converts = ref.read(serverProvider).category('audio').any((p) => p.ready);
    return connected && converts ? const ['mp3', 'wav', 'aac'] : const ['original'];
  }

  Future<({String path, String name, String mime})> export(Song s, String format) async {
    final dir = paths.fresh('exportar').path;
    if (format == 'original') {
      final local = await download(s), name = safeFileName(s.title, s.format);
      await File(paths.audio(local.file!)).copy('$dir/$name');
      return (path: '$dir/$name', name: name, mime: _mime(s.format));
    }
    final a = api!;
    await a.renameSong(s.id, s.title);
    if (s.cover != null && format != 'wav' && settings['cover_sent_${s.id}'] != s.cover) {
      await a.uploadCover(s.id, paths.cover(s.cover!));
      await ref.read(settingsProvider.notifier).set('cover_sent_${s.id}', s.cover!);
    }
    final name = safeFileName(s.title, format == 'aac' ? 'm4a' : format);
    await a.export(s.id, format, '$dir/$name');
    return (path: '$dir/$name', name: name, mime: _mime(format));
  }

  Future<({String path, String name, String mime})> exportText(String title, String content, String ext) async {
    final name = safeFileName(title, ext), path = '${paths.fresh('exportar').path}/$name';
    await File(path).writeAsString(content);
    return (path: path, name: name, mime: ext == 'txt' ? 'text/plain' : 'application/octet-stream');
  }

  static String _mime(String f) => const {'mp3': 'audio/mpeg', 'wav': 'audio/wav', 'aac': 'audio/mp4', 'm4a': 'audio/mp4', 'flac': 'audio/flac', 'ogg': 'audio/ogg', 'opus': 'audio/ogg'}[f] ?? 'audio/*';

  // --- projetos ---
  Future<void> syncProjects() async {
    final a = api;
    if (a?.session == null) return;
    final remote = {for (final j in await a!.projects(-1)) j['id'] as String: j};
    final local = {for (final j in await db.projectsForSync()) j['id'] as String: j};
    for (final j in remote.values) {
      final mine = local[j['id']];
      if (mine == null ? j['deleted'] != true : (j['updated_at'] as int) > (mine['updated_at'] as int)) await db.applyRemoteProject(j);
    }
    for (final j in local.values) {
      final theirs = remote[j['id']];
      if (theirs == null ? j['deleted'] != true : (j['updated_at'] as int) > (theirs['updated_at'] as int)) {
        await _quiet(() => a.pushProject(j['id'] as String, {...j}..remove('id')));
      }
    }
  }

  // --- backup ---
  Future<String> backup({required bool audio}) async {
    final data = File('${paths.docs}/dados.json');
    await data.writeAsString(await db.dump());
    final d = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final out = '${paths.fresh('backup').path}/Sonora-backup-${d.year}-${two(d.month)}-${two(d.day)}.zip';
    try {
      await Native.zip(paths.docs, ['dados.json', 'covers', if (audio) 'audio'], out);
    } finally {
      data.deleteSync();
    }
    return out;
  }

  Future<int> restore(String path) async {
    final dir = paths.fresh('restaurar');
    try {
      await Native.unzip(path, dir.path);
      final data = File('${dir.path}/dados.json');
      if (!data.existsSync()) throw const FormatException('Este arquivo não é um backup do Sonora AI.');
      final n = await db.restore(await data.readAsString());
      for (final kind in ['audio', 'covers']) {
        final from = Directory('${dir.path}/$kind');
        if (!from.existsSync()) continue;
        for (final f in from.listSync().whereType<File>()) {
          final to = '${paths.docs}/$kind/${f.uri.pathSegments.last}';
          if (!File(to).existsSync()) f.copySync(to);
        }
      }
      for (final s in await db.songs()) {
        if (s.file != null && !File(paths.audio(s.file!)).existsSync()) await db.updateSong(s.id, {'file': null});
        if (s.cover == null || !File(paths.cover(s.cover!)).existsSync()) await setCover(s, await renderCover(coverSeed(s.id)), 'png');
      }
      return n;
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  Map<String, int> usage() {
    int size(String d) => Directory(d).existsSync() ? Directory(d).listSync(recursive: true).whereType<File>().fold(0, (n, f) => n + f.lengthSync()) : 0;
    return {'Músicas': size('${paths.docs}/audio'), 'Capas': size('${paths.docs}/covers') + size('${paths.docs}/spectrum'), 'Temporários': size(paths.cache)};
  }

  void clearCache() {
    for (final e in Directory(paths.cache).listSync()) {
      try {
        e.deleteSync(recursive: true);
      } on FileSystemException {/* arquivo em uso pelo sistema */}
    }
  }

  static void _deleteFiles(List<String> files) {
    for (final f in files) {
      if (File(f).existsSync()) File(f).deleteSync();
    }
  }

  static Future<T?> _quiet<T>(Future<T> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return null;
    }
  }
}

final studioProvider = Provider(Studio.new);
