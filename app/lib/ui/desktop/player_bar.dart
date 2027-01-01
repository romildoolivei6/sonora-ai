import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/util.dart';
import '../../data/state.dart';
import '../song_card.dart';
import '../theme.dart';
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
    final p = ref.read(playerProvider), playing = ref.watch(playingProvider).value ?? false, pos = ref.watch(positionProvider).value ?? Duration.zero, total = s.durationMs, muted = TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]);
    final at = _drag ?? (total == 0 ? 0.0 : (pos.inMilliseconds / total).clamp(0.0, 1.0));
    return Container(key: const Key('player'), height: 84, padding: const EdgeInsets.symmetric(horizontal: 18), decoration: BoxDecoration(color: context.colors.surfaceContainerLow, border: Border(top: BorderSide(color: context.colors.outlineVariant))), child: Row(children: [
      SizedBox(width: 250, child: Row(children: [
        CoverImage(s, size: 52), const SizedBox(width: 12),
        Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)), Text(s.genre, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
        ])),
      ])),
      IconButton(tooltip: 'Anterior', icon: const Icon(Icons.skip_previous_rounded), onPressed: p.skipToPrevious),
      IconButton.filled(tooltip: playing ? 'Pausar (espaço)' : 'Tocar (espaço)', constraints: const BoxConstraints.tightFor(width: 46, height: 46), icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded), onPressed: () => playing ? p.pause() : p.play()),
      IconButton(tooltip: 'Próxima', icon: const Icon(Icons.skip_next_rounded), onPressed: p.skipToNext),
      const SizedBox(width: 10), Text(formatDuration((at * total).round()), style: muted),
      Expanded(child: Slider(value: at, semanticFormatterCallback: (v) => formatDuration((v * total).round()), onChanged: (v) => setState(() => _drag = v), onChangeEnd: (v) {
        p.seek(Duration(milliseconds: (v * total).round()));
        setState(() => _drag = null);
      })),
      Text(formatDuration(total), style: muted), const SizedBox(width: 14),
      Icon(_volume == 0 ? Icons.volume_off : Icons.volume_up, size: 20, color: context.colors.onSurfaceVariant),
      SizedBox(width: 120, child: Slider(value: _volume, semanticFormatterCallback: (v) => 'Volume ${(v * 100).round()}%', onChanged: (v) {
        setState(() => _volume = v);
        p.player.setVolume(v);
      }, onChangeEnd: (v) => ref.read(settingsProvider.notifier).set('volume', v.toStringAsFixed(2)))),
      IconButton(tooltip: 'Baixar', icon: const Icon(Icons.download), onPressed: () => saveSong(context, ref.read(studioProvider.notifier), s)),
      IconButton(tooltip: 'Fechar o player', icon: const Icon(Icons.close), onPressed: p.stop),
    ]));
  }
}
