import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/util.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/native.dart';
import '../services/updater.dart';
import 'onboarding.dart';
import 'theme.dart';
import 'widgets.dart';

const _themes = {'system': 'Automático', 'light': 'Claro', 'dark': 'Escuro'};

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider), server = ref.watch(serverProvider), version = ref.watch(bootProvider).version;
    Widget group(String title, List<(IconData, String, String, VoidCallback)> rows) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionTitle(title, top: 22),
          Panel(padding: EdgeInsets.zero, child: Column(children: [
            for (final (i, (icon, t, sub, tap)) in rows.indexed) ...[if (i > 0) const Divider(indent: 56), ListTile(key: Key('ajuste_$t'), leading: Icon(icon), title: Text(t), subtitle: sub.isEmpty ? null : Text(sub), trailing: const Icon(Icons.chevron_right), onTap: tap)],
          ])),
        ]);
    String chosen(String c) => ref.watch(chosenProvider(c))?.name ?? 'Não configurado';
    return ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 32), children: [
      Text('Configurações', style: display(context, 26)),
      group('Aparência', [(Icons.palette_outlined, 'Tema e cor', '${_themes[s['theme'] ?? 'system']}, ${s['accent'] ?? 'Violeta'}', () => context.push('/ajustes/aparencia'))]),
      group('Criação', [
        (Icons.auto_awesome_outlined, 'Inteligência artificial', 'Letras: ${chosen('lyrics')}\nMúsica: ${chosen('music')}', () => context.push('/ajustes/ia')),
        (Icons.dns_outlined, 'Servidores', server.server == null ? 'Nenhum conectado' : '${server.server!.name}: ${server.error != null ? 'sem conexão' : server.session == null ? 'falta entrar na conta' : server.checking ? 'verificando' : 'conectado'}', () => context.push('/ajustes/servidores')),
      ]),
      group('Dados', [
        (Icons.storage_outlined, 'Armazenamento e backup', '', () => context.push('/ajustes/armazenamento')),
        if (server.session != null) (Icons.person_outline, 'Conta', server.session!.email, () => context.push('/ajustes/conta')),
      ]),
      group('Aplicativo', [
        (Icons.system_update_outlined, 'Verificar atualizações', 'Versão $version', () => context.push('/ajustes/atualizacoes')),
        (Icons.monitor_heart_outlined, 'Diagnóstico', '', () => context.push('/ajustes/diagnostico')),
        (Icons.privacy_tip_outlined, 'Privacidade', '', () => context.push('/ajustes/privacidade')),
        (Icons.description_outlined, 'Licenças', '', () => showLicensePage(context: context, applicationName: 'Sonora AI', applicationVersion: version, applicationIcon: const Padding(padding: EdgeInsets.all(12), child: Logo(size: 56)))),
        (Icons.info_outline, 'Sobre o Sonora AI', '', () => context.push('/ajustes/sobre')),
      ]),
    ]);
  }
}

class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider), set = ref.read(settingsProvider.notifier).set, accent = s['accent'] ?? 'Violeta';
    return SubPage(title: 'Tema e cor', children: [
      Panel(padding: EdgeInsets.zero, child: Column(children: [
        for (final e in _themes.entries) ListTile(key: Key('tema_${e.key}'), title: Text(e.value), trailing: (s['theme'] ?? 'system') == e.key ? Icon(Icons.check, color: context.colors.primary) : null, onTap: () => set('theme', e.key)),
      ])),
      const SectionTitle('Cor de destaque'),
      Wrap(spacing: 14, runSpacing: 14, children: [
        for (final e in accentColors.entries) Semantics(button: true, selected: e.key == accent, label: e.key, excludeSemantics: true, child: InkResponse(onTap: () => set('accent', e.key), radius: 34, child: Container(width: 54, height: 54, decoration: BoxDecoration(color: e.value, shape: BoxShape.circle, border: Border.all(width: 3, color: e.key == accent ? context.colors.onSurface : Colors.transparent)), child: e.key == accent ? const Icon(Icons.check, color: Colors.white) : null))),
      ]),
    ]);
  }
}

class AiScreen extends ConsumerWidget {
  const AiScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(serverProvider);
    if (!s.ready) return SubPage(title: 'Inteligência artificial', children: [Notice(s.error ?? 'Os provedores são configurados no servidor. Conecte e entre em um para continuar.', action: 'Ver servidores', onTap: () => context.push('/ajustes/servidores'))]);
    return SubPage(title: 'Inteligência artificial', onRefresh: ref.read(serverProvider.notifier).refresh, children: [
      for (final (cat, title) in [('lyrics', 'Letras e conversa'), ('music', 'Geração musical'), ('cover', 'Capas')]) ...[
        SectionTitle(title, top: cat == 'lyrics' ? 4 : 26),
        Panel(padding: EdgeInsets.zero, child: Column(children: [
          for (final (i, p) in s.category(cat).indexed) ...[
            if (i > 0) const Divider(indent: 16),
            ListTile(key: Key('provedor_${p.id}'), title: Text(p.name), subtitle: Text(!p.ready ? 'Não configurado' : cat == 'lyrics' && p.model.isEmpty ? 'Falta escolher o modelo' : [if (p.model.isNotEmpty) p.model, if (cat == 'music' && s.music[p.id] != null) s.music[p.id]!.$2, if (p.model.isEmpty && s.music[p.id] == null) 'Configurado'].join('\n')),
                trailing: ref.watch(chosenProvider(cat))?.id == p.id ? Chip(label: const Text('Em uso'), backgroundColor: context.colors.primaryContainer, side: BorderSide.none) : const Icon(Icons.chevron_right), onTap: () => context.push('/ajustes/ia/${p.id}')),
          ],
        ])),
      ],
    ]);
  }
}

class ProviderScreen extends ConsumerStatefulWidget {
  const ProviderScreen(this.id, {super.key});
  final String id;
  @override
  ConsumerState<ProviderScreen> createState() => _ProviderScreenState();
}

class _ProviderScreenState extends ConsumerState<ProviderScreen> {
  final _url = TextEditingController(), _key = TextEditingController();
  Map<String, dynamic>? _result;
  var _busy = false, _loaded = false;

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save(Map<String, dynamic> body, {bool test = true}) async {
    setState(() => _busy = true);
    await guard(context, () async {
      final api = ref.read(studioProvider).api!, p = await api.configure(widget.id, body);
      ref.read(serverProvider.notifier).replaceProvider(p);
      _key.clear();
      if (test) _result = await api.testProvider(widget.id);
      if (p.category == 'music') await ref.read(serverProvider.notifier).refresh();
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(serverProvider), p = s.providers.where((x) => x.id == widget.id).firstOrNull, admin = s.session?.isAdmin == true;
    if (p == null) return const SubPage(title: 'Provedor', children: []);
    if (!_loaded) {
      _loaded = true;
      _url.text = p.baseUrl;
    }
    final models = (_result?['models'] as List?)?.cast<String>() ?? const [], ok = _result?['ok'] == true;
    return SubPage(title: p.name, children: [
      if (p.ready) Padding(padding: const EdgeInsets.only(bottom: 16), child: Panel(padding: EdgeInsets.zero, child: SwitchListTile(title: Text(switch (p.category) { 'lyrics' => 'Usar para letras', 'music' => 'Usar para gerar músicas', _ => 'Usar para capas' }), value: ref.watch(chosenProvider(p.category))?.id == p.id,
          onChanged: ref.watch(chosenProvider(p.category))?.id == p.id ? null : (_) => ref.read(settingsProvider.notifier).set('provider_${p.category}', p.id)))),
      if (p.paid) const Padding(padding: EdgeInsets.only(bottom: 16), child: Notice('Serviço pago por uso. O consumo é cobrado na sua conta do provedor. O Sonora mostra a estimativa antes de gerar uma música.', icon: Icons.payments_outlined)),
      if (!admin) const Notice('Só o administrador do servidor pode mudar a configuração.')
      else ...[
        if (p.needsUrl) Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(key: const Key('provedor_url'), controller: _url, keyboardType: TextInputType.url, autocorrect: false, decoration: InputDecoration(labelText: 'Endereço visto pelo servidor', hintText: switch (p.id) { 'ace_step' => 'http://localhost:8001', 'ollama' => 'http://localhost:11434', _ => 'https://exemplo.com/v1' },
            helperText: 'Se o servidor roda em Docker, use host.docker.internal no lugar de localhost.', helperMaxLines: 2))),
        TextField(key: const Key('provedor_chave'), controller: _key, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(labelText: p.needsKey ? 'Chave de API' : 'Chave de API (se houver)', hintText: p.hasKey ? 'Já salva. Digite para trocar' : null, helperText: 'Fica cifrada no servidor e nunca volta para o aplicativo.', helperMaxLines: 2)),
        const SizedBox(height: 14),
        FilledButton(key: const Key('salvar_provedor'), onPressed: _busy ? null : () => _save({if (p.needsUrl) 'base_url': _url.text.trim(), if (_key.text.isNotEmpty) 'api_key': _key.text.trim()}), child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Salvar e testar')),
        if (p.helpUrl.isNotEmpty) TextButton(onPressed: () => Native.openUrl(p.helpUrl), child: Text(p.needsKey ? 'Onde conseguir a chave' : 'Como instalar')),
      ],
      if (_result != null) Padding(padding: const EdgeInsets.only(top: 8), child: Notice('${_result!['detail']}', error: !ok, icon: Icons.check_circle_outline)),
      if (admin && p.category != 'audio' && (models.isNotEmpty || p.model.isNotEmpty)) ...[
        const SizedBox(height: 16),
        PickField(key: const Key('modelo'), label: 'Modelo', value: p.model.isEmpty ? (p.category == 'lyrics' ? 'Escolher' : 'Padrão do motor') : p.model, onTap: () async {
          var list = models;
          if (list.isEmpty) {
            final r = await guard(context, () => ref.read(studioProvider).api!.testProvider(p.id));
            list = (r?['models'] as List?)?.cast<String>() ?? const [];
          }
          if (!context.mounted) return;
          final m = await pickOne(context, title: 'Modelo', options: [if (p.category != 'lyrics') '', ...list], selected: p.model, label: (x) => x.isEmpty ? 'Padrão do motor' : x, custom: 'Digitar o nome');
          if (m != null) await _save({'model': m}, test: false);
        }),
      ],
      if (admin && p.id == 'ace_step' && p.ready) ...[
        const SizedBox(height: 12),
        Panel(padding: EdgeInsets.zero, child: SwitchListTile(title: const Text('Planejar com o modelo de linguagem'), subtitle: const Text('Pode melhorar a estrutura. Exige o modelo de linguagem do ACE-Step carregado e mais memória de vídeo.'), value: p.options['thinking'] == true, onChanged: _busy ? null : (v) => _save({'options': {...p.options, 'thinking': v}}, test: false))),
        const SizedBox(height: 12),
        PickField(label: 'Formato do áudio', value: '${p.options['audio_format'] ?? 'mp3'}'.toUpperCase(), onTap: () async {
          final f = await pickOne(context, title: 'Formato do áudio', options: const ['mp3', 'flac', 'wav'], selected: '${p.options['audio_format'] ?? 'mp3'}', label: (x) => {'mp3': 'MP3, arquivos menores', 'flac': 'FLAC, sem perda', 'wav': 'WAV, sem compressão'}[x]!);
          if (f != null) await _save({'options': {...p.options, 'audio_format': f}}, test: false);
        }),
      ],
      if (admin && p.ready) TextButton(onPressed: _busy ? null : () async {
        if (await confirm(context, title: 'Remover configuração?', text: 'O endereço e a chave de ${p.name} serão apagados do servidor.', action: 'Remover', danger: true)) await _save({'base_url': '', 'api_key': '', 'model': ''}, test: false);
      }, child: Text('Remover configuração', style: TextStyle(color: context.colors.error))),
    ]);
  }
}

class ServersScreen extends ConsumerWidget {
  const ServersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(serverProvider), list = ref.watch(serversProvider).value ?? const [], n = ref.read(serverProvider.notifier);
    String status() => s.checking ? 'Verificando...' : s.error ?? (s.version.isEmpty ? 'Ainda não verificado' : s.session == null ? 'No ar. Falta entrar na conta' : 'Conectado, versão ${s.version}');
    return SubPage(title: 'Servidores', onRefresh: n.refresh, children: [
      if (list.isEmpty) const EmptyState(icon: Icons.dns_outlined, title: 'Nenhum servidor', text: 'Sem servidor, você escreve letras, organiza projetos e ouve músicas do aparelho. Para gerar músicas, conecte um.'),
      for (final x in list) Padding(padding: const EdgeInsets.only(bottom: 12), child: Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(x.kind == 'cloud' ? Icons.cloud_outlined : Icons.dns_outlined, color: context.colors.primary), const SizedBox(width: 12), Expanded(child: Text(x.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))), if (x.id == s.server?.id) const Chip(label: Text('Padrão'))]),
        const SizedBox(height: 4), Text(x.url, style: TextStyle(color: context.colors.onSurfaceVariant)),
        if (x.id == s.server?.id) Padding(padding: const EdgeInsets.only(top: 8), child: Text(status(), style: TextStyle(height: 1.4, color: s.error == null ? null : context.colors.error))),
        const SizedBox(height: 6),
        Wrap(children: [
          if (x.id == s.server?.id) TextButton(onPressed: s.checking ? null : () async {
            await n.refresh();
            await ref.read(studioProvider).connect();
          }, child: const Text('Testar conexão')) else TextButton(onPressed: () async {
            await n.use(x);
            await ref.read(studioProvider).connect();
          }, child: const Text('Usar este')),
          TextButton(onPressed: () => context.push('/ajustes/servidor', extra: x), child: Text(x.id == s.server?.id && s.session == null ? 'Entrar' : 'Editar')),
          TextButton(onPressed: () async {
            if (await confirm(context, title: 'Remover servidor?', text: 'As músicas já baixadas continuam no aparelho. As que estão só no servidor não poderão ser baixadas.', action: 'Remover', danger: true)) await n.remove(x);
          }, child: const Text('Remover')),
        ]),
      ]))),
      const SizedBox(height: 8),
      OutlinedButton.icon(key: const Key('adicionar_servidor'), icon: const Icon(Icons.add), label: const Text('Adicionar servidor'), onPressed: () => context.push('/ajustes/servidor')),
      const SizedBox(height: 16),
      Text('Os manuais para instalar o servidor acompanham o código-fonte do Sonora AI.', style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4)),
    ]);
  }
}

class ServerFormScreen extends StatefulWidget {
  const ServerFormScreen({super.key, this.server});
  final ServerConfig? server;
  @override
  State<ServerFormScreen> createState() => _ServerFormScreenState();
}

class _ServerFormScreenState extends State<ServerFormScreen> {
  late var _kind = widget.server?.kind ?? 'own';
  @override
  Widget build(BuildContext context) => SubPage(title: widget.server == null ? 'Adicionar servidor' : 'Editar servidor', children: [
        SegmentedButton<String>(showSelectedIcon: false, segments: const [ButtonSegment(value: 'own', label: Text('Servidor próprio')), ButtonSegment(value: 'cloud', label: Text('Nuvem'))], selected: {_kind}, onSelectionChanged: (v) => setState(() => _kind = v.first)), const SizedBox(height: 18),
        ConnectForm(key: ValueKey(_kind), kind: _kind, initial: widget.server, onDone: () => context.pop()),
      ]);
}

class StorageScreen extends ConsumerStatefulWidget {
  const StorageScreen({super.key});
  @override
  ConsumerState<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends ConsumerState<StorageScreen> {
  var _busy = false;
  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    await guard(context, job);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final studio = ref.read(studioProvider), usage = studio.usage(), s = ref.watch(settingsProvider), set = ref.read(settingsProvider.notifier).set;
    final downloaded = ref.watch(songsProvider).where((x) => x.offline && x.serverId.isNotEmpty).toList();
    return SubPage(title: 'Armazenamento e backup', children: [
      if (_busy) const Padding(padding: EdgeInsets.only(bottom: 12), child: LinearProgressIndicator()),
      Panel(child: Column(children: [
        for (final e in {...usage, 'Total': usage.values.fold(0, (a, b) => a + b)}.entries)
          Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [Expanded(child: Text(e.key, style: TextStyle(fontWeight: e.key == 'Total' ? FontWeight.w700 : FontWeight.w400))), Text(formatBytes(e.value), style: const TextStyle(fontWeight: FontWeight.w600))])),
      ])), const SizedBox(height: 12),
      OutlinedButton(onPressed: _busy ? null : () {
        studio.clearCache();
        setState(() {});
        context.toast('Arquivos temporários apagados');
      }, child: const Text('Limpar temporários')),
      const SectionTitle('Downloads'),
      Panel(padding: EdgeInsets.zero, child: Column(children: [
        SwitchListTile(title: const Text('Baixar músicas novas'), subtitle: const Text('Ficam disponíveis sem internet'), value: s['auto_download'] != 'off', onChanged: (v) => set('auto_download', v ? 'on' : 'off')), const Divider(indent: 16),
        SwitchListTile(title: const Text('Sincronizar projetos'), subtitle: const Text('Letras e rascunhos vão para o seu servidor'), value: s['sync_projects'] != 'off', onChanged: (v) => set('sync_projects', v ? 'on' : 'off')),
      ])),
      if (downloaded.isNotEmpty) TextButton(onPressed: _busy ? null : () async {
        if (!await confirm(context, title: 'Remover downloads?', text: '${plural(downloaded.length, 'música continua', 'músicas continuam')} no servidor e podem ser baixadas de novo.', action: 'Remover')) return;
        await _run(() async {
          for (final x in downloaded) {
            await studio.removeDownload(x);
          }
        });
      }, child: Text('Remover ${plural(downloaded.length, 'download', 'downloads')} do aparelho')),
      const SectionTitle('Backup'),
      Text('Guarda projetos, letras, conversas, playlists e capas. Senhas e chaves não entram no arquivo.', style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4)), const SizedBox(height: 14),
      FilledButton.icon(icon: const Icon(Icons.save_alt), label: const Text('Fazer backup'), onPressed: _busy ? null : () async {
        final audio = await pickOne(context, title: 'O que incluir?', options: ['sim', 'nao'], label: (x) => x == 'sim' ? 'Com as músicas (${formatBytes(usage['Músicas']!)})' : 'Sem as músicas, arquivo pequeno');
        if (audio == null) return;
        await _run(() async {
          final path = await studio.backup(audio: audio == 'sim'), name = File(path).uri.pathSegments.last;
          await Native.saveToDownloads(path, name, 'application/zip');
          if (context.mounted) context.toast('Salvo em Downloads: $name');
        });
      }), const SizedBox(height: 10),
      OutlinedButton.icon(icon: const Icon(Icons.restore), label: const Text('Restaurar backup'), onPressed: _busy ? null : () => _run(() async {
        final f = await Native.pickFile(['application/zip', 'application/octet-stream']);
        if (f == null) return;
        final n = await studio.restore(f.path);
        await File(f.path).delete();
        if (context.mounted) context.toast(n == 0 ? 'Tudo o que está no backup já existe aqui' : '${plural(n, 'item restaurado', 'itens restaurados')}');
      })),
    ]);
  }
}

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(serverProvider).session, api = ref.read(studioProvider).api;
    if (s == null || api == null) return const SubPage(title: 'Conta', children: []);
    return SubPage(title: 'Conta', children: [
      Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s.name, style: display(context, 18, weight: FontWeight.w600)), const SizedBox(height: 4), Text(s.email), const SizedBox(height: 4), Text(s.isAdmin ? 'Administrador do servidor' : 'Conta comum', style: TextStyle(color: context.colors.onSurfaceVariant))])), const SizedBox(height: 16),
      OutlinedButton(onPressed: () async {
        await api.logout();
        if (context.mounted) context.pop();
      }, child: const Text('Sair da conta')), const SizedBox(height: 10),
      TextButton(onPressed: () async {
        if (!await confirm(context, title: 'Excluir conta?', text: 'Suas músicas, capas e projetos serão apagados do servidor. O que já está neste aparelho continua aqui.', action: 'Continuar', danger: true) || !context.mounted) return;
        final p = await showDialog<String>(context: context, builder: (_) => const _PasswordDialog());
        if (p == null || !context.mounted) return;
        final ok = await guard(context, () async {
          await api.deleteAccount(p);
          return true;
        });
        if (ok == true && context.mounted) {
          context.toast('Conta excluída do servidor');
          context.pop();
        }
      }, child: Text('Excluir minha conta e meus dados', style: TextStyle(color: context.colors.error))),
    ]);
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();
  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(title: const Text('Confirme sua senha'), content: TextField(controller: _c, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'Senha')), actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')), FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 48), backgroundColor: context.colors.error, foregroundColor: context.colors.onError), onPressed: () => Navigator.pop(context, _c.text), child: const Text('Excluir conta')),
      ]);
}

class UpdateScreen extends ConsumerStatefulWidget {
  const UpdateScreen({super.key});
  @override
  ConsumerState<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends ConsumerState<UpdateScreen> {
  final _updater = Updater();
  Release? _release;
  String? _error;
  double? _progress;
  var _checking = true;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      _release = await _updater.check(ref.read(bootProvider).version);
    } on ApiError catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _install() async {
    setState(() => _progress = 0);
    await guard(context, () async {
      final path = await _updater.download(_release!, ref.read(pathsProvider).fresh('atualizacao').path, (p) {
        if (mounted) setState(() => _progress = p);
      });
      await Native.installApk(path);
    });
    if (mounted) setState(() => _progress = null);
  }

  @override
  Widget build(BuildContext context) {
    final r = _release, version = ref.watch(bootProvider).version;
    return SubPage(title: 'Atualizações', children: [
      if (_checking) const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
      else if (_error != null) ...[Notice(_error!, error: true), const SizedBox(height: 14), OutlinedButton(onPressed: _check, child: const Text('Tentar de novo'))]
      else if (r == null) EmptyState(icon: Icons.verified_outlined, title: 'Você está em dia', text: 'A versão $version é a mais recente.')
      else ...[
        Text('Versão ${r.version}', style: display(context, 24)), Text('${formatBytes(r.size)}. Você usa a $version.', style: TextStyle(color: context.colors.onSurfaceVariant)), const SizedBox(height: 16),
        if (r.notes.isNotEmpty) Panel(child: SelectableText(r.notes, style: const TextStyle(height: 1.5))), const SizedBox(height: 16),
        if (_progress != null) LinearProgressIndicator(value: _progress == 0 ? null : _progress) else FilledButton(onPressed: _install, child: const Text('Baixar e instalar')), const SizedBox(height: 12),
        Text('O arquivo é conferido antes da instalação, e o Android pede sua confirmação.', style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4)),
      ],
    ]);
  }
}

class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});
  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  Map<String, dynamic>? _server;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await ref.read(serverProvider.notifier).refresh();
    final s = ref.read(serverProvider);
    if (!s.ready || s.session?.isAdmin != true) return;
    try {
      final d = await ref.read(studioProvider).api!.diagnostics();
      if (mounted) setState(() => _server = d);
    } on ApiError {/* o estado do servidor já aparece na lista */}
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(serverProvider), d = _server;
    final rows = {
      'Aplicativo': ref.watch(bootProvider).version, 'Sistema': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}', 'Servidor': s.server == null ? 'Nenhum' : s.error ?? (s.version.isEmpty ? 'Não verificado' : 'No ar, versão ${s.version}'),
      'Conta': s.session == null ? 'Sem sessão' : 'Conectada', for (final e in s.music.entries) s.providers.firstWhere((p) => p.id == e.key).name: e.value.$2,
      if (d != null) ...{'FFmpeg': d['ffmpeg'] == true ? 'Instalado' : 'Não encontrado', 'Banco': '${d['database']}', 'Disco livre': formatBytes((d['disk_free_mb'] as int) * 1048576), 'Em andamento': '${d['active_tasks']}'},
      'Músicas': '${ref.watch(songsProvider).length}', 'Projetos': '${ref.watch(projectsProvider).value?.length ?? 0}',
    };
    return SubPage(title: 'Diagnóstico', onRefresh: _load, children: [
      Panel(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6), child: Column(children: [for (final e in rows.entries) Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 120, child: Text(e.key, style: TextStyle(color: context.colors.onSurfaceVariant))), Expanded(child: Text(e.value))]))])), const SizedBox(height: 14),
      OutlinedButton.icon(icon: const Icon(Icons.copy), label: const Text('Copiar'), onPressed: () {
        Clipboard.setData(ClipboardData(text: rows.entries.map((e) => '${e.key}: ${e.value}').join('\n')));
        context.toast('Diagnóstico copiado, sem senhas nem chaves');
      }),
    ]);
  }
}

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});
  static const _parts = {
    'O que fica no aparelho': 'Letras, projetos, conversas, playlists, capas e músicas baixadas ficam na área privada do aplicativo. O acesso ao servidor é guardado cifrado, com chave do Android Keystore.',
    'O que vai para o servidor': 'O servidor é o que você escolheu. Ele recebe os pedidos de letra e de música, guarda as músicas geradas e, se você deixar ligado, os projetos. A capa é enviada quando você exporta a música com ela.',
    'O que vai para os provedores de IA': 'Para criar a letra, o servidor envia a conversa ao provedor de letras. Para criar a música, envia a letra e os estilos ao motor musical. Se for um serviço externo, valem as regras dele. Evite escrever dados pessoais sensíveis.',
    'O que nunca é enviado': 'Áudios importados do aparelho não saem dele. O Sonora não tem anúncios nem rastreamento de uso.',
    'Como apagar': 'Exclua músicas pela lixeira. Em Conta, você apaga tudo o que está no servidor. Desinstalar o aplicativo apaga o que está no aparelho.',
    'Direitos sobre as músicas': 'Use só letras suas ou com autorização. O Sonora não imita a voz de pessoas reais. O uso comercial depende da licença do motor e do seu plano no provedor.',
  };
  @override
  Widget build(BuildContext context) => SubPage(title: 'Privacidade', children: [for (final (i, e) in _parts.entries.indexed) ...[SectionTitle(e.key, top: i == 0 ? 4 : 24), Text(e.value, style: const TextStyle(height: 1.55, fontSize: 16))]]);
}

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => SubPage(title: 'Sobre', children: [
        const SizedBox(height: 28), const Center(child: Logo(size: 96)), const SizedBox(height: 20),
        Text('Sonora AI', textAlign: TextAlign.center, style: display(context, 28)), const SizedBox(height: 4),
        Text('Versão ${ref.watch(bootProvider).version}', textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant)), const SizedBox(height: 28),
        const Text('Um estúdio para transformar ideias em música. Conversa, letra, geração e biblioteca no mesmo lugar, com o motor que você escolher.', textAlign: TextAlign.center, style: TextStyle(height: 1.5, fontSize: 16)), const SizedBox(height: 24),
        OutlinedButton(onPressed: () => Native.openUrl('https://github.com/$updateRepo'), child: const Text('Código e manuais')),
      ]);
}
