import '../core/catalog.dart';
import '../core/platform.dart';
import '../core/util.dart';
import '../data/lyrics.dart';
import '../data/models.dart';
import 'sound.dart';

/// Entende o que a pessoa escreveu. Tudo aqui é regra simples: funciona sem nenhum modelo de letras.
class Request {
  const Request({this.lyrics = '', this.instruction = '', this.genre, this.voice, this.durationS, this.approved = false, this.onlySettings = false, this.sound = (wanted: const [], refused: const [])});

  /// Letra pronta colada pela pessoa; vazia quando ela só descreveu a ideia.
  final String lyrics, instruction;
  final String? genre, voice;
  final int? durationS;

  /// Instrumentos, clima e andamento citados.
  final ({List<String> wanted, List<String> refused}) sound;

  /// "Pode gerar", "ficou ótimo".
  final bool approved;

  /// Pede só para trocar estilo, voz ou duração, sem mexer na letra.
  final bool onlySettings;
}

final _tagLine = RegExp(r'^\s*\[[^\]\n]{1,40}\]\s*$', multiLine: true);

/// O estilo citado primeiro. Com [named], só aceita o nome do estilo, e não palavras que apenas sugerem um.
String? detectGenre(String text, {bool named = false}) {
  final t = ' ${fold(text).replaceAll(RegExp(r'[^a-z0-9\- ]+'), ' ')} ';
  for (final list in [(Genre g) => g.words, if (!named) (Genre g) => g.hints]) {
    (int, int, String)? best;
    for (final g in genres) {
      for (final w in list(g)) {
        final i = t.indexOf(' $w ');
        if (i >= 0 && (best == null || i < best.$1 || (i == best.$1 && w.length > best.$2))) best = (i, w.length, g.name);
      }
    }
    if (best != null) return best.$3;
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
  final min = RegExp(r'\b(\d{1,2})(?:[:,.](\d{1,2}))?\s*(?:min|mins|minutos?)\b').firstMatch(t);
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

const _approve = ['sim', 'ok', 'okay', 'pode', 'gera', 'gerar', 'gere', 'pronto', 'perfeito', 'perfeita', 'bora', 'manda', 'isso', 'ficou', 'ficou bom', 'ficou boa', 'ficou otimo', 'ficou otima', 'ficou perfeito', 'ficou perfeita', 'ficou lindo', 'ficou linda', 'ficou show', 'gostei', 'adorei', 'amei', 'aprovado', 'aprovada', 'cria', 'criar', 'crie', 'faz', 'faca', 'ta bom', 'ta boa', 'esta bom', 'esta otimo', 'ta otimo', 'ta otima', 'muito bom', 'muito boa', 'beleza', 'certo', 'show', 'lindo', 'linda', 'maravilha', 'vai', 'fechado', 'combinado', 'e isso'];

/// Uma aprovação só tem estas palavras. Qualquer outra ("não", "mas", "mais", "ruim") quer dizer que há algo a mudar.
final _approveWords = {...'a o as os e essa esse esta isso ai agora ja entao por favor pfv pra para mim gente musica cancao som mesmo assim tudo muito demais mais_nada logo sim ok okay pode gerar gera gere fazer faz faca criar cria crie mandar manda ver bala bora vamos la ficou ta bom boa otimo otima perfeito perfeita lindo linda show top legal gostei adorei amei aprovado aprovada pronto certo beleza maravilha vai fechado combinado obrigado obrigada valeu'.split(' ')};

final _story = RegExp(r'\b(letra|verso|refrao|ponte|rima|engracad\w*|triste|alegre|emocion\w*|nome|palavra|frase|linha|tema|sobre|escrev\w*|historia|cont[ae]r?|diz|diga|dizer|fal[ae]r?|acrescent\w*|adicion\w*|ele|ela|eles|elas|personagem|titulo|comeco|final|acaba|termina|ruim|estrofe)\b');
final _edit = RegExp(r'\b(tir[ae]r?|inclu\w+|coloc\w+|poe|bota|bote)\b');
final _switch = RegExp(r'\b(estilo|ritmo|genero|versao|mud\w+|troc\w+|transform\w+|vir[ae]r?|pass[ae]|quero|prefiro|melhor|em|para|pra|num|um|uma|faz|faca|deix[ae]|como|tipo)\b');

Request understand(String text, {bool hasDraft = false}) {
  final parts = splitLyrics(text), ask = parts.lyrics.isEmpty ? text : parts.instruction;
  final plain = fold(ask).replaceAll(RegExp(r'[^a-z0-9 ]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim(), words = plain.split(' ');
  final talk = hasDraft && parts.lyrics.isEmpty, story = _story.hasMatch(plain), sound = soundsIn(ask);
  // Com uma música aberta, "ele foi ao baile" é parte da história: só troca o estilo quem fala de trocar, ou diz só o nome.
  final genre = !talk ? detectGenre(ask) : story && !RegExp(r'\b(estilo|ritmo|genero)\b').hasMatch(plain) ? null : words.length <= 3 || _switch.hasMatch(plain) ? detectGenre(ask, named: true) : null;
  final voice = detectVoice(ask), secs = detectDuration(ask), heard = sound.wanted.isNotEmpty || sound.refused.isNotEmpty;
  return Request(lyrics: parts.lyrics, instruction: ask, genre: genre, voice: voice, durationS: secs, sound: sound,
      approved: talk && words.length <= 7 && genre == null && voice == null && secs == null && !heard && words.every(_approveWords.contains) && _approve.any((a) => plain == a || plain.startsWith('$a ')),
      onlySettings: talk && words.length <= 12 && !story && (genre != null || voice != null || secs != null || heard) && (heard || !_edit.hasMatch(plain)));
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

const _longer = '\n\nEsta música é longa. Escreva as partes nesta ordem: [Verso 1], [Refrão], [Verso 2], [Refrão], [Ponte], [Refrão], [Verso 3] e [Refrão final], com quatro linhas em cada uma.';

String formatSong(Draft d) => 'Título: ${d.title}\nEstilo: ${d.genre}\nClima: ${d.mood}\nVoz: ${d.voice.toLowerCase()}\nLetra:\n${d.lyrics}';

/// [seconds]: duração pedida; músicas longas ganham mais partes.
List<Map<String, String>> composeMessages(String request, {Draft? current, int seconds = 0}) => [
      {'role': 'system', 'content': seconds >= 130 && (current == null || current.lyrics.isEmpty) ? '$lyricistPrompt$_longer' : lyricistPrompt},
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
    line = line.replaceAll(RegExp(r'[*_#`]+'), '').replaceAll(RegExp(r'^[>\s]+'), '').trim();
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
  return ((lines * 3.6 + 26) / 5).round().clamp(6, maxSeconds ~/ 5) * 5; // 26 s para a introdução, as passagens e o encerramento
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
  final g = genreOf(d.genre), sung = !d.instrumental, tempo = d.bpm ?? (g.bpm * soundTempo(d.sound)).round();
  final parts = parseSections(lyricsThatFit(d)).map((s) => '[${_sectionName(s.name)}]${s.text.isEmpty ? '' : '\n${s.text}'}').toList();
  // Numa música completa, pede introdução e encerramento: sem isso ela começa cantando e para de repente.
  if (d.edit == null && parts.isNotEmpty && !isPreview(d) && (d.durationS == 0 || d.durationS >= 60)) {
    if (!parts.first.startsWith('[Intro')) parts.insert(0, '[Intro]');
    if (!parts.last.startsWith('[Outro')) parts.add('[Outro]');
  }
  return {
    'synth_model': model,
    'caption': [g.tags, ...soundTags(d.sound), if (d.extra.isNotEmpty) d.extra, ?_moods[fold(d.mood)], voices[d.voice] ?? voices['Masculina']!, if (sung && g.vocals.isNotEmpty) g.vocals, if (d.voice == 'Dueto' && g.duet.isNotEmpty) g.duet, if (sung) 'Brazilian Portuguese vocals, clear vocals', 'polished production'].join(', '),
    'lyrics': d.instrumental ? '[Instrumental]' : parts.join('\n\n'),
    'bpm': tempo.clamp(40, 200), 'duration': durationOf(d), 'timesignature': d.time.isEmpty ? '4' : d.time, if (d.key.isNotEmpty) 'keyscale': d.key, 'vocal_language': 'pt', 'inference_steps': stepsOf(d, steps), 'seed': seed, 'output_format': format, 'mp3_bitrate': desktop ? 320 : 192,
    if (planner.isNotEmpty) ...{'lm_model': planner, 'use_cot_caption': false, 'lm_seed': seed},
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
