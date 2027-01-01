import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/main.dart' as app;
import 'package:sonora_ai/services/native.dart';
import 'package:sonora_ai/ui/song_ui.dart';

const server = String.fromEnvironment('SERVIDOR', defaultValue: '10.0.2.2:8080');
const scripted = bool.fromEnvironment('ROTEIRO');
const engineWait = int.fromEnvironment('ESPERA_S', defaultValue: 90);

/// Percorre o aplicativo no Android com o backend de verdade. O motor e o assistente são os que estiverem configurados nele.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('da primeira execução à música tocando', (t) async {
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

    Future<void> until(Finder f, {int s = 25}) async {
      final end = DateTime.now().add(Duration(seconds: s));
      while (f.evaluate().isEmpty) {
        if (DateTime.now().isAfter(end)) fail('Não apareceu: $f\nNa tela: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().take(60).join(' | ')}');
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(Finder f) async {
      await until(f);
      await t.ensureVisible(f.first);
      await wait(300);
      await t.tap(f.first);
      await wait();
    }

    Future<void> type(String key, String text) async {
      await until(find.byKey(Key(key)));
      await t.enterText(find.byKey(Key(key)), text);
      await wait(300);
    }

    Future<void> shot(String name) async {
      await wait(500);
      await binding.takeScreenshot(name);
    }

    // Primeira execução
    await until(find.byKey(const Key('continuar')));
    await shot('01-apresentacao');
    await tap(find.byKey(const Key('continuar')));
    await tap(find.byKey(const Key('tema_dark')));
    await tap(find.byKey(const Key('continuar')));
    await shot('02-modo');
    await tap(find.byKey(const Key('continuar')));
    await type('campo_url', server);
    await tap(find.byKey(const Key('conectar')));
    await until(find.byKey(const Key('campo_email')));
    await type('campo_pessoa', 'Romildo');
    await type('campo_email', 'teste@sonora.local');
    await type('campo_senha', 'senha-de-teste');
    await type('campo_codigo', 'TESTE123');
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(1000);
    await tap(find.byKey(const Key('conectar')));
    await tap(find.byKey(const Key('concluir')));
    await until(find.byKey(const Key('criar_musica')));
    final ref = ProviderScope.containerOf(t.element(find.byType(MaterialApp)));

    // Modelo do assistente
    await tap(find.byKey(const Key('nav_4')));
    await shot('03-configuracoes');
    await tap(find.byKey(const Key('ajuste_Inteligência artificial')));
    await tap(find.byKey(const Key('provedor_ollama')));
    await tap(find.byKey(const Key('salvar_provedor')));
    await tap(find.byKey(const Key('modelo')));
    await tap(find.textContaining('qwen'));
    await tap(find.byTooltip('Voltar'));
    await shot('04-provedores');
    await tap(find.byTooltip('Voltar'));

    // Conversa até a letra
    await tap(find.byKey(const Key('nav_1')));
    await type('ideia', 'Crie uma música engraçada sobre um analista de TI que está saindo de férias. Quero uma batida de funk brasileiro.');
    await shot('05-criar');
    await tap(find.byKey(const Key('comecar_conversa')));
    await until(find.byKey(const Key('gerar_musica')), s: 600);
    await shot('06-conversa');

    // Aprovação e geração
    await tap(find.byKey(const Key('gerar_musica')));
    await until(find.byKey(const Key('custo')));
    await shot('07-aprovar');
    await tap(find.byKey(const Key('aprovar')));
    await shot('08-gerando');
    final end = DateTime.now().add(const Duration(seconds: engineWait));
    while (!ref.read(songsProvider).any((s) => s.offline)) {
      final failed = ref.read(tasksProvider).value?.where((x) => x.status == 'failed').firstOrNull;
      if (failed != null) fail('Geração falhou: ${failed.error}');
      if (DateTime.now().isAfter(end)) fail('A música não ficou pronta a tempo');
      await wait(500);
    }
    await wait(2500);
    await shot('09-projeto');

    // Reprodução de verdade
    final player = ref.read(playerProvider), song = ref.read(songsProvider).first;
    await tap(find.byType(SongTile));
    await until(find.byKey(const Key('mini_player')));
    await wait(2500);
    expect(player.player.position.inMilliseconds, greaterThan(500), reason: 'o áudio precisa andar');
    await tap(find.byKey(const Key('mini_player')));
    await wait(1500);
    await shot('10-player');
    final spectrum = await ref.read(studioProvider).spectrum(song.id, song.file!);
    expect(spectrum!.peaks.reduce((a, b) => a > b ? a : b), 255, reason: 'onda medida no áudio real');
    expect([for (var b = 0; b < spectrum.bands; b++) spectrum.at(const Duration(seconds: 2), b)].any((v) => v > 0.2), isTrue);
    if (song.lyrics.isNotEmpty) {
      await tap(find.byKey(const Key('ver_letra')));
      await shot('11-letra');
    }
    await tap(find.byKey(const Key('favoritar')));
    await tap(find.byKey(const Key('play')));
    expect(player.player.playing, isFalse);
    await tap(find.byTooltip('Fechar'));

    // Segundo plano: o script do emulador vai para a tela inicial, confere a reprodução e o aviso, pausa pelo sistema e volta.
    if (scripted) {
      final life = WidgetsBinding.instance, project = (await ref.read(dbProvider).projects()).first;
      await player.seek(Duration.zero);
      unawaited(player.play()); // este Future só termina quando a música para
      await ref.read(studioProvider).submit(project.id, project.draft, ref.read(chosenProvider('music'))!);
      await wait(1500);
      final before = player.player.position, clock = Stopwatch()..start();
      debugPrint('SONORA_FUNDO');
      while (life.lifecycleState == AppLifecycleState.resumed && clock.elapsed.inSeconds < 60) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      while (life.lifecycleState != AppLifecycleState.resumed && clock.elapsed.inSeconds < 150) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(player.player.position - before, greaterThan(const Duration(seconds: 5)), reason: 'a música precisa continuar em segundo plano');
      expect(player.player.playing, isFalse, reason: 'o comando de pausa do sistema precisa funcionar');
      final back = DateTime.now().add(const Duration(seconds: 30));
      while (ref.read(songsProvider).where((s) => s.offline).length < 2 && DateTime.now().isBefore(back)) {
        await wait(500);
      }
      expect(ref.read(songsProvider).where((s) => s.offline).length, 2, reason: 'a geração feita em segundo plano precisa chegar');

      // Sem internet: música baixada toca, e a conexão volta sozinha.
      debugPrint('SONORA_SEM_REDE');
      await wait(6000);
      await ref.read(serverProvider.notifier).refresh();
      expect(ref.read(serverProvider).error, isNotNull, reason: 'a rede deveria estar desligada');
      await player.seek(Duration.zero);
      await ref.read(studioProvider).play([ref.read(songsProvider).first]);
      await wait(2500);
      expect(player.player.position.inMilliseconds, greaterThan(500), reason: 'música baixada toca sem internet');
      await player.pause();
      debugPrint('SONORA_COM_REDE');
      final net = DateTime.now().add(const Duration(seconds: 60));
      ref.read(studioProvider).pause();
      await ref.read(studioProvider).resume();
      while (ref.read(serverProvider).error != null && DateTime.now().isBefore(net)) {
        await wait(1000);
        await ref.read(serverProvider.notifier).refresh();
      }
      expect(ref.read(serverProvider).ready, isTrue, reason: 'a conexão precisa voltar');
    }

    // Exportação com conversão no backend
    final studio = ref.read(studioProvider), now = ref.read(songsProvider).firstWhere((s) => s.id == song.id);
    expect(now.favorite, isTrue);
    for (final f in ['mp3', 'wav', 'aac']) {
      final e = await studio.export(now, f);
      expect(File(e.path).lengthSync(), greaterThan(10000), reason: f);
      await Native.saveToDownloads(e.path, e.name, e.mime);
    }

    // Importar áudio e backup completo
    final copy = File('${ref.read(pathsProvider).cache}/teste.mp3')..writeAsBytesSync(File(ref.read(pathsProvider).audio(now.file!)).readAsBytesSync());
    final imported = await studio.importAudio(copy.path, 'Do aparelho.mp3');
    expect((imported.durationMs - now.durationMs).abs(), lessThan(400));
    final zip = await studio.backup(audio: true), keep = '${ref.read(pathsProvider).docs}/teste.zip';
    File(zip).copySync(keep);
    await studio.erase(imported);
    expect(File(ref.read(pathsProvider).audio(imported.file!)).existsSync(), isFalse);
    expect(await studio.restore(keep), 1);
    expect(File(ref.read(pathsProvider).audio(imported.file!)).existsSync(), isTrue);
    File(keep).deleteSync();

    // Telas principais nos dois temas
    await tap(find.byTooltip('Voltar'));
    while (find.byTooltip('Voltar').evaluate().isNotEmpty) {
      await tap(find.byTooltip('Voltar'));
    }
    await tap(find.byKey(const Key('nav_2')));
    await shot('12-biblioteca');
    await tap(find.byKey(const Key('nav_3')));
    await shot('13-projetos');
    await tap(find.byKey(const Key('nav_0')));
    await shot('14-inicio-escuro');
    await ref.read(settingsProvider.notifier).set('theme', 'light');
    await wait();
    await shot('15-inicio-claro');
    await tap(find.byKey(const Key('nav_2')));
    await shot('16-biblioteca-clara');

    // A sessão não pode estar legível no armazenamento do aplicativo
    final secret = ref.read(serverProvider).session!.refresh, root = Directory(ref.read(pathsProvider).docs).parent;
    for (final f in root.listSync(recursive: true, followLinks: false).whereType<File>()) {
      if (f.path.contains('/lib/')) continue;
      final bytes = f.readAsBytesSync();
      expect(String.fromCharCodes(bytes).contains(secret), isFalse, reason: 'sessão legível em ${f.path}');
    }
    debugPrint('SONORA_OK ${song.durationMs}ms ${song.model}');
    FlutterError.onError = old;
    expect(errors, isEmpty);
  });
}
