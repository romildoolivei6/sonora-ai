import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/util.dart';
import '../data/lyrics.dart';
import '../data/models.dart';
import '../data/state.dart';
import 'theme.dart';
import 'widgets.dart';

const _maxLyrics = 6000;

class LyricsScreen extends ConsumerStatefulWidget {
  const LyricsScreen(this.projectId, {super.key});
  final String projectId;
  @override
  ConsumerState<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends ConsumerState<LyricsScreen> {
  final _text = TextEditingController(), _focus = FocusNode();
  TextHistory? _history;
  Timer? _save;
  var _organize = false, _busy = false, _saved = true;
  late final Studio _studio = ref.read(studioProvider);

  @override
  void initState() {
    super.initState();
    _studio.db.project(widget.projectId).then((p) {
      if (!mounted || p == null) return;
      _text.text = p.draft.lyrics;
      setState(() => _history = TextHistory(p.draft.lyrics));
    });
  }

  @override
  void dispose() {
    if (_save?.isActive ?? false) {
      _save!.cancel();
      _persist(_text.text);
    }
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _persist(String text) async {
    final p = await _studio.db.project(widget.projectId);
    if (p == null) return;
    await _studio.db.saveDraft(widget.projectId, p.draft.withFields({'lyrics': text}));
    if (mounted) setState(() => _saved = true);
  }

  void _changed(String v, {bool typing = true}) {
    _history!.push(v, typing: typing);
    _save?.cancel();
    setState(() => _saved = false);
    _save = Timer(const Duration(milliseconds: 500), () => _persist(v));
  }

  /// Troca o texto por uma ação (IA, parte nova, versão antiga). Dá para desfazer.
  void _replace(String v, {int? cursor}) {
    final t = v.length > _maxLyrics ? v.substring(0, _maxLyrics) : v;
    _text.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: (cursor ?? t.length).clamp(0, t.length)));
    _changed(t, typing: false);
  }

  void _step(String v) {
    _text.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
    _save?.cancel();
    _persist(v);
    setState(() {});
  }

  Future<void> _insertSection() async {
    final name = await pickOne(context, title: 'Adicionar parte', options: sectionNames, custom: 'Outra parte');
    if (name == null) return;
    final tag = '[${numberedSection(name.replaceAll(RegExp(r'[\[\]]'), ''), parseSections(_text.text))}]\n', at = _text.selection.isValid ? _text.selection.end : _text.text.length;
    // Nunca corta uma linha ao meio: a parte entra depois da linha do cursor.
    final end = _text.text.indexOf('\n', at), cut = end < 0 ? _text.text.length : end;
    final before = _text.text.substring(0, cut).trimRight(), after = _text.text.substring(cut).trimLeft();
    final head = '${before.isEmpty ? '' : '$before\n\n'}$tag';
    _replace('$head${after.isEmpty ? '' : '\n$after'}', cursor: head.length);
    _focus.requestFocus();
  }

  Future<void> _ai(String action, {String selection = '', TextRange? range, String instruction = ''}) async {
    final provider = ref.read(chosenProvider('lyrics'));
    if (provider == null) {
      context.toast('O assistente de letras ainda não está configurado.', action: SnackBarAction(label: 'Configurar', onPressed: () => context.push('/ajustes/ia')));
      return;
    }
    setState(() => _busy = true);
    final before = _text.text;
    await guard(context, () async {
      final p = (await _studio.db.project(widget.projectId))!, c = p.draft.withFields({'lyrics': before});
      final r = await _studio.api!.lyrics(provider.id, action, c, selection: selection, instruction: instruction);
      if (!mounted) return;
      if (action == 'title') {
        final t = await pickOne(context, title: 'Escolha o título', options: (r['titles'] as List).cast<String>(), selected: c.title);
        if (t == null) return;
        await _studio.db.saveDraft(widget.projectId, c.withFields({'title': t}));
        return;
      }
      await _studio.db.addLyricsVersion(widget.projectId, 'Antes da IA', before);
      final out = r['lyrics'] as String;
      _replace(range == null ? out : before.replaceRange(range.start, range.end, out));
      await _studio.db.addLyricsVersion(widget.projectId, const {'create': 'Criada com IA', 'improve': 'Melhorada com IA', 'chorus': 'Refrão novo'}[action] ?? 'Trecho reescrito', _text.text);
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _aiMenu() {
    final sel = _text.selection, hasSel = sel.isValid && !sel.isCollapsed, empty = _text.text.trim().isEmpty;
    return actionSheet(context, actions: [
      if (hasSel) (Icons.short_text, 'Reescrever o trecho selecionado', () => _rewrite(TextRange(start: sel.start, end: sel.end))),
      (Icons.auto_awesome_outlined, empty ? 'Gerar letra' : 'Gerar uma letra nova', () async {
        final p = await _studio.db.project(widget.projectId);
        if (!mounted) return;
        final idea = await askText(context, title: 'Sobre o que é a letra?', initial: p?.draft.theme ?? '', action: 'Gerar', multiline: true, maxLength: 1000);
        if (idea != null) await _ai('create', instruction: 'Tema: $idea');
      }),
      if (!empty) ...[(Icons.auto_fix_high, 'Melhorar a letra', () => _ai('improve')), (Icons.repeat, 'Criar outro refrão', () => _ai('chorus')), (Icons.title, 'Sugerir títulos', () => _ai('title'))],
    ]);
  }

  Future<void> _rewrite(TextRange r) async {
    final how = await askText(context, title: 'Como reescrever?', hint: 'Mais poético, com outra rima', action: 'Reescrever', multiline: true, maxLength: 500);
    if (how != null) await _ai('rewrite', selection: _text.text.substring(r.start, r.end), range: r, instruction: how);
  }

  Future<void> _versions() => showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, useRootNavigator: true, builder: (_) => _VersionsSheet(projectId: widget.projectId, current: () => _text.text, onRestore: _replace));

  @override
  Widget build(BuildContext context) {
    final h = _history, project = ref.watch(projectProvider(widget.projectId)).value;
    if (h == null) return const SubPage(title: 'Letra', children: []);
    final sections = parseSections(_text.text), keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      appBar: AppBar(leading: const BackIcon(), title: InkWell(onTap: () async {
        final t = await askText(context, title: 'Título da música', initial: project?.draft.title ?? '');
        if (t != null) await _studio.db.saveDraft(widget.projectId, (await _studio.db.project(widget.projectId))!.draft.withFields({'title': t}));
      }, child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(project?.draft.title.isNotEmpty == true ? project!.draft.title : 'Letra sem título', overflow: TextOverflow.ellipsis))), actions: [
        IconButton(key: const Key('organizar'), tooltip: _organize ? 'Voltar ao texto' : 'Organizar partes', icon: Icon(_organize ? Icons.notes : Icons.swap_vert), onPressed: () => setState(() => _organize = !_organize)),
        IconButton(tooltip: 'Versões', icon: const Icon(Icons.history), onPressed: _versions),
      ]),
      body: SafeArea(top: false, child: Column(children: [
        if (_busy) const LinearProgressIndicator(semanticsLabel: 'Escrevendo'),
        Expanded(child: _organize
            ? ReorderableListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), buildDefaultDragHandles: false,
                header: Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 12), child: Text('Arraste para mudar a ordem.', style: TextStyle(color: context.colors.onSurfaceVariant))),
                onReorderItem: (a, b) {
                  final list = [...sections];
                  list.insert(b, list.removeAt(a));
                  _replace(joinSections(list));
                },
                children: [
                  for (final (i, s) in sections.indexed)
                    Padding(key: ValueKey('$i${s.name}'), padding: const EdgeInsets.only(bottom: 10), child: Panel(padding: const EdgeInsets.fromLTRB(16, 8, 4, 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(s.name, style: TextStyle(fontWeight: FontWeight.w700, color: context.colors.primary))),
                        IconButton(tooltip: 'Opções de ${s.name}', icon: const Icon(Icons.more_horiz), onPressed: () => actionSheet(context, actions: [
                          (Icons.auto_fix_high, 'Reescrever com IA', () {
                            final start = joinSections(sections.sublist(0, i)).length + (i == 0 ? 0 : 2) + s.name.length + 3;
                            if (s.text.isEmpty) return;
                            _replace(joinSections(sections));
                            _rewrite(TextRange(start: start, end: start + s.text.length));
                          }),
                          (Icons.copy, 'Duplicar', () => _replace(joinSections([...sections]..insert(i + 1, s)))),
                          (Icons.drive_file_rename_outline, 'Trocar o nome da parte', () async {
                            final n = await pickOne(context, title: 'Nome da parte', options: sectionNames, custom: 'Outro nome');
                            if (n != null) _replace(joinSections([...sections]..[i] = LyricSection(numberedSection(n.replaceAll(RegExp(r'[\[\]]'), ''), sections), s.text)));
                          }),
                          (Icons.delete_outline, 'Excluir parte', () => _replace(joinSections([...sections]..removeAt(i)))),
                        ])),
                        ReorderableDragStartListener(index: i, child: Semantics(label: 'Arrastar ${s.name}', child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_handle)))),
                      ]),
                      Text(s.text.isEmpty ? 'Sem letra' : s.text, style: TextStyle(height: 1.5, color: s.text.isEmpty ? context.colors.onSurfaceVariant : null)),
                    ]))),
                ])
            : TextField(key: const Key('editor_letra'), controller: _text, focusNode: _focus, enabled: !_busy, expands: true, maxLines: null, minLines: null, textAlignVertical: TextAlignVertical.top, textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(_maxLyrics)], style: const TextStyle(fontSize: 17, height: 1.65), onChanged: _changed,
                decoration: const InputDecoration(filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, disabledBorder: InputBorder.none, contentPadding: EdgeInsets.fromLTRB(20, 8, 20, 24),
                    hintText: '[Verso 1]\nEscreva ou cole sua letra aqui\n\n[Refrão]\nAs partes ficam entre colchetes', hintMaxLines: 6))),
        const Divider(),
        Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 4), child: Row(children: [
          IconButton(key: const Key('desfazer'), tooltip: 'Desfazer', onPressed: h.canUndo && !_busy ? () => _step(h.undo()) : null, icon: const Icon(Icons.undo)),
          IconButton(key: const Key('refazer'), tooltip: 'Refazer', onPressed: h.canRedo && !_busy ? () => _step(h.redo()) : null, icon: const Icon(Icons.redo)),
          IconButton(key: const Key('adicionar_parte'), tooltip: 'Adicionar parte', onPressed: _busy ? null : _insertSection, icon: const Icon(Icons.playlist_add)),
          Expanded(child: Text('${_text.text.length} de $_maxLyrics\n${_saved ? 'Salvo' : 'Salvando...'}', key: const Key('contador'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, height: 1.35, color: context.colors.onSurfaceVariant))),
          FilledButton.tonalIcon(style: FilledButton.styleFrom(minimumSize: const Size(64, 44), padding: const EdgeInsets.symmetric(horizontal: 14)), onPressed: _busy ? null : _aiMenu, icon: const Icon(Icons.auto_awesome_outlined, size: 18), label: const Text('IA')),
        ])),
        if (!keyboard) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: Row(children: [
          Expanded(child: OutlinedButton(key: const Key('salvar_versao'), onPressed: _text.text.trim().isEmpty ? null : () async {
            final label = await askText(context, title: 'Salvar versão', initial: 'Versão de ${formatDate(nowMs())}');
            if (label == null) return;
            await _studio.db.addLyricsVersion(widget.projectId, label, _text.text);
            if (context.mounted) context.toast('Versão salva');
          }, child: const Text('Salvar versão'))), const SizedBox(width: 12),
          Expanded(child: FilledButton(onPressed: _busy || _text.text.trim().isEmpty ? null : () async {
            _save?.cancel();
            await _persist(_text.text);
            if (context.mounted) context.push('/projeto/${widget.projectId}/avancado');
          }, child: const Text('Continuar'))),
        ])),
      ])),
    );
  }
}

class _VersionsSheet extends ConsumerWidget {
  const _VersionsSheet({required this.projectId, required this.current, required this.onRestore});
  final String projectId;
  final String Function() current;
  final void Function(String) onRestore;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(versionsProvider(projectId)).value ?? const [], db = ref.read(dbProvider);
    return ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8), child: list.isEmpty
        ? const EmptyState(icon: Icons.history, title: 'Nenhuma versão salva', text: 'Salve uma versão antes de mudanças grandes para poder voltar a ela.')
        : ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 24), children: [
            for (final v in list)
              ExpansionTile(shape: const Border(), title: Text(v.label, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text('${formatDate(v.createdAt)} · ${plural(v.content.length, 'caractere', 'caracteres')}'), childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12), expandedCrossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.content, style: const TextStyle(height: 1.5)), const SizedBox(height: 8),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => db.deleteLyricsVersion(v.id), child: const Text('Excluir')),
                  FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 44)), onPressed: () async {
                    await db.addLyricsVersion(projectId, 'Antes de restaurar', current());
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    onRestore(v.content);
                  }, child: const Text('Usar esta')),
                ]),
              ]),
          ]));
  }
}

/// Marca o tempo de cada linha com a música tocando. É daqui que sai a letra sincronizada.
class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen(this.id, {super.key});
  final String id;
  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> {
  final _marks = <TimedLine>[], _scroll = ScrollController();
  List<String> _lines = [];
  Song? _song;
  static const _row = 52.0;

  @override
  void initState() {
    super.initState();
    ref.read(dbProvider).song(widget.id).then((s) {
      if (mounted) setState(() {
        _song = s;
        _lines = sungLines(s?.lyrics ?? '');
      });
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(_marks.clear);
    final studio = ref.read(studioProvider), player = ref.read(playerProvider);
    await guard(context, () => studio.play([_song!]));
    await player.setSpeed(1);
    await player.seek(Duration.zero);
  }

  void _mark() {
    final ms = ref.read(playerProvider).player.position.inMilliseconds;
    if (_marks.isNotEmpty && ms <= _marks.last.ms) return;
    HapticFeedback.selectionClick();
    setState(() => _marks.add(TimedLine(ms, _lines[_marks.length])));
    if (_scroll.hasClients) _scroll.animateTo(((_marks.length - 2) * _row).clamp(0, _scroll.position.maxScrollExtent), duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final s = _song;
    if (s == null) return const SubPage(title: 'Sincronizar letra', children: []);
    final current = ref.watch(currentSongProvider).value?.id == s.id, done = _marks.length == _lines.length && _lines.isNotEmpty;
    return Scaffold(
      appBar: AppBar(leading: const BackIcon(), title: const Text('Sincronizar letra')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 12), child: Text(done ? 'Pronto. Salve para ver a letra acompanhando a música.' : 'Toque em Marcar no momento em que cada linha começa a ser cantada.', style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4))),
        Expanded(child: ListView.builder(controller: _scroll, padding: const EdgeInsets.symmetric(horizontal: 20), itemExtent: _row, itemCount: _lines.length, itemBuilder: (_, i) => Row(children: [
          SizedBox(width: 56, child: Text(i < _marks.length ? formatDuration(_marks[i].ms) : '', style: TextStyle(color: context.colors.primary, fontWeight: FontWeight.w600))),
          Expanded(child: Text(_lines[i], maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: i == _marks.length ? FontWeight.w700 : FontWeight.w400, color: i < _marks.length ? context.colors.onSurfaceVariant : null))),
        ]))),
        SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12), child: Column(children: [
          if (done)
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)), onPressed: () async {
              await ref.read(dbProvider).updateSong(s.id, {'timed': _encode(_marks)});
              if (context.mounted) context.pop();
            }, child: const Text('Salvar sincronização'))
          else
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)), onPressed: current ? _mark : _start, child: Text(current ? 'Marcar' : 'Começar')),
          if (_marks.isNotEmpty) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            TextButton(onPressed: _start, child: const Text('Recomeçar')),
            TextButton(onPressed: () {
              setState(_marks.removeLast);
              ref.read(playerProvider).seek(Duration(milliseconds: _marks.isEmpty ? 0 : _marks.last.ms));
            }, child: const Text('Voltar uma linha')),
          ]),
        ]))),
      ]),
    );
  }
}

String _encode(List<TimedLine> t) => Song(id: '', title: '', createdAt: 0, timed: t).toRow()['timed']! as String;
