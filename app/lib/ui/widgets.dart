import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import '../services/cover_art.dart';
import 'player_ui.dart';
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
      context.toast(switch (e) { FormatException(:final message) => message, FileSystemException() => 'Não consegui gravar o arquivo. Verifique o espaço livre.', _ => '$e'.replaceFirst('Exception: ', '') });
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

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction, this.top = 28});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final double top;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top, bottom: 10),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(text, style: display(context, 17, weight: FontWeight.w600)))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.text, this.action, this.onAction});
  final IconData icon;
  final String title, text;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Center(child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 44, color: context.colors.primary), const SizedBox(height: 16),
          Text(title, style: display(context, 18, weight: FontWeight.w600), textAlign: TextAlign.center), const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant, height: 1.45, fontSize: 15)),
          if (action != null) ...[const SizedBox(height: 20), FilledButton(onPressed: onAction, child: Text(action!))],
        ]),
      ));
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
        : Image.file(File(ref.watch(pathsProvider).cover(song.cover!)), fit: BoxFit.cover, gaplessPlayback: true, excludeFromSemantics: true,
            cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(), errorBuilder: (_, _, _) => drawn)));
  }
}

/// Aviso com ícone. Erro e atenção nunca dependem só da cor.
class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.icon = Icons.info_outline, this.onTap, this.action, this.error = false});
  final String text;
  final IconData icon;
  final VoidCallback? onTap;
  final String? action;
  final bool error;
  @override
  Widget build(BuildContext context) => Panel(
        onTap: onTap, padding: const EdgeInsets.fromLTRB(14, 12, 14, 12), color: context.colors.surfaceContainerHigh,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(error ? Icons.error_outline : icon, size: 20, color: error ? context.colors.error : context.colors.secondary), const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(text, style: const TextStyle(height: 1.4, fontSize: 14)),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(action!, style: TextStyle(color: context.colors.primary, fontWeight: FontWeight.w600))),
          ])),
        ]),
      );
}

class ChoiceWrap extends StatelessWidget {
  const ChoiceWrap({super.key, required this.options, required this.selected, required this.onChanged, this.multiple = false, this.label});
  final List<String> options;
  final Iterable<String> selected;
  final bool multiple;
  final String Function(String)? label;
  final void Function(List<String>) onChanged;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 4, children: [
        for (final o in options)
          FilterChip(label: Text(label?.call(o) ?? o), selected: selected.contains(o), onSelected: (on) => onChanged(on ? [if (multiple) ...selected, o] : [...selected.where((x) => x != o)])),
      ]);
}

Future<bool> confirm(BuildContext context, {required String title, required String text, required String action, bool danger = false}) async =>
    await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(title), content: Text(text, style: const TextStyle(height: 1.45)), actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Voltar')),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(64, 48), backgroundColor: danger ? c.colors.error : null, foregroundColor: danger ? c.colors.onError : null),
              onPressed: () => Navigator.pop(c, true), child: Text(action)),
        ])) ?? false;

Future<String?> askText(BuildContext context, {required String title, String initial = '', String? hint, String action = 'Salvar', int maxLength = 100, bool multiline = false}) =>
    showDialog<String>(context: context, builder: (_) => _TextDialog(title: title, initial: initial, hint: hint, action: action, maxLength: maxLength, multiline: multiline));

class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.initial, this.hint, required this.action, required this.maxLength, required this.multiline});
  final String title, initial, action;
  final String? hint;
  final int maxLength;
  final bool multiline;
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
    if (_c.text.trim().isNotEmpty) Navigator.pop(context, _c.text.trim());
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
      context: context, isScrollControlled: true, useSafeArea: true, useRootNavigator: true,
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

/// Escolha única em uma lista, com pesquisa quando ela é longa. Permite valor próprio se [custom].
Future<String?> pickOne(BuildContext context, {required String title, required List<String> options, String? selected, String Function(String)? label, String? custom}) =>
    showModalBottomSheet<String>(context: context, isScrollControlled: true, useSafeArea: true, useRootNavigator: true,
        builder: (_) => _PickSheet(title: title, options: options, selected: selected, label: label ?? (s) => s, custom: custom));

class _PickSheet extends StatefulWidget {
  const _PickSheet({required this.title, required this.options, this.selected, required this.label, this.custom});
  final String title;
  final List<String> options;
  final String? selected, custom;
  final String Function(String) label;
  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  var _q = '';
  @override
  Widget build(BuildContext context) {
    final shown = widget.options.where((o) => fold(widget.label(o)).contains(fold(_q))).toList();
    return Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom), child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), child: Text(widget.title, style: display(context, 18, weight: FontWeight.w600))),
        if (widget.options.length > 12) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Pesquisar'), onChanged: (v) => setState(() => _q = v))),
        Flexible(child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 24), children: [
          for (final o in shown) ListTile(title: Text(widget.label(o)), selected: o == widget.selected, trailing: o == widget.selected ? Icon(Icons.check, color: context.colors.primary) : null, onTap: () => Navigator.pop(context, o)),
          if (widget.custom != null) ListTile(leading: const Icon(Icons.edit_outlined), title: Text(widget.custom!), onTap: () async {
            final v = await askText(context, title: widget.custom!, action: 'Usar', initial: _q);
            if (v != null && context.mounted) Navigator.pop(context, v);
          }),
        ])),
      ]),
    ));
  }
}

class PickField extends StatelessWidget {
  const PickField({super.key, required this.label, required this.value, this.onTap, this.reason});
  final String label, value;
  final VoidCallback? onTap;

  /// Quando o motor não aceita o parâmetro, o campo fica desligado e explica por quê.
  final String? reason;
  @override
  Widget build(BuildContext context) => Panel(onTap: reason == null ? onTap : null, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 13, color: context.colors.onSurfaceVariant)), const SizedBox(height: 2),
          Text(reason ?? value, style: TextStyle(fontSize: reason == null ? 16 : 14, fontWeight: reason == null ? FontWeight.w500 : FontWeight.w400, color: reason == null ? null : context.colors.onSurfaceVariant)),
        ])),
        if (reason == null) Icon(Icons.expand_more, color: context.colors.onSurfaceVariant) else Icon(Icons.block, size: 18, color: context.colors.onSurfaceVariant),
      ]));
}

/// Tela interna padrão, com voltar que funciona mesmo quando ela é a primeira.
class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.title, required this.children, this.actions, this.bottom, this.onRefresh});
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final Widget? bottom;
  final Future<void> Function()? onRefresh;
  @override
  Widget build(BuildContext context) {
    final list = ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 32), children: children);
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: actions, leading: const BackIcon()),
      body: SafeArea(top: false, bottom: false, child: onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list)),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        const MiniPlayer(),
        SafeArea(top: false, child: bottom == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 12), child: SizedBox(width: double.infinity, child: bottom))),
      ]),
    );
  }
}

class BackIcon extends StatelessWidget {
  const BackIcon({super.key});
  @override
  Widget build(BuildContext context) => IconButton(tooltip: 'Voltar', icon: const Icon(Icons.arrow_back), onPressed: () => context.canPop() ? context.pop() : context.go('/'));
}

String songSubtitle(Song s) => [if (s.genre.isNotEmpty) s.genre, if (s.imported) 'Importada', if (s.version > 1) 'Versão ${s.version}', formatDuration(s.durationMs)].join(' · ');
