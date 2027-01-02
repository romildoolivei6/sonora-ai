import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../core/platform.dart';
import '../services/log.dart';
import '../services/native.dart';
import 'models.dart';

class AiError implements Exception {
  const AiError(this.message);
  final String message;
  @override
  String toString() => message;
}

class Cancelled implements Exception {
  const Cancelled();
}

/// Andamento real, lido do que o motor informa.
class Progress {
  const Progress(this.fraction, this.label);
  final double fraction;
  final String label;
}

/// Segundos de criação e de montagem do áudio em 4 núcleos ARM de servidor, com o modelo Leve. Serve de régua para as previsões.
({double create, double render}) reference(num secs, {int steps = 8, double heavy = 1}) => (create: 4 + (24 + 1.37 * secs) * steps / 8 * heavy, render: 3.7 * secs);

/// Interpreta as linhas do ACE-Step: arranjo (quando há), etapas de criação e blocos de áudio.
class ProgressReader {
  ProgressReader(this.seconds, {int steps = 8, double heavy = 1, this.planned = false}) {
    final t = reference(seconds, steps: steps, heavy: heavy);
    _start = planned ? 0.3 : 0.0;
    _share = _start + (1 - _start) * t.create / (t.create + t.render);
  }
  final int seconds;
  final bool planned;

  /// Onde a criação começa e termina na barra. O resto é a montagem do áudio.
  late final double _start, _share;

  Progress? read(String line) {
    final code = planned ? RegExp(r'\[LM-Phase2\] Step \d+, \d+ active, (\d+) total codes').firstMatch(line) : null;
    if (code != null) return Progress((0.02 + 0.27 * int.parse(code.group(1)!) / (seconds * 5)).clamp(0.02, 0.29), 'Planejando o arranjo');
    final step = RegExp(r'\[DiT\] Step (\d+)/(\d+)').firstMatch(line);
    if (step != null) {
      final a = int.parse(step.group(1)!), b = int.parse(step.group(2)!);
      return Progress(_start + 0.03 + (_share - _start - 0.03) * a / b, 'Criando a música');
    }
    if (line.contains('[VAE]') && line.contains('Loaded')) return Progress(_share, 'Montando o áudio');
    final tile = RegExp(r'\[VAE\] Tile (\d+)/(\d+)').firstMatch(line);
    if (tile != null) return Progress(_share + (0.99 - _share) * int.parse(tile.group(1)!) / int.parse(tile.group(2)!), 'Montando o áudio');
    return line.contains('[TextEncoder]') || line.contains('Load TextEnc') ? Progress(_start + 0.02, 'Lendo a letra') : null;
  }
}

String _exe(Device d, String android, String folder, String name) => desktop ? [d.libDir, folder, Platform.isWindows ? '$name.exe' : name].join(Platform.pathSeparator) : '${d.libDir}/lib${android}_v${d.level}.so';

/// Abre um motor e garante que ele termine junto com o aplicativo.
Future<Process> _open(String exe, List<String> args, Directory work, Map<String, String> env) async {
  final p = await Process.start(exe, args, workingDirectory: work.path, environment: {'TMPDIR': work.path, if (!desktop) 'HOME': work.path, ...env});
  if (desktop) unawaited(Native.guard(p.pid).catchError((Object _) {}));
  return p;
}

/// ACE-Step 1.5 em C++, executado como processo separado. Um travamento dele não derruba o aplicativo.
class MusicEngine {
  Process? _p;
  var _cancelled = false;
  bool get busy => _p != null;

  /// [source]: música pronta, quando o pedido é alterar uma.
  Future<File> generate({required Device device, required Directory models, required Directory work, required Map<String, dynamic> request, double heavy = 1, File? source, bool fast = false, required void Function(Progress) onProgress}) async {
    _cancelled = false;
    var req = File('${work.path}/musica.json')..writeAsStringSync(jsonEncode(request));
    final planned = request['lm_model'] != null, where = desktop ? ['--device', device.gpu?.id ?? 'CPU'] : const <String>[];
    final env = {'ACE_THREADS': '${device.threads}', if (device.gpu != null && !fast) ...safeGpu};
    final reader = ProgressReader(request['duration'] as int, steps: request['inference_steps'] as int, heavy: heavy, planned: planned);
    if (planned) {
      await _run(_exe(device, 'ace', 'musica', 'ace-lm'), ['--models', models.path, '--request', req.path, ...where], device, work, env, reader, onProgress);
      req = File('${work.path}/musica0.json');
    }
    // Blocos de 384 gastam pouca memória; com folga na placa de vídeo, blocos maiores são mais rápidos.
    final roomy = (device.gpu?.vramMb ?? 0) >= 7000;
    await _run(_exe(device, 'ace', 'musica', 'ace-synth'), ['--models', models.path, '--request', req.path, '--vae-chunk', roomy ? '1024' : '384', '--vae-overlap', roomy ? '64' : '24', if (source != null) ...['--src-audio', source.path], ...where], device, work, env, reader, onProgress);
    final ext = request['output_format'] == 'mp3' ? 'mp3' : 'wav', out = File('${work.path}/musica${planned ? '00' : '0'}.$ext');
    if (out.existsSync() && out.lengthSync() > 1000) return out;
    throw const AiError('O motor terminou sem criar o áudio. Tente de novo.');
  }

  /// Nos testes com Vulkan por software, as matrizes cooperativas entregaram som errado. Ficam desligadas até o teste de
  /// velocidade provar, comparando com o processador, que elas funcionam na placa da pessoa.
  static const safeGpu = {'GGML_VK_DISABLE_COOPMAT': '1', 'GGML_VK_DISABLE_COOPMAT2': '1'};

  Future<void> _run(String exe, List<String> args, Device device, Directory work, Map<String, String> env, ProgressReader reader, void Function(Progress) onProgress) async {
    final tail = <String>[];
    if (_cancelled) throw const Cancelled();
    final p = _p = await _open(exe, args, work, env);
    if (_cancelled) p.kill(ProcessSignal.sigkill); // cancelou enquanto o motor abria
    try {
      unawaited(p.stdout.drain<void>());
      await for (final line in p.stderr.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter())) {
        tail.add(line);
        if (tail.length > 40) tail.removeAt(0);
        final now = reader.read(line);
        if (now != null) onProgress(now);
      }
      final code = await p.exitCode;
      if (_cancelled) throw const Cancelled();
      if (code != 0) {
        final e = explainExit(code, tail, gpu: device.gpu != null);
        lastLog = '$e\n\n${Log.engineLines(tail)}';
        Log.add('Motor de música, código $code, ${device.gpu?.name ?? 'processador'}: $lastLog');
        throw AiError(e);
      }
    } finally {
      _p = null;
    }
  }

  /// Últimas linhas do motor quando algo deu errado, para o diagnóstico.
  static String lastLog = '';

  /// O conversor de MP3 veio com os motores?
  bool canEncode(Device d) => File(_exe(d, 'mp3', 'musica', 'mp3-codec')).existsSync();

  /// Converte um WAV em MP3. Não mexe no volume.
  Future<void> encode(Device d, File wav, File mp3, {required int kbps}) async {
    if (_cancelled) throw const Cancelled();
    final p = _p = await _open(_exe(d, 'mp3', 'musica', 'mp3-codec'), ['-i', wav.path, '-o', mp3.path, '-b', '$kbps'], wav.parent, const {});
    try {
      unawaited(p.stdout.drain<void>());
      unawaited(p.stderr.drain<void>());
      final code = await p.exitCode;
      if (_cancelled) throw const Cancelled();
      if (code != 0 || !mp3.existsSync() || mp3.lengthSync() < 1000) throw AiError('Não consegui converter a música para MP3 (código $code).');
    } finally {
      _p = null;
    }
  }

  void cancel() {
    _cancelled = true;
    _p?.kill(ProcessSignal.sigkill);
  }
}

/// Quanto dois WAV de 16 bits soam iguais: 1 é idêntico, perto de 0 não tem relação.
double similarity(Uint8List a, Uint8List b) {
  Int16List pcm(Uint8List w) {
    for (var i = 12; i + 8 < w.length; i += 8 + w.buffer.asByteData(w.offsetInBytes).getUint32(i + 4, Endian.little)) {
      if (String.fromCharCodes(w, i, i + 4) == 'data') return Uint8List.fromList(w.sublist(i + 8, w.length - (w.length - i) % 2)).buffer.asInt16List();
    }
    return Int16List(0);
  }

  final x = pcm(a), y = pcm(b), n = min(x.length, y.length);
  if (n < 1000) return 0;
  var xy = 0.0, xx = 0.0, yy = 0.0;
  for (var i = 0; i < n; i++) {
    xy += x[i] * y[i];
    xx += x[i] * x[i];
    yy += y[i] * y[i];
  }
  return xx == 0 || yy == 0 ? 0 : xy / sqrt(xx * yy);
}

String explainExit(int code, List<String> tail, {bool gpu = false}) {
  final text = tail.join('\n');
  if (gpu && RegExp('OutOfDeviceMemory|out of memory|failed to allocate|ErrorOutOf', caseSensitive: false).hasMatch(text)) return 'Faltou memória na placa de vídeo. Escolha um modelo mais leve, ou o processador, em Configurações.';
  if (gpu && RegExp('ErrorDeviceLost|device lost|vk::', caseSensitive: false).hasMatch(text)) return 'A placa de vídeo parou de responder. Atualize o driver dela ou escolha o processador em Configurações.';
  if (code == -9 || code == 137 || code == -1073741801 || text.contains('OOM') || text.contains('failed to alloc')) return 'Faltou memória no $deviceWord. Feche outros aplicativos ou escolha um modelo mais leve em Modelos de IA.';
  if (text.contains('cannot load') || text.contains('Mmap failed') || text.contains('registry needs')) return 'Um arquivo do modelo está com problema. Apague o modelo e baixe de novo em Modelos de IA.';
  if (code == -4 || code == -1073741795) return 'O processador deste $deviceWord não é compatível com o motor de música.';
  return 'O motor parou antes de terminar (código $code). Tente de novo.';
}

/// Pergunta ao motor quais placas de vídeo ele consegue usar. Nulo se ele não respondeu.
Future<List<Gpu>?> findGpus(Device d) async {
  try {
    final r = await Process.run(_exe(d, 'llama', 'letras', 'llama-server'), ['--list-devices'], stdoutEncoding: const Utf8Codec(allowMalformed: true), stderrEncoding: const Utf8Codec(allowMalformed: true)).timeout(const Duration(seconds: 30));
    if (r.exitCode != 0) return null;
    return Gpu.parse('${r.stdout}\n${r.stderr}').where((g) => !g.software).toList();
  } catch (_) {
    return null;
  }
}

/// Modelo de letras: llama.cpp escutando só dentro do celular, com senha nova a cada abertura.
class LyricEngine {
  Process? _p;
  String? _model;
  late int _port;
  late String _key;
  Timer? _rest;
  HttpClientRequest? _request;
  var _cancelled = false;

  Future<void> _start(Device d, File model, Directory work) async {
    final id = '${model.path}|${d.gpu?.id}|${d.threads}';
    if (_p != null && _model == id) return;
    await stop();
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _port = probe.port;
    await probe.close();
    final r = Random.secure();
    _key = List.generate(24, (_) => r.nextInt(36).toRadixString(36)).join();
    final tail = <String>[];
    final p = _p = await _open(_exe(d, 'llama', 'letras', 'llama-server'), ['-m', model.path, '-t', '${d.threads}', '-c', '${desktop ? 6144 : 3072}', '-np', '1', '-b', desktop ? '512' : '256', '--host', '127.0.0.1', '--port', '$_port', '--reasoning-budget', '0', '--no-webui',
      if (desktop) ...['--device', d.gpu?.id ?? 'none'] else if (d.ramMb < 7000) '--no-repack'], work, {'LLAMA_API_KEY': _key, 'LLAMA_CACHE': work.path});
    _model = id;
    int? exit;
    p.exitCode.then((c) {
      exit = c;
      if (identical(_p, p)) _p = null;
    });
    void keep(String l) {
      tail.add(l);
      if (tail.length > 40) tail.removeAt(0);
    }

    for (final s in [p.stdout, p.stderr]) {
      s.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen(keep, onError: (_) {});
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final end = DateTime.now().add(const Duration(minutes: 3));
      while (exit == null && !_cancelled) {
        try {
          final res = await (await client.getUrl(Uri.parse('http://127.0.0.1:$_port/health'))).close();
          await res.drain<void>();
          if (res.statusCode == 200) return;
        } on IOException {/* ainda carregando */}
        if (DateTime.now().isAfter(end)) break;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } finally {
      client.close(force: true);
    }
    final code = exit ?? -9;
    await stop();
    if (_cancelled) throw const Cancelled();
    MusicEngine.lastLog = Log.engineLines(tail);
    Log.add('Motor de letras, código $code: ${MusicEngine.lastLog}');
    throw AiError(explainExit(code, tail, gpu: d.gpu != null));
  }

  Future<String> write({required Device device, required File model, required Directory work, required List<Map<String, String>> messages, int maxTokens = 900, void Function(String)? onText}) async {
    _cancelled = false;
    _rest?.cancel();
    await _start(device, model, work);
    final client = HttpClient(), out = StringBuffer();
    try {
      final q = _request = await client.postUrl(Uri.parse('http://127.0.0.1:$_port/v1/chat/completions'));
      q.headers
        ..contentType = ContentType.json
        ..set('Authorization', 'Bearer $_key');
      q.write(jsonEncode({'messages': messages, 'stream': true, 'max_tokens': maxTokens, 'temperature': 0.8, 'top_p': 0.95, 'repeat_penalty': 1.05, 'chat_template_kwargs': {'enable_thinking': false}}));
      final res = await q.close();
      if (res.statusCode != 200) throw const AiError('O modelo de letras não respondeu. Tente de novo.');
      await for (final line in res.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter())) {
        if (!line.startsWith('data: ') || line == 'data: [DONE]') continue;
        final choices = (jsonDecode(line.substring(6)) as Map)['choices'] as List?;
        if (choices != null && choices.isNotEmpty && (choices.first as Map)['finish_reason'] == 'length') throw const AiError('A letra ficou longa demais para este modelo e seria cortada no fim. A anterior continua valendo: peça uma mudança menor ou edite direto.');
        final piece = choices == null || choices.isEmpty ? null : ((choices.first as Map)['delta'] as Map?)?['content'];
        if (piece is String) {
          out.write(piece);
          onText?.call(out.toString());
        }
      }
      return out.toString();
    } on IOException {
      if (_cancelled) throw const Cancelled();
      throw const AiError('O modelo de letras parou. Se acontecer de novo, feche outros aplicativos ou escolha um modelo mais leve.');
    } finally {
      _request = null;
      client.close(force: true);
      // Libera a memória do celular se a conversa parar.
      _rest = Timer(const Duration(minutes: 3), stop);
    }
  }

  void cancel() {
    _cancelled = true;
    _request?.abort();
    stop();
  }

  Future<void> stop() async {
    _rest?.cancel();
    final p = _p;
    _p = null;
    _model = null;
    if (p == null) return;
    p.kill(ProcessSignal.sigkill);
    await p.exitCode;
  }
}
