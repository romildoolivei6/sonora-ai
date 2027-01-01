import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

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

/// Interpreta as linhas do ACE-Step: 8 etapas de criação e depois os blocos de áudio.
class ProgressReader {
  ProgressReader(this.seconds);
  final int seconds;

  /// Parte do tempo total gasta na criação, medida em ARM. O resto é a montagem do áudio.
  static const _createShare = 0.5;
  Progress? read(String line) {
    final step = RegExp(r'\[DiT\] Step (\d+)/(\d+)').firstMatch(line);
    if (step != null) {
      final a = int.parse(step.group(1)!), b = int.parse(step.group(2)!);
      return Progress(0.03 + (_createShare - 0.03) * a / b, 'Criando a música');
    }
    if (line.contains('[VAE]') && line.contains('Loaded')) return const Progress(_createShare, 'Montando o áudio');
    final tile = RegExp(r'\[VAE\] Tile (\d+)/(\d+)').firstMatch(line);
    if (tile != null) return Progress(_createShare + (0.99 - _createShare) * int.parse(tile.group(1)!) / int.parse(tile.group(2)!), 'Montando o áudio');
    return line.contains('[TextEncoder]') || line.contains('Load TextEnc') ? const Progress(0.02, 'Lendo a letra') : null;
  }
}

/// ACE-Step 1.5 em C++, executado como processo separado. Um travamento dele não derruba o aplicativo.
class MusicEngine {
  Process? _p;
  var _cancelled = false;
  bool get busy => _p != null;

  Future<File> generate({required Device device, required Directory models, required Directory work, required Map<String, dynamic> request, required void Function(Progress) onProgress}) async {
    _cancelled = false;
    final req = File('${work.path}/musica.json')..writeAsStringSync(jsonEncode(request));
    final reader = ProgressReader(request['duration'] as int), tail = <String>[];
    // Blocos menores usam menos memória e demoram um pouco mais.
    final chunk = device.ramMb < 5200 ? 256 : 384;
    final p = _p = await Process.start('${device.libDir}/libace_v${device.level}.so', ['--models', models.path, '--request', req.path, '--vae-chunk', '$chunk', '--vae-overlap', '24'],
        workingDirectory: work.path, environment: {'ACE_THREADS': '${device.threads}', 'TMPDIR': work.path, 'HOME': work.path});
    try {
      p.stdout.drain<void>();
      await for (final line in p.stderr.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter())) {
        tail.add(line);
        if (tail.length > 40) tail.removeAt(0);
        final now = reader.read(line);
        if (now != null) onProgress(now);
      }
      final code = await p.exitCode;
      if (_cancelled) throw const Cancelled();
      final out = File('${work.path}/musica0.mp3');
      if (code == 0 && out.existsSync() && out.lengthSync() > 1000) return out;
      throw AiError(explainExit(code, tail));
    } finally {
      _p = null;
    }
  }

  void cancel() {
    _cancelled = true;
    _p?.kill(ProcessSignal.sigkill);
  }
}

String explainExit(int code, List<String> tail) {
  final text = tail.join('\n');
  if (code == -9 || code == 137 || text.contains('OOM') || text.contains('failed to alloc')) return 'Faltou memória no celular. Feche outros aplicativos ou escolha um modelo mais leve em Modelos de IA.';
  if (text.contains('cannot load') || text.contains('Mmap failed') || text.contains('registry needs')) return 'Um arquivo do modelo está com problema. Apague o modelo e baixe de novo em Modelos de IA.';
  if (code == -4) return 'O processador deste celular não é compatível com o motor de música.';
  return 'O motor parou antes de terminar (código $code). Tente de novo.';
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
    if (_p != null && _model == model.path) return;
    await stop();
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _port = probe.port;
    await probe.close();
    final r = Random.secure();
    _key = List.generate(24, (_) => r.nextInt(36).toRadixString(36)).join();
    final tail = <String>[];
    final p = _p = await Process.start('${d.libDir}/libllama_v${d.level}.so', ['-m', model.path, '-t', '${d.threads}', '-c', '3072', '-np', '1', '-b', '256', '--host', '127.0.0.1', '--port', '$_port', '--reasoning-budget', '0', '--no-webui', if (d.ramMb < 7000) '--no-repack'],
        workingDirectory: work.path, environment: {'LLAMA_API_KEY': _key, 'TMPDIR': work.path, 'HOME': work.path, 'LLAMA_CACHE': work.path});
    _model = model.path;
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
    throw AiError(explainExit(code, tail));
  }

  Future<String> write({required Device device, required File model, required Directory work, required List<Map<String, String>> messages, void Function(String)? onText}) async {
    _cancelled = false;
    _rest?.cancel();
    await _start(device, model, work);
    final client = HttpClient(), out = StringBuffer();
    try {
      final q = _request = await client.postUrl(Uri.parse('http://127.0.0.1:$_port/v1/chat/completions'));
      q.headers
        ..contentType = ContentType.json
        ..set('Authorization', 'Bearer $_key');
      q.write(jsonEncode({'messages': messages, 'stream': true, 'max_tokens': 900, 'temperature': 0.8, 'top_p': 0.95, 'repeat_penalty': 1.05, 'chat_template_kwargs': {'enable_thinking': false}}));
      final res = await q.close();
      if (res.statusCode != 200) throw const AiError('O modelo de letras não respondeu. Tente de novo.');
      await for (final line in res.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter())) {
        if (!line.startsWith('data: ') || line == 'data: [DONE]') continue;
        final choices = (jsonDecode(line.substring(6)) as Map)['choices'] as List?;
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
