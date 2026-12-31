import 'package:flutter/services.dart';

/// Funções do Android escritas em Kotlin (MainActivity.kt).
class Native {
  static const _ch = MethodChannel('sonora/native');

  /// Abre o seletor do sistema e copia o arquivo escolhido. Nulo se a pessoa desistir.
  static Future<({String path, String name})?> pickFile(List<String> mimeTypes) async {
    final r = await _ch.invokeMapMethod<String, String>('pickFile', {'types': mimeTypes});
    return r == null ? null : (path: r['path']!, name: r['name']!);
  }

  static Future<void> saveToDownloads(String path, String name, String mime) =>
      _ch.invokeMethod('saveToDownloads', {'path': path, 'name': name, 'mime': mime});

  /// [app]: whatsapp, telegram ou nulo para o menu do Android. Devolve false se o app não estiver instalado.
  static Future<bool> share(String path, String mime, {String? app, String? text}) async =>
      await _ch.invokeMethod<bool>('share', {'path': path, 'mime': mime, 'app': app, 'text': text}) ?? false;

  /// Decodifica o áudio e grava o desenho da onda e do espectro em [out].
  static Future<int> analyze(String path, String out) async => await _ch.invokeMethod<int>('analyze', {'path': path, 'out': out}) ?? 0;

  static Future<void> zip(String dir, List<String> entries, String out) => _ch.invokeMethod('zip', {'dir': dir, 'entries': entries, 'out': out});
  static Future<void> unzip(String file, String dir) => _ch.invokeMethod('unzip', {'file': file, 'dir': dir});

  static Future<void> installApk(String path) => _ch.invokeMethod('installApk', {'path': path});
  static Future<void> openUrl(String url) => _ch.invokeMethod('openUrl', {'url': url});

  /// Pede a permissão de notificações quando o Android exigir.
  static Future<bool> askNotifications() async => await _ch.invokeMethod<bool>('askNotifications') ?? false;

  /// Acompanha a tarefa mesmo com o aplicativo fechado e avisa quando terminar.
  static Future<void> watchTask(String id, String url, String title) => _ch.invokeMethod('watchTask', {'id': id, 'url': url, 'title': title});
  static Future<void> unwatchTask(String id) => _ch.invokeMethod('unwatchTask', {'id': id});
}
