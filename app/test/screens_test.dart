import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/main.dart';

import 'helpers.dart';

/// Abre cada tela em vários tamanhos, temas e tamanhos de letra. Texto cortado ou estouro de layout reprova o teste.
void main() {
  setUpAll(() async {
    for (final (family, files) in [('Sora', ['Sora-600', 'Sora-700']), ('Figtree', ['Figtree-400', 'Figtree-500', 'Figtree-600', 'Figtree-700'])]) {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(File('assets/fonts/$f.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      }
      await l.load();
    }
  });

  Future<(Boot, String)> seeded(WidgetTester t, {bool empty = false, Map<String, String> settings = const {'onboarded': '1'}}) async {
    mockPlugins();
    return (await t.runAsync(() async {
      final b = await testBoot(settings: settings);
      final p = await b.db.createProject(title: 'Férias do Analista de TI com um nome bem comprido', draft: draft);
      if (empty) {
        await b.db.db.delete('projects');
        return (b, p.id);
      }
      await b.db.addLyricsVersion(p.id, 'Primeira', lyrics);
      await b.db.addMessage(p.id, 'user', 'Crie uma música engraçada sobre um analista de TI saindo de férias');
      await b.db.addMessage(p.id, 'assistant', 'Fiz um funk bem-humorado. O que achou?', draft: draft);
      await b.db.addMessage(p.id, 'error', 'O servidor demorou demais para responder.');
      for (final (i, s) in [('Versão Funk', 'Funk brasileiro'), ('Versão Sertanejo com título muito longo para caber', 'Sertanejo universitário'), ('Trap', 'Trap')].indexed) {
        await b.db.insertSong(song('s$i', title: s.$1, genre: s.$2, daysAgo: i, favorite: i < 2, project: p.id, version: i + 1));
      }
      await b.db.insertSong(song('lixo', title: 'Na lixeira'));
      await b.db.updateSong('lixo', {'deleted_at': 5});
      await b.db.addToPlaylist(await b.db.savePlaylist('Churrasco de domingo'), 's0');
      await b.db.saveTask(GenTask(id: 't1', projectId: p.id, serverId: '', provider: 'ace_step', status: 'generating', request: draft, createdAt: 1));
      await b.db.saveTask(GenTask(id: 't2', projectId: p.id, serverId: '', provider: 'eleven_music', status: 'failed', error: 'Faltam créditos na sua conta da ElevenLabs para esta música.', maybeCharged: true, request: draft, createdAt: 2));
      return (b, p.id);
    }))!;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> open(WidgetTester t, Boot b, Size size, {double text = 1}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(sonora(b));
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  void go(WidgetTester t, String path) => (t.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig! as GoRouter).go(path);

  for (final (name, size, text, theme) in [('pequeno', const Size(320, 640), 1.0, 'dark'), ('comum', const Size(384, 832), 1.0, 'light'), ('letra grande', const Size(384, 832), 1.6, 'dark'), ('deitado', const Size(832, 384), 1.0, 'light')]) {
    testWidgets('todas as telas cabem: $name', (t) async {
      final (b, id) = await seeded(t, settings: {'onboarded': '1', 'theme': theme});
      await open(t, b, size, text: text);
      for (final path in [
        '/', '/criar', '/biblioteca', '/projetos', '/configuracoes', '/projeto/$id', '/projeto/$id?aba=historico', '/projeto/$id/chat', '/projeto/$id/letra', '/projeto/$id/avancado', '/projeto/$id/gerar',
        '/musica/s0', '/capa/s0', '/sincronizar/s0', '/comparar/s0/s1', '/lixeira', '/player', '/ajustes/aparencia', '/ajustes/ia', '/ajustes/servidores', '/ajustes/servidor', '/ajustes/armazenamento', '/ajustes/diagnostico', '/ajustes/privacidade', '/ajustes/sobre', '/nao-existe',
      ]) {
        go(t, path);
        await settle(t);
        expect(t.takeException(), isNull, reason: '$name: $path');
        final lists = find.byType(Scrollable);
        if (lists.evaluate().isNotEmpty) {
          await t.drag(lists.first, const Offset(0, -1500), warnIfMissed: false);
          await settle(t);
          expect(t.takeException(), isNull, reason: '$name: $path (rolado)');
        }
      }
      await close(t);
    });
  }

  testWidgets('primeira execução até a tela inicial sem servidor', (t) async {
    final (b, _) = await seeded(t, empty: true, settings: {});
    await open(t, b, const Size(384, 832));
    expect(find.text('Sonora AI'), findsOneWidget);
    await t.tap(find.byKey(const Key('continuar')));
    await settle(t);
    await t.tap(find.byKey(const Key('tema_dark')));
    await settle(t);
    expect(Theme.of(t.element(find.text('Escuro'))).brightness, Brightness.dark);
    await t.tap(find.byKey(const Key('continuar')));
    await settle(t);
    await t.tap(find.byKey(const Key('modo_cloud')));
    await settle(t);
    await t.tap(find.byKey(const Key('continuar')));
    await settle(t);
    await t.enterText(find.byKey(const Key('campo_url')), 'http://sonora.exemplo.com');
    await t.tap(find.byKey(const Key('conectar')));
    await settle(t);
    expect(find.textContaining('https://'), findsWidgets);
    await t.tap(find.byKey(const Key('sem_servidor')));
    await settle(t);
    expect(find.byKey(const Key('criar_musica')), findsOneWidget);
    expect(find.textContaining('Conecte um servidor'), findsOneWidget);
    expect((await t.runAsync(b.db.settings))!['onboarded'], '1');
    await close(t);
  });

  testWidgets('editor: salva sozinho, desfaz, adiciona parte e guarda versão', (t) async {
    final (b, id) = await seeded(t);
    await open(t, b, const Size(384, 832));
    go(t, '/projeto/$id/letra');
    await settle(t);
    await t.enterText(find.byKey(const Key('editor_letra')), 'Letra nova');
    await t.pump(const Duration(milliseconds: 700));
    await settle(t);
    expect((await t.runAsync(() => b.db.project(id)))!.draft.lyrics, 'Letra nova');
    expect(find.textContaining('10 de 6000'), findsOneWidget);
    await t.tap(find.byKey(const Key('desfazer')));
    await settle(t);
    expect((await t.runAsync(() => b.db.project(id)))!.draft.lyrics, lyrics);
    await t.tap(find.byKey(const Key('refazer')));
    await t.tap(find.byKey(const Key('adicionar_parte')));
    await settle(t);
    await t.tap(find.text('Ponte'));
    await t.pump(const Duration(milliseconds: 700));
    await settle(t);
    expect((await t.runAsync(() => b.db.project(id)))!.draft.lyrics, 'Letra nova\n\n[Ponte]\n');
    await t.tap(find.byKey(const Key('salvar_versao')));
    await settle(t);
    await t.tap(find.text('Salvar'));
    await settle(t);
    expect(await t.runAsync(() => b.db.lyricsVersions(id)), hasLength(2));
    await close(t);
  });

  testWidgets('modo avançado guarda as escolhas', (t) async {
    final (b, id) = await seeded(t);
    await open(t, b, const Size(384, 832));
    go(t, '/projeto/$id/avancado');
    await settle(t);
    await t.enterText(find.byKey(const Key('campo_title')), 'Novo título');
    await t.tap(find.byKey(const Key('genero')));
    await settle(t);
    await t.enterText(find.widgetWithText(TextField, 'Pesquisar'), 'sámba');
    await settle(t);
    await t.tap(find.widgetWithText(ListTile, 'Samba'));
    await settle(t);
    await t.scrollUntilVisible(find.text('Sem vocais'), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Sem vocais'));
    await settle(t);
    final d = (await t.runAsync(() => b.db.project(id)))!.draft;
    expect((d.title, d.genre, d.instrumental, d.bpm), ('Novo título', 'Samba', true, 130));
    expect(find.byKey(const Key('abrir_letra')), findsNothing);
    await close(t);
  });
}
