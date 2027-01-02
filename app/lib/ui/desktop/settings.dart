import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/models.dart';
import '../../core/util.dart';
import '../../data/state.dart';
import '../../services/log.dart';
import '../../services/native.dart';
import '../pages.dart';
import '../panel_state.dart';
import '../theme.dart';
import '../widgets.dart';

class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({super.key});
  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  String? _moving;
  late final Future<String> _downloads = Native.downloads();

  Future<void> _moveModels(Studio studio) async {
    final w = ref.read(studioProvider);
    if (w.locked || w.downloading) return context.toast('Espere o trabalho atual terminar.');
    final to = await Native.pickFolder('Pasta para os modelos de IA');
    if (to == null || !mounted) return;
    setState(() => _moving = 'Movendo os modelos...');
    await guard(context, () => studio.moveModels(to, onFile: (n) => mounted ? setState(() => _moving = 'Movendo $n...') : null));
    if (mounted) setState(() => _moving = null);
  }

  Future<void> _copyReport(Studio studio) async {
    final b = ref.read(bootProvider), d = studio.device, s = ref.read(settingsProvider);
    await Clipboard.setData(ClipboardData(text: [
      'Sonora AI ${b.version}', Platform.operatingSystemVersion, 'Processador: ${d.cpu}, ${d.threads} núcleos em uso, nível ${d.level}', 'Memória: ${d.ramMb} MB',
      'Placas: ${(studio.gpus ?? const <Gpu>[]).map((g) => '${g.id} ${g.name} ${g.vramMb} MB').join('; ')}', 'Em uso: ${d.gpu?.name ?? 'processador'} (${s['processing'] ?? 'auto'})',
      'Testes: ${s['tested'] ?? 'nenhum'}; com falha: ${studio.broken.join(', ')}; modo rápido: ${[for (final g in studio.gpus ?? const <Gpu>[]) if (s['fast_${g.id}'] == '1') g.id].join(', ')}', 'Modelos: ${[for (final k in ModelKind.values) studio.active(k)?.name ?? '-'].join(', ')}', '\nRegistro:\n${Log.tail()}',
    ].join('\n')));
    if (mounted) context.toast('Diagnóstico copiado. Ele não inclui letras nem conversas.');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider), save = ref.read(settingsProvider.notifier), w = ref.watch(studioProvider), studio = ref.read(studioProvider.notifier), d = studio.device, gpus = studio.gpus, times = studio.tested, muted = TextStyle(color: context.colors.onSurfaceVariant, height: 1.45);
    final mode = s['processing'] ?? 'auto', cores = ref.read(bootProvider).device.threads;
    Widget part(String title, List<Widget> children) => Padding(padding: const EdgeInsets.only(bottom: 30), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: display(context, 19, weight: FontWeight.w600)), const SizedBox(height: 12), Panel(padding: const EdgeInsets.fromLTRB(20, 12, 20, 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children))]));
    Widget option(String value, String title, String text) => RadioListTile<String>(key: Key('usar_$value'), contentPadding: EdgeInsets.zero, value: value, title: Text(title), subtitle: Text(text));
    String measured(String id) => times[id] == null ? '' : ' Teste: ${times[id]!.toStringAsFixed(0)} s para 10 s de música.';
    Widget folder(String title, String path, List<Widget> actions) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w600)), SelectableText(path, style: muted)])), ...actions]));
    return ListView(key: const Key('configuracoes'), padding: const EdgeInsets.fromLTRB(28, 24, 28, 32), children: [Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Configurações', style: display(context, 26)), const SizedBox(height: 24),
      part('Processamento', [
        RadioGroup<String>(groupValue: mode, onChanged: (v) => w.busy ? context.toast('Espere a criação atual terminar.') : save.set('processing', v!), child: Column(children: [
          option('auto', 'Automático', times.isNotEmpty ? 'Usa o mais rápido no teste: ${d.gpu?.name ?? 'processador'}.' : d.gpu != null ? 'Usando ${d.gpu!.name}.' : 'Usando o processador. Faça o teste para confirmar o mais rápido.'),
          for (final g in gpus ?? const <Gpu>[]) option(g.id, g.name, '${formatBytes(g.vramMb * 1048576)} de memória${g.integrated ? ', dividida com o computador' : ''}.${studio.broken.contains(g.id) ? ' No teste, o som saiu errado ou ela falhou: não recomendo.' : measured(g.id)}'),
          option('cpu', 'Processador', '${d.cpu.isEmpty ? 'Funciona em qualquer computador' : d.cpu}.${measured('CPU')}'),
        ])),
        if (gpus == null) Text('Procurando placas de vídeo...', style: muted) else if (gpus.isEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Nenhuma placa de vídeo compatível com Vulkan foi encontrada. Se este computador tem uma, atualize o driver dela.', style: muted)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Text('Núcleos do processador em uso: ${d.threads} de $cores', style: const TextStyle(fontWeight: FontWeight.w600))),
          SizedBox(width: 280, child: Slider(key: const Key('nucleos'), min: 1, max: cores.toDouble(), divisions: cores > 1 ? cores - 1 : 1, value: d.threads.clamp(1, cores).toDouble(), onChanged: cores < 2 ? null : (v) => save.set('threads', '${v.round()}'))),
        ]),
        const SizedBox(height: 6),
        if (w.testing != null) ...[
          Text('Testando: ${w.testing}', style: const TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 8),
          Row(children: [Expanded(child: LinearProgressIndicator(value: w.progress.fraction == 0 ? null : w.progress.fraction, minHeight: 6, borderRadius: BorderRadius.circular(4))), const SizedBox(width: 12), TextButton(onPressed: studio.cancelGeneration, child: const Text('Parar'))]),
        ] else Row(children: [
          OutlinedButton.icon(key: const Key('testar'), icon: const Icon(Icons.speed), label: const Text('Testar a velocidade'), onPressed: w.busy ? null : () => guard(context, studio.testSpeed)), const SizedBox(width: 14),
          Expanded(child: Text('Cria 10 segundos de música em cada opção, confere se o som da placa está certo e escolhe a mais rápida.', style: muted)),
        ]),
      ]),
      part('Padrões das músicas', [
        Row(children: [
          Expanded(child: DropdownButtonFormField<String>(key: const Key('formato'), initialValue: s['format'] ?? 'mp3', decoration: const InputDecoration(labelText: 'Formato do arquivo'), items: const [DropdownMenuItem(value: 'mp3', child: Text('MP3, 320 kbps')), DropdownMenuItem(value: 'wav16', child: Text('WAV, 16 bits')), DropdownMenuItem(value: 'wav24', child: Text('WAV, 24 bits'))], onChanged: (v) => save.set('format', v!))), const SizedBox(width: 14),
          Expanded(child: DropdownButtonFormField<int>(initialValue: studio.versions, decoration: const InputDecoration(labelText: 'Versões de cada vez'), items: [for (var i = 1; i <= 4; i++) DropdownMenuItem(value: i, child: Text('$i'))], onChanged: (v) => save.set('versions', '$v'))),
        ]), const SizedBox(height: 12),
        _Artist(value: s['artist'] ?? '', onDone: (v) => save.set('artist', v)), const SizedBox(height: 4),
        SwitchListTile(key: const Key('acabamento'), contentPadding: EdgeInsets.zero, title: const Text('Acabamento automático'), subtitle: const Text('Deixa o volume no nível das plataformas (-14 LUFS), segura os picos e limpa o silêncio do começo e do fim.'), value: (s['finish'] ?? '1') == '1', onChanged: (v) => save.set('finish', v ? '1' : '0')), const SizedBox(height: 8),
        Text('Duração, andamento, tom e qualidade são de cada música e ficam no painel ao lado da conversa.', style: muted),
      ]),
      part('Modelos de IA', [
        for (final (k, name) in [(ModelKind.music, 'Música'), (ModelKind.lyrics, 'Letras'), (ModelKind.planner, 'Arranjo')]) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [SizedBox(width: 90, child: Text(name, style: const TextStyle(fontWeight: FontWeight.w600))), Expanded(child: Text(studio.active(k)?.name ?? 'Nenhum baixado', style: muted))])), const SizedBox(height: 8),
        OutlinedButton(onPressed: () => ref.read(sectionProvider.notifier).open(Section.models), child: const Text('Ver todos os modelos')),
      ]),
      part('Pastas', [
        FutureBuilder(future: _downloads, builder: (_, x) => folder('Músicas salvas', s['save_dir'] ?? x.data ?? 'Downloads', [
              TextButton(onPressed: () async {
                final to = await Native.pickFolder('Pasta para salvar as músicas');
                if (to != null) await save.set('save_dir', to);
              }, child: const Text('Mudar')),
              TextButton(onPressed: () async => guard(context, () async => Native.openFolder(await studio.saveFolder)), child: const Text('Abrir')),
            ])),
        const SaveAllButton(),
        Divider(color: context.colors.outlineVariant),
        folder('Modelos de IA', studio.downloader.dir.path, [TextButton(onPressed: _moving != null ? null : () => _moveModels(studio), child: const Text('Mudar')), TextButton(onPressed: () => Native.openFolder(studio.downloader.dir.path), child: const Text('Abrir'))]),
        Text(_moving ?? 'Os modelos ocupam vários GB. Ao mudar de pasta, os arquivos vão junto.', style: muted),
      ]),
      part('Aparência', [
        SegmentedButton<String>(key: const Key('tema'), showSelectedIcon: false, segments: const [ButtonSegment(value: 'system', label: Text('Automático')), ButtonSegment(value: 'light', label: Text('Claro')), ButtonSegment(value: 'dark', label: Text('Escuro'))], selected: {s['theme'] ?? 'system'}, onSelectionChanged: (v) => save.set('theme', v.first)), const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Text('Tamanho das letras: ${((double.tryParse(s['zoom'] ?? '') ?? 1) * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w600))),
          SizedBox(width: 280, child: Slider(min: 0.9, max: 1.4, divisions: 5, value: double.tryParse(s['zoom'] ?? '') ?? 1, onChanged: (v) => save.set('zoom', v.toStringAsFixed(1)))),
        ]),
      ]),
      part('Atalhos do teclado', [
        for (final (k, t) in const [('Enter', 'Enviar a mensagem'), ('Shift + Enter', 'Pular linha'), ('Ctrl + Enter', 'Gerar a música da conversa'), ('Ctrl + N', 'Nova música'), ('Espaço', 'Tocar ou pausar'), ('Ctrl + 1, 2, 3', 'Conversa, Minhas músicas e Modelos'), ('Ctrl + ,', 'Configurações')])
          Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [SizedBox(width: 150, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))), Expanded(child: Text(t))])),
      ]),
      part('Diagnóstico', [
        Text('${d.cpu}, ${d.ramGb} GB de memória. ${d.gpu == null ? 'Calculando no processador' : 'Calculando em ${d.gpu!.name}'}.', style: muted), const SizedBox(height: 10),
        OutlinedButton.icon(icon: const Icon(Icons.copy, size: 18), label: const Text('Copiar o diagnóstico'), onPressed: () => _copyReport(studio)),
      ]),
      part('Sobre', const [AboutContent()]),
    ])))]);
  }
}

class _Artist extends StatefulWidget {
  const _Artist({required this.value, required this.onDone});
  final String value;
  final ValueChanged<String> onDone;
  @override
  State<_Artist> createState() => _ArtistState();
}

class _ArtistState extends State<_Artist> {
  late final _c = TextEditingController(text: widget.value);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(key: const Key('artista'), controller: _c, maxLength: 60, decoration: const InputDecoration(labelText: 'Nome do artista no arquivo', hintText: 'Sonora', counterText: ''), onChanged: (v) => widget.onDone(v.trim()));
}
