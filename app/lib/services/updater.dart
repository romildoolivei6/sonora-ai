import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../core/util.dart';
import '../data/api.dart';

/// Repositório público onde as versões são publicadas.
const updateRepo = String.fromEnvironment('SONORA_REPO', defaultValue: 'romildoolivei6/sonora-ai');

class Release {
  const Release({required this.version, required this.notes, required this.url, required this.sha256, required this.size});
  final String version, notes, url, sha256;
  final int size;
}

class Updater {
  Updater({Dio? dio}) : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 60)));
  final Dio _dio;

  /// A versão nova, ou nulo se a instalada já é a mais recente.
  Future<Release?> check(String installed) async {
    final Map<String, dynamic> j;
    try {
      j = (await _dio.get<Map<String, dynamic>>('https://api.github.com/repos/$updateRepo/releases/latest',
          options: Options(headers: {'Accept': 'application/vnd.github+json'}))).data!;
    } on DioException catch (e) {
      throw ApiError(e.response?.statusCode == 404
          ? 'Ainda não há versões publicadas para consultar.'
          : 'Não consegui consultar as atualizações. Tente mais tarde.');
    }
    final version = (j['tag_name'] as String).replaceFirst('v', '');
    if (compareVersions(version, installed) <= 0) return null;
    final assets = (j['assets'] as List).cast<Map<String, dynamic>>();
    final apk = assets.where((a) => (a['name'] as String).endsWith('.apk')).firstOrNull;
    if (apk == null) throw const ApiError('A versão nova foi anunciada, mas o arquivo ainda não está disponível.');
    var hash = (apk['digest'] as String? ?? '').replaceFirst('sha256:', '');
    if (hash.isEmpty) {
      final sums = assets.where((a) => a['name'] == 'SHA256SUMS.txt').firstOrNull;
      if (sums != null) {
        final text = (await _dio.get<String>(sums['browser_download_url'] as String, options: Options(responseType: ResponseType.plain))).data!;
        hash = text.split('\n').where((l) => l.trim().endsWith(apk['name'] as String)).map((l) => l.trim().split(RegExp(r'\s+')).first).firstOrNull ?? '';
      }
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      throw const ApiError('A versão nova não traz o código de verificação. Por segurança, não vou baixar.');
    }
    return Release(version: version, notes: (j['body'] as String? ?? '').trim(), url: apk['browser_download_url'] as String, sha256: hash, size: apk['size'] as int);
  }

  /// Baixa e confere o arquivo. Se não bater com o publicado, apaga.
  Future<String> download(Release r, String dir, void Function(double) onProgress) async {
    final path = '$dir/sonora-${r.version}.apk';
    try {
      await _dio.download(r.url, path, onReceiveProgress: (a, b) => onProgress(b > 0 ? a / b : 0));
    } on DioException {
      throw const ApiError('O download foi interrompido. Tente de novo.');
    }
    if ((await sha256.bind(File(path).openRead()).first).toString() != r.sha256) {
      File(path).deleteSync();
      throw const ApiError('O arquivo baixado não confere com o publicado e foi apagado.');
    }
    return path;
  }
}
