import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora_ai/core/platform.dart';
import 'package:sonora_ai/core/util.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/app.dart';
import 'package:sonora_ai/services/cover_art.dart';
import 'package:sonora_ai/services/wave.dart';
import 'package:sonora_ai/ui/song_card.dart';
import 'package:sonora_ai/ui/song_player.dart';

import 'helpers.dart';

/// WAV com três partes: forte, fraca e forte de novo.
Uint8List threeParts({required int bits, required int format, int channels = 2}) {
  const frames = 60000;
  final step = bits ~/ 8, size = frames * channels * step, d = ByteData(44 + size);
  void tag(int at, String t) {
    for (var k = 0; k < 4; k++) {
      d.setUint8(at + k, t.codeUnitAt(k));
    }
  }

  tag(0, 'RIFF');
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  tag(36, 'data');
  d
    ..setUint32(4, 36 + size, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, format, Endian.little)
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, 48000, Endian.little)
    ..setUint16(32, channels * step, Endian.little)
    ..setUint16(34, bits, Endian.little)
    ..setUint32(40, size, Endian.little);
  for (var i = 0; i < frames * channels; i++) {
    final f = i ~/ channels, v = sin(f / 11) * (f >= 20000 && f < 40000 ? 0.1 : 0.8), at = 44 + i * step;
    if (format == 3) {
      d.setFloat32(at, v, Endian.little);
    } else if (bits == 16) {
      d.setInt16(at, (v * 32767).round(), Endian.little);
    } else {
      final n = (v * 8388607).round();
      d
        ..setUint8(at, n & 255)
        ..setUint8(at + 1, n >> 8 & 255)
        ..setInt8(at + 2, n >> 16);
    }
  }
  return d.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final f in fonts.cast<Map<String, dynamic>>()) {
      final l = FontLoader(f['family'] as String);
      for (final a in (f['fonts'] as List).cast<Map<String, dynamic>>()) {
        l.addFont(rootBundle.load(a['asset'] as String));
      }
      await l.load();
    }
  });
  setUp(mockPlugins);
  tearDown(() => debugDesktop = null);

  for (final (bits, format, channels) in [(16, 1, 2), (24, 1, 2), (32, 3, 1)]) {
    test('a onda vem do volume real do WAV de $bits bits', () async {
      final f = File('${Directory.systemTemp.createTempSync('onda').path}/a.wav')..writeAsBytesSync(threeParts(bits: bits, format: format, channels: channels));
      final w = wavePointsOf(wavLevels(f.path))!;
      expect(w.length, wavePoints);
      expect(w.reduce(max), 1);
      expect(w[40], closeTo(1, 0.03));
      expect(w[120], closeTo(0.125, 0.01));
      expect(w[200], closeTo(1, 0.03));
    });
  }

  test('sem áudio legível não existe onda; com áudio, ela fica guardada', () async {
    final b = await testBoot(), c = containerFor(b);
    addTearDown(c.dispose);
    Future<List<double>?> wave(String f) => c.read(waveProvider(f).future);
    expect(await wave('nao-existe.mp3'), isNull);
    File(b.paths.audio('ruim.wav')).writeAsStringSync('isto não é áudio, e tem mais de quarenta e quatro letras');
    expect(await wave('ruim.wav'), isNull);
    File(b.paths.audio('mudo.mp3')).writeAsBytesSync([1, 2, 3]); // o sistema não conseguiu ler
    expect(await wave('mudo.mp3'), isNull);
    expect(nativeCalls.where((x) => x.method == 'levels').length, 1);
    File(b.paths.audio('boa.wav')).writeAsBytesSync(threeParts(bits: 16, format: 1));
    expect((await wave('boa.wav'))!.length, wavePoints);
    expect(File('${b.paths.cache}/ondas/boa.wav.bin').lengthSync(), wavePoints);
    expect(wavePointsOf(List.filled(500, 0)), isNull); // silêncio
  });

  testWidgets('a luz usa a cor mais marcante da capa', (t) async {
    for (final seed in [1, 2, 3, 4, 5, 6, 7, 8, 9]) {
      final b = (await t.runAsync(testBoot))!, c = containerFor(b);
      await t.runAsync(() async => File(b.paths.cover('c.png')).writeAsBytesSync(await renderCover(seed, size: 200)));
      final found = HSVColor.fromColor((await t.runAsync(() => c.read(toneProvider(('x', 'c.png')).future)))!), wanted = HSVColor.fromColor(coverTone(seed));
      final away = (found.hue - wanted.hue).abs();
      expect(min(away, 360 - away), lessThan(40), reason: 'capa $seed');
      c.dispose();
    }
  });

  Future<void> settle(WidgetTester t, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    final target = Platform.environment['TELAS'];
    if (target == null) return;
    await t.runAsync(() async {
      final image = await t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('foto'))).toImage(pixelRatio: t.view.devicePixelRatio);
      File('$target/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync((await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  }

  /// Uma conversa com a música pronta. [at]: ponto em que ela está tocando.
  Future<(Boot, Song)> open(WidgetTester t, Size size, {required bool pc, String theme = 'dark', double text = 1, int? at, bool playing = true, bool calm = false, bool wave = true, int seed = 0, String title = 'Férias do Analista de TI', double ratio = 2}) async {
    debugDesktop = pc;
    final (b, id, s) = (await t.runAsync(() async {
      final b = await testBoot(settings: {'ready': '1', 'theme': theme, 'panel': ''}, on: device(ramMb: pc ? 32000 : 7600)), id = await b.db.createProject('Férias do TI');
      fakeModel(b, pc ? 'ace-q8' : 'ace-q4');
      fakeModel(b, pc ? 'gemma-12b' : 'gemma-e2b');
      await b.db.addMessage(id, 'user', 'Crie uma música engraçada sobre um analista de TI saindo de férias');
      final s = Song(id: 'musica$seed', title: title, projectId: id, taskId: 'musica$seed', genre: 'Funk', lyrics: lyrics, durationMs: 144000, params: draft, file: 'a.mp3', cover: 'a.png', createdAt: nowMs() - 60000);
      File(b.paths.audio('a.mp3')).writeAsBytesSync([1, 2, 3]);
      File(b.paths.cover('a.png')).writeAsBytesSync(await renderCover(coverSeed(s.id), size: 800));
      if (wave) {
        File('${b.paths.cache}/ondas/a.mp3.bin')
          ..createSync(recursive: true)
          ..writeAsBytesSync(File('test/dados/onda.bin').readAsBytesSync());
      }
      await b.db.insertSong(s);
      await b.db.addMessage(id, 'task', '', taskId: s.taskId);
      return (b, id, s);
    }))!;
    t.view.physicalSize = size * ratio;
    t.view.devicePixelRatio = ratio;
    t.platformDispatcher.textScaleFactorTestValue = text;
    if (calm) t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    debugDisableShadows = false;
    await t.pumpWidget(RepaintBoundary(key: const Key('foto'), child: ProviderScope(retry: (_, _) => null, overrides: [
      bootProvider.overrideWithValue(b),
      if (at != null) ...[
        currentSongProvider.overrideWith((_) => Stream.value(s)),
        playingProvider.overrideWith((_) => Stream.value(playing)),
        positionProvider.overrideWith((_) => Stream.value(Duration(milliseconds: at))),
      ],
    ], child: const SonoraApp())));
    await settle(t);
    ProviderScope.containerOf(t.element(find.byType(MaterialApp))).read(openProjectProvider.notifier).open(id);
    await settle(t);
    // As imagens são decodificadas fora do relógio do teste.
    await settle(t);
    return (b, s);
  }

  Future<void> close(WidgetTester t) async {
    debugDisableShadows = true;
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  for (final theme in ['dark', 'light']) {
    for (final (name, size, pc, text) in [
      ('celular', const Size(390, 844), false, 1.0), ('celular-pequeno', const Size(320, 568), false, 1.0), ('celular-letra-grande', const Size(360, 740), false, 1.6), ('celular-deitado', const Size(800, 360), false, 1.0), ('tablet', const Size(820, 1180), false, 1.0),
      ('pc', const Size(1280, 800), true, 1.0), ('pc-minimo', const Size(980, 640), true, 1.0), ('pc-grande', const Size(1920, 1080), true, 1.0),
    ]) {
      testWidgets('player em $name, $theme', (t) async {
        await open(t, size, pc: pc, theme: theme, text: text, ratio: pc ? 1.5 : 2.5);
        final card = find.byType(SongCard);
        expect(card, findsOneWidget);
        expect(find.text('Música pronta'), findsOneWidget);
        await shot(t, '$name-$theme-pronta');
        // O botão de ouvir não fica mais sobre a capa.
        final cover = t.getRect(find.descendant(of: card, matching: find.byType(AlbumCover))), play = t.getRect(find.byKey(const Key('tocar')));
        expect(cover.overlaps(play), isFalse);
        expect(play.width, closeTo(play.height, 0.1));
        expect(t.takeException(), isNull);
        await close(t);
        await open(t, size, pc: pc, theme: theme, text: text, at: 52000, seed: 3, ratio: pc ? 1.5 : 2.5, title: 'Uma música com um nome bem comprido para ver como ele se acomoda');
        expect(find.text('Tocando'), findsOneWidget);
        expect(find.descendant(of: card, matching: find.text(formatDuration(52000))), findsOneWidget);
        await shot(t, '$name-$theme-tocando');
        expect(t.takeException(), isNull);
        await close(t);
      });
    }

    testWidgets('capas diferentes, $theme', (t) async {
      for (var i = 1; i <= 4; i++) {
        await open(t, const Size(390, 844), pc: false, theme: theme, seed: i, at: i * 30000, playing: i.isEven);
        await shot(t, 'capa-$i-$theme');
        await close(t);
      }
    });

    testWidgets('alvos de toque, rótulos e contraste no $theme', (t) async {
      final handle = t.ensureSemantics();
      await open(t, const Size(412, 915), pc: false, theme: theme, at: 40000);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));
      await close(t);
      handle.dispose();
    });
  }

  testWidgets('os controles continuam fazendo o mesmo', (t) async {
    final (b, s) = await open(t, const Size(390, 844), pc: false);
    // Parada, a música não pode ser adiantada, como antes.
    expect(t.widget<Slider>(find.byType(Slider)).onChanged, isNull);
    await t.ensureVisible(find.byKey(const Key('compartilhar')));
    await t.tap(find.byKey(const Key('baixar_musica')));
    await settle(t);
    expect(nativeCalls.where((c) => c.method == 'saveToDownloads').single.arguments['path'], b.paths.audio(s.file!));
    expect(find.textContaining('Salva em Downloads'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await settle(t);
    await t.tap(find.byKey(const Key('compartilhar')));
    await settle(t);
    expect(nativeCalls.any((c) => c.method == 'share'), isTrue);
    expect(find.byKey(const Key('outra_versao')), findsOneWidget);
    expect(find.byKey(const Key('refazer')), findsNothing);
    await close(t);
  });

  testWidgets('no computador, todas as ações existentes', (t) async {
    await open(t, const Size(1280, 800), pc: true, at: 1000);
    for (final k in ['tocar', 'baixar_musica', 'compartilhar', 'outra_versao', 'refazer', 'mudar_estilo']) {
      expect(find.byKey(Key(k)).hitTestable(), findsOneWidget, reason: k);
    }
    for (final tip in ['Anterior', 'Próxima', 'Baixar', 'Fechar o player', 'Pausar (espaço)']) {
      expect(find.byTooltip(tip), findsOneWidget, reason: tip);
    }
    await close(t);
  });

  testWidgets('sem conseguir ler o áudio, mostra uma barra comum', (t) async {
    await open(t, const Size(390, 844), pc: false, wave: false, at: 60000);
    expect(find.descendant(of: find.byType(SongCard), matching: find.byType(Slider)), findsOneWidget);
    await shot(t, 'sem-onda');
    await close(t);
  });

  testWidgets('a música nova entra com movimento, menos para quem pediu menos animação', (t) async {
    Future<double> first({required bool calm}) async {
      final b = (await t.runAsync(testBoot))!;
      double opacity() => t.widget<Opacity>(find.descendant(of: find.byType(SongCard), matching: find.byType(Opacity)).first).opacity;
      await t.pumpWidget(ProviderScope(retry: (_, _) => null, overrides: [bootProvider.overrideWithValue(b)], child: MaterialApp(home: MediaQuery(data: MediaQueryData(size: const Size(800, 600), disableAnimations: calm), child: Scaffold(
          body: SingleChildScrollView(child: SongCard(Song(id: 'nova', title: 'Nova', genre: 'Pop', durationMs: 60000, params: draft, createdAt: nowMs()))))))));
      final v = opacity();
      await t.pump(const Duration(milliseconds: 150));
      await t.pump(const Duration(milliseconds: 160));
      expect(opacity(), 1);
      await close(t);
      return v;
    }

    expect(await first(calm: false), 0);
    expect(await first(calm: true), 1);
  });
}
