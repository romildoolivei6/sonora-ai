import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/util.dart';
import '../data/models.dart';
import '../data/state.dart';
import 'panel_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Refaz só um pedaço da música. O resto fica como está, e o original é mantido.
Future<void> remakeDialog(BuildContext context, WidgetRef ref, Song s) async {
  final total = s.durationMs / 1000;
  var range = RangeValues(total * 0.25, total * 0.5);
  final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
        title: const Text('Refazer um trecho'),
        content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Crio de novo só a parte escolhida de "${s.title}". O original continua guardado.', style: const TextStyle(height: 1.45)), const SizedBox(height: 18),
          Text('De ${formatDuration((range.start * 1000).round())} a ${formatDuration((range.end * 1000).round())}', style: display(c, 20, weight: FontWeight.w600)),
          RangeSlider(key: const Key('trecho'), min: 0, max: total, divisions: total.round().clamp(1, 1000), values: range, labels: RangeLabels(formatDuration((range.start * 1000).round()), formatDuration((range.end * 1000).round())), onChanged: (v) => v.end - v.start >= 3 ? set(() => range = v) : null),
          Text('O trecho precisa ter pelo menos 3 segundos. Ouça a música antes para anotar os tempos.', style: TextStyle(color: c.colors.onSurfaceVariant, height: 1.4)),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), FilledButton(key: const Key('confirmar_trecho'), onPressed: () => Navigator.pop(c, true), child: const Text('Refazer'))],
      )));
  if (ok != true) return;
  ref.read(sectionProvider.notifier).open(Section.chat);
  await ref.read(studioProvider.notifier).alter(s, {'task': 'repaint', 'start': range.start.round(), 'end': range.end.round()});
}

/// Cria outra versão da música em um estilo diferente, aproveitando a melodia.
Future<void> restyleDialog(BuildContext context, WidgetRef ref, Song s) async {
  var genre = genres.firstWhere((g) => g.name != s.genre).name, voice = s.params.instrumental ? noVoice : s.params.voice, strength = 0.5;
  final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
        title: const Text('Mudar o estilo'),
        content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Crio uma versão nova de "${s.title}" a partir do áudio dela. O original continua guardado.', style: const TextStyle(height: 1.45)), const SizedBox(height: 18),
          DropdownButtonFormField<String>(key: const Key('novo_estilo'), initialValue: genre, decoration: const InputDecoration(labelText: 'Estilo novo'), items: [for (final g in genres) DropdownMenuItem(value: g.name, child: Text(g.name))], onChanged: (v) => set(() => genre = v!)), const SizedBox(height: 14),
          DropdownButtonFormField<String>(initialValue: voices.containsKey(voice) ? voice : voices.keys.first, decoration: const InputDecoration(labelText: 'Voz'), items: [for (final v in voices.keys) DropdownMenuItem(value: v, child: Text(v))], onChanged: (v) => set(() => voice = v!)), const SizedBox(height: 18),
          Text(strength < 0.35 ? 'Mais livre' : strength > 0.65 ? 'Mais parecida com a original' : 'Equilibrada', style: const TextStyle(fontWeight: FontWeight.w600)),
          Slider(min: 0.1, max: 0.9, divisions: 8, value: strength, onChanged: (v) => set(() => strength = v)),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), FilledButton(key: const Key('confirmar_estilo'), onPressed: () => Navigator.pop(c, true), child: const Text('Criar versão'))],
      )));
  if (ok != true) return;
  ref.read(sectionProvider.notifier).open(Section.chat);
  await ref.read(studioProvider.notifier).alter(s, {'task': 'cover-nofsq', 'strength': strength}, changes: {'genre': genre, 'voice': voice, 'bpm': null});
}
