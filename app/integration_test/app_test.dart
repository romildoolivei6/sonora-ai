import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/services/wave.dart';
import 'package:sonora_ai/main.dart' as app;
import 'package:sonora_ai/services/native.dart';

/// Percorre o aplicativo no Android com tudo de verdade: baixa os modelos, escreve a letra e cria a música no próprio aparelho.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('da primeira abertura à música baixada', timeout: const Timeout(Duration(minutes: 75)), (t) async {
    final errors = <String>[], old = FlutterError.onError;
    FlutterError.onError = (d) {
      errors.add(d.exceptionAsString());
      old?.call(d);
    };
    debugPrint('SONORA_INICIO');
    await app.main();
    await binding.convertFlutterSurfaceToImage();

    Future<void> wait([int ms = 900]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    String seen() => find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().take(60).join(' | ');
    Future<void> until(bool Function() done, String what, {int s = 30}) async {
      final end = DateTime.now().add(Duration(seconds: s));
      while (!done()) {
        if (DateTime.now().isAfter(end)) fail('Não aconteceu: $what\nNa tela: ${seen()}');
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> tap(String key) async {
      final f = find.byKey(Key(key));
      await until(() => f.evaluate().isNotEmpty, key);
      await t.ensureVisible(f.first);
      await wait(400);
      await t.tap(f.first);
      await wait();
    }

    Future<void> shot(String name) async {
      await wait(600);
      await binding.takeScreenshot(name);
    }

    Future<void> say(String text) async {
      await tap('mensagem');
      await t.enterText(find.byKey(const Key('mensagem')), text);
      await wait(300);
      await tap('enviar');
    }

    // Primeira abertura: aparelho lido, modelo escolhido, download com pausa e retomada
    await until(() => find.byKey(const Key('baixar')).evaluate().isNotEmpty, 'tela inicial');
    await shot('01-inicio');
    final ref = ProviderScope.containerOf(t.element(find.byType(MaterialApp))), studio = ref.read(studioProvider.notifier), d = studio.device;
    debugPrint('SONORA_DADO aparelho: ${d.name}, ${d.ramMb} MB, ${d.threads} núcleos, nível ${d.level}');
    final clock = Stopwatch()..start();
    await tap('baixar');
    await wait(1200);
    if (find.text('Baixar assim mesmo').evaluate().isNotEmpty) await t.tap(find.text('Baixar assim mesmo')); // emulador com rede medida
    await until(() => ref.read(studioProvider).got.values.any((n) => n > 60 << 20), 'download começar', s: 180);
    await shot('02-baixando');
    await t.tap(find.text('Pausar'));
    await until(() => !ref.read(studioProvider).downloading, 'pausa');
    expect(studio.paths.models.listSync().any((f) => f.path.endsWith('.parcial')), isTrue);
    await tap('continuar');
    await wait(1200);
    if (find.text('Baixar assim mesmo').evaluate().isNotEmpty) await t.tap(find.text('Baixar assim mesmo'));
    await wait();
    await tap('entrar');
    await shot('03-conversa-vazia');
    await until(() => !ref.read(studioProvider).downloading, 'download terminar', s: 2400);
    expect(ref.read(studioProvider).downloadError, isNull);
    debugPrint('SONORA_DADO modelos baixados e conferidos em ${clock.elapsed.inSeconds} s');

    // Daqui em diante, modo avião: tudo precisa acontecer dentro do aparelho
    debugPrint('SONORA_SEM_REDE');
    await wait(6000);
    await expectLater(HttpClient().getUrl(Uri.parse('https://huggingface.co')).then((r) => r.close()), throwsA(isA<IOException>()), reason: 'a rede deveria estar desligada');

    clock.reset();
    await say('Um funk engraçado sobre o Romildo, analista de TI, que saiu de férias');
    await until(() => ref.read(studioProvider).partial.split('\n').length > 7, 'letra aparecendo', s: 300);
    await shot('04-escrevendo');
    await until(() => ref.read(studioProvider).composing == null, 'letra pronta', s: 300);
    final id = ref.read(openProjectProvider)!;
    var p = (await studio.db.project(id))!;
    expect(p.draft.lyrics, isNotEmpty, reason: seen());
    debugPrint('SONORA_DADO letra em ${clock.elapsed.inSeconds} s: ${p.draft.title}');
    await shot('05-letra');

    // Prévia de 30 s, pelo cartão
    await tap('duracao');
    await shot('06-duracao');
    await t.tap(find.text('Prévia de 30 s'));
    await wait();
    p = (await studio.db.project(id))!;
    expect(p.draft.durationS, 30);
    debugPrint('SONORA_DADO previsão ${studio.estimateSeconds(p.draft)} s');
    await tap('gerar');
    clock.reset();
    await until(() => ref.read(studioProvider).progress.fraction > 0.1 || ref.read(studioProvider).generating == null, 'progresso', s: 600);
    await shot('07-gerando');

    // Fora da tela: o script aperta o botão de início, confere o aviso e espera a música ficar pronta
    final life = WidgetsBinding.instance;
    debugPrint('SONORA_FUNDO');
    while (life.lifecycleState == AppLifecycleState.resumed && clock.elapsed.inMinutes < 30) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    while (life.lifecycleState != AppLifecycleState.resumed && clock.elapsed.inMinutes < 45) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await until(() => ref.read(studioProvider).generating == null, 'música pronta', s: 1500);
    final task = (await studio.db.tasks()).first;
    expect(task.status, 'completed', reason: task.error);
    final song = (await studio.db.songs()).first;
    debugPrint('SONORA_DADO velocidade ${ref.read(settingsProvider)['speed']}');
    await until(() => find.byKey(Key('musica_${song.id}')).evaluate().isNotEmpty, 'cartão da música');
    await shot('08-pronta');

    // A onda vem do áudio desta música, decodificado pelo sistema
    final wave = await ref.read(waveProvider(song.file!).future);
    expect(wave, hasLength(wavePoints));
    debugPrint('SONORA_DADO onda ${wave!.map((v) => (v * 255).round()).join(',')}');

    // Ouvir, baixar e compartilhar pelo cartão
    await tap('tocar');
    await wait(2500);
    final player = ref.read(playerProvider).player;
    expect(player.position.inMilliseconds, greaterThan(500), reason: 'o áudio precisa andar');
    expect((player.duration!.inMilliseconds - song.durationMs).abs(), lessThan(400), reason: 'a duração mostrada precisa ser a do arquivo');
    await shot('09-tocando');
    await tap('tocar');
    expect(player.playing, isFalse);
    await tap('baixar_musica');
    await wait(1500);
    await shot('10-baixada');
    debugPrint('SONORA_COMPARTILHAR');
    await tap('compartilhar');
    await until(() => life.lifecycleState != AppLifecycleState.resumed, 'menu de compartilhar abrir');
    await until(() => life.lifecycleState == AppLifecycleState.resumed, 'voltar do compartilhar', s: 90);
    await wait(1500);

    // Letra pronta colada
    await tap('nova_musica');
    await say('Faz um sertanejo com voz feminina com essa letra:\n[Verso 1]\nQuarenta anos de estrada\nE a mesma mão na minha mão\nCada ruga bem guardada\nDentro do meu coração\n\n[Refrão]\nFoi você, sempre foi você\nQue fez a casa virar lar');
    await until(() => find.byKey(const Key('gerar')).evaluate().isNotEmpty, 'cartão da letra colada');
    final pasted = (await studio.db.project(ref.read(openProjectProvider)!))!.draft;
    expect((pasted.genre, pasted.voice), ('Sertanejo', 'Feminina'));
    await shot('11-letra-colada');

    // Telas do menu, nos dois temas
    Future<void> menu(String item, String name) async {
      await tap('menu');
      if (name.startsWith('12')) await shot('12-menu');
      await t.tap(find.text(item).last);
      await wait();
      await shot(name);
      await t.tap(find.byType(BackButton));
      await wait();
    }

    await menu('Minhas músicas', '12b-musicas');
    await menu('Modelos de IA', '13-modelos');
    await ref.read(settingsProvider.notifier).set('theme', 'light');
    await menu('Conversas', '14-conversas-claro');
    ref.read(openProjectProvider.notifier).open(id);
    await shot('15-claro');
    await Native.idle();
    debugPrint('SONORA_OK');
    FlutterError.onError = old;
    expect(errors, isEmpty);
  });
}
