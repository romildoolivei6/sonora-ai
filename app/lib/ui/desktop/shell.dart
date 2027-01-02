import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/state.dart';
import '../chat.dart';
import '../models_ui.dart';
import '../panel_state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'library.dart';
import 'player_bar.dart';
import 'settings.dart';
import 'tune_panel.dart';

/// Janela do computador: conversas à esquerda, trabalho no centro, ajustes à direita e player embaixo.
class DesktopShell extends ConsumerStatefulWidget {
  const DesktopShell({super.key});
  @override
  ConsumerState<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<DesktopShell> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(studioProvider.notifier).refreshGpus());
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    super.dispose();
  }

  bool get _typing => FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() != null;

  bool get _onControl => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<InkWell>() != null || FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Slider>() != null;

  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final k = e.logicalKey, sections = ref.read(sectionProvider.notifier);
    // Com o foco em um botão, Espaço aciona o botão.
    if (k == LogicalKeyboardKey.space && !_typing && !_onControl) {
      final p = ref.read(playerProvider);
      if (p.current == null) return false;
      p.player.playing ? p.pause() : p.play();
      return true;
    }
    if (!HardwareKeyboard.instance.isControlPressed) return false;
    if (k == LogicalKeyboardKey.keyN) {
      _newSong();
    } else if (k == LogicalKeyboardKey.enter) {
      final id = ref.read(openProjectProvider), studio = ref.read(studioProvider.notifier), w = ref.read(studioProvider);
      if (id == null || w.locked || ref.read(sectionProvider) != Section.chat) return false;
      studio.db.project(id).then((p) {
        if (p != null && (p.draft.lyrics.isNotEmpty || p.draft.instrumental)) studio.generate(id, p.draft, count: studio.versions);
      });
    } else if (k == LogicalKeyboardKey.digit1) {
      sections.open(Section.chat);
    } else if (k == LogicalKeyboardKey.digit2) {
      sections.open(Section.songs);
    } else if (k == LogicalKeyboardKey.digit3) {
      sections.open(Section.models);
    } else if (k == LogicalKeyboardKey.comma) {
      sections.open(Section.settings);
    } else {
      return false;
    }
    return true;
  }

  void _newSong() {
    ref.read(openProjectProvider.notifier).open(null);
    ref.read(sectionProvider.notifier).open(Section.chat);
  }

  @override
  Widget build(BuildContext context) {
    final section = ref.watch(sectionProvider), panel = ref.watch(panelProvider), line = BorderSide(color: context.colors.outlineVariant);
    return Scaffold(bottomNavigationBar: const PlayerBar(), body: Row(children: [
        SizedBox(width: 268, child: Material(color: context.colors.surfaceContainerLow, shape: Border(right: line), child: _Sidebar(onNew: _newSong))),
        Expanded(child: switch (section) {
          Section.chat => LayoutBuilder(builder: (context, box) => Row(children: [
              Expanded(child: Stack(children: [
                Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: Padding(padding: const EdgeInsets.only(top: 12), child: Conversation(onModels: () => ref.read(sectionProvider.notifier).open(Section.models))))),
                if (panel == null) Positioned(top: 12, right: 12, child: IconButton.outlined(tooltip: 'Abrir os ajustes da música', icon: const Icon(Icons.tune), onPressed: () => ref.read(panelProvider.notifier).show(0))),
              ])),
              if (panel != null) SizedBox(width: box.maxWidth < 900 ? 300 : 340, child: Material(color: context.colors.surfaceContainerLow, shape: Border(left: line), child: const TunePanel())),
            ])),
          Section.songs => const LibraryView(),
          Section.models => const ModelsScreen(),
          Section.settings => const SettingsView(),
        }),
      ]));
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.onNew});
  final VoidCallback onNew;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(projectsProvider).value ?? const [], open = ref.watch(openProjectProvider), section = ref.watch(sectionProvider), w = ref.watch(studioProvider), studio = ref.read(studioProvider.notifier);
    ref.watch(settingsProvider);
    Widget nav(Section s, IconData icon, String label) => _Item(key: Key('ir_${s.name}'), icon: icon, label: label, selected: section == s, onTap: () => ref.read(sectionProvider.notifier).open(s));
    final gpu = studio.gpu;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(20, 20, 16, 16), child: Row(children: [const Logo(size: 32), const SizedBox(width: 10), Text('Sonora', style: display(context, 21))])),
      Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 12), child: FilledButton.icon(key: const Key('nova_musica'), style: FilledButton.styleFrom(minimumSize: const Size(64, 46)), onPressed: onNew, icon: const Icon(Icons.add, size: 20), label: const Text('Nova música'))),
      nav(Section.songs, Icons.library_music_outlined, 'Minhas músicas'),
      nav(Section.models, Icons.memory, 'Modelos de IA'),
      nav(Section.settings, Icons.settings_outlined, 'Configurações'),
      Padding(padding: const EdgeInsets.fromLTRB(22, 20, 16, 6), child: Text('Conversas', style: TextStyle(color: context.colors.onSurfaceVariant, fontWeight: FontWeight.w600, fontSize: 13.5))),
      Expanded(child: list.isEmpty
          ? Padding(padding: const EdgeInsets.symmetric(horizontal: 22), child: Text('Suas conversas ficam aqui.', style: TextStyle(color: context.colors.onSurfaceVariant)))
          : ListView.builder(padding: const EdgeInsets.only(bottom: 12), itemCount: list.length, itemBuilder: (context, i) {
              final p = list[i];
              return _Item(label: p.title, selected: section == Section.chat && open == p.id, onTap: () {
                ref.read(openProjectProvider.notifier).open(p.id);
                ref.read(sectionProvider.notifier).open(Section.chat);
              }, onDelete: () async {
                if (await confirm(context, title: 'Apagar conversa?', text: 'As músicas prontas continuam em Minhas músicas. Se uma estiver sendo criada nesta conversa, ela é cancelada.', action: 'Apagar', danger: true)) await studio.deleteConversation(p.id);
              });
            })),
      if (w.downloading || w.busy) Padding(padding: const EdgeInsets.fromLTRB(22, 10, 16, 4), child: _Status(w)),
      Padding(padding: const EdgeInsets.fromLTRB(22, 8, 16, 14), child: Row(children: [
        Icon(gpu == null ? Icons.developer_board : Icons.bolt, size: 18, color: context.colors.secondary), const SizedBox(width: 8),
        Expanded(child: Tooltip(message: 'Onde a música é calculada. Mude em Configurações.', child: Text(studio.gpus == null ? 'Procurando placa de vídeo...' : gpu?.name ?? 'Processador', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: context.colors.onSurfaceVariant)))),
      ])),
    ]);
  }
}

class _Status extends ConsumerWidget {
  const _Status(this.w);
  final Work w;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (label, value) = w.moving ? ('Mudando os modelos de pasta', null) : w.testing != null ? ('Testando: ${w.testing}', w.progress.fraction) : w.generating != null ? (w.progress.label, w.progress.fraction) : ('Baixando modelos', null);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), const SizedBox(height: 6),
      LinearProgressIndicator(value: value == 0 ? null : value, minHeight: 4, borderRadius: BorderRadius.circular(3)),
    ]);
  }
}

class _Item extends StatefulWidget {
  const _Item({super.key, required this.label, required this.selected, required this.onTap, this.icon, this.onDelete});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final VoidCallback? onDelete;
  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> {
  var _over = false;
  @override
  Widget build(BuildContext context) => MouseRegion(onEnter: (_) => setState(() => _over = true), onExit: (_) => setState(() => _over = false), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1), child: Material(
        color: widget.selected ? context.colors.primaryContainer : Colors.transparent, borderRadius: BorderRadius.circular(10),
        child: InkWell(borderRadius: BorderRadius.circular(10), onTap: widget.onTap, child: SizedBox(height: 40, child: Row(children: [
          const SizedBox(width: 12), if (widget.icon != null) ...[Icon(widget.icon, size: 20, color: widget.selected ? context.colors.onPrimaryContainer : context.colors.onSurfaceVariant), const SizedBox(width: 12)],
          Expanded(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500))),
          if (widget.onDelete != null && (_over || widget.selected)) IconButton(tooltip: 'Apagar conversa', iconSize: 18, constraints: const BoxConstraints.tightFor(width: 36, height: 36), padding: EdgeInsets.zero, icon: const Icon(Icons.delete_outline), onPressed: widget.onDelete) else const SizedBox(width: 10),
        ]))),
      )));
}
