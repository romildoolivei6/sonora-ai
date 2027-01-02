import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/models.dart';
import '../core/platform.dart';
import '../core/util.dart';
import '../data/state.dart';
import 'theme.dart';
import 'widgets.dart';

String fitText(Fit f, Device d) {
  final place = d.gpu == null ? 'deste $deviceWord' : 'desta placa de vídeo';
  return switch (f) { Fit.good => 'Roda bem neste $deviceWord', Fit.tight => 'No limite da memória $place', Fit.no => 'Não cabe na memória $place' };
}

int _files(Iterable<AiModel> models, int Function(ModelFile) value) => {for (final m in models) for (final f in m.files) f.name: f}.values.fold(0, (n, f) => n + value(f));

/// Começa a baixar. Nos dados móveis, pergunta antes: são vários GB.
Future<void> startDownload(BuildContext context, WidgetRef ref, List<AiModel> models, {Future<void> Function(bool mobileData)? run}) async {
  final studio = ref.read(studioProvider.notifier);
  var mobileData = false;
  if (await studio.metered) {
    if (!context.mounted) return;
    final need = studio.downloader.missing(models.expand((m) => m.files));
    mobileData = await confirm(context, title: 'Você está nos dados móveis', text: 'São ${formatBytes(need)}. No Wi-Fi não gasta o seu pacote de internet.', action: 'Baixar assim mesmo', back: 'Esperar o Wi-Fi');
    if (!mobileData) return;
  }
  await (run == null ? studio.download(models, mobileData: mobileData) : run(mobileData));
}

/// Andamento do download, igual no começo, na conversa e na lista de modelos. Também aparece pausado, com Continuar.
class DownloadCard extends ConsumerWidget {
  const DownloadCard({super.key, this.canDiscard = false});
  final bool canDiscard;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(settingsProvider);
    final w = ref.watch(studioProvider), studio = ref.read(studioProvider.notifier), models = w.downloading ? [for (final id in w.queue) modelById(id)!] : studio.unfinished;
    if (models.isEmpty) return const SizedBox.shrink();
    final total = _files(models, (f) => f.size), done = total - studio.downloader.missing(models.expand((m) => m.files)), live = w.downloading ? _files(models, (f) => studio.downloader.has(f) ? f.size : w.got[f.name] ?? (studio.downloader.part(f).existsSync() ? studio.downloader.part(f).lengthSync() : 0)) : done;
    final left = w.speed <= 0 ? null : (total - live) / w.speed, muted = TextStyle(color: context.colors.onSurfaceVariant, height: 1.4);
    final time = left == null ? 'medindo a velocidade' : left < 90 ? 'falta cerca de 1 min' : left < 5400 ? 'faltam cerca de ${(left / 60).round()} min' : 'faltam cerca de ${(left / 3600).toStringAsFixed(1).replaceAll('.', ',')} h';
    return Panel(key: const Key('download'), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(w.verifying ? 'Conferindo o arquivo...' : w.downloading ? 'Baixando ${models.first.name}' : 'Download pausado', style: const TextStyle(fontWeight: FontWeight.w600))),
        if (w.downloading) TextButton(key: const Key('pausar'), onPressed: studio.pauseDownload, child: const Text('Pausar'))
        else FilledButton(key: const Key('continuar'), style: FilledButton.styleFrom(minimumSize: const Size(64, 44), padding: const EdgeInsets.symmetric(horizontal: 16)), onPressed: () => startDownload(context, ref, models), child: const Text('Continuar')),
      ]), const SizedBox(height: 4),
      if (!w.downloading && w.downloadError != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(w.downloadError!, style: const TextStyle(height: 1.4))),
      LinearProgressIndicator(value: w.verifying ? null : live / total, minHeight: 6, borderRadius: BorderRadius.circular(4)), const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Text('${formatBytes(live)} de ${formatBytes(total)}${w.downloading && !w.verifying ? ', $time' : ''}', style: muted)),
        if (!w.downloading && canDiscard) TextButton(onPressed: () async {
          if (await confirm(context, title: 'Desistir do download?', text: 'O que já foi baixado deste modelo é apagado para liberar espaço.', action: 'Desistir', danger: true)) await studio.discardDownloads();
        }, child: const Text('Desistir')),
      ]),
    ]));
  }
}

/// Primeira abertura: o aplicativo olha o celular, escolhe os modelos e baixa.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});
  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  var _withLyrics = true;

  void _enter() => ref.read(settingsProvider.notifier).set('ready', '1');

  @override
  void initState() {
    super.initState();
    if (desktop) ref.read(studioProvider.notifier).refreshGpus();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(settingsProvider);
    final w = ref.watch(studioProvider), studio = ref.read(studioProvider.notifier), d = studio.device, muted = TextStyle(color: context.colors.onSurfaceVariant, height: 1.45, fontSize: 15);
    final music = d.best(ModelKind.music), lyrics = d.best(ModelKind.lyrics), chosen = [?music, if (_withLyrics) ?lyrics];
    final need = studio.downloader.missing(chosen.expand((m) => m.files)), space = need / 1048576 + 800 <= d.freeMb;
    Widget row(IconData icon, AiModel m, String use) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: context.colors.primary), const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(use, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)), Text('${m.name}, ${formatBytes(m.size)}', style: muted)])),
        ]));
    return Scaffold(body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: Column(children: [
      Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(24, 40, 24, 16), children: [
        const Align(alignment: Alignment.centerLeft, child: Logo(size: 72)), const SizedBox(height: 28),
        Text('Música com IA,\ndentro do seu $deviceWord', style: display(context, 27)), const SizedBox(height: 12),
        Text('Sem conta, sem assinatura e sem internet depois do download. Nada do que você escreve sai do aparelho.', style: muted), const SizedBox(height: 24),
        Panel(key: const Key('celular'), child: Row(children: [Icon(desktop ? Icons.computer : Icons.smartphone, color: context.colors.secondary), const SizedBox(width: 14), Expanded(child: Text('${d.name}\n${d.ramGb} GB de memória, ${formatBytes(d.freeMb * 1048576)} livres${desktop ? '\n${d.cpu}\n${studio.gpus == null ? 'Procurando placa de vídeo...' : d.gpu != null ? 'Placa de vídeo: ${d.gpu!.name}, ${formatBytes(d.gpu!.vramMb * 1048576)}' : studio.gpus!.isEmpty ? 'Sem placa de vídeo compatível: uso o processador' : 'Uso o processador. Dá para mudar em Configurações.'}' : ''}', style: const TextStyle(height: 1.45)))])),
        const SizedBox(height: 20),
        if (music == null)
          Text(d.level == 0 ? 'O processador deste $deviceWord não tem as instruções que os modelos de música exigem.' : 'Este $deviceWord não tem memória suficiente para os modelos de música. É preciso ter pelo menos ${desktop ? 8 : 4} GB.', style: const TextStyle(height: 1.45, fontSize: 16))
        else ...[
          Text('Melhor versão para ele', style: display(context, 17, weight: FontWeight.w600)), const SizedBox(height: 6),
          row(Icons.graphic_eq, music, 'Cria e canta a música'),
          if (lyrics != null) ...[
            if (_withLyrics) row(Icons.edit_outlined, lyrics, 'Escreve a letra para você'),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Escrever letras com IA'), subtitle: const Text('Desligue se você só vai usar letras prontas'), value: _withLyrics, onChanged: w.downloading ? null : (v) => setState(() => _withLyrics = v)),
          ],
          if (d.fit(music) == Fit.tight) Text('Este $deviceWord está no limite. Feche os outros aplicativos antes de gerar.', style: muted),
        ],
        if (!space && !w.downloading) Padding(padding: const EdgeInsets.only(top: 12), child: Text('Falta espaço: são necessários ${formatBytes(need + 800 * 1048576)} livres.', style: TextStyle(color: context.colors.error))),
      ])),
      Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (w.downloading || studio.unfinished.isNotEmpty) const Padding(padding: EdgeInsets.only(bottom: 12), child: DownloadCard()),
        if (music != null && !w.downloading && need > 0 && studio.unfinished.isEmpty) ...[
          FilledButton(key: const Key('baixar'), onPressed: space ? () => startDownload(context, ref, chosen) : null, child: Text('Baixar (${formatBytes(need)})')), const SizedBox(height: 4),
          if (!desktop) Text('Use o Wi-Fi.', textAlign: TextAlign.center, style: muted),
        ],
        if (w.downloading || (music != null && need == 0)) FilledButton(key: const Key('entrar'), onPressed: _enter, child: Text(need == 0 ? 'Começar' : 'Ir para a conversa enquanto baixa')),
        if (!w.downloading && need > 0 || music == null) TextButton(key: const Key('depois'), onPressed: _enter, child: const Text('Agora não')),
      ])),
    ])))));
  }
}

class ModelsScreen extends ConsumerWidget {
  const ModelsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(settingsProvider);
    final w = ref.watch(studioProvider), studio = ref.read(studioProvider.notifier), d = studio.device, muted = TextStyle(color: context.colors.onSurfaceVariant, height: 1.4);
    return SubPage(title: 'Modelos de IA', children: [
      Text(d.gpu != null ? 'Recomendação para ${d.gpu!.name}, com ${formatBytes(d.gpu!.vramMb * 1048576)}.' : '${d.name}, ${d.ramGb} GB de memória e ${formatBytes(d.freeMb * 1048576)} livres ao abrir o aplicativo.', style: muted), const SizedBox(height: 14),
      const DownloadCard(canDiscard: true),
      for (final (kind, title) in [(ModelKind.music, 'Música'), (ModelKind.lyrics, 'Letras'), if (desktop) (ModelKind.planner, 'Arranjo, opcional')]) ...[
        Padding(padding: const EdgeInsets.only(top: 22, bottom: 10), child: Text(title, style: display(context, 18, weight: FontWeight.w600))),
        for (final m in aiModels.where((m) => m.kind == kind)) Padding(padding: const EdgeInsets.only(bottom: 12), child: Builder(builder: (context) {
          final fit = d.fit(m), ready = studio.downloader.ready(m), using = studio.active(kind)?.id == m.id, best = d.best(kind)?.id == m.id, need = studio.downloader.missing(m.files);
          return Panel(key: Key('modelo_${m.id}'), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
              if (using) Text('Em uso', style: TextStyle(color: context.colors.onPrimaryContainer, fontWeight: FontWeight.w600)) else if (best) Text('Recomendado', style: TextStyle(color: context.colors.secondary, fontWeight: FontWeight.w600)),
            ]), const SizedBox(height: 4),
            Text(m.about, style: const TextStyle(height: 1.4)), const SizedBox(height: 6),
            Row(children: [Icon(switch (fit) { Fit.good => Icons.check_circle_outline, Fit.tight => Icons.warning_amber_rounded, Fit.no => Icons.block }, size: 18, color: fit == Fit.good ? context.colors.primary : fit == Fit.no ? context.colors.error : context.colors.onSurfaceVariant), const SizedBox(width: 6), Expanded(child: Text(fitText(fit, d), style: muted))]),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              if (!ready && !w.queue.contains(m.id)) TextButton.icon(icon: const Icon(Icons.download, size: 20), label: Text('Baixar ${formatBytes(need)}'), onPressed: fit == Fit.no ? null : () => startDownload(context, ref, [m])),
              if (w.queue.contains(m.id)) const TextButton(onPressed: null, child: Text('Na fila de download')),
              if (ready && !using) TextButton(onPressed: () => ref.read(settingsProvider.notifier).set('model_${kind.name}', m.id), child: const Text('Usar este')),
              if (ready) TextButton(onPressed: w.locked ? null : () async {
                if (await confirm(context, title: 'Apagar modelo?', text: 'Para usar ${m.name} de novo, será preciso baixar outra vez.', action: 'Apagar', danger: true)) await studio.deleteModel(m);
              }, child: const Text('Apagar')),
            ]),
          ]));
        })),
      ],
    ]);
  }
}
