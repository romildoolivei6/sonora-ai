import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ai/downloader.dart';
import 'ai/models.dart';
import 'app.dart';
import 'core/platform.dart';
import 'data/database.dart';
import 'data/state.dart';
import 'services/log.dart';
import 'services/native.dart';
import 'services/player.dart';
import 'ui/start.dart';

Future<Boot> boot() async => desktop ? _bootWindows() : _bootAndroid();

Future<Boot> _bootAndroid() async {
  final paths = Paths((await getApplicationSupportDirectory()).path, (await getTemporaryDirectory()).path);
  Log.open(paths.docs);
  final db = await AppDatabase.open('${paths.docs}/sonora.db');
  await db.cleanUp();
  final player = await AudioService.init(
    builder: () => SonoraPlayer((s) => paths.audio(s.file!), (s) => s.cover == null ? null : paths.cover(s.cover!)),
    config: const AudioServiceConfig(androidNotificationChannelId: 'com.sonoraai.music.player', androidNotificationChannelName: 'Reprodução de músicas',
        androidNotificationIcon: 'drawable/ic_notification', androidStopForegroundOnPause: false, notificationColor: Color(0xFF8B5CF6)),
  );
  await SonoraPlayer.configureSession();
  return Boot(db: db, paths: paths, player: player, settings: await db.settings(), device: Device.fromMap(await Native.device()), downloader: Downloader(paths.models), version: (await PackageInfo.fromPlatform()).version);
}

Future<Boot> _bootWindows() async {
  JustAudioMediaKit.title = 'Sonora AI';
  JustAudioMediaKit.ensureInitialized();
  // SONORA_DADOS permite guardar tudo em outra pasta, como em um pen drive.
  final root = Platform.environment['SONORA_DADOS'] ?? '${Platform.environment['LOCALAPPDATA']}\\Sonora AI', paths = Paths('$root\\dados', '$root\\temp');
  Directory(paths.cache).createSync(recursive: true);
  Log.open(paths.docs);
  sqfliteFfiInit();
  final db = await AppDatabase.open('${paths.docs}\\sonora.db', factory: databaseFactoryFfi);
  await db.cleanUp();
  final settings = await db.settings();
  var models = Directory(settings['models_dir'] ?? '$root\\modelos'), away = '';
  try {
    models.createSync(recursive: true);
  } on FileSystemException {
    // Disco externo desligado: o aplicativo abre do mesmo jeito, e as músicas continuam lá.
    away = models.path;
    models = Directory('$root\\modelos')..createSync(recursive: true);
  }
  final engines = '${File(Platform.resolvedExecutable).parent.path}\\motores';
  return Boot(db: db, paths: paths, settings: settings, modelsAway: away, downloader: Downloader(models), version: (await PackageInfo.fromPlatform()).version,
      player: SonoraPlayer((s) => paths.audio(s.file!), (s) => s.cover == null ? null : paths.cover(s.cover!)), device: Device.fromWindows(await Native.device(path: models.path), engines));
}

Widget sonora(Boot b) => ProviderScope(retry: (_, _) => null, overrides: [bootProvider.overrideWithValue(b)], child: const SonoraApp());

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final show = FlutterError.onError;
  FlutterError.onError = (d) {
    Log.error('Tela', d.exceptionAsString(), d.stack);
    show?.call(d);
  };
  PlatformDispatcher.instance.onError = (e, s) {
    Log.error('Geral', e, s);
    return true;
  };
  LicenseRegistry.addLicense(() async* {
    for (final f in ['Sora', 'Figtree']) {
      yield LicenseEntryWithLineBreaks(['Fonte $f'], await rootBundle.loadString('assets/fonts/OFL-$f.txt'));
    }
    if (desktop) yield LicenseEntryWithLineBreaks(['libmpv', 'FFmpeg'], '${await rootBundle.loadString('assets/licencas/libmpv.txt')}\n\n${await rootBundle.loadString('assets/licencas/LGPL-3.txt')}\n\n${await rootBundle.loadString('assets/licencas/GPL-3.txt')}');
    yield LicenseEntryWithLineBreaks(['acestep.cpp', 'llama.cpp', 'ggml'], await rootBundle.loadString('assets/licencas/motores.txt'));
  });
  // A janela aparece já: se algo impedir a abertura, a pessoa vê o motivo em vez de nada.
  runApp(Start(boot: boot, app: sonora));
}
