import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/composer.dart';
import '../ai/downloader.dart';
import '../ai/engines.dart';
import '../ai/models.dart';
import '../core/catalog.dart';
import '../core/util.dart';
import '../services/cover_art.dart';
import '../services/id3.dart';
import '../services/native.dart';
import '../services/player.dart';
import 'database.dart';
import 'models.dart';

class Paths {
  Paths(this.docs, this.cache) {
    for (final d in ['audio', 'covers', 'models']) {
      Directory('$docs/$d').createSync(recursive: true);
    }
  }
  final String docs, cache;
  String audio(String name) => '$docs/audio/$name';
  String cover(String name) => '$docs/covers/$name';
  Directory get models => Directory('$docs/models');
  Directory fresh(String name) {
    final d = Directory('$cache/$name');
    if (d.existsSync()) d.deleteSync(recursive: true);
    return d..createSync(recursive: true);
  }
}

class Boot {
  const Boot({required this.db, required this.paths, required this.player, required this.settings, required this.device, required this.downloader, this.version = '2.0.0'});
  final AppDatabase db;
  final Paths paths;
  final SonoraPlayer player;
  final Map<String, String> settings;
  final Device device;
  final Downloader downloader;
  final String version;
}

final bootProvider = Provider<Boot>((ref) => throw UnimplementedError());
final dbProvider = Provider((ref) => ref.watch(bootProvider).db);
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
final songsProvider = FutureProvider<List<Song>>((ref) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).songs();
});
final projectsProvider = FutureProvider<List<Project>>((ref) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).projects();
});
final messagesProvider = FutureProvider.family<List<ChatMessage>, String>((ref, id) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).messages(id);
});
final tasksProvider = FutureProvider<List<GenTask>>((ref) {
  ref.watch(revisionProvider);
  return ref.watch(dbProvider).tasks();
});
final currentSongProvider = StreamProvider<Song?>((ref) async* {
  final p = ref.watch(playerProvider);
  yield p.current;
  yield* p.currentStream;
});
final playingProvider = StreamProvider<bool>((ref) => ref.watch(playerProvider).player.playingStream);
final positionProvider = StreamProvider<Duration>((ref) => ref.watch(playerProvider).player.positionStream);

class SettingsNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => ref.watch(bootProvider).settings;
  Future<void> set(String key, String value) async {
    state = {...state, key: value};
    await ref.read(dbProvider).setSetting(key, value);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, Map<String, String>>(SettingsNotifier.new);

/// Conversa aberta. Nulo: música nova, ainda sem nenhuma mensagem.
class OpenProject extends Notifier<String?> {
  @override
  String? build() => null;
  void open(String? id) => state = id;
}

final openProjectProvider = NotifierProvider<OpenProject, String?>(OpenProject.new);

/// O que está acontecendo agora.
class Work {
  const Work({this.queue = const [], this.got = const {}, this.verifying = false, this.downloadError, this.composing, this.partial = '', this.generating, this.progress = const Progress(0, 'Preparando'), this.startedAt = 0});
  final List<String> queue; // modelos sendo baixados, na ordem
  final Map<String, int> got; // bytes por arquivo
  final bool verifying;
  final String? downloadError;
  final String? composing; // conversa esperando a letra
  final String partial;
  final String? generating; // geração em andamento
  final Progress progress;
  final int startedAt;
  bool get downloading => queue.isNotEmpty;
  Work copy({List<String>? queue, Map<String, int>? got, bool? verifying, String? Function()? downloadError, String? Function()? composing, String? partial, String? Function()? generating, Progress? progress, int? startedAt}) => Work(
      queue: queue ?? this.queue, got: got ?? this.got, verifying: verifying ?? this.verifying, downloadError: downloadError == null ? this.downloadError : downloadError(), composing: composing == null ? this.composing : composing(),
      partial: partial ?? this.partial, generating: generating == null ? this.generating : generating(), progress: progress ?? this.progress, startedAt: startedAt ?? this.startedAt);
}

class Studio extends Notifier<Work> {
  final music = MusicEngine(), lyrics = LyricEngine();
  var _lastNotice = 0;

  @override
  Work build() {
    ref.onDispose(() {
      music.cancel();
      lyrics.stop();
    });
    return const Work();
  }

  Boot get _boot => ref.read(bootProvider);
  AppDatabase get db => _boot.db;
  Paths get paths => _boot.paths;
  Device get device => _boot.device;
  Downloader get downloader => _boot.downloader;

  /// O modelo em uso: o escolhido pela pessoa, ou o melhor entre os baixados.
  AiModel? active(ModelKind kind) {
    final chosen = modelById(ref.read(settingsProvider)['model_${kind.name}']);
    if (chosen != null && chosen.kind == kind && downloader.ready(chosen)) return chosen;
    final ready = aiModels.where((m) => m.kind == kind && downloader.ready(m)).toList()..sort((a, b) => device.fit(a) == device.fit(b) ? b.quality - a.quality : device.fit(a).index - device.fit(b).index);
    return ready.firstOrNull;
  }

  // --- trabalho em segundo plano ---
  void _notify() {
    final w = state;
    String title, text;
    int? percent;
    if (w.generating != null) {
      (title, text, percent) = ('Criando sua música', w.progress.label, (w.progress.fraction * 100).round());
    } else if (w.downloading) {
      final models = [for (final id in w.queue) modelById(id)!], files = {for (final m in models) for (final f in m.files) f.name: f}.values, total = files.fold(0, (n, f) => n + f.size);
      final done = files.fold(0, (n, f) => n + (downloader.has(f) ? f.size : w.got[f.name] ?? 0));
      (title, text, percent) = ('Baixando modelos de IA', w.verifying ? 'Conferindo o arquivo' : '${formatBytes(done)} de ${formatBytes(total)}', total == 0 ? null : done * 100 ~/ total);
    } else if (w.composing != null) {
      (title, text, percent) = ('Escrevendo a letra', 'Isso leva alguns segundos', null);
    } else {
      _lastNotice = 0;
      unawaited(_quiet(Native.idle));
      return;
    }
    if (nowMs() - _lastNotice < 900) return;
    _lastNotice = nowMs();
    unawaited(_quiet(() => Native.working(title, text, percent)));
  }

  void _set(Work w) {
    state = w;
    _notify();
  }

  static Future<void> _quiet(Future<void> Function() f) async {
    try {
      await f();
    } catch (_) {/* o aviso é um extra: não impede o trabalho */}
  }

  // --- modelos ---
  Future<void> download(List<AiModel> models) async {
    final add = [for (final m in models) if (!state.queue.contains(m.id) && !downloader.ready(m)) m.id];
    final running = state.downloading;
    _set(state.copy(queue: [...state.queue, ...add], downloadError: () => null));
    if (running || state.queue.isEmpty) return;
    unawaited(_quiet(() async => Native.askNotifications()));
    try {
      while (state.queue.isNotEmpty) {
        final m = modelById(state.queue.first)!;
        for (final f in m.files) {
          if (downloader.has(f)) continue;
          var shown = 0;
          await downloader.fetch(f, onBytes: (n) {
            if (n - shown < 400000 && n != f.size) return;
            shown = n;
            _set(state.copy(got: {...state.got, f.name: n}, verifying: false));
          }, onVerify: () => _set(state.copy(verifying: true)));
          _set(state.copy(verifying: false));
        }
        _set(state.copy(queue: state.queue.skip(1).toList()));
      }
      unawaited(_quiet(() => Native.finished('Modelos prontos', 'Já dá para criar músicas sem internet.')));
    } on Cancelled {
      _set(state.copy(queue: [], verifying: false));
    } on AiError catch (e) {
      _set(state.copy(queue: [], verifying: false, downloadError: () => e.message));
    }
  }

  /// Baixa o modelo que faltou para uma conversa e, quando é o de letras, já atende o pedido que ficou esperando.
  Future<void> downloadFor(String id, ModelKind kind) async {
    final m = device.best(kind);
    if (m == null) return;
    await download([m]);
    while (state.queue.contains(m.id)) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!ref.mounted) return;
    }
    final waiting = (await db.messages(id)).lastOrNull;
    if (kind == ModelKind.lyrics && active(kind) != null && waiting?.role == 'model') await retry(id);
  }

  void pauseDownload() => downloader.pause();

  Future<void> deleteModel(AiModel m) async {
    if (m.kind == ModelKind.lyrics) await lyrics.stop();
    downloader.delete(m);
    state = state.copy(got: {...state.got}..removeWhere((k, _) => m.files.any((f) => f.name == k && !downloader.has(f))));
  }

  // --- conversa ---
  /// Recebe o que a pessoa escreveu e decide o que fazer.
  Future<void> send(String text) async {
    text = text.trim();
    if (text.isEmpty || state.composing != null) return;
    var id = ref.read(openProjectProvider);
    if (id == null) {
      final first = text.split('\n').first.trim();
      id = await db.createProject(first.length > 48 ? '${first.substring(0, 48)}…' : first);
      ref.read(openProjectProvider.notifier).open(id);
    }
    await db.clearErrors(id);
    await db.addMessage(id, 'user', text);
    await _answer(id, text);
  }

  /// Tenta de novo a última mensagem, depois de um erro.
  Future<void> retry(String id) async {
    final last = (await db.messages(id)).where((m) => m.role == 'user').lastOrNull;
    if (last == null || state.composing != null) return;
    await db.clearErrors(id);
    await _answer(id, last.content);
  }

  Future<void> _answer(String id, String text) async {
    final current = (await db.project(id))?.draft ?? const Draft(), has = current.lyrics.isNotEmpty || current.instrumental, r = understand(text, hasDraft: has);
    Future<void> say(String s, {Draft? draft}) async {
      if (draft != null) await db.saveDraft(id, draft);
      await db.addMessage(id, 'assistant', s, draft: draft);
    }

    if (asksToImitate(r.instruction)) return say('Não imito a voz de artistas ou de outras pessoas. Posso fazer com voz masculina, feminina ou em dueto. Como prefere?');
    if (r.approved) return generate(id, current);
    final settings = {if (r.genre != null) ...{'genre': r.genre, 'bpm': null}, if (r.voice != null) 'voice': r.voice, if (r.durationS != null) 'duration_s': r.durationS};
    if (r.lyrics.isNotEmpty) {
      final lyrics = cleanLyrics(r.lyrics), base = current.withFields(settings);
      final d = base.withFields({'lyrics': lyrics, 'title': titleFrom(lyrics), 'genre': base.genre.isEmpty ? defaultGenre : base.genre, 'voice': base.voice.isEmpty || base.instrumental ? 'Masculina' : base.voice, 'seed': null});
      return say(r.genre == null && current.genre.isEmpty ? 'Recebi sua letra. Escolha o estilo e a voz, e é só gerar.' : 'Recebi sua letra. Está tudo pronto para gerar.', draft: d);
    }
    if (r.onlySettings || (!has && r.voice == noVoice)) {
      final d = current.withFields({...settings, if (!has) ...{'genre': r.genre ?? defaultGenre, 'title': '${r.genre ?? defaultGenre} instrumental', 'lyrics': ''}});
      return say(has ? 'Mudei. Confira e toque em gerar.' : 'Um instrumental de ${d.genre}. Toque em gerar quando quiser.', draft: d);
    }
    final model = active(ModelKind.lyrics);
    if (model == null) {
      return db.addMessage(id, 'model', ModelKind.lyrics.name);
    }
    if (state.generating != null) return say('Estou criando uma música agora, e o celular não dá conta das duas coisas. Peça de novo quando ela terminar.');
    await _compose(id, text, current.withFields(settings), has, model, say);
  }

  Future<void> _compose(String id, String text, Draft base, bool revising, AiModel model, Future<void> Function(String, {Draft? draft}) say) async {
    _set(state.copy(composing: () => id, partial: ''));
    try {
      Draft? made;
      for (var attempt = 0; attempt < 2 && made == null; attempt++) {
        final out = await lyrics.write(device: device, model: downloader.file(model.main), work: paths.fresh('letras'), messages: composeMessages(text, current: revising ? base : null), onText: (t) {
          if (t.length - state.partial.length > 12 || t.endsWith('\n')) state = state.copy(partial: t);
        });
        made = parseSong(out, base);
      }
      if (made == null) throw const AiError('A letra não saiu direito desta vez. Tente de novo ou conte a ideia com mais detalhes.');
      await say(revising ? 'Mudei a letra. O que achou?' : 'Escrevi esta. Quer mudar algo ou posso gerar a música?', draft: made.withFields({'seed': null}));
    } on Cancelled {
      await say('Parei de escrever.');
    } on AiError catch (e) {
      await db.addMessage(id, 'error', e.message);
    } catch (e) {
      await db.addMessage(id, 'error', 'Não consegui escrever a letra. Tente de novo.');
    } finally {
      _set(state.copy(composing: () => null, partial: ''));
    }
  }

  void cancelCompose() => lyrics.cancel();
  Future<void> editDraft(String id, Map<String, dynamic> changes) async => db.updateLastDraft(id, ((await db.project(id))?.draft ?? const Draft()).withFields(changes));

  // --- geração ---
  /// Previsão para este celular. Depois da primeira música, usa a velocidade medida nele.
  int estimateSeconds(Draft d) => (_predicted(durationOf(d)) * (double.tryParse(ref.read(settingsProvider)['speed'] ?? '') ?? 1.6)).round();
  bool get calibrated => ref.read(settingsProvider)['speed'] != null;

  /// Segundos em 4 núcleos ARM de servidor, medidos com o modelo Leve.
  static double _predicted(int secs) => 28 + secs * 5.1;

  Future<void> generate(String id, Draft d) async {
    final model = active(ModelKind.music);
    if (model == null) {
      await db.clearErrors(id);
      await db.addMessage(id, 'model', ModelKind.music.name);
      return;
    }
    if (state.generating != null) {
      await db.addMessage(id, 'assistant', 'Já estou criando uma música. Faço uma de cada vez: esta pode ir em seguida.');
      return;
    }
    final seed = Random().nextInt(1 << 31), task = GenTask(id: newId(), projectId: id, status: 'generating', request: d.withFields({'seed': seed}), createdAt: nowMs());
    _set(state.copy(generating: () => task.id, progress: const Progress(0, 'Preparando'), startedAt: nowMs()));
    await db.saveTask(task);
    await db.addMessage(id, 'task', '', taskId: task.id);
    unawaited(_quiet(() async => Native.askNotifications()));
    try {
      await lyrics.stop(); // a memória do celular fica toda para a música
      final work = paths.fresh('musica');
      final file = await music.generate(device: device, models: paths.models, work: work, request: engineRequest(d, model: model.main.name, seed: seed), onProgress: (p) => _set(state.copy(progress: p)));
      final took = (nowMs() - state.startedAt) / 1000, secs = durationOf(d), cover = '${task.id}.png', audio = '${task.id}.mp3';
      if (model.quality < 4) await ref.read(settingsProvider.notifier).set('speed', (took / _predicted(secs)).toStringAsFixed(3));
      final png = await renderCover(coverSeed(task.id), size: 800);
      await File(paths.cover(cover)).writeAsBytes(png);
      await File(paths.audio(audio)).writeAsBytes(withTags(await file.readAsBytes(), title: d.title, genre: d.genre, lyrics: d.lyrics, coverPng: png));
      file.deleteSync();
      await db.insertSong(Song(id: task.id, title: d.title.isEmpty ? 'Minha música' : d.title, projectId: id, taskId: task.id, genre: d.genre, lyrics: d.instrumental ? '' : d.lyrics, durationMs: secs * 1000, model: model.name, params: task.request,
          file: audio, cover: cover, size: File(paths.audio(audio)).lengthSync(), createdAt: nowMs()));
      await db.updateTask(task.id, 'completed');
      unawaited(_quiet(() => Native.finished(d.title.isEmpty ? 'Sua música está pronta' : d.title, 'Sua música está pronta para ouvir.')));
    } on Cancelled {
      await db.updateTask(task.id, 'cancelled');
    } on AiError catch (e) {
      await db.updateTask(task.id, 'failed', e.message);
      unawaited(_quiet(() => Native.finished('A música não ficou pronta', e.message)));
    } catch (e) {
      await db.updateTask(task.id, 'failed', e is FileSystemException ? 'Não consegui gravar a música. Verifique o espaço livre.' : 'O motor de música não abriu neste celular.');
    } finally {
      _set(state.copy(generating: () => null));
    }
  }

  void cancelGeneration() => music.cancel();

  // --- músicas ---
  Future<void> play(Song s) async {
    final p = ref.read(playerProvider);
    if (p.current?.id == s.id) return p.player.playing ? p.pause() : p.play();
    await p.playSongs([s]);
  }

  Future<String> save(Song s) async {
    final name = safeFileName(s.title, 'mp3');
    await Native.saveToDownloads(paths.audio(s.file!), name, 'audio/mpeg');
    return name;
  }

  Future<void> share(Song s) async {
    final copy = File('${paths.fresh('exportar').path}/${safeFileName(s.title, 'mp3')}');
    await File(paths.audio(s.file!)).copy(copy.path);
    await Native.share(copy.path, 'audio/mpeg');
  }

  Future<void> rename(Song s, String title) => db.updateSong(s.id, {'title': title});
  Future<void> delete(Song s) async {
    await ref.read(playerProvider).removeSong(s.id);
    await db.removeSong(s.id);
    for (final f in [if (s.file != null) paths.audio(s.file!), if (s.cover != null) paths.cover(s.cover!)]) {
      if (File(f).existsSync()) File(f).deleteSync();
    }
  }
}

final studioProvider = NotifierProvider<Studio, Work>(Studio.new);
