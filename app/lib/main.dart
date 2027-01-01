import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'ai/downloader.dart';
import 'ai/models.dart';
import 'app.dart';
import 'data/database.dart';
import 'data/state.dart';
import 'services/native.dart';
import 'services/player.dart';

Future<Boot> boot() async {
  final paths = Paths((await getApplicationSupportDirectory()).path, (await getTemporaryDirectory()).path);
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

Widget sonora(Boot b) => ProviderScope(retry: (_, _) => null, overrides: [bootProvider.overrideWithValue(b)], child: const SonoraApp());

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final f in ['Sora', 'Figtree']) {
      yield LicenseEntryWithLineBreaks(['Fonte $f'], await rootBundle.loadString('assets/fonts/OFL-$f.txt'));
    }
    yield LicenseEntryWithLineBreaks(['acestep.cpp', 'llama.cpp', 'ggml'], await rootBundle.loadString('assets/licencas/motores.txt'));
  });
  runApp(sonora(await boot()));
}
