import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/state.dart';
import 'cover_art.dart';
import 'native.dart';

/// Pontos guardados por música. A tela junta vizinhos conforme a largura.
const wavePoints = 240;
const _chunk = 1024;

/// Volume ao longo da música, de 0 a 1, medido no próprio arquivo de áudio.
/// Nulo se o arquivo não puder ser lido: a tela mostra então uma barra comum, nunca uma onda inventada.
final waveProvider = FutureProvider.family<List<double>?, String>((ref, file) {
  final paths = ref.read(bootProvider).paths, queue = ref.read(_queueProvider);
  return queue.last = queue.last.then((_) => _load(paths, file));
});

/// Uma música por vez, para não disputar o processador.
final _queueProvider = Provider((_) => [Future<List<double>?>.value()]);

Future<List<double>?> _load(Paths paths, String file) async {
  try {
    final dir = Directory('${paths.cache}${Platform.pathSeparator}ondas'), saved = File('${dir.path}${Platform.pathSeparator}$file.bin'), audio = paths.audio(file);
    if (saved.existsSync()) {
      final b = saved.readAsBytesSync();
      if (b.length == wavePoints) return [for (final v in b) v / 255];
    }
    if (!File(audio).existsSync()) return null;
    final points = wavePointsOf(file.endsWith('.wav') ? await Isolate.run(() => wavLevels(audio)) : await Native.levels(audio));
    if (points == null) return null;
    dir.createSync(recursive: true);
    saved.writeAsBytesSync([for (final v in points) (v * 255).round()]);
    return points;
  } catch (_) {
    return null;
  }
}

/// Junta a energia média de cada pedaço do áudio em [wavePoints] volumes, proporcionais aos trechos mais fortes.
List<double>? wavePointsOf(List<double>? energy) {
  if (energy == null || energy.length < 8) return null;
  final n = energy.length, out = [
    for (var i = 0; i < wavePoints; i++) () {
      final a = i * n ~/ wavePoints, b = max(a + 1, (i + 1) * n ~/ wavePoints);
      var sum = 0.0;
      for (var k = a; k < b; k++) {
        sum += energy[k];
      }
      return sqrt(sum / (b - a));
    }(),
  ];
  // Um estouro isolado não pode achatar o resto: os 3% mais fortes ficam no topo.
  final top = ([...out]..sort())[(wavePoints * 0.97).floor()];
  return top < 1e-5 || !top.isFinite ? null : [for (final v in out) min(1, v / top)];
}

/// Energia média de cada pedaço de um WAV de 16, 24 ou 32 bits.
List<double>? wavLevels(String path) {
  final f = File(path).openSync();
  try {
    final total = f.lengthSync();
    ByteData head(int n) => ByteData.sublistView(f.readSync(n));
    if (total < 44 || head(12).getUint32(8) != 0x57415645) return null; // "WAVE"
    var format = 0, channels = 0, bits = 0;
    while (f.positionSync() + 8 <= total) {
      final h = head(8), id = h.getUint32(0), size = h.getUint32(4, Endian.little), at = f.positionSync();
      if (id == 0x666D7420) { // "fmt "
        final d = head(size);
        format = d.getUint16(0, Endian.little);
        channels = d.getUint16(2, Endian.little);
        bits = d.getUint16(14, Endian.little);
        if (format == 0xFFFE && size >= 26) format = d.getUint16(24, Endian.little);
      } else if (id == 0x64617461) { // "data"
        if (channels == 0 || !const {16, 24, 32}.contains(bits) || !const {1, 3}.contains(format)) return null;
        final step = bits ~/ 8, block = step * channels * _chunk, out = <double>[];
        var left = min(size, total - at);
        while (left >= step * channels) {
          final d = head(min(block, left)), n = d.lengthInBytes ~/ step;
          left -= d.lengthInBytes;
          var sum = 0.0;
          for (var i = 0; i < n; i++) {
            final o = i * step, v = switch (bits) {
              16 => d.getInt16(o, Endian.little) / 32768,
              24 => (d.getInt8(o + 2) * 65536 + d.getUint16(o, Endian.little)) / 8388608,
              _ => format == 3 ? d.getFloat32(o, Endian.little) : d.getInt32(o, Endian.little) / 2147483648,
            };
            sum += v * v;
          }
          out.add(sum / n);
        }
        return out;
      }
      f.setPositionSync(at + size + (size & 1));
    }
    return null;
  } finally {
    f.closeSync();
  }
}

/// Cor mais marcante da capa, para a luz em volta do player.
final toneProvider = FutureProvider.family<ui.Color, (String, String?)>((ref, key) async {
  final (id, cover) = key;
  try {
    if (cover != null) {
      final codec = await ui.instantiateImageCodec(await File(ref.read(bootProvider).paths.cover(cover)).readAsBytes(), targetWidth: 24, targetHeight: 24);
      final image = (await codec.getNextFrame()).image, data = (await image.toByteData())!;
      image.dispose();
      codec.dispose();
      return strongestColor(data) ?? coverTone(coverSeed(id));
    }
  } catch (_) {/* sem a imagem, vale a cor da capa desenhada */}
  return coverTone(coverSeed(id));
});

/// Agrupa os pontos por matiz e devolve a média do grupo com mais cor.
ui.Color? strongestColor(ByteData rgba) {
  final sums = List.generate(12, (_) => [0.0, 0.0, 0.0, 0.0]);
  for (var i = 0; i + 3 < rgba.lengthInBytes; i += 4) {
    final r = rgba.getUint8(i), g = rgba.getUint8(i + 1), b = rgba.getUint8(i + 2), hi = max(r, max(g, b)), c = hi - min(r, min(g, b));
    if (c < 24) continue;
    final h = hi == r ? (g - b) / c % 6 : hi == g ? (b - r) / c + 2 : (r - g) / c + 4, w = c.toDouble(), s = sums[(h * 2).floor() % 12];
    s[0] += r * w;
    s[1] += g * w;
    s[2] += b * w;
    s[3] += w;
  }
  final best = sums.reduce((a, b) => a[3] >= b[3] ? a : b);
  return best[3] == 0 ? null : ui.Color.fromARGB(255, (best[0] / best[3]).round(), (best[1] / best[3]).round(), (best[2] / best[3]).round());
}
