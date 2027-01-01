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
