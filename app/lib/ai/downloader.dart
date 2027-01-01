import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import 'engines.dart';
import 'models.dart';

/// Baixa os modelos com retomada e confere cada arquivo antes de usar.
class Downloader {
  Downloader(this.dir, {String Function(ModelFile)? urlOf}) : _url = urlOf ?? ((f) => f.url);
  Directory dir;
  final String Function(ModelFile) _url;
  var _stop = false;
  HttpClient? _client;

  File file(ModelFile f) => File('${dir.path}/${f.name}');
  File part(ModelFile f) => File('${dir.path}/${f.name}.parcial');
  bool has(ModelFile f) => file(f).existsSync() && file(f).lengthSync() == f.size;
  bool ready(AiModel m) => m.files.every(has);
  int missing(Iterable<ModelFile> files) => {for (final f in files) f.name: f}.values.where((f) => !has(f)).fold(0, (n, f) => n + f.size - (part(f).existsSync() ? part(f).lengthSync() : 0));

  void pause() {
    _stop = true;
    _client?.close(force: true);
  }

  Future<void> fetch(ModelFile f, {required void Function(int got) onBytes, void Function()? onVerify}) async {
    _stop = false;
    if (has(f)) return;
    dir.createSync(recursive: true);
    var failures = 0;
    while (true) {
      try {
        await _once(f, onBytes);
        break;
      } on AiError {
        rethrow;
      } catch (_) {
        if (_stop) throw const Cancelled();
        if (++failures > 6) throw const AiError('O download parou por falta de conexão. Ele continua de onde parou quando você tocar em Continuar.');
        await Future<void>.delayed(Duration(seconds: 2 * failures));
        if (_stop) throw const Cancelled();
      }
    }
    onVerify?.call();
    final path = part(f).path, hash = await Isolate.run(() async => (await sha256.bind(File(path).openRead()).first).toString());
    if (hash != f.sha256) {
      part(f).deleteSync();
      throw const AiError('Um arquivo chegou com defeito e foi apagado. Tente baixar de novo.');
    }
    await part(f).rename(file(f).path);
  }

  Future<void> _once(ModelFile f, void Function(int) onBytes) async {
    final tmp = part(f);
    var have = tmp.existsSync() ? tmp.lengthSync() : 0;
    if (have > f.size) {
      tmp.deleteSync();
      have = 0;
    }
    if (have == f.size) return;
    final client = _client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    IOSink? sink;
    try {
      final q = await client.getUrl(Uri.parse(_url(f)));
      if (have > 0) q.headers.set('Range', 'bytes=$have-');
      final r = await q.close().timeout(const Duration(seconds: 40));
      if (r.statusCode == 200 && have > 0) have = 0; // o servidor ignorou a retomada: começa de novo
      if (r.statusCode != 200 && r.statusCode != 206) throw HttpException('HTTP ${r.statusCode}');
      sink = tmp.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      var got = have;
      await for (final chunk in r.timeout(const Duration(seconds: 40))) {
        sink.add(chunk);
        got += chunk.length;
        onBytes(got);
        if (got % (4 << 20) < chunk.length) await sink.flush();
      }
      await sink.close();
      sink = null;
      if (got != f.size) throw const HttpException('incompleto');
    } on FileSystemException {
      throw const AiError('Não há espaço livre para este modelo.');
    } finally {
      try {
        await sink?.close();
      } catch (_) {/* o erro original já está a caminho */}
      client.close(force: true);
    }
  }

  /// Muda a pasta dos modelos e leva junto o que já foi baixado.
  Future<void> moveTo(Directory target, {void Function(String name)? onFile}) async {
    if (target.absolute.path == dir.absolute.path) return;
    target.createSync(recursive: true);
    final files = dir.existsSync() ? dir.listSync().whereType<File>().where((f) => RegExp(r'\.(gguf|parcial)$').hasMatch(f.path)).toList() : <File>[];
    final done = <File>[];
    for (final f in files) {
      final name = f.uri.pathSegments.last, to = File('${target.path}${Platform.pathSeparator}$name');
      onFile?.call(name);
      try {
        if (to.existsSync() && to.lengthSync() == f.lengthSync()) {
          done.add(f);
          continue;
        }
        await f.copy(to.path);
        done.add(f);
      } on FileSystemException {
        throw const AiError('Não consegui copiar os modelos para a pasta nova. Verifique o espaço livre. A pasta antiga continua valendo.');
      }
    }
    dir = target;
    for (final f in done) {
      f.deleteSync();
    }
  }

  /// Apaga um modelo, mantendo as partes que outro modelo baixado ainda usa.
  void delete(AiModel m) {
    final keep = {for (final o in aiModels) if (o.id != m.id && has(o.main)) for (final f in o.files) f.name};
    for (final f in m.files.where((f) => !keep.contains(f.name))) {
      for (final x in [file(f), part(f)]) {
        if (x.existsSync()) x.deleteSync();
      }
    }
  }
}
