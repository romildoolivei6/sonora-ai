import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora_ai/ai/composer.dart';
import 'package:sonora_ai/ai/downloader.dart';
import 'package:sonora_ai/ai/engines.dart';
import 'package:sonora_ai/ai/models.dart';
import 'package:sonora_ai/ai/sound.dart';
import 'package:sonora_ai/core/catalog.dart';
import 'package:sonora_ai/core/platform.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/services/finish.dart';
import 'package:sonora_ai/services/log.dart';
import 'package:sonora_ai/ui/start.dart';

import 'helpers.dart';

/// Cada teste guarda um problema encontrado na auditoria, para ele não voltar.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  setUp(mockPlugins);
  tearDown(() => debugDesktop = null);

  group('entender o pedido', () {
    test('só aprovação de verdade inicia a criação', () {
      for (final t in ['sim', 'Ok', 'pode gerar', 'pode gerar!', 'gera', 'gera aí', 'pode gerar agora', 'pode fazer essa música', 'sim, pode gerar', 'perfeito, gera', 'ficou ótimo', 'ficou muito bom', 'gostei', 'Gostei demais', 'amei', 'manda ver', 'bora', 'isso', 'isso aí', 'pronto', 'tá bom', 'tá ótimo', 'beleza', 'cria a música', 'pode criar por favor', 'show', 'lindo', 'adorei', 'muito bom']) {
        expect(understand(t, hasDraft: true).approved, isTrue, reason: t);
      }
      for (final t in ['isso ficou ruim', 'isso não ficou bom', 'isso não', 'não gostei', 'pode mudar o final', 'ok mas muda o final', 'sim, mas mais curta', 'pronto, mas ficou curta', 'pode ser mais engraçado', 'ficou bom mas troca o nome', 'gostei, só tira o nome dela', 'cria outro refrão', 'gera uma mais triste', 'pode melhorar a rima', 'ok, agora em forró', 'sim com violino', 'quase', 'faz de novo', 'isso está errado', 'manda outra ideia']) {
        expect(understand(t, hasDraft: true).approved, isFalse, reason: t);
      }
    });

    test('a história não troca o estilo nem a duração', () {
      for (final t in ['agora conta que ele foi ao baile', 'ele mora numa casa de metal', 'fala que ela ama rock', 'coloca o nome da igreja no refrão', '2 mineiros na estrada', 'diz que o bebê nasceu']) {
        final r = understand(t, hasDraft: true);
        expect((r.genre, r.durationS, r.onlySettings), (null, null, false), reason: t);
      }
      for (final (t, g) in [('troca para forró', 'Forró'), ('em pagode', 'Pagode'), ('rock', 'Rock'), ('quero um samba', 'Samba'), ('muda o estilo para metal', 'Metal'), ('faz em versão trap', 'Trap')]) {
        final r = understand(t, hasDraft: true);
        expect((r.genre, r.onlySettings), (g, true), reason: t);
      }
      expect(understand('3 min', hasDraft: true).durationS, 180);
      expect(detectDuration('10 minutos'), maxSeconds);
    });

    test('estilos citados', () {
      for (final (t, g) in [('um reggaeton para dançar', 'Reggaeton'), ('um metal pesado', 'Metal'), ('blues triste', 'Blues'), ('um arrocha apaixonado', 'Arrocha'), ('sertanejo universitário animado', 'Sertanejo universitário'), ('um rock sobre um baile funk', 'Rock'), ('uma música para minha igreja', 'Gospel'), ('uma canção de ninar', 'Infantil'), ('um reggae', 'Reggae')]) {
        expect(detectGenre(t), g, reason: t);
      }
      expect(genres.map((g) => g.name).toSet().length, genres.length);
    });

    test('o som descrito chega ao motor', () {
      for (final (t, en) in [('um rock lento com gaita e violino', ['harmonica', 'violin', 'slow tempo']), ('instrumental de piano calmo para dormir', ['piano', 'calm', 'lullaby']), ('sertanejo com sanfona e viola caipira', ['accordion', 'viola caipira']), ('pop dos anos 80 com sintetizador', ['1980s', 'synthesizer']), ('voz e violão, bem suave', ['voice and acoustic guitar only', 'soft'])]) {
        final r = understand(t), c = engineRequest(draft.withFields({'sound': mergeSound('', r.sound)}), model: 'm', seed: 1)['caption'] as String;
        for (final e in en) {
          expect(c, contains(e), reason: '$t: $c');
        }
      }
      int bpm(String sound) => engineRequest(draft.withFields({'sound': sound}), model: 'm', seed: 1)['bpm'] as int;
      expect(bpm('lenta'), lessThan(bpm('')));
      expect(bpm('rápida'), greaterThan(bpm('')));
      expect(engineRequest(draft.withFields({'sound': 'lenta', 'bpm': 100}), model: 'm', seed: 1)['bpm'], 100);
      // Pedidos seguidos somam, trocam o andamento e tiram o que a pessoa não quer.
      var s = mergeSound('', soundsIn('com sanfona, mais lenta'));
      s = mergeSound(s, soundsIn('agora mais rápida, com violino e sem sanfona'));
      expect(soundList(s), unorderedEquals(['rápida', 'violino']));
      final more = understand('mais lenta e com violino', hasDraft: true);
      expect((more.onlySettings, more.approved), (true, false));
      expect(soundsIn('guitarra distorcida').wanted, ['guitarra distorcida']);
    });

    test('um instrumental nunca pede voz', () {
      for (final g in genres) {
        final c = (engineRequest(Draft(genre: g.name, voice: noVoice), model: 'm', seed: 1)['caption'] as String).replaceAll('no vocals', '');
        expect(c, isNot(matches(RegExp('vocal|choir|duet|sing'))), reason: c);
      }
      expect(engineRequest(draft.withFields({'genre': 'Sertanejo'}), model: 'm', seed: 1)['caption'], isNot(contains('duet')));
      expect(engineRequest(draft.withFields({'genre': 'Sertanejo', 'voice': 'Dueto'}), model: 'm', seed: 1)['caption'], contains('duet harmonies'));
    });

    test('música completa tem começo e fim; prévia não', () {
      final full = engineRequest(draft, model: 'm', seed: 1)['lyrics'] as String, short = engineRequest(draft.withFields({'duration_s': 20}), model: 'm', seed: 1)['lyrics'] as String;
      expect(full, allOf(startsWith('[Intro]'), endsWith('[Outro]')));
      expect(short, isNot(contains('[Outro]')));
      expect(engineRequest(draft, model: 'm', seed: 77, planner: 'lm')['lm_seed'], 77);
      expect(composeMessages('uma música', seconds: 180).first['content'], contains('[Ponte]'));
    });
  });

  test('placas embutidas no processador não passam por dedicadas', () {
    for (final n in ['Intel(R) Arc(TM) Graphics', 'Intel(R) Arc(TM) 140V GPU (16GB)', 'AMD Radeon(TM) RX Vega 11 Graphics', 'AMD Radeon(TM) 8060S Graphics', 'Intel(R) UHD Graphics 770', 'AMD Radeon 780M', 'AMD Radeon(TM) Graphics', 'Intel(R) Iris(R) Xe Graphics']) {
      expect(Gpu('Vulkan0', n, 8000).integrated, isTrue, reason: n);
    }
    for (final n in ['Intel(R) Arc(TM) A770 Graphics', 'Intel(R) Arc(TM) B580 Graphics', 'AMD Radeon RX 7600', 'AMD Radeon RX 9070 XT', 'NVIDIA GeForce RTX 3060', 'AMD Radeon RX Vega 56']) {
      expect(Gpu('Vulkan0', n, 8000).integrated, isFalse, reason: n);
    }
  });

  group('downloads', () {
    final bytes = Uint8List.fromList(List.generate(600000, (i) => i * 7 % 251)), f = ModelFile('m.gguf', 'x', bytes.length, sha256.convert(bytes).toString());
    Future<(Downloader, List<int>)> serve(FutureOr<void> Function(HttpRequest r, int n, int from) answer) async {
      final s = await HttpServer.bind('127.0.0.1', 0), sent = <int>[0];
      addTearDown(() => s.close(force: true));
      s.listen((r) async {
        sent[0]++;
        final from = int.tryParse(RegExp(r'bytes=(\d+)').firstMatch(r.headers.value('range') ?? '')?.group(1) ?? '') ?? 0;
        try {
          await answer(r, sent[0], from);
        } catch (_) {/* conexão cortada de propósito */}
      });
      return (Downloader(Directory.systemTemp.createTempSync('baixa'), urlOf: (_) => 'http://127.0.0.1:${s.port}/m')..patience = const Duration(milliseconds: 4), sent);
    }

    test('muitas quedas com avanço não desistem', () async {
      final (d, sent) = await serve((r, n, from) async {
        r.response
          ..statusCode = from > 0 ? 206 : 200
          ..contentLength = bytes.length - from;
        final socket = await r.response.detachSocket();
        socket.add(bytes.sublist(from, min(from + 40000, bytes.length)));
        await socket.flush();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        socket.destroy();
      });
      await d.fetch(f, onBytes: (_) {});
      expect(d.has(f), isTrue);
      expect(sent[0], greaterThan(7));
    });

    test('arquivo fora do ar ou trocado: avisa na hora, sem baixar várias vezes', () async {
      final (gone, tries) = await serve((r, _, _) => (r.response..statusCode = 404).close().then((_) {}));
      await expectLater(gone.fetch(f, onBytes: (_) {}), throwsA(isA<AiError>().having((e) => e.message, 'texto', contains('não está disponível'))));
      expect(tries[0], 1);
      final (bigger, more) = await serve((r, _, _) => (r.response..contentLength = bytes.length + 5..add(bytes)..add([1, 2, 3, 4, 5])).close().then((_) {}));
      await expectLater(bigger.fetch(f, onBytes: (_) {}), throwsA(isA<AiError>().having((e) => e.message, 'texto', contains('não é o esperado'))));
      expect(more[0], 1);
    });

    test('a pausa vale também para o arquivo seguinte', () async {
      final (d, sent) = await serve((r, _, from) => (r.response..add(bytes)).close().then((_) {}));
      d.pause();
      await expectLater(d.fetch(f, onBytes: (_) {}), throwsA(isA<Cancelled>()));
      expect(sent[0], 0);
      d.resume();
      await d.fetch(f, onBytes: (_) {});
      expect(d.has(f), isTrue);
    });

    test('mudar de pasta nunca perde os modelos', () async {
      final b = await testBoot(), m = modelById('ace-q4')!;
      fakeModel(b, 'ace-q4');
      File('${b.downloader.dir.path}/de-outro-programa.gguf').writeAsStringSync('x');
      final old = b.downloader.dir, to = Directory('${old.parent.path}/novo');
      await expectLater(b.downloader.moveTo(to, commit: () async => throw const AiError('não gravou')), throwsA(isA<AiError>()));
      expect(b.downloader.dir.path, old.path);
      expect(b.downloader.ready(m), isTrue);
      await b.downloader.moveTo(to, commit: () async {});
      expect(b.downloader.ready(m), isTrue);
      expect(File('${old.path}/de-outro-programa.gguf').existsSync(), isTrue);
      expect(File('${old.path}/${m.main.name}').existsSync(), isFalse);
    });

    test('todo modelo aponta para uma versão fixa', () {
      debugDesktop = true;
      for (final m in aiModels) {
        for (final f in m.files) {
          expect(f.url, matches(RegExp(r'/resolve/[0-9a-f]{40}/')), reason: f.name);
        }
      }
    });

    test('um erro inesperado libera a fila e guarda o que falta', () async {
      final b = await testBoot(urlOf: (_) => throw StateError('surpresa')), c = containerFor(b), s = c.read(studioProvider.notifier);
      addTearDown(c.dispose);
      await s.download([modelById('ace-q4')!]);
      expect(c.read(studioProvider).downloading, isFalse);
      expect(c.read(studioProvider).downloadError, isNotNull);
      expect(s.unfinished.map((m) => m.id), ['ace-q4']);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('acabamento', () {
    Future<(Finish, Uint8List)> run({required double level, double silence = 0, int bits = 16}) async {
      final d = Directory.systemTemp.createTempSync('acabamento'), a = '${d.path}/a.wav', b = '${d.path}/b.wav';
      File(a).writeAsBytesSync(wav32(seconds: 8, level: level, silence: silence));
      return (finishWav(a, b, bits: bits)!, File(b).readAsBytesSync());
    }

    test('volume no alvo, pico sob controle e silêncio cortado', () async {
      for (final level in [0.05, 0.3, 1.0, 1.4]) {
        final (f, out) = await run(level: level, silence: 3);
        expect(f.peakDb, lessThanOrEqualTo(-1.4), reason: '$level');
        expect(f.lufs, lessThan(-13.4), reason: '$level');
        expect(f.lufs, greaterThan(-17), reason: '$level');
        expect(f.ms, closeTo(8300, 60));
        expect(f.cutMs, closeTo(2700, 60));
        expect(out.length, closeTo(44 + 8300 * 48 * 4, 20000));
      }
    });

    test('a medida de volume segue a norma', () {
      // Tom de 997 Hz a -20 dBFS nos dois canais: -20 LUFS, com tolerância de 0,1.
      final x = Float32List(48000 * 2 * 10);
      for (var i = 0; i < x.length; i++) {
        x[i] = 0.1 * sin(2 * pi * 997 * (i ~/ 2) / 48000);
      }
      expect(loudness(x, 2), closeTo(-20, 0.1));
    });

    test('formato estranho ou silêncio: não mexe', () {
      final d = Directory.systemTemp.createTempSync('acabamento'), a = '${d.path}/a.wav';
      File(a).writeAsBytesSync(wav((i) => 9000 * sin(i / 9)));
      expect(finishWav(a, '${d.path}/b.wav'), isNull);
      File(a).writeAsBytesSync(wav32(seconds: 3, level: 0));
      expect(finishWav(a, '${d.path}/b.wav'), isNull);
    });
  });

  group('criação', () {
    Future<(ProviderContainer, Studio, Boot)> start({String music = '', String gpus = '', bool polish = false, Map<String, String> settings = const {'ready': '1'}}) async {
      debugDesktop = true;
      final b = await testBoot(settings: settings, on: device(ramMb: 16000, libDir: fakeEngines(music: music, gpus: gpus, polish: polish).path)), c = containerFor(b);
      fakeModel(b, 'ace-q4');
      fakeModel(b, 'gemma-e2b');
      addTearDown(() async {
        await c.read(studioProvider.notifier).lyrics.stop();
        c.dispose();
        await b.db.db.close();
      });
      return (c, c.read(studioProvider.notifier), b);
    }

    test('o acabamento entra na música e a duração é a real', () async {
      final (c, s, b) = await start(polish: true);
      final id = await b.db.createProject('x');
      await s.generate(id, draft.withFields({'duration_s': 30}));
      final song = (await b.db.songs()).single;
      expect(song.durationMs, closeTo(6300, 60));
      expect((await b.db.tasks()).single.status, 'completed');
      expect(File('${s.paths.cache}/musica/pedido.json').readAsStringSync(), contains('wav32'));
      expect(File('${s.paths.cache}/musica/mp3.txt').readAsStringSync(), contains('-b 320'));
      await c.read(settingsProvider.notifier).set('finish', '0');
      await s.generate(id, draft.withFields({'duration_s': 30}));
      expect(File('${s.paths.cache}/musica/pedido.json').readAsStringSync(), isNot(contains('wav32')));
    });

    test('a pasta da letra continua a mesma entre um pedido e outro', () async {
      final (c, s, _) = await start();
      await s.send('Um funk sobre férias');
      final folder = Directory('${s.paths.cache}/letras'), mark = File('${folder.path}/marca')..writeAsStringSync('x');
      await s.send('muda o refrão');
      expect(mark.existsSync(), isTrue, reason: 'no Windows, apagar a pasta do motor aberto falha');
      expect((await s.db.messages(c.read(openProjectProvider)!)).where((m) => m.role == 'error'), isEmpty);
    });

    test('apagar a conversa no meio de várias versões libera o aplicativo', () async {
      final (c, s, b) = await start(music: 'sleep 1');
      final id = await b.db.createProject('x'), work = s.generate(id, draft, count: 3);
      while (!c.read(studioProvider).busy) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await s.deleteConversation(id);
      await work;
      expect(c.read(studioProvider).locked, isFalse);
      expect(await b.db.songs(), isEmpty);
      expect(await b.db.project(id), isNull);
    });

    test('a placa que falha é trocada pelo processador', () async {
      // O motor de mentira só funciona no processador.
      final (c, s, b) = await start(music: r'''if [[ "$*" == *Vulkan* ]]; then echo "vk::DeviceLostError" >&2; exit 1; fi''', settings: {'ready': '1', 'gpus': '[{"id":"Vulkan0","name":"NVIDIA GeForce RTX 3060","vram":12288}]', 'tested': '{"CPU": 60, "Vulkan0": 7}'});
      expect(s.gpu?.id, 'Vulkan0');
      final id = await b.db.createProject('x');
      await s.generate(id, draft);
      expect((await b.db.tasks()).single.status, 'completed');
      expect(s.gpu, isNull);
      expect(s.broken, ['Vulkan0']);
      expect((await b.db.messages(id)).map((m) => m.content), contains(contains('placa de vídeo falhou')));
      expect(c.read(studioProvider).locked, isFalse);
    });

    test('uma placa nova é conferida antes da primeira música', () async {
      final (_, s, b) = await start(settings: {'ready': '1', 'gpus': '[{"id":"Vulkan0","name":"NVIDIA GeForce RTX 3060","vram":12288}]'});
      await s.generate(await b.db.createProject('x'), draft);
      expect(s.tested.keys, containsAll(['CPU', 'Vulkan0']));
      expect((await b.db.songs()).length, 1);
    });

    test('criar durante a escrita da letra não derruba a letra', () async {
      final (c, s, b) = await start();
      final id = await b.db.createProject('x'), writing = s.send('Um funk sobre férias');
      while (!c.read(studioProvider).locked) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await s.generate(id, draft);
      expect((await b.db.messages(id)).last.content, contains('escrevendo uma letra'));
      await writing;
      expect((await b.db.messages(c.read(openProjectProvider)!)).last.draft, isNotNull);
    });
  });

  test('o registro não guarda a letra', () {
    final d = Directory.systemTemp.createTempSync('registro');
    Log.open(d.path);
    Log.add('motor: ${Log.engineLines(['[DiT] Loading model', 'lyrics: O chamado tocou, eu já fui embora', 'ggml_vulkan: device lost'])}');
    expect(Log.tail(), allOf(contains('device lost'), isNot(contains('chamado'))));
    for (var i = 0; i < 3000; i++) {
      Log.add('x' * 100);
    }
    expect(File('${d.path}/registro.txt').lengthSync(), lessThan(320 * 1024));
  });

  test('fechado durante a criação, o celular reabre na conversa da música, uma vez só', () async {
    debugDesktop = false;
    final db = await memoryDb(), id = await db.createProject('Café');
    final b = await testBoot(settings: {'ready': '1', 'waiting': id}, db: db), c = containerFor(b);
    addTearDown(c.dispose);
    expect(c.read(openProjectProvider), id);
    c.read(studioProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((await db.settings())['waiting'], isEmpty);
    debugDesktop = true;
    final pc = containerFor(b);
    addTearDown(pc.dispose);
    expect(pc.read(openProjectProvider), isNull);
  });

  test('sinais de formatação não vão para a letra cantada', () {
    expect(cleanLyrics('## Verso 1\n> Só descanso, sem problema, sem *dor\n**Romildo** na __areia__'), '[Verso 1]\nSó descanso, sem problema, sem dor\nRomildo na areia');
  });

  for (final pc in [true, false]) {
    test('salvar todas as músicas de uma vez, ${pc ? 'no computador' : 'no celular'}', () async {
      debugDesktop = pc;
      downloadsDir = Directory.systemTemp.createTempSync('baixadas').path;
      final b = await testBoot(), c = containerFor(b), s = c.read(studioProvider.notifier);
      addTearDown(c.dispose);
      await expectLater(s.saveAll(), throwsA(isA<AiError>()));
      for (final id in ['a', 'b', 'c']) {
        final x = song(id, title: id == 'c' ? 'Outra' : 'Baião da lua');
        File(b.paths.audio(x.file!))
          ..createSync(recursive: true)
          ..writeAsStringSync(id);
        await b.db.insertSong(x);
      }
      final seen = <int>[], where = await s.saveAll(onDone: (n, _) => seen.add(n));
      expect(seen, [1, 2, 3]);
      if (pc) {
        final names = Directory(where).listSync().map((f) => f.uri.pathSegments.last).where((n) => !n.endsWith('.txt')).toList();
        expect(names, hasLength(3));
        expect(names.where((n) => n.contains('2')), hasLength(1), reason: 'títulos iguais não se sobrescrevem');
        expect(await s.saveAll(), isNot(where), reason: 'a cópia anterior fica como estava');
      } else {
        final names = [for (final m in nativeCalls.where((m) => m.method == 'saveToDownloads')) (m.arguments as Map)['name'] as String].where((n) => !n.endsWith('.txt'));
        expect(names.toSet(), hasLength(3));
      }
    });
  }

  testWidgets('um problema ao abrir aparece na tela e dá para tentar de novo', (t) async {
    var times = 0;
    final b = (await t.runAsync(testBoot))!;
    await t.pumpWidget(Start(boot: () async => times++ == 0 ? throw const FileSystemException('bloqueado') : b, app: (_) => const MaterialApp(home: Text('aberto'))));
    await t.pump();
    await t.pump();
    expect(find.text('O Sonora não conseguiu abrir'), findsOneWidget);
    await t.tap(find.byKey(const Key('tentar_abrir')));
    await t.pump();
    await t.pump();
    expect(find.text('aberto'), findsOneWidget);
  });
}
