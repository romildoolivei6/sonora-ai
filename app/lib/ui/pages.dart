import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../core/util.dart';
import '../data/state.dart';
import '../services/log.dart';
import '../services/native.dart';
import '../services/updater.dart';
import 'mini_player.dart';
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
      (Icons.person_outline, 'Nome do artista', () async {
        final t = await askText(context, title: 'Nome do artista', initial: ref.read(settingsProvider)['artist'] ?? '', hint: 'Aparece no arquivo da música', maxLength: 60);
        if (t != null) await ref.read(settingsProvider.notifier).set('artist', t);
      }),
      (Icons.info_outline, 'Sobre e atualizações', () => openPage(context, const AboutScreen())),
    ]);

class SongsScreen extends ConsumerWidget {
  const SongsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsProvider).value ?? const [], studio = ref.read(studioProvider.notifier), current = ref.watch(currentSongProvider).value?.id, playing = ref.watch(playingProvider).value ?? false;
    return SubPage(title: 'Minhas músicas', bottom: const MiniPlayer(), children: [
      if (songs.isEmpty) Padding(padding: const EdgeInsets.only(top: 60), child: Text('As músicas que você criar aparecem aqui.', textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 16))),
      if (songs.length > 1) const Align(alignment: Alignment.centerLeft, child: SaveAllButton()),
      for (final s in songs) ListTile(
        key: Key('item_${s.id}'), contentPadding: EdgeInsets.zero, leading: Stack(alignment: Alignment.center, children: [CoverImage(s, size: 54), if (current == s.id) Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 30)]),
        title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text([if (s.genre.isNotEmpty) s.genre, ?versionName(songs, s), formatDuration(s.durationMs), formatDate(s.createdAt)].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: () => guard(context, () => studio.play(s, queue: songs)),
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

/// Cópia de todas as músicas de uma vez, com o andamento no próprio botão.
class SaveAllButton extends ConsumerStatefulWidget {
  const SaveAllButton({super.key});
  @override
  ConsumerState<SaveAllButton> createState() => _SaveAllButtonState();
}

class _SaveAllButtonState extends ConsumerState<SaveAllButton> {
  String? _now;
  @override
  Widget build(BuildContext context) => TextButton.icon(key: const Key('salvar_todas'), icon: const Icon(Icons.library_music_outlined, size: 20), label: Text(_now ?? 'Salvar todas as músicas'), onPressed: _now != null ? null : () async {
        setState(() => _now = 'Salvando...');
        final where = await guard(context, () => ref.read(studioProvider.notifier).saveAll(onDone: (n, all) => mounted ? setState(() => _now = 'Salvando $n de $all') : null));
        if (!mounted || !context.mounted) return;
        setState(() => _now = null);
        if (where != null) context.toast(desktop ? 'Músicas e letras salvas em $where' : 'Músicas e letras salvas em Downloads.');
      });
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
        if (await confirm(context, title: 'Apagar conversa?', text: 'As músicas prontas continuam em Minhas músicas. Se uma estiver sendo criada nesta conversa, ela é cancelada.', action: 'Apagar', danger: true)) await ref.read(studioProvider.notifier).deleteConversation(p.id);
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
      const SizedBox(height: 14), Text('Ajuda', style: display(context, 17, weight: FontWeight.w600)), const SizedBox(height: 4),
      for (final (q, a) in help) Theme(data: Theme.of(context).copyWith(dividerColor: Colors.transparent), child: ExpansionTile(tilePadding: EdgeInsets.zero, childrenPadding: const EdgeInsets.only(bottom: 12), expandedCrossAxisAlignment: CrossAxisAlignment.start, title: Text(q, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15.5)), children: [Text(a, style: const TextStyle(height: 1.5))])),
      part('Privacidade', 'Letra e música são criadas no próprio $deviceWord. O aplicativo só usa a internet para baixar os modelos do Hugging Face e, quando você pede, para procurar atualizações no GitHub.'),
      part('Modelos', 'A música é feita pelo ACE-Step 1.5, com licença MIT. As letras, pelo Gemma 4 ou pelo Qwen 3.5, com licença Apache 2.0. Os motores são o acestep.cpp e o llama.cpp, com licença MIT.${desktop ? ' O som toca pela libmpv, com licença LGPL.' : ''}'),
      part('Direitos', 'Use letras suas ou com autorização. O Sonora não imita a voz de pessoas reais. O resultado pode, por acaso, lembrar músicas existentes: ouça antes de publicar. O aplicativo não cobra nem limita o uso das músicas que você cria. Algumas plataformas pedem para avisar que há inteligência artificial, e a lei pode não garantir direito autoral sobre uma criação feita só por IA.'),
      const SizedBox(height: 20),
      TextButton(onPressed: () => showLicensePage(context: context, applicationName: 'Sonora AI', applicationVersion: v), child: const Text('Licenças')),
      if (!desktop) TextButton(onPressed: () {
        final d = ref.read(bootProvider).device;
        Clipboard.setData(ClipboardData(text: 'Sonora $v\n${Platform.operatingSystemVersion}\nMemória: ${d.ramMb} MB, livres: ${d.freeMb} MB\nNúcleos rápidos: ${d.threads}\nNível: ${d.level}\nVelocidade: ${ref.read(settingsProvider)['speed'] ?? 'ainda não medida'}\n\n${Log.tail()}'));
        context.toast('Diagnóstico copiado. Ele não inclui letras nem conversas.');
      }, child: const Text('Copiar o diagnóstico')),
    ]);
  }
}

/// As dúvidas mais comuns.
List<(String, String)> get help => [
      ('Quanto demora para criar uma música?', 'Depende do $deviceWord e da duração. O cartão da música mostra a previsão antes de gerar, e ela fica mais certa depois da primeira. ${desktop ? 'Com uma placa de vídeo, costuma ser bem mais rápido.' : 'Feche outros aplicativos e deixe o celular carregando em músicas longas.'}'),
      if (!desktop) ('O celular esquenta. É normal?', 'Sim. Criar música usa todo o processador por alguns minutos. Se esquentar demais, o próprio Android diminui a velocidade. Tire a capinha e evite o sol.'),
      ('Quanto espaço ele ocupa?', 'Os modelos de IA ocupam alguns GB e são baixados uma vez só. Dá para apagar o de letras em Modelos de IA e colar letras prontas.'),
      ('A letra foi cantada pela metade', 'A duração escolhida é curta para ela. Mude a duração para Automática ou escolha uma maior e gere de novo.'),
      ('A voz errou ou o som não combinou', 'Cada criação sai diferente: toque em Outra versão. Também ajuda dizer os instrumentos e o clima, como "com sanfona, mais lenta".'),
      ('Onde ficam as músicas?', desktop ? 'Em Minhas músicas, dentro do aplicativo. Baixar salva uma cópia na pasta escolhida em Configurações.' : 'Em Minhas músicas, dentro do aplicativo. Baixar salva uma cópia em Downloads. Ao desinstalar, o Android apaga as que não foram baixadas: antes de trocar de celular, use Salvar todas as músicas.'),
    ];
