#!/usr/bin/env bash
# Сборка APK для Android: экспорт из Godot, исправление цвета системной заставки, выравнивание, подпись.
# Запуск из корня проекта (Git Bash):
#   tools/build_apk.sh          — выпуск для игроков: build/BlockBoom.apk (современные телефоны, arm64)
#                                 и build/BlockBoom-32bit.apk (старые 32-битные)
#   tools/build_apk.sh debug    — отладочная сборка тем же ключом (нужна, чтобы достать сохранение по кабелю)
#   tools/build_apk.sh aab      — сборка для Google Play: build/BlockBoom.aab (собирается через Gradle,
#                                 первый раз долго: шаблон ставится в android/, Gradle качает зависимости)
#   tools/build_apk.sh web      — веб-версия для kyrbo.com/blockboom/play/: папка site/play (её отдаёт server.js);
#                                 движок кладётся сжатым (index.wasm.gz). Ключ подписи не нужен.
# Нужны: Godot (GODOT), Android build-tools (zipalign, apksigner), JDK из настроек редактора Godot, python.
# Ключ подписи — в папке вне проекта (BB_KEYS, по умолчанию D:/Games/BlockBoom-release-key):
#   blockboom-release.keystore (алиас blockboom) и password.txt. Пароль на экран не выводится.
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-release}"
GODOT="${GODOT:-/d/Godot/Godot_v4.7.2-stable_win64_console.exe}"
BT="$(ls -d "$LOCALAPPDATA"/Android/Sdk/build-tools/*/ | tail -1)"
SETTINGS="$(ls "$APPDATA"/Godot/editor_settings-4*.tres | tail -1)"
# Значение настройки редактора Godot (пусто, если её нет)
val() { { grep -m1 "^export/android/$1 = " "$SETTINGS" || true; } | sed -E 's/^[^=]+= "(.*)"$/\1/'; }
export JAVA_HOME="$(val java_sdk_path)"
export PATH="$JAVA_HOME/bin:$PATH"

if [ "$MODE" = web ]; then
  echo "1/2 экспорт (web)"
  rm -rf build/web && mkdir -p build/web
  "$GODOT" --headless --path . --export-release "Web" build/web/index.html 2>&1 | grep -iE "error|\[ DONE \].*export" || true
  [ -s build/web/index.wasm ] && [ -s build/web/index.pck ] || { echo "экспорт не удался"; exit 1; }
  echo "2/2 сжатие и копия в site/play"
  gzip -9 -n build/web/index.wasm
  rm -rf site/play && mkdir -p site/play
  cp build/web/* site/play/
  ls -la site/play
  exit 0
fi

KEYS="${BB_KEYS:-D:/Games/BlockBoom-release-key}"
KS="$KEYS/blockboom-release.keystore"
KS_USER=blockboom
[ -f "$KS" ] && [ -f "$KEYS/password.txt" ] || { echo "нет ключа подписи в $KEYS"; exit 1; }
KS_PASS="$(cat "$KEYS/password.txt")"
export KS_PASS
# Этим же ключом Godot подписывает выпуск при экспорте
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$KS"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$KS_USER"
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$KS_PASS"

SPLASH_COLOR=000000          # фон системной заставки (знак KYRBO на чёрном) = splash_screen/background_color в export_presets.cfg
TMP=build/tmp
mkdir -p "$TMP"

if [ "$MODE" = aab ]; then
  # Google Play принимает только AAB, а его Godot собирает через Gradle из шаблона в android/build
  export GRADLE_OPTS="-Dorg.gradle.daemon=false"      # без фонового процесса Gradle: иначе скрипт не завершается
  INSTALL=""
  [ -d android/build ] || INSTALL="--install-android-build-template"
  if [ -n "$INSTALL" ]; then
    echo "0/2 шаблон сборки Android"
    "$GODOT" --headless --path . $INSTALL --export-release "Android AAB" "$TMP/none.aab" >/dev/null 2>&1 || true
  fi
  mkdir -p android/build/res/values-v31
  cp tools/android_splash_v31.xml android/build/res/values-v31/themes.xml      # цвет системной заставки
  echo "1/2 экспорт (aab)"
  rm -f build/BlockBoom.aab
  "$GODOT" --headless --path . --export-release "Android AAB" build/BlockBoom.aab 2>&1 | grep -iE "error|FAILED|\[ DONE \].*export" || true
  [ -s build/BlockBoom.aab ] || { echo "экспорт не удался"; exit 1; }
  echo "2/2 проверка подписи"
  "$JAVA_HOME/bin/jarsigner" -verify build/BlockBoom.aab | grep -q "jar verified" || { echo "подпись не прошла проверку"; exit 1; }
  "$JAVA_HOME/bin/keytool" -printcert -jarfile build/BlockBoom.aab | grep -m1 "SHA256"
  rm -f "$TMP/none.aab"; rmdir "$TMP" 2>/dev/null || true
  ls -la build/BlockBoom.aab
  exit 0
fi

echo "1/2 экспорт ($MODE)"
"$GODOT" --headless --path . "--export-$MODE" "Android" "$TMP/raw.apk" 2>&1 | grep -iE "error|\[ DONE \].*export" || true
[ -s "$TMP/raw.apk" ] || { echo "экспорт не удался"; exit 1; }

# Заставка, выравнивание и подпись одного файла; abi пусто — движок для всех архитектур
pack() {   # pack <выходной файл> [abi]
  python tools/fix_android_splash.py "$TMP/raw.apk" "$TMP/patched.apk" "$SPLASH_COLOR" ${2:-}
  "$BT/zipalign.exe" -p -f 4 "$TMP/patched.apk" "$TMP/aligned.apk"
  "$BT/apksigner.bat" sign --ks "$KS" --ks-key-alias "$KS_USER" --ks-pass env:KS_PASS --key-pass env:KS_PASS --out "$1" "$TMP/aligned.apk"
  "$BT/apksigner.bat" verify --print-certs "$1" | grep -m1 "SHA-256" || { echo "подпись не прошла проверку"; exit 1; }
  rm -f build/tmp/patched.apk build/tmp/aligned.apk "$1.idsig"
}

echo "2/2 заставка, выравнивание, подпись"
if [ "$MODE" = debug ]; then
  pack build/BlockBoom-debug.apk
else
  pack build/BlockBoom.apk arm64-v8a
  pack build/BlockBoom-32bit.apk armeabi-v7a
fi
rm -f build/tmp/raw.apk build/tmp/raw.apk.idsig
rmdir build/tmp 2>/dev/null || true
ls -la build/*.apk
