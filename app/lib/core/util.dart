import 'dart:math';

final _random = Random.secure();

/// UUID v4. Criado no aparelho para que reenviar um pedido não gere cobrança dupla.
String newId() {
  final b = List.generate(16, (_) => _random.nextInt(256));
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

int nowMs() => DateTime.now().millisecondsSinceEpoch;

String formatDuration(int ms) {
  final s = (ms / 1000).round();
  final rest = '${(s ~/ 60) % 60}'.padLeft(s >= 3600 ? 2 : 1, '0');
  final tail = '$rest:${'${s % 60}'.padLeft(2, '0')}';
  return s >= 3600 ? '${s ~/ 3600}:$tail' : tail;
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  final mb = bytes / (1024 * 1024);
  if (mb < 1024) return '${mb.toStringAsFixed(1).replaceAll('.', ',')} MB';
  return '${(mb / 1024).toStringAsFixed(1).replaceAll('.', ',')} GB';
}

const _months = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

String formatDate(int ms, {DateTime? now}) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final n = now ?? DateTime.now();
  final days = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
  final time = '${'${d.hour}'.padLeft(2, '0')}:${'${d.minute}'.padLeft(2, '0')}';
  if (days == 0) return 'Hoje, $time';
  if (days == 1) return 'Ontem, $time';
  return '${d.day} ${_months[d.month - 1]}${d.year == n.year ? '' : ' ${d.year}'}';
}

String plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';

const _accents = {'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'é': 'e', 'ê': 'e', 'è': 'e', 'í': 'i', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ú': 'u', 'ü': 'u', 'ç': 'c', 'ñ': 'n'};

/// Texto sem acento e em minúsculas, para a pesquisa.
String fold(String s) => s.toLowerCase().split('').map((c) => _accents[c] ?? c).join();

String safeFileName(String title, String ext) {
  final base = title.replaceAll(RegExp(r'[^\p{L}\p{N} \-_.]', unicode: true), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final name = base.isEmpty || RegExp(r'^\.+$').hasMatch(base) ? 'musica' : base;
  return '${name.length > 80 ? name.substring(0, 80).trim() : name}.$ext';
}

/// Compara versões no formato 1.2.3. Positivo quando [a] é mais nova.
int compareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.replaceFirst(RegExp('^v'), '').split(RegExp(r'[+-]')).first.split('.').map((x) => int.tryParse(x) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < max(x.length, y.length); i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Endereço do servidor normalizado, ou mensagem de erro.
/// HTTP sem criptografia só é aceito em rede local ou VPN; na internet, exige HTTPS.
({String? url, String? error}) checkServerUrl(String raw) {
  var text = raw.trim();
  if (text.isEmpty) return (url: null, error: 'Digite o endereço do servidor.');
  if (!text.contains('://')) {
    final host = text.split(RegExp('[/:]')).first;
    text = '${isPrivateHost(host) ? 'http' : 'https'}://$text';
  }
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty || !['http', 'https'].contains(uri.scheme)) {
    return (url: null, error: 'Endereço inválido. Exemplo: 192.168.0.10:8080');
  }
  if (uri.scheme == 'http' && !isPrivateHost(uri.host)) {
    return (url: null, error: 'Fora da sua rede, o endereço precisa começar com https:// para proteger sua senha.');
  }
  final path = uri.path.replaceAll(RegExp(r'/+$'), '');
  return (url: '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}$path', error: null);
}

bool isPrivateHost(String host) {
  if (host == 'localhost' || host.endsWith('.local') || host.endsWith('.lan') || host.endsWith('.ts.net')) return true;
  final parts = host.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) return false;
  final a = parts[0]!, b = parts[1]!;
  return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31) || (a == 100 && b >= 64 && b <= 127);
}
