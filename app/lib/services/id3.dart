import 'dart:convert';
import 'dart:typed_data';

/// Etiquetas ID3v2.3 no começo do MP3: título, artista, estilo, letra e capa.
Uint8List withTags(List<int> mp3, {required String title, String artist = 'Sonora', String genre = '', String lyrics = '', List<int>? coverPng}) {
  List<int> utf16(String s) => [0xFF, 0xFE, for (final u in s.codeUnits) ...[u & 0xFF, u >> 8]];
  final body = BytesBuilder();
  void frame(String id, List<int> data) {
    final n = data.length;
    body..add(ascii.encode(id))..add([n >> 24 & 0xFF, n >> 16 & 0xFF, n >> 8 & 0xFF, n & 0xFF, 0, 0])..add(data);
  }

  void text(String id, String v) => v.isEmpty ? null : frame(id, [1, ...utf16(v)]);
  text('TIT2', title);
  text('TPE1', artist);
  text('TCON', genre);
  frame('COMM', [1, ...ascii.encode('por'), ...utf16(''), 0, 0, ...utf16('Criada com inteligência artificial no Sonora AI')]);
  if (lyrics.isNotEmpty) frame('USLT', [1, ...ascii.encode('por'), ...utf16(''), 0, 0, ...utf16(lyrics)]);
  if (coverPng != null) frame('APIC', [0, ...ascii.encode('image/png'), 0, 3, 0, ...coverPng]);
  final n = body.length;
  return (BytesBuilder()..add(ascii.encode('ID3'))..add([3, 0, 0, n >> 21 & 0x7F, n >> 14 & 0x7F, n >> 7 & 0x7F, n & 0x7F])..add(body.takeBytes())..add(mp3)).takeBytes();
}
