import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/cover_art.dart';
import '../services/native.dart';
import '../services/wave.dart';
import 'widgets.dart';

const _fast = Duration(milliseconds: 160), _smooth = Duration(milliseconds: 260);
final _calmProvider = FutureProvider<bool>((ref) async => desktop && await Native.calm());

/// A pessoa pediu menos movimento no sistema.
bool calmMotion(BuildContext context, WidgetRef ref) => MediaQuery.disableAnimationsOf(context) || (ref.watch(_calmProvider).value ?? false);

/// Um toque em Baixar, Compartilhar e afins.
class PlayerAction {
  const PlayerAction(this.id, this.icon, this.label, this.onTap, {this.main = false});
  final String id, label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool main;
}

/// O player da música pronta: capa à esquerda quando há largura, tudo centralizado quando não há.
class SongPlayer extends ConsumerStatefulWidget {
  const SongPlayer(this.s, {super.key, required this.playing, required this.onPlay, required this.actions, this.version, this.onSeek});

  /// "Versão 2", quando há mais de uma.
  final String? version;
  final ValueChanged<double>? onSeek;
  final Song s;
  final bool playing;
  final VoidCallback onPlay;
  final List<PlayerAction> actions;
  @override
  ConsumerState<SongPlayer> createState() => _SongPlayerState();
}

class _SongPlayerState extends ConsumerState<SongPlayer> {
  /// Só a música que acabou de ficar pronta entra com movimento.
  late final bool _fresh = nowMs() - widget.s.createdAt < 5000;

  @override
  Widget build(BuildContext context) {
    final s = widget.s, calm = calmMotion(context, ref), dark = Theme.of(context).brightness == Brightness.dark;
    final tone = ref.watch(toneProvider((s.id, s.cover))).value ?? coverTone(coverSeed(s.id)), radius = BorderRadius.circular(24);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _fresh && !calm ? 0 : 1, end: 1), duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child)),
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 560, width = min(box.maxWidth, wide ? 680.0 : 460.0);
        return Align(alignment: wide ? Alignment.centerLeft : Alignment.center, heightFactor: 1, child: SizedBox(width: width, child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: radius, boxShadow: [
            BoxShadow(color: dark ? Colors.black.withValues(alpha: 0.38) : const Color(0xFF2B1B55).withValues(alpha: 0.10), blurRadius: 24, spreadRadius: -6, offset: const Offset(0, 12)),
          ]),
          child: ClipRRect(borderRadius: radius, child: CustomPaint(
            painter: _Ambient(tone: tone, violet: context.colors.primary, dark: dark, wide: wide, cover: wide ? const Offset(106, 96) : _short(context, 700) ? const Offset(64, 64) : Offset(width / 2, width * 0.32)),
            foregroundPainter: _Edge(dark ? Colors.white.withValues(alpha: 0.09) : const Color(0xFF2B1B55).withValues(alpha: 0.10)),
            child: Material(type: MaterialType.transparency, child: wide ? _wide(context, tone, calm) : _narrow(context, tone, calm, width)),
          )),
        )));
      }),
    );
  }

  /// Janela baixa ou letra grande: a capa encolhe para o player caber inteiro, sem rolar.
  bool _short(BuildContext context, double least) => MediaQuery.sizeOf(context).height / MediaQuery.textScalerOf(context).scale(1) - (desktop ? 84 : 0) < least;

  Widget _wide(BuildContext context, Color tone, bool calm) {
    final low = _short(context, 480), side = low ? 14.0 : 20.0;
    return Padding(padding: EdgeInsets.fromLTRB(side, side, side, low ? 4 : 10), child: Column(children: [
      Row(children: [
        AlbumCover(widget.s, size: low ? 116 : 172, tone: tone, calm: calm), SizedBox(width: low ? 18 : 24),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Status(playing: widget.playing, calm: calm), SizedBox(height: low ? 4 : 8), ..._info(context, TextAlign.start, low ? 18 : 21, low ? 1 : 2), SizedBox(height: low ? 6 : 14),
          Row(children: [
            PlayButton(key: const Key('tocar'), playing: widget.playing, size: low ? 48 : 56, calm: calm, onPressed: widget.onPlay), const SizedBox(width: 16),
            Expanded(child: Column(children: [
              SongProgress(widget.s, onSeek: widget.onSeek, height: low ? 32 : 44, calm: calm), SizedBox(height: low ? 0 : 2),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [_Elapsed(widget.s), _Time(widget.s.durationMs)]),
            ])),
          ]),
        ])),
      ]),
      SizedBox(height: low ? 10 : 16), _divider(context), SizedBox(height: low ? 2 : 8),
      Row(children: [for (final a in widget.actions) Expanded(child: _ActionButton(a, beside: true))]),
    ]));
  }

  Widget _narrow(BuildContext context, Color tone, bool calm, double width) {
    final cover = min(width * 0.58, MediaQuery.sizeOf(context).height * 0.27).clamp(128.0, 248.0), n = widget.actions.length, inner = width - 32;
    // Até três por linha quando a tela é estreita demais para todos.
    final each = inner / n >= 84 ? n : min(n, 3);
    final low = _short(context, 700);
    return Padding(padding: EdgeInsets.fromLTRB(16, low ? 16 : 20, 16, low ? 6 : 10), child: Column(children: [
      if (low) Row(children: [
        AlbumCover(widget.s, size: 96, tone: tone, calm: calm), const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_Status(playing: widget.playing, calm: calm), const SizedBox(height: 5), ..._info(context, TextAlign.start, 17, 3)])),
      ]) else ...[
        AlbumCover(widget.s, size: cover, tone: tone, calm: calm), const SizedBox(height: 18),
        _Status(playing: widget.playing, calm: calm), const SizedBox(height: 8), ..._info(context, TextAlign.center, 20, 3),
      ],
      const SizedBox(height: 14), SongProgress(widget.s, onSeek: widget.onSeek, height: 52, calm: calm), const SizedBox(height: 6),
      Row(children: [
        Expanded(child: Align(alignment: Alignment.topLeft, child: _Elapsed(widget.s))),
        PlayButton(key: const Key('tocar'), playing: widget.playing, size: low ? 60 : 68, calm: calm, onPressed: widget.onPlay),
        Expanded(child: Align(alignment: Alignment.topRight, child: _Time(widget.s.durationMs))),
      ]),
      SizedBox(height: low ? 12 : 16), _divider(context), SizedBox(height: low ? 2 : 6),
      for (var i = 0; i < n; i += each) Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final a in widget.actions.skip(i).take(each)) SizedBox(width: inner / each, child: _ActionButton(a, beside: false)),
      ]),
    ]));
  }

  List<Widget> _info(BuildContext context, TextAlign align, double size, int lines) {
    final s = widget.s, p = s.params;
    final about = [?widget.version, s.genre, p.mood, if (p.voice.isNotEmpty) p.instrumental ? 'Instrumental' : p.voice == 'Dueto' ? 'Dueto' : 'Voz\u00a0${p.voice.toLowerCase()}'].where((x) => x.isNotEmpty).join('  ·  ');
    return [
      Text(s.title, textAlign: align, maxLines: lines, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Sora', fontSize: size, fontWeight: FontWeight.w700, height: 1.22, letterSpacing: -0.3, color: context.colors.onSurface)),
      if (about.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text(about, textAlign: align, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.35, color: context.colors.onSurfaceVariant))),
    ];
  }

  Widget _divider(BuildContext context) => Container(height: 1, color: context.colors.onSurface.withValues(alpha: 0.08));
}

/// Luz que sai da capa e um toque de violeta do lado oposto.
class _Ambient extends CustomPainter {
  const _Ambient({required this.tone, required this.violet, required this.dark, required this.wide, required this.cover});
  final Color tone, violet;

  /// Centro da capa.
  final Offset cover;
  final bool dark, wide;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(all, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: dark ? const [Color(0xFF1C1B23), Color(0xFF15151B)] : const [Color(0xFFFFFFFF), Color(0xFFFBFAFE)]).createShader(all));
    // Cada degradê tem só duas cores: com paradas no meio, alguns celulares desenham uma linha fina na emenda.
    void light(Offset at, double r, Color c, double alpha) {
      for (final (size, part) in [(r, 0.45), (r * 0.58, 0.55)]) {
        canvas.drawRect(all, Paint()..shader = RadialGradient(colors: [c.withValues(alpha: alpha * part), c.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: at, radius: size)));
      }
    }

    light(cover, wide ? 330 : size.width * 0.85, tone, dark ? 0.34 : 0.20);
    light(Offset(size.width * (wide ? 0.95 : 0.9), size.height), size.shortestSide * 0.95, violet, dark ? 0.16 : 0.07);
  }

  @override
  bool shouldRepaint(_Ambient old) => old.tone != tone || old.violet != violet || old.dark != dark || old.wide != wide || old.cover != cover;
}

class _Edge extends CustomPainter {
  const _Edge(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5), const Radius.circular(23.5)), Paint()..style = PaintingStyle.stroke..color = color);
  @override
  bool shouldRepaint(_Edge old) => old.color != color;
}

/// A capa com acabamento de encarte: vinco na lombada, brilho leve e sombra na cor da arte.
class AlbumCover extends ConsumerWidget {
  const AlbumCover(this.song, {super.key, required this.size, required this.tone, required this.calm, this.radius = 14});
  final Song song;
  final double size, radius;
  final Color tone;
  final bool calm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drawn = CustomPaint(size: Size.square(size), painter: CoverPainter(coverSeed(song.id))), big = size > 100;
    return Semantics(image: true, label: 'Capa de ${song.title}', child: DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), boxShadow: [
        BoxShadow(color: tone.withValues(alpha: big ? 0.42 : 0.28), blurRadius: size * 0.17, spreadRadius: -size * 0.03, offset: Offset(0, size * 0.07)),
        BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: size * 0.05, offset: Offset(0, size * 0.02)),
      ]),
      child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: SizedBox.square(dimension: size, child: CustomPaint(foregroundPainter: _Sleeve(radius), child: song.cover == null ? drawn : ColoredBox(color: Color.lerp(tone, Colors.black, 0.5)!, child: Image.file(
        File(ref.watch(bootProvider).paths.cover(song.cover!)), fit: BoxFit.cover, gaplessPlayback: true, excludeFromSemantics: true, cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(), errorBuilder: (_, _, _) => drawn,
        frameBuilder: (_, child, frame, now) => now || calm ? child : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: _smooth, child: child),
      ))))),
    ));
  }
}

class _Sleeve extends CustomPainter {
  const _Sleeve(this.radius);
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size, w = size.width;
    void fade(Path where, Alignment from, Alignment to, Color a, Color b) => canvas.drawPath(where, Paint()..shader = LinearGradient(begin: from, end: to, colors: [a, b]).createShader(where.getBounds()));
    fade(Path()..addRect(all), Alignment.topLeft, Alignment.bottomRight, Colors.transparent, Colors.black.withValues(alpha: 0.10));
    fade(Path()..addPolygon([Offset.zero, Offset(w * 0.86, 0), Offset(0, w * 0.86)], true), Alignment.topLeft, Alignment.center, Colors.white.withValues(alpha: 0.13), Colors.white.withValues(alpha: 0.03));
    if (w > 100) {
      fade(Path()..addRect(Rect.fromLTWH(0, 0, w * 0.045, w)), Alignment.centerLeft, Alignment.centerRight, Colors.white.withValues(alpha: 0.10), Colors.black.withValues(alpha: 0.24));
      fade(Path()..addRect(Rect.fromLTWH(w * 0.045, 0, w * 0.012, w)), Alignment.centerLeft, Alignment.centerRight, Colors.white.withValues(alpha: 0.16), Colors.white.withValues(alpha: 0));
    }
    canvas.drawRRect(RRect.fromRectAndRadius(all.deflate(0.5), Radius.circular(radius - 0.5)), Paint()..style = PaintingStyle.stroke..color = Colors.white.withValues(alpha: 0.16));
  }

  @override
  bool shouldRepaint(_Sleeve old) => old.radius != radius;
}

/// "Pronta" depois de criada; enquanto toca, as barras se mexem.
class _Status extends StatelessWidget {
  const _Status({required this.playing, required this.calm});
  final bool playing, calm;
  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: AnimatedSwitcher(duration: calm ? Duration.zero : _smooth, child: Row(key: ValueKey(playing), mainAxisSize: MainAxisSize.min, children: [
        if (playing) PlayingBars(size: 15, moving: !calm, color: context.colors.onPrimaryContainer) else Icon(Icons.check_circle_rounded, size: 15, color: context.colors.secondary),
        const SizedBox(width: 6),
        Flexible(child: Text(playing ? 'Tocando' : 'Música pronta', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600, color: playing ? context.colors.onPrimaryContainer : context.colors.onSurfaceVariant))),
      ])));
}

/// Sinal de que a música está tocando. Não representa o áudio: a onda faz isso.
class PlayingBars extends StatefulWidget {
  const PlayingBars({super.key, required this.size, required this.color, required this.moving});
  final double size;
  final Color color;
  final bool moving;
  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  void _sync() => widget.moving ? _c.repeat() : _c.value = 0.3;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(PlayingBars old) {
    super.didUpdateWidget(old);
    if (old.moving != widget.moving) _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(size: Size.square(widget.size), painter: _Bars(_c, widget.color)));
}

class _Bars extends CustomPainter {
  _Bars(this.t, this.color) : super(repaint: t);
  final Animation<double> t;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final gap = size.width / 4, p = Paint()..color = color;
    for (var i = 0; i < 4; i++) {
      final h = size.height * (0.62 + 0.34 * sin((t.value + const [0, 0.35, 0.7, 0.15][i]) * 2 * pi));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(i * gap + gap * 0.15, size.height - h, gap * 0.7, h), Radius.circular(gap)), p);
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.color != color;
}

/// Ouvir e pausar, redondo e na cor da marca.
class PlayButton extends StatefulWidget {
  const PlayButton({super.key, required this.playing, required this.size, required this.calm, required this.onPressed, this.shortcut = ''});
  final bool playing, calm;
  final double size;
  final VoidCallback onPressed;
  final String shortcut;
  @override
  State<PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<PlayButton> {
  var _down = false, _over = false;
  @override
  Widget build(BuildContext context) {
    final d = widget.calm ? Duration.zero : _fast, big = widget.size > 50, dark = Theme.of(context).brightness == Brightness.dark;
    return MouseRegion(onEnter: (_) => setState(() => _over = true), onExit: (_) => setState(() => _over = false), child: Listener(
      onPointerDown: (_) => setState(() => _down = true), onPointerUp: (_) => setState(() => _down = false), onPointerCancel: (_) => setState(() => _down = false),
      child: AnimatedScale(scale: widget.calm ? 1 : _down ? 0.94 : _over ? 1.04 : 1, duration: d, curve: Curves.easeOut, child: AnimatedContainer(duration: d, width: widget.size, height: widget.size,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: dark ? const [Color(0xFF8D63F2), Color(0xFF6A39DC)] : const [Color(0xFF8354E6), Color(0xFF5E30C4)]), boxShadow: [
          BoxShadow(color: const Color(0xFF6A39DC).withValues(alpha: (dark ? 0.45 : 0.32) + (_over ? 0.12 : 0)), blurRadius: big ? 20 : 12, spreadRadius: -2, offset: Offset(0, big ? 7 : 4)),
        ]),
        child: IconButton(tooltip: (widget.playing ? 'Pausar' : 'Ouvir') + widget.shortcut, padding: EdgeInsets.zero, iconSize: widget.size * 0.54, color: Colors.white, highlightColor: Colors.white24, hoverColor: Colors.white10, onPressed: widget.onPressed,
          icon: AnimatedSwitcher(duration: widget.calm ? Duration.zero : const Duration(milliseconds: 200), transitionBuilder: (child, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 0.6, end: 1.0).animate(a), child: child)),
            child: Icon(widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(widget.playing)))),
      )),
    ));
  }
}

/// Andamento da música sobre a onda do próprio áudio. Em uma música parada, tocar na onda começa daquele ponto.
class SongProgress extends ConsumerWidget {
  const SongProgress(this.s, {super.key, required this.height, required this.calm, this.onSeek});
  final ValueChanged<double>? onSeek;
  final Song s;
  final double height;
  final bool calm;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(currentSongProvider).value?.id == s.id, pos = mine ? ref.watch(positionProvider).value ?? Duration.zero : Duration.zero;
    return WaveSlider(file: s.file, height: height, calm: calm, totalMs: s.durationMs, value: s.durationMs == 0 ? 0 : (pos.inMilliseconds / s.durationMs).clamp(0, 1),
        onChanged: mine ? (v) => ref.read(playerProvider).seek(Duration(milliseconds: (v * s.durationMs).round())) : onSeek == null ? null : (_) {}, onChangeEnd: mine ? null : onSeek, needle: mine);
  }
}

class WaveSlider extends ConsumerWidget {
  const WaveSlider({super.key, required this.file, required this.height, required this.value, required this.totalMs, required this.calm, this.onChanged, this.onChangeEnd, this.needle = true});
  final String? file;

  /// Mostra o ponto atual.
  final bool needle;
  final double height, value;
  final int totalMs;
  final bool calm;
  final ValueChanged<double>? onChanged, onChangeEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wave = file == null ? null : ref.watch(waveProvider(file!)).value, c = context.colors, dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(height: height, child: TweenAnimationBuilder<double>(tween: Tween(end: wave == null ? 0 : 1), duration: calm ? Duration.zero : const Duration(milliseconds: 300), curve: Curves.easeOutCubic, builder: (context, grown, _) => SliderTheme(
      data: Theme.of(context).sliderTheme.copyWith(
        trackHeight: height, overlayColor: c.primary.withValues(alpha: 0.14), overlayShape: const RoundSliderOverlayShape(overlayRadius: 14), thumbShape: _Needle(wave == null ? 12 : height * 0.92, wave == null ? 12 : 3, !needle ? Colors.transparent : dark ? Colors.white : const Color(0xFF3B1E86)),
        trackShape: _WaveTrack(wave, grown, rest: c.onSurface.withValues(alpha: dark ? 0.35 : 0.42), from: dark ? const Color(0xFFC9B2FF) : const Color(0xFF4A1FB0), to: dark ? const Color(0xFFE3D6FF) : const Color(0xFF5E2BD0)),
      ),
      child: Slider(value: value, semanticFormatterCallback: (v) => formatDuration((v * totalMs).round()), onChanged: onChanged, onChangeEnd: onChangeEnd),
    )));
  }
}

/// A linha do ponto atual, ou uma bolinha na barra comum. Some enquanto a música não está no player.
class _Needle extends SliderComponentShape {
  const _Needle(this.height, this.width, this.color);
  final double height, width;
  final Color color;
  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(10, 10);
  @override
  void paint(PaintingContext context, Offset center, {required Animation<double> activationAnimation, required Animation<double> enableAnimation, required bool isDiscrete, required TextPainter labelPainter, required RenderBox parentBox,
      required SliderThemeData sliderTheme, required TextDirection textDirection, required double value, required double textScaleFactor, required Size sizeWithOverflow}) {
    final a = enableAnimation.value;
    if (a == 0) return;
    context.canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: center, width: width, height: height), Radius.circular(width / 2)), Paint()..color = color.withValues(alpha: color.a * a));
  }
}

class _WaveTrack extends SliderTrackShape {
  const _WaveTrack(this.wave, this.grown, {required this.rest, required this.from, required this.to});
  final List<double>? wave;
  final double grown;
  final Color rest, from, to;

  @override
  Rect getPreferredRect({required RenderBox parentBox, Offset offset = Offset.zero, required SliderThemeData sliderTheme, bool isEnabled = false, bool isDiscrete = false}) =>
      Rect.fromLTWH(offset.dx, offset.dy + (parentBox.size.height - sliderTheme.trackHeight!) / 2, parentBox.size.width, sliderTheme.trackHeight!);

  @override
  void paint(PaintingContext context, Offset offset, {required RenderBox parentBox, required SliderThemeData sliderTheme, required Animation<double> enableAnimation, required Offset thumbCenter, Offset? secondaryOffset, bool isEnabled = false, bool isDiscrete = false, required TextDirection textDirection}) {
    final box = getPreferredRect(parentBox: parentBox, offset: offset, sliderTheme: sliderTheme), canvas = context.canvas, shape = Path(), line = wave == null || grown < 1;
    if (wave != null) {
      const wide = 3.0, step = 5.0;
      final n = max(1, (box.width + step - wide) ~/ step), left = box.left + (box.width - (n * step - (step - wide))) / 2;
      for (var i = 0; i < n; i++) {
        final a = i * wave!.length ~/ n, b = max(a + 1, (i + 1) * wave!.length ~/ n);
        var v = 0.0;
        for (var k = a; k < b; k++) {
          v += wave![k];
        }
        shape.addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(left + i * step + wide / 2, box.center.dy), width: wide, height: max(wide, box.height * v / (b - a) * grown)), const Radius.circular(2)));
      }
    }
    final flat = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: box.center, width: box.width, height: 4), const Radius.circular(2)));
    final played = Paint()..shader = LinearGradient(colors: [from, to]).createShader(box), left = Paint()..color = rest;
    void draw(Paint p) {
      if (wave != null) canvas.drawPath(shape, p);
      if (line) canvas.drawPath(flat, p);
    }

    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(thumbCenter.dx, box.top, box.right, box.bottom));
    draw(left);
    canvas
      ..restore()
      ..save()
      ..clipRect(Rect.fromLTRB(box.left, box.top, thumbCenter.dx, box.bottom));
    draw(played);
    canvas.restore();
  }
}

TextStyle timeStyle(BuildContext context) => TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13, height: 1.3, fontWeight: FontWeight.w500, fontFeatures: const [FontFeature.tabularFigures()]);

class _Time extends StatelessWidget {
  const _Time(this.ms);
  final int ms;
  @override
  Widget build(BuildContext context) => Text(formatDuration(ms), style: timeStyle(context));
}

class _Elapsed extends ConsumerWidget {
  const _Elapsed(this.s);
  final Song s;
  @override
  Widget build(BuildContext context, WidgetRef ref) => _Time(ref.watch(currentSongProvider).value?.id == s.id ? (ref.watch(positionProvider).value ?? Duration.zero).inMilliseconds : 0);
}

class _ActionButton extends StatelessWidget {
  const _ActionButton(this.a, {required this.beside});
  final PlayerAction a;

  /// Nome ao lado do ícone, no computador; embaixo dele, no celular.
  final bool beside;
  @override
  Widget build(BuildContext context) {
    final c = context.colors, icon = Icon(a.icon, size: beside ? 19 : 23), label = Text(a.label, maxLines: 1);
    return TextButton(key: Key(a.id), onPressed: a.onTap,
      style: TextButton.styleFrom(foregroundColor: a.main ? c.onPrimaryContainer : c.onSurface, disabledForegroundColor: c.onSurface.withValues(alpha: 0.38), minimumSize: Size(48, beside ? 44 : 60), padding: EdgeInsets.symmetric(horizontal: beside ? 6 : 4, vertical: 6),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))), textStyle: TextStyle(fontFamily: 'Figtree', fontSize: 13, height: 1.2, fontWeight: a.main ? FontWeight.w600 : FontWeight.w500)),
      // Os nomes ficam todos do mesmo tamanho, mesmo com a letra grande do sistema.
      child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: FittedBox(fit: BoxFit.scaleDown, child: beside ? Row(mainAxisSize: MainAxisSize.min, children: [icon, const SizedBox(width: 7), label]) : Column(mainAxisSize: MainAxisSize.min, children: [icon, const SizedBox(height: 5), label]))));
  }
}
