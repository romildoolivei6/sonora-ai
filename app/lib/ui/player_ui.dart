import 'dart:math';

import 'package:audio_service/audio_service.dart' show AudioServiceRepeatMode, AudioServiceShuffleMode;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:material_ui/material_ui.dart';

import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/spectrum.dart';
import 'song_ui.dart';
import 'theme.dart';
import 'widgets.dart';

final positionProvider = StreamProvider<Duration>((ref) => ref.watch(playerProvider).player.positionStream);
final spectrumProvider = FutureProvider.family<Spectrum?, ({String id, String file})>((ref, k) => ref.read(studioProvider).spectrum(k.id, k.file));

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(currentSongProvider).value;
    if (s == null) return const SizedBox.shrink();
    final playing = ref.watch(playingProvider).value ?? false, player = ref.read(playerProvider);
    final pos = ref.watch(positionProvider).value ?? Duration.zero;
    return Material(color: context.colors.surfaceContainerHigh, child: InkWell(key: const Key('mini_player'), onTap: () => context.push('/player'), child: Column(mainAxisSize: MainAxisSize.min, children: [
      LinearProgressIndicator(minHeight: 2, value: s.durationMs == 0 ? 0 : (pos.inMilliseconds / s.durationMs).clamp(0, 1), semanticsLabel: 'Andamento da música'),
      Padding(padding: const EdgeInsets.fromLTRB(12, 8, 4, 8), child: Row(children: [
        Hero(tag: 'capa', child: CoverImage(s, size: 44, radius: 10)), const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(s.genre.isEmpty ? 'Sonora AI' : s.genre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: context.colors.onSurfaceVariant)),
        ])),
        IconButton(key: const Key('mini_play'), tooltip: playing ? 'Pausar' : 'Reproduzir', iconSize: 30, onPressed: playing ? player.pause : player.play, icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
        IconButton(tooltip: 'Próxima', onPressed: player.skipToNext, icon: const Icon(Icons.skip_next_rounded)),
      ])),
    ])));
  }
}

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key});
  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  var _lyrics = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(currentSongProvider).value;
    if (s == null) return const SubPage(title: 'Reproduzindo', children: [EmptyState(icon: Icons.music_off_outlined, title: 'Nada tocando', text: 'Escolha uma música na biblioteca.')]);
    final player = ref.read(playerProvider), playing = ref.watch(playingProvider).value ?? false;
    final spectrum = s.file == null ? null : ref.watch(spectrumProvider((id: s.id, file: s.file!))).value;
    final song = ref.watch(songsProvider).where((x) => x.id == s.id).firstOrNull ?? s;
    return Scaffold(
      appBar: AppBar(leading: IconButton(tooltip: 'Fechar', icon: const Icon(Icons.keyboard_arrow_down, size: 30), onPressed: () => context.canPop() ? context.pop() : context.go('/')), actions: [
        IconButton(tooltip: 'Fila', icon: const Icon(Icons.queue_music), onPressed: () => _queue(context)),
        IconButton(tooltip: 'Opções', icon: const Icon(Icons.more_vert), onPressed: () => songMenu(context, ref, song, inPlayer: true)),
      ]),
      body: SafeArea(top: false, child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth > box.maxHeight;
        final art = _lyrics && song.lyrics.isNotEmpty ? _LyricsView(song) : LayoutBuilder(builder: (_, b) {
          final size = min(b.maxWidth - 48, b.maxHeight - (spectrum == null ? 16 : 84)).clamp(80.0, 420.0);
          return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Hero(tag: 'capa', child: CoverImage(song, size: size, radius: 24)),
            if (spectrum != null) Padding(padding: const EdgeInsets.only(top: 14), child: SpectrumBars(spectrum: spectrum, width: size, height: 54)),
          ]);
        });
        final controls = Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(song.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(context, 21)), const SizedBox(height: 4),
              Text([if (song.genre.isNotEmpty) song.genre, if (song.params.mood.isNotEmpty) song.params.mood, if (song.params.bpm != null) '${song.params.bpm} BPM'].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.colors.onSurfaceVariant)),
            ])),
            IconButton(key: const Key('favoritar'), tooltip: song.favorite ? 'Remover dos favoritos' : 'Favoritar', iconSize: 28, isSelected: song.favorite, icon: const Icon(Icons.favorite_border), selectedIcon: Icon(Icons.favorite, color: context.colors.primary),
                onPressed: () => ref.read(dbProvider).updateSong(song.id, {'favorite': song.favorite ? 0 : 1})),
          ]), const SizedBox(height: 12),
          _SeekBar(song: song, spectrum: spectrum), const SizedBox(height: 4),
          StreamBuilder(stream: player.playbackState, builder: (context, _) {
            final p = player.player, shuffle = p.shuffleModeEnabled, loop = p.loopMode;
            Color on(bool v) => v ? context.colors.primary : context.colors.onSurfaceVariant;
            return FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(tooltip: shuffle ? 'Aleatório ligado' : 'Aleatório desligado', color: on(shuffle), icon: const Icon(Icons.shuffle_rounded), onPressed: () => player.setShuffleMode(shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all)),
              const SizedBox(width: 10), IconButton(tooltip: 'Faixa anterior', iconSize: 36, onPressed: player.skipToPrevious, icon: const Icon(Icons.skip_previous_rounded)), const SizedBox(width: 10),
              IconButton.filled(key: const Key('play'), tooltip: playing ? 'Pausar' : 'Reproduzir', iconSize: 40, constraints: const BoxConstraints.tightFor(width: 72, height: 72), onPressed: playing ? player.pause : player.play, icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
              const SizedBox(width: 10), IconButton(tooltip: 'Próxima faixa', iconSize: 36, onPressed: player.skipToNext, icon: const Icon(Icons.skip_next_rounded)), const SizedBox(width: 10),
              IconButton(tooltip: switch (loop) { LoopMode.off => 'Repetir: desligado', LoopMode.all => 'Repetir tudo', LoopMode.one => 'Repetir esta' }, color: on(loop != LoopMode.off), icon: Icon(loop == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded),
                  onPressed: () => player.setRepeatMode(switch (loop) { LoopMode.off => AudioServiceRepeatMode.all, LoopMode.all => AudioServiceRepeatMode.one, LoopMode.one => AudioServiceRepeatMode.none })),
            ]));
          }), const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            IconButton(tooltip: 'Voltar 10 segundos', onPressed: () => player.seek(Duration(milliseconds: max(0, player.player.position.inMilliseconds - 10000))), icon: const Icon(Icons.replay_10)),
            StreamBuilder(stream: player.player.speedStream, builder: (_, v) => TextButton(onPressed: () async {
              final o = await pickOne(context, title: 'Velocidade', options: const ['0.5', '0.75', '1.0', '1.25', '1.5', '2.0'], selected: '${v.data ?? 1.0}', label: (x) => '${x.replaceAll('.', ',').replaceAll(RegExp(r',0$'), '')}x');
              if (o != null) await player.setSpeed(double.parse(o));
            }, child: Text('${'${v.data ?? 1.0}'.replaceAll('.', ',').replaceAll(RegExp(r',0$'), '')}x', semanticsLabel: 'Velocidade ${v.data ?? 1}'))),
            TextButton.icon(key: const Key('ver_letra'), onPressed: song.lyrics.isEmpty ? null : () => setState(() => _lyrics = !_lyrics), icon: const Icon(Icons.lyrics_outlined, size: 20), label: Text(_lyrics ? 'Capa' : 'Letra')),
            IconButton(tooltip: 'Avançar 10 segundos', onPressed: () => player.seek(Duration(milliseconds: min(song.durationMs, player.player.position.inMilliseconds + 10000))), icon: const Icon(Icons.forward_10)),
          ]),
        ]));
        return wide ? Row(children: [Expanded(child: art), Expanded(child: SingleChildScrollView(child: controls))]) : Column(children: [Expanded(child: art), controls]);
      })),
    );
  }

  Future<void> _queue(BuildContext context) {
    final player = ref.read(playerProvider), order = player.player.shuffleModeEnabled ? player.player.effectiveIndices : [for (var i = 0; i < player.songs.length; i++) i];
    return showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, builder: (c) => ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7), child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 24), children: [
      for (final i in order) ListTile(leading: CoverImage(player.songs[i], size: 44), title: Text(player.songs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text(formatDuration(player.songs[i].durationMs)), selected: player.songs[i].id == player.current?.id, onTap: () {
        Navigator.pop(c);
        player.skipToQueueItem(i);
        player.play();
      }),
    ])));
  }
}

class _SeekBar extends ConsumerStatefulWidget {
  const _SeekBar({required this.song, this.spectrum});
  final Song song;
  final Spectrum? spectrum;
  @override
  ConsumerState<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<_SeekBar> {
  double? _drag;
  @override
  Widget build(BuildContext context) {
    final total = max(1, widget.song.durationMs), pos = ref.watch(positionProvider).value ?? Duration.zero;
    final v = _drag ?? (pos.inMilliseconds / total).clamp(0.0, 1.0);
    void seek(double x) => ref.read(playerProvider).seek(Duration(milliseconds: (x * total).round()));
    return Column(children: [
      Semantics(slider: true, label: 'Posição', value: formatDuration((v * total).round()), increasedValue: formatDuration(min(total, (v * total).round() + 5000)), decreasedValue: formatDuration(max(0, (v * total).round() - 5000)), onIncrease: () => seek(min(1.0, v + 5000 / total)), onDecrease: () => seek(max(0.0, v - 5000 / total)), child: LayoutBuilder(builder: (_, b) {
        double at(Offset o) => (o.dx / b.maxWidth).clamp(0.0, 1.0);
        return GestureDetector(behavior: HitTestBehavior.opaque, onTapUp: (d) => seek(at(d.localPosition)), onHorizontalDragUpdate: (d) => setState(() => _drag = at(d.localPosition)), onHorizontalDragEnd: (_) {
          if (_drag != null) seek(_drag!);
          setState(() => _drag = null);
        }, child: CustomPaint(size: Size(b.maxWidth, 52), painter: _WavePainter(widget.spectrum?.peaks, v, context.colors.primary, context.colors.surfaceContainerHighest)));
      })),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        for (final t in [(v * total).round(), total]) Text(formatDuration(t), style: TextStyle(fontSize: 13, color: context.colors.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()])),
      ]),
    ]);
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.peaks, this.value, this.on, this.off);
  final List<int>? peaks;
  final double value;
  final Color on, off;
  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2, p = peaks;
    if (p == null) {
      final line = Paint()..strokeWidth = 5..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(3, mid), Offset(size.width - 3, mid), line..color = off);
      canvas.drawLine(Offset(3, mid), Offset(max(3, size.width * value), mid), line..color = on);
      canvas.drawCircle(Offset((size.width * value).clamp(8, size.width - 8), mid), 8, Paint()..color = on);
      return;
    }
    const step = 5.0;
    final n = size.width ~/ step;
    for (var i = 0; i < n; i++) {
      final a = i * p.length ~/ n, b = max(a + 1, (i + 1) * p.length ~/ n);
      final h = max(3.0, p.sublist(a, min(b, p.length)).reduce(max) / 255 * size.height * 0.92);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(i * step + step / 2, mid), width: 3, height: h), const Radius.circular(2)), Paint()..color = (i + 0.5) / n <= value ? on : off);
    }
  }

  @override
  bool shouldRepaint(_WavePainter o) => o.value != value || o.peaks != peaks || o.on != on;
}

/// Espectro do áudio real no ponto que está tocando.
class SpectrumBars extends ConsumerStatefulWidget {
  const SpectrumBars({super.key, required this.spectrum, required this.width, required this.height});
  final Spectrum spectrum;
  final double width, height;
  @override
  ConsumerState<SpectrumBars> createState() => _SpectrumBarsState();
}

class _SpectrumBarsState extends ConsumerState<SpectrumBars> with SingleTickerProviderStateMixin {
  final _tick = ValueNotifier(0);
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _tick.value++);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Parado, sem gastar bateria, quando a música pausa ou a pessoa pediu menos animação.
    final run = (ref.watch(playingProvider).value ?? false) && !MediaQuery.disableAnimationsOf(context);
    if (run && !_ticker.isActive) _ticker.start();
    if (!run && _ticker.isActive) _ticker.stop();
    final player = ref.read(playerProvider).player;
    return ExcludeSemantics(child: RepaintBoundary(child: CustomPaint(size: Size(widget.width, widget.height), painter: _SpectrumPainter(widget.spectrum, () => player.position, context.colors.primary, context.colors.secondary, _tick))));
  }
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter(this.s, this.position, this.a, this.b, Listenable tick) : super(repaint: tick);
  final Spectrum s;
  final Duration Function() position;
  final Color a, b;
  @override
  void paint(Canvas canvas, Size size) {
    final gap = size.width / s.bands, pos = position();
    for (var i = 0; i < s.bands; i++) {
      final h = max(gap * 0.5, s.at(pos, i) * size.height);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset((i + 0.5) * gap, size.height / 2), width: gap * 0.5, height: h), Radius.circular(gap)), Paint()..color = Color.lerp(a, b, i / s.bands * 0.8)!);
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter o) => o.s != s || o.a != a;
}

class _LyricsView extends ConsumerStatefulWidget {
  const _LyricsView(this.song);
  final Song song;
  @override
  ConsumerState<_LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<_LyricsView> {
  final _keys = <int, GlobalKey>{};
  var _line = -1;
  @override
  Widget build(BuildContext context) {
    final t = widget.song.timed;
    if (t.isEmpty) {
      return ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 24), children: [
        Text(widget.song.lyrics, style: const TextStyle(fontSize: 18, height: 1.7)), const SizedBox(height: 16),
        OutlinedButton(onPressed: () => context.push('/sincronizar/${widget.song.id}'), child: const Text('Sincronizar com a música')),
      ]);
    }
    final ms = (ref.watch(positionProvider).value ?? Duration.zero).inMilliseconds, now = t.lastIndexWhere((x) => x.ms <= ms + 150);
    if (now != _line) {
      _line = now;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _keys[now]?.currentContext;
        if (c != null) Scrollable.ensureVisible(c, alignment: 0.4, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      });
    }
    return SingleChildScrollView(padding: const EdgeInsets.fromLTRB(24, 40, 24, 120), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (i, x) in t.indexed)
        InkWell(key: _keys[i] ??= GlobalKey(), onTap: () => ref.read(playerProvider).seek(Duration(milliseconds: x.ms)), child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: AnimatedDefaultTextStyle(duration: const Duration(milliseconds: 200),
            style: TextStyle(fontFamily: 'Figtree', fontSize: 21, height: 1.35, fontWeight: FontWeight.w600, color: i == now ? context.colors.onSurface : context.colors.onSurfaceVariant.withValues(alpha: 0.75)), child: Text(x.text)))),
    ]));
  }
}
