import 'dart:convert';
import 'dart:io';

import '../ai/downloader.dart';
import '../ai/engines.dart';
import '../ai/models.dart';
import '../core/platform.dart';
import '../core/util.dart';

const updateRepo = 'romildoolivei6/sonora-ai';

class Release {
  const Release(this.version, this.notes, this.file, this.url);
  final String version, notes, url;
  final ModelFile file;
}

/// Consulta as versões publicadas no GitHub. Só roda quando a pessoa pede.
Future<Release?> checkUpdate(String installed) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  final Map<String, dynamic> j;
  try {
    final q = await client.getUrl(Uri.parse('https://api.github.com/repos/$updateRepo/releases/latest'));
    q.headers.set('User-Agent', 'SonoraAI');
    final r = await q.close();
    final body = await utf8.decodeStream(r);
    if (r.statusCode == 404) throw const AiError('Ainda não há versões publicadas para consultar.');
    if (r.statusCode != 200) throw const AiError('Não consegui consultar as atualizações. Tente mais tarde.');
    j = jsonDecode(body) as Map<String, dynamic>;
  } on IOException {
    throw const AiError('Sem conexão para consultar as atualizações.');
  } finally {
    client.close(force: true);
  }
  final version = (j['tag_name'] as String).replaceFirst('v', '');
  if (compareVersions(version, installed) <= 0) return null;
  final apk = (j['assets'] as List).cast<Map<String, dynamic>>().where((a) => (a['name'] as String).endsWith(desktop ? '-Setup.exe' : '.apk')).firstOrNull;
  final hash = (apk?['digest'] as String? ?? '').replaceFirst('sha256:', '');
  if (apk == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) throw const AiError('A versão nova foi anunciada, mas o arquivo ainda não pode ser conferido.');
  return Release(version, (j['body'] as String? ?? '').trim(), ModelFile(desktop ? 'SonoraAI-$version-Setup.exe' : 'sonora-$version.apk', '', apk['size'] as int, hash), apk['browser_download_url'] as String);
}

Future<String> downloadUpdate(Release r, Directory dir, void Function(double) onProgress) async {
  final d = Downloader(dir, urlOf: (_) => r.url);
  await d.fetch(r.file, onBytes: (n) => onProgress(n / r.file.size));
  return d.file(r.file).path;
}
