import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/util.dart';
import '../../data/models.dart';
import '../../data/state.dart';
import '../../services/native.dart';
import '../panel_state.dart';
import '../song_card.dart';
import '../song_tools.dart';
import '../theme.dart';
import '../widgets.dart';

/// Todas as músicas em tabela, com pesquisa e ordem.
class LibraryView extends ConsumerStatefulWidget {
  const LibraryView({super.key});
  @override
  ConsumerState<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends ConsumerState<LibraryView> {
  var _query = '', _sort = 'data', _up = false;

  List<Song> _view(List<Song> all) {
    final q = fold(_query.trim()), list = [for (final s in all) if (q.isEmpty || fold('${s.title} ${s.genre} ${s.lyrics}').contains(q)) s];
    int by(Song a, Song b) => switch (_sort) { 'titulo' => fold(a.title).compareTo(fold(b.title)), 'estilo' => fold(a.genre).compareTo(fold(b.genre)), 'duracao' => a.durationMs - b.durationMs, _ => a.createdAt - b.createdAt };
    list.sort((a, b) => _up ? by(a, b) : by(b, a));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(songsProvider).value ?? const <Song>[], list = _view(all), studio = ref.read(studioProvider.notifier), w = ref.watch(studioProvider), current = ref.watch(currentSongProvider).value?.id, playing = ref.watch(playingProvider).value ?? false;
    final muted = TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13.5);
    Widget head(String id, String label) => InkWell(borderRadius: BorderRadius.circular(6), onTap: () => setState(() {
          _up = _sort == id ? !_up : id != 'data';
          _sort = id;
        }), child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: muted.copyWith(fontWeight: FontWeight.w600))), if (_sort == id) Icon(_up ? Icons.arrow_upward : Icons.arrow_downward, size: 14, color: context.colors.onSurfaceVariant)])));
    Widget row(Widget play, Widget title, Widget genre, Widget time, Widget model, Widget date, Widget more) => Row(children: [
          SizedBox(width: 62, child: play), Expanded(flex: 5, child: title), const SizedBox(width: 12), Expanded(flex: 3, child: genre), SizedBox(width: 84, child: time), Expanded(flex: 3, child: model), const SizedBox(width: 12), SizedBox(width: 116, child: date), SizedBox(width: 104, child: more),
        ]);
    return Padding(padding: const EdgeInsets.fromLTRB(28, 24, 28, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('Minhas músicas', style: display(context, 26))),
        SizedBox(width: 300, child: TextField(key: const Key('pesquisa'), onChanged: (v) => setState(() => _query = v), decoration: const InputDecoration(hintText: 'Título, estilo ou letra', prefixIcon: Icon(Icons.search)))),
      ]), const SizedBox(height: 18),
      if (all.isEmpty) Expanded(child: Center(child: Text('As músicas que você criar aparecem aqui.', style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 16)))) else ...[
        row(const SizedBox(), head('titulo', 'Título'), head('estilo', 'Estilo'), head('duracao', 'Duração'), Text('Modelo', style: muted.copyWith(fontWeight: FontWeight.w600)), head('data', 'Criada'), const SizedBox()),
        Divider(color: context.colors.outlineVariant),
        Expanded(child: list.isEmpty ? Center(child: Text('Nada encontrado para "$_query".', style: muted)) : ListView.builder(itemCount: list.length, itemExtent: 64, itemBuilder: (context, i) {
          final s = list[i], mine = current == s.id, studioBusy = w.locked;
          return InkWell(key: Key('item_${s.id}'), borderRadius: BorderRadius.circular(10), onDoubleTap: () => guard(context, () => ref.read(playerProvider).playSongs(list, index: i)), child: row(
            Row(children: [const SizedBox(width: 2), Semantics(button: true, label: mine && playing ? 'Pausar ${s.title}' : 'Tocar ${s.title}', child: GestureDetector(onTap: () => guard(context, () async => mine ? (playing ? ref.read(playerProvider).pause() : ref.read(playerProvider).play()) : ref.read(playerProvider).playSongs(list, index: i)), child: Stack(alignment: Alignment.center, children: [CoverImage(s, size: 48), Icon(mine && playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 28)])))]),
            Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: mine ? context.colors.onPrimaryContainer : null)),
            Text(s.genre, maxLines: 1, overflow: TextOverflow.ellipsis), Text(formatDuration(s.durationMs)), Text(s.model.replaceFirst('ACE-Step 1.5 ', ''), maxLines: 1, overflow: TextOverflow.ellipsis, style: muted), Text(formatDate(s.createdAt), style: muted),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              IconButton(tooltip: 'Baixar ${s.title}', icon: const Icon(Icons.download, size: 20), onPressed: () => saveSong(context, studio, s)),
              PopupMenuButton<VoidCallback>(tooltip: 'Mais opções de ${s.title}', onSelected: (f) => f(), itemBuilder: (_) => [
                PopupMenuItem(value: () => guard(context, () => studio.saveAs(s)), child: const Text('Salvar como...')),
                PopupMenuItem(value: () => guard(context, () => Native.reveal(studio.paths.audio(s.file!))), child: const Text('Mostrar na pasta')),
                if (s.lyrics.isNotEmpty) PopupMenuItem(value: () => showDialog<void>(context: context, builder: (c) => AlertDialog(title: Text(s.title), content: SizedBox(width: 460, child: SingleChildScrollView(child: SelectableText(s.lyrics, style: const TextStyle(height: 1.65)))), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))])), child: const Text('Ver a letra')),
                PopupMenuItem(enabled: !studioBusy, value: () => remakeDialog(context, ref, s), child: const Text('Refazer trecho')),
                PopupMenuItem(enabled: !studioBusy, value: () => restyleDialog(context, ref, s), child: const Text('Mudar estilo')),
                PopupMenuItem(value: () async {
                  if (await ref.read(dbProvider).project(s.projectId) == null) {
                    if (context.mounted) context.toast('A conversa desta música foi apagada.');
                    return;
                  }
                  ref.read(openProjectProvider.notifier).open(s.projectId);
                  ref.read(sectionProvider.notifier).open(Section.chat);
                }, child: const Text('Abrir a conversa')),
                PopupMenuItem(value: () async {
                  final t = await askText(context, title: 'Renomear', initial: s.title, maxLength: 60);
                  if (t != null) await studio.rename(s, t);
                }, child: const Text('Renomear')),
                PopupMenuItem(value: () async {
                  if (await confirm(context, title: 'Apagar música?', text: '"${s.title}" será apagada do aplicativo. As cópias que você salvou em outras pastas continuam lá.', action: 'Apagar', danger: true)) await studio.delete(s);
                }, child: Text('Apagar', style: TextStyle(color: context.colors.error))),
              ]),
            ]),
          ));
        })),
      ],
    ]));
  }
}
