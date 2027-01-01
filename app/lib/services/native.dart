import 'package:flutter/services.dart';

/// Funções do Android escritas em Kotlin (MainActivity.kt e WorkService.kt).
class Native {
  static const _ch = MethodChannel('sonora/native');

  static Future<Map<String, dynamic>> device() async => (await _ch.invokeMapMethod<String, dynamic>('device'))!;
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
