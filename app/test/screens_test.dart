import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora_ai/ai/engines.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/main.dart';
import 'package:sonora_ai/ui/chat.dart';
import 'package:sonora_ai/ui/models_ui.dart';

import 'helpers.dart';

/// Abre cada tela em vários tamanhos, temas e tamanhos de letra. Estouro de layout reprova o teste.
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

  Future<(Boot, String)> seeded(WidgetTester t, {Map<String, String> settings = const {'ready': '1'}, int ramMb = 7600, bool models = true}) async {
    mockPlugins();
    return (await t.runAsync(() async {
      final b = await testBoot(settings: settings, on: device(ramMb: ramMb)), id = await b.db.createProject('Férias do Analista de TI com um nome bem comprido');
      if (models) {
        fakeModel(b, 'ace-q4');
        fakeModel(b, 'gemma-e2b');
      }
      await b.db.addMessage(id, 'user', 'Crie uma música engraçada sobre um analista de TI saindo de férias');
      await b.db.addMessage(id, 'assistant', 'Escrevi esta. Quer mudar algo ou posso gerar a música?', draft: draft);
      await b.db.updateLastDraft(id, draft);
      await b.db.saveTask(const GenTask(id: 'falhou', projectId: 'x', status: 'failed', error: 'Faltou memória no celular.', request: draft, createdAt: 2));
      await b.db.addMessage(id, 'task', '', taskId: 'falhou');
      await b.db.saveTask(const GenTask(id: 'agora', projectId: 'x', status: 'generating', request: draft, createdAt: 2));
      await b.db.addMessage(id, 'task', '', taskId: 'agora');
      await b.db.insertSong(song('s1', title: 'Uma música com título muito longo para caber em uma linha só', genre: 'Sertanejo universitário', project: id));
      await b.db.addMessage(id, 'task', '', taskId: 's1');
      await b.db.addMessage(id, 'model', 'lyrics');
      await b.db.addMessage(id, 'error', 'A letra não saiu direito desta vez. Tente de novo ou conte a ideia com mais detalhes.');
      return (b, id);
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

  Studio studio(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(MaterialApp))).read(studioProvider.notifier);

  Future<void> scrollAll(WidgetTester t) async {
    final s = find.byType(Scrollable).evaluate().where((e) => (e.widget as Scrollable).axisDirection != AxisDirection.right);
    if (s.isEmpty) return;
    for (var i = 0; i < 6; i++) {
      await t.drag(find.byWidget(s.first.widget), const Offset(0, 350), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  const sizes = [(Size(360, 640), 1.0), (Size(412, 915), 1.0), (Size(320, 600), 1.6), (Size(840, 1100), 1.3), (Size(740, 360), 1.0)];
  for (final (size, text) in sizes) {
    for (final theme in ['dark', 'light']) {
      testWidgets('telas em ${size.width.round()}x${size.height.round()} letra $text $theme', (t) async {
        final (b, id) = await seeded(t, settings: {'ready': '1', 'theme': theme});
        await open(t, b, size, text: text);
        expect(find.text('Que música vamos fazer?'), findsOneWidget);
        final ref = ProviderScope.containerOf(t.element(find.byType(ChatScreen)));
        ref.read(openProjectProvider.notifier).open(id);
        final s = studio(t);
        // ignore: invalid_use_of_protected_member
        s.state = s.state.copy(generating: () => 'agora', progress: const Progress(0.4, 'Criando a música'), startedAt: 1);
        await settle(t);
        await scrollAll(t);
        // ignore: invalid_use_of_protected_member
        s.state = s.state.copy(generating: () => null, composing: () => id, partial: 'Letra:\n$lyrics');
        await settle(t);
        // ignore: invalid_use_of_protected_member
        s.state = s.state.copy(composing: () => null, queue: ['ace-q6', 'qwen-2b'], got: {'acestep-v15-turbo-Q6_K.gguf': 900000000});
        await settle(t);
        await t.tap(find.byKey(const Key('menu')));
        await settle(t);
        for (final page in ['Minhas músicas', 'Conversas', 'Modelos de IA', 'Sobre e atualizações']) {
          if (find.text('Tema').evaluate().isEmpty) {
            await t.tap(find.byKey(const Key('menu')));
            await settle(t);
          }
          await t.ensureVisible(find.text(page).last);
          await settle(t);
          await t.tap(find.text(page).last);
          await settle(t);
          expect(find.byType(BackButton), findsOneWidget, reason: page);
          await t.drag(find.byType(ListView).last, const Offset(0, -900), warnIfMissed: false);
          await settle(t);
          await t.tap(find.byType(BackButton));
          await settle(t);
        }
        expect(t.takeException(), isNull);
        await close(t);
      });
    }

    testWidgets('primeira abertura em ${size.width.round()}x${size.height.round()} letra $text', (t) async {
      final (b, _) = await seeded(t, settings: {}, models: false);
      await open(t, b, size, text: text);
      expect(find.byType(SetupScreen), findsOneWidget);
      expect(find.byKey(const Key('baixar')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('depois')));
      await t.tap(find.byKey(const Key('depois')));
      await settle(t);
      expect(find.byType(ChatScreen), findsOneWidget);
      await close(t);
    });
  }

  testWidgets('recomenda conforme o celular e explica quando não dá', (t) async {
    final (b, _) = await seeded(t, settings: {}, models: false);
    await open(t, b, const Size(412, 915));
    expect(find.textContaining('Leve'), findsOneWidget);
    expect(find.textContaining('Gemma 4'), findsOneWidget);
    await t.ensureVisible(find.byType(Switch));
    await t.tap(find.byType(Switch));
    await settle(t);
    expect(find.textContaining('Gemma 4'), findsNothing);
    await close(t);
    final (weak, _) = await seeded(t, settings: {}, models: false, ramMb: 2700);
    await open(t, weak, const Size(412, 915));
    expect(find.textContaining('não tem memória suficiente'), findsOneWidget);
    expect(find.byKey(const Key('baixar')), findsNothing);
    await close(t);
  });

  testWidgets('sem o modelo de letras, a conversa oferece o download', (t) async {
    final (b, _) = await seeded(t, models: false);
    final id = (await t.runAsync(() async {
      final id = await b.db.createProject('x');
      await b.db.addMessage(id, 'user', 'Um funk');
      await b.db.addMessage(id, 'model', 'lyrics');
      return id;
    }))!;
    await open(t, b, const Size(320, 600), text: 1.6);
    ProviderScope.containerOf(t.element(find.byType(ChatScreen))).read(openProjectProvider.notifier).open(id);
    await settle(t);
    expect(find.byKey(const Key('baixar_modelo')), findsOneWidget);
    expect(find.textContaining('Baixar Gemma 4 E2B (2,8 GB)'), findsOneWidget);
    await close(t);
  });

  testWidgets('editar a letra e escolher o estilo pelo cartão', (t) async {
    final (b, id) = await seeded(t);
    await open(t, b, const Size(412, 915));
    ProviderScope.containerOf(t.element(find.byType(ChatScreen))).read(openProjectProvider.notifier).open(id);
    await settle(t);
    await t.scrollUntilVisible(find.byKey(const Key('estilo')), 200, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(find.byKey(const Key('estilo')));
    await settle(t);
    await t.tap(find.byKey(const Key('estilo')));
    await settle(t);
    await t.tap(find.text('Samba').last);
    await settle(t);
    expect((await t.runAsync(() => b.db.project(id)))!.draft.genre, 'Samba');
    await t.ensureVisible(find.byKey(const Key('editar')));
    await t.tap(find.byKey(const Key('editar')));
    await settle(t);
    await t.enterText(find.byKey(const Key('titulo')), 'Novo nome');
    await t.tap(find.byKey(const Key('salvar')));
    await settle(t);
    final d = (await t.runAsync(() => b.db.project(id)))!.draft;
    expect((d.title, d.genre, d.lyrics), ('Novo nome', 'Samba', lyrics));
    await close(t);
  });

  testWidgets('alvos de toque, rótulos e contraste', (t) async {
    final handle = t.ensureSemantics();
    for (final theme in ['dark', 'light']) {
      final (b, id) = await seeded(t, settings: {'ready': '1', 'theme': theme});
      await open(t, b, const Size(412, 915));
      ProviderScope.containerOf(t.element(find.byType(ChatScreen))).read(openProjectProvider.notifier).open(id);
      await settle(t);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));
      await close(t);
    }
    handle.dispose();
  });
}
