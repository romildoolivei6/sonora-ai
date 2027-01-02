import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/composer.dart';
import '../../ai/models.dart';
import '../../core/catalog.dart';
import '../../core/platform.dart';
import '../../core/util.dart';
import '../../data/models.dart';
import '../../data/state.dart';
import '../panel_state.dart';
import '../widgets.dart';

const musicKeys = ['C major', 'C minor', 'C# major', 'C# minor', 'D major', 'D minor', 'Eb major', 'Eb minor', 'E major', 'E minor', 'F major', 'F minor', 'F# major', 'F# minor', 'G major', 'G minor', 'Ab major', 'Ab minor', 'A major', 'A minor', 'Bb major', 'Bb minor', 'B major', 'B minor'];

/// "A minor" vira "Lá menor".
String keyName(String key) {
  if (key.isEmpty) return 'Automático';
  const notes = {'C': 'Dó', 'D': 'Ré', 'E': 'Mi', 'F': 'Fá', 'G': 'Sol', 'A': 'Lá', 'B': 'Si'};
  final p = key.split(' ');
  return '${notes[p[0][0]]}${p[0].endsWith('#') ? ' sustenido' : p[0].length > 1 ? ' bemol' : ''} ${p[1] == 'minor' ? 'menor' : 'maior'}';
}

/// Ajustes da música da conversa aberta. Cada mudança vale na hora.
class TunePanel extends ConsumerWidget {
  const TunePanel({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(openProjectProvider), tab = ref.watch(panelProvider) ?? 0;
    final d = id == null ? null : (ref.watch(projectsProvider).value ?? const []).where((p) => p.id == id).firstOrNull?.draft, ready = d != null && (d.lyrics.isNotEmpty || d.instrumental);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 14, 8, 10), child: Row(children: [
        Expanded(child: SegmentedButton<int>(showSelectedIcon: false, segments: const [ButtonSegment(value: 0, label: Text('Ajustes')), ButtonSegment(value: 1, label: Text('Letra'))], selected: {tab}, onSelectionChanged: (v) => ref.read(panelProvider.notifier).show(v.first))),
        IconButton(tooltip: 'Fechar o painel', icon: const Icon(Icons.close, size: 20), onPressed: () => ref.read(panelProvider.notifier).show(null)),
      ])),
      Expanded(child: !ready
          ? Padding(padding: const EdgeInsets.all(20), child: Text('Conte a ideia ou cole uma letra na conversa. Os ajustes da música aparecem aqui.', style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.5)))
          : tab == 1 ? _Lyrics(d, key: ValueKey('letra_$id'), projectId: id!) : _Tune(d, projectId: id!)),
    ]);
  }
}

class _Tune extends ConsumerWidget {
  const _Tune(this.d, {required this.projectId});
  final Draft d;
  final String projectId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final studio = ref.read(studioProvider.notifier), settings = ref.watch(settingsProvider), save = ref.read(settingsProvider.notifier), muted = TextStyle(color: context.colors.onSurfaceVariant, height: 1.4, fontSize: 13.5);
    Future<void> set(Map<String, dynamic> v) => studio.editDraft(projectId, v);
    final model = studio.active(ModelKind.music), planner = studio.active(ModelKind.planner), genre = genreOf(d.genre);
    Widget label(String t, [String? value]) => Padding(padding: const EdgeInsets.only(top: 20, bottom: 8), child: Row(children: [Expanded(child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600))), if (value != null) Text(value, style: muted)]));
    Widget drop<T>(String key, T value, Map<T, String> options, ValueChanged<T> onChanged) => DropdownButtonFormField<T>(key: Key('$key:$value'), initialValue: value, isExpanded: true, menuMaxHeight: 420, items: [for (final o in options.entries) DropdownMenuItem(value: o.key, child: Text(o.value, overflow: TextOverflow.ellipsis))], onChanged: (v) => v == null ? null : onChanged(v));
    return ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
      label('Estilo'), drop('estilo', genre.name, {if (!genres.any((g) => g.name == genre.name)) genre.name: genre.name, for (final g in genres) g.name: g.name}, (v) => set({'genre': v, 'bpm': null})),
      const SizedBox(height: 10), _Late(key: ValueKey('detalhe_$projectId'), value: d.extra, hint: 'Detalhes, como "violão dedilhado, cordas"', onChanged: (v) => set({'style_prompt': v})),
      label('Voz'), drop('voz', voices.containsKey(d.voice) ? d.voice : 'Masculina', {for (final v in voices.keys) if (v != noVoice || d.lyrics.isEmpty) v: v}, (v) => set({'voice': v})),
      label('Duração', d.durationS == 0 ? 'Automática, ${formatDuration(durationOf(d) * 1000)}' : formatDuration(d.durationS * 1000)),
      _Drag(key: const Key('duracao_slider'), min: 20, max: maxSeconds.toDouble(), divisions: (maxSeconds - 20) ~/ 5, value: durationOf(d).clamp(20, maxSeconds).toDouble(), onDone: (v) => set({'duration_s': v.round()}), text: (v) => formatDuration(v.round() * 1000)),
      if (d.durationS != 0) Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => set({'duration_s': 0}), child: const Text('Voltar ao automático'))),
      label('Andamento', '${d.bpm ?? genre.bpm} BPM${d.bpm == null ? ', do estilo' : ''}'),
      _Drag(min: 50, max: 200, divisions: 150, value: (d.bpm ?? genre.bpm).clamp(50, 200).toDouble(), onDone: (v) => set({'bpm': v.round()}), text: (v) => '${v.round()} BPM'),
      label('Tom'), drop('tom', musicKeys.contains(d.key) ? d.key : '', {'': 'Automático', for (final k in musicKeys) k: keyName(k)}, (v) => set({'key': v})),
      label('Compasso'), drop('compasso', d.time.isEmpty ? '4' : d.time, const {'4': '4/4, o mais comum', '3': '3/4, valsa', '2': '2/4, marcha', '6': '6/8'}, (v) => set({'time': v})),
      label('Qualidade', '${stepsOf(d, model?.steps ?? 8)} etapas'),
      SegmentedButton<int>(showSelectedIcon: false, segments: const [ButtonSegment(value: 0, label: Text('Rápida')), ButtonSegment(value: 1, label: Text('Padrão')), ButtonSegment(value: 2, label: Text('Máxima'))], selected: {d.quality}, onSelectionChanged: (v) => set({'quality': v.first})),
      label('Versões de cada vez'),
      SegmentedButton<int>(key: const Key('versoes'), showSelectedIcon: false, segments: [for (var i = 1; i <= 4; i++) ButtonSegment(value: i, label: Text('$i'))], selected: {studio.versions}, onSelectionChanged: (v) => save.set('versions', '${v.first}')),
      label('Arquivo'), drop('formato', settings['format'] ?? 'mp3', const {'mp3': 'MP3, 320 kbps', 'wav16': 'WAV, 16 bits', 'wav24': 'WAV, 24 bits'}, (v) => save.set('format', v)),
      label('Semente'), _Late(key: ValueKey('semente_$projectId'), value: '${d.fixedSeed ?? ''}', hint: 'Aleatória', digits: true, onChanged: (v) => set({'fixed_seed': int.tryParse(v)})),
      const SizedBox(height: 6), Text('Repita o número, a letra e os ajustes, no mesmo processador ou na mesma placa, para chegar ao mesmo resultado.', style: muted), const SizedBox(height: 14),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Usar o arranjador'), subtitle: Text(planner == null ? 'Baixe um arranjador em Modelos de IA.' : '${planner.name} planeja a música antes. Demora mais.'), value: planner != null && settings['planner'] == '1', onChanged: planner == null ? null : (v) => save.set('planner', v ? '1' : '0')),
      const SizedBox(height: 10), Text('Modelo: ${model?.name ?? 'nenhum'}', style: muted),
    ]);
  }
}

/// Controle que só grava quando a pessoa solta.
class _Drag extends StatefulWidget {
  const _Drag({super.key, required this.min, required this.max, required this.divisions, required this.value, required this.onDone, required this.text});
  final double min, max, value;
  final int divisions;
  final ValueChanged<double> onDone;
  final String Function(double) text;
  @override
  State<_Drag> createState() => _DragState();
}

class _DragState extends State<_Drag> {
  double? _now;
  @override
  Widget build(BuildContext context) => Slider(min: widget.min, max: widget.max, divisions: widget.divisions, value: _now ?? widget.value, label: widget.text(_now ?? widget.value), semanticFormatterCallback: widget.text, onChanged: (v) => setState(() => _now = v), onChangeEnd: (v) {
        widget.onDone(v);
        setState(() => _now = null);
      });
}

/// Campo que salva pouco depois de a pessoa parar de digitar.
class _Late extends StatefulWidget {
  const _Late({super.key, required this.value, required this.hint, required this.onChanged, this.digits = false});
  final String value, hint;
  final ValueChanged<String> onChanged;
  final bool digits;
  @override
  State<_Late> createState() => _LateState();
}

class _LateState extends State<_Late> {
  late final _c = TextEditingController(text: widget.value);
  Timer? _t;
  @override
  void dispose() {
    if (_t?.isActive ?? false) widget.onChanged(_c.text.trim()); // fechou o painel antes de salvar
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(controller: _c, inputFormatters: widget.digits ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)] : [LengthLimitingTextInputFormatter(200)], decoration: InputDecoration(hintText: widget.hint), onChanged: (v) {
        _t?.cancel();
        _t = Timer(const Duration(milliseconds: 500), () => widget.onChanged(v.trim()));
      });
}

class _Lyrics extends ConsumerStatefulWidget {
  const _Lyrics(this.d, {super.key, required this.projectId});
  final Draft d;
  final String projectId;
  @override
  ConsumerState<_Lyrics> createState() => _LyricsState();
}

class _LyricsState extends ConsumerState<_Lyrics> {
  late final _title = TextEditingController(text: widget.d.title), _lyrics = TextEditingController(text: widget.d.lyrics);
  final _titleFocus = FocusNode(), _lyricsFocus = FocusNode();
  Timer? _t;

  @override
  void didUpdateWidget(_Lyrics old) {
    super.didUpdateWidget(old);
    // A IA reescreveu a letra: mostra a nova, sem atrapalhar quem está digitando.
    if (widget.d.title != old.d.title && !_titleFocus.hasFocus) _title.text = widget.d.title;
    if (widget.d.lyrics != old.d.lyrics && !_lyricsFocus.hasFocus) _lyrics.text = widget.d.lyrics;
  }

  late final _studio = ref.read(studioProvider.notifier);

  void _save() => unawaited(_studio.editDraft(widget.projectId, {'title': _title.text.trim(), 'lyrics': cleanLyrics(_lyrics.text)}));

  @override
  void initState() {
    super.initState();
    _studio; // ao fechar o painel já não dá para buscar
  }

  @override
  void dispose() {
    if (_t?.isActive ?? false) _save(); // trocou de tela logo depois de digitar
    _t?.cancel();
    for (final x in [_title, _lyrics]) {
      x.dispose();
    }
    _titleFocus.dispose();
    _lyricsFocus.dispose();
    super.dispose();
  }

  void _changed(String _) {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 500), _save);
  }

  void _insert(String name) {
    final v = _lyrics.value, at = v.selection.isValid ? v.selection.start : v.text.length, before = v.text.substring(0, at), piece = '${before.isEmpty || before.endsWith('\n\n') ? '' : before.endsWith('\n') ? '\n' : '\n\n'}[$name]\n';
    _lyrics.value = TextEditingValue(text: before + piece + v.text.substring(at), selection: TextSelection.collapsed(offset: at + piece.length));
    _lyricsFocus.requestFocus();
    _changed('');
  }

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(key: const Key('titulo'), controller: _title, focusNode: _titleFocus, onChanged: _changed, inputFormatters: [LengthLimitingTextInputFormatter(60)], decoration: const InputDecoration(labelText: 'Título')), const SizedBox(height: 12),
        Expanded(child: TextField(key: const Key('letra'), controller: _lyrics, focusNode: _lyricsFocus, onChanged: _changed, expands: true, maxLines: null, textAlignVertical: TextAlignVertical.top, style: const TextStyle(height: 1.6), decoration: const InputDecoration(labelText: 'Letra', alignLabelWithHint: true))), const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final n in ['Verso', 'Refrão', 'Ponte', 'Final']) ActionChip(label: Text(n), tooltip: 'Inserir a parte $n onde está o cursor', onPressed: () => _insert(n))]), const SizedBox(height: 8),
        Text(isPreview(widget.d) ? 'Nesta duração, só o começo da letra é cantado.' : 'A letra é salva sozinha.', style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 13)),
      ]));
}
