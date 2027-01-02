import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/composer.dart';
import '../ai/models.dart';
import '../ai/sound.dart';
import '../core/catalog.dart';
import '../core/platform.dart';
import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import 'mini_player.dart';
import 'models_ui.dart';
import 'pages.dart';
import 'song_card.dart';
import 'panel_state.dart';
import 'theme.dart';
import 'widgets.dart';

class ChatScreen extends ConsumerWidget {
  const ChatScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(openProjectProvider);
    void fresh() => ref.read(openProjectProvider.notifier).open(null);
    return Scaffold(body: SafeArea(child: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(18, 8, 8, 8), child: LayoutBuilder(builder: (context, box) {
        // Se o nome e o botão não cabem lado a lado, o botão fica só com o sinal de mais.
        final style = display(context, 20), scale = MediaQuery.textScalerOf(context);
        double wide(String t, TextStyle st) => (TextPainter(text: TextSpan(text: t, style: st), textDirection: TextDirection.ltr, textScaler: scale)..layout()).width;
        final fits = 30 + 10 + wide('Sonora', style) + wide('Nova música', const TextStyle(fontFamily: 'Figtree', fontSize: 16, fontWeight: FontWeight.w600)) + 70 + 48 <= box.maxWidth;
        return Row(children: [
          const Logo(size: 30), const SizedBox(width: 10), Expanded(child: Text('Sonora', maxLines: 1, softWrap: false, overflow: TextOverflow.fade, style: style)),
          if (fits) OutlinedButton.icon(key: const Key('nova_musica'), style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 14)), onPressed: fresh, icon: const Icon(Icons.add, size: 20), label: const Text('Nova música', maxLines: 1))
          else IconButton.outlined(key: const Key('nova_musica'), tooltip: 'Nova música', onPressed: fresh, icon: const Icon(Icons.add)),
          IconButton(key: const Key('menu'), tooltip: 'Menu', icon: const Icon(Icons.menu), onPressed: () => openMenu(context, ref)),
        ]);
      })),
      Expanded(child: Conversation(onModels: () => openPage(context, const ModelsScreen()))),
      MiniPlayer(hideIn: open ?? ''),
    ])));
  }
}

/// A conversa: mensagens, cartões e o campo de escrever. É a mesma no celular e no computador.
class Conversation extends ConsumerStatefulWidget {
  const Conversation({super.key, required this.onModels});
  final VoidCallback onModels;
  @override
  ConsumerState<Conversation> createState() => _ConversationState();
}

class _ConversationState extends ConsumerState<Conversation> {
  late final _text = TextEditingController(text: _kept[ref.read(openProjectProvider) ?? '']), _scroll = ScrollController();
  var _count = 0;

  /// O que a pessoa estava digitando em cada conversa, para não se perder ao trocar de tela.
  static final _kept = <String, String>{};
  late final _focus = FocusNode(onKeyEvent: (_, e) {
    // No computador, Enter envia e Shift+Enter pula linha.
    if (!desktop || e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.enter || HardwareKeyboard.instance.isShiftPressed || HardwareKeyboard.instance.isControlPressed) return KeyEventResult.ignored;
    _send();
    return KeyEventResult.handled;
  });
  static const _examples = ['Um funk engraçado sobre um analista de TI que saiu de férias', 'Sertanejo para os 40 anos de casamento dos meus pais', 'Uma música infantil para a Helena, que faz 5 anos'];

  @override
  void initState() {
    super.initState();
    _text.addListener(() => _kept[ref.read(openProjectProvider) ?? ''] = _text.text);
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Chegou algo novo: desce até ele, mesmo que a pessoa tenha rolado para cima.
  void _follow(int count) {
    if (count > _count) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients && _scroll.offset > 0) _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      });
    }
    _count = count;
  }

  void _send() {
    final t = _text.text;
    if (t.trim().isEmpty || ref.read(studioProvider).composing != null) return;
    _text.clear();
    if (!desktop) _focus.unfocus();
    ref.read(studioProvider.notifier).send(t);
  }

  @override
  Widget build(BuildContext context) {
    final id = ref.watch(openProjectProvider), messages = id == null ? const <ChatMessage>[] : ref.watch(messagesProvider(id)).value ?? const [], w = ref.watch(studioProvider);
    ref.listen(openProjectProvider, (_, next) {
      final kept = _kept[next ?? ''] ?? '';
      if (_text.text != kept) _text.text = kept;
    });
    final tasks = {for (final t in ref.watch(tasksProvider).value ?? const <GenTask>[]) t.id: t}, songs = {for (final s in ref.watch(songsProvider).value ?? const <Song>[]) s.taskId: s};
    final lastDraft = messages.where((m) => m.draft != null).lastOrNull?.id, composing = w.composing != null && w.composing == id, studio = ref.read(studioProvider.notifier);
    final missing = studio.active(ModelKind.music) == null;
    _follow(messages.length + (composing ? 1 : 0));
    return Column(children: [
        if (ref.watch(bootProvider).modelsAway.isNotEmpty && missing) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Panel(key: const Key('pasta_longe'), child: Text('A pasta dos modelos não foi encontrada: ${ref.read(bootProvider).modelsAway}. Conecte o disco e abra o Sonora de novo. Suas músicas continuam aqui.', style: const TextStyle(height: 1.4))))
        else if (missing || w.downloading || studio.unfinished.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: w.downloading || studio.unfinished.isNotEmpty ? const DownloadCard() : Panel(onTap: widget.onModels, child: Row(children: [
          Icon(Icons.download, color: context.colors.primary), const SizedBox(width: 12), Expanded(child: Text(w.downloadError ?? 'Baixe o modelo de música para começar.', style: const TextStyle(height: 1.4))), Icon(Icons.chevron_right, color: context.colors.onSurfaceVariant),
        ]))),
        Expanded(child: messages.isEmpty && !composing
            ? Center(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(24, 12, 24, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Que música vamos fazer?', style: display(context, 26)), const SizedBox(height: 10),
                Text('Conte a ideia ou cole uma letra pronta.', style: TextStyle(fontSize: 16, color: context.colors.onSurfaceVariant)), const SizedBox(height: 22),
                for (final e in _examples) Padding(padding: const EdgeInsets.only(bottom: 10), child: Panel(onTap: () {
                  _text.text = e;
                  _focus.requestFocus();
                }, child: SizedBox(width: double.infinity, child: Text(e, style: const TextStyle(height: 1.4))))),
              ])))
            : ListView(reverse: true, controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), children: [
                if (composing) _Composing(w.partial),
                for (final m in messages.reversed) Padding(key: ValueKey(m.id), padding: const EdgeInsets.only(bottom: 14), child: switch (m.role) {
                  'task' => songs[m.taskId] != null ? SongCard(songs[m.taskId]!) : tasks[m.taskId] == null ? const SizedBox.shrink() : TaskCard(tasks[m.taskId]!),
                  'model' => NeedModelCard(m, projectId: id!),
                  'error' => Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.error_outline, color: context.colors.error), const SizedBox(width: 10), Expanded(child: Text(m.content, style: const TextStyle(height: 1.4)))]),
                      Align(alignment: Alignment.centerRight, child: TextButton(onPressed: w.composing != null ? null : () => studio.retry(id!), child: const Text('Tentar de novo'))),
                    ])),
                  _ => _Bubble(m, projectId: id!, editable: m.id == lastDraft),
                }),
              ])),
        Padding(padding: const EdgeInsets.fromLTRB(16, 6, 10, 10), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: TextField(key: const Key('mensagem'), controller: _text, focusNode: _focus, minLines: 1, maxLines: 7, textCapitalization: TextCapitalization.sentences, inputFormatters: [LengthLimitingTextInputFormatter(6000)], onChanged: (v) => v.length >= 6000 ? context.toast('A letra chegou ao limite de 6 mil caracteres.') : null, decoration: InputDecoration(hintText: lastDraft == null ? 'Descreva ou cole a letra' : 'Peça uma mudança'))),
          const SizedBox(width: 6),
          if (composing) IconButton.filledTonal(key: const Key('parar'), tooltip: 'Parar', constraints: const BoxConstraints.tightFor(width: 50, height: 50), onPressed: studio.cancelCompose, icon: const Icon(Icons.stop_rounded))
          else ListenableBuilder(listenable: _text, builder: (_, _) => IconButton.filled(key: const Key('enviar'), tooltip: 'Enviar', constraints: const BoxConstraints.tightFor(width: 50, height: 50), onPressed: w.composing != null || _text.text.trim().isEmpty ? null : _send, icon: const Icon(Icons.arrow_upward))),
        ])),
    ]);
  }
}

class _Composing extends StatelessWidget {
  const _Composing(this.partial);
  final String partial;
  @override
  Widget build(BuildContext context) {
    final i = partial.toLowerCase().indexOf('letra:'), text = i < 0 ? '' : partial.substring(i + 6).replaceAll('*', '').trim();
    return Padding(padding: const EdgeInsets.only(bottom: 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.5)), const SizedBox(width: 12), Text('Escrevendo a letra...', style: TextStyle(color: context.colors.onSurfaceVariant))]),
      if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Panel(child: SizedBox(width: double.infinity, child: Text(text, style: const TextStyle(height: 1.55))))),
    ]));
  }
}

/// Falta um modelo para atender o pedido: baixa daqui mesmo.
class NeedModelCard extends ConsumerWidget {
  const NeedModelCard(this.m, {super.key, required this.projectId});
  final ChatMessage m;
  final String projectId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(studioProvider), studio = ref.read(studioProvider.notifier), words = m.content == ModelKind.lyrics.name, kind = words ? ModelKind.lyrics : ModelKind.music;
    final model = studio.device.best(kind), ready = studio.active(kind) != null, waiting = model != null && w.queue.contains(model.id);
    final text = ready ? (words ? 'O modelo que escreve letras está pronto.' : 'O modelo de música está pronto. Toque em gerar.')
        : model == null ? (words ? 'Este $deviceWord não tem memória para o modelo que escreve letras. Cole uma letra pronta e eu faço a música.' : 'Este $deviceWord não tem memória para os modelos de música.')
        : waiting ? (words ? 'Baixando o modelo que escreve letras. Quando terminar, eu escrevo a sua.' : 'Baixando o modelo de música. Quando terminar, toque em gerar.')
        : words ? 'Falta baixar o modelo que escreve letras, uma vez só. Depois ele funciona sem internet. Se preferir, cole uma letra pronta.' : 'Falta baixar o modelo que cria a música, uma vez só. Depois ele funciona sem internet.';
    return Panel(key: const Key('falta_modelo'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(text, style: const TextStyle(height: 1.45, fontSize: 16)),
      if (ready && words) Padding(padding: const EdgeInsets.only(top: 12), child: FilledButton(onPressed: w.composing != null ? null : () => studio.retry(projectId), child: const Text('Escrever a letra')))
      else if (!ready && model != null && !waiting) Padding(padding: const EdgeInsets.only(top: 12), child: FilledButton.icon(key: const Key('baixar_modelo'), icon: const Icon(Icons.download, size: 20), label: Text('Baixar ${model.name} (${formatBytes(studio.downloader.missing(model.files))})'), onPressed: () => startDownload(context, ref, [model], run: (data) => studio.downloadFor(projectId, kind, mobileData: data)))),
    ]));
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, {required this.projectId, required this.editable});
  final ChatMessage m;
  final String projectId;
  final bool editable;
  @override
  Widget build(BuildContext context) => m.role == 'user'
      ? Align(alignment: Alignment.centerRight, child: Container(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.84), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: context.colors.primaryContainer, borderRadius: BorderRadius.circular(18)), child: SelectableText(m.content, style: const TextStyle(fontSize: 16, height: 1.4))))
      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (m.content.isNotEmpty) SelectableText(m.content, style: const TextStyle(fontSize: 16, height: 1.45)),
          if (m.draft != null) Padding(padding: const EdgeInsets.only(top: 10), child: DraftCard(m.draft!, projectId: projectId, editable: editable)),
        ]);
}

/// A música antes de gerar: letra e três escolhas.
class DraftCard extends ConsumerWidget {
  const DraftCard(this.d, {super.key, required this.projectId, required this.editable});
  final Draft d;
  final String projectId;
  final bool editable;

  static Map<int, String> get _lengths => {0: 'Automática', 30: 'Prévia de 30 s', 60: '1 minuto', 90: '1 min 30 s', 120: '2 minutos', 180: '3 minutos', 240: '4 minutos', if (desktop) ...{360: '6 minutos', 480: '8 minutos'}};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(studioProvider), studio = ref.read(studioProvider.notifier), muted = TextStyle(color: context.colors.onSurfaceVariant, height: 1.4);
    ref.watch(settingsProvider);
    final minutes = (studio.estimateSeconds(d) / 60).ceil(), done = editable && (ref.watch(songsProvider).value ?? const <Song>[]).any((s) => s.projectId == projectId && s.title == d.title && s.lyrics == (d.instrumental ? '' : d.lyrics) && s.genre == d.genre && s.params.voice == d.voice && s.params.sound == d.sound && s.params.durationS == d.durationS);
    final label = studio.versions > 1 ? 'Gerar ${studio.versions} versões' : done ? 'Gerar outra versão' : 'Gerar música', go = w.locked ? null : () => studio.generate(projectId, d, count: studio.versions);
    Widget choice(String key, String label, String value, Future<Map<String, dynamic>?> Function() pick) => Padding(padding: const EdgeInsets.only(right: 8, bottom: 4), child: ActionChip(key: Key(key), label: Text('$label: $value'), onPressed: () async {
          final v = await pick();
          if (v != null) await studio.editDraft(projectId, v);
        }));
    return Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(d.title.isEmpty ? 'Sem título' : d.title, style: display(context, 19, weight: FontWeight.w600))),
        if (editable) IconButton(key: const Key('editar'), tooltip: 'Editar título e letra', icon: const Icon(Icons.edit_outlined), onPressed: () => desktop ? ref.read(panelProvider.notifier).show(1) : openPage(context, EditScreen(d, projectId: projectId))),
      ]),
      if (d.lyrics.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: LyricsText(d.lyrics, maxLines: editable ? null : 5)),
      if (editable) ...[
        const SizedBox(height: 16),
        Wrap(children: [
          choice('estilo', 'Estilo', d.genre, () async {
            final g = await pickOne(context, title: 'Estilo', options: [for (final g in genres) g.name], selected: d.genre);
            return g == null ? null : {'genre': g, 'bpm': null};
          }),
          choice('voz', 'Voz', d.voice, () async {
            final v = await pickOne(context, title: 'Voz', options: [...voices.keys.where((v) => v != noVoice || d.lyrics.isEmpty)], selected: d.voice);
            return v == null ? null : {'voice': v};
          }),
          choice('duracao', 'Duração', d.durationS == 0 ? formatDuration(durationOf(d) * 1000) : _lengths[d.durationS] ?? formatDuration(d.durationS * 1000), () async {
            final v = await pickOne(context, title: 'Duração', options: [for (final k in _lengths.keys) '$k'], selected: '${d.durationS}', label: (k) => k == '0' ? 'Automática, ${formatDuration(durationOf(d.withFields({'duration_s': 0})) * 1000)}' : _lengths[int.parse(k)]!);
            return v == null ? null : {'duration_s': int.parse(v)};
          }),
          choice('som', 'Som', d.sound.isEmpty ? 'do estilo' : d.sound, () async {
            final v = await askText(context, title: 'Como deve soar?', initial: d.sound, hint: 'violão, sanfona, mais lenta', maxLength: 160, multiline: true, empty: true);
            return v == null ? null : {'sound': soundList(v).join(', ')};
          }),
          if (desktop && ref.watch(panelProvider) == null) Padding(padding: const EdgeInsets.only(bottom: 4), child: TextButton.icon(key: const Key('mais_ajustes'), icon: const Icon(Icons.tune, size: 18), label: const Text('Mais ajustes'), onPressed: () => ref.read(panelProvider.notifier).show(0))),
        ]),
        if (isPreview(d)) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Nesta duração, só o começo da letra é cantado.', style: muted)),
        const SizedBox(height: 12),
        // Com a música já criada, o destaque da tela passa a ser o player.
        if (done) OutlinedButton.icon(key: const Key('gerar'), style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)), icon: const Icon(Icons.graphic_eq), label: Text(label), onPressed: go)
        else FilledButton.icon(key: const Key('gerar'), style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), icon: const Icon(Icons.graphic_eq), label: Text(label), onPressed: go),
        const SizedBox(height: 8),
        Text(w.busy ? 'Espere a criação atual terminar.' : 'Leva cerca de $minutes min${studio.versions > 1 ? ' cada uma' : ''} neste $deviceWord${studio.calibrated ? '' : ' (estimativa)'}.', key: const Key('tempo'), style: muted),
      ],
    ]));
  }
}

class EditScreen extends ConsumerStatefulWidget {
  const EditScreen(this.d, {super.key, required this.projectId});
  final Draft d;
  final String projectId;
  @override
  ConsumerState<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends ConsumerState<EditScreen> {
  late final _title = TextEditingController(text: widget.d.title), _lyrics = TextEditingController(text: widget.d.lyrics);
  @override
  void dispose() {
    _title.dispose();
    _lyrics.dispose();
    super.dispose();
  }

  /// Sair por qualquer caminho guarda o texto, com a opção de desfazer.
  Future<void> _keep() async {
    final now = {'title': _title.text.trim(), 'lyrics': cleanLyrics(_lyrics.text)};
    if (now['title'] == widget.d.title && now['lyrics'] == widget.d.lyrics) return;
    final studio = ref.read(studioProvider.notifier), old = {'title': widget.d.title, 'lyrics': widget.d.lyrics}, id = widget.projectId, messenger = ScaffoldMessenger.of(context);
    await studio.editDraft(id, now);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(persist: false, content: const Text('Letra salva'), action: SnackBarAction(label: 'Desfazer', onPressed: () => studio.editDraft(id, old))));
  }

  @override
  Widget build(BuildContext context) => PopScope(onPopInvokedWithResult: (gone, _) => gone ? _keep() : null, child: Scaffold(
        appBar: AppBar(title: const Text('Editar'), actions: [TextButton(key: const Key('salvar'), onPressed: () => Navigator.pop(context), child: const Text('Pronto'))]),
        body: SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 12), child: Column(children: [
          TextField(key: const Key('titulo'), controller: _title, maxLength: 60, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Título', counterText: '')), const SizedBox(height: 12),
          Expanded(child: TextField(key: const Key('letra'), controller: _lyrics, expands: true, maxLines: null, textAlignVertical: TextAlignVertical.top, textCapitalization: TextCapitalization.sentences, inputFormatters: [LengthLimitingTextInputFormatter(6000)], style: const TextStyle(height: 1.6, fontSize: 16), decoration: const InputDecoration(labelText: 'Letra', alignLabelWithHint: true, helperText: 'Separe as partes com [Verso 1], [Refrão] e [Ponte].'))),
        ]))),
      ));
}
