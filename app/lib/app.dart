import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/platform.dart';
import 'data/state.dart';
import 'ui/chat.dart';
import 'ui/desktop/shell.dart';
import 'ui/models_ui.dart';
import 'ui/theme.dart';

class SonoraApp extends ConsumerWidget {
  const SonoraApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    ref.listen(songsProvider, (_, next) {
      if (next.value != null) ref.read(playerProvider).refresh(next.value!);
    });
    return MaterialApp(
      title: 'Sonora AI', debugShowCheckedModeBanner: false, theme: sonoraTheme(Brightness.light), darkTheme: sonoraTheme(Brightness.dark),
      themeMode: switch (s['theme']) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system },
      locale: const Locale('pt', 'BR'), supportedLocales: const [Locale('pt', 'BR')], localizationsDelegates: const [...GlobalMaterialLocalizations.delegates, GlobalWidgetsLocalizations.delegate],
      home: s['ready'] != '1' ? const SetupScreen() : desktop ? const DesktopShell() : const ChatScreen(),
      builder: !desktop ? null : (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(double.tryParse(s['zoom'] ?? '') ?? 1)), child: child!),
    );
  }
}
