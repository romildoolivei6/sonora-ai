import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Funções do sistema. No Android, em MainActivity.kt e WorkService.kt; no Windows, em native_channel.cpp.
class Native {
  static const _ch = MethodChannel('sonora/native');

  static Future<Map<String, dynamic>> device({String path = ''}) async => (await _ch.invokeMapMethod<String, dynamic>('device', {'path': path}))!;

  /// Energia média de cada 1024 amostras do áudio, para desenhar a onda da música. Nulo se não der para ler.
  static Future<List<double>?> levels(String path) => _ch.invokeMethod<Float64List>('levels', {'path': path});

  // --- só no Android ---
  static Future<bool> metered() async => await _ch.invokeMethod<bool>('metered') ?? false;

  // --- só no Windows ---
  /// A pessoa desligou as animações do Windows.
  static Future<bool> calm() async => await _ch.invokeMethod<bool>('calm') ?? false;
  static Future<String> downloads() async => await _ch.invokeMethod<String>('downloads') ?? '';
  static Future<String?> pickFolder(String title) async => _filled(await _ch.invokeMethod<String>('pickFolder', {'title': title}));
  static Future<String?> pickSave(String name, String ext) async => _filled(await _ch.invokeMethod<String>('pickSave', {'name': name, 'ext': ext}));
  static Future<void> reveal(String path) => _ch.invokeMethod('reveal', {'path': path});
  static Future<void> openFolder(String path) => _ch.invokeMethod('openFolder', {'path': path});

  /// O motor com este número de processo termina junto com o aplicativo.
  static Future<void> guard(int pid) => _ch.invokeMethod('guard', {'pid': pid});
  static String? _filled(String? s) => s == null || s.isEmpty ? null : s;

  /// Copia para [folder] sem sobrescrever nada. Devolve o caminho final.
  static Future<String> copyTo(String path, String folder, String name) async {
    final dot = name.lastIndexOf('.'), base = name.substring(0, dot), ext = name.substring(dot);
    var to = File('$folder${Platform.pathSeparator}$name');
    for (var n = 2; to.existsSync(); n++) {
      to = File('$folder${Platform.pathSeparator}$base ($n)$ext');
    }
    await to.parent.create(recursive: true);
    await File(path).copy(to.path);
    return to.path;
  }

  static Future<void> saveToDownloads(String path, String name, String mime) => _ch.invokeMethod('saveToDownloads', {'path': path, 'name': name, 'mime': mime});

  /// Abre o menu de compartilhar do Android.
  static Future<void> share(String path, String mime) => _ch.invokeMethod('share', {'path': path, 'mime': mime});
  static Future<void> openUrl(String url) => _ch.invokeMethod('openUrl', {'url': url});
  static Future<void> installApk(String path) => _ch.invokeMethod('installApk', {'path': path});
  static Future<bool> askNotifications() async => await _ch.invokeMethod<bool>('askNotifications') ?? false;

  /// Mantém o trabalho vivo com o aplicativo fora da tela. [percent] nulo: sem andamento conhecido.
  static Future<void> working(String title, String text, int? percent) => _ch.invokeMethod('working', {'title': title, 'text': text, 'percent': percent ?? -1});
  static Future<void> idle() => _ch.invokeMethod('idle');

  /// Aviso de que terminou. Só aparece se o aplicativo não estiver na tela.
  static Future<void> finished(String title, String text) => _ch.invokeMethod('finished', {'title': title, 'text': text});
}
