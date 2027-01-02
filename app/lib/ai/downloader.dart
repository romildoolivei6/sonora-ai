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

  /// Uma pausa vale até a pessoa pedir para continuar, mesmo entre um arquivo e outro.
  void resume() => _stop = false;

  /// Espera entre tentativas; menor nos testes.
  Duration patience = const Duration(seconds: 2);

  Future<void> fetch(ModelFile f, {required void Function(int got) onBytes, void Function()? onVerify}) async {
    if (_stop) throw const Cancelled();
    if (has(f)) return;
    try {
      dir.createSync(recursive: true);
    } on FileSystemException {
      throw AiError('Não consegui usar a pasta dos modelos: ${dir.path}');
    }
    var failures = 0, last = part(f).existsSync() ? part(f).lengthSync() : 0;
    while (true) {
      try {
        await _once(f, onBytes);
        break;
      } on AiError {
        rethrow;
      } catch (_) {
        if (_stop) throw const Cancelled();
        // Enquanto chega alguma coisa, vale insistir: só desiste depois de várias quedas seguidas sem avanço.
        final have = part(f).existsSync() ? part(f).lengthSync() : 0;
        failures = have > last ? 1 : failures + 1;
        last = have;
        if (failures > 6) throw const AiError('O download parou por falta de conexão. Ele continua de onde parou quando você tocar em Continuar.');
        await Future<void>.delayed(patience * failures);
        if (_stop) throw const Cancelled();
      }
    }
    onVerify?.call();
    final hash = await _hash(part(f).path);
    if (hash != f.sha256) {
      await _patient(() async => part(f).deleteSync());
      throw const AiError('Um arquivo chegou com defeito e foi apagado. Tente baixar de novo.');
    }
    await _patient(() => part(f).rename(file(f).path));
  }

  static Future<String> _hash(String path) => Isolate.run(() async => (await sha256.bind(File(path).openRead()).first).toString());

  /// O antivírus costuma segurar por alguns segundos um arquivo recém-gravado.
  Future<void> _patient(Future<void> Function() job) async {
    for (var i = 1; ; i++) {
      try {
        return await job();
      } on FileSystemException {
        if (i == 8) throw const AiError('O arquivo terminou de baixar, mas outro programa está usando ele, talvez o antivírus. Toque em Continuar daqui a pouco: nada será baixado de novo.');
        await Future<void>.delayed(patience * 0.5 * i);
      }
    }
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
      if (const {401, 403, 404, 410, 416, 451}.contains(r.statusCode)) throw const AiError('Este modelo não está disponível no servidor agora. Não é a sua internet: tente outro modelo ou volte mais tarde.');
      if (r.statusCode != 200 && r.statusCode != 206) throw HttpException('HTTP ${r.statusCode}');
      if (r.contentLength >= 0 && have + r.contentLength != f.size) throw const AiError('O arquivo no servidor não é o esperado, então não baixei. Procure uma versão nova do Sonora.');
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
    } on FileSystemException catch (e) {
      // 28 no Android e no Linux; 112 e 39 no Windows: disco cheio.
      throw AiError(const {28, 112, 39}.contains(e.osError?.errorCode) ? 'Não há espaço livre para este modelo.' : 'Não consegui gravar o modelo na pasta. Verifique se ela ainda existe e se outro programa não está usando o arquivo.');
    } finally {
      try {
        await sink?.close();
      } catch (_) {/* o erro original já está a caminho */}
      client.close(force: true);
    }
  }

  /// Muda a pasta dos modelos e leva junto o que já foi baixado. Só apaga os originais depois de [commit] guardar a pasta nova.
  Future<void> moveTo(Directory target, {required Future<void> Function() commit, void Function(String name)? onFile}) async {
    if (target.absolute.path == dir.absolute.path) return;
    final names = {for (final m in aiModels) for (final f in m.files) ...[f.name, '${f.name}.parcial']}, done = <File>[];
    try {
      target.createSync(recursive: true);
      for (final f in dir.existsSync() ? dir.listSync().whereType<File>().where((f) => names.contains(f.uri.pathSegments.last)).toList() : const <File>[]) {
        final name = f.uri.pathSegments.last, to = File('${target.path}${Platform.pathSeparator}$name');
        onFile?.call(name);
        if (!to.existsSync() || to.lengthSync() != f.lengthSync()) {
          final copy = File('${to.path}.copiando');
          await f.copy(copy.path);
          if (copy.lengthSync() != f.lengthSync()) throw const FileSystemException('cópia incompleta');
          await _patient(() => copy.rename(to.path));
        }
        done.add(f);
      }
    } on FileSystemException {
      throw const AiError('Não consegui copiar os modelos para a pasta nova. Verifique o espaço livre. A pasta antiga continua valendo.');
    }
    await commit();
    dir = target;
    for (final f in done) {
      try {
        f.deleteSync();
      } on FileSystemException {/* fica uma cópia a mais, sem prejuízo */}
    }
  }

  /// Espaço ocupado por downloads que ficaram pela metade.
  int partial(AiModel m) => m.files.fold(0, (n, f) => n + (part(f).existsSync() ? part(f).lengthSync() : 0));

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
