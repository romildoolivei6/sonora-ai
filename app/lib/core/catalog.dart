/// Estilos em português, com a descrição em inglês que o motor de música entende
/// e as palavras que identificam o estilo em uma conversa.
class Genre {
  const Genre(this.name, this.tags, this.words, {this.bpm = 120});
  final String name, tags;
  final List<String> words;
  final int bpm;
}

const genres = [
  Genre('Funk', 'Brazilian funk, baile funk, tamborzão beat, heavy bass, party', ['funk', 'baile', 'batidao', 'mandelao'], bpm: 130),
  Genre('Sertanejo universitário', 'sertanejo universitário, modern Brazilian country pop, acoustic guitar, accordion, catchy chorus', ['sertanejo universitario', 'universitario', 'arrocha', 'sofrencia'], bpm: 128),
  Genre('Sertanejo', 'Brazilian sertanejo, viola caipira, acoustic guitar, heartfelt duet harmonies', ['sertanejo', 'sertaneja', 'moda de viola', 'modao', 'caipira', 'viola'], bpm: 92),
  Genre('Piseiro', 'Brazilian piseiro, electronic forró, keyboard lead, danceable', ['piseiro', 'pisadinha'], bpm: 150),
  Genre('Forró', 'Brazilian forró, accordion, zabumba, triangle, festive', ['forro', 'baiao', 'xote', 'sao joao', 'junina', 'sanfona'], bpm: 110),
  Genre('Pagode', 'Brazilian pagode, cavaquinho, pandeiro, tantan, warm group vocals', ['pagode'], bpm: 96),
  Genre('Samba', 'Brazilian samba, surdo, cavaquinho, tamborim, cuíca, lively', ['samba', 'marchinha', 'carnaval'], bpm: 104),
  Genre('Axé', 'Brazilian axé music, percussion, electric guitar, carnival energy', ['axe', 'micareta'], bpm: 140),
  Genre('Gospel', 'contemporary gospel, worship, piano, warm pads, uplifting choir', ['gospel', 'louvor', 'adoracao', 'igreja', 'hino', 'evangelica'], bpm: 74),
  Genre('MPB', 'Brazilian MPB, nylon guitar, soft percussion, intimate', ['mpb', 'bossa', 'bossa nova'], bpm: 90),
  Genre('Pop', 'modern pop, catchy hook, synths, punchy drums', ['pop'], bpm: 116),
  Genre('Rock', 'rock, electric guitars, driving drums, energetic', ['rock', 'metal', 'punk', 'guitarra'], bpm: 138),
  Genre('Rap', 'rap, boom bap, hip-hop drums, rhythmic flow', ['rap', 'hip hop', 'hip-hop', 'boom bap'], bpm: 90),
  Genre('Trap', 'trap, 808 bass, hi-hat rolls, dark synths', ['trap', 'drill'], bpm: 142),
  Genre('Eletrônica', 'electronic dance music, four on the floor, synth drops', ['eletronica', 'edm', 'house', 'techno', 'dance'], bpm: 126),
  Genre('Reggae', 'reggae, offbeat guitar skank, deep bass, laid-back', ['reggae', 'reggaeton'], bpm: 80),
  Genre('Infantil', "children's song, playful, ukulele, glockenspiel, claps, cheerful", ['infantil', 'crianca', 'criancas', 'ninar', 'bebe'], bpm: 112),
  Genre('Lo-fi', 'lo-fi hip hop, warm vinyl texture, mellow keys', ['lofi', 'lo-fi', 'lo fi'], bpm: 78),
  Genre('Jazz', 'jazz, upright bass, brushed drums, saxophone', ['jazz', 'blues'], bpm: 110),
  Genre('Clássica', 'orchestral classical music, strings, piano', ['classica', 'orquestra', 'sinfonica', 'opera'], bpm: 84),
];
const defaultGenre = 'Pop';

const voices = {
  'Masculina': 'male vocals', 'Feminina': 'female vocals', 'Dueto': 'male and female duet vocals', 'Sem voz': 'instrumental, no vocals',
};
const noVoice = 'Sem voz';

Genre genreOf(String name) => genres.firstWhere((g) => g.name == name, orElse: () => Genre(name.isEmpty ? defaultGenre : name, name.isEmpty ? 'modern pop' : name, const []));
