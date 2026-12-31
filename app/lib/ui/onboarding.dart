import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/util.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../data/state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Conexão com um servidor: endereço, teste e conta. Usada no início e nas configurações.
class ConnectForm extends ConsumerStatefulWidget {
  const ConnectForm({super.key, required this.kind, required this.onDone, this.initial});
  final String kind;
  final ServerConfig? initial;
  final VoidCallback onDone;
  @override
  ConsumerState<ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends ConsumerState<ConnectForm> {
  late final _url = TextEditingController(text: widget.initial?.url ?? ''), _name = TextEditingController(text: widget.initial?.name ?? '');
  final _person = TextEditingController(), _email = TextEditingController(), _password = TextEditingController(), _code = TextEditingController();
  late var _timeout = widget.initial?.timeoutS ?? 30;
  Map<String, dynamic>? _health;
  Api? _api;
  String? _error;
  var _busy = false, _register = false, _hide = true;

  @override
  void dispose() {
    for (final c in [_url, _name, _person, _email, _password, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } on ApiError catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() async {
    final r = checkServerUrl(_url.text);
    if (r.error != null) return setState(() => _error = r.error);
    await _run(() async {
      final s = ServerConfig(id: widget.initial?.id ?? newId(), name: _name.text.trim().isEmpty ? (widget.kind == 'cloud' ? 'Nuvem' : 'Meu servidor') : _name.text.trim(), url: r.url!, kind: widget.kind, timeoutS: _timeout);
      final api = Api(s);
      final h = await api.health();
      _url.text = r.url!;
      _api = api;
      _health = h;
      _register = h['needs_setup'] == true;
    });
  }

  Future<void> _enter() => _run(() async {
        final api = _api!;
        if (_register) {
          if (_password.text.length < 8) throw const ApiError('A senha precisa ter pelo menos 8 caracteres.');
          await api.register(_person.text.trim(), _email.text.trim(), _password.text, _code.text.trim());
        } else {
          await api.login(_email.text.trim(), _password.text);
        }
        await ref.read(serverProvider.notifier).use(api.server, session: api.session);
        await ref.read(studioProvider).connect();
        if (mounted) widget.onDone();
      });

  Widget _field(String key, String label, TextEditingController c, {String? hint, TextInputType? type, bool secret = false, String? help, Iterable<String>? autofill}) => Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(key: Key('campo_$key'), controller: c, keyboardType: type,
      obscureText: secret && _hide, autocorrect: false, enableSuggestions: !secret, autofillHints: autofill, decoration: InputDecoration(labelText: label, hintText: hint, helperText: help, helperMaxLines: 3,
          suffixIcon: secret ? IconButton(tooltip: _hide ? 'Mostrar senha' : 'Ocultar senha', icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => _hide = !_hide)) : null)));

  @override
  Widget build(BuildContext context) {
    final setup = _health?['needs_setup'] == true, canRegister = _health?['allow_registration'] == true;
    return AutofillGroup(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_health == null) ...[
        _field('url', 'Endereço do servidor', _url, hint: widget.kind == 'cloud' ? 'https://sonora.seudominio.com.br' : '192.168.0.10:8080', type: TextInputType.url),
        _field('nome_servidor', 'Nome (opcional)', _name, hint: 'Servidor de casa'),
        PickField(label: 'Tempo limite', value: '$_timeout segundos', onTap: () async {
          final v = await pickOne(context, title: 'Tempo limite', options: const ['15', '30', '60', '120'], selected: '$_timeout', label: (x) => '$x segundos');
          if (v != null) setState(() => _timeout = int.parse(v));
        }),
      ] else ...[
        Notice('Conectado a ${_url.text}, versão ${_health!['version']}', icon: Icons.check_circle_outline, action: 'Trocar endereço', onTap: () => setState(() => _health = null)), const SizedBox(height: 16),
        if (setup) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('Este servidor é novo. Crie a conta de administrador.', style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4))),
        if (_register) _field('pessoa', 'Seu nome', _person, autofill: const [AutofillHints.name]),
        _field('email', 'E-mail', _email, type: TextInputType.emailAddress, autofill: const [AutofillHints.email]),
        _field('senha', 'Senha', _password, secret: true, help: _register ? 'Pelo menos 8 caracteres' : null, autofill: [_register ? AutofillHints.newPassword : AutofillHints.password]),
        if (setup) _field('codigo', 'Código de instalação', _code, help: 'Aparece no computador quando o servidor é iniciado pela primeira vez.'),
        if (canRegister && !setup) TextButton(onPressed: () => setState(() => _register = !_register), child: Text(_register ? 'Já tenho conta' : 'Criar uma conta')),
      ],
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(_error!, error: true)),
      const SizedBox(height: 16),
      FilledButton(key: const Key('conectar'), onPressed: _busy ? null : _health == null ? _test : _enter, child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(_health == null ? 'Testar conexão' : _register ? 'Criar conta' : 'Entrar')),
    ]));
  }
}

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> with SingleTickerProviderStateMixin {
  var _step = 0, _kind = 'own';
  late final _wave = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _wave.stop() : _wave.repeat();
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await ref.read(settingsProvider.notifier).set('onboarded', '1');
    if (mounted) context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider), muted = TextStyle(color: context.colors.onSurfaceVariant, height: 1.5, fontSize: 16);
    Widget title(String t, String s) => Padding(padding: const EdgeInsets.only(bottom: 24), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: display(context, 26)), const SizedBox(height: 10), Text(s, style: muted)]));
    Widget option(String key, IconData icon, String t, String s, bool on, VoidCallback tap) => Padding(padding: const EdgeInsets.only(bottom: 12), child: Panel(key: Key(key), color: on ? context.colors.primaryContainer : null, onTap: tap, child: Row(children: [
          Icon(icon, color: context.colors.primary), const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)), if (s.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(s, style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.4)))])),
          Icon(on ? Icons.check_circle : Icons.circle_outlined, color: on ? context.colors.primary : context.colors.outlineVariant),
        ])));
    final next = FilledButton(key: const Key('continuar'), onPressed: () => setState(() => _step++), child: Text(_step == 0 ? 'Começar' : 'Continuar'));
    final engines = ref.watch(serverProvider).category('music').toList(), chosen = ref.watch(chosenProvider('music')), checks = ref.watch(serverProvider).music;

    final (List<Widget> body, Widget? action) = switch (_step) {
      0 => ([
          const SizedBox(height: 48),
          Center(child: AnimatedBuilder(animation: _wave, builder: (_, _) => CustomPaint(size: const Size.square(150), painter: LogoPainter(color: context.colors.primary, accent: context.colors.secondary, t: _wave.value)))), const SizedBox(height: 48),
          title('Sonora AI', 'Transforme uma ideia em música, com letra, voz e instrumentos. Você não precisa saber tocar nem compor.'),
        ], next),
      1 => ([
          title('Escolha a aparência', 'Dá para mudar depois nas configurações.'),
          for (final (k, i, t) in [('system', Icons.brightness_auto_outlined, 'Automático'), ('light', Icons.light_mode_outlined, 'Claro'), ('dark', Icons.dark_mode_outlined, 'Escuro')])
            option('tema_$k', i, t, k == 'system' ? 'Acompanha o tema do celular' : '', (settings['theme'] ?? 'system') == k, () => ref.read(settingsProvider.notifier).set('theme', k)),
        ], next),
      2 => ([
          title('Onde as músicas serão geradas?', 'A geração acontece em um servidor do Sonora AI, que você instala uma vez.'),
          option('modo_own', Icons.dns_outlined, 'Servidor próprio', 'No seu computador, com Windows, Linux ou Docker. Usa o ACE-Step, sem cobrança por música.', _kind == 'own', () => setState(() => _kind = 'own')),
          option('modo_cloud', Icons.cloud_outlined, 'Nuvem', 'Em um servidor na internet, para usar de qualquer lugar. Usa o Eleven Music ou outro motor configurado.', _kind == 'cloud', () => setState(() => _kind = 'cloud')),
        ], next),
      3 => ([
          title(_kind == 'own' ? 'Conecte seu servidor' : 'Conecte a nuvem', _kind == 'own' ? 'O celular precisa estar na mesma rede ou VPN do computador.' : 'Use o endereço https:// em que o servidor foi publicado.'),
          ConnectForm(key: ValueKey(_kind), kind: _kind, onDone: () => setState(() => _step = 4)),
        ], null),
      _ => ([
          title('Motor musical', engines.any((p) => p.ready) ? 'Escolha qual motor vai gerar suas músicas.' : 'Nenhum motor está configurado neste servidor. Você pode fazer isso agora ou depois, em Configurações.'),
          for (final p in engines) option('motor_${p.id}', Icons.graphic_eq, p.name, p.ready ? checks[p.id]?.$2 ?? 'Verificando...' : 'Não configurado', chosen?.id == p.id, () async {
            if (p.ready) return ref.read(settingsProvider.notifier).set('provider_music', p.id);
            await _finish();
            if (context.mounted) context.push('/ajustes/ia');
          }),
        ], FilledButton(key: const Key('concluir'), onPressed: _finish, child: const Text('Ir para o início'))),
    };

    return PopScope(canPop: _step == 0, onPopInvokedWithResult: (did, _) {
      if (!did) setState(() => _step--);
    }, child: Scaffold(body: SafeArea(child: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(8, 6, 12, 0), child: Row(children: [
        if (_step > 0) IconButton(tooltip: 'Voltar', icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _step--)) else const SizedBox(width: 48, height: 48),
        Expanded(child: Semantics(label: 'Etapa ${_step + 1} de 5', child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var i = 0; i < 5; i++) AnimatedContainer(duration: const Duration(milliseconds: 200), margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _step ? 22 : 7, height: 7, decoration: BoxDecoration(color: i <= _step ? context.colors.primary : context.colors.outlineVariant, borderRadius: BorderRadius.circular(4)))]))),
        const SizedBox(width: 48),
      ])),
      Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(24, 20, 24, 24), children: body)),
      Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ?action,
        if (_step == 2 || _step == 3) TextButton(key: const Key('sem_servidor'), onPressed: _finish, child: const Text('Usar sem servidor por enquanto')),
      ])),
    ]))));
  }
}
