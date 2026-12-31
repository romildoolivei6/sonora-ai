import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/cover_art.dart';
import '../services/native.dart';
import 'theme.dart';
import 'widgets.dart';

class SongTile extends ConsumerWidget {
  const SongTile(this.song, {super.key, required this.queue, this.trailing});
  final Song song;
  final List<Song> queue;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(currentSongProvider).value?.id == song.id;
    final progress = ref.watch(progressProvider.select((p) => p[song.id]));
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 4, right: 0), horizontalTitleGap: 14, minVerticalPadding: 8,
      leading: CoverImage(song, size: 52),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: playing ? context.colors.primary : null, fontWeight: FontWeight.w600)),
      subtitle: progress != null
          ? Padding(padding: const EdgeInsets.only(top: 8, right: 12), child: LinearProgressIndicator(value: progress == 0 ? null : progress, semanticsLabel: 'Baixando'))
          : Row(children: [
              if (!song.offline) Padding(padding: const EdgeInsets.only(right: 5), child: Icon(Icons.cloud_outlined, size: 15, color: context.colors.onSurfaceVariant, semanticLabel: 'No servidor')),
              Expanded(child: Text(songSubtitle(song), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
      trailing: trailing ?? IconButton(tooltip: 'Opções de ${song.title}', icon: const Icon(Icons.more_vert), onPressed: () => songMenu(context, ref, song)),
      onTap: () => guard(context, () => ref.read(studioProvider).play(queue, index: queue.indexWhere((s) => s.id == song.id))),
      onLongPress: () => songMenu(context, ref, song),
    );
  }
}

Future<void> songMenu(BuildContext context, WidgetRef ref, Song s, {bool inPlayer = false}) {
  // Lidos agora: a tela que abriu o menu pode não existir mais quando a ação rodar.
  final studio = ref.read(studioProvider), router = GoRouter.of(context), root = Navigator.of(context, rootNavigator: true).context;
  return actionSheet(context, header: Row(children: [
    CoverImage(s, size: 56), const SizedBox(width: 14),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(context, 16, weight: FontWeight.w600)),
      const SizedBox(height: 2), Text(songSubtitle(s), style: TextStyle(color: context.colors.onSurfaceVariant)),
    ])),
  ]), actions: [
    (s.favorite ? Icons.favorite : Icons.favorite_border, s.favorite ? 'Remover dos favoritos' : 'Adicionar aos favoritos', () => studio.db.updateSong(s.id, {'favorite': s.favorite ? 0 : 1})),
    (Icons.ios_share, 'Compartilhar ou salvar', () => exportSheet(root, s)),
    (Icons.playlist_add, 'Adicionar à playlist', () => addToPlaylist(root, studio, s)),
    (Icons.image_outlined, 'Trocar capa', () => router.push('/capa/${s.id}')),
    (Icons.info_outline, 'Detalhes da criação', () => router.push('/musica/${s.id}')),
    (Icons.drive_file_rename_outline, 'Renomear', () async {
      final t = await askText(root, title: 'Renomear música', initial: s.title);
      if (t != null) await studio.rename(s, t);
    }),
    if (!s.offline) (Icons.download_outlined, 'Baixar para ouvir sem internet', () => guard(root, () => studio.download(s))),
    if (s.offline && s.serverId.isNotEmpty) (Icons.phonelink_erase, 'Remover do aparelho e manter no servidor', () => studio.removeDownload(s)),
    (Icons.delete_outline, 'Mover para a lixeira', () async {
      await studio.trash(s);
      if (inPlayer && router.canPop()) router.pop();
      if (root.mounted) root.toast('Movida para a lixeira', action: SnackBarAction(label: 'Desfazer', onPressed: () => studio.untrash(s)));
    }),
  ]);
}

Future<void> addToPlaylist(BuildContext context, Studio studio, Song s) async {
  final lists = await studio.db.playlists();
  if (!context.mounted) return;
  await actionSheet(context, actions: [
    (Icons.add, 'Nova playlist', () async {
      final name = await askText(context, title: 'Nova playlist', hint: 'Nome', action: 'Criar');
      if (name == null) return;
      await studio.db.addToPlaylist(await studio.db.savePlaylist(name), s.id);
      if (context.mounted) context.toast('Adicionada a $name');
    }),
    for (final p in lists)
      (Icons.queue_music, p.name, () async {
        await studio.db.addToPlaylist(p.id, s.id);
        if (context.mounted) context.toast('Adicionada a ${p.name}');
      }),
  ]);
}

Future<void> exportSheet(BuildContext context, Song s) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, useRootNavigator: true, builder: (_) => _ExportSheet(s));

class _ExportSheet extends ConsumerStatefulWidget {
  const _ExportSheet(this.song);
  final Song song;
  @override
  ConsumerState<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<_ExportSheet> {
  late final formats = ref.read(studioProvider).exportFormats(widget.song);
  late var format = formats.first;
  var busy = false;
  static const names = {'mp3': 'MP3', 'wav': 'WAV', 'aac': 'AAC', 'original': 'Original', 'txt': 'Letra (TXT)', 'lrc': 'Letra sincronizada (LRC)'};

  Future<void> _run(Future<void> Function(({String path, String name, String mime}) f) then) async {
    setState(() => busy = true);
    await guard(context, () async {
      final s = widget.song, studio = ref.read(studioProvider);
      final f = switch (format) {
        'txt' => await studio.exportText(s.title, '${s.title}\n\n${s.lyrics}\n', 'txt'),
        'lrc' => await studio.exportText(s.title, s.toLrc()!, 'lrc'),
        _ => await studio.export(s, format),
      };
      await then(f);
    });
    if (mounted) setState(() => busy = false);
  }

  Future<void> _share(String? app, String label) => _run((f) async {
        if (await Native.share(f.path, f.mime, app: app)) return;
        if (mounted) context.toast('O $label não está instalado neste aparelho.');
      });

  @override
  Widget build(BuildContext context) {
    final s = widget.song;
    final options = [...formats, if (s.lyrics.isNotEmpty) 'txt', if (s.timed.isNotEmpty) 'lrc'];
    return SafeArea(top: false, child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('Compartilhar ou salvar', style: display(context, 18, weight: FontWeight.w600)), const SizedBox(height: 14),
      ChoiceWrap(options: options, selected: [format], label: (o) => names[o]!, onChanged: (v) => setState(() => format = v.lastOrNull ?? format)), const SizedBox(height: 10),
      Text(switch (format) {
        'wav' => 'Arquivo grande, sem nova compressão. Não recupera detalhes que o áudio original (${s.format.toUpperCase()}) não tem.',
        'mp3' || 'aac' => 'Vai com título, letra e capa gravados no arquivo.',
        'original' => 'O arquivo como está no aparelho (${s.format.toUpperCase()}). Para converter, conecte o servidor onde a música foi criada.',
        _ => 'Só o texto da letra.',
      }, style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4)), const SizedBox(height: 18),
      if (busy) const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: CircularProgressIndicator())) else ...[
        FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), icon: const Icon(Icons.download), label: const Text('Salvar em Downloads'), onPressed: () => _run((f) async {
          await Native.saveToDownloads(f.path, f.name, f.mime);
          if (context.mounted) {
            Navigator.pop(context);
            context.toast('Salvo em Downloads: ${f.name}');
          }
        })), const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => _share('whatsapp', 'WhatsApp'), child: const Text('WhatsApp'))), const SizedBox(width: 10),
          Expanded(child: OutlinedButton(onPressed: () => _share('telegram', 'Telegram'), child: const Text('Telegram'))),
        ]), const SizedBox(height: 10),
        OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)), icon: const Icon(Icons.ios_share), label: const Text('Outros aplicativos'), onPressed: () => _share(null, 'aplicativo')),
      ],
    ])));
  }
}

class SongDetailScreen extends ConsumerWidget {
  const SongDetailScreen(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(allSongsProvider).value?.where((x) => x.id == id).firstOrNull;
    if (s == null) return const SubPage(title: 'Detalhes', children: []);
    final p = s.params, studio = ref.read(studioProvider);
    final rows = songFacts(s);
    return SubPage(title: 'Detalhes', children: [
      Center(child: CoverImage(s, size: 180, radius: 20)), const SizedBox(height: 16),
      Text(s.title, textAlign: TextAlign.center, style: display(context, 22)), const SizedBox(height: 20),
      if (!s.imported) ...[
        FilledButton.icon(icon: const Icon(Icons.tune), label: const Text('Criar outra com estes parâmetros'), onPressed: () async {
          final project = s.projectId.isEmpty ? null : await studio.db.project(s.projectId);
          final target = project ?? await studio.db.createProject(title: s.title);
          await studio.db.saveDraft(target.id, p);
          if (context.mounted) context.push('/projeto/${target.id}/avancado');
        }), const SizedBox(height: 10),
      ],
      if (s.lyrics.isNotEmpty) OutlinedButton.icon(icon: const Icon(Icons.lyrics_outlined), label: Text(s.timed.isEmpty ? 'Sincronizar a letra' : 'Sincronizar de novo'), onPressed: () => context.push('/sincronizar/$id')),
      const SectionTitle('Criação'),
      Panel(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16), child: Column(children: [for (final e in rows.entries) FactRow(e.key, e.value)])),
      if (s.lyrics.isNotEmpty) ...[const SectionTitle('Letra'), SelectableText(s.lyrics, style: const TextStyle(height: 1.6, fontSize: 16))],
    ]);
  }
}

Map<String, String> songFacts(Song s) {
  final p = s.params;
  const engines = {'ace_step': 'ACE-Step 1.5', 'eleven_music': 'Eleven Music'};
  return {
    'Duração': formatDuration(s.durationMs), 'Gênero': [s.genre, p.subgenre].where((x) => x.isNotEmpty).join(', '), 'Sentimento': p.mood, 'Voz': p.vocals.join(', '), 'Instrumentos': p.instruments.join(', '),
    'BPM': '${p.bpm ?? ''}', 'Tom': p.key ?? '', 'Seed': '${p.seed ?? ''}', 'Estilo': p.stylePrompt, 'Motor': engines[s.provider] ?? s.provider, 'Modelo': s.model, 'Versão': s.imported ? '' : '${s.version}',
    'Criada em': formatDate(s.createdAt), 'Arquivo': '${s.format.toUpperCase()}, ${formatBytes(s.size)}', 'Sem internet': s.offline ? 'Disponível' : 'Só com conexão',
  }..removeWhere((_, v) => v.trim().isEmpty);
}

class FactRow extends StatelessWidget {
  const FactRow(this.label, this.value, {super.key});
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 112, child: Text(label, style: TextStyle(color: context.colors.onSurfaceVariant))), Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w500))),
      ]));
}

class CoverScreen extends ConsumerStatefulWidget {
  const CoverScreen(this.id, {super.key});
  final String id;
  @override
  ConsumerState<CoverScreen> createState() => _CoverScreenState();
}

class _CoverScreenState extends ConsumerState<CoverScreen> {
  var _seed = 0, _busy = false;

  Future<void> _set(Song s, Future<(List<int>, String)?> Function() make) async {
    setState(() => _busy = true);
    await guard(context, () async {
      final r = await make();
      if (r != null) await ref.read(studioProvider).setCover(s, r.$1, r.$2);
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(allSongsProvider).value?.where((x) => x.id == widget.id).firstOrNull;
    if (s == null) return const SubPage(title: 'Capa', children: []);
    final ai = ref.watch(chosenProvider('cover')), base = coverSeed(s.id) + _seed * 9973;
    return SubPage(title: 'Capa', children: [
      Center(child: Stack(alignment: Alignment.center, children: [CoverImage(s, size: 260, radius: 24), if (_busy) const CircularProgressIndicator()])), const SizedBox(height: 24),
      FilledButton.icon(icon: const Icon(Icons.photo_library_outlined), label: const Text('Escolher da galeria'), onPressed: _busy ? null : () => _set(s, () async {
        final f = await Native.pickFile(['image/*']);
        if (f == null) return null;
        final bytes = await File(f.path).readAsBytes();
        await File(f.path).delete();
        await decodeImageFromList(bytes).catchError((_) => throw const FormatException('Esta imagem não pôde ser aberta.'));
        return (bytes, 'img');
      })), const SizedBox(height: 10),
      OutlinedButton.icon(icon: const Icon(Icons.auto_awesome_outlined), label: Text(ai == null ? 'Gerar com IA (não configurado)' : 'Gerar com IA'), onPressed: _busy || ai == null ? null : () async {
        final prompt = await askText(context, title: 'Descreva a capa', hint: 'Praia à noite, tons de roxo', action: 'Gerar', multiline: true, maxLength: 500);
        if (prompt == null || !context.mounted) return;
        if (ai.paid && !await confirm(context, title: 'Gerar capa', text: 'A imagem será criada pela ${ai.name} e consome saldo da sua conta nela.', action: 'Gerar')) return;
        await _set(s, () async => (await ref.read(studioProvider).api!.generateCover(ai.id, prompt), 'jpg'));
      }), const SizedBox(height: 10),
      OutlinedButton.icon(icon: const Icon(Icons.download), label: const Text('Salvar imagem em Downloads'), onPressed: s.cover == null ? null : () => guard(context, () async {
        final bytes = await File(ref.read(pathsProvider).cover(s.cover!)).readAsBytes();
        final png = bytes.length > 3 && bytes[0] == 0x89;
        await Native.saveToDownloads(ref.read(pathsProvider).cover(s.cover!), safeFileName('${s.title} capa', png ? 'png' : 'jpg'), png ? 'image/png' : 'image/jpeg');
        if (context.mounted) context.toast('Capa salva em Downloads');
      })),
      SectionTitle('Desenhadas pelo Sonora', action: 'Outras', onAction: () => setState(() => _seed++)),
      GridView.count(crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 10, crossAxisSpacing: 10, children: [
        for (var i = 1; i <= 9; i++) Semantics(button: true, label: 'Capa $i', child: InkWell(borderRadius: BorderRadius.circular(14), onTap: _busy ? null : () => _set(s, () async => (await renderCover(base + i * 131), 'png')),
            child: ClipRRect(borderRadius: BorderRadius.circular(14), child: CustomPaint(painter: CoverPainter(base + i * 131), child: const SizedBox.expand())))),
      ]),
    ]);
  }
}
