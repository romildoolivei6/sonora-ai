import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/composer.dart';
import '../ai/downloader.dart';
import '../ai/engines.dart';
import '../ai/models.dart';
import '../core/catalog.dart';
import '../core/platform.dart';
import '../core/util.dart';
import '../ai/sound.dart';
import '../services/cover_art.dart';
import '../services/finish.dart';
import '../services/id3.dart';
import '../services/log.dart';
import '../services/native.dart';
import '../services/player.dart';
import 'database.dart';
import 'models.dart';

class Paths {
  Paths(this.docs, this.cache) {
    for (final d in ['audio', 'covers', if (!desktop) 'models']) {
      Directory('$docs/$d').createSync(recursive: true);
    }
  }
  final String docs, cache;
  String _join(String a, String b) => '$a${Platform.pathSeparator}$b';
  String audio(String name) => _join(_join(docs, 'audio'), name);
  String cover(String name) => _join(_join(docs, 'covers'), name);
  Directory get models => Directory(_join(docs, 'models'));

  /// Pasta vazia para um trabalho. Se a anterior ainda estiver em uso por outro programa, usa outra.
  Directory fresh(String name) {
    for (var n = 0; ; n++) {
      final d = Directory(_join(cache, n == 0 ? name : '$name-$n'));
      try {
        if (d.existsSync()) d.deleteSync(recursive: true);
        return d..createSync(recursive: true);
      } on FileSystemException {
        if (n == 5) rethrow;
      }
    }
  }

  /// Pasta que continua a mesma. O motor de letras mora nela por alguns minutos, e o Windows não deixa apagar a pasta de um programa aberto.
  Directory lasting(String name) => Directory(_join(cache, name))..createSync(recursive: true);
}

class Boot {
  const Boot({required this.db, required this.paths, required this.player, required this.settings, required this.device, required this.downloader, this.version = '2.3.0', this.modelsAway = ''});
  final AppDatabase db;
  final Paths paths;
  final SonoraPlayer player;
  final Map<String, String> settings;
  final Device device;
  final Downloader downloader;
  final String version;

  /// Pasta dos modelos que não foi encontrada ao abrir, como um disco externo desligado.
  final String modelsAway;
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
  /// No celular, se o aplicativo foi fechado enquanto criava uma música, abre a conversa dela: é o que a pessoa vem ver.
  @override
  String? build() {
    final left = desktop ? '' : ref.read(bootProvider).settings['waiting'] ?? '';
    return left.isEmpty ? null : left;
  }

  void open(String? id) => state = id;
}

final openProjectProvider = NotifierProvider<OpenProject, String?>(OpenProject.new);

/// O que está acontecendo agora.
class Work {
  const Work({this.queue = const [], this.got = const {}, this.verifying = false, this.downloadError, this.composing, this.partial = '', this.generating, this.progress = const Progress(0, 'Preparando'), this.startedAt = 0, this.pending = 0, this.testing, this.moving = false, this.speed = 0});
  final List<String> queue; // modelos sendo baixados, na ordem
  final Map<String, int> got; // bytes por arquivo
  final bool verifying;
  final String? downloadError;
  final String? composing; // conversa esperando a letra
  final String partial;
  final String? generating; // geração em andamento
  final Progress progress;
  final int startedAt;

  /// Versões que ainda faltam, além da atual.
  final int pending;

  /// Teste de velocidade em andamento: o que está sendo medido.
  final String? testing;

  /// Mudando os modelos de pasta.
  final bool moving;

  /// Bytes por segundo do download, medidos nos últimos segundos. Zero: ainda medindo.
  final double speed;
  bool get busy => generating != null || testing != null || moving;

  /// O motor está em uso por qualquer trabalho, inclusive a escrita da letra.
  bool get locked => busy || composing != null;
  bool get downloading => queue.isNotEmpty;
  Work copy({List<String>? queue, Map<String, int>? got, bool? verifying, String? Function()? downloadError, String? Function()? composing, String? partial, String? Function()? generating, Progress? progress, int? startedAt, int? pending, String? Function()? testing, bool? moving, double? speed}) => Work(
      queue: queue ?? this.queue, got: got ?? this.got, verifying: verifying ?? this.verifying, downloadError: downloadError == null ? this.downloadError : downloadError(), composing: composing == null ? this.composing : composing(),
      partial: partial ?? this.partial, generating: generating == null ? this.generating : generating(), progress: progress ?? this.progress, startedAt: startedAt ?? this.startedAt,
      pending: pending ?? this.pending, testing: testing == null ? this.testing : testing(), moving: moving ?? this.moving, speed: speed ?? this.speed);
}

class Studio extends Notifier<Work> {
  final music = MusicEngine(), lyrics = LyricEngine();
  var _lastNotice = 0, _creating = '';

  @override
  Work build() {
    final life = desktop ? null : AppLifecycleListener(onResume: _seen);
    if (!desktop && (_boot.settings['waiting'] ?? '').isNotEmpty) Future.microtask(() => ref.mounted ? _wait('') : null);
    ref.onDispose(() {
      life?.dispose();
      music.cancel();
      lyrics.stop();
    });
    return const Work();
  }

  /// Conversa cuja música a pessoa ainda não viu pronta.
  Future<void> _wait(String id) async {
    if (!desktop && (_setting('waiting') ?? '') != id) await ref.read(settingsProvider.notifier).set('waiting', id);
  }

  void _seen() {
    if (ref.mounted && state.generating == null) unawaited(_wait(''));
  }

  Boot get _boot => ref.read(bootProvider);
  AppDatabase get db => _boot.db;
  Paths get paths => _boot.paths;

  /// O aparelho com a placa de vídeo e os núcleos escolhidos nas configurações.
  Device get device => desktop ? _boot.device.using(gpu: gpu, threads: int.tryParse(_setting('threads') ?? '')) : _boot.device;
  String? _setting(String key) => ref.read(settingsProvider)[key];

  /// Placas de vídeo encontradas pelo motor. Nulo: ainda procurando.
  List<Gpu>? get gpus => _setting('gpus') == null ? null : [for (final g in jsonDecode(_setting('gpus')!) as List) Gpu.fromJson((g as Map).cast<String, dynamic>())];

  /// Segundos medidos no teste de velocidade, por opção: CPU, Vulkan0...
  Map<String, double> get tested => _setting('tested') == null ? const {} : (jsonDecode(_setting('tested')!) as Map).map((k, v) => MapEntry(k as String, (v as num).toDouble()));

  /// Onde calcular. Automático: o mais rápido no teste; sem teste, a placa de vídeo dedicada com mais memória.
  Gpu? get gpu {
    final list = gpus ?? const <Gpu>[], mode = _setting('processing') ?? 'auto';
    if (mode == 'cpu' || list.isEmpty) return null;
    if (mode != 'auto') return list.where((g) => g.id == mode).firstOrNull;
    final times = tested;
    if (times.isNotEmpty) {
      final best = (times.entries.toList()..sort((a, b) => a.value.compareTo(b.value))).first.key;
      return list.where((g) => g.id == best).firstOrNull;
    }
    return (list.where((g) => !g.integrated && !broken.contains(g.id) && g.vramMb >= 3500).toList()..sort((a, b) => b.vramMb - a.vramMb)).firstOrNull;
  }

  Future<void> refreshGpus() async {
    final list = await findGpus(_boot.device) ?? gpus ?? const <Gpu>[], found = jsonEncode([for (final g in list) g.toJson()]);
    if (!ref.mounted || found == _setting('gpus')) return;
    final settings = ref.read(settingsProvider.notifier);
    if (_setting('gpus') != null) {
      await settings.set('tested', '{}'); // mudou a placa: as medidas antigas não valem
      await settings.set('broken', '');
      for (final g in list) {
        await settings.set('fast_${g.id}', '0');
      }
    }
    await settings.set('gpus', found);
  }

  Downloader get downloader => _boot.downloader;

  /// O modelo em uso: o escolhido pela pessoa, ou o melhor entre os baixados.
  AiModel? active(ModelKind kind) {
    final chosen = modelById(ref.read(settingsProvider)['model_${kind.name}']);
    if (chosen != null && chosen.kind == kind && downloader.ready(chosen)) return chosen;
    final ready = aiModels.where((m) => m.kind == kind && downloader.ready(m)).toList()..sort((a, b) => a.studio != b.studio ? (a.studio ? 1 : -1) : device.fit(a) == device.fit(b) ? b.quality - a.quality : device.fit(a).index - device.fit(b).index);
    return ready.firstOrNull;
  }

  // --- trabalho em segundo plano ---
  void _notify() {
    final w = state;
    String title, text;
    int? percent;
    if (w.busy) {
      final f = w.progress.fraction, left = f > 0.25 ? (nowMs() - w.startedAt) / 1000 / f * (1 - f) : -1;
      (title, text, percent) = (w.testing != null ? 'Testando a velocidade' : w.moving ? 'Mudando os modelos de pasta' : _creating.isEmpty ? 'Criando sua música' : 'Criando "$_creating"', left < 0 ? w.progress.label : left < 60 ? 'Falta menos de 1 min' : 'Faltam cerca de ${(left / 60).ceil()} min', (f * 100).round());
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
  /// Modelos que ficaram para baixar quando a pessoa pausou, a conexão caiu ou o aplicativo fechou.
  List<AiModel> get unfinished => [for (final id in (_setting('downloads') ?? '').split(',')) if (modelById(id) case final m? when !downloader.ready(m)) m];

  /// A rede atual cobra por dados? Só o Android informa.
  Future<bool> get metered async {
    try {
      return !desktop && await Native.metered();
    } catch (_) {
      return false;
    }
  }

  /// [mobileData]: a pessoa aceitou usar os dados móveis.
  Future<void> download(List<AiModel> models, {bool mobileData = false}) async {
    final add = [for (final m in models) if (!state.queue.contains(m.id) && !downloader.ready(m)) m.id], settings = ref.read(settingsProvider.notifier);
    final running = state.downloading;
    _set(state.copy(queue: [...state.queue, ...add], downloadError: () => null));
    await settings.set('downloads', state.queue.join(','));
    if (running || state.queue.isEmpty) return;
    downloader.resume();
    unawaited(_quiet(() async => Native.askNotifications()));
    String? problem;
    var mark = nowMs(), bytes = 0, checked = nowMs();
    try {
      while (state.queue.isNotEmpty) {
        final m = modelById(state.queue.first)!;
        for (final f in m.files) {
          if (downloader.has(f)) continue;
          var shown = 0, before = downloader.part(f).existsSync() ? downloader.part(f).lengthSync() : 0;
          await downloader.fetch(f, onBytes: (n) {
            bytes += max(0, n - before);
            before = n;
            if (n - shown < 400000 && n != f.size) return;
            shown = n;
            var speed = state.speed;
            if (nowMs() - mark > 4000) {
              final now = bytes * 1000 / (nowMs() - mark);
              speed = speed == 0 ? now : speed * 0.6 + now * 0.4;
              mark = nowMs();
              bytes = 0;
            }
            if (!mobileData && nowMs() - checked > 15000) {
              checked = nowMs();
              unawaited(metered.then((yes) {
                if (!yes || !state.downloading) return;
                problem = 'O Wi-Fi caiu, então pausei para não gastar seus dados móveis.';
                downloader.pause();
              }));
            }
            _set(state.copy(got: {...state.got, f.name: n}, verifying: false, speed: speed));
          }, onVerify: () => _set(state.copy(verifying: true)));
          _set(state.copy(verifying: false));
        }
        _set(state.copy(queue: state.queue.skip(1).toList()));
        await settings.set('downloads', state.queue.join(','));
      }
      unawaited(_quiet(() => Native.finished('Modelos prontos', 'Já dá para criar músicas sem internet.')));
    } on Cancelled {
      /* pausado: a lista guardada permite continuar */
    } on AiError catch (e) {
      problem = e.message;
    } catch (e, s) {
      Log.error('Download', e, s);
      problem = 'O download parou. Toque em Continuar para tentar de novo.';
    } finally {
      // Aconteça o que acontecer, a fila é liberada: senão nenhum outro download começaria.
      if (ref.mounted) _set(state.copy(queue: [], verifying: false, speed: 0, downloadError: () => problem));
    }
  }

  /// Desiste dos downloads que ficaram pela metade e libera o espaço.
  Future<void> discardDownloads() async {
    for (final m in unfinished) {
      for (final f in m.files) {
        if (downloader.part(f).existsSync()) downloader.part(f).deleteSync();
      }
    }
    await ref.read(settingsProvider.notifier).set('downloads', '');
    _set(state.copy(downloadError: () => null, got: {}));
  }

  /// Baixa o modelo que faltou para uma conversa e, quando é o de letras, já atende o pedido que ficou esperando.
  Future<void> downloadFor(String id, ModelKind kind, {bool mobileData = false}) async {
    final m = device.best(kind);
    if (m == null) return;
    await download([m], mobileData: mobileData);
    while (state.queue.contains(m.id)) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!ref.mounted) return;
    }
    final waiting = (await db.messages(id)).lastOrNull;
    if (kind == ModelKind.lyrics && active(kind) != null && waiting?.role == 'model') await retry(id);
  }

  void pauseDownload() => downloader.pause();

  /// Troca a pasta dos modelos e leva os arquivos junto.
  Future<void> moveModels(String folder, {void Function(String)? onFile}) async {
    if (state.locked || state.downloading) throw const AiError('Espere o trabalho atual terminar.');
    _set(state.copy(moving: true, progress: const Progress(0, 'Copiando os arquivos'), startedAt: nowMs()));
    try {
      await lyrics.stop();
      await downloader.moveTo(Directory(folder), onFile: onFile, commit: () => ref.read(settingsProvider.notifier).set('models_dir', folder));
    } finally {
      _set(state.copy(moving: false));
    }
  }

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
    final settings = {if (r.genre != null) ...{'genre': r.genre, 'bpm': null}, if (r.voice != null) 'voice': r.voice, if (r.durationS != null) 'duration_s': r.durationS, if (r.sound.wanted.isNotEmpty || r.sound.refused.isNotEmpty) 'sound': mergeSound(current.sound, r.sound)};
    if (r.lyrics.isNotEmpty) {
      final lyrics = cleanLyrics(r.lyrics), base = current.withFields(settings);
      final d = base.withFields({'lyrics': lyrics, 'title': titleFrom(lyrics), 'genre': base.genre.isEmpty ? defaultGenre : base.genre, 'voice': base.voice.isEmpty || base.instrumental ? 'Masculina' : base.voice, 'seed': null});
      return say(r.genre == null && current.genre.isEmpty ? 'Recebi sua letra. Escolha o estilo e a voz, e é só gerar.' : 'Recebi sua letra. Está tudo pronto para gerar.', draft: d);
    }
    if (r.onlySettings || (!has && r.voice == noVoice)) {
      final d = current.withFields({...settings, if (!has) ...{'genre': r.genre ?? defaultGenre, 'title': '${r.genre ?? defaultGenre} instrumental', 'lyrics': ''}});
      if (state.generating != null && ref.read(openProjectProvider) == id && has) return say('Mudei. Vale para a próxima versão.', draft: d);
      return say(has ? 'Mudei. Confira e toque em gerar.' : 'Um instrumental de ${d.genre}. Toque em gerar quando quiser.', draft: d);
    }
    final model = active(ModelKind.lyrics);
    if (model == null) {
      return db.addMessage(id, 'model', ModelKind.lyrics.name);
    }
    if (state.busy) return say('Estou criando uma música agora, e o $deviceWord não dá conta das duas coisas. Peça de novo quando ela terminar.');
    await _compose(id, text, current.withFields(settings), has, model, say);
  }

  Future<void> _compose(String id, String text, Draft base, bool revising, AiModel model, Future<void> Function(String, {Draft? draft}) say) async {
    _set(state.copy(composing: () => id, partial: ''));
    try {
      Draft? made;
      for (var attempt = 0; attempt < 2 && made == null; attempt++) {
        final out = await lyrics.write(device: device, model: downloader.file(model.main), work: paths.lasting('letras'), maxTokens: (base.lyrics.length / 2.2 + 700).round().clamp(base.durationS >= 130 ? 1400 : 900, desktop ? 3000 : 1600), messages: composeMessages(text, current: revising ? base : null, seconds: base.durationS), onText: (t) {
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
    } catch (e, s) {
      Log.error('Letra', e, s);
      await db.addMessage(id, 'error', 'Não consegui escrever a letra. Tente de novo.');
    } finally {
      _set(state.copy(composing: () => null, partial: ''));
    }
  }

  void cancelCompose() => lyrics.cancel();
  Future<void> editDraft(String id, Map<String, dynamic> changes) async => db.updateLastDraft(id, ((await db.project(id))?.draft ?? const Draft()).withFields(changes));

  // --- geração ---
  String _speedKey(AiModel? m) => desktop ? 'speed_${gpu?.id ?? 'CPU'}_${m?.id}' : 'speed';
  double get _speed => double.tryParse(_setting(_speedKey(active(ModelKind.music))) ?? '') ?? (!desktop ? 1.6 : gpu == null ? 1 : 0.2);
  AiModel? get planner => desktop && _setting('planner') == '1' ? active(ModelKind.planner) : null;

  static double _predicted(num secs, int steps, double heavy) {
    final t = reference(secs, steps: steps, heavy: heavy);
    return t.create + t.render;
  }

  double _reference(Draft d, AiModel? m) => _predicted(durationOf(d), stepsOf(d, m?.steps ?? 8), m?.heavy ?? 1) * (planner != null && d.edit == null ? 1.4 : 1);

  /// Previsão para este aparelho. Depois da primeira música, usa a velocidade medida nele.
  int estimateSeconds(Draft d) => (_reference(d, active(ModelKind.music)) * _speed).round();
  bool get calibrated => _setting(_speedKey(active(ModelKind.music))) != null;
  int get versions => desktop ? int.tryParse(_setting('versions') ?? '') ?? 1 : 1;

  /// Cria a música. [count]: quantas versões, uma depois da outra.
  Future<void> generate(String id, Draft d, {int count = 1}) async {
    final model = active(ModelKind.music);
    if (model == null) {
      await db.clearErrors(id);
      await db.addMessage(id, 'model', ModelKind.music.name);
      return;
    }
    if (state.locked) {
      await db.addMessage(id, 'assistant', state.composing != null ? 'Estou escrevendo uma letra agora. Peça de novo quando ela terminar.' : 'Já estou criando uma música. Faço uma de cada vez: esta pode ir em seguida.');
      return;
    }
    _stopAll = false;
    // Na primeira vez com uma placa de vídeo, confere se ela cria o mesmo som que o processador.
    if (desktop && (_setting('processing') ?? 'auto') == 'auto' && gpu != null && tested.isEmpty) {
      try {
        await testSpeed();
      } on AiError {/* sem o teste, a criação abaixo ainda tem o processador como saída */}
      if (_stopAll || !ref.mounted) return;
    }
    unawaited(_wait(id)); // sem esperar: nada pode entrar entre a conferência e o começo
    for (var i = 0; i < count && !_stopAll && ref.mounted; i++) {
      await _generateOne(id, d, model, d.fixedSeed == null ? Random().nextInt(1 << 31) : d.fixedSeed! + i, count - i - 1);
    }
    if (!ref.mounted) return;
    _set(state.copy(pending: 0));
    if (_stopAll || WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) await _wait('');
  }

  var _stopAll = false;

  Future<void> _generateOne(String id, Draft d, AiModel model, int seed, int pending) async {
    final task = GenTask(id: newId(), projectId: id, status: 'generating', request: d.withFields({'seed': seed}), createdAt: nowMs());
    _creating = d.title;
    _set(state.copy(generating: () => task.id, progress: const Progress(0, 'Preparando'), startedAt: nowMs(), pending: pending));
    final made = <File>[];
    var saved = false;
    try {
      await db.saveTask(task);
      await db.addMessage(id, 'task', '', taskId: task.id);
      unawaited(_quiet(() async => Native.askNotifications()));
      await lyrics.stop(); // a memória fica toda para a música
      File? source;
      if (d.edit != null) {
        final s = (await db.songs()).where((x) => x.id == d.edit!['song']).firstOrNull;
        if (s?.file == null || !File(paths.audio(s!.file!)).existsSync()) throw const AiError('A música original foi apagada, então não dá para alterá-la.');
        source = File(paths.audio(s.file!));
      }
      final plan = d.edit == null ? planner : null, format = desktop ? _setting('format') ?? 'mp3' : 'mp3', key = _speedKey(model), polish = (_setting('finish') ?? '1') == '1' && music.canEncode(device);
      final request = engineRequest(d, model: model.main.name, seed: seed, steps: model.steps, format: polish ? 'wav32' : format, planner: plan?.main.name ?? '');
      Future<File> create(Device on, {bool fast = false}) {
        if (_stopAll) throw const Cancelled();
        return music.generate(device: on, models: downloader.dir, work: paths.fresh('musica'), request: request, heavy: model.heavy, source: source, fast: fast, onProgress: (p) => _set(state.copy(progress: p)));
      }

      var onCard = gpu != null;
      File file;
      try {
        file = await create(device, fast: _fast(gpu));
      } on AiError catch (e) {
        // A placa falhou no meio: a música sai pelo processador, e o automático deixa de usar a placa.
        if (!onCard || (_setting('processing') ?? 'auto') != 'auto' || _stopAll) rethrow;
        Log.add('A placa ${gpu!.name} falhou (${e.message}). Usando o processador.');
        await ref.read(settingsProvider.notifier).set('broken', {...broken, gpu!.id}.join(','));
        await ref.read(settingsProvider.notifier).set('tested', jsonEncode({...tested}..removeWhere((k, _) => k != 'CPU')));
        await db.addMessage(id, 'assistant', 'A placa de vídeo falhou, então estou criando no processador. Demora mais.');
        onCard = false;
        _set(state.copy(progress: const Progress(0, 'Preparando'), startedAt: nowMs()));
        file = await create(_boot.device.using(threads: device.threads));
      }
      final took = (nowMs() - state.startedAt) / 1000;
      if (d.edit == null && (desktop || model.quality < 4)) await ref.read(settingsProvider.notifier).set(onCard ? key : key.replaceFirst(RegExp(r'^speed_[^_]+_'), 'speed_CPU_'), (took / _reference(d, model)).toStringAsFixed(3));
      final ext = format == 'mp3' ? 'mp3' : 'wav';
      var ms = durationOf(d) * 1000;
      if (polish) {
        _set(state.copy(progress: const Progress(0.99, 'Dando o acabamento')));
        final from = file.path, to = '${file.parent.path}${Platform.pathSeparator}pronta.wav', bits = format == 'wav24' ? 24 : 16;
        final f = await finishInBackground(from, to, bits);
        if (_stopAll) throw const Cancelled();
        if (f != null) {
          ms = f.ms;
          Log.add('Acabamento: ${f.gainDb.toStringAsFixed(1)} dB, ${f.lufs.toStringAsFixed(1)} LUFS, pico ${f.peakDb.toStringAsFixed(1)} dBTP, ${f.cutMs} ms de silêncio');
          file.deleteSync();
          file = File(to);
        }
        if (ext == 'mp3') {
          final mp3 = File('${file.parent.path}${Platform.pathSeparator}pronta.mp3');
          await music.encode(device, file, mp3, kbps: desktop ? 320 : 192);
          file = mp3;
        }
      }
      final cover = '${task.id}.png', audio = '${task.id}.$ext', png = await renderCover(coverSeed(task.id), size: 800);
      made.addAll([File(paths.cover(cover)), File(paths.audio(audio))]);
      await made.first.writeAsBytes(png);
      if (ext == 'mp3') {
        await made.last.writeAsBytes(withTags(await file.readAsBytes(), title: d.title, artist: artist, genre: d.genre, lyrics: d.lyrics, coverPng: png));
      } else {
        await file.copy(made.last.path);
      }
      if (await db.project(id) == null) throw const Cancelled(); // a conversa foi apagada enquanto a música era criada
      await db.insertSong(Song(id: task.id, title: d.title.isEmpty ? 'Minha música' : d.title, projectId: id, taskId: task.id, genre: d.genre, lyrics: d.instrumental ? '' : d.lyrics, durationMs: ms, model: model.name, params: task.request,
          file: audio, cover: cover, size: made.last.lengthSync(), createdAt: nowMs()));
      saved = true;
      await db.updateTask(task.id, 'completed');
      unawaited(_quiet(() => Native.finished(d.title.isEmpty ? 'Sua música está pronta' : d.title, 'Sua música está pronta para ouvir.')));
    } on Cancelled {
      await _closeTask(task.id, 'cancelled');
    } on AiError catch (e) {
      _stopAll = true;
      await _closeTask(task.id, 'failed', e.message);
      unawaited(_quiet(() => Native.finished('A música não ficou pronta', e.message)));
    } catch (e, s) {
      _stopAll = true;
      Log.error('Criação', e, s);
      await _closeTask(task.id, 'failed', switch (e) {
        FileSystemException() => 'Não consegui gravar a música. Verifique o espaço livre.',
        ProcessException() => 'O motor de música não abriu neste $deviceWord.${desktop ? ' O antivírus pode ter bloqueado: veja a quarentena dele ou instale o Sonora de novo.' : ''}',
        _ => 'A música não ficou pronta. Tente de novo.',
      });
    } finally {
      if (!saved) {
        for (final f in made) {
          if (f.existsSync()) f.deleteSync();
        }
      }
      if (ref.mounted) _set(state.copy(generating: () => null));
    }
  }

  Future<void> _closeTask(String id, String status, [String error = '']) async {
    try {
      await db.updateTask(id, status, error);
    } catch (e, s) {
      Log.error('Banco', e, s);
    }
  }

  /// Nome que aparece como artista no arquivo.
  String get artist => (_setting('artist') ?? '').isEmpty ? 'Sonora' : _setting('artist')!;

  /// Apaga a conversa. Se uma música dela está sendo criada, cancela antes.
  Future<void> deleteConversation(String id) async {
    final now = state.generating == null ? null : (await db.tasks()).where((t) => t.id == state.generating).firstOrNull;
    if (now?.projectId == id) {
      cancelGeneration();
      while (ref.mounted && state.generating != null) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    if (state.composing == id) {
      cancelCompose();
      while (ref.mounted && state.composing != null) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    if (!ref.mounted) return;
    if (ref.read(openProjectProvider) == id) ref.read(openProjectProvider.notifier).open(null);
    await db.deleteProject(id);
  }

  /// Cria outra versão de uma música pronta: refaz um trecho ou muda o estilo. O original não é alterado.
  Future<String> alter(Song s, Map<String, dynamic> edit, {Map<String, dynamic> changes = const {}}) async {
    var id = s.projectId;
    if (await db.project(id) == null) id = await db.createProject(s.title);
    ref.read(openProjectProvider.notifier).open(id);
    final d = s.params.withFields({...changes, 'title': s.title, 'lyrics': s.lyrics, 'duration_s': (s.durationMs / 1000).round(), 'fixed_seed': null, 'edit': {...edit, 'song': s.id}});
    await db.addMessage(id, 'user', edit['task'] == 'repaint' ? 'Refazer "${s.title}" de ${formatDuration((edit['start'] as num).toInt() * 1000)} a ${formatDuration((edit['end'] as num).toInt() * 1000)}' : 'Mudar o estilo de "${s.title}" para ${d.genre}');
    unawaited(generate(id, d));
    return id;
  }

  /// A placa passou no teste com a aceleração extra ligada.
  bool _fast(Gpu? g) => g != null && _setting('fast_${g.id}') == '1';

  /// Placas que criaram um som diferente do processador no teste: não são usadas no automático.
  List<String> get broken => (_setting('broken') ?? '').split(',').where((x) => x.isNotEmpty).toList();

  /// Cria os mesmos 10 segundos de música em cada opção, mede o tempo e confere se o som da placa é o mesmo do processador.
  Future<void> testSpeed() async {
    final model = active(ModelKind.music);
    if (model == null) throw const AiError('Baixe um modelo de música antes de testar a velocidade.');
    if (state.locked) throw const AiError('Espere a criação atual terminar.');
    final times = <String, double>{}, bad = <String>[], settings = ref.read(settingsProvider.notifier);
    final request = {...engineRequest(const Draft(genre: 'Pop', voice: noVoice), model: model.main.name, seed: 7, steps: model.steps, format: 'wav16'), 'duration': 10};
    Uint8List? truth;
    _stopAll = false;
    Future<(double, Uint8List)> run(Gpu? g, String label, {bool fast = false}) async {
      _set(state.copy(testing: () => label, progress: const Progress(0, 'Preparando'), startedAt: nowMs()));
      final clock = Stopwatch()..start();
      final f = await music.generate(device: _boot.device.using(gpu: g, threads: device.threads), models: downloader.dir, work: paths.fresh('teste'), request: request, heavy: model.heavy, fast: fast, onProgress: (p) => _set(state.copy(progress: p)));
      final time = clock.elapsedMilliseconds / 1000, bytes = await f.readAsBytes();
      f.deleteSync();
      return (time, bytes);
    }

    try {
      await lyrics.stop();
      final cpu = await run(null, 'Processador');
      times['CPU'] = cpu.$1;
      truth = cpu.$2;
      for (final g in gpus ?? const <Gpu>[]) {
        if (_stopAll) break;
        if (model.gpuMb > g.vramMb) continue;
        try {
          final safe = await run(g, g.name);
          if (similarity(truth, safe.$2) < 0.3) {
            bad.add(g.id);
            continue;
          }
          times[g.id] = safe.$1;
          // Com a aceleração extra: só fica ligada se o som continuar certo e for mais rápida.
          await settings.set('fast_${g.id}', '0');
          final quick = await run(g, '${g.name}, modo rápido', fast: true);
          if (quick.$1 < safe.$1 && similarity(truth, quick.$2) >= 0.3) {
            times[g.id] = quick.$1;
            await settings.set('fast_${g.id}', '1');
          }
        } on AiError {
          if (!times.containsKey(g.id)) bad.add(g.id); // não funciona aqui; as outras opções continuam valendo
        }
      }
      if (_stopAll) return;
      await settings.set('broken', bad.join(','));
      await settings.set('tested', jsonEncode(times));
    } on Cancelled {
      return;
    } finally {
      _set(state.copy(testing: () => null));
    }
  }

  void cancelGeneration() {
    _stopAll = true;
    music.cancel();
  }

  // --- músicas ---
  /// [queue]: lista de onde a música foi escolhida, para Anterior e Próxima.
  Future<void> play(Song s, {List<Song> queue = const []}) async {
    final p = ref.read(playerProvider);
    if (p.current?.id == s.id) return p.player.playing ? p.pause() : p.play();
    final i = queue.indexWhere((x) => x.id == s.id);
    await (i < 0 ? p.playSongs([s]) : p.playSongs(queue, index: i));
  }

  String _ext(Song s) => s.file!.split('.').last;
  Future<String> get saveFolder async => _setting('save_dir') ?? await Native.downloads();

  /// Salva uma cópia e devolve o nome dela; no computador, o caminho completo.
  Future<String> save(Song s) async {
    final name = safeFileName(s.title, _ext(s));
    if (desktop) return Native.copyTo(paths.audio(s.file!), await saveFolder, name);
    await Native.saveToDownloads(paths.audio(s.file!), name, 'audio/mpeg');
    return name;
  }

  /// Cópia de segurança: todas as músicas e um arquivo com as letras. No computador, em uma pasta nova; no celular, em Downloads.
  /// Devolve onde ficou. [onDone] informa quantas já foram.
  Future<String> saveAll({void Function(int done, int total)? onDone}) async {
    final songs = (await db.songs()).where((s) => s.file != null && File(paths.audio(s.file!)).existsSync()).toList();
    if (songs.isEmpty) throw const AiError('Ainda não há músicas para salvar.');
    final day = DateTime.now(), stamp = '${'${day.day}'.padLeft(2, '0')}-${'${day.month}'.padLeft(2, '0')}-${day.year}', used = <String, int>{};
    var folder = '';
    if (desktop) {
      final base = '${await saveFolder}${Platform.pathSeparator}Sonora $stamp';
      folder = base;
      for (var n = 2; Directory(folder).existsSync(); n++) {
        folder = '$base ($n)';
      }
      await Directory(folder).create(recursive: true);
    }
    for (final (i, s) in songs.indexed) {
      // Duas versões com o mesmo título não podem disputar o mesmo nome.
      final n = used[s.title] = (used[s.title] ?? 0) + 1, name = safeFileName(n == 1 ? s.title : '${s.title} $n', _ext(s));
      desktop ? await Native.copyTo(paths.audio(s.file!), folder, name) : await Native.saveToDownloads(paths.audio(s.file!), name, name.endsWith('wav') ? 'audio/wav' : 'audio/mpeg');
      onDone?.call(i + 1, songs.length);
    }
    final words = [for (final s in songs) if (s.lyrics.isNotEmpty) '${s.title}\n\n${s.lyrics}'].join('\n\n----------\n\n');
    if (words.isNotEmpty) {
      final name = 'Sonora letras $stamp.txt', file = File('${paths.fresh('exportar').path}${Platform.pathSeparator}$name')..writeAsStringSync(words);
      desktop ? await Native.copyTo(file.path, folder, name) : await Native.saveToDownloads(file.path, name, 'text/plain');
    }
    return desktop ? folder : 'Downloads';
  }

  /// Pergunta onde salvar. Nulo se a pessoa desistir.
  Future<String?> saveAs(Song s) async {
    final to = await Native.pickSave(safeFileName(s.title, _ext(s)), _ext(s));
    if (to != null) await File(paths.audio(s.file!)).copy(to);
    return to;
  }

  Future<void> share(Song s) async {
    final copy = File('${paths.fresh('exportar').path}${Platform.pathSeparator}${safeFileName(s.title, _ext(s))}');
    await File(paths.audio(s.file!)).copy(copy.path);
    await (desktop ? Native.reveal(copy.path) : Native.share(copy.path, 'audio/mpeg'));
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
