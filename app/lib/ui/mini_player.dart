import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/cover_art.dart';
import '../services/wave.dart';
import 'song_card.dart';
import 'song_player.dart';
import 'theme.dart';
import 'widgets.dart';

/// Player compacto do celular: aparece quando algo toca e abre a tela cheia.
/// Com [hideIn], some na conversa em que o cartão da própria música já está.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key, this.hideIn});
  final String? hideIn;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(currentSongProvider).value;
    if (desktop || s == null || (hideIn != null && s.projectId == hideIn)) return const SizedBox.shrink();
    final playing = ref.watch(playingProvider).value ?? false, calm = calmMotion(context, ref), dark = Theme.of(context).brightness == Brightness.dark, tone = ref.watch(toneProvider((s.id, s.cover))).value ?? coverTone(coverSeed(s.id)), base = context.colors.surfaceContainer, p = ref.read(playerProvider);
    return SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 6), child: Material(key: const Key('mini_player'), color: Color.alphaBlend(tone.withValues(alpha: dark ? 0.22 : 0.12), base), clipBehavior: Clip.antiAlias, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.colors.outlineVariant)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        InkWell(onTap: () => openPage(context, PlayerScreen(s)), child: Padding(padding: const EdgeInsets.fromLTRB(8, 8, 6, 7), child: Row(children: [
          AlbumCover(s, size: 44, radius: 9, tone: tone, calm: calm), const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
            Text(s.genre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13)),
          ])),
          IconButton(key: const Key('mini_tocar'), tooltip: playing ? 'Pausar' : 'Ouvir', iconSize: 30, color: context.colors.onPrimaryContainer, icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded), onPressed: () => playing ? p.pause() : p.play()),
          IconButton(tooltip: 'Fechar o player', icon: const Icon(Icons.close_rounded), onPressed: p.stop),
        ]))),
        _Line(s),
      ]))));
  }
}

class _Line extends ConsumerWidget {
  const _Line(this.s);
  final Song s;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ExcludeSemantics(child: LinearProgressIndicator(minHeight: 2.5, backgroundColor: Colors.transparent, value: s.durationMs == 0 ? 0 : ((ref.watch(positionProvider).value ?? Duration.zero).inMilliseconds / s.durationMs).clamp(0, 1)));
}

/// A música em tela cheia, com a letra embaixo.
class PlayerScreen extends ConsumerWidget {
  const PlayerScreen(this.first, {super.key});
  final Song first;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(currentSongProvider).value ?? first, p = ref.read(playerProvider), many = p.songs.length > 1;
    return SubPage(title: 'Tocando agora', children: [
      SongCard(s),
      if (many) Padding(padding: const EdgeInsets.only(top: 10), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        TextButton.icon(icon: const Icon(Icons.skip_previous_rounded), label: const Text('Anterior'), onPressed: p.skipToPrevious), const SizedBox(width: 20),
        TextButton.icon(iconAlignment: IconAlignment.end, icon: const Icon(Icons.skip_next_rounded), label: const Text('Próxima'), onPressed: p.skipToNext),
      ])),
      if (s.lyrics.isNotEmpty) ...[
        const SizedBox(height: 22), Text('Letra', style: display(context, 17, weight: FontWeight.w600)), const SizedBox(height: 10),
        LyricsText(s.lyrics, size: 17),
      ],
    ]);
  }
}
