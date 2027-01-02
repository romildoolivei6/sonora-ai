import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

/// O que o acabamento mediu e fez. [lufs] e [peakDb] são do áudio já pronto, antes do MP3.
class Finish {
  const Finish({required this.ms, required this.lufs, required this.peakDb, required this.gainDb, required this.cutMs});
  final int ms, cutMs;
  final double lufs, peakDb, gainDb;
}

const _target = -14.0, _ceiling = -1.5, _maxLimit = 3.0;
double _db(num x) => x <= 1e-12 ? -240 : 20 * log(x) / ln10;
double _lin(num db) => pow(10, db / 20).toDouble();

Future<Finish?> finishInBackground(String from, String to, int bits) => Isolate.run(() => finishWav(from, to, bits: bits));

/// Acabamento automático: volume no nível das plataformas, pico sob controle e começo e fim limpos.
/// Não equaliza nem comprime: só ajusta o ganho e segura no máximo 3 dB de pico.
/// Lê o WAV de 32 bits do motor e grava em 16 ou 24 bits. Nulo se o arquivo não for o esperado.
Finish? finishWav(String from, String to, {int bits = 16}) {
  final w = _readFloat(from);
  if (w == null || w.rate != 48000 || w.channels > 2) return null;
  final ch = w.channels, all = w.data, total = all.length ~/ ch;
  if (total < 24000) return null;

  // Onde o som começa e termina: 40 dB abaixo do nível forte é silêncio.
  const block = 480;
  final blocks = total ~/ block, level = Float64List(blocks);
  for (var b = 0; b < blocks; b++) {
    var s = 0.0;
    for (var i = b * block * ch; i < (b + 1) * block * ch; i++) {
      s += all[i] * all[i];
    }
    level[b] = sqrt(s / (block * ch));
  }
  final sorted = [...level]..sort(), quiet = sorted[(blocks * 0.95).floor().clamp(0, blocks - 1)] * 0.01;
  if (quiet < 1e-7) return null;
  final firstLoud = level.indexWhere((x) => x > quiet), lastLoud = level.lastIndexWhere((x) => x > quiet);
  final start = max(0, firstLoud * block - 2400), end = min(total, (lastLoud + 1) * block + 14400), n = end - start, abrupt = total - (lastLoud + 1) * block < 4800;
  final x = Float32List.sublistView(all, start * ch, end * ch);

  for (var c = 0; c < ch; c++) {
    var mean = 0.0;
    for (var i = c; i < x.length; i += ch) {
      mean += x[i];
    }
    mean /= n;
    for (var i = c; i < x.length; i += ch) {
      x[i] -= mean;
    }
  }
  final fadeIn = min(240, n), fadeOut = min(abrupt ? 72000 : 14400, n ~/ 3);
  for (var i = 0; i < fadeIn; i++) {
    for (var c = 0; c < ch; c++) {
      x[i * ch + c] *= i / fadeIn;
    }
  }
  for (var i = 0; i < fadeOut; i++) {
    final g = 0.5 + 0.5 * cos(pi * (i + 1) / fadeOut);
    for (var c = 0; c < ch; c++) {
      x[(n - fadeOut + i) * ch + c] *= g;
    }
  }

  final before = loudness(x, ch), peaks = _truePeaks(x, ch), top = peaks.reduce(max);
  if (!before.isFinite || before < -60) return null;
  final gainDb = min(_target - before, _ceiling + _maxLimit - _db(top)), gain = _lin(gainDb), limit = _lin(_ceiling);
  final curve = _limiter(peaks, gain, limit);
  for (var i = 0; i < n; i++) {
    final g = gain * curve[i];
    for (var c = 0; c < ch; c++) {
      x[i * ch + c] *= g;
    }
  }
  _write(to, x, ch, bits);
  return Finish(ms: n * 1000 ~/ 48000, lufs: loudness(x, ch), peakDb: _db(_truePeaks(x, ch).reduce(max)), gainDb: gainDb, cutMs: (total - n) * 1000 ~/ 48000);
}

/// Volume percebido em LUFS (ITU-R BS.1770), para áudio em 48 kHz.
double loudness(Float32List x, int ch) {
  final n = x.length ~/ ch, steps = n ~/ 4800, energy = Float64List(steps);
  for (var c = 0; c < ch; c++) {
    var a1 = 0.0, a2 = 0.0, b1 = 0.0, b2 = 0.0;
    for (var s = 0; s < steps; s++) {
      var sum = 0.0;
      for (var i = s * 4800; i < (s + 1) * 4800; i++) {
        final v = x[i * ch + c], w = v + 1.69065929318241 * a1 - 0.73248077421585 * a2, y = 1.53512485958697 * w - 2.69169618940638 * a1 + 1.19839281085285 * a2;
        a2 = a1;
        a1 = w;
        final u = y + 1.99004745483398 * b1 - 0.99007225036621 * b2, z = u - 2 * b1 + b2;
        b2 = b1;
        b1 = u;
        sum += z * z;
      }
      energy[s] += sum / 4800;
    }
  }
  final blocks = [for (var s = 0; s + 4 <= steps; s++) (energy[s] + energy[s + 1] + energy[s + 2] + energy[s + 3]) / 4];
  double db(double e) => e <= 0 ? -240 : -0.691 + 10 * log(e) / ln10;
  double mean(Iterable<double> l) => l.isEmpty ? 0 : l.reduce((a, b) => a + b) / l.length;
  final heard = blocks.where((e) => db(e) > -70).toList(), gate = db(mean(heard)) - 10;
  return db(mean(heard.where((e) => db(e) > gate)));
}

// Filtro de 4x da BS.1770, anexo 2.
const _fir = [
  [0.0017089843750, 0.0109863281250, -0.0196533203125, 0.0332031250000, -0.0594482421875, 0.1373291015625, 0.9721679687500, -0.1022949218750, 0.0476074218750, -0.0266113281250, 0.0148925781250, -0.0083007812500],
  [-0.0291748046875, 0.0292968750000, -0.0517578125000, 0.0891113281250, -0.1665039062500, 0.4650878906250, 0.7797851562500, -0.2003173828125, 0.1015625000000, -0.0582275390625, 0.0330810546875, -0.0189208984375],
  [-0.0189208984375, 0.0330810546875, -0.0582275390625, 0.1015625000000, -0.2003173828125, 0.7797851562500, 0.4650878906250, -0.1665039062500, 0.0891113281250, -0.0517578125000, 0.0292968750000, -0.0291748046875],
  [-0.0083007812500, 0.0148925781250, -0.0266113281250, 0.0476074218750, -0.1022949218750, 0.9721679687500, 0.1373291015625, -0.0594482421875, 0.0332031250000, -0.0196533203125, 0.0109863281250, 0.0017089843750],
];

/// Pico real de cada instante, entre as amostras. Onde o som está longe do máximo, basta a amostra.
Float32List _truePeaks(Float32List x, int ch) {
  final n = x.length ~/ ch, out = Float32List(n);
  var top = 0.0;
  for (var i = 0; i < n; i++) {
    var v = 0.0;
    for (var c = 0; c < ch; c++) {
      v = max(v, x[i * ch + c].abs());
    }
    out[i] = v;
    top = max(top, v);
  }
  final near = top * 0.45;
  for (var i = 6; i < n - 6; i++) {
    if (out[i] < near) continue;
    var v = out[i].toDouble();
    for (var c = 0; c < ch; c++) {
      for (final f in _fir) {
        var s = 0.0;
        for (var k = 0; k < 12; k++) {
          s += f[k] * x[(i + 6 - k) * ch + c];
        }
        v = max(v, s.abs());
      }
    }
    out[i] = v;
  }
  return out;
}

/// Ganho do limitador, com 2 ms de antecipação e retorno de 80 ms.
Float32List _limiter(Float32List peaks, double gain, double limit) {
  const ahead = 96;
  final n = peaks.length, need = Float32List(n), out = Float32List(n), back = 1 - exp(-1 / (48000 * 0.08));
  for (var i = 0; i < n; i++) {
    final p = peaks[i] * gain;
    need[i] = p > limit ? limit / p : 1;
  }
  // Menor ganho exigido nos próximos 2 ms.
  final queue = Int32List(n), held = Float32List(n);
  var a = 0, b = 0;
  for (var i = n - 1; i >= 0; i--) {
    while (b > a && need[queue[b - 1]] >= need[i]) {
      b--;
    }
    queue[b++] = i;
    if (queue[a] > i + ahead) a++;
    held[i] = need[queue[a]];
  }
  var last = 1.0, sum = ahead.toDouble();
  final window = Float32List(ahead)..fillRange(0, ahead, 1);
  for (var i = 0; i < n; i++) {
    last = min(held[i].toDouble(), last + (1 - last) * back);
    sum += last - window[i % ahead];
    window[i % ahead] = last;
    out[i] = min(1, sum / ahead);
  }
  return out;
}

({int rate, int channels, Float32List data})? _readFloat(String path) {
  final bytes = File(path).readAsBytesSync(), d = ByteData.sublistView(bytes);
  if (bytes.length < 44 || d.getUint32(8) != 0x57415645) return null;
  var format = 0, channels = 0, rate = 0, bits = 0;
  for (var i = 12; i + 8 <= bytes.length;) {
    final id = d.getUint32(i), size = d.getUint32(i + 4, Endian.little), at = i + 8;
    if (id == 0x666D7420) {
      format = d.getUint16(at, Endian.little);
      channels = d.getUint16(at + 2, Endian.little);
      rate = d.getUint32(at + 4, Endian.little);
      bits = d.getUint16(at + 14, Endian.little);
      if (format == 0xFFFE && size >= 26) format = d.getUint16(at + 24, Endian.little);
    } else if (id == 0x64617461) {
      if (format != 3 || bits != 32 || channels < 1) return null;
      final n = min(size, bytes.length - at) ~/ (4 * channels) * channels, out = Float32List(n);
      for (var k = 0; k < n; k++) {
        out[k] = d.getFloat32(at + k * 4, Endian.little);
      }
      return (rate: rate, channels: channels, data: out);
    }
    i = at + size + (size & 1);
  }
  return null;
}

void _write(String path, Float32List x, int ch, int bits) {
  final step = bits ~/ 8, size = x.length * step, d = ByteData(44 + size);
  void tag(int at, String t) {
    for (var k = 0; k < 4; k++) {
      d.setUint8(at + k, t.codeUnitAt(k));
    }
  }

  tag(0, 'RIFF');
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  tag(36, 'data');
  d
    ..setUint32(4, 36 + size, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, ch, Endian.little)
    ..setUint32(24, 48000, Endian.little)
    ..setUint32(28, 48000 * ch * step, Endian.little)
    ..setUint16(32, ch * step, Endian.little)
    ..setUint16(34, bits, Endian.little)
    ..setUint32(40, size, Endian.little);
  final noise = Random(1), top = bits == 16 ? 32767 : 8388607;
  for (var i = 0; i < x.length; i++) {
    // Em 16 bits, um ruído mínimo evita distorção nos trechos muito baixos.
    final v = (x[i] * top + (bits == 16 ? noise.nextDouble() - noise.nextDouble() : 0)).round().clamp(-top - 1, top), at = 44 + i * step;
    if (bits == 16) {
      d.setInt16(at, v, Endian.little);
    } else {
      d
        ..setUint8(at, v & 255)
        ..setUint8(at + 1, v >> 8 & 255)
        ..setInt8(at + 2, v >> 16);
    }
  }
  File(path).writeAsBytesSync(d.buffer.asUint8List());
}
