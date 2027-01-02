import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../data/state.dart';
import '../services/log.dart';
import 'theme.dart';
import 'widgets.dart';

/// Abre o aplicativo. Se algo falhar, explica e oferece saídas.
class Start extends StatefulWidget {
  const Start({super.key, required this.boot, required this.app});
  final Future<Boot> Function() boot;
  final Widget Function(Boot) app;
  @override
  State<Start> createState() => _StartState();
}

class _StartState extends State<Start> {
  Boot? _ready;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      final b = await widget.boot();
      if (mounted) setState(() => _ready = b);
    } catch (e, s) {
      Log.error('Abertura', e, s);
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) => _ready != null ? widget.app(_ready!) : MaterialApp(debugShowCheckedModeBanner: false, title: 'Sonora AI', theme: sonoraTheme(Brightness.light), darkTheme: sonoraTheme(Brightness.dark),
      home: _error == null ? const Scaffold(body: Center(child: Logo(size: 72))) : _Trouble(_error!, retry: _open));
}

class _Trouble extends StatelessWidget {
  const _Trouble(this.error, {required this.retry});
  final Object error;
  final VoidCallback retry;
  bool get _database => '$error'.toLowerCase().contains(RegExp('database|sqlite|malformed|not a db'));

  /// Guarda o banco com problema e deixa o aplicativo criar outro.
  Future<void> _newDatabase(BuildContext context) async {
    final file = Log.beside('sonora.db');
    if (file != null && file.existsSync()) {
      final stamp = DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-');
      for (final end in ['', '-wal', '-shm', '-journal']) {
        final f = File('${file.path}$end');
        if (f.existsSync()) await f.rename('${file.parent.path}${Platform.pathSeparator}sonora-com-problema-$stamp.db$end');
      }
    }
    retry();
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Align(alignment: Alignment.centerLeft, child: Logo(size: 56)), const SizedBox(height: 24),
        Text('O Sonora não conseguiu abrir', style: display(context, 24)), const SizedBox(height: 10),
        Text(_database ? 'O arquivo que guarda suas conversas está com problema. As músicas prontas continuam na pasta do aplicativo.'
            : error is FileSystemException ? 'Não consegui usar a pasta do aplicativo. Veja se há espaço livre e se outro programa, como o antivírus, não está bloqueando.' : 'Algo impediu a abertura neste $deviceWord. Tente de novo; se continuar, copie o diagnóstico para pedir ajuda.', style: const TextStyle(height: 1.5, fontSize: 16)), const SizedBox(height: 24),
        FilledButton(key: const Key('tentar_abrir'), onPressed: retry, child: const Text('Tentar de novo')), const SizedBox(height: 10),
        if (_database) Padding(padding: const EdgeInsets.only(bottom: 10), child: OutlinedButton(key: const Key('banco_novo'), onPressed: () => _newDatabase(context), child: const Text('Guardar o antigo e começar outro'))),
        TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: 'Sonora, erro ao abrir\n${Platform.operatingSystemVersion}\n$error\n\n${Log.tail()}')), child: const Text('Copiar o diagnóstico')),
      ]))))));
}
