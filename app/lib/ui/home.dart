import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import 'player_ui.dart';
import 'song_ui.dart';
import 'theme.dart';
import 'widgets.dart';

/// Moldura das cinco áreas: conteúdo, mini player e navegação.
class Shell extends ConsumerWidget {
  const Shell(this.nav, {super.key});
  final StatefulNavigationShell nav;
  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Início'), (Icons.add_rounded, Icons.add_rounded, 'Criar'), (Icons.library_music_outlined, Icons.library_music, 'Biblioteca'),
    (Icons.folder_outlined, Icons.folder, 'Projetos'), (Icons.settings_outlined, Icons.settings, 'Ajustes'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopScope(
        canPop: nav.currentIndex == 0,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) nav.goBranch(0);
        },
        child: Scaffold(
          body: SafeArea(bottom: false, child: nav),
          bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
            const MiniPlayer(),
            Material(color: context.colors.surface, child: SafeArea(top: false, child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: SizedBox(height: 68, child: Row(children: [
              for (final (i, (icon, active, label)) in _items.indexed)
                Expanded(child: Semantics(selected: i == nav.currentIndex, button: true, label: i == 4 ? 'Configurações' : label, excludeSemantics: true, child: InkResponse(
                  key: Key('nav_$i'), onTap: () => nav.goBranch(i, initialLocation: i == nav.currentIndex), radius: 44,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (i == 1)
                      Container(width: 52, height: 34, decoration: BoxDecoration(color: context.colors.primary, borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: context.colors.onPrimary, size: 26))
                    else
                      SizedBox(height: 34, child: Icon(i == nav.currentIndex ? active : icon, color: i == nav.currentIndex ? context.colors.primary : context.colors.onSurfaceVariant)),
                    const SizedBox(height: 3),
                    Text(label, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: i == nav.currentIndex ? FontWeight.w600 : FontWeight.w500, color: i == nav.currentIndex ? context.colors.onSurface : context.colors.onSurfaceVariant)),
                  ]),
                ))),
            ]))))),
          ]),
        ),
      );
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsProvider), projects = ref.watch(projectsProvider).value ?? const [];
    final problem = ref.watch(musicProblemProvider), name = ref.watch(serverProvider).session?.name.split(' ').first;
    final hour = DateTime.now().hour, hello = hour < 5 || hour >= 18 ? 'Boa noite' : hour < 12 ? 'Bom dia' : 'Boa tarde';
    final favorites = songs.where((s) => s.favorite).take(10).toList();
    final active = (ref.watch(tasksProvider).value ?? const <GenTask>[]).where((t) => t.active).toList();
    return RefreshIndicator(
      onRefresh: () async {
        await ref.read(serverProvider.notifier).refresh();
        await ref.read(studioProvider).connect();
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24), children: [
        Row(children: [const Logo(size: 30), const SizedBox(width: 12), Expanded(child: Text(name == null ? hello : '$hello, $name', style: display(context, 20, weight: FontWeight.w600)))]),
        const SizedBox(height: 20),
        _Hero(onCreate: () => context.go('/criar')),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _Shortcut(icon: Icons.forum_outlined, label: 'Assistente', onTap: () => openNewProject(context, ref, 'chat'))), const SizedBox(width: 12),
          Expanded(child: _Shortcut(icon: Icons.tune, label: 'Modo avançado', onTap: () => openNewProject(context, ref, 'avancado'))),
        ]),
        if (problem != null) Padding(padding: const EdgeInsets.only(top: 14), child: Notice(problem, action: 'Ver conexão', onTap: () => context.push('/ajustes/servidores'))),
        if (active.isNotEmpty) ...[const SectionTitle('Em andamento'), for (final t in active) Padding(padding: const EdgeInsets.only(bottom: 10), child: TaskCard(t))],
        if (songs.isNotEmpty) ...[
          SectionTitle('Músicas recentes', action: 'Ver todas', onAction: () => context.go('/biblioteca')),
          for (final s in songs.take(4)) SongTile(s, queue: songs),
        ],
        if (favorites.isNotEmpty) ...[
          const SectionTitle('Favoritos'),
          SizedBox(height: 172, child: ListView.separated(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, itemCount: favorites.length, separatorBuilder: (_, _) => const SizedBox(width: 14), itemBuilder: (c, i) => SizedBox(width: 128, child: InkWell(
                borderRadius: BorderRadius.circular(16), onTap: () => guard(context, () => ref.read(studioProvider).play(favorites, index: i)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [CoverImage(favorites[i], size: 128, radius: 16), const SizedBox(height: 8), Text(favorites[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))]),
              )))),
        ],
        if (projects.isNotEmpty) ...[
          SectionTitle('Projetos em andamento', action: 'Ver todos', onAction: () => context.go('/projetos')),
          for (final p in projects.take(3)) Padding(padding: const EdgeInsets.only(bottom: 10), child: ProjectCard(p)),
        ],
        const SectionTitle('Comece por um gênero'),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final g in popularGenres) ActionChip(label: Text(g), onPressed: () => openNewProject(context, ref, 'avancado', draft: Composition(genre: g))),
        ]),
      ]),
    );
  }
}

Future<void> openNewProject(BuildContext context, WidgetRef ref, String mode, {Composition draft = const Composition()}) async {
  final p = await ref.read(dbProvider).createProject(draft: draft);
  if (context.mounted) context.push('/projeto/${p.id}/$mode');
}

class _Hero extends StatelessWidget {
  const _Hero({required this.onCreate});
  final VoidCallback onCreate;
  @override
  Widget build(BuildContext context) => Panel(
        color: context.colors.primaryContainer, padding: const EdgeInsets.all(20), onTap: onCreate,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Qual história vira música hoje?', style: display(context, 24)), const SizedBox(height: 18),
          FilledButton.icon(key: const Key('criar_musica'), onPressed: onCreate, icon: const Icon(Icons.graphic_eq), label: const Text('Criar música')),
        ]),
      );
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Panel(onTap: onTap, child: Row(children: [Icon(icon, color: context.colors.primary, size: 22), const SizedBox(width: 10), Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)))]));
}

class ProjectCard extends ConsumerWidget {
  const ProjectCard(this.project, {super.key});
  final Project project;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsProvider).where((s) => s.projectId == project.id).toList();
    return Panel(padding: const EdgeInsets.all(12), onTap: () => context.push('/projeto/${project.id}'), child: Row(children: [
      if (songs.isNotEmpty) CoverImage(songs.first, size: 48) else Container(width: 48, height: 48, decoration: BoxDecoration(color: context.colors.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)), child: Icon(Icons.edit_note, color: context.colors.onSurfaceVariant)),
      const SizedBox(width: 14),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(project.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)), const SizedBox(height: 2),
        Text([if (project.draft.genre.isNotEmpty) project.draft.genre, songs.isEmpty ? 'Rascunho' : plural(songs.length, 'música', 'músicas'), formatDate(project.updatedAt)].join(' · '),
            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13.5)),
      ])),
      Icon(Icons.chevron_right, color: context.colors.onSurfaceVariant),
    ]));
  }
}

/// Andamento de uma geração. Sem porcentagem: os motores não informam o progresso real.
class TaskCard extends ConsumerWidget {
  const TaskCard(this.task, {super.key});
  final GenTask task;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = task, studio = ref.read(studioProvider), songs = ref.watch(songsProvider).where((s) => s.taskId == t.id).toList();
    final title = t.request.title.isEmpty ? 'Sua música' : t.request.title;
    return Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        if (t.active) SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, semanticsLabel: statusLabels[t.status]))
        else Icon(switch (t.status) { 'completed' => Icons.check_circle_outline, 'cancelled' => Icons.block, _ => Icons.error_outline }, size: 22, color: t.status == 'failed' ? context.colors.error : t.status == 'completed' ? context.colors.primary : context.colors.onSurfaceVariant),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          Text(statusLabels[t.status] ?? t.status, style: TextStyle(color: context.colors.onSurfaceVariant)),
        ])),
        if (t.active) TextButton(onPressed: () => guard(context, () => studio.cancelTask(t)), child: const Text('Cancelar')),
      ]),
      if (t.error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(t.error, style: const TextStyle(height: 1.4))),
      if (t.warning.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(t.warning, style: TextStyle(height: 1.4, color: context.colors.onSurfaceVariant))),
      if (songs.isNotEmpty) ...[const SizedBox(height: 8), for (final s in songs) SongTile(s, queue: songs)],
      if (t.status == 'failed' || t.status == 'cancelled') Align(alignment: Alignment.centerRight, child: TextButton.icon(icon: const Icon(Icons.refresh, size: 20), label: const Text('Tentar de novo'), onPressed: () async {
        if (t.maybeCharged && !await confirm(context, title: 'Gerar de novo?', text: 'O pedido anterior pode ter consumido créditos. Confira o histórico no provedor. Gerar de novo é uma cobrança nova.', action: 'Gerar de novo')) return;
        if (context.mounted) context.push('/projeto/${t.projectId}/gerar', extra: t.request);
      })),
    ]));
  }
}
