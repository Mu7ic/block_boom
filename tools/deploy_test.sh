#!/usr/bin/env bash
# Проверка обновления из deploy/setup-kyrbo.sh: копия data.json перед обновлением и откат,
# если новый сервер не ответил на /health. Ничего настоящего не трогает: код и данные выдуманные,
# лежат во временной папке, а systemctl, curl и npm заменены заглушками.
# Запуск:  bash tools/deploy_test.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
check() { if [ "$1" = 0 ]; then echo "ok   $2"; else echo "FAIL $2"; fails=$((fails + 1)); fi; }
is() { [ "$1" = "$2" ]; }

# «GitHub»: репозиторий с сервером. В файле server/works написано, отвечает ли эта версия на /health.
ORIGIN="$T/origin"
git init -q -b main "$ORIGIN"
git -C "$ORIGIN" config user.email t@t; git -C "$ORIGIN" config user.name t
git -C "$ORIGIN" config core.autocrlf false
publish() {   # publish <yes|no> — выложить новую версию сервера
  mkdir -p "$ORIGIN/server"; echo "$1" > "$ORIGIN/server/works"; echo "$RANDOM$RANDOM" > "$ORIGIN/server/code"
  git -C "$ORIGIN" add -A; git -C "$ORIGIN" commit -q -m "version $1"
}

SETUP_LIB=1 source "$HERE/deploy/setup-kyrbo.sh"
set +e
# Вместо /opt/blockboom и GitHub — временная папка и выдуманный репозиторий
DIR="$T/opt"; BRANCH=main; REPO="$ORIGIN"; UPSTREAM=127.0.0.1:1; HEALTH_TRIES=2; HEALTH_PAUSE=0

# Заглушки вместо настоящих команд сервера
RUNNING=0; LOG="$T/log"; : > "$LOG"
systemctl() {
  echo "systemctl $*" >> "$LOG"
  case "$1" in
    stop) RUNNING=0 ;;
    start)
      RUNNING=1
      # «сломанная» версия при запуске ещё и портит данные
      if [ "$(cat "$DIR/server/works")" = no ] && [ -f "$DIR/server/data.json" ]; then echo 'испорчено новой версией' > "$DIR/server/data.json"; fi ;;
  esac
}
curl() { [ "$RUNNING" = 1 ] && [ "$(cat "$DIR/server/works")" = yes ]; }
npm() { echo "npm $*" >> "$LOG"; }
chown() { :; }
journalctl() { echo "(журнал сервиса)"; }
du() { echo 1K; }

# --- 1. Первая установка: данных ещё нет
publish yes
fetch_code >/dev/null 2>&1
restart_checked >/dev/null 2>&1; rc=$?
check $(( rc != 0 || $(ls "$DIR/server/backups" 2>/dev/null | wc -l) != 0 )) "первая установка: данных нет, копировать нечего, сервер запущен"

# --- 2. Обычное обновление: копия сделана до запуска нового кода, данные на месте
echo '{"players":{"a":{"rating":1010}}}' > "$DIR/server/data.json"
V1=$(git -C "$DIR" rev-parse HEAD)
publish yes
: > "$LOG"
fetch_code >/dev/null 2>&1
restart_checked >/dev/null 2>&1; rc=$?
copy=$(ls "$DIR/server/backups"/deploy-*.json 2>/dev/null | head -1)
[ "$rc" = 0 ] && [ -n "$copy" ] && is "$(cat "$copy")" '{"players":{"a":{"rating":1010}}}' && [ "$(git -C "$DIR" rev-parse HEAD)" != "$V1" ]
check $? "обновление: перед ним сделана копия data.json, работает новая версия"
is "$(tr '\n' ' ' < "$LOG")" "systemctl stop blockboom systemctl start blockboom "
check $? "обновление: сервис сначала остановлен (данные дописаны), потом копия, потом запуск"

# --- 3. Новая версия не отвечает на /health: возвращаются прежний код и прежние данные
V2=$(git -C "$DIR" rev-parse HEAD)
echo '{"players":{"a":{"rating":1020}}}' > "$DIR/server/data.json"
publish no
sleep 1                                   # у копии другое имя (в имени — секунды)
fetch_code >/dev/null 2>&1
out=$(restart_checked 2>&1); rc=$?
[ "$rc" != 0 ] && [ "$(git -C "$DIR" rev-parse HEAD)" = "$V2" ]
check $? "сломанная версия: обновление сообщило о неудаче, код возвращён на прежнюю версию"
is "$(cat "$DIR/server/data.json")" '{"players":{"a":{"rating":1020}}}'
check $? "сломанная версия: data.json — как был перед обновлением"
[ "$RUNNING" = 1 ] && curl && echo "$out" | grep -q "ОТКАТ ВЫПОЛНЕН"
check $? "сломанная версия: после отката прежний сервер запущен и отвечает"
is "$(cat "$DIR"/server/data.json.failed-* 2>/dev/null)" 'испорчено новой версией'
check $? "сломанная версия: файл, который успела записать новая версия, оставлен рядом"

# --- 4. Сервер не отвечает, а код не менялся: откатывать не на что, данные не трогаем
echo no > "$DIR/server/works"             # сломалось что-то помимо кода
echo '{"players":{"a":{"rating":1030}}}' > "$DIR/server/data.json"
PREV=$(git -C "$DIR" rev-parse HEAD)
systemctl() { case "$1" in stop) RUNNING=0 ;; start) RUNNING=1 ;; esac; }
out=$(restart_checked 2>&1); rc=$?
[ "$rc" != 0 ] && is "$(cat "$DIR/server/data.json")" '{"players":{"a":{"rating":1030}}}' && echo "$out" | grep -q "Откатывать не на что"
check $? "код не менялся, а сервер не отвечает: данные не тронуты, причина названа"
git -C "$DIR" checkout -q -- server/works

# --- 5. Копий перед обновлением хранится не больше пяти
for k in 1 2 3 4 5 6 7; do echo x > "$DIR/server/backups/deploy-2020010$k-000000.json"; touch -d "2020-01-0$k" "$DIR/server/backups/deploy-2020010$k-000000.json"; done
sleep 1
backup_data >/dev/null
n=$(ls "$DIR/server/backups"/deploy-*.json | wc -l)
[ "$n" = 5 ] && [ ! -f "$DIR/server/backups/deploy-20200101-000000.json" ] && [ -f "$DATA_COPY" ]
check $? "копий перед обновлением хранится пять, старые удалены (сейчас $n)"

bash -n "$HERE/deploy/setup-kyrbo.sh"
check $? "в самом скрипте нет ошибок синтаксиса"
if [ "$fails" = 0 ]; then echo "ВСЁ ХОРОШО: обновление сервера с копией и откатом"; else echo "ОШИБОК: $fails"; fi
exit "$fails"
