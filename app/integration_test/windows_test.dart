import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora_ai/ai/models.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/services/wave.dart';
import 'package:sonora_ai/main.dart' as app;
import 'package:sonora_ai/services/native.dart';
import 'package:sonora_ai/ui/panel_state.dart';

const shots = String.fromEnvironment('TELAS');

/// Percorre o aplicativo no Windows com tudo de verdade: janela, motores, modelos, áudio e arquivos.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('da primeira abertura à música salva', timeout: const Timeout(Duration(minutes: 100)), (t) async {
    final errors = <String>[], old = FlutterError.onError;
    FlutterError.onError = (d) {
      errors.add(d.exceptionAsString());
      old?.call(d);
    };
    void say(String s) => debugPrint('SONORA $s');
    await app.main();

    Future<void> wait([int ms = 900]) => t.pump(Duration(milliseconds: ms));
    String seen() => find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().take(70).join(' | ');
    Future<void> until(bool Function() done, String what, {int s = 60}) async {
      final end = DateTime.now().add(Duration(seconds: s));
      while (!done()) {
        if (DateTime.now().isAfter(end)) fail('Não aconteceu: $what\nNa tela: ${seen()}');
        await t.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> shot(String name) async {
      await wait(700);
      final view = binding.renderViews.first, layer = view.debugLayer! as OffsetLayer;
      final image = await layer.toImage(view.paintBounds), png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots\\$name.png')..createSync(recursive: true)..writeAsBytesSync(png!.buffer.asUint8List());
    }

    Future<void> tap(Finder f) async {
      await until(() => f.evaluate().isNotEmpty, '$f');
      await t.ensureVisible(f.first);
      await wait(400);
      await t.tap(f.first);
      await wait();
    }

    Future<void> key(String k) => tap(find.byKey(Key(k)));
    await until(() => find.byKey(const Key('baixar')).evaluate().isNotEmpty, 'primeira tela');
    final ref = ProviderScope.containerOf(t.element(find.byType(MaterialApp))), studio = ref.read(studioProvider.notifier), set = ref.read(settingsProvider.notifier);
    await until(() => studio.gpus != null, 'procura da placa de vídeo');
    say('aparelho: ${studio.device.cpu}, ${studio.device.ramMb} MB, ${studio.device.threads} núcleos, nível ${studio.device.level}; placas: ${studio.gpus!.map((g) => '${g.id} ${g.name} ${g.vramMb}').toList()}; dados em ${studio.paths.docs}');
    await shot('01-inicio');

    // Modelos menores que os recomendados, para o teste caber no tempo
    final clock = Stopwatch()..start();
    unawaited(studio.download([for (final m in ['ace-q4', 'gemma-e2b', 'lm-17b']) modelById(m)!]));
    await until(() => ref.read(studioProvider).got.values.any((n) => n > 40 << 20), 'download começar', s: 180);
    await shot('02-baixando');
    await key('entrar');
    await shot('03-conversa');
    await until(() => !ref.read(studioProvider).downloading, 'downloads', s: 2400);
    expect(ref.read(studioProvider).downloadError, isNull);
    say('modelos baixados e conferidos em ${clock.elapsed.inSeconds} s');

    Future<void> send(String text) async {
      await tap(find.byKey(const Key('mensagem')));
      await t.enterText(find.byKey(const Key('mensagem')), text);
      await wait(300);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await wait(600);
    }

    // Letra pela IA, enviada com Enter
    clock.reset();
    await send('Um funk engraçado sobre o Romildo, analista de TI, que saiu de férias');
    final id = ref.read(openProjectProvider)!;
    await until(() => ref.read(studioProvider).composing == null, 'letra', s: 600);
    var d = (await studio.db.project(id))!.draft;
    expect(d.lyrics, isNotEmpty, reason: seen());
    say('letra em ${clock.elapsed.inSeconds} s: ${d.title}');
    await shot('04-letra');
    // Mudanças seguidas, com o motor de letras ainda aberto: no Windows isto já falhou
    for (final ask in ['muda o refrão para falar da praia', 'deixa o primeiro verso mais engraçado']) {
      await send(ask);
      await until(() => ref.read(studioProvider).composing == null, 'mudança na letra', s: 600);
      final last = (await studio.db.messages(id)).last;
      expect(last.role, 'assistant', reason: last.content);
    }
    say('três letras seguidas sem erro');
    ref.read(panelProvider.notifier).show(1);
    await wait();
    await shot('05-painel-letra');
    await tap(find.text('Ajustes'));

    Future<Song> music(String what, Future<void> Function() go, {int s = 1800}) async {
      final before = (await studio.db.songs()).length, c = Stopwatch()..start();
      await go();
      await until(() => ref.read(studioProvider).generating != null, '$what começar');
      await until(() => ref.read(studioProvider).progress.fraction > 0.1 || !ref.read(studioProvider).busy, 'progresso', s: 600);
      if (before == 0) await shot('06-gerando');
      await until(() => !ref.read(studioProvider).busy, what, s: s);
      final task = (await studio.db.tasks()).first;
      expect(task.status, 'completed', reason: task.error);
      say('$what em ${c.elapsed.inSeconds} s');
      return (await studio.db.songs()).first;
    }

    // Prévia em MP3
    await studio.editDraft(id, {'duration_s': 20});
    await wait();
    final first = await music('prévia de 20 s no processador', () => key('gerar'));
    await until(() => find.byKey(Key('musica_${first.id}')).evaluate().isNotEmpty, 'cartão');
    await shot('07-pronta');

    // A onda vem do áudio desta música, decodificado pelo Windows
    final wave = await ref.read(waveProvider(first.file!).future);
    expect(wave, hasLength(wavePoints));
    say('onda ${wave!.map((v) => (v * 255).round()).join(',')}');

    // Tocar, salvar sem sobrescrever e mostrar na pasta
    await key('tocar');
    await wait(3000);
    final player = ref.read(playerProvider).player;
    expect(player.position.inMilliseconds, greaterThan(800), reason: 'o áudio precisa andar');
    expect((player.duration!.inMilliseconds - first.durationMs).abs(), lessThan(400), reason: 'a duração mostrada precisa ser a do arquivo');
    await shot('08-tocando');
    await ref.read(playerProvider).pause();
    final folder = '${studio.paths.cache}\\Canções';
    await set.set('save_dir', folder);
    await key('baixar_musica');
    await wait(1200);
    await studio.save(first);
    expect(Directory(folder).listSync().length, 2);
    for (final f in Directory(folder).listSync().whereType<File>()) {
      f.copySync('$shots\\musica-${f.path.contains('(2)') ? 2 : 1}.mp3');
    }

    // Cancelar encerra o motor
    unawaited(studio.generate(id, (await studio.db.project(id))!.draft));
    await until(() => ref.read(studioProvider).generating != null && ref.read(studioProvider).progress.fraction > 0.05, 'nova geração', s: 300);
    await key('cancelar');
    await until(() => !ref.read(studioProvider).busy, 'cancelamento', s: 20);
    expect((await Process.run('tasklist', [])).stdout.toString(), isNot(contains('ace-synth')));

    // Todas as partes, nos dois temas
    for (final (section, name) in [(Section.songs, '10-musicas'), (Section.models, '11-modelos'), (Section.settings, '12-configuracoes')]) {
      await key('ir_${section.name}');
      await shot(name);
    }
    await t.drag(find.byKey(const Key('configuracoes')), const Offset(0, -700));
    await shot('13-configuracoes-2');
    await set.set('theme', 'dark');
    ref.read(sectionProvider.notifier).open(Section.chat);
    await shot('14-conversa-escura');
    await key('ir_songs');
    await shot('15-musicas-escura');

    // Arranjador, WAV e duas versões; depois trecho e estilo sobre o áudio original
    await set.set('format', 'wav24');
    await set.set('planner', '1');
    final planned = await music('prévia com arranjador, em WAV', () async => unawaited(studio.generate(id, (await studio.db.project(id))!.draft)));
    expect(planned.file, endsWith('.wav'));
    await player.setVolume(0);
    await studio.play(planned);
    await wait(2500);
    expect(player.position.inMilliseconds, greaterThan(500), reason: 'WAV também toca');
    await ref.read(playerProvider).pause();
    await set.set('format', 'mp3');
    final remade = await music('trecho refeito', () async => studio.alter(first, {'task': 'repaint', 'start': 5, 'end': 12}));
    final styled = await music('estilo trocado', () async => studio.alter(first, {'task': 'cover-nofsq', 'strength': 0.5}, changes: {'genre': 'Forró', 'voice': 'Feminina', 'bpm': null}));
    File(studio.paths.audio(remade.file!)).copySync('$shots\\musica-trecho.mp3');
    File(studio.paths.audio(styled.file!)).copySync('$shots\\musica-estilo.mp3');
    File(studio.paths.audio(planned.file!)).copySync('$shots\\musica-arranjador.wav');

    // Janela do sistema responde
    expect(await Native.downloads(), contains('Downloads'));
    await Native.working('a', 'b', 40);
    await Native.finished('Teste', 'Aviso');
    await Native.idle();
    await studio.lyrics.stop();
    say('TUDO CERTO');
    FlutterError.onError = old;
    expect(errors, isEmpty);
  });
}
