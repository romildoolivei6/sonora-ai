import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/util.dart';
import '../../data/state.dart';
import '../../services/cover_art.dart';
import '../../services/wave.dart';
import '../song_card.dart';
import '../song_player.dart';
import '../widgets.dart';

/// Player fixo embaixo da janela. Só aparece depois que algo toca.
class PlayerBar extends ConsumerStatefulWidget {
  const PlayerBar({super.key});
  @override
  ConsumerState<PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends ConsumerState<PlayerBar> {
  double? _drag;
  late double _volume = double.tryParse(ref.read(settingsProvider)['volume'] ?? '') ?? 1;

  @override
  void initState() {
    super.initState();
    ref.read(playerProvider).player.setVolume(_volume);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(currentSongProvider).value;
    if (s == null) return const SizedBox.shrink();
    final p = ref.read(playerProvider), playing = ref.watch(playingProvider).value ?? false, pos = ref.watch(positionProvider).value ?? Duration.zero, total = s.durationMs, muted = TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13, fontWeight: FontWeight.w500, fontFeatures: const [FontFeature.tabularFigures()]);
    final at = _drag ?? (total == 0 ? 0.0 : (pos.inMilliseconds / total).clamp(0.0, 1.0));
    final calm = calmMotion(context, ref), dark = Theme.of(context).brightness == Brightness.dark, tone = ref.watch(toneProvider((s.id, s.cover))).value ?? coverTone(coverSeed(s.id)), base = context.colors.surfaceContainerLow;
    return AnimatedContainer(key: const Key('player'), duration: calm ? Duration.zero : const Duration(milliseconds: 260), height: 84, padding: const EdgeInsets.symmetric(horizontal: 18), decoration: BoxDecoration(border: Border(top: BorderSide(color: context.colors.outlineVariant)),
        gradient: LinearGradient(begin: Alignment.centerLeft, end: const Alignment(-0.24, 0), colors: [Color.alphaBlend(tone.withValues(alpha: dark ? 0.20 : 0.12), base), base])), child: Material(type: MaterialType.transparency, child: Row(children: [
      SizedBox(width: 250, child: Row(children: [
        AlbumCover(s, size: 54, radius: 9, tone: tone, calm: calm), const SizedBox(width: 14),
        Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)), const SizedBox(height: 2), Text(s.genre, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
        ])), const SizedBox(width: 8),
      ])),
      IconButton(tooltip: 'Anterior', icon: const Icon(Icons.skip_previous_rounded), onPressed: p.skipToPrevious), const SizedBox(width: 4),
      PlayButton(playing: playing, size: 46, calm: calm, shortcut: ' (espaço)', onPressed: () => playing ? p.pause() : p.play()), const SizedBox(width: 4),
      IconButton(tooltip: 'Próxima', icon: const Icon(Icons.skip_next_rounded), onPressed: p.skipToNext),
      const SizedBox(width: 12), Text(formatDuration((at * total).round()), style: muted), const SizedBox(width: 12),
      Expanded(child: WaveSlider(file: s.file, height: 36, calm: calm, totalMs: total, value: at, onChanged: (v) => setState(() => _drag = v), onChangeEnd: (v) {
        p.seek(Duration(milliseconds: (v * total).round()));
        setState(() => _drag = null);
      })), const SizedBox(width: 12),
      Text(formatDuration(total), style: muted), const SizedBox(width: 18),
      Icon(_volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 20, color: context.colors.onSurfaceVariant),
      SizedBox(width: 120, child: SliderTheme(data: Theme.of(context).sliderTheme.copyWith(trackHeight: 4, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6), overlayShape: const RoundSliderOverlayShape(overlayRadius: 14)), child: Slider(value: _volume, semanticFormatterCallback: (v) => 'Volume ${(v * 100).round()}%', onChanged: (v) {
        setState(() => _volume = v);
        p.player.setVolume(v);
      }, onChangeEnd: (v) => ref.read(settingsProvider.notifier).set('volume', v.toStringAsFixed(2))))),
      IconButton(tooltip: 'Baixar', icon: const Icon(Icons.download_rounded), onPressed: () => saveSong(context, ref.read(studioProvider.notifier), s)),
      IconButton(tooltip: 'Fechar o player', icon: const Icon(Icons.close_rounded), onPressed: p.stop),
    ])));
  }
}
