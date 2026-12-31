#!/usr/bin/env bash
# Roda dentro do emulador: fluxo completo, depois o APK de release em segundo plano, tela de bloqueio e atualização.
set -euo pipefail
adb logcat -c
flutter drive --driver test_driver/integration_test.dart --target integration_test/app_test.dart -d emulator-5554 2>&1 | tee /tmp/drive.log | grep -v -E "^(W|I|D)/" || { adb logcat -d -t 400 | grep -E "flutter|AndroidRuntime|sonora" | tail -80; exit 1; }
grep -q SONORA_OK /tmp/drive.log || adb logcat -d | grep -q SONORA_OK
