import '../core/catalog.dart';
import '../core/platform.dart';
import '../core/util.dart';
import '../data/lyrics.dart';
import '../data/models.dart';

/// Entende o que a pessoa escreveu. Tudo aqui é regra simples: funciona sem nenhum modelo de letras.
class Request {
  const Request({this.lyrics = '', this.instruction = '', this.genre, this.voice, this.durationS, this.approved = false, this.onlySettings = false});

  /// Letra pronta colada pela pessoa; vazia quando ela só descreveu a ideia.
  final String lyrics, instruction;
  final String? genre, voice;
  final int? durationS;

  /// "Pode gerar", "ficou ótimo".
  final bool approved;

  /// Pede só para trocar estilo, voz ou duração, sem mexer na letra.
  final bool onlySettings;
}

final _tagLine = RegExp(r'^\s*\[[^\]\n]{1,40}\]\s*$', multiLine: true);

String? detectGenre(String text) {
  final t = ' ${fold(text).replaceAll(RegExp(r'[^a-z0-9\- ]+'), ' ')} ';
  for (final g in genres) {
    if (g.words.any((w) => t.contains(' $w '))) return g.name;
  }
  return null;
}

String? detectVoice(String text) {
  final t = ' ${fold(text).replaceAll(RegExp(r'[^a-z0-9 ]+'), ' ')} ';
  bool has(List<String> w) => w.any((x) => t.contains(' $x '));
  if (has(['instrumental', 'sem voz', 'sem vocal', 'sem vocais', 'sem letra', 'so o instrumental'])) return noVoice;
  if (has(['dueto', 'duas vozes', 'homem e mulher'])) return 'Dueto';
  if (has(['voz feminina', 'vocal feminino', 'voz de mulher', 'cantora', 'mulher cantando'])) return 'Feminina';
  if (has(['voz masculina', 'vocal masculino', 'voz de homem', 'cantor', 'homem cantando'])) return 'Masculina';
  return null;
}

int? detectDuration(String text) {
  final t = fold(text);
  final min = RegExp(r'\b(\d)(?:[:,.](\d{1,2}))?\s*(?:min|minuto)').firstMatch(t);
  if (min != null) {
    final m = int.parse(min.group(1)!), rest = min.group(2);
    final s = rest == null ? 0 : rest.length == 1 ? int.parse(rest) * 6 : int.parse(rest);
    return (m * 60 + s).clamp(20, maxSeconds);
  }
  final sec = RegExp(r'\b(\d{2,3})\s*(?:s|seg|segundos)\b').firstMatch(t);
  return sec == null ? null : int.parse(sec.group(1)!).clamp(20, maxSeconds);
}

/// Separa a letra colada do pedido que veio junto, como "faz um sertanejo com essa letra:".
({String instruction, String lyrics}) splitLyrics(String text) {
  final t = text.replaceAll('\r', '').trim(), lines = t.split('\n');
  final sung = lines.where((l) => l.trim().isNotEmpty && !_tagLine.hasMatch(l)).toList();
  final short = sung.isNotEmpty && sung.fold<int>(0, (n, l) => n + l.trim().length) / sung.length <= 62;
  final tagged = _tagLine.hasMatch(t) && sung.length >= 2;
  if (!tagged && !(sung.length >= 6 && short)) return (instruction: t, lyrics: '');

  final firstTag = lines.indexWhere(_tagLine.hasMatch);
  if (firstTag > 0) return (instruction: lines.sublist(0, firstTag).join(' ').trim(), lyrics: lines.sublist(firstTag).join('\n').trim());
  final gap = lines.indexWhere((l) => l.trim().isEmpty), head = lines.first.trim();
  final asks = RegExp(r'\b(letra|musica|faz|faca|cria|crie|gera|gere|transforma|transforme|ritmo|estilo|versao|quero|canta|cante)\b').hasMatch(fold(head));
  if (head.endsWith(':') || (asks && gap > 0 && gap <= 2)) {
    final cut = head.endsWith(':') ? 1 : gap;
    return (instruction: lines.sublist(0, cut).join(' ').trim(), lyrics: lines.sublist(cut).join('\n').trim());
  }
  return (instruction: '', lyrics: t);
}

const _approve = ['sim', 'ok', 'okay', 'pode', 'pode gerar', 'gera', 'gerar', 'gere', 'gera ai', 'gerar musica', 'pronto', 'perfeito', 'bora', 'manda', 'manda ver', 'isso', 'isso ai', 'ficou bom', 'ficou otimo', 'gostei', 'amei', 'aprovado', 'pode fazer', 'cria', 'criar', 'ta bom', 'esta bom', 'ta otimo'];

Request understand(String text, {bool hasDraft = false}) {
  final parts = splitLyrics(text), ask = parts.lyrics.isEmpty ? text : parts.instruction;
  final plain = fold(ask).replaceAll(RegExp(r'[^a-z0-9 ]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final genre = detectGenre(ask), voice = detectVoice(ask), secs = detectDuration(ask), words = plain.split(' ').length;
  final touches = RegExp(r'\b(letra|verso|refrao|ponte|rima|engracad|triste|alegre|emocion|romantic|nome|palavra|frase|tema|sobre|tira|tire|inclui|inclua|coloca|coloque|fala|fale|escrev|outra historia)').hasMatch(plain);
  return Request(lyrics: parts.lyrics, instruction: ask, genre: genre, voice: voice, durationS: secs,
      approved: hasDraft && parts.lyrics.isEmpty && words <= 5 && _approve.any((a) => plain == a || plain.startsWith('$a ')) && !touches && genre == null && voice == null && secs == null,
      onlySettings: hasDraft && parts.lyrics.isEmpty && words <= 12 && !touches && (genre != null || voice != null || secs != null));
}

// --- modelo de letras ---
const lyricistPrompt = '''Você é o compositor do Sonora AI e escreve letras originais em português do Brasil, com rima, ritmo e sentido. Use o que a pessoa contou: nomes, lugares e piadas. Nunca copie letras existentes.

Responda sempre neste formato, sem nenhum comentário:
Título: nome curto da música
Estilo: um só gênero, como Funk, Sertanejo, Pagode, Forró, Gospel, Pop, Rock, Trap ou Infantil
Clima: uma palavra
Voz: masculina, feminina ou dueto
Letra:
[Verso 1]
quatro linhas curtas
[Refrão]
quatro linhas fáceis de cantar
[Verso 2]
quatro linhas curtas
[Refrão]
repita o refrão''';

String formatSong(Draft d) => 'Título: ${d.title}\nEstilo: ${d.genre}\nClima: ${d.mood}\nVoz: ${d.voice.toLowerCase()}\nLetra:\n${d.lyrics}';

List<Map<String, String>> composeMessages(String request, {Draft? current}) => [
      {'role': 'system', 'content': lyricistPrompt},
      if (current != null && current.lyrics.isNotEmpty) ...[
        {'role': 'user', 'content': 'Escreva a música.'},
        {'role': 'assistant', 'content': formatSong(current)},
        {'role': 'user', 'content': '$request\n\nMude só o que pedi e responda com a música inteira, no mesmo formato.'},
      ] else
        {'role': 'user', 'content': request},
    ];

final _header = RegExp(r'^\W*((?:introdu[çc][ãa]o|intro|versos?|estrofe|pr[ée][- ]?refr[ãa]o|refr[ãa]o(?: final)?|ponte|solo|encerramento|outro|final)(?:\s*\d+)?)\W*$', caseSensitive: false);

/// Arruma a letra: aceita Markdown e partes sem colchetes, e tira o que não se canta.
String cleanLyrics(String text) {
  final out = <String>[];
  for (var line in text.replaceAll('```', '').split('\n')) {
    line = line.trim().replaceAll(RegExp(r'^[*#_>\s]+|[*_\s]+$'), '');
    final h = _header.firstMatch(line);
    if (h != null) {
      if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
      final n = h.group(1)!;
      out.add('[${n[0].toUpperCase()}${n.substring(1).toLowerCase()}]');
    } else if (line.isNotEmpty || (out.isNotEmpty && out.last.isNotEmpty && !out.last.startsWith('['))) {
      out.add(line);
    }
  }
  return out.join('\n').trim();
}

/// Lê a resposta do modelo. Nulo quando não veio uma letra utilizável.
Draft? parseSong(String text, Draft base) {
  String field(String name) => RegExp('^\\W*$name\\W*:\\s*(.+)\$', multiLine: true, caseSensitive: false).firstMatch(text)?.group(1)?.replaceAll(RegExp(r'^[*"“\s]+|[*"”.\s]+$'), '').trim() ?? '';
  final marker = RegExp(r'^\W*letra\W*:?\W*$', multiLine: true, caseSensitive: false).firstMatch(text);
  var body = marker != null ? text.substring(marker.end) : text;
  if (marker == null) {
    final tag = _tagLine.firstMatch(body) ?? RegExp(r'^\W*(verso|refrão|introdução)\b.*$', multiLine: true, caseSensitive: false).firstMatch(body);
    if (tag == null) return null;
    body = body.substring(tag.start);
  }
  final lyrics = cleanLyrics(body), sung = sungLines(lyrics);
  if (sung.length < 4 || sung.any((l) => l.length > 160)) return null;
  final title = field('t[íi]tulo'), voice = fold(field('voz'));
  return base.withFields({
    'title': title.isEmpty ? (base.title.isEmpty ? titleFrom(lyrics) : base.title) : (title.length > 60 ? title.substring(0, 60).trim() : title),
    'lyrics': lyrics,
    'genre': base.genre.isNotEmpty ? base.genre : detectGenre(field('estilo')) ?? defaultGenre,
    'mood': field('clima').split(RegExp(r'[,./]')).first.trim(),
    'voice': base.voice.isNotEmpty ? base.voice : voice.contains('dueto') ? 'Dueto' : voice.contains('feminina') ? 'Feminina' : 'Masculina',
  });
}

/// Título tirado da própria letra: o começo do refrão, ou da primeira linha.
String titleFrom(String lyrics) {
  final s = parseSections(lyrics), chorus = s.where((x) => fold(x.name).startsWith('refrao') && x.text.isNotEmpty).firstOrNull ?? s.where((x) => x.text.isNotEmpty).firstOrNull;
  final words = (chorus?.text.split('\n').first ?? '').replaceAll(RegExp(r'[^\p{L}\p{N} \-]', unicode: true), '').trim().split(RegExp(r'\s+'));
  final t = words.take(5).join(' ');
  return t.isEmpty ? 'Minha música' : t[0].toUpperCase() + t.substring(1);
}

// --- motor de música ---
/// Segundos que a letra precisa para ser cantada sem correr.
int naturalDuration(Draft d) {
  if (d.instrumental) return 60;
  final lines = sungLines(d.lyrics).length;
  return ((lines * 3.6 + 14) / 5).round().clamp(6, 48) * 5;
}

int durationOf(Draft d) => d.durationS > 0 ? d.durationS.clamp(d.edit == null ? 20 : 5, maxSeconds) : naturalDuration(d);

/// Em uma prévia curta, canta só as primeiras partes que cabem, em vez de atropelar a letra inteira.
String lyricsThatFit(Draft d) {
  final room = ((durationOf(d) - 8) / 2.6).floor().clamp(4, 999), sections = parseSections(d.lyrics), out = <LyricSection>[];
  var used = 0;
  for (final s in sections) {
    final lines = s.text.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (used + lines.length > room) {
      if (out.isEmpty) out.add(LyricSection(s.name, lines.take(room).join('\n')));
      break;
    }
    out.add(s);
    used += lines.length;
  }
  return joinSections(out);
}

bool isPreview(Draft d) => !d.instrumental && sungLines(lyricsThatFit(d)).length < sungLines(d.lyrics).length;

const _english = [('introducao', 'Intro'), ('intro', 'Intro'), ('pre', 'Pre-Chorus'), ('refrao', 'Chorus'), ('verso', 'Verse'), ('estrofe', 'Verse'), ('ponte', 'Bridge'), ('solo', 'Instrumental'), ('encerramento', 'Outro'), ('final', 'Outro'), ('outro', 'Outro')];

String _sectionName(String name) {
  final f = fold(name), n = RegExp(r'\d+').firstMatch(name)?.group(0);
  for (final (pt, en) in _english) {
    if (f.startsWith(pt)) return n == null ? en : '$en $n';
  }
  return name;
}

/// Pedido no formato do motor (AceRequest). Os estilos vão em inglês e a letra em português.
int stepsOf(Draft d, int base) => d.quality == 0 ? base ~/ 2 : d.quality == 2 ? base + base ~/ 2 : base;

Map<String, dynamic> engineRequest(Draft d, {required String model, required int seed, int steps = 8, String format = 'mp3', String planner = ''}) {
  final g = genreOf(d.genre);
  return {
    'synth_model': model,
    'caption': [g.tags, if (d.extra.isNotEmpty) d.extra, ?_moods[fold(d.mood)], voices[d.voice] ?? voices['Masculina']!, if (!d.instrumental) 'Brazilian Portuguese vocals, clear vocals', 'polished production'].join(', '),
    'lyrics': d.instrumental ? '[Instrumental]' : parseSections(lyricsThatFit(d)).map((s) => '[${_sectionName(s.name)}]${s.text.isEmpty ? '' : '\n${s.text}'}').join('\n\n'),
    'bpm': d.bpm ?? g.bpm, 'duration': durationOf(d), 'timesignature': d.time.isEmpty ? '4' : d.time, if (d.key.isNotEmpty) 'keyscale': d.key, 'vocal_language': 'pt', 'inference_steps': stepsOf(d, steps), 'seed': seed, 'output_format': format, 'mp3_bitrate': desktop ? 320 : 192,
    if (planner.isNotEmpty) ...{'lm_model': planner, 'use_cot_caption': false},
    if (d.edit case final e?) ...{
      'task_type': e['task'],
      if (e['task'] == 'repaint') ...{'repainting_start': e['start'], 'repainting_end': e['end']} else 'audio_cover_strength': e['strength'] ?? 0.5,
    },
  };
}

const _moods = {
  'alegre': 'happy, upbeat', 'alegria': 'happy, upbeat', 'raiva': 'angry, aggressive', 'irritado': 'angry, aggressive', 'festivo': 'festive', 'feliz': 'happy, upbeat', 'animado': 'energetic, upbeat', 'animada': 'energetic, upbeat', 'engracado': 'playful, humorous', 'engracada': 'playful, humorous', 'divertido': 'playful, fun', 'divertida': 'playful, fun',
  'romantico': 'romantic', 'romantica': 'romantic', 'triste': 'sad, melancholic', 'melancolico': 'melancholic', 'emocionante': 'emotional, moving', 'calmo': 'calm, relaxing', 'calma': 'calm, relaxing', 'tranquilo': 'calm', 'nostalgico': 'nostalgic',
  'nostalgica': 'nostalgic', 'intenso': 'intense, powerful', 'intensa': 'intense, powerful', 'pesado': 'heavy, aggressive', 'energetico': 'energetic', 'energetica': 'energetic', 'terno': 'tender, gentle', 'terna': 'tender, gentle', 'inspirador': 'uplifting, inspiring',
};

/// Pedido explícito para imitar a voz de alguém.
bool asksToImitate(String text) => RegExp(r'(clon\w*|imit\w*)\b.{0,30}\b(voz|cantor)|voz\s+(identica|igual)|(com|na|usando)\s+a?\s*voz\s+d[aeo]\s+(?!mulher|homem|crianca|menin|um|uma)\w+').hasMatch(fold(text));
