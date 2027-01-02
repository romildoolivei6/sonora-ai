import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

const _palettes = [
  [Color(0xFF1B1238), Color(0xFF8B5CF6), Color(0xFFF2C6B4)], [Color(0xFF0B2B33), Color(0xFF22A5B8), Color(0xFFF1E3C6)],
  [Color(0xFF3A1023), Color(0xFFD9516C), Color(0xFFF7D8A8)], [Color(0xFF14261A), Color(0xFF4E9F6B), Color(0xFFEDE6C9)],
  [Color(0xFF2B1A0D), Color(0xFFDD8A3A), Color(0xFFF6E2D0)], [Color(0xFF10203F), Color(0xFF4F7BF0), Color(0xFFF3B8A6)],
  [Color(0xFFEFE7DA), Color(0xFF6B3FD4), Color(0xFF1D1630)], [Color(0xFFF3D9CF), Color(0xFFB2405E), Color(0xFF2A1522)],
];

int coverSeed(String text) => text.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x7fffffff);

/// Cor principal da capa que [CoverPainter] desenha para esta semente.
Color coverTone(int seed) => _palettes[Random(seed).nextInt(_palettes.length)][1];

/// Capa desenhada pelo aplicativo: ondas sonoras com forma e cores definidas pelo identificador da música.
class CoverPainter extends CustomPainter {
  CoverPainter(this.seed);
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Random(seed);
    final [bg, main, light] = _palettes[r.nextInt(_palettes.length)];
    final s = size.width;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    switch (r.nextInt(3)) {
      case 0: // sol e faixas de onda
        canvas.drawCircle(Offset(s * (0.3 + r.nextDouble() * 0.4), s * 0.36), s * (0.18 + r.nextDouble() * 0.1), Paint()..color = light);
        final phase = r.nextDouble() * pi * 2, freq = 0.8 + r.nextDouble();
        for (var i = 0; i < 7; i++) {
          final path = Path()..moveTo(0, s);
          for (var x = 0.0; x <= 1.001; x += 0.02) {
            path.lineTo(x * s, s * (0.42 + i * 0.09 + 0.05 * sin(x * pi * 2 * freq + phase + i * 0.55)));
          }
          canvas.drawPath(path..lineTo(s, s), Paint()..color = Color.lerp(main, bg, i / 7.5)!);
        }
      case 1: // barras de áudio
        final n = 9 + r.nextInt(5), gap = s / n, phase = r.nextDouble() * 6;
        for (var i = 0; i < n; i++) {
          final h = s * (0.12 + 0.62 * pow(sin((i + 0.5) / n * pi), 1.4) * (0.45 + 0.55 * sin(i * 1.7 + phase).abs()));
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset((i + 0.5) * gap, s / 2), width: gap * 0.5, height: h), Radius.circular(gap)),
              Paint()..color = i == n * 2 ~/ 3 ? light : main);
        }
      default: // sulcos de disco
        final c = Offset(s * (0.2 + r.nextDouble() * 0.6), s * (0.2 + r.nextDouble() * 0.6));
        for (var i = 13; i > 0; i--) {
          canvas.drawCircle(c, s * i * 0.085, Paint()..color = i.isEven ? bg : Color.lerp(main, bg, i / 16)!);
        }
        canvas.drawCircle(c, s * 0.075, Paint()..color = light);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CoverPainter old) => old.seed != seed;
}

Future<List<int>> renderCover(int seed, {int size = 1200}) async {
  final rec = ui.PictureRecorder();
  CoverPainter(seed).paint(Canvas(rec), Size.square(size.toDouble()));
  final image = await rec.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
