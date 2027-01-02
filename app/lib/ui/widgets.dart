import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/engines.dart';
import '../core/platform.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/cover_art.dart';
import 'theme.dart';

extension ContextTools on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  void toast(String text, {SnackBarAction? action}) => ScaffoldMessenger.of(this)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), action: action, persist: false));
}

/// Executa e mostra o erro em linguagem comum. Devolve nulo se falhar.
Future<T?> guard<T>(BuildContext context, Future<T> Function() job) async {
  try {
    return await job();
  } catch (e) {
    if (context.mounted) {
      context.toast(switch (e) { AiError(:final message) => message, FileSystemException() => 'Não consegui gravar o arquivo. Verifique o espaço livre.', _ => 'Não deu certo. Tente de novo.' });
    }
    return null;
  }
}

/// A marca: cinco barras de som que sobem e descem formando a curva de um S.
class LogoPainter extends CustomPainter {
  const LogoPainter({required this.color, required this.accent, this.t = 0});
  final Color color, accent;
  final double t;
  static const _h = [0.30, 0.52, 0.72, 0.52, 0.30];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide, gap = s / 5;
    for (var i = 0; i < 5; i++) {
      final dy = -sin((i - 2) * pi / 3.2) * s * 0.17, h = _h[i] * s * (1 + 0.12 * sin(t * pi * 2 + i));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset((i + 0.5) * gap, s / 2 + dy), width: gap * 0.6, height: h), Radius.circular(gap)), Paint()..color = i == 3 ? accent : color);
    }
  }

  @override
  bool shouldRepaint(LogoPainter old) => old.t != t || old.color != color;
}

class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(label: 'Sonora AI', image: true, child: CustomPaint(size: Size.square(size), painter: LogoPainter(color: context.colors.primary, accent: context.colors.secondary)));
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.onTap, this.onLongPress, this.padding = const EdgeInsets.all(16), this.color});
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final EdgeInsets padding;
  final Color? color;
  @override
  Widget build(BuildContext context) => Material(
        color: color ?? context.colors.surfaceContainer, clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.colors.outlineVariant)),
        child: InkWell(onTap: onTap, onLongPress: onLongPress, child: Padding(padding: padding, child: child)),
      );
}

class CoverImage extends ConsumerWidget {
  const CoverImage(this.song, {super.key, required this.size, this.radius = 12});
  final Song song;
  final double size, radius;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drawn = CustomPaint(size: Size.square(size), painter: CoverPainter(coverSeed(song.id)));
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: SizedBox.square(dimension: size, child: song.cover == null
        ? drawn
        : Image.file(File(ref.watch(bootProvider).paths.cover(song.cover!)), fit: BoxFit.cover, gaplessPlayback: true, excludeFromSemantics: true,
            cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(), errorBuilder: (_, _, _) => drawn)));
  }
}

/// Letra com os nomes das partes em destaque discreto.
class LyricsText extends StatelessWidget {
  const LyricsText(this.text, {super.key, this.size = 15.5, this.maxLines});
  final String text;
  final double size;
  final int? maxLines;
  @override
  Widget build(BuildContext context) {
    final all = text.split('\n'), lines = maxLines == null ? all : all.take(maxLines!).toList();
    return SelectableText.rich(TextSpan(style: TextStyle(height: 1.6, fontSize: size, color: context.colors.onSurface), children: [
      for (final (i, l) in lines.indexed) TextSpan(text: '${l.startsWith('[') && l.endsWith(']') ? l.substring(1, l.length - 1) : l}${i == lines.length - 1 ? '' : '\n'}',
          style: l.startsWith('[') ? TextStyle(fontSize: size - 2.5, fontWeight: FontWeight.w600, color: context.colors.onPrimaryContainer) : null),
    ]));
  }
}

/// "Versão 2" quando a mesma música da conversa tem mais de uma.
String? versionName(List<Song> songs, Song s) {
  if (s.projectId.isEmpty) return null;
  final same = songs.where((x) => x.projectId == s.projectId && x.title == s.title).toList()..sort((a, b) => a.createdAt - b.createdAt);
  return same.length < 2 ? null : 'Versão ${same.indexWhere((x) => x.id == s.id) + 1}';
}

Future<bool> confirm(BuildContext context, {required String title, required String text, required String action, String back = 'Voltar', bool danger = false}) async =>
    await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(title), content: Text(text, style: const TextStyle(height: 1.45)), actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(back)),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 48), backgroundColor: danger ? c.colors.error : null, foregroundColor: danger ? c.colors.onError : null),
              onPressed: () => Navigator.pop(c, true), child: Text(action)),
        ])) ?? false;

Future<String?> askText(BuildContext context, {required String title, String initial = '', String? hint, String action = 'Salvar', int maxLength = 100, bool multiline = false, bool empty = false}) =>
    showDialog<String>(context: context, builder: (_) => _TextDialog(title: title, initial: initial, hint: hint, action: action, maxLength: maxLength, multiline: multiline, empty: empty));

class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.initial, this.hint, required this.action, required this.maxLength, required this.multiline, required this.empty});
  final String title, initial, action;
  final String? hint;
  final int maxLength;
  final bool multiline, empty;
  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _c = TextEditingController(text: widget.initial)..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    if (widget.empty || _c.text.trim().isNotEmpty) Navigator.pop(context, _c.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(title: Text(widget.title), content: SizedBox(width: 400, child: TextField(controller: _c, autofocus: true, maxLength: widget.maxLength, minLines: widget.multiline ? 3 : 1,
          maxLines: widget.multiline ? 6 : 1, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: widget.hint, counterText: ''), onSubmitted: (_) => _ok())), actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Voltar')),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 48)), onPressed: _ok, child: Text(widget.action)),
      ]);
}

/// Menu inferior com ações.
Future<void> actionSheet(BuildContext context, {Widget? header, required List<(IconData, String, VoidCallback)> actions}) => showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (c) => SafeArea(top: false, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (header != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: header),
            for (final (icon, label, run) in actions)
              ListTile(leading: Icon(icon), title: Text(label), onTap: () {
                Navigator.pop(c);
                run();
              }),
            const SizedBox(height: 8),
          ]))),
    );

/// Escolha única em uma lista curta.
Future<String?> pickOne(BuildContext context, {required String title, required List<String> options, String? selected, String Function(String)? label}) => showModalBottomSheet<String>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (c) => ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.75), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(title, style: display(c, 18, weight: FontWeight.w600))),
            Flexible(child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 24), children: [
              for (final o in options) ListTile(title: Text(label?.call(o) ?? o), selected: o == selected, trailing: o == selected ? Icon(Icons.check, color: c.colors.primary) : null, onTap: () => Navigator.pop(c, o)),
            ])),
          ])),
    );

void openPage(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.title, required this.children, this.bottom});
  final String title;
  final Widget? bottom;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => desktop
      ? ListView(padding: const EdgeInsets.fromLTRB(28, 24, 28, 32), children: [Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(title, style: display(context, 26)), const SizedBox(height: 14), ...children])))])
      : Scaffold(appBar: AppBar(title: Text(title)), bottomNavigationBar: bottom, body: SafeArea(top: false, child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: children)));
}
