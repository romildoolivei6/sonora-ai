import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonora_ai/ai/downloader.dart';
import 'package:sonora_ai/ai/engines.dart';
import 'package:sonora_ai/ai/models.dart';
import 'package:sonora_ai/data/state.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // os testes falam com servidores locais de verdade
  setUp(mockPlugins);

  Future<(ProviderContainer, Studio)> start({String music = '', String? answer, List<String> models = const ['ace-q4', 'gemma-e2b']}) async {
    final b = await testBoot(on: device(libDir: fakeEngines(music: music, answer: answer).path)), c = containerFor(b);
    for (final m in models) {
      fakeModel(b, m);
    }
    addTearDown(() async {
      await c.read(studioProvider.notifier).lyrics.stop();
      c.dispose();
      await b.db.db.close();
      Directory(b.paths.docs).parent.deleteSync(recursive: true);
    });
    return (c, c.read(studioProvider.notifier));
  }

  test('da ideia à música pronta, só com os motores do celular', () async {
    final (c, s) = await start();
    await s.send('Um funk sobre as férias do Romildo');
    final id = c.read(openProjectProvider)!;
    var m = await s.db.messages(id);
    expect(m.map((x) => x.role), ['user', 'assistant'], reason: m.map((x) => x.content).join(' | '));
    expect(m.last.draft!.title, 'Férias do Romildo');

    await s.send('pode gerar');
    final song = (await s.db.songs()).single;
    expect((song.title, song.projectId, song.model), ('Férias do Romildo', id, 'ACE-Step 1.5 Leve'));
    expect(File(s.paths.audio(song.file!)).lengthSync(), greaterThan(4000));
    expect(File(s.paths.cover(song.cover!)).existsSync(), isTrue);
    m = await s.db.messages(id);
    expect(m.last.taskId, song.taskId);
    expect((await s.db.tasks()).single.status, 'completed');
    expect(c.read(studioProvider).generating, isNull);
    expect(s.calibrated, isTrue, reason: 'a próxima previsão usa a velocidade deste celular');
    expect(nativeCalls.map((x) => x.method), containsAllInOrder(['working', 'finished', 'idle']));

    await s.save(song);
    expect((nativeCalls.last.method, (nativeCalls.last.arguments as Map)['name']), ('saveToDownloads', 'Férias do Romildo.mp3'));
    await s.share(song);
    expect(File((nativeCalls.last.arguments as Map)['path'] as String).existsSync(), isTrue);
    await s.delete(song);
    expect(await s.db.songs(), isEmpty);
    expect(File(s.paths.audio(song.file!)).existsSync(), isFalse);
  });

  test('letra pronta dispensa o modelo de letras', () async {
    final (c, s) = await start(models: ['ace-q4']);
    await s.send('Um samba sobre a praia');
    expect((await s.db.messages(c.read(openProjectProvider)!)).last.role, 'model');
    await s.send('Faz um samba com voz feminina com essa letra:\n$lyrics');
    final id = c.read(openProjectProvider)!, d = (await s.db.messages(id)).last.draft!;
    expect((d.genre, d.voice, d.lyrics), ('Samba', 'Feminina', lyrics));
    await s.send('muda para pagode');
    expect((await s.db.project(id))!.draft.genre, 'Pagode');
    expect((await s.db.project(id))!.draft.lyrics, lyrics);
    await s.editDraft(id, {'duration_s': 30});
    await s.generate(id, (await s.db.project(id))!.draft);
    expect((await s.db.songs()).single.durationMs, 30000);
  });

  test('falta o modelo de letras: baixa pela conversa e escreve sozinho', () async {
    final (c, s) = await start(models: ['ace-q4']);
    await s.send('Um funk sobre as férias do Romildo');
    final id = c.read(openProjectProvider)!;
    expect((await s.db.messages(id)).map((m) => m.role), ['user', 'model']);
    fakeModel(c.read(bootProvider), 'gemma-e2b'); // o download em si é testado abaixo
    await s.downloadFor(id, ModelKind.lyrics);
    final m = await s.db.messages(id);
    expect(m.map((x) => x.role), ['user', 'assistant']);
    expect(m.last.draft!.title, 'Férias do Romildo');
  });

  test('cancelar encerra o motor e não cria música', () async {
    final (c, s) = await start(music: 'sleep 30');
    final id = await s.db.createProject('x'), clock = Stopwatch()..start(), run = s.generate(id, draft);
    while (c.read(studioProvider).progress.fraction < 0.3) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    s.cancelGeneration();
    await run;
    expect(clock.elapsed.inSeconds, lessThan(10));
    expect((await s.db.tasks()).single.status, 'cancelled');
    expect(await s.db.songs(), isEmpty);
  });

  test('falhas do motor aparecem explicadas', () async {
    final (_, s) = await start(music: r'kill -9 $$');
    final id = await s.db.createProject('x');
    await s.generate(id, draft);
    expect((await s.db.tasks()).single.error, contains('memória'));
    final (_, t) = await start(music: 'echo "[GGUF] FATAL: cannot load x" >&2; exit 1');
    final id2 = await t.db.createProject('x');
    await t.generate(id2, draft);
    expect((await t.db.tasks()).single.error, contains('baixe de novo'));
  });

  test('resposta sem letra vira erro com nova tentativa, e não letra inventada', () async {
    final (c, s) = await start(answer: 'Claro! Como posso ajudar?');
    await s.send('Uma música');
    final id = c.read(openProjectProvider)!;
    expect((await s.db.messages(id)).last.role, 'error');
    await s.retry(id);
    expect((await s.db.messages(id)).where((m) => m.role == 'error').length, 1);
  });

  test('conversa da versão 1 continua abrindo', () async {
    final b = await testBoot(), db = b.db;
    await db.db.insert('servers', {'id': 's', 'name': 'n', 'url': 'u', 'kind': 'own', 'timeout_s': 5, 'is_default': 1});
    await db.db.insert('projects', {'id': 'p', 'title': 'Antigo', 'created_at': 1, 'updated_at': 1, 'draft': jsonEncode({'title': 'Antigo', 'genre': 'Funk brasileiro', 'vocals': ['Voz feminina'], 'instruments': ['Baixo'], 'lyrics': lyrics, 'duration_s': 60})});
    await db.db.insert('tasks', {'id': 't', 'project_id': 'p', 'server_id': 's', 'provider': 'ace_step', 'status': 'generating', 'error': '', 'warning': '', 'maybe_charged': 0, 'request': '{}', 'watch_token': '', 'created_at': 1});
    await db.cleanUp();
    final p = (await db.project('p'))!;
    expect((p.draft.genre, p.draft.voice, p.draft.lyrics), ('Funk', 'Feminina', lyrics));
    expect((await db.tasks()).single.status, 'failed');
    expect(await db.db.query('servers'), isEmpty);
    await db.db.close();
  });

  group('download', () {
    late HttpServer http;
    late List<int> bytes;
    late Directory dir;
    final ranges = <String?>[];
    var cut = 0;
    setUp(() async {
      bytes = List.generate(900000, (_) => Random(1).nextInt(256));
      dir = Directory.systemTemp.createTempSync('baixar');
      ranges.clear();
      cut = 0;
      http = await HttpServer.bind('127.0.0.1', 0);
      http.listen((r) async {
        final range = r.headers.value('range'), from = range == null ? 0 : int.parse(RegExp(r'\d+').firstMatch(range)!.group(0)!);
        ranges.add(range);
        r.response.statusCode = range == null ? 200 : 206;
        r.response.contentLength = bytes.length - from;
        if (cut-- > 0) {
          final s = await r.response.detachSocket();
          s.add(bytes.sublist(from, from + 300000));
          await s.flush();
          return s.destroy();
        }
        r.response.add(bytes.sublist(from));
        await r.response.close();
      });
    });
    tearDown(() async {
      await http.close(force: true);
      dir.deleteSync(recursive: true);
    });

    test('retoma depois de cair e confere o arquivo', () async {
      cut = 1;
      final f = fileOf('m.gguf', bytes), d = Downloader(dir, urlOf: (_) => 'http://127.0.0.1:${http.port}/m');
      var last = 0;
      await d.fetch(f, onBytes: (n) => last = n);
      expect(last, bytes.length);
      expect(ranges.length, 2);
      expect(ranges.last, startsWith('bytes='));
      expect(d.has(f), isTrue);
      expect(d.part(f).existsSync(), isFalse);
    });

    test('arquivo adulterado é recusado e apagado', () async {
      final good = fileOf('m.gguf', bytes), f = ModelFile('m.gguf', 'x', good.size, 'f' * 64), d = Downloader(dir, urlOf: (_) => 'http://127.0.0.1:${http.port}/m');
      await expectLater(d.fetch(f, onBytes: (_) {}), throwsA(isA<AiError>()));
      expect(dir.listSync(), isEmpty);
    });
  });

  test('apagar um modelo mantém as partes usadas por outro', () async {
    final b = await testBoot();
    fakeModel(b, 'ace-q4');
    fakeModel(b, 'ace-q6');
    b.downloader.delete(modelById('ace-q6')!);
    expect(b.downloader.ready(modelById('ace-q4')!), isTrue);
    b.downloader.delete(modelById('ace-q4')!);
    expect(b.paths.models.listSync(), isEmpty);
    expect(b.downloader.missing(modelById('ace-q4')!.files), modelById('ace-q4')!.size);
    await b.db.db.close();
  });
}

