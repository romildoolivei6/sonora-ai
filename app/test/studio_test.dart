import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonora_ai/data/api.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/data/state.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeServer server;
  late Boot boot;
  late ProviderContainer c;
  Studio studio() => c.read(studioProvider);

  setUp(() async {
    HttpOverrides.global = null; // o ambiente de testes do Flutter bloqueia a rede por padrão
    mockPlugins();
    server = await FakeServer.start();
    boot = await testBoot(servers: [server.config], session: server.session);
    c = containerFor(boot);
    c.listen(serverProvider, (_, _) {});
  });
  tearDown(() async {
    studio().pause();
    c.dispose();
    await server.http.close(force: true);
  });

  Future<void> until(Future<bool> Function() ok) async {
    for (var i = 0; i < 200; i++) {
      if (await ok()) return;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    fail('tempo esgotado');
  }

  test('gera, baixa e guarda a música', () async {
    await studio().resume();
    expect(c.read(musicProblemProvider), isNull);
    final p = await boot.db.createProject(draft: draft);
    await studio().submit(p.id, draft, c.read(chosenProvider('music'))!);
    await until(() async => (await boot.db.songs()).any((s) => s.offline));
    final s = (await boot.db.songs()).single;
    expect((s.title, s.projectId, s.serverId, s.genre), ('Férias do TI', p.id, 's1', 'Funk brasileiro'));
    expect(File(boot.paths.audio(s.file!)).readAsBytesSync(), [1, 2, 3, 4]);
    expect(File(boot.paths.cover(s.cover!)).lengthSync(), greaterThan(1000));
    expect((await boot.db.task(s.taskId))!.status, 'completed');
    expect(c.read(noticesProvider)!.text, contains('está pronta'));
    expect((await boot.db.messages(p.id)).single.taskId, s.taskId);
  });

  test('queda de rede no envio não duplica o pedido', () async {
    await studio().resume();
    server.dropPosts = 1;
    final p = await boot.db.createProject(draft: draft);
    final t = await studio().submit(p.id, draft, c.read(chosenProvider('music'))!);
    expect((await boot.db.task(t.id))!.status, 'sending');
    await studio().syncTasks();
    expect((await boot.db.task(t.id))!.status, 'completed');
    expect(server.tasks, hasLength(1));
    expect(server.calls.where((x) => x == 'POST /generations'), hasLength(1));
  });

  test('pedido antigo que nunca chegou falha sem ser enviado tarde', () async {
    await boot.db.saveTask(const GenTask(id: 't', projectId: 'p', serverId: 's1', provider: 'ace_step', status: 'sending', request: draft, createdAt: 1));
    await studio().resume();
    final t = (await boot.db.task('t'))!;
    expect(t.status, 'failed');
    expect(t.error, contains('Nada foi cobrado'));
    expect(server.calls, isNot(contains('POST /generations')));
  });

  test('recusa do servidor aparece na tarefa', () async {
    await studio().resume();
    server.failWith = 422;
    final p = await boot.db.createProject(draft: draft);
    final t = await studio().submit(p.id, draft, c.read(chosenProvider('music'))!);
    expect((t.status, t.error), ('failed', 'Recusado'));
  });

  test('tarefa é retomada depois de fechar o aplicativo', () async {
    await studio().resume();
    server.status = 'generating';
    final p = await boot.db.createProject(draft: draft);
    final t = await studio().submit(p.id, draft, c.read(chosenProvider('music'))!);
    expect(t.status, 'generating');
    studio().pause();
    c.dispose();
    server.status = 'completed';
    c = containerFor(Boot(db: boot.db, paths: boot.paths, player: boot.player, tokens: boot.tokens, settings: boot.settings, servers: [server.config], session: server.session));
    c.listen(serverProvider, (_, _) {});
    await studio().resume();
    expect((await boot.db.task(t.id))!.status, 'completed');
  });

  test('download interrompido não deixa arquivo quebrado', () async {
    c.read(settingsProvider.notifier).set('auto_download', 'off');
    server.truncate = true;
    await studio().resume();
    final p = await boot.db.createProject(draft: draft);
    await studio().submit(p.id, draft, c.read(chosenProvider('music'))!);
    final s = (await boot.db.songs()).single;
    await expectLater(studio().download(s), throwsA(isA<ApiError>()));
    expect(Directory('${boot.paths.docs}/audio').listSync(), isEmpty);
    expect((await boot.db.songs()).single.offline, isFalse);
    server.truncate = false;
    expect((await studio().download(s)).offline, isTrue);
  });

  test('renova a sessão uma única vez com pedidos simultâneos', () async {
    server.access = 'novo';
    final api = c.read(serverProvider.notifier).api!;
    await Future.wait([for (var i = 0; i < 5; i++) api.providers()]);
    expect(server.refreshes, 1);
    expect((boot.tokens as MemoryTokens).data['sessao_s1'], contains(server.refresh));
  });

  test('sessão encerrada pede novo acesso', () async {
    server.access = 'novo';
    server.refresh = 'outro';
    await studio().resume();
    expect(c.read(serverProvider).session, isNull);
    expect(c.read(musicProblemProvider), contains('Entre na sua conta'));
  });

  test('conversa atualiza o rascunho e guarda erro com nova tentativa', () async {
    await studio().resume();
    final p = await boot.db.createProject(draft: const Composition(versions: 2));
    await studio().send(p.id, 'Um funk de TI');
    final saved = (await boot.db.project(p.id))!;
    expect((saved.title, saved.draft.lyrics, saved.draft.versions), ('Férias do TI', lyrics, 2));
    expect((await boot.db.lyricsVersions(p.id)).single.label, 'Um funk de TI');
    server.failWith = 502;
    await studio().send(p.id, 'Mude');
    expect((await boot.db.messages(p.id)).last.role, 'error');
    server.failWith = null;
    server.chat = {'reply': 'Pronto', 'draft': null};
    await studio().send(p.id, '');
    expect((await boot.db.messages(p.id)).map((m) => m.role), ['user', 'assistant', 'user', 'assistant']);
  });

  test('apagar de vez sem internet apaga no servidor na volta', () async {
    await studio().resume();
    final p = await boot.db.createProject(draft: draft);
    await studio().submit(p.id, draft, c.read(chosenProvider('music'))!);
    await until(() async => (await boot.db.songs()).any((s) => s.offline));
    final s = (await boot.db.songs()).single, port = server.http.port;
    await server.http.close(force: true);
    await studio().erase(s);
    expect(await boot.db.songs(), isEmpty);
    expect(File(boot.paths.audio(s.file!)).existsSync(), isFalse);
    final old = server;
    server = FakeServer()..http = await HttpServer.bind('127.0.0.1', port);
    server.tasks.addAll(old.tasks);
    server.http.listen(server.handle);
    await studio().syncLibrary();
    expect(server.deleted, {s.id});
    expect(await boot.db.songs(), isEmpty);
  });

  test('projetos: a versão mais nova vence nos dois sentidos', () async {
    final mine = await boot.db.createProject(title: 'Do aparelho', draft: draft);
    server.projects['r'] = {'id': 'r', 'title': 'Do servidor', 'updated_at': 10, 'deleted': false, 'data': {'draft': draft.toJson(), 'created_at': 5, 'lyrics': [{'id': 'l', 'label': 'v', 'content': 'x', 'created_at': 5}]}};
    await studio().resume();
    await until(() async => server.projects.containsKey(mine.id));
    expect((await boot.db.projects()).map((p) => p.title), containsAll(['Do aparelho', 'Do servidor']));
    expect(await boot.db.lyricsVersions('r'), hasLength(1));
    server.projects[mine.id] = {...server.projects[mine.id]!, 'deleted': true, 'updated_at': mine.updatedAt + 1000, 'data': <String, dynamic>{}};
    await studio().syncProjects();
    expect((await boot.db.projects()).map((p) => p.title), ['Do servidor']);
  });

  test('trocar para servidor desligado explica o problema', () async {
    await server.http.close(force: true);
    await studio().resume();
    expect(c.read(musicProblemProvider), contains('Não consegui falar com o servidor'));
    expect(c.read(chosenProvider('music')), isNull);
  });
}
