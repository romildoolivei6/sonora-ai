import 'package:material_ui/material_ui.dart';

const genres = [
  'Funk brasileiro', 'Sertanejo', 'Sertanejo universitário', 'Gospel', 'Pop', 'Rock', 'Rap', 'Trap', 'Hip-hop', 'Eletrônica', 'Forró',
  'Piseiro', 'Pagode', 'Samba', 'Reggae', 'Jazz', 'Blues', 'Música clássica', 'Lo-fi', 'Música cinematográfica', 'Instrumental',
];
const popularGenres = ['Funk brasileiro', 'Sertanejo universitário', 'Piseiro', 'Pagode', 'Gospel', 'Trap', 'Pop', 'Lo-fi'];
const moods = ['Alegre', 'Engraçado', 'Romântico', 'Emocionante', 'Triste', 'Animado', 'Calmo', 'Motivador', 'Nostálgico', 'Sombrio', 'Épico'];
const noVocals = 'Sem vocais';
const vocalOptions = ['Voz masculina', 'Voz feminina', 'Dueto', 'Coral', 'Voz suave', 'Voz intensa', 'Voz grave', 'Voz aguda', 'Rap', noVocals];
const instrumentOptions = [
  'Violão', 'Guitarra', 'Piano', 'Teclado', 'Bateria', 'Baixo', 'Percussão', 'Sintetizadores', 'Saxofone', 'Violino', 'Instrumentos eletrônicos',
];
const languages = {
  'pt': 'Português', 'en': 'Inglês', 'es': 'Espanhol', 'it': 'Italiano', 'fr': 'Francês', 'de': 'Alemão', 'ja': 'Japonês', 'ko': 'Coreano',
};
const levels = ['Baixa', 'Média', 'Alta'];
const sectionNames = ['Introdução', 'Verso', 'Pré-refrão', 'Refrão', 'Ponte', 'Solo', 'Encerramento'];

/// Tons no formato aceito pelos motores, com o nome em português.
final musicalKeys = {
  for (final (en, pt) in [
    ('C', 'Dó'), ('C#', 'Dó#'), ('D', 'Ré'), ('Eb', 'Mi♭'), ('E', 'Mi'), ('F', 'Fá'), ('F#', 'Fá#'), ('G', 'Sol'), ('Ab', 'Lá♭'), ('A', 'Lá'),
    ('Bb', 'Si♭'), ('B', 'Si'),
  ]) ...{'$en major': '$pt maior', '$en minor': '$pt menor'},
};
const timeSignatures = {2: '2/4', 3: '3/4', 4: '4/4', 6: '6/8'};

const accentColors = {
  'Violeta': Color(0xFF8B5CF6),
  'Ciano': Color(0xFF0EA5C4),
  'Magenta': Color(0xFFDB4C9A),
  'Âmbar': Color(0xFFD98A1F),
  'Verde': Color(0xFF1FA971),
  'Azul': Color(0xFF4F7BF0),
};
