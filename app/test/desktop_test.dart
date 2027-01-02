import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora_ai/ai/engines.dart';
import 'package:sonora_ai/ai/models.dart';
import 'package:sonora_ai/core/platform.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/main.dart';
import 'package:sonora_ai/ui/desktop/shell.dart';
import 'package:sonora_ai/ui/panel_state.dart';

import 'helpers.dart';

const rtx = '  Vulkan0: NVIDIA GeForce RTX 3060 (12288 MiB, 11500 MiB free)', uhd = '  Vulkan1: Intel(R) UHD Graphics 770 (16000 MiB, 15000 MiB free)';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  setUp(() {
    debugDesktop = true;
    mockPlugins();
    downloadsDir = Directory.systemTemp.createTempSync('baixadas').path;
    picked = '';
  });
  tearDown(() => debugDesktop = null);

  Future<(ProviderContainer, Studio)> start({String music = '', String gpus = '', String wrong = 'false', Map<String, String> settings = const {'ready': '1'}, List<String> models = const ['ace-q4', 'gemma-e2b', 'lm-17b'], int ramMb = 16000}) async {
    final b = await testBoot(settings: settings, on: device(ramMb: ramMb, libDir: fakeEngines(music: music, gpus: gpus, wrong: wrong).path)), c = containerFor(b);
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

  group('placa de vídeo', () {
    test('lê a lista do motor e ignora as emuladas', () {
      final g = Gpu.parse('Available devices:\n$rtx\n$uhd\n  Vulkan2: llvmpipe (LLVM 19.1, 256 bits) (16000 MiB, 16000 MiB free)');
      expect(g.map((x) => (x.id, x.vramMb, x.integrated, x.software)), [('Vulkan0', 12288, false, false), ('Vulkan1', 16000, true, false), ('Vulkan2', 16000, false, true)]);
      expect(const Gpu('a', 'AMD Radeon(TM) Graphics', 1).integrated, isTrue);
      expect(const Gpu('a', 'AMD Radeon RX 7600', 1).integrated, isFalse);
      expect(const Gpu('a', 'Intel(R) Arc(TM) A750 Graphics', 1).integrated, isFalse);
    });

    test('automático usa a dedicada, e depois o que foi mais rápido no teste', () async {
      final (c, s) = await start(gpus: '$rtx\n$uhd');
      expect(s.gpus, isNull);
      await s.refreshGpus();
      expect(s.gpu!.id, 'Vulkan0');
      await c.read(settingsProvider.notifier).set('tested', jsonEncode({'CPU': 9, 'Vulkan0': 20, 'Vulkan1': 30}));
      expect(s.gpu, isNull);
      await c.read(settingsProvider.notifier).set('processing', 'Vulkan1');
      expect(s.gpu!.id, 'Vulkan1');
      await c.read(settingsProvider.notifier).set('processing', 'cpu');
      expect(s.device.gpu, isNull);
    });

    test('recomendação acompanha a memória da placa', () {
      String? best(int vram, [ModelKind k = ModelKind.music]) => device(ramMb: 16000).using(gpu: Gpu('v', 'x', vram)).best(k)?.id;
      expect((best(3000), best(4096), best(6144), best(8192)), ('ace-q4', 'ace-q8', 'ace-xl-q4', 'ace-xl-q8'));
      expect(device(ramMb: 7900).best(ModelKind.music)!.id, 'ace-q8', reason: 'no processador, sem os lentos');
      expect(device(ramMb: 16000).best(ModelKind.lyrics)!.id, 'gemma-e4b');
      expect(device(ramMb: 32000).using(gpu: const Gpu('v', 'x', 12288)).best(ModelKind.lyrics)!.id, 'gemma-12b');
      expect(device(ramMb: 7900).best(ModelKind.lyrics)!.id, 'gemma-e2b');
    });

    test('o motor recebe a placa ou o processador escolhido', () async {
      final (c, s) = await start(gpus: rtx);
      await s.refreshGpus();
      // Escolhida pela pessoa: no automático, dois motores de mentira igualmente rápidos dão empate.
      await c.read(settingsProvider.notifier).set('processing', 'Vulkan0');
      final id = await s.db.createProject('x');
      String args() => File('${s.paths.cache}/musica/argumentos.txt').readAsStringSync();
      await s.generate(id, draft);
      expect(args(), contains('--device Vulkan0'));
      await c.read(settingsProvider.notifier).set('processing', 'cpu');
      await s.generate(id, draft);
      expect(args(), contains('--device CPU'));
      expect(nativeCalls.where((m) => m.method == 'guard'), isNotEmpty, reason: 'os motores terminam junto com o aplicativo');
    });

    test('teste de velocidade mede as opções e guarda', () async {
      final (c, s) = await start(gpus: rtx);
      await s.refreshGpus();
      await s.testSpeed();
      expect(s.tested.keys, {'CPU', 'Vulkan0'});
      expect(c.read(studioProvider).testing, isNull);
      expect(await s.db.songs(), isEmpty);
      expect(s.broken, isEmpty);
    });

    test('som errado no modo rápido mantém o modo seguro', () async {
      final (c, s) = await start(gpus: rtx, wrong: r'[ -z "$GGML_VK_DISABLE_COOPMAT" ]');
      await s.refreshGpus();
      await s.testSpeed();
      expect(s.tested.keys, contains('Vulkan0'));
      expect(c.read(settingsProvider)['fast_Vulkan0'], '0');
    });

    test('placa que cria som errado sai do automático', () async {
      final (_, s) = await start(gpus: rtx, wrong: 'true');
      await s.refreshGpus();
      expect(s.gpu!.id, 'Vulkan0');
      await s.testSpeed();
      expect(s.broken, ['Vulkan0']);
      expect(s.gpu, isNull);
    });

    test('compara o som de dois arquivos', () {
      final a = wav((i) => 9000 * sin(i / 9)), b = wav((i) => 9000 * sin(i / 9) + 1500 * sin(i / 3)), c = wav((i) => 9000 * sin(i * i / 7777));
      expect(similarity(a, a), closeTo(1, 1e-6));
      expect(similarity(a, b), greaterThan(0.9));
      expect(similarity(a, c).abs(), lessThan(0.1));
      expect(similarity(a, wav((_) => 0)), 0);
    });

    test('falta de memória de vídeo é explicada', () {
      expect(explainExit(1, ['ggml_vulkan: Device memory allocation of size 1 failed.', 'vk::Device::allocateMemory: ErrorOutOfDeviceMemory'], gpu: true), contains('memória na placa'));
    });
  });

  test('várias versões, em WAV, com arranjador', () async {
    final (c, s) = await start(settings: {'ready': '1', 'versions': '3', 'format': 'wav24', 'planner': '1'});
    final id = await s.db.createProject('x');
    await s.generate(id, draft.withFields({'fixed_seed': 10, 'key': 'A minor', 'quality': 2}), count: s.versions);
    final songs = await s.db.songs();
    expect(songs.map((x) => x.params.seed).toSet(), {10, 11, 12});
    expect(songs.every((x) => x.file!.endsWith('.wav')), isTrue);
    final req = jsonDecode(File('${s.paths.cache}/musica/pedido.json').readAsStringSync()) as Map;
    expect((req['keyscale'], req['inference_steps'], req['output_format'], req['lm_model']), ('A minor', 12, 'wav24', 'acestep-5Hz-lm-1.7B-Q8_0.gguf'));
    expect(c.read(studioProvider).pending, 0);

    final a = await s.save(songs.first), b = await s.save(songs.first);
    expect((a.endsWith('Férias do TI.wav'), b.endsWith('Férias do TI (2).wav')), (true, true));
    expect(File(b).existsSync(), isTrue);
  });

  test('cancelar interrompe também as versões que faltam', () async {
    final (c, s) = await start(music: 'sleep 20');
    final id = await s.db.createProject('x'), run = s.generate(id, draft, count: 4);
    while (c.read(studioProvider).progress.fraction < 0.3) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    s.cancelGeneration();
    await run;
    expect((await s.db.tasks()).length, 1);
  });

  test('refazer trecho e mudar estilo partem do áudio original', () async {
    final (c, s) = await start();
    final id = await s.db.createProject('x');
    await s.generate(id, draft.withFields({'duration_s': 30}));
    final original = (await s.db.songs()).single;
    Future<Map<dynamic, dynamic>> request() async {
      while (c.read(studioProvider).busy || (await s.db.tasks()).any((t) => t.active)) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      return jsonDecode(File('${s.paths.cache}/musica/pedido.json').readAsStringSync()) as Map;
    }

    await s.alter(original, {'task': 'repaint', 'start': 5, 'end': 12});
    var r = await request();
    expect((r['task_type'], r['repainting_start'], r['repainting_end'], r['duration']), ('repaint', 5, 12, 30));
    expect(File('${s.paths.cache}/musica/argumentos.txt').readAsStringSync(), contains('--src-audio ${s.paths.audio(original.file!)}'));
    await s.db.deleteProject(id);
    await s.alter(original, {'task': 'cover-nofsq', 'strength': 0.4}, changes: {'genre': 'Forró', 'bpm': null});
    r = await request();
    expect((r['task_type'], r['audio_cover_strength']), ('cover-nofsq', 0.4));
    expect(r['caption'], contains('forró'));
    expect((await s.db.songs()).length, 3);
    final last = (await s.db.songs()).first;
    await s.delete(original);
    await s.generate(last.projectId, last.params);
    expect((await s.db.tasks()).first.error, contains('apagada'));
  });

  test('mudar a pasta dos modelos leva os arquivos', () async {
    final (_, s) = await start(models: []);
    File('${(s.downloader.dir..createSync(recursive: true)).path}/vae-BF16.gguf').writeAsStringSync('modelo');
    final to = Directory.systemTemp.createTempSync('nova'), from = s.downloader.dir;
    await s.moveModels(to.path);
    expect(File('${to.path}/vae-BF16.gguf').readAsStringSync(), 'modelo');
    expect(from.listSync(), isEmpty);
    expect(s.downloader.dir.path, to.path);
  });

  group('telas', () {
    setUpAll(() async {
      for (final (family, files) in [('Sora', ['Sora-600', 'Sora-700']), ('Figtree', ['Figtree-400', 'Figtree-500', 'Figtree-600', 'Figtree-700'])]) {
        final l = FontLoader(family);
        for (final f in files) {
          l.addFont(File('assets/fonts/$f.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
        }
        await l.load();
      }
    });

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await t.pump(const Duration(milliseconds: 120));
      }
    }

    Future<(Boot, String)> open(WidgetTester t, Size size, Map<String, String> settings) async {
      final gpus = jsonEncode([const Gpu('Vulkan0', 'NVIDIA GeForce RTX 3060', 12288).toJson(), const Gpu('Vulkan1', 'Intel(R) UHD Graphics 770', 16000).toJson()]);
      final (b, id) = (await t.runAsync(() async {
        final b = await testBoot(settings: {'gpus': gpus, 'tested': '{"CPU": 61, "Vulkan0": 7.4}', ...settings}, on: device(ramMb: 32000)), id = await b.db.createProject('Férias do Analista de TI com um nome bem comprido');
        for (final m in ['ace-q8', 'gemma-12b', 'lm-17b']) {
          fakeModel(b, m);
        }
        await b.db.addMessage(id, 'user', 'Crie uma música engraçada sobre um analista de TI');
        await b.db.addMessage(id, 'assistant', 'Escrevi esta.', draft: draft);
        await b.db.updateLastDraft(id, draft);
        for (var i = 0; i < 3; i++) {
          await b.db.insertSong(song('s$i', title: i == 0 ? 'Uma música com um título muito longo para caber na tabela' : 'Música $i', genre: 'Sertanejo universitário', project: id, daysAgo: i));
        }
        await b.db.addMessage(id, 'task', '', taskId: 's1');
        return (b, id);
      }))!;
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(sonora(b));
      await settle(t);
      return (b, id);
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 20));
    }

    for (final (size, zoom) in [(const Size(980, 640), '1.0'), (const Size(1280, 800), '1.0'), (const Size(1920, 1080), '1.0'), (const Size(1100, 700), '1.4')]) {
      for (final theme in ['dark', 'light']) {
        testWidgets('todas as partes em ${size.width.round()}x${size.height.round()}, letra $zoom, $theme', (t) async {
          final (b, id) = await open(t, size, {'ready': '1', 'theme': theme, 'zoom': zoom});
          expect(find.byType(DesktopShell), findsOneWidget);
          final ref = ProviderScope.containerOf(t.element(find.byType(DesktopShell)));
          ref.read(openProjectProvider.notifier).open(id);
          await settle(t);
          for (final tab in [0, 1, null]) {
            ref.read(panelProvider.notifier).show(tab);
            await settle(t);
          }
          ref.read(panelProvider.notifier).show(0);
          final s = ref.read(studioProvider.notifier);
          // ignore: invalid_use_of_protected_member
          s.state = s.state.copy(testing: () => 'NVIDIA GeForce RTX 3060', progress: const Progress(0.4, 'Criando a música'));
          for (final p in Section.values) {
            ref.read(sectionProvider.notifier).open(p);
            await settle(t);
            final lists = find.byType(ListView).evaluate();
            if (lists.isNotEmpty) await t.drag(find.byWidget(lists.last.widget), const Offset(0, -1500), warnIfMissed: false);
            await settle(t);
            expect(t.takeException(), isNull, reason: p.name);
          }
          await close(t);
          await t.runAsync(b.db.db.close);
        });
      }
    }

    testWidgets('pesquisa, ordem, diálogos e atalhos', (t) async {
      final (_, id) = await open(t, const Size(1280, 800), {'ready': '1'});
      final ref = ProviderScope.containerOf(t.element(find.byType(DesktopShell)));
      Future<void> ctrl(LogicalKeyboardKey k) async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(k);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await settle(t);
      }

      await ctrl(LogicalKeyboardKey.digit2);
      expect(find.byKey(const Key('item_s0')), findsOneWidget);
      await t.enterText(find.byKey(const Key('pesquisa')), 'musica 2');
      await settle(t);
      expect(find.byKey(const Key('item_s0')), findsNothing);
      expect(find.byKey(const Key('item_s2')), findsOneWidget);
      ref.read(openProjectProvider.notifier).open(id);
      await ctrl(LogicalKeyboardKey.digit1);
      await t.ensureVisible(find.byKey(const Key('refazer')));
      await settle(t);
      await t.tap(find.byKey(const Key('refazer')));
      await settle(t);
      expect(find.byKey(const Key('trecho')), findsOneWidget);
      await t.tap(find.text('Cancelar'));
      await settle(t);
      await t.tap(find.byKey(const Key('mudar_estilo')));
      await settle(t);
      expect(find.byKey(const Key('confirmar_estilo')), findsOneWidget);
      await t.tap(find.text('Cancelar'));
      await settle(t);
      await ctrl(LogicalKeyboardKey.keyN);
      expect(ref.read(openProjectProvider), isNull);
      await ctrl(LogicalKeyboardKey.comma);
      expect(find.byKey(const Key('configuracoes')), findsOneWidget);
      await close(t);
    });

    testWidgets('aviso de salvo fica acima do player e some sozinho', (t) async {
      final (b, _) = await open(t, const Size(1280, 800), {'ready': '1'});
      File(b.paths.audio('s0.mp3')).writeAsBytesSync([1, 2, 3]);
      ProviderScope.containerOf(t.element(find.byType(DesktopShell))).read(sectionProvider.notifier).open(Section.songs);
      await settle(t);
      await t.tap(find.byTooltip(RegExp('^Baixar Uma música')));
      await settle(t);
      await settle(t);
      expect(find.text('Abrir a pasta'), findsOneWidget);
      await t.pump(const Duration(seconds: 7));
      await settle(t);
      expect(find.text('Abrir a pasta'), findsNothing);
      await close(t);
    });

    testWidgets('editar a letra no painel guarda sozinho', (t) async {
      final (b, id) = await open(t, const Size(1280, 800), {'ready': '1'});
      final ref = ProviderScope.containerOf(t.element(find.byType(DesktopShell)));
      ref.read(openProjectProvider.notifier).open(id);
      ref.read(panelProvider.notifier).show(1);
      await settle(t);
      await t.enterText(find.byKey(const Key('titulo')), 'Nome novo');
      await t.pump(const Duration(seconds: 1));
      await settle(t);
      expect((await t.runAsync(() => b.db.project(id)))!.draft.title, 'Nome novo');
      await close(t);
    });

    testWidgets('primeira abertura no computador', (t) async {
      await open(t, const Size(1100, 760), {});
      expect(find.textContaining('dentro do seu computador'), findsOneWidget);
      expect(find.textContaining('RTX 3060'), findsOneWidget);
      await close(t);
    });
  });
}
