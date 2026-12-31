import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import 'home.dart';
import 'song_ui.dart';
import 'theme.dart';
import 'widgets.dart';

class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(projectsProvider).value;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 24), children: [
      Row(children: [
        Expanded(child: Text('Projetos', style: display(context, 26))),
        IconButton.filledTonal(key: const Key('novo_projeto'), tooltip: 'Novo projeto', icon: const Icon(Icons.add), onPressed: () async {
          final n = await askText(context, title: 'Novo projeto', hint: 'Nome do projeto', action: 'Criar');
          if (n == null) return;
          final p = await ref.read(dbProvider).createProject(title: n, draft: Composition(title: n));
          if (context.mounted) context.push('/projeto/${p.id}');
        }),
      ]), const SizedBox(height: 16),
      if (list != null && list.isEmpty) const EmptyState(icon: Icons.folder_outlined, title: 'Nenhum projeto ainda', text: 'Um projeto guarda a letra, a conversa e todas as versões da mesma música.'),
      for (final p in list ?? const <Project>[]) Padding(padding: const EdgeInsets.only(bottom: 10), child: ProjectCard(p)),
    ]);
  }
}

class ProjectScreen extends ConsumerStatefulWidget {
  const ProjectScreen(this.id, {super.key, this.tab});
  final String id;
  final String? tab;
  @override
  ConsumerState<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends ConsumerState<ProjectScreen> {
  late var _tab = widget.tab ?? 'musicas';
  final _selected = <String>{};

  @override
  Widget build(BuildContext context) {
    final id = widget.id, p = ref.watch(projectProvider(id)).value, db = ref.read(dbProvider);
    if (p == null) return const SubPage(title: 'Projeto', children: []);
    final songs = ref.watch(songsProvider).where((s) => s.projectId == id).toList(), versions = ref.watch(versionsProvider(id)).value ?? const [];
    final tasks = (ref.watch(tasksProvider).value ?? const <GenTask>[]).where((t) => t.projectId == id).toList(), d = p.draft;
    _selected.removeWhere((x) => !songs.any((s) => s.id == x));
    return SubPage(
      title: p.title,
      actions: [IconButton(key: const Key('opcoes_projeto'), tooltip: 'Opções do projeto', icon: const Icon(Icons.more_vert), onPressed: () => actionSheet(context, actions: [
        (Icons.drive_file_rename_outline, 'Renomear', () async {
          final n = await askText(context, title: 'Renomear projeto', initial: p.title);
          if (n != null) await db.renameProject(id, n);
        }),
        (Icons.copy, 'Duplicar', () async {
          final c = await db.duplicateProject(id);
          if (c != null && context.mounted) context.pushReplacement('/projeto/${c.id}');
        }),
        (Icons.delete_outline, 'Excluir projeto', () async {
          if (!await confirm(context, title: 'Excluir projeto?', text: 'A letra, as versões e a conversa serão apagadas. As músicas continuam na biblioteca.', action: 'Excluir', danger: true)) return;
          await db.deleteProject(id);
          if (context.mounted) context.canPop() ? context.pop() : context.go('/projetos');
        }),
      ]))],
      bottom: _selected.length == 2 ? FilledButton.icon(icon: const Icon(Icons.compare_arrows), label: const Text('Comparar as duas'), onPressed: () => context.push('/comparar/${_selected.first}/${_selected.last}')) : null,
      children: [
        Row(children: [
          for (final (i, (icon, label, path)) in [(Icons.forum_outlined, 'Conversa', 'chat'), (Icons.edit_outlined, 'Letra', 'letra'), (Icons.tune, 'Ajustes', 'avancado')].indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: Panel(padding: const EdgeInsets.symmetric(vertical: 14), onTap: () => context.push('/projeto/$id/$path'), child: Column(children: [Icon(icon, color: context.colors.primary), const SizedBox(height: 6), Text(label, style: const TextStyle(fontWeight: FontWeight.w600))]))),
          ],
        ]), const SizedBox(height: 12),
        FilledButton.icon(icon: const Icon(Icons.graphic_eq), label: Text(songs.isEmpty ? 'Gerar música' : 'Gerar outra versão'), onPressed: d.lyrics.trim().isEmpty && !d.instrumental ? null : () => context.push('/projeto/$id/gerar')), const SizedBox(height: 20),
        SizedBox(width: double.infinity, child: SegmentedButton<String>(showSelectedIcon: false, segments: const [ButtonSegment(value: 'musicas', label: Text('Versões')), ButtonSegment(value: 'historico', label: Text('Histórico'))], selected: {_tab}, onSelectionChanged: (v) => setState(() => _tab = v.first))),
        const SizedBox(height: 14),
        if (_tab == 'musicas') ...[
          for (final t in tasks.where((t) => t.active || t.status == 'failed').take(4)) Padding(padding: const EdgeInsets.only(bottom: 10), child: TaskCard(t)),
          if (songs.isEmpty && tasks.isEmpty) const EmptyState(icon: Icons.album_outlined, title: 'Nenhuma versão gerada', text: 'As versões desta música aparecem aqui para ouvir e comparar.'),
          if (songs.length > 1) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('Marque duas versões para comparar.', style: TextStyle(color: context.colors.onSurfaceVariant))),
          for (final s in songs) Row(children: [
            if (songs.length > 1) Checkbox(value: _selected.contains(s.id), semanticLabel: 'Comparar ${s.title}', onChanged: (v) => setState(() {
              if (v == true && _selected.length == 2) _selected.remove(_selected.first);
              v == true ? _selected.add(s.id) : _selected.remove(s.id);
            })),
            Expanded(child: SongTile(s, queue: songs)),
          ]),
        ] else
          for (final e in ([
            (p.createdAt, Icons.folder_outlined, 'Projeto criado', null as String?),
            for (final v in versions) (v.createdAt, Icons.edit_outlined, 'Letra: ${v.label}', v.content),
            for (final t in tasks) (t.createdAt, Icons.graphic_eq, 'Geração: ${statusLabels[t.status]}', [t.request.genre, if (t.error.isNotEmpty) t.error].where((x) => x.isNotEmpty).join('\n')),
          ]..sort((a, b) => b.$1.compareTo(a.$1))))
            ListTile(contentPadding: EdgeInsets.zero, leading: Icon(e.$2), title: Text(e.$3), subtitle: Text(formatDate(e.$1)), onTap: e.$4 == null || e.$4!.isEmpty ? null : () => showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, useRootNavigator: true,
                builder: (c) => ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8), child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), child: SelectableText(e.$4!, style: const TextStyle(height: 1.6, fontSize: 16)))))),
      ],
    );
  }
}

/// Compara duas faixas trocando de uma para a outra no mesmo ponto da música.
class CompareScreen extends ConsumerWidget {
  const CompareScreen(this.a, this.b, {super.key});
  final String a, b;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(songsProvider), x = all.where((s) => s.id == a).firstOrNull, y = all.where((s) => s.id == b).firstOrNull;
    if (x == null || y == null) return const SubPage(title: 'Comparar', children: []);
    final current = ref.watch(currentSongProvider).value?.id, fx = songFacts(x), fy = songFacts(y), keys = {...fx.keys, ...fy.keys};
    Future<void> play(Song s) async {
      final studio = ref.read(studioProvider), player = ref.read(playerProvider);
      final at = current == a || current == b ? player.player.position : Duration.zero;
      final other = s.id == a ? y : x;
      if (player.songs.length != 2 || !player.songs.every((q) => q.id == a || q.id == b)) {
        await studio.download(other);
        await studio.play([s, other]);
      }
      await player.player.seek(Duration(milliseconds: at.inMilliseconds < s.durationMs ? at.inMilliseconds : 0), index: player.songs.indexWhere((q) => q.id == s.id));
      await player.play();
    }

    return SubPage(title: 'Comparar', children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, s) in [x, y].indexed) ...[
          if (i > 0) const SizedBox(width: 14),
          Expanded(child: Column(children: [
            AspectRatio(aspectRatio: 1, child: LayoutBuilder(builder: (_, c) => CoverImage(s, size: c.maxWidth, radius: 18))), const SizedBox(height: 10),
            Text(s.title, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: current == s.id ? FilledButton(onPressed: () => play(s), child: Text('Ouvindo ${i == 0 ? 'A' : 'B'}')) : OutlinedButton(onPressed: () => guard(context, () => play(s)), child: Text('Ouvir ${i == 0 ? 'A' : 'B'}'))),
          ])),
        ],
      ]), const SizedBox(height: 10),
      Text('A troca mantém o ponto da música.', textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant)),
      const SectionTitle('O que muda'),
      Panel(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16), child: Column(children: [
        for (final k in keys) if (fx[k] != fy[k]) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 84, child: Text(k, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13.5))), Expanded(child: Text(fx[k] ?? 'Sem dado')), const SizedBox(width: 12), Expanded(child: Text(fy[k] ?? 'Sem dado')),
        ])),
      ])),
    ]);
  }
}
