import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Painel ao lado da conversa, no computador. 0: ajustes, 1: letra, nulo: fechado.
class PanelTab extends Notifier<int?> {
  @override
  int? build() => 0;
  void show(int? tab) => state = tab;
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
