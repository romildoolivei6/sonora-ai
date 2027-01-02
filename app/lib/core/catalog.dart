/// Estilos em português, com a descrição em inglês que o motor de música entende
/// e as palavras que identificam o estilo em uma conversa.
class Genre {
  const Genre(this.name, this.tags, this.words, {this.bpm = 120, this.hints = const [], this.vocals = '', this.duet = ''});
  final String name, tags;

  /// Nomes do estilo.
  final List<String> words;

  /// Palavras que só sugerem o estilo ("igreja", "baile"): valem quando nenhum nome aparece.
  final List<String> hints;

  /// Descrições de voz do estilo: a primeira para qualquer música cantada, a segunda só para dueto.
  final String vocals, duet;
  final int bpm;
}

const genres = [
  Genre('Funk', 'Brazilian funk, baile funk, tamborzão beat, heavy bass, party', ['funk', 'batidao', 'mandelao'], hints: ['baile'], bpm: 130),
  Genre('Sertanejo universitário', 'sertanejo universitário, modern Brazilian country pop, acoustic guitar, accordion, catchy chorus', ['sertanejo universitario', 'universitario', 'sofrencia'], bpm: 128),
  Genre('Arrocha', 'Brazilian arrocha, romantic brega, keyboard, saxophone, slow sensual groove', ['arrocha', 'brega'], bpm: 76),
  Genre('Sertanejo', 'Brazilian sertanejo, viola caipira, acoustic guitar, heartfelt', ['sertanejo', 'sertaneja', 'moda de viola', 'modao'], hints: ['caipira', 'viola'], duet: 'heartfelt duet harmonies', bpm: 92),
  Genre('Piseiro', 'Brazilian piseiro, electronic forró, keyboard lead, danceable', ['piseiro', 'pisadinha'], bpm: 150),
  Genre('Forró', 'Brazilian forró, accordion, zabumba, triangle, festive', ['forro', 'baiao', 'xote'], hints: ['sao joao', 'junina', 'sanfona'], bpm: 110),
  Genre('Pagode', 'Brazilian pagode, cavaquinho, pandeiro, tantan, warm', ['pagode'], vocals: 'warm group vocals', bpm: 96),
  Genre('Samba', 'Brazilian samba, surdo, cavaquinho, tamborim, cuíca, lively', ['samba', 'marchinha'], hints: ['carnaval'], bpm: 104),
  Genre('Axé', 'Brazilian axé music, percussion, electric guitar, carnival energy', ['axe', 'micareta'], bpm: 140),
  Genre('Gospel', 'contemporary gospel, worship, piano, warm pads, uplifting', ['gospel', 'louvor', 'adoracao', 'hino'], hints: ['igreja', 'evangelica'], vocals: 'uplifting choir', bpm: 74),
  Genre('MPB', 'Brazilian MPB, nylon guitar, soft percussion, intimate', ['mpb', 'bossa', 'bossa nova'], bpm: 90),
  Genre('Pop', 'modern pop, catchy hook, synths, punchy drums', ['pop'], bpm: 116),
  Genre('Rock', 'rock, electric guitars, driving drums, energetic', ['rock', 'punk'], hints: ['guitarra'], bpm: 138),
  Genre('Metal', 'heavy metal, distorted electric guitars, double bass drums, powerful', ['heavy metal', 'metal'], bpm: 150),
  Genre('Blues', 'blues, electric guitar, shuffle groove, harmonica, soulful', ['blues'], bpm: 84),
  Genre('Rap', 'rap, boom bap, hip-hop drums, rhythmic flow', ['rap', 'hip hop', 'hip-hop', 'boom bap'], bpm: 90),
  Genre('Trap', 'trap, 808 bass, hi-hat rolls, dark synths', ['trap', 'drill'], bpm: 142),
  Genre('Eletrônica', 'electronic dance music, four on the floor, synth drops', ['eletronica', 'edm', 'house', 'techno'], hints: ['dance'], bpm: 126),
  Genre('Reggae', 'reggae, offbeat guitar skank, deep bass, laid-back', ['reggae'], bpm: 80),
  Genre('Reggaeton', 'reggaeton, dembow rhythm, latin pop, deep bass, danceable', ['reggaeton', 'regueton'], bpm: 94),
  Genre('Infantil', "children's song, playful, ukulele, glockenspiel, claps, cheerful", ['infantil'], hints: ['crianca', 'criancas', 'ninar', 'bebe'], bpm: 112),
  Genre('Lo-fi', 'lo-fi hip hop, warm vinyl texture, mellow keys', ['lofi', 'lo-fi', 'lo fi'], bpm: 78),
  Genre('Jazz', 'jazz, upright bass, brushed drums, saxophone', ['jazz'], bpm: 110),
  Genre('Clássica', 'orchestral classical music, strings, piano', ['classica', 'sinfonica', 'opera'], hints: ['orquestra'], bpm: 84),
];
const defaultGenre = 'Pop';

const voices = {
  'Masculina': 'male vocals', 'Feminina': 'female vocals', 'Dueto': 'male and female duet vocals', 'Sem voz': 'instrumental, no vocals',
};
const noVoice = 'Sem voz';

Genre genreOf(String name) => genres.firstWhere((g) => g.name == name, orElse: () => Genre(name.isEmpty ? defaultGenre : name, name.isEmpty ? 'modern pop' : name, const []));
