import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/state.dart';

/// Painel ao lado da conversa, no computador. 0: ajustes, 1: letra, nulo: fechado. Começa fechado e lembra a última escolha.
class PanelTab extends Notifier<int?> {
  @override
  int? build() => int.tryParse(ref.read(settingsProvider)['panel'] ?? '');
  void show(int? tab) {
    state = tab;
    ref.read(settingsProvider.notifier).set('panel', '${tab ?? ''}');
  }
}

final panelProvider = NotifierProvider<PanelTab, int?>(PanelTab.new);

/// Parte aberta no computador.
enum Section { chat, songs, models, settings }

class SectionNotifier extends Notifier<Section> {
  @override
  Section build() => Section.chat;
  void open(Section s) => state = s;
}

final sectionProvider = NotifierProvider<SectionNotifier, Section>(SectionNotifier.new);
