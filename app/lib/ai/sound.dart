import '../core/util.dart';

/// O som que a pessoa descreve ("com sanfona, lenta"): palavras em português e o que o motor de música entende.
/// O terceiro valor muda o andamento do estilo.
const _sounds = <(String, String, double)>[
  ('violão', 'acoustic guitar', 1), ('violões', 'acoustic guitars', 1), ('viola caipira', 'viola caipira', 1), ('guitarra', 'electric guitar', 1), ('guitarras', 'electric guitars', 1), ('guitarra distorcida', 'distorted electric guitar', 1),
  ('sanfona', 'accordion', 1), ('acordeão', 'accordion', 1), ('acordeon', 'accordion', 1), ('gaita', 'harmonica', 1), ('piano', 'piano', 1), ('teclado', 'keyboard', 1), ('teclados', 'keyboards', 1), ('órgão', 'organ', 1), ('sintetizador', 'synthesizer', 1), ('sintetizadores', 'synthesizers', 1),
  ('violino', 'violin', 1), ('violinos', 'violins', 1), ('violoncelo', 'cello', 1), ('cello', 'cello', 1), ('cordas', 'strings', 1), ('orquestra', 'orchestra', 1), ('harpa', 'harp', 1), ('flauta', 'flute', 1), ('flautas', 'flutes', 1),
  ('saxofone', 'saxophone', 1), ('sax', 'saxophone', 1), ('trompete', 'trumpet', 1), ('trompetes', 'trumpets', 1), ('trombone', 'trombone', 1), ('metais', 'brass section', 1),
  ('bateria', 'live drums', 1), ('percussão', 'percussion', 1), ('tambores', 'big drums', 1), ('tambor', 'hand drums', 1), ('atabaque', 'atabaque drums', 1), ('pandeiro', 'pandeiro', 1), ('cavaquinho', 'cavaquinho', 1), ('cuíca', 'cuíca', 1), ('surdo', 'surdo drum', 1), ('zabumba', 'zabumba', 1), ('triângulo', 'triangle', 1), ('berimbau', 'berimbau', 1), ('palmas', 'hand claps', 1), ('assobio', 'whistling', 1),
  ('contrabaixo', 'upright bass', 1), ('baixo marcante', 'prominent bass', 1), ('grave forte', 'heavy bass', 1), ('graves fortes', 'heavy bass', 1), ('ukulele', 'ukulele', 1), ('bandolim', 'mandolin', 1), ('banjo', 'banjo', 1), ('caixinha de música', 'music box', 1), ('coral', 'choir', 1), ('batida eletrônica', 'electronic beat', 1),
  ('lenta', 'slow tempo', 0.8), ('lento', 'slow tempo', 0.8), ('devagar', 'slow tempo', 0.8), ('rápida', 'fast tempo', 1.18), ('rápido', 'fast tempo', 1.18), ('acelerada', 'fast tempo', 1.18), ('acelerado', 'fast tempo', 1.18), ('agitada', 'energetic, fast tempo', 1.12), ('agitado', 'energetic, fast tempo', 1.12),
  ('calma', 'calm, relaxing', 0.9), ('calmo', 'calm, relaxing', 0.9), ('tranquila', 'calm, relaxing', 0.9), ('tranquilo', 'calm, relaxing', 0.9), ('relaxante', 'relaxing, soothing', 0.85), ('para dormir', 'lullaby, soothing, soft', 0.75), ('pra dormir', 'lullaby, soothing, soft', 0.75), ('suave', 'soft, gentle', 1), ('delicada', 'delicate, gentle', 1), ('delicado', 'delicate, gentle', 1),
  ('animada', 'upbeat, energetic', 1), ('animado', 'upbeat, energetic', 1), ('dançante', 'danceable, groovy', 1), ('épica', 'epic, cinematic', 1), ('épico', 'epic, cinematic', 1), ('cinematográfica', 'cinematic', 1), ('sombria', 'dark, moody', 1), ('sombrio', 'dark, moody', 1), ('misteriosa', 'mysterious', 1), ('pesada', 'heavy, aggressive', 1), ('pesado', 'heavy, aggressive', 1), ('romântica', 'romantic', 1), ('romântico', 'romantic', 1), ('melancólica', 'melancholic', 1), ('melancólico', 'melancholic', 1), ('nostálgica', 'nostalgic', 1), ('psicodélica', 'psychedelic', 1), ('minimalista', 'minimal arrangement', 1),
  ('voz e violão', 'voice and acoustic guitar only, intimate', 1), ('acústica', 'acoustic, unplugged', 1), ('acústico', 'acoustic, unplugged', 1), ('ao vivo', 'live performance feel', 1), ('anos 60', '1960s style', 1), ('anos 70', '1970s style', 1), ('anos 80', '1980s style, retro synths', 1), ('anos 90', '1990s style', 1), ('anos 2000', '2000s style', 1),
];

String _plain(String s) => ' ${fold(s).replaceAll(RegExp(r'[^a-z0-9 ]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()} ';
final _bySize = [for (final s in _sounds) (_plain(s.$1).trim(), s)]..sort((a, b) => b.$1.length - a.$1.length);

/// Instrumentos, clima e andamento citados no texto, na ordem em que aparecem. [refused]: os que a pessoa pediu para tirar.
({List<String> wanted, List<String> refused}) soundsIn(String text) {
  var t = _plain(text);
  final found = <(int, String, bool)>[];
  for (final (key, s) in _bySize) {
    for (var i = t.indexOf(' $key '); i >= 0; i = t.indexOf(' $key ')) {
      final before = t.substring(0, i + 1).trimRight();
      found.add((i, s.$1, RegExp(r'(\bsem|\btir[ae]r?|\bremov[ae]r?|\bmenos|\bnao quero)( (o|a|os|as|um|uma|esse|essa))?$').hasMatch(before)));
      t = t.replaceRange(i + 1, i + 1 + key.length, '#' * key.length); // "guitarra distorcida" não conta de novo como "guitarra"
    }
  }
  found.sort((a, b) => a.$1 - b.$1);
  return (wanted: {for (final f in found) if (!f.$3) f.$2}.toList(), refused: {for (final f in found) if (f.$3) f.$2}.toList());
}

List<String> soundList(String sound) => sound.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();

/// Junta o som já escolhido com o que a pessoa acabou de pedir. Um andamento novo substitui o anterior.
String mergeSound(String now, ({List<String> wanted, List<String> refused}) ask) {
  bool tempo(String s) => _find(s)?.$3 != null && _find(s)!.$3 != 1;
  final paced = ask.wanted.any(tempo), gone = {for (final r in ask.refused) _find(r)?.$2};
  return <String>{for (final s in soundList(now)) if (!gone.contains(_find(s)?.$2) && !(paced && tempo(s))) s, ...ask.wanted}.take(8).join(', ');
}

(String, String, double)? _find(String s) => _bySize.where((x) => x.$1 == _plain(s).trim()).firstOrNull?.$2;

/// Em inglês, para o motor. O que não está na lista vai como a pessoa escreveu.
List<String> soundTags(String sound) => [for (final s in soundList(sound)) _find(s)?.$2 ?? s];
double soundTempo(String sound) => soundList(sound).fold(1.0, (v, s) => v * (_find(s)?.$3 ?? 1)).clamp(0.7, 1.3).toDouble();
