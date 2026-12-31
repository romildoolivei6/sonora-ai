import 'dart:io';
import 'dart:typed_data';

/// Onda e espectro medidos no áudio real por AudioAnalyzer.kt.
/// Formato: versão (1 byte), bandas (1), quadros por segundo (1), nº de picos (2, big-endian), picos, quadros.
class Spectrum {
  Spectrum(this.bands, this.fps, this.peaks, this._frames);
  final int bands, fps;
  final Uint8List peaks, _frames;

  static Spectrum? parse(Uint8List b) {
    if (b.length < 5 || b[0] != 1 || b[1] == 0 || b[2] == 0) return null;
    final n = b[3] << 8 | b[4];
    if (n == 0 || b.length < 5 + n) return null;
    return Spectrum(b[1], b[2], Uint8List.sublistView(b, 5, 5 + n), Uint8List.sublistView(b, 5 + n));
  }

  static Future<Spectrum?> read(String path) async {
    final f = File(path);
    return await f.exists() ? parse(await f.readAsBytes()) : null;
  }

  /// Intensidade de cada faixa de frequência no instante pedido, de 0 a 1.
  double at(Duration position, int band) {
    final count = _frames.length ~/ bands;
    if (count == 0) return 0;
    final x = position.inMicroseconds / 1e6 * fps;
    final i = x.floor().clamp(0, count - 1), j = (i + 1).clamp(0, count - 1), t = (x - i).clamp(0.0, 1.0);
    return (_frames[i * bands + band] * (1 - t) + _frames[j * bands + band] * t) / 255;
  }
}
