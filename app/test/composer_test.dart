import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonora_ai/ai/composer.dart';
import 'package:sonora_ai/ai/engines.dart';
import 'package:sonora_ai/ai/models.dart';
import 'package:sonora_ai/core/util.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/services/id3.dart';

import 'helpers.dart';

void main() {
  test('reconhece ideia, letra pronta e pedido junto da letra', () {
    final idea = understand('Um funk engraçado sobre um analista de TI que saiu de férias');
    expect((idea.lyrics, idea.genre, idea.approved), ('', 'Funk', false));
    final only = understand(lyrics);
    expect(only.lyrics, lyrics);
    final both = understand('Faz um sertanejo com voz feminina com essa letra:\n$lyrics');
    expect((both.lyrics, both.genre, both.voice), (lyrics, 'Sertanejo', 'Feminina'));
    const plain = 'Acordei pensando em você\nO café esfriou na mesa\nA saudade veio me ver\nE trouxe a tua beleza\nVolta pra casa, amor\nQue a noite é longa demais';
    expect(understand(plain).lyrics, plain);
    expect(understand('faz um rock com essa letra\n\n$plain').lyrics, plain);
    expect(understand('Quero uma música para minha mãe.\nEla se chama Rosa.\nGosta de flores e de café.').lyrics, '');
  });

  test('aprovação e ajustes só valem com uma música na conversa', () {
    for (final t in ['pode gerar', 'Sim!', 'ficou ótimo', 'gera aí']) {
      expect(understand(t, hasDraft: true).approved, isTrue, reason: t);
      expect(understand(t).approved, isFalse, reason: t);
    }
    expect(understand('sim, mas muda o refrão', hasDraft: true).approved, isFalse);
    final s = understand('troca para pagode com voz feminina, 2 minutos', hasDraft: true);
    expect((s.onlySettings, s.genre, s.voice, s.durationS), (true, 'Pagode', 'Feminina', 120));
    expect(understand('deixa o refrão mais sertanejo e coloca o nome da Ana', hasDraft: true).onlySettings, isFalse);
  });

  test('duração e voz em linguagem comum', () {
    expect(detectDuration('uma de 1:30 min'), 90);
    expect(detectDuration('com 45 segundos'), 45);
    expect(detectDuration('ela faz 5 anos'), isNull);
    expect(detectVoice('só instrumental'), 'Sem voz');
    expect(detectVoice('com uma cantora'), 'Feminina');
  });

  test('lê a resposta do modelo, mesmo com Markdown', () {
    final d = parseSong('**Título:** "Férias do TI"\n**Estilo:** Funk\n**Clima:** Engraçado, leve\n**Voz:** feminina\n\n**Letra:**\n**Verso 1**\nlinha um\nlinha dois\n\n**Refrão**\nlinha três\nlinha quatro\n', const Draft())!;
    expect((d.title, d.genre, d.mood, d.voice), ('Férias do TI', 'Funk', 'Engraçado', 'Feminina'));
    expect(d.lyrics, '[Verso 1]\nlinha um\nlinha dois\n\n[Refrão]\nlinha três\nlinha quatro');
    expect(parseSong('Desculpe, não posso ajudar.', const Draft()), isNull);
    expect(parseSong(written, const Draft(genre: 'Samba', voice: 'Dueto'))!.genre, 'Samba', reason: 'a escolha da pessoa vale mais');
  });

  test('pedido ao motor: partes em inglês, letra em português e prévia que não atropela', () {
    final r = engineRequest(draft.withFields({'duration_s': 30}), model: 'm.gguf', seed: 7);
    expect(r['lyrics'], startsWith('[Verse 1]\nO chamado tocou'));
    expect(r['lyrics'], contains('[Chorus]\nReinicia aí'));
    expect(r['caption'], allOf(contains('baile funk'), contains('playful'), contains('male vocals')));
    expect((r['duration'], r['bpm'], r['vocal_language']), (30, 130, 'pt'));
    final long = draft.withFields({'duration_s': 30, 'lyrics': List.filled(4, lyrics).join('\n\n')});
    expect(isPreview(long), isTrue);
    expect(sungCount(lyricsThatFit(long)), lessThanOrEqualTo(8));
    expect(isPreview(long.withFields({'duration_s': 0})), isFalse, reason: 'na duração automática cabe tudo');
    expect(engineRequest(draft.withFields({'voice': 'Sem voz'}), model: 'm', seed: 1)['lyrics'], '[Instrumental]');
  });

  test('não imita vozes', () {
    expect(asksToImitate('faça com a voz do Roberto'), isTrue);
    expect(asksToImitate('clone a minha voz'), isTrue);
    expect(asksToImitate('com a voz de mulher'), isFalse);
    expect(asksToImitate('uma música sobre a voz do coração da cidade'), isFalse);
  });

  test('andamento vem das mensagens do motor e nunca volta', () {
    final r = ProgressReader(30), seen = <double>[];
    for (final l in ['[TextEncoder] x', '[DiT] Step 1/8 t=1', '[DiT] Step 8/8 t=0', '[VAE] Loaded: 5', '[VAE] Tile 1/3', '[VAE] Tile 3/3']) {
      seen.add(r.read(l)!.fraction);
    }
    expect(seen, orderedEquals([...seen]..sort()));
    final planned = ProgressReader(30, planned: true);
    expect(planned.read('[LM-Phase2] Step 50, 1 active, 75 total codes, 9.0 tok/s')!.fraction, closeTo(0.155, 0.01));
    expect(planned.read('[DiT] Step 1/8 t=1')!.fraction, greaterThan(0.3));
    expect(r.read('qualquer outra coisa'), isNull);
    expect(explainExit(-9, const []), contains('memória'));
  });

  test('escolhe o modelo pelo celular', () {
    String? music(int ram, [int level = 1]) => device(ramMb: ram, level: level).best(ModelKind.music)?.id;
    String? words(int ram) => device(ramMb: ram).best(ModelKind.lyrics)?.id;
    expect(music(1900), isNull);
    expect(music(3700), 'ace-q4');
    expect(music(5600), 'ace-q4');
    expect(music(7600), 'ace-q4');
    expect(music(11500), 'ace-q8');
    expect(music(7600, 0), isNull);
    expect((words(3700), words(5600), words(7600)), ('qwen-2b', 'gemma-e2b', 'gemma-e2b'));
    final d = Device.fromMap({'name': 'X', 'ramMb': 7600, 'freeMb': 1, 'features': 'fp asimd asimdhp asimddp i8mm', 'abi': 'arm64-v8a', 'fast': 4, 'libDir': ''});
    expect((d.level, d.ramGb), (2, 8));
    expect(Device.fromMap({'name': 'X', 'ramMb': 1, 'freeMb': 1, 'features': 'fp asimd', 'abi': 'arm64-v8a', 'fast': 4, 'libDir': ''}).level, 0);
  });

  test('etiquetas do MP3 levam título e letra', () {
    final b = withTags([1, 2, 3], title: 'Férias', genre: 'Funk', lyrics: lyrics, coverPng: [9]);
    expect(ascii.decode(b.sublist(0, 3)), 'ID3');
    final size = b[6] << 21 | b[7] << 14 | b[8] << 7 | b[9];
    expect(b.sublist(10 + size), [1, 2, 3]);
  });

  test('utilidades', () {
    expect(safeFileName('Férias: do/TI?', 'mp3'), 'Férias doTI.mp3');
    expect(compareVersions('2.0.1', '2.0.0'), greaterThan(0));
    expect(formatDuration(184000), '3:04');
  });
}

int sungCount(String l) => l.split('\n').where((x) => x.trim().isNotEmpty && !x.startsWith('[')).length;
