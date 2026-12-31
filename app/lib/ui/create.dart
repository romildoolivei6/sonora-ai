import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import 'home.dart';
import 'theme.dart';
import 'widgets.dart';

class CreateScreen extends ConsumerStatefulWidget {
  const CreateScreen({super.key});
  @override
  ConsumerState<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends ConsumerState<CreateScreen> {
  final _idea = TextEditingController();
  static const _examples = [
    'Um funk engraçado sobre um analista de TI saindo de férias', 'Um sertanejo para o aniversário de casamento dos meus pais',
    'Uma canção de ninar com o nome da minha filha', 'Um pagode sobre o churrasco de domingo',
  ];

  @override
  void dispose() {
    _idea.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final text = _idea.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    final p = await ref.read(dbProvider).createProject(draft: Composition(theme: text));
    ref.read(studioProvider).send(p.id, text);
    _idea.clear();
    if (mounted) context.push('/projeto/${p.id}/chat');
  }

  @override
  Widget build(BuildContext context) {
    final assistant = ref.watch(chosenProvider('lyrics'));
    return ListView(padding: const EdgeInsets.fromLTRB(20, 18, 20, 24), children: [
      Text('Criar', style: display(context, 26)), const SizedBox(height: 18),
      TextField(key: const Key('ideia'), controller: _idea, minLines: 3, maxLines: 6, maxLength: 1000, textCapitalization: TextCapitalization.sentences, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'Conte a ideia: o tema, o clima, o ritmo...', counterText: '')),
      const SizedBox(height: 12),
      FilledButton.icon(key: const Key('comecar_conversa'), onPressed: assistant == null || _idea.text.trim().isEmpty ? null : _start, icon: const Icon(Icons.forum_outlined), label: const Text('Criar com o assistente')),
      if (assistant == null)
        Padding(padding: const EdgeInsets.only(top: 12), child: Notice('O assistente precisa de um servidor conectado, com um provedor de letras configurado.', action: 'Configurar', onTap: () => context.push('/ajustes/ia')))
      else ...[
        const SizedBox(height: 16),
        for (final e in _examples)
          Align(alignment: Alignment.centerLeft, child: TextButton(style: TextButton.styleFrom(alignment: Alignment.centerLeft, padding: EdgeInsets.zero, foregroundColor: context.colors.onSurfaceVariant),
              onPressed: () => setState(() => _idea.text = e), child: Text('“$e”', style: const TextStyle(fontWeight: FontWeight.w400)))),
      ],
      const SectionTitle('Ou comece do seu jeito'),
      Panel(padding: EdgeInsets.zero, child: Column(children: [
        ListTile(key: const Key('modo_avancado'), leading: const Icon(Icons.tune), title: const Text('Modo avançado'), subtitle: const Text('Escolha gênero, voz, instrumentos e andamento'), onTap: () => openNewProject(context, ref, 'avancado')),
        const Divider(),
        ListTile(key: const Key('escrever_letra'), leading: const Icon(Icons.edit_outlined), title: const Text('Escrever a letra'), subtitle: const Text('Comece pelo texto. Funciona sem internet'), onTap: () => openNewProject(context, ref, 'letra')),
      ])),
    ]);
  }
}

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen(this.projectId, {super.key});
  final String projectId;
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController(), _scroll = ScrollController();
  static const _quick = {
    'Melhorar letra': 'Melhore a letra: rimas, métrica e imagens, sem mudar o tema.', 'Alterar refrão': 'Crie um refrão novo, mais marcante.', 'Mais engraçada': 'Deixe a letra mais engraçada.',
    'Mais emocionante': 'Deixe a letra mais emocionante.', 'Alterar estilo': null, 'Criar outra versão': 'Crie outra versão completa, com outra letra sobre o mesmo tema.',
  };

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send([String? text]) {
    final t = (text ?? _text.text).trim();
    if (t.isEmpty) return;
    ref.read(studioProvider).send(widget.projectId, t);
    if (text == null) _text.clear();
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.projectId, project = ref.watch(projectProvider(id)).value, messages = ref.watch(messagesProvider(id)).value ?? const [];
    final busy = ref.watch(progressProvider.select((p) => p.containsKey('chat_$id'))), draft = project?.draft ?? const Composition();
    final hasSong = draft.lyrics.trim().isNotEmpty || (draft.instrumental && draft.genre.isNotEmpty);
    final lastDraft = messages.lastWhereOrNull((m) => m.draft != null)?.id;
    final tasks = {for (final t in ref.watch(tasksProvider).value ?? const <GenTask>[]) t.id: t};
    return Scaffold(
      appBar: AppBar(leading: const BackIcon(), title: Text(project?.title ?? 'Assistente'), actions: [IconButton(tooltip: 'Abrir projeto', icon: const Icon(Icons.folder_outlined), onPressed: () => context.push('/projeto/$id'))]),
      body: SafeArea(top: false, child: Column(children: [
        Expanded(child: messages.isEmpty && !busy
            ? const Center(child: SingleChildScrollView(child: EmptyState(icon: Icons.forum_outlined, title: 'Seu produtor musical', text: 'Conte a história, o clima e o ritmo. Eu crio a letra, e você ajusta até ficar do seu jeito.')))
            : ListView(controller: _scroll, reverse: true, padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: [
                if (busy) const _Thinking(),
                for (final m in messages.reversed)
                  Padding(key: ValueKey(m.id), padding: const EdgeInsets.only(bottom: 12), child: switch (m.role) {
                    'task' => tasks[m.taskId] == null ? const SizedBox.shrink() : TaskCard(tasks[m.taskId]!),
                    'error' => Notice(m.content, error: true, action: 'Tentar de novo', onTap: busy ? null : () => ref.read(studioProvider).send(id, '')),
                    _ => _Bubble(m, onOpen: m.id == lastDraft ? () => context.push('/projeto/$id/letra') : null),
                  }),
              ])),
        if (hasSong) SizedBox(height: 56, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          Center(child: FilledButton.icon(key: const Key('gerar_musica'), style: FilledButton.styleFrom(minimumSize: const Size(64, 44), padding: const EdgeInsets.symmetric(horizontal: 16)), icon: const Icon(Icons.graphic_eq, size: 20), label: const Text('Gerar música'), onPressed: busy ? null : () => context.push('/projeto/$id/gerar'))),
          for (final q in _quick.entries) Padding(padding: const EdgeInsets.only(left: 8), child: Center(child: ActionChip(label: Text(q.key), onPressed: busy ? null : () async {
            if (q.value != null) return _send(q.value);
            final g = await pickOne(context, title: 'Novo estilo', options: genres, selected: draft.genre, custom: 'Outro estilo');
            if (g != null) _send('Mude o estilo para $g e adapte a letra, o andamento e os instrumentos.');
          }))),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(16, 8, 8, 10), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: TextField(key: const Key('mensagem'), controller: _text, minLines: 1, maxLines: 5, maxLength: 4000, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Peça uma música ou um ajuste', counterText: ''))),
          const SizedBox(width: 4),
          ListenableBuilder(listenable: _text, builder: (_, _) => IconButton.filled(key: const Key('enviar'), tooltip: 'Enviar', iconSize: 24, constraints: const BoxConstraints.tightFor(width: 50, height: 50), onPressed: busy || _text.text.trim().isEmpty ? null : _send, icon: const Icon(Icons.arrow_upward))),
        ])),
      ])),
    );
  }
}

extension _LastWhere<T> on List<T> {
  T? lastWhereOrNull(bool Function(T) test) {
    for (final x in reversed) {
      if (test(x)) return x;
    }
    return null;
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking();
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 12), child: Row(children: [
        const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.5)), const SizedBox(width: 12), Text('Compondo...', style: TextStyle(color: context.colors.onSurfaceVariant)),
      ]));
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, {this.onOpen});
  final ChatMessage m;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context) {
    final mine = m.role == 'user', d = m.draft;
    return Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
      if (mine)
        Container(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), decoration: BoxDecoration(color: context.colors.primaryContainer, borderRadius: BorderRadius.circular(18)),
            child: SelectableText(m.content, style: const TextStyle(fontSize: 16, height: 1.4)))
      else
        SelectableText(m.content, style: const TextStyle(fontSize: 16, height: 1.45)),
      if (d != null) ...[
        const SizedBox(height: 10),
        Panel(onTap: onOpen, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(d.title, style: display(context, 18, weight: FontWeight.w600)), const SizedBox(height: 4),
          Text([d.genre, d.mood, if (d.bpm != null) '${d.bpm} BPM', d.instrumental ? 'Instrumental' : d.vocals.join(', ')].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4)),
          if (d.lyrics.isNotEmpty) ...[const SizedBox(height: 14), Text(d.lyrics, style: const TextStyle(height: 1.55, fontSize: 15))],
          if (onOpen != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text('Editar letra', style: TextStyle(color: context.colors.primary, fontWeight: FontWeight.w600))),
        ])),
      ],
    ]);
  }
}

class AdvancedScreen extends ConsumerStatefulWidget {
  const AdvancedScreen(this.projectId, {super.key});
  final String projectId;
  @override
  ConsumerState<AdvancedScreen> createState() => _AdvancedScreenState();
}

class _AdvancedScreenState extends ConsumerState<AdvancedScreen> {
  final _fields = {for (final k in ['title', 'description', 'theme', 'subgenre', 'production', 'avoid', 'seed', 'style_prompt']) k: TextEditingController()};
  Composition? _c;

  @override
  void initState() {
    super.initState();
    ref.read(dbProvider).project(widget.projectId).then((p) {
      if (!mounted || p == null) return;
      final j = p.draft.toJson();
      for (final e in _fields.entries) {
        final v = j[e.key];
        e.value.text = v is List ? v.join(', ') : '${v ?? ''}';
      }
      setState(() => _c = p.draft);
    });
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _set(Map<String, dynamic> changes) {
    setState(() => _c = _c!.withFields(changes));
    ref.read(dbProvider).saveDraft(widget.projectId, _c!);
  }

  Widget _text(String key, String label, {String? hint, int max = 200, int lines = 1, Object? Function(String)? parse, TextInputType? type}) => Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(
        key: Key('campo_$key'), controller: _fields[key], maxLength: max, minLines: lines, maxLines: lines == 1 ? 1 : lines + 3, keyboardType: type, textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: label, hintText: hint, counterText: ''), onChanged: (v) => _set({key: parse == null ? v : parse(v)})));

  @override
  Widget build(BuildContext context) {
    // A letra pode mudar no editor, aberto por cima desta tela.
    ref.listen(projectProvider(widget.projectId), (_, next) {
      final lyrics = next.value?.draft.lyrics;
      if (lyrics != null && _c != null && lyrics != _c!.lyrics) setState(() => _c = _c!.withFields({'lyrics': lyrics}));
    });
    final c = _c, id = widget.projectId, engine = ref.watch(chosenProvider('music'));
    if (c == null) return const SubPage(title: 'Modo avançado', children: []);

    /// Sem motor conectado nada é bloqueado: a música fica guardada como rascunho.
    String? off(String param) => engine == null || engine.supports(param) ? null : engine.reason(param) ?? 'O ${engine.name} não aceita este ajuste.';
    final minD = engine?.minDuration ?? 10, maxD = engine?.maxDuration ?? 600, duration = c.durationS.clamp(minD, maxD);
    final maxV = engine?.maxVersions ?? 4;
    Widget level(String key, String label, String value, List<String> options) => Padding(padding: const EdgeInsets.only(bottom: 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: context.colors.onSurfaceVariant)), const SizedBox(height: 6),
          if (off(key) != null) Text(off(key)!, style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4)) else ChoiceWrap(options: options, selected: [value], onChanged: (v) => _set({key: v.isEmpty ? '' : v.last})),
        ]));
    const gap = SizedBox(height: 12);

    return SubPage(
      title: 'Modo avançado',
      actions: [IconButton(tooltip: 'Abrir projeto', icon: const Icon(Icons.folder_outlined), onPressed: () => context.push('/projeto/$id'))],
      bottom: FilledButton.icon(key: const Key('revisar'), icon: const Icon(Icons.graphic_eq), label: const Text('Revisar e gerar'), onPressed: () => context.push('/projeto/$id/gerar')),
      children: [
        _text('title', 'Título'),
        _text('theme', 'Tema', hint: 'Sobre o que é a música', max: 1000, lines: 2),
        _text('description', 'Descrição', hint: 'Opcional', max: 1000, lines: 2),
        PickField(key: const Key('genero'), label: 'Gênero principal', value: c.genre.isEmpty ? 'Escolher' : c.genre, onTap: () async {
          final g = await pickOne(context, title: 'Gênero principal', options: genres, selected: c.genre, custom: 'Outro estilo');
          if (g != null) _set({'genre': g});
        }), gap,
        _text('subgenre', 'Subgênero', hint: 'Opcional', max: 80),
        Row(children: [
          Expanded(child: PickField(label: 'Sentimento', value: c.mood.isEmpty ? 'Escolher' : c.mood, onTap: () async {
            final m = await pickOne(context, title: 'Sentimento', options: moods, selected: c.mood, custom: 'Outro sentimento');
            if (m != null) _set({'mood': m});
          })), const SizedBox(width: 12),
          Expanded(child: PickField(label: 'Idioma', value: languages[c.language]!, onTap: () async {
            final l = await pickOne(context, title: 'Idioma da letra', options: languages.keys.toList(), selected: c.language, label: (k) => languages[k]!);
            if (l != null) _set({'language': l});
          })),
        ]),
        const SectionTitle('Voz'),
        ChoiceWrap(options: vocalOptions, selected: c.vocals, multiple: true, onChanged: (v) => _set({'vocals': v.lastOrNull == noVocals ? [noVocals] : v.where((x) => x != noVocals).toList()})),
        if (!c.instrumental) ...[
          const SectionTitle('Letra'),
          Panel(key: const Key('abrir_letra'), onTap: () => context.push('/projeto/$id/letra'), child: Row(children: [
            Expanded(child: Text(c.lyrics.trim().isEmpty ? 'Escrever, colar ou gerar com IA' : c.lyrics.trim(), maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(height: 1.5))), Icon(Icons.edit_outlined, color: context.colors.primary),
          ])),
        ],
        const SectionTitle('Instrumentos'),
        ChoiceWrap(options: instrumentOptions, selected: c.instruments, multiple: true, onChanged: (v) => _set({'instruments': v})),
        SectionTitle('Duração: ${formatDuration(duration * 1000)}'),
        Slider(value: duration.toDouble(), min: minD.toDouble(), max: maxD.toDouble(), divisions: (maxD - minD) ~/ 5, label: formatDuration(duration * 1000), onChanged: (v) => _set({'duration_s': (v / 5).round() * 5 < minD ? minD : (v / 5).round() * 5})),
        SectionTitle('Versões: ${c.versions.clamp(1, maxV)}', top: 16),
        ChoiceWrap(options: [for (var i = 1; i <= maxV; i++) '$i'], selected: ['${c.versions.clamp(1, maxV)}'], onChanged: (v) => _set({'versions': int.parse(v.lastOrNull ?? '1')})),
        const SizedBox(height: 20),
        Panel(padding: EdgeInsets.zero, child: Theme(data: Theme.of(context).copyWith(dividerColor: Colors.transparent), child: ExpansionTile(key: const Key('mais_ajustes'), title: const Text('Mais ajustes'), subtitle: const Text('Andamento, tom, energia e produção'), childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
          PickField(label: 'BPM', value: c.bpm == null ? 'Automático' : '${c.bpm}', reason: off('bpm'), onTap: () async {
            final v = await showModalBottomSheet<int>(context: context, useRootNavigator: true, builder: (_) => _BpmSheet(c.bpm ?? 120));
            if (v != null) _set({'bpm': v == 0 ? null : v});
          }), gap,
          PickField(label: 'Tom', value: c.key == null ? 'Automático' : musicalKeys[c.key] ?? c.key!, reason: off('key'), onTap: () async {
            final v = await pickOne(context, title: 'Tom', options: ['', ...musicalKeys.keys], selected: c.key ?? '', label: (k) => k.isEmpty ? 'Automático' : musicalKeys[k]!);
            if (v != null) _set({'key': v});
          }), gap,
          PickField(label: 'Compasso', value: c.timeSignature == null ? 'Automático' : timeSignatures[c.timeSignature]!, reason: off('time_signature'), onTap: () async {
            final v = await pickOne(context, title: 'Compasso', options: ['', ...timeSignatures.keys.map((k) => '$k')], selected: '${c.timeSignature ?? ''}', label: (k) => k.isEmpty ? 'Automático' : timeSignatures[int.parse(k)]!);
            if (v != null) _set({'time_signature': int.tryParse(v)});
          }), const SizedBox(height: 16),
          level('energy', 'Energia', c.energy, levels), level('intensity', 'Intensidade', c.intensity, levels),
          level('quality', 'Qualidade', c.quality, ((engine?.capabilities['quality'] as List?) ?? const ['Rápida', 'Padrão', 'Alta']).cast<String>()),
          _text('production', 'Estilo de produção', hint: 'Acústico, ao vivo, minimalista', max: 300),
          _text('style_prompt', 'Estilo em inglês para o motor', hint: 'Opcional', max: 600, lines: 2),
          if (off('avoid') != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: PickField(label: 'Estilos a evitar', value: '', reason: off('avoid')))
          else _text('avoid', 'Estilos a evitar', hint: 'Separe por vírgula', max: 400, parse: (v) => v.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).take(20).map((x) => x.length > 80 ? x.substring(0, 80) : x).toList()),
          _text('seed', 'Seed', hint: 'Automática', max: 10, type: TextInputType.number, parse: (v) {
            final n = int.tryParse(v);
            return n == null || n < 0 || n > 2147483647 ? null : n;
          }),
          for (final p in ['bpm', 'seed']) if (engine?.supports(p) == true && engine?.reason(p) != null) Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('${p == 'bpm' ? 'BPM' : 'Seed'}: ${engine!.reason(p)}', style: TextStyle(fontSize: 13, color: context.colors.onSurfaceVariant, height: 1.4)))),
        ]))),
      ],
    );
  }
}

class _BpmSheet extends StatefulWidget {
  const _BpmSheet(this.value);
  final int value;
  @override
  State<_BpmSheet> createState() => _BpmSheetState();
}

class _BpmSheetState extends State<_BpmSheet> {
  late var _v = widget.value;
  @override
  Widget build(BuildContext context) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('$_v BPM', style: display(context, 30)), const SizedBox(height: 8),
        Row(children: [
          IconButton(tooltip: 'Diminuir', onPressed: _v > 30 ? () => setState(() => _v--) : null, icon: const Icon(Icons.remove)),
          Expanded(child: Slider(value: _v.toDouble(), min: 30, max: 300, onChanged: (x) => setState(() => _v = x.round()))),
          IconButton(tooltip: 'Aumentar', onPressed: _v < 300 ? () => setState(() => _v++) : null, icon: const Icon(Icons.add)),
        ]), const SizedBox(height: 12),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, 0), child: const Text('Automático'))), const SizedBox(width: 12), Expanded(child: FilledButton(onPressed: () => Navigator.pop(context, _v), child: const Text('Usar'))),
        ]),
      ])));
}

/// Última conferência antes de gerar: letra final, motor e custo.
class ApproveScreen extends ConsumerStatefulWidget {
  const ApproveScreen(this.projectId, {super.key, this.request});
  final String projectId;
  final Composition? request;
  @override
  ConsumerState<ApproveScreen> createState() => _ApproveScreenState();
}

class _ApproveScreenState extends ConsumerState<ApproveScreen> {
  Composition? _c;
  Map<String, dynamic>? _cost;
  String? _error;
  var _sending = false;
  String? _checkedFor;

  @override
  void initState() {
    super.initState();
    if (widget.request != null) _c = widget.request;
    ref.read(dbProvider).project(widget.projectId).then((p) {
      if (mounted && _c == null && p != null) setState(() => _c = p.draft);
    });
  }

  Future<void> _estimate(ProviderInfo p) async {
    final fit = _c!.withFields({'duration_s': _c!.durationS.clamp(p.minDuration, p.maxDuration), 'versions': _c!.versions.clamp(1, p.maxVersions)});
    if (fit.durationS != _c!.durationS || fit.versions != _c!.versions) setState(() => _c = fit);
    final key = '${p.id}${_c!.toJson()}';
    if (_checkedFor == key) return;
    _checkedFor = key;
    try {
      final r = await ref.read(studioProvider).api!.estimate(p.id, _c!);
      if (mounted) setState(() => (_cost, _error) = (r, null));
    } catch (e) {
      if (mounted) setState(() => (_cost, _error) = (null, '$e'));
    }
  }

  Future<void> _go(ProviderInfo p) async {
    setState(() => _sending = true);
    final t = await guard(context, () => ref.read(studioProvider).submit(widget.projectId, _c!, p));
    if (!mounted) return;
    setState(() => _sending = false);
    if (t != null) context.pushReplacement('/projeto/${widget.projectId}?aba=musicas');
  }

  @override
  Widget build(BuildContext context) {
    final c = _c, engine = ref.watch(chosenProvider('music')), problem = ref.watch(musicProblemProvider);
    if (c == null) return const SubPage(title: 'Aprovar e gerar', children: []);
    if (engine != null) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _estimate(engine) : null);
    final engines = ref.watch(serverProvider).category('music').where((p) => p.ready).toList();
    return SubPage(
      title: 'Aprovar e gerar',
      bottom: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_cost != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('${_cost!['text']}', key: const Key('custo'), textAlign: TextAlign.center, style: TextStyle(color: _cost!['uses_credits'] == true ? null : context.colors.onSurfaceVariant, fontWeight: _cost!['uses_credits'] == true ? FontWeight.w600 : FontWeight.w400, height: 1.35))),
        FilledButton.icon(key: const Key('aprovar'), icon: _sending ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check), label: Text(_sending ? 'Enviando...' : 'Aprovar e gerar'), onPressed: engine == null || _cost == null || _sending ? null : () => _go(engine)),
      ]),
      children: [
        if (problem != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: Notice(problem, error: true, action: 'Ver conexão', onTap: () => context.push('/ajustes/servidores'))),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: Notice(_error!, error: true, action: 'Ajustar', onTap: () => context.pushReplacement('/projeto/${widget.projectId}/avancado'))),
        Text(c.title.isEmpty ? 'Sem título' : c.title, style: display(context, 24)), const SizedBox(height: 14),
        Panel(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16), child: Column(children: [
          for (final (k, v) in [('Gênero', [c.genre, c.subgenre].where((x) => x.isNotEmpty).join(', ')), ('Sentimento', c.mood), ('Voz', c.instrumental ? noVocals : c.vocals.join(', ')), ('Instrumentos', c.instruments.join(', ')),
            ('Andamento', [if (c.bpm != null) '${c.bpm} BPM', if (c.key != null) musicalKeys[c.key] ?? c.key!].join(', ')), ('Duração', formatDuration(c.durationS * 1000)), ('Versões', '${c.versions}')])
            if (v.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 112, child: Text(k, style: TextStyle(color: context.colors.onSurfaceVariant))), Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w500)))])),
        ])),
        if (engine != null) ...[
          const SizedBox(height: 12),
          PickField(label: 'Motor musical', value: engine.name, onTap: engines.length < 2 ? null : () async {
            final v = await pickOne(context, title: 'Motor musical', options: [for (final p in engines) p.id], selected: engine.id, label: (i) => engines.firstWhere((p) => p.id == i).name);
            if (v != null) {
              setState(() => _cost = null);
              await ref.read(settingsProvider.notifier).set('provider_music', v);
            }
          }),
        ],
        if (!c.instrumental) ...[const SectionTitle('Letra final'), SelectableText(c.lyrics.trim().isEmpty ? 'Ainda não há letra.' : c.lyrics, style: const TextStyle(fontSize: 16, height: 1.6))],
      ],
    );
  }
}
