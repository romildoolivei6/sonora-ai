#!/usr/bin/env bash
# Roda no emulador. Parte 1: fluxo completo com o backend, segundo plano e sem rede. Parte 2: APK de release, reabertura e atualização.
set -uo pipefail
P=com.sonoraai.music; API=$(adb shell getprop ro.build.version.sdk | tr -d '\r'); RES=/tmp/roteiro.txt; : > $RES
ok() { echo "OK    $1" | tee -a $RES; }
falha() { echo "FALHA $1" | tee -a $RES; }
mkdir -p build/telas
adb logcat -c; adb logcat -G 16M || true

(adb logcat -v raw flutter:I '*:S' | while read -r linha; do case "$linha" in
  *SONORA_INICIO*) [ "$API" -ge 33 ] && adb shell pm grant $P android.permission.POST_NOTIFICATIONS < /dev/null ;;
  *SONORA_FUNDO*)
    adb shell input keyevent HOME < /dev/null; sleep 7
    adb shell dumpsys media_session < /dev/null > /tmp/midia.txt
    grep -A25 "$P" /tmp/midia.txt | grep -qE "state=(PLAYING|3)" && ok "toca em segundo plano" || falha "toca em segundo plano"
    grep -A40 "$P" /tmp/midia.txt | grep -q "Férias do TI" && ok "título na central de mídia" || falha "título na central de mídia"
    adb shell cmd statusbar expand-notifications < /dev/null; sleep 2; adb exec-out screencap -p < /dev/null > build/telas/20-notificacao.png
    adb shell cmd statusbar collapse < /dev/null
    achou=; for _ in $(seq 30); do adb shell dumpsys notification --noredact < /dev/null | grep -q "Sua música está pronta" && { achou=1; break; }; sleep 1; done
    [ -n "$achou" ] && ok "aviso de música pronta com o app fora da tela" || falha "aviso de música pronta com o app fora da tela"
    adb shell input keyevent KEYCODE_SLEEP < /dev/null; sleep 1; adb shell input keyevent KEYCODE_WAKEUP < /dev/null; sleep 2; adb exec-out screencap -p < /dev/null > build/telas/21-tela-de-bloqueio.png
    adb shell wm dismiss-keyguard < /dev/null; adb shell input keyevent KEYCODE_MEDIA_PAUSE < /dev/null; sleep 1
    adb shell am start -n $P/.MainActivity < /dev/null ;;
  *SONORA_SEM_REDE*) adb shell cmd connectivity airplane-mode enable < /dev/null ;;
  *SONORA_COM_REDE*) adb shell cmd connectivity airplane-mode disable < /dev/null ;;
esac; done) > /tmp/roteiro.log 2>&1 &
vigia=$!

flutter drive --driver test_driver/integration_test.dart --target integration_test/app_test.dart -d emulator-5554 --dart-define=ROTEIRO=true > /tmp/drive.log 2>&1
grep -v -E "^(W|I|D|V|E)/" /tmp/drive.log | tail -60
if grep -q "All tests passed" /tmp/drive.log; then ok "fluxo completo"; else falha "fluxo completo"; adb logcat -d | grep -E "flutter |AndroidRuntime" | grep -B2 -A25 -m3 -E "EXCEPTION|FATAL" | cut -c1-400 | head -120; fi
kill $vigia 2>/dev/null; cat /tmp/roteiro.log

# --- APK de release ---
adb uninstall $P > /dev/null
T="$ANDROID_HOME/build-tools/$(ls "$ANDROID_HOME/build-tools" | sort -V | tail -1)"
[ -f /tmp/k.jks ] || keytool -genkeypair -keystore /tmp/k.jks -storepass teste123 -alias t -keyalg RSA -dname CN=teste > /dev/null 2>&1
"$T/zipalign" -f -P 16 4 /tmp/release.apk /tmp/a.apk && "$T/apksigner" sign --ks /tmp/k.jks --ks-pass pass:teste123 /tmp/a.apk
adb install /tmp/a.apk && ok "instala o APK de release" || falha "instala o APK de release"
tela() { adb shell uiautomator dump /sdcard/u.xml > /dev/null 2>&1; adb exec-out cat /sdcard/u.xml; }
espera() { for _ in $(seq 25); do tela | grep -q "$1" && return 0; sleep 1; done; echo "não achei: $1"; tela | grep -o -E '(text|content-desc)="[^"]+"' | head -30; return 1; }
toca() { espera "$1" || return 1; local b; b=$(tela | grep -o -E "<node[^>]*(text|content-desc)=\"$1[^>]*>" | head -1 | grep -o -E 'bounds="[^"]+"' | grep -o -E '[0-9]+' | tr '\n' ' '); set -- $b; adb shell input tap $((($1+$3)/2)) $((($2+$4)/2)); sleep 1; }
adb logcat -c
adb shell am start -W -n $P/.MainActivity | grep -E "TotalTime|Status"
if toca "Começar" && toca "Continuar" && toca "Continuar" || true; then toca "Usar sem servidor"; fi
espera "Criar música" && ok "release abre e chega ao início sem servidor" || falha "release abre e chega ao início sem servidor"
adb exec-out screencap -p > build/telas/22-release.png
adb shell am force-stop $P; adb shell am start -W -n $P/.MainActivity > /dev/null
espera "Criar música" && ok "estado guardado ao reabrir" || falha "estado guardado ao reabrir"
adb install -r /tmp/a.apk > /dev/null; adb shell am start -W -n $P/.MainActivity > /dev/null
espera "Criar música" && ok "dados mantidos ao instalar por cima" || falha "dados mantidos ao instalar por cima"
adb logcat -d | grep -E "FATAL EXCEPTION|ANR in $P" -A8 && falha "sem travamentos" || ok "sem travamentos"
echo "=== ROTEIRO Android API $API"; cat $RES
! grep -q FALHA $RES
