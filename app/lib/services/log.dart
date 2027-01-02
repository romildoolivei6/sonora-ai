import 'dart:io';

/// Registro de erros, só neste aparelho. Nunca recebe letras, conversas nem pedidos.
class Log {
  static File? _file;
  static const _max = 200 * 1024;

  static void open(String folder) => _file = File('$folder${Platform.pathSeparator}registro.txt');

  /// Um arquivo na mesma pasta do registro, que é a pasta de dados.
  static File? beside(String name) => _file == null ? null : File('${_file!.parent.path}${Platform.pathSeparator}$name');

  static void add(String what) {
    try {
      final f = _file;
      if (f == null) return;
      if (f.existsSync() && f.lengthSync() > _max) {
        final text = f.readAsStringSync();
        f.writeAsStringSync(text.substring(text.length ~/ 2));
      }
      f.writeAsStringSync('${DateTime.now().toIso8601String().substring(0, 19)}  ${_private(what)}\n', mode: FileMode.append);
    } catch (_) {/* o registro nunca pode atrapalhar o aplicativo */}
  }

  static void error(String where, Object e, [StackTrace? s]) => add('$where: $e${s == null ? '' : '\n${s.toString().split('\n').take(8).join('\n')}'}');

  /// Do que o motor escreveu, guarda só as linhas técnicas: as outras podem trazer a letra.
  static String engineLines(List<String> lines) => lines.where((l) => RegExp(r'error|fail|fatal|vk::|vulkan|memory|OOM|assert|abort|cannot|device|ggml|load', caseSensitive: false).hasMatch(l) && l.length < 300).join('\n');

  static String _private(String s) {
    final home = Platform.environment['USERPROFILE'];
    return home == null || home.isEmpty ? s : s.replaceAll(home, '%USERPROFILE%').replaceAll(home.replaceAll('\\', '/'), '%USERPROFILE%');
  }

  static String tail([int chars = 6000]) {
    try {
      final t = _file?.readAsStringSync() ?? '';
      return t.length <= chars ? t : t.substring(t.length - chars);
    } catch (_) {
      return '';
    }
  }
}
