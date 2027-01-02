import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonora_ai/ai/downloader.dart';
import 'package:sonora_ai/ai/models.dart';
import 'package:sonora_ai/core/util.dart';
import 'package:sonora_ai/data/database.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/data/state.dart';
import 'package:sonora_ai/services/player.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const lyrics = '[Verso 1]\nO chamado tocou, eu já fui embora\nO servidor caiu, mas não é minha hora\nDeixei a senha com o rapaz da recepção\nE o backup ficou na mão do meu irmão\n\n[Refrão]\nReinicia aí, reinicia aí\nO analista de TI já não tá mais aqui';
const draft = Draft(title: 'Férias do TI', genre: 'Funk', mood: 'Engraçado', voice: 'Masculina', lyrics: lyrics);

/// Resposta no formato em que o modelo de letras escreve.
const written = 'Título: Férias do Romildo\nEstilo: Funk\nClima: Engraçado\nVoz: masculina\nLetra:\n$lyrics';

final nativeCalls = <MethodCall>[];
String downloadsDir = '', picked = '';

/// Plugins do Android não existem no computador que roda os testes: respondem vazio.
void mockPlugins() {
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final c in ['com.ryanheise.just_audio.methods', 'com.ryanheise.audio_session', 'com.ryanheise.android_audio_manager', 'com.ryanheise.audio_service.client.methods', 'com.ryanheise.audio_service.handler.methods']) {
    m.setMockMethodCallHandler(MethodChannel(c), (_) async => <String, dynamic>{});
  }
  nativeCalls.clear();
  m.setMockMethodCallHandler(const MethodChannel('sonora/native'), (c) async {
    nativeCalls.add(c);
    return switch (c.method) { 'askNotifications' => true, 'downloads' => downloadsDir, 'pickFolder' || 'pickSave' => picked, _ => null };
  });
}

Future<AppDatabase> memoryDb() {
  sqfliteFfiInit();
  return AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate);
}

Device device({int ramMb = 7600, int freeMb = 60000, int level = 1, String libDir = '/nao-existe'}) => Device(name: 'Galaxy de teste', ramMb: ramMb, freeMb: freeMb, threads: 4, level: level, libDir: libDir);

Song song(String id, {String title = 'Música', String genre = 'Pop', int daysAgo = 0, int ms = 120000, String project = ''}) =>
    Song(id: id, title: title, projectId: project, taskId: id, genre: genre, lyrics: lyrics, durationMs: ms, params: draft, file: '$id.mp3', createdAt: nowMs() - daysAgo * 86400000);

Future<Boot> testBoot({Map<String, String> settings = const {'ready': '1'}, Device? on, AppDatabase? db, String Function(ModelFile)? urlOf}) async {
  final dir = Directory.systemTemp.createTempSync('sonora');
  final paths = Paths('${dir.path}/d', (Directory('${dir.path}/c')..createSync()).path);
  return Boot(db: db ?? await memoryDb(), paths: paths, player: SonoraPlayer((s) => paths.audio(s.file!), (_) => null), settings: {...settings}, device: on ?? device(), downloader: Downloader(paths.models, urlOf: urlOf));
}

ProviderContainer containerFor(Boot b) => ProviderContainer(retry: (_, _) => null, overrides: [bootProvider.overrideWithValue(b)]);

/// Cria o modelo no disco com o tamanho certo, sem gastar espaço de verdade.
void fakeModel(Boot b, String id) {
  b.downloader.dir.createSync(recursive: true);
  for (final f in modelById(id)!.files) {
    b.downloader.file(f).openSync(mode: FileMode.write)
      ..truncateSync(f.size)
      ..closeSync();
  }
}

/// WAV estéreo de 16 bits com a onda pedida.
Uint8List wav(double Function(int) wave) {
  final n = 40000, b = ByteData(44 + n * 2);
  for (final (i, t) in [(0, 'RIFF'), (8, 'WAVE'), (12, 'fmt '), (36, 'data')]) {
    for (var k = 0; k < 4; k++) {
      b.setUint8(i + k, t.codeUnitAt(k));
    }
  }
  b
    ..setUint32(4, 36 + n * 2, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    b.setInt16(44 + i * 2, wave(i).round(), Endian.little);
  }
  return b.buffer.asUint8List();
}

/// Motores de mentira, com as mesmas mensagens dos verdadeiros.
Directory fakeEngines({String music = '', String? answer, String gpus = '', String wrong = 'false', bool polish = false}) {
  final d = Directory.systemTemp.createTempSync('motores');
  void script(String name, String body) {
    File('${d.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(body);
    Process.runSync('chmod', ['755', '${d.path}/$name']);
  }

  File('${d.path}/certo.wav').writeAsBytesSync(wav((i) => 9000 * sin(i / 9)));
  File('${d.path}/errado.wav').writeAsBytesSync(wav((i) => 9000 * sin(i * i / 7777)));
  final synth = '''#!/bin/bash
echo "[TextEncoder] Load" >&2
for i in 1 2 3 4 5 6 7 8; do echo "[DiT] Step \$i/8 t=0.5" >&2; sleep 0.03; done
$music
echo "[VAE] Loaded: 5 blocks" >&2
echo "[VAE] Tile 1/2" >&2
echo "[VAE] Tile 2/2" >&2
echo "\$@" > argumentos.txt
cp "\$4" pedido.json
grep -q '"output_format":"wav' "\$4" && ext=wav || ext=mp3
som=${d.path}/certo.wav
if [[ "\$*" == *Vulkan* ]] && $wrong; then som=${d.path}/errado.wav; fi
if grep -q wav32 "\$4"; then cp ${d.path}/cheia.wav "\$(basename "\$4" .json)0.wav"; exit 0; fi
if [ \$ext = wav ]; then cp \$som "\$(basename "\$4" .json)0.wav"; else head -c 4000 /dev/zero > "\$(basename "\$4" .json)0.mp3"; fi
''';
  if (polish) {
    File('${d.path}/cheia.wav').writeAsBytesSync(wav32(seconds: 6, level: 0.9, silence: 2));
    for (final n in ['libmp3_v1.so', 'musica/mp3-codec']) {
      script(n, '#!/bin/bash\necho "\$@" > mp3.txt\ncp "\$2" "\$4"\n');
    }
  }
  script('libace_v1.so', synth);
  script('musica/ace-synth', synth);
  script('musica/ace-lm', '#!/bin/bash\nfor i in 10 50 140; do echo "[LM-Phase2] Step \$i, 1 active, \$i total codes, 9 tok/s" >&2; done\ncp "\$4" musica0.json\n');
  final text = File('${d.path}/resposta.txt')..writeAsStringSync(answer ?? written);
  final llama = '''#!/usr/bin/env python3
import http.server, json, os, sys
if "--list-devices" in sys.argv:
    print("""Available devices:\n$gpus""")
    sys.exit()
porta = int(sys.argv[sys.argv.index("--port") + 1])
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self): self.send_response(200); self.end_headers(); self.wfile.write(b"{}")
    def do_POST(self):
        if self.headers.get("transfer-encoding") == "chunked":
            while True:
                n = int(self.rfile.readline(), 16); self.rfile.read(n + 2)
                if n == 0: break
        certo = self.headers["authorization"] == "Bearer " + os.environ["LLAMA_API_KEY"]
        self.send_response(200 if certo else 401); self.end_headers()
        if certo:
            for p in open("${text.path}", encoding="utf-8").read().split(" "):
                self.wfile.write(("data: " + json.dumps({"choices": [{"delta": {"content": p + " "}}]}) + "\\n\\n").encode()); self.wfile.flush()
            self.wfile.write(b"data: [DONE]\\n\\n")
http.server.ThreadingHTTPServer(("127.0.0.1", porta), H).serve_forever()
''';
  script('libllama_v1.so', llama);
  script('letras/llama-server', llama);
  return d;
}

ModelFile fileOf(String name, List<int> bytes) => ModelFile(name, 'x', bytes.length, sha256.convert(bytes).toString());

/// WAV estéreo de 32 bits, como o motor entrega: um tom com batidas e [silence] segundos mudos no fim.
Uint8List wav32({required double seconds, required double level, double silence = 0}) {
  final loud = (seconds * 48000).round(), frames = loud + (silence * 48000).round(), d = ByteData(44 + frames * 8);
  for (final (i, t) in [(0, 'RIFF'), (8, 'WAVE'), (12, 'fmt '), (36, 'data')]) {
    for (var k = 0; k < 4; k++) {
      d.setUint8(i + k, t.codeUnitAt(k));
    }
  }
  d
    ..setUint32(4, 36 + frames * 8, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 3, Endian.little)
    ..setUint16(22, 2, Endian.little)
    ..setUint32(24, 48000, Endian.little)
    ..setUint16(32, 8, Endian.little)
    ..setUint16(34, 32, Endian.little)
    ..setUint32(40, frames * 8, Endian.little);
  for (var i = 0; i < loud; i++) {
    final v = level * sin(i * 2 * pi * 997 / 48000) * (i % 24000 < 1200 ? 1 : 0.45);
    d
      ..setFloat32(44 + i * 8, v, Endian.little)
      ..setFloat32(48 + i * 8, v * 0.8, Endian.little);
  }
  return d.buffer.asUint8List();
}
