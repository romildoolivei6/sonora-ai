import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'data/models.dart';
import 'data/state.dart';
import 'ui/create.dart';
import 'ui/home.dart';
import 'ui/library.dart';
import 'ui/lyrics_ui.dart';
import 'ui/onboarding.dart';
import 'ui/player_ui.dart';
import 'ui/projects.dart';
import 'ui/settings.dart';
import 'ui/song_ui.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

CustomTransitionPage<void> _page(GoRouterState s, Widget child, {bool up = false}) => CustomTransitionPage(
      key: s.pageKey, child: child, transitionDuration: const Duration(milliseconds: 260), reverseTransitionDuration: const Duration(milliseconds: 200),
      transitionsBuilder: (context, a, _, c) {
        if (MediaQuery.disableAnimationsOf(context)) return c;
        final curve = CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return FadeTransition(opacity: curve, child: SlideTransition(position: Tween(begin: up ? const Offset(0, 0.12) : const Offset(0.06, 0), end: Offset.zero).animate(curve), child: c));
      },
    );

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    redirect: (_, state) => ref.read(settingsProvider)['onboarded'] != '1' && state.matchedLocation != '/bem-vindo' ? '/bem-vindo' : null,
    routes: [
      StatefulShellRoute.indexedStack(pageBuilder: (_, s, shell) => _page(s, Shell(shell)), branches: [
        for (final (path, screen) in [('/', const HomeScreen()), ('/criar', const CreateScreen()), ('/biblioteca', const LibraryScreen()), ('/projetos', const ProjectsScreen()), ('/configuracoes', const SettingsScreen())])
          StatefulShellBranch(routes: [GoRoute(path: path, pageBuilder: (_, s) => NoTransitionPage(key: s.pageKey, child: screen as Widget))]),
      ]),
      GoRoute(path: '/bem-vindo', pageBuilder: (_, s) => _page(s, const OnboardingScreen())),
      GoRoute(path: '/player', pageBuilder: (_, s) => _page(s, const PlayerScreen(), up: true)),
      GoRoute(path: '/projeto/:id', pageBuilder: (_, s) => _page(s, ProjectScreen(s.pathParameters['id']!, tab: s.uri.queryParameters['aba'])), routes: [
        GoRoute(path: 'chat', pageBuilder: (_, s) => _page(s, ChatScreen(s.pathParameters['id']!))),
        GoRoute(path: 'letra', pageBuilder: (_, s) => _page(s, LyricsScreen(s.pathParameters['id']!))),
        GoRoute(path: 'avancado', pageBuilder: (_, s) => _page(s, AdvancedScreen(s.pathParameters['id']!))),
        GoRoute(path: 'gerar', pageBuilder: (_, s) => _page(s, ApproveScreen(s.pathParameters['id']!, request: s.extra is Composition ? s.extra! as Composition : null))),
      ]),
      GoRoute(path: '/musica/:id', pageBuilder: (_, s) => _page(s, SongDetailScreen(s.pathParameters['id']!))),
      GoRoute(path: '/capa/:id', pageBuilder: (_, s) => _page(s, CoverScreen(s.pathParameters['id']!))),
      GoRoute(path: '/sincronizar/:id', pageBuilder: (_, s) => _page(s, SyncScreen(s.pathParameters['id']!))),
      GoRoute(path: '/comparar/:a/:b', pageBuilder: (_, s) => _page(s, CompareScreen(s.pathParameters['a']!, s.pathParameters['b']!))),
      GoRoute(path: '/playlist/:id', pageBuilder: (_, s) => _page(s, PlaylistScreen(s.pathParameters['id']!))),
      GoRoute(path: '/lixeira', pageBuilder: (_, s) => _page(s, const TrashScreen())),
      GoRoute(path: '/ajustes/aparencia', pageBuilder: (_, s) => _page(s, const AppearanceScreen())),
      GoRoute(path: '/ajustes/ia', pageBuilder: (_, s) => _page(s, const AiScreen())),
      GoRoute(path: '/ajustes/ia/:id', pageBuilder: (_, s) => _page(s, ProviderScreen(s.pathParameters['id']!))),
      GoRoute(path: '/ajustes/servidores', pageBuilder: (_, s) => _page(s, const ServersScreen())),
      GoRoute(path: '/ajustes/servidor', pageBuilder: (_, s) => _page(s, ServerFormScreen(server: s.extra is ServerConfig ? s.extra! as ServerConfig : null))),
      GoRoute(path: '/ajustes/armazenamento', pageBuilder: (_, s) => _page(s, const StorageScreen())),
      GoRoute(path: '/ajustes/conta', pageBuilder: (_, s) => _page(s, const AccountScreen())),
      GoRoute(path: '/ajustes/atualizacoes', pageBuilder: (_, s) => _page(s, const UpdateScreen())),
      GoRoute(path: '/ajustes/diagnostico', pageBuilder: (_, s) => _page(s, const DiagnosticsScreen())),
      GoRoute(path: '/ajustes/privacidade', pageBuilder: (_, s) => _page(s, const PrivacyScreen())),
      GoRoute(path: '/ajustes/sobre', pageBuilder: (_, s) => _page(s, const AboutScreen())),
    ],
    errorPageBuilder: (_, s) => _page(s, Scaffold(body: Builder(builder: (c) => EmptyState(icon: Icons.explore_off_outlined, title: 'Tela não encontrada', text: 'Volte para o início e tente de novo.', action: 'Ir para o início', onAction: () => c.go('/'))))),
  );
  ref.onDispose(router.dispose);
  return router;
});

class SonoraApp extends ConsumerStatefulWidget {
  const SonoraApp({super.key});
  @override
  ConsumerState<SonoraApp> createState() => _SonoraAppState();
}

class _SonoraAppState extends ConsumerState<SonoraApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    final studio = ref.read(studioProvider);
    ref.read(playerProvider).onPlayed = (s) => studio.db.updateSong(s.id, {'played_at': DateTime.now().millisecondsSinceEpoch});
    _life = AppLifecycleListener(onResume: studio.resume, onHide: studio.pause);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      studio.resume();
      studio.expireTrash();
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider), accent = s['accent'] ?? 'Violeta', router = ref.watch(routerProvider);
    ref.listen(allSongsProvider, (_, next) {
      if (next.value != null) ref.read(playerProvider).refresh(next.value!);
    });
    ref.listen(noticesProvider, (_, n) async {
      if (n == null) return;
      final song = n.songId == null ? null : await ref.read(dbProvider).song(n.songId!);
      if (!context.mounted) return;
      _messenger.currentState?..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(n.text), persist: false, action: song == null ? null : SnackBarAction(label: 'Ouvir', onPressed: () => guard(context, () => ref.read(studioProvider).play([song])))));
    });
    return MaterialApp.router(
      title: 'Sonora AI', debugShowCheckedModeBanner: false, scaffoldMessengerKey: _messenger, routerConfig: router,
      theme: sonoraTheme(Brightness.light, accent), darkTheme: sonoraTheme(Brightness.dark, accent),
      themeMode: switch (s['theme']) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system },
      locale: const Locale('pt', 'BR'), supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [...GlobalMaterialLocalizations.delegates, GlobalWidgetsLocalizations.delegate],
    );
  }
}
