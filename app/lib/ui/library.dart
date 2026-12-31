import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/native.dart';
import 'song_ui.dart';
import 'theme.dart';
import 'widgets.dart';

const _filters = ['Todas', 'Favoritos', 'Recentes', 'Downloads', 'Com vocais', 'Instrumentais', 'Importadas'];
const _sorts = {'new': 'Mais novas', 'old': 'Mais antigas', 'title': 'Título', 'long': 'Mais longas', 'played': 'Ouvidas por último'};
const _periods = {'': 'Qualquer data', '7': 'Últimos 7 dias', '30': 'Últimos 30 dias', '365': 'Último ano'};

List<Song> filterSongs(List<Song> songs, {String filter = 'Todas', String query = '', String genre = '', String period = '', String sort = 'new', int? now}) {
  final q = fold(query.trim()), t = now ?? nowMs(), since = period.isEmpty ? 0 : t - int.parse(period) * 86400000;
  final out = songs.where((s) => switch (filter) {
        'Favoritos' => s.favorite, 'Recentes' => s.playedAt != null || t - s.createdAt < 7 * 86400000, 'Downloads' => s.offline && !s.imported, 'Com vocais' => s.hasVocals && !s.imported,
        'Instrumentais' => !s.hasVocals, 'Importadas' => s.imported, _ => true,
      } && s.createdAt >= since && (genre.isEmpty || s.genre == genre) && (q.isEmpty || fold('${s.title} ${s.genre} ${s.lyrics}').contains(q))).toList();
  final effective = filter == 'Recentes' && sort == 'new' ? 'played' : sort;
  out.sort((a, b) => switch (effective) {
        'old' => a.createdAt.compareTo(b.createdAt), 'title' => fold(a.title).compareTo(fold(b.title)), 'long' => b.durationMs.compareTo(a.durationMs),
        'played' => (b.playedAt ?? b.createdAt).compareTo(a.playedAt ?? a.createdAt), _ => b.createdAt.compareTo(a.createdAt),
      });
  return out;
}

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});
  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  var _filter = 'Todas', _query = '', _genre = '', _period = '', _sort = 'new', _search = false;

  Future<void> _import() => guard(context, () async {
        final f = await Native.pickFile(['audio/*']);
        if (f == null) return;
        final s = await ref.read(studioProvider).importAudio(f.path, f.name);
        if (mounted) context.toast('${s.title} importada. Ela fica só neste aparelho.');
      });

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(songsProvider), playlists = ref.watch(playlistsProvider).value ?? const [], trash = ref.watch(trashProvider);
    final list = filterSongs(all, filter: _filter, query: _query, genre: _genre, period: _period, sort: _sort);
    final refined = _query.isNotEmpty || _genre.isNotEmpty || _period.isNotEmpty || _filter != 'Todas', studio = ref.read(studioProvider);
    return RefreshIndicator(
      onRefresh: () async {
        await ref.read(serverProvider.notifier).refresh();
        await studio.connect();
      },
      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
        SliverPadding(padding: const EdgeInsets.fromLTRB(20, 14, 8, 8), sliver: SliverToBoxAdapter(child: Row(children: [
          Expanded(child: Text('Biblioteca', style: display(context, 26))),
          IconButton(key: const Key('pesquisar'), tooltip: _search ? 'Fechar pesquisa' : 'Pesquisar', icon: Icon(_search ? Icons.close : Icons.search), onPressed: () => setState(() {
            _search = !_search;
            _query = '';
          })),
          IconButton(tooltip: 'Mais', icon: const Icon(Icons.more_vert), onPressed: () => actionSheet(context, actions: [
            (Icons.file_open_outlined, 'Importar áudio do aparelho', _import),
            (Icons.playlist_add, 'Nova playlist', () async {
              final n = await askText(context, title: 'Nova playlist', hint: 'Nome', action: 'Criar');
              if (n != null) await studio.db.savePlaylist(n);
            }),
            (Icons.delete_outline, trash.isEmpty ? 'Lixeira' : 'Lixeira (${trash.length})', () => context.push('/lixeira')),
          ])),
        ]))),
        if (_search) SliverPadding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 10), sliver: SliverToBoxAdapter(child: TextField(autofocus: true, onChanged: (v) => setState(() => _query = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Título, gênero ou trecho da letra')))),
        SliverToBoxAdapter(child: SizedBox(height: 52, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
          for (final f in _filters) Padding(padding: const EdgeInsets.only(right: 8), child: Center(child: ChoiceChip(label: Text(f), selected: _filter == f, onSelected: (_) => setState(() => _filter = f)))),
        ]))),
        if (playlists.isNotEmpty && !_search) SliverToBoxAdapter(child: SizedBox(height: 76, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(20, 8, 20, 4), children: [
          for (final p in playlists) Padding(padding: const EdgeInsets.only(right: 10), child: Panel(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), onTap: () => context.push('/playlist/${p.id}'), child: Row(children: [
            Icon(Icons.queue_music, color: context.colors.primary), const SizedBox(width: 10),
            Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)), Text(plural(p.count, 'música', 'músicas'), style: TextStyle(fontSize: 13, color: context.colors.onSurfaceVariant))]),
          ]))),
        ]))),
        if (all.isNotEmpty) SliverPadding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 0), sliver: SliverToBoxAdapter(child: Row(children: [
          TextButton.icon(icon: const Icon(Icons.sort, size: 20), label: Text(_sorts[_sort]!), onPressed: () async {
            final v = await pickOne(context, title: 'Ordenar', options: _sorts.keys.toList(), selected: _sort, label: (k) => _sorts[k]!);
            if (v != null) setState(() => _sort = v);
          }), const Spacer(),
          IconButton(tooltip: 'Filtrar por gênero e data', isSelected: _genre.isNotEmpty || _period.isNotEmpty, icon: const Icon(Icons.filter_list), selectedIcon: Icon(Icons.filter_list, color: context.colors.primary), onPressed: () async {
            final genres = {for (final s in all) if (s.genre.isNotEmpty) s.genre}.toList()..sort();
            final g = await pickOne(context, title: 'Gênero', options: ['', ...genres], selected: _genre, label: (x) => x.isEmpty ? 'Todos os gêneros' : x);
            if (g == null || !context.mounted) return;
            final p = await pickOne(context, title: 'Data de criação', options: _periods.keys.toList(), selected: _period, label: (x) => _periods[x]!);
            setState(() {
              _genre = g;
              _period = p ?? _period;
            });
          }),
          if (list.isNotEmpty) IconButton.filledTonal(tooltip: 'Tocar em ordem aleatória', icon: const Icon(Icons.shuffle), onPressed: () => guard(context, () => studio.play(list, shuffle: true))),
        ]))),
        if (list.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: refined && all.isNotEmpty
              ? EmptyState(icon: Icons.search_off, title: 'Nada encontrado', text: 'Nenhuma música combina com estes filtros.', action: 'Limpar filtros', onAction: () => setState(() {
                  _filter = 'Todas';
                  _query = _genre = _period = '';
                  _search = false;
                }))
              : EmptyState(icon: Icons.library_music_outlined, title: 'Sua biblioteca começa aqui', text: 'As músicas que você criar ou importar aparecem nesta tela.', action: 'Criar música', onAction: () => context.go('/criar')))
        else
          SliverPadding(padding: const EdgeInsets.fromLTRB(16, 0, 8, 24), sliver: SliverList.builder(itemCount: list.length, itemBuilder: (_, i) => SongTile(list[i], key: ValueKey(list[i].id), queue: list))),
      ]),
    );
  }
}

class PlaylistScreen extends ConsumerWidget {
  const PlaylistScreen(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(playlistsProvider).value?.where((x) => x.id == id).firstOrNull, songs = ref.watch(playlistSongsProvider(id)).value ?? const [], db = ref.read(dbProvider);
    return Scaffold(
      appBar: AppBar(leading: const BackIcon(), title: Text(p?.name ?? ''), actions: [
        IconButton(tooltip: 'Opções', icon: const Icon(Icons.more_vert), onPressed: p == null ? null : () => actionSheet(context, actions: [
          (Icons.drive_file_rename_outline, 'Renomear', () async {
            final n = await askText(context, title: 'Renomear playlist', initial: p.name);
            if (n != null) await db.savePlaylist(n, id: id);
          }),
          (Icons.delete_outline, 'Excluir playlist', () async {
            if (!await confirm(context, title: 'Excluir playlist?', text: 'As músicas continuam na biblioteca.', action: 'Excluir', danger: true)) return;
            await db.deletePlaylist(id);
            if (context.mounted) context.pop();
          }),
        ])),
      ]),
      body: songs.isEmpty
          ? const EmptyState(icon: Icons.queue_music, title: 'Playlist vazia', text: 'Abra o menu de uma música e escolha Adicionar à playlist.')
          : ReorderableListView(buildDefaultDragHandles: false, padding: const EdgeInsets.fromLTRB(16, 0, 8, 24),
              header: Padding(padding: const EdgeInsets.fromLTRB(4, 4, 12, 12), child: Row(children: [
                Expanded(child: FilledButton.icon(icon: const Icon(Icons.play_arrow_rounded), label: const Text('Tocar'), onPressed: () => guard(context, () => ref.read(studioProvider).play(songs)))), const SizedBox(width: 12),
                Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.shuffle), label: const Text('Aleatório'), onPressed: () => guard(context, () => ref.read(studioProvider).play(songs, shuffle: true)))),
              ])),
              onReorderItem: (a, b) {
                final ids = [for (final s in songs) s.id];
                ids.insert(b, ids.removeAt(a));
                db.reorderPlaylist(id, ids);
              },
              children: [
                for (final (i, s) in songs.indexed) Material(key: ValueKey(s.id), color: Colors.transparent, child: SongTile(s, queue: songs, trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(tooltip: 'Tirar da playlist', icon: const Icon(Icons.remove_circle_outline), onPressed: () => db.removeFromPlaylist(id, s.id)),
                  ReorderableDragStartListener(index: i, child: Semantics(label: 'Arrastar ${s.title}', child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_handle)))),
                ]))),
              ]),
    );
  }
}

class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(trashProvider), studio = ref.read(studioProvider);
    return SubPage(title: 'Lixeira', actions: [
      if (songs.isNotEmpty) TextButton(onPressed: () async {
        if (!await confirm(context, title: 'Esvaziar a lixeira?', text: '${plural(songs.length, 'música será apagada', 'músicas serão apagadas')} de vez, no aparelho e no servidor.', action: 'Apagar', danger: true)) return;
        for (final s in songs) {
          await studio.erase(s);
        }
      }, child: const Text('Esvaziar')),
    ], children: [
      if (songs.isEmpty) const EmptyState(icon: Icons.delete_outline, title: 'Lixeira vazia', text: 'Músicas excluídas ficam aqui por 30 dias.')
      else ...[
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('As músicas são apagadas depois de 30 dias na lixeira.', style: TextStyle(color: context.colors.onSurfaceVariant))),
        for (final s in songs) ListTile(contentPadding: EdgeInsets.zero, leading: CoverImage(s, size: 52), title: Text(s.title), subtitle: Text('Excluída: ${formatDate(s.deletedAt!)}'), trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: 'Restaurar', icon: const Icon(Icons.restore), onPressed: () => studio.untrash(s)),
          IconButton(tooltip: 'Apagar de vez', icon: const Icon(Icons.delete_forever_outlined), onPressed: () async {
            if (await confirm(context, title: 'Apagar de vez?', text: '"${s.title}" será apagada do aparelho e do servidor.', action: 'Apagar', danger: true)) await studio.erase(s);
          }),
        ])),
      ],
    ]);
  }
}
