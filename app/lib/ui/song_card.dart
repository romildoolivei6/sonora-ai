import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/native.dart';
import 'song_tools.dart';
import 'theme.dart';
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
      Align(alignment: Alignment.centerRight, child: TextButton(onPressed: w.busy ? null : () => studio.generate(t.projectId, t.request), child: const Text('Gerar de novo'))),
    ]));
  }
}

/// A música pronta: ouvir, baixar e compartilhar.
/// Salva a música e mostra onde ficou.
Future<void> saveSong(BuildContext context, Studio studio, Song s) => guard(context, () async {
      final name = await studio.save(s);
      if (!context.mounted) return;
      if (!desktop) return context.toast('Salva em Downloads: $name');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(width: 520, persist: false, duration: const Duration(seconds: 6), content: Text('Salva: $name', maxLines: 2, overflow: TextOverflow.ellipsis), action: SnackBarAction(label: 'Abrir a pasta', onPressed: () => Native.reveal(name))));
    });

class SongCard extends ConsumerWidget {
  const SongCard(this.s, {super.key});
  final Song s;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final studio = ref.read(studioProvider.notifier), w = ref.watch(studioProvider), mine = ref.watch(currentSongProvider).value?.id == s.id, playing = mine && (ref.watch(playingProvider).value ?? false);
    final pos = mine ? ref.watch(positionProvider).value ?? Duration.zero : Duration.zero, muted = TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]);
    return Align(alignment: Alignment.centerLeft, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: desktop ? 430 : double.infinity), child: Panel(key: Key('musica_${s.id}'), padding: const EdgeInsets.all(18), color: context.colors.primaryContainer, child: Column(children: [
      Stack(alignment: Alignment.center, children: [
        LayoutBuilder(builder: (_, b) => CoverImage(s, size: b.maxWidth.clamp(120, 260), radius: 22)),
        IconButton.filled(key: const Key('tocar'), tooltip: playing ? 'Pausar' : 'Ouvir', iconSize: 42, constraints: const BoxConstraints.tightFor(width: 76, height: 76), onPressed: () => guard(context, () => studio.play(s)), icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
      ]), const SizedBox(height: 16),
      Text(s.title, textAlign: TextAlign.center, style: display(context, 20)), const SizedBox(height: 2),
      Text(s.genre, style: TextStyle(color: context.colors.onSurfaceVariant)),
      SliderTheme(data: Theme.of(context).sliderTheme.copyWith(trackHeight: 4, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7)), child: Slider(value: s.durationMs == 0 ? 0 : (pos.inMilliseconds / s.durationMs).clamp(0, 1), semanticFormatterCallback: (v) => formatDuration((v * s.durationMs).round()), onChanged: mine ? (v) => ref.read(playerProvider).seek(Duration(milliseconds: (v * s.durationMs).round())) : null)),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(formatDuration(pos.inMilliseconds), style: muted), Text(formatDuration(s.durationMs), style: muted)])),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: FilledButton.icon(key: const Key('baixar_musica'), style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)), icon: const Icon(Icons.download, size: 20), label: const Text('Baixar'), onPressed: () => saveSong(context, studio, s))), const SizedBox(width: 10),
        Expanded(child: OutlinedButton.icon(key: const Key('compartilhar'), style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)), icon: Icon(desktop ? Icons.folder_open : Icons.share_outlined, size: 20), label: Text(desktop ? 'Ver na pasta' : 'Compartilhar', maxLines: 1, overflow: TextOverflow.ellipsis), onPressed: () => guard(context, () => studio.share(s)))),
      ]),
      if (s.projectId.isNotEmpty && ref.watch(openProjectProvider) == s.projectId) TextButton.icon(key: const Key('outra_versao'), icon: const Icon(Icons.refresh, size: 20), label: const Text('Gerar outra versão'), onPressed: w.busy ? null : () => studio.generate(s.projectId, s.params)),
      if (desktop) Wrap(alignment: WrapAlignment.center, children: [
        TextButton.icon(key: const Key('refazer'), icon: const Icon(Icons.content_cut, size: 18), label: const Text('Refazer trecho'), onPressed: w.busy ? null : () => remakeDialog(context, ref, s)),
        TextButton.icon(key: const Key('mudar_estilo'), icon: const Icon(Icons.swap_horiz, size: 20), label: const Text('Mudar estilo'), onPressed: w.busy ? null : () => restyleDialog(context, ref, s)),
      ]),
    ]))));
  }
}
