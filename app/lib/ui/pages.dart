import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../core/util.dart';
import '../data/state.dart';
import '../services/native.dart';
import '../services/updater.dart';
import 'models_ui.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> openMenu(BuildContext context, WidgetRef ref) => actionSheet(context, actions: [
      (Icons.library_music_outlined, 'Minhas músicas', () => openPage(context, const SongsScreen())),
      (Icons.forum_outlined, 'Conversas', () => openPage(context, const ChatsScreen())),
      (Icons.memory, 'Modelos de IA', () => openPage(context, const ModelsScreen())),
      (Icons.contrast, 'Tema', () async {
        const names = {'system': 'Automático', 'light': 'Claro', 'dark': 'Escuro'};
        final t = await pickOne(context, title: 'Tema', options: names.keys.toList(), selected: ref.read(settingsProvider)['theme'] ?? 'system', label: (k) => names[k]!);
        if (t != null) await ref.read(settingsProvider.notifier).set('theme', t);
      }),
      (Icons.info_outline, 'Sobre e atualizações', () => openPage(context, const AboutScreen())),
    ]);

class SongsScreen extends ConsumerWidget {
  const SongsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsProvider).value ?? const [], studio = ref.read(studioProvider.notifier), current = ref.watch(currentSongProvider).value?.id, playing = ref.watch(playingProvider).value ?? false;
    return SubPage(title: 'Minhas músicas', children: [
      if (songs.isEmpty) Padding(padding: const EdgeInsets.only(top: 60), child: Text('As músicas que você criar aparecem aqui.', textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 16))),
      for (final s in songs) ListTile(
        key: Key('item_${s.id}'), contentPadding: EdgeInsets.zero, leading: Stack(alignment: Alignment.center, children: [CoverImage(s, size: 54), if (current == s.id) Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 30)]),
        title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text([if (s.genre.isNotEmpty) s.genre, formatDuration(s.durationMs), formatDate(s.createdAt)].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: () => guard(context, () => studio.play(s)),
        trailing: IconButton(tooltip: 'Opções de ${s.title}', icon: const Icon(Icons.more_vert), onPressed: () => actionSheet(context, actions: [
          (Icons.download, 'Baixar', () => guard(context, () async {
            final name = await studio.save(s);
            if (context.mounted) context.toast('Salva em Downloads: $name');
          })),
          (Icons.share_outlined, 'Compartilhar', () => guard(context, () => studio.share(s))),
          if (s.lyrics.isNotEmpty) (Icons.lyrics_outlined, 'Ver a letra', () => openPage(context, SubPage(title: s.title, children: [SelectableText(s.lyrics, style: const TextStyle(height: 1.65, fontSize: 17))]))),
          (Icons.drive_file_rename_outline, 'Renomear', () async {
            final t = await askText(context, title: 'Renomear', initial: s.title, maxLength: 60);
            if (t != null) await studio.rename(s, t);
          }),
          (Icons.delete_outline, 'Apagar', () async {
            if (await confirm(context, title: 'Apagar música?', text: '"${s.title}" será apagada do aplicativo. Cópias que você baixou continuam em Downloads.', action: 'Apagar', danger: true)) await studio.delete(s);
          }),
        ])),
      ),
    ]);
  }
}

class ChatsScreen extends ConsumerWidget {
  const ChatsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(projectsProvider).value ?? const [];
    return SubPage(title: 'Conversas', children: [
      if (list.isEmpty) Padding(padding: const EdgeInsets.only(top: 60), child: Text('Suas conversas aparecem aqui.', textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 16))),
      for (final p in list) ListTile(contentPadding: EdgeInsets.zero, title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text(formatDate(p.updatedAt)), onTap: () {
        ref.read(openProjectProvider.notifier).open(p.id);
        Navigator.pop(context);
      }, trailing: IconButton(tooltip: 'Apagar conversa', icon: const Icon(Icons.delete_outline), onPressed: () async {
        final w = ref.read(studioProvider);
        if (w.composing == p.id) return context.toast('Espere a letra terminar.');
        if (!await confirm(context, title: 'Apagar conversa?', text: 'As músicas dela continuam em Minhas músicas.', action: 'Apagar', danger: true)) return;
        if (ref.read(openProjectProvider) == p.id) ref.read(openProjectProvider.notifier).open(null);
        await ref.read(dbProvider).deleteProject(p.id);
      })),
    ]);
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});
  @override
  Widget build(BuildContext context) => const SubPage(title: 'Sobre', children: [AboutContent()]);
}

class AboutContent extends ConsumerStatefulWidget {
  const AboutContent({super.key});
  @override
  ConsumerState<AboutContent> createState() => _AboutContentState();
}

class _AboutContentState extends ConsumerState<AboutContent> {
  var _busy = false;
  double? _progress;

  Future<void> _update() async {
    setState(() => _busy = true);
    await guard(context, () async {
      final b = ref.read(bootProvider), r = await checkUpdate(b.version);
      if (!mounted) return;
      if (r == null) return context.toast('Você já está na versão mais recente.');
      if (!await confirm(context, title: 'Versão ${r.version}', text: r.notes.isEmpty ? 'Há uma versão nova.' : r.notes, action: 'Baixar')) return;
      final path = await downloadUpdate(r, b.paths.fresh('atualizacao'), (p) {
        if (mounted) setState(() => _progress = p);
      });
      await Native.installApk(path);
    });
    if (mounted) {
      setState(() {
        _busy = false;
        _progress = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(bootProvider).version;
    Widget part(String t, String s) => Padding(padding: const EdgeInsets.only(top: 22), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: display(context, 17, weight: FontWeight.w600)), const SizedBox(height: 6), Text(s, style: const TextStyle(height: 1.55, fontSize: 15.5))]));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 16), const Center(child: Logo(size: 84)), const SizedBox(height: 16),
      Text('Sonora AI', textAlign: TextAlign.center, style: display(context, 26)), Text('Versão $v', textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant)), const SizedBox(height: 20),
      if (_progress != null) LinearProgressIndicator(value: _progress) else OutlinedButton(onPressed: _busy ? null : _update, child: Text(_busy ? 'Consultando...' : 'Verificar atualizações')),
      part('Privacidade', 'Letra e música são criadas no próprio $deviceWord. O aplicativo só usa a internet para baixar os modelos do Hugging Face e, quando você pede, para procurar atualizações no GitHub.'),
      part('Modelos', 'A música é feita pelo ACE-Step 1.5, com licença MIT. As letras, pelo Gemma 4 ou pelo Qwen 3.5, com licença Apache 2.0. Os motores são o acestep.cpp e o llama.cpp, com licença MIT.'),
      part('Direitos', 'Use letras suas ou com autorização. O Sonora não imita a voz de pessoas reais. O resultado pode, por acaso, lembrar músicas existentes: ouça antes de publicar.'),
      const SizedBox(height: 20),
      TextButton(onPressed: () => showLicensePage(context: context, applicationName: 'Sonora AI', applicationVersion: v), child: const Text('Licenças')),
      if (!desktop) TextButton(onPressed: () {
        final d = ref.read(bootProvider).device;
        Clipboard.setData(ClipboardData(text: 'Sonora $v\n${d.name}\nMemória: ${d.ramMb} MB\nNúcleos rápidos: ${d.threads}\nNível: ${d.level}\nVelocidade: ${ref.read(settingsProvider)['speed'] ?? 'ainda não medida'}'));
        context.toast('Dados do aparelho copiados');
      }, child: const Text('Copiar dados do aparelho')),
    ]);
  }
}
