import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/native.dart';
import 'song_player.dart';
import 'song_tools.dart';
import 'widgets.dart';

/// Geração em andamento, com o progresso que o motor informa.
class TaskCard extends ConsumerWidget {
  const TaskCard(this.t, {super.key});
  final GenTask t;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(studioProvider), studio = ref.read(studioProvider.notifier), muted = TextStyle(color: context.colors.onSurfaceVariant, height: 1.4), title = t.request.title.isEmpty ? 'Sua música' : t.request.title;
    if (w.generating == t.id) {
      final f = w.progress.fraction, spent = (nowMs() - w.startedAt) / 1000;
      // Com um quarto pronto já dá para prever pelo ritmo desta música; antes, vale a estimativa do celular.
      final left = f > 0.25 ? spent / f * (1 - f) : studio.estimateSeconds(t.request) - spent;
      return Panel(key: const Key('gerando'), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text('Criando "$title"', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))), TextButton(key: const Key('cancelar'), onPressed: studio.cancelGeneration, child: const Text('Cancelar'))]),
        LinearProgressIndicator(value: f == 0 ? null : f, minHeight: 7, borderRadius: BorderRadius.circular(4)), const SizedBox(height: 10),
        Text('${w.progress.label}. ${left < 60 ? 'Falta menos de 1 min' : 'Faltam cerca de ${(left / 60).ceil()} min'}.', style: muted), const SizedBox(height: 4),
        Text(desktop ? 'Pode minimizar: eu aviso quando terminar.${w.pending > 0 ? ' Depois desta, ${w.pending == 1 ? 'falta 1 versão' : 'faltam ${w.pending} versões'}.' : ''}' : 'Pode sair do aplicativo: eu aviso quando terminar. O celular pode esquentar.', style: muted),
      ]));
    }
    return Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(t.status == 'failed' ? Icons.error_outline : Icons.block, color: t.status == 'failed' ? context.colors.error : context.colors.onSurfaceVariant), const SizedBox(width: 10), Expanded(child: Text(t.status == 'cancelled' ? 'Geração cancelada' : t.status == 'completed' ? '"$title" foi apagada' : '"$title" não ficou pronta', style: const TextStyle(fontWeight: FontWeight.w600)))]),
      if (t.error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(t.error, style: const TextStyle(height: 1.4))),
      Align(alignment: Alignment.centerRight, child: TextButton(onPressed: w.locked ? null : () => studio.generate(t.projectId, t.request), child: const Text('Gerar de novo'))),
    ]));
  }
}

/// Salva a música e mostra onde ficou.
Future<void> saveSong(BuildContext context, Studio studio, Song s) => guard(context, () async {
      final name = await studio.save(s);
      if (!context.mounted) return;
      if (!desktop) return context.toast('Salva em Downloads: $name');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(width: 520, persist: false, duration: const Duration(seconds: 6), content: Text('Salva: $name', maxLines: 2, overflow: TextOverflow.ellipsis), action: SnackBarAction(label: 'Abrir a pasta', onPressed: () => Native.reveal(name))));
    });

/// A música pronta: ouvir, baixar e compartilhar.
class SongCard extends ConsumerWidget {
  const SongCard(this.s, {super.key});
  final Song s;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final studio = ref.read(studioProvider.notifier), busy = ref.watch(studioProvider.select((w) => w.locked)), mine = ref.watch(currentSongProvider).value?.id == s.id;
    return SongPlayer(s, version: versionName(ref.watch(songsProvider).value ?? const [], s), onSeek: (v) => guard(context, () async {
      // Tocar na onda de uma música parada começa a ouvir daquele ponto.
      await studio.play(s);
      await ref.read(playerProvider).seek(Duration(milliseconds: (v * s.durationMs).round()));
    }), key: Key('musica_${s.id}'), playing: mine && (ref.watch(playingProvider).value ?? false), onPlay: () => guard(context, () => studio.play(s)), actions: [
      PlayerAction('baixar_musica', Icons.download_rounded, 'Baixar', () => saveSong(context, studio, s), main: true),
      PlayerAction('compartilhar', desktop ? Icons.folder_open_rounded : Icons.ios_share_rounded, desktop ? 'Ver na pasta' : 'Compartilhar', () => guard(context, () => studio.share(s))),
      if (s.projectId.isNotEmpty && ref.watch(openProjectProvider) == s.projectId) PlayerAction('outra_versao', Icons.refresh_rounded, 'Outra versão', busy ? null : () => studio.generate(s.projectId, s.params)),
      if (desktop) PlayerAction('refazer', Icons.content_cut_rounded, 'Refazer trecho', busy ? null : () => remakeDialog(context, ref, s)),
      if (desktop) PlayerAction('mudar_estilo', Icons.swap_horiz_rounded, 'Mudar estilo', busy ? null : () => restyleDialog(context, ref, s)),
    ]);
  }
}
