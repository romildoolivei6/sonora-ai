/// Letra dividida em partes, na ordem em que aparecem.
class LyricSection {
  const LyricSection(this.name, this.text);
  final String name, text;
}

final _tag = RegExp(r'^\s*\[([^\]\n]{1,60})\]\s*$');

List<LyricSection> parseSections(String lyrics) {
  final out = <LyricSection>[];
  String? name;
  var lines = <String>[];
  void close() {
    final text = lines.join('\n').trim();
    if (name != null || text.isNotEmpty) out.add(LyricSection(name ?? 'Verso', text));
    lines = [];
  }

  for (final line in lyrics.split('\n')) {
    final m = _tag.firstMatch(line);
    if (m != null) {
      close();
      name = m.group(1)!.trim();
    } else {
      lines.add(line);
    }
  }
  close();
  return out;
}

String joinSections(List<LyricSection> s) => s.map((x) => '[${x.name}]${x.text.isEmpty ? '' : '\n${x.text}'}').join('\n\n');

/// Linhas cantadas, sem as marcas de parte.
List<String> sungLines(String lyrics) => [
      for (final s in parseSections(lyrics))
        for (final l in s.text.split('\n'))
          if (l.trim().isNotEmpty) l.trim(),
    ];

/// Próximo nome livre: Verso 1, Verso 2...
String numberedSection(String base, List<LyricSection> existing) {
  if (base != 'Verso') return base;
  return 'Verso ${existing.where((s) => s.name.startsWith('Verso')).length + 1}';
}

/// Desfazer e refazer com agrupamento de digitação.
class UndoHistory {
  UndoHistory(String initial) : _items = [initial];
  final List<String> _items;
  var _at = 0;
  var _last = 0;

  String get current => _items[_at];
  bool get canUndo => _at > 0;
  bool get canRedo => _at < _items.length - 1;

  void push(String value, {bool typing = false, int? now}) {
    if (value == current) return;
    final t = now ?? DateTime.now().millisecondsSinceEpoch;
    final merge = typing && _at > 0 && _at == _items.length - 1 && t - _last < 900;
    _last = typing ? t : 0;
    if (merge) {
      _items[_at] = value;
      return;
    }
    _items.removeRange(_at + 1, _items.length);
    _items.add(value);
    if (_items.length > 200) _items.removeAt(0);
    _at = _items.length - 1;
  }

  String undo() => _items[canUndo ? --_at : _at];
  String redo() => _items[canRedo ? ++_at : _at];
}
