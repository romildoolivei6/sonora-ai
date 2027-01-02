#!/usr/bin/env bash
# Roda no emulador com os modelos de verdade. Parte 1: fluxo completo, em modo avião depois do download e com o app fora da tela.
# Parte 2: APK de release, atualização por cima da versão 1.0.0 e geração com o APK final.
set -uo pipefail
P=com.sonoraai.music; API=$(adb shell getprop ro.build.version.sdk | tr -d '\r'); RES=/tmp/roteiro.txt; : > $RES
ok() { echo "OK    $1" | tee -a $RES; }
falha() { echo "FALHA $1" | tee -a $RES; }
mkdir -p build/telas
adb shell grep -m1 -E "flags" /proc/cpuinfo | tr ' ' '\n' | grep -E "^(avx|avx2|fma|f16c|bmi2)$" | tr '\n' ' '; adb shell df -h /data | tail -1; adb shell grep MemTotal /proc/meminfo
adb logcat -c; adb logcat -G 16M || true

(adb logcat -v raw flutter:I '*:S' | while read -r linha; do case "$linha" in
  *SONORA_INICIO*) [ "$API" -ge 33 ] && adb shell pm grant $P android.permission.POST_NOTIFICATIONS < /dev/null ;;
  *SONORA_DADO*) echo "$linha" ;;
  *SONORA_SEM_REDE*) adb shell cmd connectivity airplane-mode enable < /dev/null ;;
  *SONORA_COMPARTILHAR*) sleep 4; adb exec-out screencap -p < /dev/null > build/telas/21-compartilhar.png
    adb shell dumpsys activity activities < /dev/null | grep -qiE "ResolverActivity|ChooserActivity" && ok "menu de compartilhar do Android" || falha "menu de compartilhar do Android"
    adb shell input keyevent BACK < /dev/null ;;
  *SONORA_FUNDO*)
    adb shell input keyevent HOME < /dev/null; sleep 3; adb shell input keyevent KEYCODE_SLEEP < /dev/null; sleep 12
    adb shell dumpsys activity services $P < /dev/null | grep -q "isForeground=true" && ok "serviço em primeiro plano com a tela apagada" || falha "serviço em primeiro plano com a tela apagada"
    echo "motor: $(adb shell ps -A -o RSS,ARGS < /dev/null | grep libace | head -1 | cut -c1-90)"
    adb shell input keyevent KEYCODE_WAKEUP < /dev/null; sleep 1; adb shell wm dismiss-keyguard < /dev/null; sleep 1
    adb shell cmd statusbar expand-notifications < /dev/null; sleep 2; adb exec-out screencap -p < /dev/null > build/telas/20-andamento.png; adb shell cmd statusbar collapse < /dev/null
    adb shell input keyevent KEYCODE_SLEEP < /dev/null
    achou=; for _ in $(seq 300); do adb shell dumpsys notification --noredact < /dev/null | grep -q "pronta para ouvir" && { achou=1; break; }; sleep 5; done
    [ -n "$achou" ] && ok "música criada com a tela apagada e sem internet, com aviso no fim" || falha "música criada com a tela apagada e sem internet, com aviso no fim"
    adb shell input keyevent KEYCODE_WAKEUP < /dev/null; sleep 1; adb shell wm dismiss-keyguard < /dev/null
    adb shell am start -n $P/.MainActivity < /dev/null ;;
esac; done) > /tmp/roteiro.log 2>&1 &
vigia=$!

timeout 4500 flutter drive --driver test_driver/integration_test.dart --target integration_test/app_test.dart -d emulator-5554 --keep-app-running > /tmp/drive.log 2>&1
grep -v -E "^(W|I|D|V|E)/" /tmp/drive.log | tail -50
if grep -q "All tests passed" /tmp/drive.log; then ok "fluxo completo"; else falha "fluxo completo"; adb logcat -d | grep -E "flutter |AndroidRuntime|lowmemorykiller|DEBUG  " | tail -80 | cut -c1-300; fi
kill $vigia 2>/dev/null; cat /tmp/roteiro.log
adb pull /sdcard/Download /tmp/baixadas > /dev/null 2>&1; find /tmp/baixadas -name '*.mp3' -exec cp {} build/telas/musica-debug.mp3 \; ; ls -la /tmp/baixadas
[ -s build/telas/musica-debug.mp3 ] && ok "música salva em Downloads" || falha "música salva em Downloads"
adb shell cmd connectivity airplane-mode disable

# --- APK de release ---
adb root > /dev/null; sleep 3; adb wait-for-device
adb shell "mv /data/data/$P/files/models /data/local/tmp/models" && echo "modelos guardados"
adb uninstall $P > /dev/null
T="$ANDROID_HOME/build-tools/$(ls "$ANDROID_HOME/build-tools" | sort -V | tail -1)"
[ -f /tmp/k.jks ] || keytool -genkeypair -keystore /tmp/k.jks -storepass teste123 -alias t -keyalg RSA -dname CN=teste > /dev/null 2>&1
"$T/zipalign" -f -P 16 4 /tmp/release.apk /tmp/novo.apk
for a in antigo novo; do "$T/apksigner" sign --ks /tmp/k.jks --ks-pass pass:teste123 /tmp/$a.apk; done
tela() { adb shell uiautomator dump /sdcard/u.xml > /dev/null 2>&1; adb exec-out cat /sdcard/u.xml; }
espera() { for _ in $(seq ${2:-25}); do tela | grep -q "$1" && return 0; sleep ${3:-1}; done; echo "não achei: $1"; tela | grep -o -E '(text|content-desc)="[^"]+"' | head -30; return 1; }
toca() { espera "$1" || return 1; local b; b=$(tela | grep -o -E "<node[^>]*(text|content-desc)=\"$1[^>]*>" | tail -1 | grep -o -E 'bounds="[^"]+"' | grep -o -E '[0-9]+' | tr '\n' ' '); set -- $b; [ $# -eq 4 ] || return 1; adb shell input tap $((($1+$3)/2)) $((($2+$4)/2)); sleep 1; }

# Versão 1.0.0, com uma conversa criada nela
adb install /tmp/antigo.apk > /dev/null && ok "instala a versão 1.0.0" || falha "instala a versão 1.0.0"
adb shell am start -W -n $P/.MainActivity > /dev/null
toca "Começar" && toca "Continuar" && toca "Continuar"; toca "Usar sem servidor"
espera "Criar música" && ok "versão 1.0.0 aberta" || falha "versão 1.0.0 aberta"
adb shell am force-stop $P
DB=$(adb shell "find /data/data/$P -name sonora.db" | tr -d '\r' | head -1); echo "banco: $DB"
adb pull "$DB" /tmp/s.db > /dev/null; python3 - <<'PY'
import json, sqlite3
c = sqlite3.connect("/tmp/s.db")
d = json.dumps({"title": "Conversa antiga", "genre": "Funk brasileiro", "vocals": ["Voz masculina"], "instruments": [], "lyrics": "[Verso 1]\nReinicia aí, reinicia aí\nO analista de TI já não tá mais aqui\nFechei o notebook, fui ver o mar\nQuem quiser suporte vai ter que esperar", "duration_s": 20, "bpm": 130}, ensure_ascii=False)
c.execute("INSERT INTO projects VALUES('antigo','Conversa antiga',?,1,1,NULL)", (d,))
c.execute("INSERT INTO messages VALUES('m1','antigo','user','Feita na versão 1',NULL,NULL,1)")
c.execute("INSERT INTO messages VALUES('m2','antigo','assistant','Pronta para gerar.',?,NULL,2)", (d,))
c.commit(); c.execute("PRAGMA wal_checkpoint(TRUNCATE)"); c.close()
PY
U=$(adb shell stat -c %u /data/data/$P | tr -d '\r')
adb push /tmp/s.db "$DB" > /dev/null; adb shell "rm -f $DB-wal $DB-shm $DB-journal; chown $U:$U $DB; restorecon $DB"

adb install -r /tmp/novo.apk && ok "instala por cima da versão 1.0.0" || falha "instala por cima da versão 1.0.0"
adb shell "mkdir -p /data/data/$P/files && rm -rf /data/data/$P/files/models && mv /data/local/tmp/models /data/data/$P/files/models && chown -R $U:$U /data/data/$P/files && restorecon -R /data/data/$P/files"
adb logcat -c
[ "$API" -ge 33 ] && adb shell pm grant $P android.permission.POST_NOTIFICATIONS
adb shell am start -W -n $P/.MainActivity | grep -E "TotalTime|Status"
espera "Começar" && ok "release reconhece os modelos já baixados" || falha "release reconhece os modelos já baixados"
toca "Começar"; espera "Que música vamos fazer" && ok "release abre na conversa" || falha "release abre na conversa"
toca "Menu"; toca "Conversas"; toca "Conversa antiga"; espera "Gerar música" && ok "conversa da versão 1.0.0 mantida" || falha "conversa da versão 1.0.0 mantida"
adb exec-out screencap -p > build/telas/22-release.png
toca "Gerar música"; ini=$(date +%s); sleep 12
# Voltar e depois tirar dos recentes: a música precisa continuar sendo criada
adb shell input keyevent BACK; sleep 3
adb shell dumpsys activity activities | grep -E "ResumedActivity|topResumed" | grep -q $P && falha "voltar minimiza" || ok "voltar minimiza"
adb shell input keyevent APP_SWITCH; sleep 4; adb exec-out screencap -p > build/telas/22b-recentes.png; adb shell input swipe 540 1200 540 60 180; sleep 6
adb shell dumpsys activity recents | grep -q "Recent #0.*$P" && echo "ainda nos recentes"
if adb shell ps -A -o ARGS | grep -q libace; then ok "a criação continua fora dos recentes"; else falha "a criação continua fora dos recentes"; adb logcat -d | grep -E "flutter|AudioService|ActivityManager.*$P|DEBUG" | tail -30; fi
for _ in $(seq 120); do adb shell ps -A -o ARGS | grep -q libace || break; sleep 5; done; sleep 8
adb shell dumpsys notification --noredact | grep -q "pronta para ouvir" && ok "aviso de música pronta" || falha "aviso de música pronta"
adb shell am start -W -n $P/.MainActivity > /dev/null; sleep 3; adb exec-out screencap -p > build/telas/22c-de-volta.png
if espera "Compartilhar" 1200; then ok "release cria música de 20 s em $(( $(date +%s) - ini )) s"; else falha "release cria música"; adb logcat -d | grep -E "flutter|AndroidRuntime|DEBUG|lowmemory" | tail -40; fi
adb exec-out screencap -p > build/telas/23-release-pronta.png
toca "Baixar"; sleep 3; adb pull /sdcard/Download /tmp/b2 > /dev/null 2>&1; n=$(find /tmp/b2 -name 'Conversa antiga*.mp3' | head -1); [ -n "$n" ] && cp "$n" build/telas/musica-release.mp3 && ok "release salva em Downloads" || falha "release salva em Downloads"
adb shell am force-stop $P; adb shell am start -W -n $P/.MainActivity > /dev/null
espera "Que música vamos fazer" && ok "reabre direto na conversa" || falha "reabre direto na conversa"
set -- $(tela | grep -o -E '<node[^>]*class="android.widget.EditText"[^>]*>' | head -1 | grep -o -E 'bounds="[^"]+"' | grep -o -E '[0-9]+'); [ $# -eq 4 ] && adb shell input tap $((($1+$3)/2)) $((($2+$4)/2)); sleep 2; adb shell input text "Um%ssamba%ssobre%so%smar"; sleep 1; toca "Enviar"
espera "Gerar música" 100 15 && ok "release escreve a letra a partir do que foi digitado" || falha "release escreve a letra a partir do que foi digitado"
adb exec-out screencap -p > build/telas/24-release-letra.png
adb logcat -d | grep -E "FATAL EXCEPTION|ANR in $P" -A8 && falha "sem travamentos" || ok "sem travamentos"
echo "=== ROTEIRO Android API $API"; cat $RES
! grep -q FALHA $RES
