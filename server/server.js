// Сервер онлайн-боя «Блок Бум!»
// - отдаёт игру (../index.html) по HTTP
// - по WebSocket на /ws держит комнаты на двоих: код из 4 цифр, общий таймер 3 минуты,
//   пересылает сопернику состояние поля, в конце сам объявляет итог.
// - быстрый поиск соперника с рейтингом Эло (бои по коду комнаты рейтинг не меняют)
// - ежедневный вызов: таблица лучших результатов дня
// Профили и таблицы хранятся в data.json рядом с сервером (переменная DATA_FILE).
//
// Запуск:  cd server && npm install && npm start      (порт: переменная PORT, по умолчанию 8765)

const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const net = require('net');
const zlib = require('zlib');
const { WebSocketServer } = require('ws');

// Только для проверок (tools/rating_test.js): сдвиг часов сервера, чтобы бой пришёлся на смену недели
if (Number(process.env.CLOCK_SHIFT_MS)) {
  const real = Date.now, shift = Number(process.env.CLOCK_SHIFT_MS);
  Date.now = () => real() + shift;
}
const PORT = Number(process.env.PORT) || 8765;
const HOST = process.env.HOST || '0.0.0.0';
const GAME_FILE = path.join(__dirname, '..', 'index.html');

const COUNTDOWN = 3000;          // отсчёт «3-2-1» перед стартом, мс
const DURATION = Number(process.env.DURATION_MS) || 180000; // длительность боя, мс (для тестов можно сократить)
const GRACE = 1500;              // ждём запоздавшие ходы после конца, мс
const WAIT_TTL = 15 * 60 * 1000; // комната без соперника живёт 15 минут
// Обрыв связи в бою: столько сервер держит место игрока. Время боя при этом идёт. Вернулся — играет дальше,
// не вернулся — поражение, как при выходе кнопкой.
const HOLD_MS = Number(process.env.HOLD_MS) || 20000;
const DATA_FILE = process.env.DATA_FILE || path.join(__dirname, 'data.json');
const START_RATING = 1000;
const DAILY_KEEP = 7;            // сколько дней хранить таблицы ежедневного вызова
const DAILY_TOP = 10;

// ---------- Хранилище: профили (рейтинг) и таблицы дня ----------
// Игрок опознаётся по случайному токену, который клиент создаёт сам и хранит у себя.
// Токен никому не показывается: в таблицах только имена и очки.
// Файл пишется целиком: сначала во временный data.json.tmp, потом одним действием подменяет data.json,
// так что data.json всегда цел. Раз в день рядом, в папке backups, остаётся копия; хранятся последние 7.
const BACKUP_DIR = process.env.BACKUP_DIR || path.join(path.dirname(DATA_FILE), 'backups');
const BACKUP_KEEP = 7;
const SAVE_DELAY = 1000;             // изменения копятся секунду и пишутся одним разом
const EMPTY_DB = () => ({ players: {}, daily: {}, act: {}, stats: {}, backups: {}, codes: {} });
const copyName = day => path.join(BACKUP_DIR, `data-${day}.json`);
const listCopies = () => {            // имена копий, от новой к старой
  try { return fs.readdirSync(BACKUP_DIR).filter(f => /^data-\d{4}-\d\d-\d\d\.json$/.test(f)).sort().reverse(); } catch (e) { return []; }
};
// Прочитать базу из файла; ошибка — если файл не читается или в нём не база игроков
function readDb(file) {
  const d = JSON.parse(fs.readFileSync(file, 'utf8'));
  if (!d || typeof d !== 'object' || Array.isArray(d) || !d.players || typeof d.players !== 'object') throw new Error('в файле нет базы игроков');
  return { ...EMPTY_DB(), ...d };
}
// Запуск. Файла и копий нет — первый запуск, пустая база. Файл не читается (или пропал, а копии есть) —
// берём последнюю исправную копию, а повреждённый файл сохраняем рядом. Исправной копии нет —
// не запускаемся: пустая база через секунду записалась бы поверх того, что ещё можно спасти.
function loadDb() {
  const exists = fs.existsSync(DATA_FILE);
  let why = 'файл пропал';
  if (exists) {
    try { return readDb(DATA_FILE); } catch (e) { why = e.message; }
  } else if (!listCopies().length) return EMPTY_DB();
  for (const f of listCopies()) {
    let d;
    try { d = readDb(path.join(BACKUP_DIR, f)); } catch (e) { console.error(`data.json: копия ${f} тоже не читается (${e.message})`); continue; }
    if (exists) {
      const keep = `${DATA_FILE}.corrupt-${new Date().toISOString().replace(/[-:T]/g, '').slice(0, 14)}`;
      fs.copyFileSync(DATA_FILE, keep);
      console.error(`data.json повреждён (${why}). Повреждённый файл сохранён как ${path.basename(keep)}, база взята из копии ${f}.`);
    } else console.error(`data.json: ${why}, база взята из копии ${f}.`);
    restored = true;
    return d;
  }
  console.error(`data.json повреждён (${why}), исправной копии в папке ${path.basename(BACKUP_DIR)} нет. Сервер не запущен, файл не тронут.\n`
    + 'Что делать: положите исправный data.json на место повреждённого; если данных не жалко — уберите повреждённый файл, и сервер начнёт с пустой базы.');
  process.exit(78);                    // особый код: systemd с ним сервис не перезапускает (см. deploy/blockboom.service)
}
let restored = false;                // база поднята из копии — её надо сразу записать в data.json
let db = loadDb();

// ---------- Запись: строго по очереди ----------
// saveDb() только помечает, что есть изменения. Пишет один «писатель»: новая запись начинается
// не раньше, чем закончилась предыдущая, поэтому две записи никогда не делят один data.json.tmp.
const SAVE_LOG = !!process.env.SAVE_LOG;                    // для проверок: писать о каждой записи
const SAVE_SLOW_MS = Number(process.env.SAVE_SLOW_MS) || 0; // для проверок: «медленный диск»
let saveTimer = null, dirty = false, writing = null, saveN = 0, stopping = false;
function saveDb() {
  dirty = true;
  if (saveTimer || writing || stopping) return;
  saveTimer = setTimeout(writeDb, SAVE_DELAY);
}
function writeDb() {
  saveTimer = null;
  if (writing || !dirty) return writing;
  dirty = false;
  const n = ++saveN, t0 = process.hrtime.bigint();
  const json = JSON.stringify(db);
  const packMs = Number(process.hrtime.bigint() - t0) / 1e6;
  if (SAVE_LOG) console.log(`запись data.json: начало #${n}`);
  const tmp = DATA_FILE + '.tmp';
  writing = (async () => {
    try {
      const fh = await fs.promises.open(tmp, 'w');
      try { await fh.writeFile(json); await fh.sync(); } finally { await fh.close(); }
      if (SAVE_SLOW_MS) await new Promise(r => setTimeout(r, SAVE_SLOW_MS));
      await fs.promises.rename(tmp, DATA_FILE);
    } catch (e) {
      dirty = true;                  // не записалось — попробуем ещё раз со следующей записью
      console.error('data.json: запись не удалась:', e.message);
    }
    const ms = Number(process.hrtime.bigint() - t0) / 1e6;
    lastSave = { packMs: Math.round(packMs), ms: Math.round(ms), mb: +(json.length / 1e6).toFixed(1) };
    if (SAVE_LOG) console.log(`запись data.json: конец #${n} (${lastSave.mb} МБ, упаковка ${lastSave.packMs} мс, всего ${lastSave.ms} мс)`);
    else if (packMs > 250) console.warn(`data.json: упаковка базы заняла ${lastSave.packMs} мс (${lastSave.mb} МБ) — на это время сервер замирает`);
    writing = null;
    if (dirty && !stopping) saveTimer = setTimeout(writeDb, SAVE_DELAY);
  })();
  return writing;
}
let lastSave = null;                 // сколько длилась последняя запись — видно в /health

// ---------- Копия раз в день ----------
// Копируем уже записанный data.json (он всегда цел), в очередь с записями, чтобы не пересечься.
let copying = false;
async function dailyCopy() {
  const day = new Date(Date.now()).toISOString().slice(0, 10);
  if (copying || stopping || fs.existsSync(copyName(day))) return;
  copying = true;
  try {
    while (writing) await writing;
    if (dirty) { clearTimeout(saveTimer); await writeDb(); }   // в копию нового дня попадает всё, что уже изменилось
    if (!fs.existsSync(DATA_FILE)) return;
    fs.mkdirSync(BACKUP_DIR, { recursive: true });
    await fs.promises.copyFile(DATA_FILE, copyName(day) + '.tmp');
    await fs.promises.rename(copyName(day) + '.tmp', copyName(day));
    for (const f of listCopies().slice(BACKUP_KEEP)) fs.unlinkSync(path.join(BACKUP_DIR, f));
    console.log(`копия данных за ${day} сделана, хранится копий: ${listCopies().length}`);
  } catch (e) {
    console.error('data.json: копия не сделана:', e.message);
  } finally { copying = false; }
}
if (restored) dirty = true;
dailyCopy();
setInterval(dailyCopy, Number(process.env.BACKUP_CHECK_MS) || 10 * 60 * 1000);

// ---------- Остановка ----------
// systemd останавливает сервис сигналом SIGTERM, Ctrl+C в консоли — SIGINT. Дожидаемся идущей записи,
// дописываем последние изменения и только потом выходим.
async function shutdown(sig) {
  if (stopping) return;
  stopping = true;
  clearTimeout(saveTimer);
  try {
    while (writing) await writing;
    if (dirty) {
      fs.writeFileSync(DATA_FILE + '.tmp', JSON.stringify(db));
      fs.renameSync(DATA_FILE + '.tmp', DATA_FILE);
      dirty = false;
    }
    console.log(`остановка (${sig}): данные записаны`);
    process.exit(0);
  } catch (e) {
    console.error(`остановка (${sig}): данные НЕ записаны:`, e.message);
    process.exit(1);
  }
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
const validId = id => typeof id === 'string' && /^[a-f0-9]{16,64}$/.test(id);

// ---------- Копия прогресса и код восстановления ----------
// db.backups[id] = { data: строка JSON с сохранением игры, at: время, code }
// db.codes[code] = id. Код — как пароль: кто его знает, тот забирает прогресс и рейтинг.
const BACKUP_MAX = 16000;                              // символов в копии
const CODE_ABC = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';   // без похожих O/0, I/1
const RESTORE_TRIES_PER_HOUR = 10;                     // попыток ввести код с одного IP
const restoreTries = new Map();                        // ip → [время попыток]
function newBackupCode() {
  let c;
  do {
    const b = crypto.randomBytes(12);
    c = Array.from(b, x => CODE_ABC[x % 32]).join('');
  } while (db.codes[c]);
  return c;
}
const fmtCode = c => c.match(/.{4}/g).join('-');
const normCode = s => String(s || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
function restoreAllowed(ip) {
  const now = Date.now();
  const t = (restoreTries.get(ip) || []).filter(x => now - x < 3600000);
  if (t.length >= RESTORE_TRIES_PER_HOUR) { restoreTries.set(ip, t); hit('restore'); return false; }
  t.push(now);
  restoreTries.set(ip, t);
  return true;
}

// ---------- Защита от накруток ----------
// 1. Договорные бои: одна и та же пара разыгрывает рейтинг не больше PAIR_RATED_PER_DAY раз в день,
//    а игрок с соперниками из своей сети (один IP: семья, два своих телефона) — не больше
//    SAME_NET_RATED_PER_DAY раз в день. Дальше бои идут, но без рейтинга.
//    У мобильных операторов один адрес делят сотни незнакомых людей. Адрес, с которого за день играло
//    SHARED_NET_IDS и больше разных игроков, считаем общим: для него предел боёв «в своей сети» намного
//    выше (SHARED_NET_RATED_PER_DAY), а от договорных боёв защищает предел на пару.
// 2. Счёт: сервер ведёт серию комбо и число клеток на поле каждого игрока и не принимает ход,
//    который даёт больше очков, чем возможно по правилам (см. checkMove).
// 3. Частота: ограничены соединения и сообщения с одного IP, новые профили и результаты вызова дня.
const PAIR_RATED_PER_DAY = 3;
const SAME_NET_RATED_PER_DAY = 3;
const SHARED_NET_IDS = 8;            // столько разных игроков за день с одного адреса — это уже не домашняя сеть
const SHARED_NET_RATED_PER_DAY = 12;
// Пределы на адрес рассчитаны на адрес мобильного оператора: десятки игроков сразу, сотни за день.
// Они останавливают только поток с одной машины, а не людей.
const MAX_CONN_PER_IP = Number(process.env.MAX_CONN_PER_IP) || 200;
const MAX_NEW_IDS_PER_CONN = 3;      // одна игра создаёт один профиль; больше трёх с одного соединения — это скрипт
const MAX_MSG_PER_10S = 80;          // сообщений с одного соединения за 10 секунд
const MAX_NEW_IDS_PER_IP_DAY = Number(process.env.MAX_NEW_IDS_PER_IP_DAY) || 300;
const MIN_MOVE_MS = 150;             // в среднем быстрее человек фигуры не ставит
const MOVE_BURST = 4;                // столько ходов может прийти подряд без паузы
// Потолок результата вызова дня — см. DAILY_MAX_SCORE ниже, рядом с правилами очков.
const DAILY_MIN_GAP = 8000;          // результат вызова дня — не чаще раза в 8 секунд
// Правила очков — как в scripts/scoring.gd (и в index.html): клетка фигуры 1 очко,
// убранная клетка 5 × серия (10, если поле очищено целиком).
const SCORE = { cell: 1, cleared: 5, clearedPerfect: 10, perfectCombo: 5, grace: 3 };
// Сборки с другими правилами очков набирают за тот же ход в разы больше или меньше (1.21 — вчетверо,
// 1.26–1.27 — в двадцать раз больше, чем 1.28), поэтому в бои и в вызов дня пускаем только сборки
// не старее MIN_BUILD: у всех, кто встретился, правила одни. Остальным сервер отвечает «Обнови игру».
// Классика и Аркада идут без сервера и у старых сборок работают как раньше.
// ПОМЕНЯЛИСЬ ПРАВИЛА ОЧКОВ — поднять MIN_BUILD до номера сборки, в которой они поменялись.
const MIN_BUILD = 29;                // 1.28: 5 очков за убранную клетку × серия
const UPDATE_MSG = 'Обнови игру · Update the game';   // старые сборки показывают текст как есть, перевода у них нет
// Потолок результата вызова дня. По симуляции (tools/classic_sim.gd -- games=1000 mode=daily) сильный игрок
// набирает там обычно 4–5 тысяч, в одной партии из десяти — больше 17 тысяч, а лучшая из тысячи — 46 тысяч:
// фигуры случайные и партии короткие. Потолок — вчетверо выше лучшей партии симуляции.
const DAILY_MAX_SCORE = 200000;

// ---------- Журнал: сколько раз за день сработал каждый предел ----------
// Только счётчики, без адресов и id: по ним видно, не мешают ли пределы обычным игрокам
// (например, людям с одного адреса мобильного оператора). Хранятся в базе 14 дней.
const LIMIT_NAMES = {
  conn: 'соединений с адреса', msgs: 'сообщений в 10 с', newIds: 'новых профилей с адреса', newIdsConn: 'новых профилей с соединения',
  restore: 'попыток кода восстановления', pairLimit: 'боёв пары (без рейтинга)', sameNet: 'боёв в своей сети (без рейтинга)',
  sharedNet: 'боёв на общем адресе (без рейтинга)',
};
function hit(name) {
  const day = dayStr();
  db.limits = db.limits || {};
  const t = db.limits[day] || (db.limits[day] = {});
  t[name] = (t[name] || 0) + 1;
  for (const d of Object.keys(db.limits).sort().slice(0, -14)) delete db.limits[d];
  saveDb();
}
const limitsLogged = {};             // день → что уже напечатано
function logLimits() {
  for (const day of [dayStr(Date.now() - 86400000), dayStr()]) {
    const t = (db.limits || {})[day];
    if (!t) continue;
    const line = `пределы за ${day}: ` + Object.entries(t).map(([k, n]) => `${LIMIT_NAMES[k] || k} — ${n}`).join(', ');
    if (limitsLogged[day] !== line) console.log(line);
    limitsLogged[day] = line;
  }
  for (const d of Object.keys(limitsLogged)) if (d < dayStr(Date.now() - 86400000)) delete limitsLogged[d];
}
setInterval(logLimits, Number(process.env.LIMITS_LOG_MS) || 3600000);

const netIds = {};       // день → { ip: { id: 1 } } — сколько разных игроков сегодня играло с адреса
const pairRated = {};    // день → { 'idA|idB': число рейтинговых боёв }
const sameNetRated = {}; // день → { id: число рейтинговых боёв с соперником из своей сети }
const newIds = {};       // день → { ip: число новых профилей }
const connByIp = new Map();
const pairKey = (a, b) => [a.pid, b.pid].sort().join('|');
function bump(table, key) {
  const day = dayStr();
  for (const d of Object.keys(table)) if (d !== day) delete table[d];
  const t = table[day] || (table[day] = {});
  return (t[key] = (t[key] || 0) + 1);
}
const peek = (table, key) => (table[dayStr()] || {})[key] || 0;

// Почему бой этой пары не идёт в рейтинг ('' — идёт)
function seenOnNet(ws) {
  if (!ws.ip || !ws.pid) return;
  const day = dayStr();
  for (const d of Object.keys(netIds)) if (d !== day) delete netIds[d];
  const t = netIds[day] || (netIds[day] = {});
  (t[ws.ip] || (t[ws.ip] = {}))[ws.pid] = 1;
}
const netSize = ip => Object.keys((netIds[dayStr()] || {})[ip] || {}).length;
function unrankedWhy(a, b) {
  if (peek(pairRated, pairKey(a, b)) >= PAIR_RATED_PER_DAY) { hit('pairLimit'); return 'pairLimit'; }
  if (a.ip && a.ip === b.ip) {
    const shared = netSize(a.ip) >= SHARED_NET_IDS;
    if (Math.max(peek(sameNetRated, a.pid), peek(sameNetRated, b.pid)) >= (shared ? SHARED_NET_RATED_PER_DAY : SAME_NET_RATED_PER_DAY)) {
      hit(shared ? 'sharedNet' : 'sameNet');
      return 'sameNet';
    }
  }
  return '';
}
// Рейтинговый бой состоялся — учитываем его в дневных лимитах
function countRated(a, b) {
  bump(pairRated, pairKey(a, b));
  if (a.ip && a.ip === b.ip) { bump(sameNetRated, a.pid); bump(sameNetRated, b.pid); }
}

// Новый профиль с этого IP: false — лимит на сегодня исчерпан
function allowNewId(ip, ws) {
  if (ws && (ws.newIds || 0) >= MAX_NEW_IDS_PER_CONN) { hit('newIdsConn'); return false; }
  if (ip && peek(newIds, ip) >= MAX_NEW_IDS_PER_IP_DAY) { hit('newIds'); return false; }
  if (ws) ws.newIds = (ws.newIds || 0) + 1;
  if (ip) bump(newIds, ip);
  return true;
}

// Проверка хода в бою. st — состояние игрока на сервере:
// { score: принятый счёт, claimed: счёт со слов клиента, combo, miss, cnt: клеток на поле, at }.
// Сервер сам копит счёт: за ход прибавляет не больше, чем возможно по правилам. Невозможный ход
// очков не даёт, но бой продолжается — случайный сбой стоит одного хода, а не всей игры.
function checkMove(st, m, now) {
  const claimed = Math.floor(Number(m.score)) || 0;
  const gain = Math.max(0, claimed - st.claimed);
  st.claimed = Math.max(st.claimed, claimed);
  const board = Array.isArray(m.board) && m.board.length === 64 ? m.board : null;
  const cnt = board ? board.filter(c => c).length : st.cnt;
  const before = st.cnt;
  st.cnt = cnt;
  if (m.reset) { st.combo = 0; st.miss = 0; return gain === 0; }   // нет ходов — поле очищено, очков за это нет
  if (!Array.isArray(m.placed)) return gain === 0;                 // сообщение без хода (начало боя)
  const p = m.placed.length, c = Array.isArray(m.cleared) ? m.cleared.length : 0, n = Math.floor(Number(m.n)) || 0;
  // Темп: в среднем не чаще хода в MIN_MOVE_MS. Соседние сообщения могут прийти вплотную
  // (клиент шлёт ход после подбора новых фигур), поэтому считаем запас, а не паузу между двумя ходами.
  st.tok = Math.min(MOVE_BURST, st.tok + (now - st.at) / MIN_MOVE_MS);
  st.at = now;
  const fast = st.tok < 1;
  if (!fast) st.tok -= 1;
  let ok = p >= 1 && p <= 9 && n >= 0 && n <= 6 && !fast;
  // n линий — это минимум 8n клеток минус пересечения строк со столбцами
  if (n > 0 ? c < 8 * n - Math.floor(n / 2) * Math.ceil(n / 2) : c !== 0) ok = false;
  if (board && cnt !== before + p - c) ok = false;                 // клетки не берутся из ниоткуда
  if (!ok) { st.combo = 0; st.miss = 0; return gain === 0; }
  // серия растёт на число очищенных линий — как в игре (scripts/scoring.gd)
  if (n > 0) { st.combo += n + (cnt === 0 ? SCORE.perfectCombo : 0); st.miss = 0; } else if (++st.miss >= SCORE.grace) st.combo = 0;
  // убранная клетка — 5 очков × серия (10, если поле очищено целиком); ряд из 8 при серии ×23 — 920
  const max = p * SCORE.cell + (n > 0 ? c * (cnt === 0 ? SCORE.clearedPerfect : SCORE.cleared) * st.combo : 0);
  st.score += Math.min(gain, max);
  return gain <= max;
}
// ---------- Ники уникальны ----------
// У каждого игрока свой ник: без учёта регистра и лишних пробелов. Ники ботов тоже заняты.
// Кто не ввёл ник (или оставил «Игрок»/«Player»), получает свободный вида Player4821.
const takenNames = new Map();          // ключ ника → id игрока или 'bot'
const nameKey = n => String(n || '').toLowerCase().replace(/\s+/g, ' ').trim();
// «Ника нет»: пусто или просто «Игрок»/«Player». Выданный сервером ник (Player57) — уже настоящий:
// раньше он тоже считался «никаким», и сервер выдавал игроку новый при каждом входе и перезапуске.
const isDefaultName = n => !n || /^(игрок|player)$/i.test(String(n).trim());
function freeName(base) {
  const stem = (isDefaultName(base) ? 'Player' : String(base)).slice(0, 12);
  for (let k = 0; k < 200; k++) {
    const n = stem + (k < 40 ? Math.floor(10 + Math.random() * 90) : Math.floor(1000 + Math.random() * 9000));
    if (!takenNames.has(nameKey(n))) return n;
  }
  return stem + Date.now().toString(36).slice(-4);
}
// Свободен ли ник для игрока id (свой собственный ник — свободен)
const nameFree = (id, name) => { const o = takenNames.get(nameKey(name)); return !o || o === id; };
function setName(id, p, name) {
  if (p.name && takenNames.get(nameKey(p.name)) === id) takenNames.delete(nameKey(p.name));
  p.name = name;
  takenNames.set(nameKey(name), id);
  saveDb();
}
// Игрок просит ник wanted. Возвращает занятый ник, если отказали (тогда у игрока остаётся прежний или выдаётся свободный)
function claimName(id, p, wanted) {
  const mine = p.name && takenNames.get(nameKey(p.name)) === id;
  if (isDefaultName(wanted)) {                      // ник не введён — нужен хоть какой-то свой
    if (!mine || isDefaultName(p.name)) setName(id, p, freeName('Player'));
    return '';
  }
  if (mine && nameKey(wanted) === nameKey(p.name)) { if (p.name !== wanted) setName(id, p, wanted); return ''; }
  if (nameFree(id, wanted)) { setName(id, p, wanted); return ''; }
  if (!mine || isDefaultName(p.name)) setName(id, p, freeName(wanted));
  return wanted;
}
// Имя для гостя без профиля (веб-версия в комнате по коду): чужой ник занять нельзя
const guestName = n => (takenNames.has(nameKey(n)) || isDefaultName(n) ? freeName(n) : n);
// При запуске: ники ботов заняты, у игроков убираются повторы (ник остаётся у того, кто больше играл)
function indexNames() {
  takenNames.clear();
  for (const n of BOT_NAMES) takenNames.set(nameKey(n), 'bot');
  let fixed = 0;
  for (const [id, p] of Object.entries(db.players).sort((x, y) => (y[1].games || 0) - (x[1].games || 0))) {
    if (isDefaultName(p.name) || takenNames.has(nameKey(p.name))) { p.name = freeName(p.name); fixed++; }
    takenNames.set(nameKey(p.name), id);
  }
  if (fixed) saveDb();
}

function profile(id, name, ip, ws) {
  if (!validId(id)) return null;
  let p = db.players[id];
  if (!p) {
    if (!allowNewId(ip, ws)) return null;
    p = db.players[id] = { name: '', rating: START_RATING, games: 0, wins: 0 };
    saveDb();
  }
  if (!p.id) p.id = id;   // нужен, чтобы найти игрока в итогах сезона
  // name === undefined — ник не присылали (просто запрос профиля): выдаём свой, только если его ещё нет
  p.nameTaken = name === undefined ? (p.name ? '' : claimName(id, p, '')) : claimName(id, p, name);
  rollSeason(p);
  return p;
}
const publicProfile = p => ({
  t: 'profile', rating: p.rating, games: p.games, wins: p.wins, latest: LATEST.code,
  name: p.name, nameTaken: p.nameTaken || undefined,   // nameTaken — ник, в котором отказали: он занят
  ...placeOf(p),
  season: { id: seasonId(), left: Math.max(0, Math.round((seasonEnd() - Date.now()) / 1000)) },
  reward: p.reward || null,
});

// ---------- Сезоны: неделя с понедельника (UTC) ----------
// В конце сезона игрок, сыгравший хотя бы один рейтинговый бой, получает ключи по лиге,
// а рейтинг у всех сбрасывается к стартовому — каждую неделю гонка начинается заново.
// Пороги лиг — как в игре (BB.LEAGUES): Серебро 1100, Золото 1180, Платина 1260, Алмаз 1350
const SEASON_KEYS = [[1350, 6], [1260, 4], [1180, 3], [1100, 2], [0, 1]];
// Номер лиги по рейтингу: 0 — Бронза … 4 — Алмаз (пороги те же, что в scripts/data.gd, LEAGUES)
const LEAGUE_MIN = SEASON_KEYS.map(([r]) => r).reverse();
const leagueOf = rating => LEAGUE_MIN.reduce((lg, min, i) => (rating >= min ? i : lg), 0);
function seasonStart(ms = Date.now()) {
  const d = new Date(ms);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() - (d.getUTCDay() + 6) % 7);
}
const seasonEnd = (ms = Date.now()) => seasonStart(ms) + 7 * 86400000;
const seasonId = (ms = Date.now()) => new Date(seasonStart(ms)).toISOString().slice(0, 10);
// Итоги прошлого сезона: десять лучших по рейтингу среди сыгравших хотя бы один рейтинговый бой.
// Снимаются один раз — при первом обращении в новом сезоне, пока рейтинг ещё никому не сброшен.
function snapshotSeason(cur) {
  if (db.snap && db.snap.season === cur && db.botSeason === cur) return;
  const prev = seasonId(seasonStart() - 86400000);
  if (!db.snap || db.snap.season !== cur) {
    // Места считаются среди игроков и ботов вместе: боты — такие же участники сезона
    const list = Object.entries(db.players)
      .filter(([, q]) => q.season === prev && q.seasonGames > 0)
      .map(([id, q]) => ({ id, rating: q.rating, wins: q.wins }));
    if (db.botSeason === prev) for (const bt of db.bots || []) if (bt.g > 0) list.push({ rating: bt.r, wins: bt.w });
    list.sort((x, y) => y.rating - x.rating || y.wins - x.wins);
    const top = {};
    list.slice(0, 10).forEach((e, i) => { if (e.id) top[e.id] = i + 1; });
    db.snap = { season: cur, of: prev, top };
  }
  // Новый сезон у ботов: рейтинг к стартовому, счётчики боёв с нуля
  if (Array.isArray(db.bots) && db.botSeason !== cur) {
    for (const bt of db.bots) { bt.r = START_RATING; bt.g = 0; bt.w = 0; bt.pk = 0; }
    db.botSimAt = seasonStart();
  }
  db.botSeason = cur;
  saveDb();
}
function rollSeason(p) {
  const cur = seasonId();
  if (p.season === cur) return;
  snapshotSeason(cur);
  if (p.season && p.seasonGames > 0) {
    // rank — место в десятке лучших прошлого сезона (0 — не в десятке); призы за него выдаёт игра
    const rank = (db.snap.of === p.season && p.id && db.snap.top[p.id]) || 0;
    p.reward = { season: p.season, rating: p.rating, keys: SEASON_KEYS.find(([r]) => p.rating >= r)[1], rank };
  }
  if (p.season) p.rating = START_RATING;
  p.season = cur;
  p.seasonGames = 0;
  saveDb();
}

// Рейтинг: победа +10, поражение −10. Победил соперника с рейтингом выше — +12, а он теряет только 8.
// Ничья рейтинг не меняет.
const WIN_PTS = 10, UPSET_WIN = 12, UPSET_LOSS = 8;
const RATING_FLOOR = 950;   // ниже рейтинг не опускается ни у игроков, ни у ботов
function points(winnerRating, loserRating) {
  return winnerRating < loserRating ? [UPSET_WIN, -UPSET_LOSS] : [WIN_PTS, -WIN_PTS];
}
// Итог боя для одного игрока: won — true/false/null (ничья); oppRating — рейтинг соперника до боя
function settle(p, won, oppRating, score) {
  rollSeason(p);
  p.seasonGames = (p.seasonGames || 0) + 1;
  p.games++;
  let d = 0;
  if (won === true) { d = points(p.rating, oppRating)[0]; p.wins++; p.lossStreak = 0; p.pityAt = 2 + (Math.random() < 0.5 ? 1 : 0); }
  else if (won === false) { d = points(oppRating, p.rating)[1]; p.lossStreak = (p.lossStreak || 0) + 1; }
  else p.draws = (p.draws || 0) + 1;   // ничья: в карточке игрока она не считается поражением
  // Пол рейтинга: в ответе игроку — то, на сколько рейтинг изменился на самом деле
  const was = p.rating, full = d;
  p.rating = d < 0 ? Math.max(Math.min(was, RATING_FLOOR), was + d) : was + d;
  d = p.rating - was;
  p.peak = Math.max(p.peak || 0, was, p.rating);   // максимальный рейтинг за всё время — для карточки игрока
  settle.floor = d !== full;           // поражение снято не полностью: рейтинг упёрся в минимум
  // Средний счёт игрока в боях — по нему подбирается сила бота-соперника
  if (score > 0) p.avg = p.avg ? Math.round(p.avg * 0.7 + score * 0.3) : score;
  saveDb();
  return d;
}
function rate(pa, pb, result, sa = 0, sb = 0) {   // result: 1 — победил a, 0 — b, 0.5 — ничья
  // Бой мог начаться в одну неделю, а закончиться в следующую: сначала сброс сезона у обоих,
  // потом сравниваем рейтинги — иначе «кто сильнее» считалось бы по рейтингу прошлой недели
  rollSeason(pa); rollSeason(pb);
  const ra = pa.rating, rb = pb.rating;
  const da = settle(pa, result === 0.5 ? null : result === 1, rb, sa), fa = settle.floor;
  const dbb = settle(pb, result === 0.5 ? null : result === 0, ra, sb), fb = settle.floor;
  return [da, dbb, fa, fb];
}

// День в UTC, как у клиента: 2026-11-27
const dayStr = (ms = Date.now()) => new Date(ms).toISOString().slice(0, 10);
function dailyBoard(day) {
  const b = db.daily[day] || {};
  return Object.entries(b).map(([id, e]) => ({ id, name: e.name, score: e.score })).sort((x, y) => y.score - x.score);
}
function dailyReply(day, id) {
  const all = dailyBoard(day);
  const i = all.findIndex(e => e.id === id);
  return {
    t: 'dailyTop', day, total: all.length,
    rank: i >= 0 ? i + 1 : 0, best: i >= 0 ? all[i].score : 0,
    top: all.slice(0, DAILY_TOP).map(e => ({ name: e.name, score: e.score, you: e.id === id })),
  };
}
function pruneDaily() {
  const days = Object.keys(db.daily).sort();
  while (days.length > DAILY_KEEP) delete db.daily[days.shift()];
}

// ---------- HTTP: отдаём игру ----------
const server = http.createServer((req, res) => {
  const url = req.url.split('?')[0];
  if (url === '/health') {
    res.writeHead(200, { 'Content-Type': 'text/plain' });
    res.end(`ok rooms=${rooms.size} players=${wss.clients.size} queue=${queue.length}` + (lastSave ? ` save=${lastSave.ms}ms pack=${lastSave.packMs}ms size=${lastSave.mb}MB` : ''));
    return;
  }
  if (url.startsWith('/blockboom')) return serveSite(url, req, res);
  if (url !== '/' && url !== '/index.html') {
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Не найдено');
    return;
  }
  fs.readFile(GAME_FILE, (err, data) => {
    if (err) {
      res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Файл игры не найден');
      return;
    }
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' });
    res.end(data);
  });
});

// ---------- Версия игры: клиент старее LATEST.code показывает «Есть обновление» ----------
let LATEST = { code: 0, name: '' };
try { LATEST = { ...LATEST, ...JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'site', 'version.json'), 'utf8')) }; } catch (e) { /* нет файла — подсказки не будет */ }

// ---------- Сборка игрока ----------
// Игра присылает номер сборки (ver) в hello, quick, create, join, invite и daily. Сборка 1.28 его в этих
// сообщениях ещё не шлёт — для неё номер берётся из статистики (событие ev при запуске, db.act[id].v).
// Номер неизвестен (старая веб-версия, сохранённая файлом) — считаем сборку старой.
function buildOf(ws, m) {
  const v = Math.floor(Number(m.ver)) || 0;
  if (v > 0) ws.ver = v;
  if (ws.ver) return ws.ver;
  const id = validId(m.id) ? m.id : ws.pid;
  return (id && db.act[id] && db.act[id].v) || 0;
}
// true — сборка старая: игроку ушло «Обнови игру», запрос выполнять не надо
function needUpdate(ws, m) {
  if (buildOf(ws, m) >= MIN_BUILD) return false;
  send(ws, { t: 'error', code: 'update', msg: UPDATE_MSG, min: MIN_BUILD });
  return true;
}

// ---------- Статистика: обезличенные события игры ----------
// db.act[id]   = { f: первый день, d: [дни, когда игрок заходил], v: версия, p: платформа }
// db.stats[day] = { opens, games: { режим: число }, secs: секунд в партиях, cs: сумма очков «Классики» }
// Личных данных нет: только случайный токен игрока и счётчики.
const STATS_KEEP = 90;
const STATS_KEY = process.env.STATS_KEY || db.statsKey || (db.statsKey = crypto.randomBytes(12).toString('hex'));
const MODES = ['classic', 'daily', 'arcade', 'duel', 'online'];
function trackEvents(m) {
  const today = dayStr(), minDay = dayStr(Date.now() - 7 * 86400000);
  if (!db.act[m.id] && !allowNewId(m.ip)) return;
  const a = db.act[m.id] || (db.act[m.id] = { f: today, d: [] });
  for (const e of m.list.slice(0, 60)) {
    if (!e || typeof e !== 'object') continue;
    // События, накопленные без сети, приходят со своей датой (не старше недели)
    const day = typeof e.d === 'string' && /^\d{4}-\d\d-\d\d$/.test(e.d) && e.d <= today && e.d >= minDay ? e.d : today;
    if (day < a.f) a.f = day;
    if (!a.d.includes(day)) { a.d.push(day); a.d.sort(); if (a.d.length > 40) a.d.shift(); }
    const s = db.stats[day] || (db.stats[day] = { opens: 0, games: {}, secs: 0, cs: 0 });
    if (e.k === 'open') s.opens++;
    else if (e.k === 'game') {
      const mode = MODES.includes(e.m) ? e.m : 'other';
      s.games[mode] = (s.games[mode] || 0) + 1;
      s.secs += Math.min(3600, Math.max(0, Number(e.t) || 0));
      if (mode === 'classic') s.cs = (s.cs || 0) + Math.min(1e7, Math.max(0, Number(e.s) || 0));
    }
  }
  a.v = Math.floor(Number(m.ver)) || 0;
  a.p = String(m.plat || '').replace(/[^A-Za-z]/g, '').slice(0, 12);
  const days = Object.keys(db.stats).sort();
  while (days.length > STATS_KEEP) delete db.stats[days.shift()];
  saveDb();
}

function statsPage() {
  const acts = Object.values(db.act);
  const pct = (a, b) => b ? Math.round(100 * a / b) + '%' : '—';
  const rows = [];
  for (let k = 0; k < 21; k++) {
    const day = dayStr(Date.now() - k * 86400000);
    const s = db.stats[day] || { opens: 0, games: {}, secs: 0, cs: 0 };
    const dau = acts.filter(a => a.d.includes(day)).length;
    const fresh = acts.filter(a => a.f === day);
    const back = n => {
      const d2 = dayStr(new Date(day + 'T00:00:00Z').getTime() + n * 86400000);
      return d2 > dayStr() ? '…' : pct(fresh.filter(a => a.d.includes(d2)).length, fresh.length);
    };
    const games = Object.values(s.games).reduce((x, y) => x + y, 0);
    rows.push(`<tr><td>${day}</td><td>${dau}</td><td>${fresh.length}</td><td>${back(1)}</td><td>${back(7)}</td><td>${s.opens}</td><td>${games}</td>` +
      `<td>${dau ? (games / dau).toFixed(1) : '—'}</td><td>${games ? (s.secs / games / 60).toFixed(1) : '—'}</td>` +
      MODES.map(mo => `<td>${s.games[mo] || 0}</td>`).join('') +
      `<td>${s.games.classic ? Math.round((s.cs || 0) / s.games.classic) : '—'}</td></tr>`);
  }
  const vers = {};
  for (const a of acts) vers[`${a.p || '?'} v${a.v || '?'}`] = (vers[`${a.p || '?'} v${a.v || '?'}`] || 0) + 1;
  return `<!doctype html><html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>Block Boom — статистика</title>
<style>body{margin:0;padding:24px;background:#161a3a;color:#fff;font:15px system-ui,sans-serif}h1{margin:0 0 6px}p{opacity:.7;margin:4px 0 18px}
.wrap{overflow-x:auto}table{border-collapse:collapse;min-width:900px}th,td{padding:8px 12px;text-align:right;border-bottom:1px solid rgba(255,255,255,.1);white-space:nowrap}
th{font-size:13px;opacity:.7;font-weight:600}td:first-child,th:first-child{text-align:left}tr:hover td{background:rgba(255,255,255,.05)}</style></head><body>
<h1>Block Boom — статистика</h1>
<p>Всего игроков: ${acts.length} · сейчас на сервере: ${wss.clients.size} · последняя версия: ${LATEST.name} (${LATEST.code}) · установки: ${Object.entries(vers).map(([k, v]) => `${k} — ${v}`).join(', ') || '—'}</p>
<p>Дни по UTC. «Вернулись» — доля новых игроков этого дня, зашедших через 1 и 7 дней («…» — этот день ещё не наступил или не закончился).</p>
<div class="wrap"><table><tr><th>День</th><th>Игроков</th><th>Новых</th><th>Вернулись D1</th><th>Вернулись D7</th><th>Запусков</th><th>Партий</th><th>Партий на игрока</th><th>Минут на партию</th>
<th>Классика</th><th>Вызов дня</th><th>Аркада</th><th>Бот</th><th>Онлайн</th><th>Средний счёт Классики</th></tr>${rows.join('')}</table></div></body></html>`;
}

// ---------- Страница игры: /blockboom ----------
// /blockboom/            — страница со скачиванием (site/index.html)
// /blockboom/img/…       — картинки страницы
// /blockboom/play/       — веб-версия игры (для iPhone и ПК): та же игра на Godot, что и в Android,
//                           сборка лежит в site/play (её кладёт tools/build_apk.sh web)
// /blockboom/old/        — прежняя веб-версия на HTML (../index.html), оставлена про запас
// /blockboom/BlockBoom.apk — APK; setup-kyrbo.sh кладёт его в site/, иначе ссылка на GitHub Releases
const SITE_DIR = path.join(__dirname, '..', 'site');
// BlockBoom.apk — для современных телефонов (arm64), BlockBoom-32bit.apk — для старых 32-битных
const APK_DIR = process.env.APK_DIR || SITE_DIR;
const APK_FALLBACK = 'https://github.com/Mu7ic/block_boom/releases/latest/download/';
const MIME = { '.webp': 'image/webp', '.svg': 'image/svg+xml', '.png': 'image/png' };
const PLAY_DIR = path.join(SITE_DIR, 'play');
const PLAY_MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.wasm': 'application/wasm',
  '.pck': 'application/octet-stream', '.png': 'image/png' };

// Файл веб-версии. Движок (index.wasm) хранится сжатым — index.wasm.gz: так он весит вчетверо меньше
// и уходит браузеру как есть. Браузер каждый раз спрашивает, не изменился ли файл (ETag), и берёт свой, если нет.
function sendPlay(req, res, name) {
  const type = PLAY_MIME[path.extname(name)];
  const raw = path.join(PLAY_DIR, name);
  const packed = fs.existsSync(raw + '.gz');
  const file = packed ? raw + '.gz' : raw;
  fs.stat(file, (err, st) => {
    if (!type || err || !st.isFile()) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Не найдено');
      return;
    }
    const head = { 'Content-Type': type, 'Cache-Control': 'no-cache', 'ETag': `"${st.size.toString(36)}-${Math.floor(st.mtimeMs).toString(36)}"` };
    if (packed) head['Vary'] = 'Accept-Encoding';
    if (req.headers['if-none-match'] === head.ETag) {
      res.writeHead(304, head);
      res.end();
      return;
    }
    if (packed && !/\bgzip\b/.test(req.headers['accept-encoding'] || '')) {   // редкий случай: распаковываем сами
      res.writeHead(200, head);
      fs.createReadStream(file).pipe(zlib.createGunzip()).pipe(res);
      return;
    }
    if (packed) head['Content-Encoding'] = 'gzip';
    res.writeHead(200, { ...head, 'Content-Length': st.size });
    fs.createReadStream(file).pipe(res);
  });
}

function sendFile(res, file, type, extra = {}) {
  fs.stat(file, (err, st) => {
    if (err || !st.isFile()) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Не найдено');
      return;
    }
    res.writeHead(200, { 'Content-Type': type, 'Content-Length': st.size, ...extra });
    fs.createReadStream(file).pipe(res);
  });
}

function serveSite(url, req, res) {
  if (url === '/blockboom/stats') {
    // Статистика — только по секретной ссылке (ключ печатает deploy/setup-kyrbo.sh)
    const key = new URL(req.url, 'http://x').searchParams.get('key') || '';
    const ok = key.length === STATS_KEY.length && crypto.timingSafeEqual(Buffer.from(key), Buffer.from(STATS_KEY));
    res.writeHead(ok ? 200 : 404, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
    res.end(ok ? statsPage() : 'Не найдено');
    return;
  }
  if (url === '/blockboom' || url === '/blockboom/play' || url === '/blockboom/old') {
    res.writeHead(301, { Location: url + '/' });
    res.end();
    return;
  }
  if (url === '/blockboom/' || url === '/blockboom/index.html')
    return sendFile(res, path.join(SITE_DIR, 'index.html'), 'text/html; charset=utf-8', { 'Cache-Control': 'no-cache' });
  if (url === '/blockboom/privacy' || url === '/blockboom/privacy.html')   // политика конфиденциальности (ссылка в Google Play и в игре)
    return sendFile(res, path.join(SITE_DIR, 'privacy.html'), 'text/html; charset=utf-8', { 'Cache-Control': 'no-cache' });
  if (url === '/blockboom/delete' || url === '/blockboom/delete.html')     // как удалить профиль и данные (ссылка в Google Play)
    return sendFile(res, path.join(SITE_DIR, 'delete.html'), 'text/html; charset=utf-8', { 'Cache-Control': 'no-cache' });
  if (url === '/blockboom/old/')
    return sendFile(res, GAME_FILE, 'text/html; charset=utf-8', { 'Cache-Control': 'no-cache' });
  const play = url.match(/^\/blockboom\/play\/([a-z0-9.-]*)$/);
  if (play) return sendPlay(req, res, play[1] || 'index.html');
  const apk = url.match(/^\/blockboom\/(BlockBoom(-32bit)?\.apk)$/);
  if (apk) {
    const file = path.join(APK_DIR, apk[1]);
    if (!fs.existsSync(file)) {
      res.writeHead(302, { Location: APK_FALLBACK + apk[1] });
      res.end();
      return;
    }
    return sendFile(res, file, 'application/vnd.android.package-archive',
      { 'Content-Disposition': `attachment; filename="${apk[1]}"`, 'Cache-Control': 'no-cache' });
  }
  const m = url.match(/^\/blockboom\/img\/([a-z0-9_-]+\.(webp|svg|png))$/);
  if (m) return sendFile(res, path.join(SITE_DIR, 'img', m[1]), MIME['.' + m[2]], { 'Cache-Control': 'public, max-age=3600' });
  res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
  res.end('Не найдено');
}

// ---------- WebSocket: комнаты ----------
const wss = new WebSocketServer({ server, path: '/ws', maxPayload: 32 * 1024 });
const rooms = new Map(); // код → { code, players: [ws], state: 'waiting'|'playing'|'ended', ranked, ... }
const queue = [];        // быстрый поиск: [{ ws, since }]

const send = (ws, msg) => { if (ws && ws.readyState === 1) ws.send(JSON.stringify(msg)); };
const other = (room, ws) => room.players.find(p => p !== ws);
// Профиль для показа сопернику и в таблице: номер аватара, рамка, уровень. Только украшения — на игру не влияют.
function cleanAv(v) {
  if (!v || typeof v !== 'object') return null;
  return { a: Math.min(63, Math.max(0, Math.floor(Number(v.a)) || 0)), f: /^[a-z]{1,12}$/.test(v.f) ? v.f : 'none', l: Math.min(9999, Math.max(1, Math.floor(Number(v.l)) || 1)) };
}
const cleanName = n => String(n || '').replace(/[<>&"]/g, '').trim().slice(0, 16) || 'Игрок';

function newCode() {
  let c;
  do { c = String(1000 + Math.floor(Math.random() * 9000)); } while (rooms.has(c));
  return c;
}

function startMatch(room) {
  clearTimeout(room.endTimer);
  clearTimeout(room.waitTimer);
  room.state = 'playing';
  // Рейтинговая комната может сыграть бой без рейтинга: одна сеть или лимит боёв этой пары на сегодня
  const why = room.ranked ? unrankedWhy(room.players[0], room.players[1]) : '';
  room.rated = !!room.ranked && !why;
  // Бой по коду и вызов друга рейтинг не меняют никогда — игра пишет это ещё до отсчёта
  const kind = room.ranked ? undefined : room.invite ? 'friend' : 'code';
  room.check = new Map(room.players.map(p => [p, { score: 0, claimed: 0, combo: 0, miss: 0, cnt: 0, at: Date.now(), tok: MOVE_BURST, bad: 0 }]));
  room.scores = new Map(room.players.map(p => [p, 0]));
  room.ready = new Set();
  room.endAt = Date.now() + COUNTDOWN + DURATION;
  room.last = new Map();
  for (const p of room.players) {
    p.lastEnd = null;
    send(p, { t: 'start', hold: HOLD_MS, countdown: COUNTDOWN, duration: DURATION, opponent: other(room, p).name, ranked: room.rated, why, kind, opp: other(room, p).av || undefined });
  }
  room.endTimer = setTimeout(() => finish(room), COUNTDOWN + DURATION + GRACE);
}

function finish(room) {
  room.state = 'ended';
  const [a, b] = room.players;
  if (!a || !b) return;
  const sa = room.scores.get(a) || 0, sb = room.scores.get(b) || 0;
  const ra = {}, rb = {};
  if (room.rated) { applyRating(a, b, sa > sb ? 1 : sa < sb ? 0 : 0.5, ra, rb, sa, sb); countRated(a, b); }
  a.lastEnd = { t: 'end', you: sa, them: sb, ...ra };
  b.lastEnd = { t: 'end', you: sb, them: sa, ...rb };
  send(a, a.lastEnd);
  send(b, b.lastEnd);
}

// Обновить рейтинг пары; в out-объекты кладём новый рейтинг и изменение для сообщений
function applyRating(a, b, result, outA, outB, sa = 0, sb = 0) {
  const pa = db.players[a.pid], pb = db.players[b.pid];
  if (!pa || !pb) return;
  const [da, dbb, fa, fb] = rate(pa, pb, result, sa, sb);
  // floor — рейтинг уже на минимуме, поражение снято не полностью (игра пишет об этом вместо «+0»)
  Object.assign(outA, { rating: pa.rating, delta: da, floor: fa || undefined });
  Object.assign(outB, { rating: pb.rating, delta: dbb, floor: fb || undefined });
}

// ---------- Таблица рейтинга: сто лучших ----------
// Таблица пересчитывается не чаще раза в LADDER_TTL (5 минут): сколько бы игроков её ни открывало,
// сервер сортирует всех один раз, а остальным отдаёт готовый список.
// В таблицу попадают сыгравшие рейтинговый бой в этом сезоне — игроки и боты наравне
// (про ботов см. ниже: «Боты — постоянные участники рейтинга»).
const LADDER_TTL = Number(process.env.LADDER_TTL_MS) || 5 * 60 * 1000;
const LADDER_SIZE = 100;
const LADDER_BOTS = process.env.LADDER_BOTS !== undefined ? Number(process.env.LADDER_BOTS) : 100;
// LADDER_BOTS — сколько ботов участвует в рейтинге (не больше, чем ников в BOT_NAMES)
let ladder = null;

function prng(seed) {   // mulberry32: одинаковая последовательность для одного зерна
  let a = seed >>> 0;
  return () => { a = (a + 0x6D2B79F5) >>> 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}
const botName = i => BOT_NAMES[i % BOT_NAMES.length];
// ---------- Боты — постоянные участники рейтинга ----------
// Боты живут в базе (db.bots) столько же, сколько сервер: у каждого свой ник, аватар, уровень
// и настоящий рейтинг. Рейтинг меняется по тем же правилам, что у игроков: от боёв с игроками
// (бот-соперник в быстром бою — это бот из этой таблицы) и от боёв ботов между собой, которые
// сервер разыгрывает раз в BOT_TICK. В конце сезона рейтинг ботов сбрасывается вместе со всеми.
const BOT_TICK = Number(process.env.BOT_TICK_MS) || 5 * 60 * 1000;
const botCount = () => Math.min(BOT_NAMES.length, LADDER_BOTS);   // функция: список ников объявлен ниже
const botInfo = [];   // неизменная часть: ник, профиль, сила, активность
function botStatic(i) {
  if (!botInfo[i]) {
    const who = prng(1000 + i * 7919);
    const level = 2 + Math.floor(who() * who() * 30);
    botInfo[i] = {
      name: botName(i), level,
      av: { a: Math.floor(who() * (level >= 30 ? 13 : level >= 20 ? 11 : level >= 10 ? 9 : level >= 5 ? 8 : 6)),
        f: who() < 0.7 ? (level >= 30 ? 'rainbow' : level >= 20 ? 'gold' : level >= 10 ? 'silver' : level >= 5 ? 'bronze' : 'none') : 'none', l: level },
      skill: 0.1 + 0.85 * who(),                    // чем выше, тем чаще побеждает
      act: 6 + Math.floor(who() * who() * 55),      // боёв в неделю: большинство играет мало, немногие — много
    };
  }
  return botInfo[i];
}
// «Прошлое» бота до этого сезона: сколько он сыграл и выиграл раньше и каким был его лучший рейтинг.
// Считается из номера бота (всегда одно и то же), чтобы карточка бота выглядела как у игрока со стажем.
const botPast = [];
function botHist(i) {
  if (!botPast[i]) {
    const s = botStatic(i), r = prng(5000 + i * 31);
    const g = Math.round(s.act * (2 + Math.floor(r() * 10)) * (0.6 + 0.8 * r()));
    const rate = 0.32 + 0.36 * s.skill;
    botPast[i] = { g, w: Math.round(g * rate), pk: START_RATING + Math.round(Math.max(0, 2 * rate - 1) * s.act * 10 * (0.5 + 0.5 * r())) };
  }
  return botPast[i];
}
// Победы, поражения и лучший рейтинг участника таблицы — для карточки игрока
function statsOf(e) {
  if (e.bot) {
    const h = botHist(e.idx), b = db.bots[e.idx];
    return { w: h.w + b.w, l: h.g - h.w + b.g - b.w, pk: Math.max(h.pk, b.pk || 0, b.r) };
  }
  const p = db.players[e.id];
  if (!p) return { w: 0, l: 0, pk: e.rating };
  return { w: p.wins || 0, l: Math.max(0, (p.games || 0) - (p.wins || 0) - (p.draws || 0)), pk: Math.max(p.peak || 0, p.rating, e.rating) };
}
const ladderKey = e => (e.id ? 'p' + e.id : 'b' + e.idx);
// Строка таблицы в ответе игре
const topRow = (e, myId) => ({ name: e.name, rating: e.rating, games: e.games, you: !!e.id && e.id === myId, av: e.av, move: e.move || 0,
  online: e.online, ...statsOf(e) });
function ensureBots() {
  if (!Array.isArray(db.bots)) db.bots = [];
  while (db.bots.length < botCount()) db.bots.push({ r: START_RATING, g: 0, w: 0 });
  if (!db.botSeason) db.botSeason = seasonId();
}
// Бой двух ботов: исход по силе, очки — по общим правилам рейтинга
function botDuel(i, j) {
  const a = db.bots[i], b = db.bots[j];
  const pa = 1 / (1 + Math.pow(10, (botStatic(j).skill - botStatic(i).skill) * 2.2));
  const [w, l] = Math.random() < pa ? [a, b] : [b, a];
  const [dw, dl] = points(w.r, l.r);
  w.r += dw; w.w++; w.g++;
  l.r = Math.max(Math.min(l.r, RATING_FLOOR), l.r + dl); l.g++;
}
// Один круг: каждый бот с вероятностью по своей активности играет с ботом близкого рейтинга
function botRound() {
  for (let i = 0; i < botCount(); i++) {
    if (Math.random() >= botStatic(i).act / (7 * 86400000 / BOT_TICK)) continue;
    const near = [];
    for (let j = 0; j < botCount(); j++) if (j !== i) near.push(j);
    near.sort((x, y) => Math.abs(db.bots[x].r - db.bots[i].r) - Math.abs(db.bots[y].r - db.bots[i].r));
    botDuel(i, near[Math.floor(Math.random() * Math.min(6, near.length))]);
  }
}
// Догнать время: разыграть все круги, прошедшие с прошлого раза (после простоя или первого запуска —
// с начала сезона, чтобы таблица не была пустой)
function simBots() {
  ensureBots();
  const now = Date.now(), cur = seasonId(now);
  if (db.botSeason !== cur) snapshotSeason(cur);            // новый сезон: итоги и сброс ботов
  const from = Math.max(db.botSimAt || 0, seasonStart(now));
  const rounds = Math.min(2100, Math.floor((now - from) / BOT_TICK));
  for (let k = 0; k < rounds; k++) botRound();
  if (rounds > 0) { db.botSimAt = from + rounds * BOT_TICK; saveDb(); }
}
function ladderBots() {
  ensureBots();
  return db.bots.slice(0, botCount()).map((b, i) => {
    b.pk = Math.max(b.pk || 0, b.r);   // лучший рейтинг бота за сезон
    return { bot: true, idx: i, name: botStatic(i).name, av: botStatic(i).av, rating: b.r, games: b.g };
  });
}
function buildLadder() {
  const now = Date.now(), cur = seasonId();
  const real = Object.entries(db.players)
    .filter(([, p]) => p.season === cur && p.seasonGames > 0)
    .map(([id, p]) => ({ id, name: p.name, rating: p.rating, games: p.seasonGames, av: p.av || undefined }));
  simBots();
  const bots = ladderBots();
  // В таблице — игроки, сыгравшие в этом сезоне, и все боты: в сотне всегда сто строк,
  // даже в первые минуты сезона, когда никто ещё не сыграл
  const all = real.concat(bots).sort((x, y) => y.rating - x.rating || y.games - x.games);
  // Движение с прошлого пересчёта: на сколько мест участник поднялся или опустился.
  // По нему игра рисует стрелки в таблице — видно, что рейтинг живёт.
  const key = ladderKey;
  const was = ladder ? ladder.places : null;
  const places = {};
  all.forEach((e, i) => { places[key(e)] = i + 1; e.move = was && was[key(e)] ? was[key(e)] - (i + 1) : 0; });
  ladder = { at: now, all, top: all.slice(0, LADDER_SIZE), ratings: all.map(x => x.rating), bots, total: all.length, places };
  return ladder;
}
const getLadder = () => (ladder && Date.now() - ladder.at < LADDER_TTL ? ladder : buildLadder());
// Место игрока: точное, если он в сотне; иначе примерное — по числу игроков с рейтингом выше (по данным таблицы)
function placeOf(p) {
  const cur = seasonId();
  const L = getLadder();
  if (!p || p.season !== cur || !(p.seasonGames > 0)) return { rank: 0, total: L.total };
  const i = L.top.findIndex(e => e.id && e.id === p.id);
  if (i >= 0) return { rank: i + 1, total: L.total };
  let lo = 0, hi = L.ratings.length;                       // рейтинги отсортированы по убыванию
  while (lo < hi) { const mid = (lo + hi) >> 1; if (L.ratings[mid] > p.rating) lo = mid + 1; else hi = mid; }
  return { rank: Math.max(LADDER_SIZE + 1, lo + 1), total: Math.max(L.total, lo + 1) };
}

// ---------- Друзья ----------
// Игрок добавляет друга по нику (без подтверждения, как подписка). В списке видно рейтинг, лигу,
// аватар и кто сейчас в сети; друга в сети можно вызвать на бой — это комната без рейтинга.
// Боты — такие же участники: их тоже можно добавить и вызвать, иначе по списку друзей было бы видно,
// кто в таблице настоящий.
// p.friends = ['p<id>', 'b<номер бота>', …]
const FRIENDS_MAX = 50;
const online = new Map();            // id игрока → его соединение
function goOnline(ws, id) { if (validId(id) && db.players[id]) { ws.pid = id; online.set(id, ws); } }
function goOffline(ws) { if (ws.pid && online.get(ws.pid) === ws) online.delete(ws.pid); }
// Бот «в сети» кусками по 20 минут; активные боты бывают в сети чаще
const botOnline = i => prng(i * 131 + Math.floor(Date.now() / 1200000))() < 0.2 + botStatic(i).act / 110;
function friendKey(name) {           // ник → ключ друга или ''
  const o = takenNames.get(nameKey(name));
  if (!o) return '';
  if (o !== 'bot') return 'p' + o;
  const i = BOT_NAMES.findIndex(n => nameKey(n) === nameKey(name));
  return i >= 0 && i < botCount() ? 'b' + i : '';
}
function friendRow(key) {
  if (key[0] === 'b') {
    const i = Number(key.slice(1));
    if (!(i >= 0 && i < botCount())) return null;
    ensureBots();
    return { name: botStatic(i).name, rating: db.bots[i].r, av: botStatic(i).av, online: botOnline(i) };
  }
  const q = db.players[key.slice(1)];
  if (!q) return null;
  const busy = online.has(key.slice(1)) && !!online.get(key.slice(1)).room;
  return { name: q.name, rating: q.season === seasonId() ? q.rating : START_RATING, av: q.av || undefined, online: online.has(key.slice(1)), busy: busy || undefined };
}
function friendsReply(p, err) {
  p.friends = (p.friends || []).filter(k => friendRow(k));
  const list = p.friends.map(friendRow).sort((x, y) => y.rating - x.rating);
  return { t: 'friends', list, me: { name: p.name, rating: p.rating, av: p.av || undefined }, err: err || undefined };
}
// Комната для вызова друга: как «создать комнату», без рейтинга
function inviteRoom(ws) {
  leave(ws);
  const code = newCode();
  const r = { code, players: [ws], state: 'waiting', invite: true };
  r.waitTimer = setTimeout(() => { if (r.state === 'waiting') { send(ws, { t: 'inviteNo', why: 'noAnswer' }); leave(ws); } }, 45000);
  rooms.set(code, r);
  ws.room = r;
  return r;
}

// ---------- Бот-соперник в быстром бою ----------
// Если за BOT_AFTER_MS живой соперник не нашёлся, игрок получает бой с ботом, который выглядит как игрок:
// имя из списка, свой стиль блоков, смайлики, реванш. Новичку после серии поражений бот достаётся
// сразу и послабее. Поле бота рисует сама игра, а его итоговый счёт заранее выбирает сервер
// (bot.target), поэтому подделать исход боя с ботом из игры нельзя.
const BOT_AFTER_MS = Number(process.env.BOT_AFTER_MS) || 10000;
const NEWBIE_GAMES = 20;             // до стольких боёв игрок считается новичком
const BOT_START_AVG = 3000;          // счёт, от которого считаем силу бота, пока у игрока нет своих боёв
// Ники ботов составлены вручную и все разные: без общих приставок и повторяющихся цифр,
// иначе в таблице лучших боты узнаются с первого взгляда. Каждому боту таблицы — свой ник.
const BOT_NAMES = [
  'Алекс', 'Мария', 'Тимур', 'Лейла', 'Данияр', 'Соня', 'Артём', 'Камила', 'Рустам', 'Вика',
  'Нодир', 'Аня', 'Фарход', 'Катя', 'Бахтиёр', 'Оля', 'Саша', 'Зарина', 'Макс', 'Диана',
  'Shark', 'Luna', 'Neo', 'Kira', 'Nika', 'Leo', 'Mila', 'Timka', 'Dasha', 'Falcon',
  'Sunny', 'Zed', 'Alina', 'Rex', 'Vera', 'Bobur', 'Yuki', 'Tom', 'Emi', 'Parviz',
  'Шахзод', 'Мадина', 'Далер', 'Ситора', 'Фируз', 'Нигина', 'Умед', 'Малика', 'Сухроб', 'Гулноз',
  'Ислом', 'Сабина', 'Джамшед', 'Амина', 'Эрадж', 'Лола', 'Комрон', 'Шабнам', 'Азиз', 'Манижа',
  'dilshod_tj', 'mehrona', 'fara_05', 'anvar.k', 'sitorai', 'Zafar88', 'tahmina.', 'bekzod_uz', 'Nargiz', 'ruslan4ik',
  'Lenochka', 'Dimon_K', 'ksu_sha', 'Vadim1993', 'Polina_S', 'igor.pro', 'Nastya17', 'serega_nn', 'Olga_M', 'tanya.ru',
  'Pasha2007', 'YuliaK', 'anton_spb', 'Marik', 'egor_ka', 'Liza03', 'Slavik77', 'Kristi_', 'Roma_R', 'denchik',
  'xXKomronXx', 'NightOwl', 'PixelFox', 'blok_master', 'TetrisKing', 'LineHunter', 'CubeNinja', 'MrBoom', 'QueenB', 'combo_cat',
  'lucky13', 'SilentWolf', 'IceTea', 'RedPanda', 'StarDust', 'BlueMoon', 'Rocket_M', 'TurboSnail', 'HappyFrog', 'Mr_Zero',
  'NoMercy44', 'OneMoreTry', 'GoldFish', 'PapaJohn', 'mama_dzhan', 'BabaYaga', 'Dedushka52', 'Tigr_A', 'Bars_D', 'Sokol',
  'Aziz2011', 'Farida_', 'Jasur.T', 'Malika_S', 'Sherzod1', 'Nilufar', 'Otabek_', 'Dilnoza', 'Sardor9', 'Kamola',
  'Javohir', 'Madi_KZ', 'Aigerim', 'Daniyar_A', 'Aruzhan', 'Nursultan8', 'Ayaulym', 'Erlan_K', 'Zhanel', 'Arman.B',
  'Dinara_', 'Timur_Alm', 'Saule', 'Bolat76', 'Gulim', 'Mehmet34', 'Elif_K', 'Can_Y', 'Zeynep', 'Emre06',
  'Ali_Rza', 'Sara_M', 'Omid', 'Reza_T', 'Mina.F', 'Ahmad_K', 'Fatima_Z', 'Yusuf61', 'Maryam_', 'Hasan_B',
  'Lucas_P', 'Sofia.G', 'Mateo', 'Emma_L', 'Noah2012',
];
const rnd = (a, b) => a + Math.random() * (b - a);

// Профиль бота — примерно как у игрока: уровень рядом, рамка и аватар по этому уровню
// Имя в комнате по коду: у игрока с профилем — его ник, у гостя — присланное, если оно не занято
function roomName(m) {
  const p = validId(m.id) && db.players[m.id];
  if (p) { claimName(m.id, p, cleanName(m.name)); return p.name; }
  return guestName(cleanName(m.name));
}

function botAv(av) {
  const l = Math.max(1, ((av && av.l) || 3) + Math.round(rnd(-3, 3)));
  const f = l >= 30 ? 'rainbow' : l >= 20 ? 'gold' : l >= 10 ? 'silver' : l >= 5 ? 'bronze' : 'none';
  const maxA = l >= 30 ? 13 : l >= 25 ? 12 : l >= 20 ? 11 : l >= 15 ? 10 : l >= 10 ? 9 : l >= 5 ? 8 : l >= 3 ? 7 : 6;
  return { a: Math.floor(Math.random() * maxA), f: Math.random() < 0.7 ? f : 'none', l };
}

// Кого дать в соперники: бота из таблицы рейтинга с близким рейтингом (его имя игрок потом увидит
// в списке лучших), а если ботов в таблице уже нет — случайное имя
function pickBot(p, ws) {
  const near = getLadder().bots.slice().sort((x, y) => Math.abs(x.rating - p.rating) - Math.abs(y.rating - p.rating)).slice(0, 8);
  if (!near.length) return { name: BOT_NAMES[Math.floor(Math.random() * BOT_NAMES.length)], rating: Math.max(0, p.rating + Math.round(rnd(-40, 40))), av: botAv(ws.av), skill: 0.5 };
  const b = near[Math.floor(Math.random() * near.length)];
  return { idx: b.idx, name: b.name, rating: db.bots[b.idx].r, av: b.av, skill: botStatic(b.idx).skill };
}

function startBotMatch(ws, pity) {
  const p = db.players[ws.pid];
  if (!p) return;
  const room = {
    code: newCode(), players: [ws], state: 'waiting', ranked: true,
    bot: { ...pickBot(p, ws), pity, skin: Math.floor(Math.random() * 20) },
  };
  rooms.set(room.code, room);
  ws.room = room;
  startBotRound(room);
}

function startBotRound(room) {
  const ws = room.players[0], p = db.players[ws.pid], bot = room.bot;
  clearTimeout(room.endTimer); clearTimeout(room.botLeave);
  // Обычный бот — на уровне игрока (выигрывает примерно половину), бот для новичка после поражений — слабее
  // (сильный бот набирает больше)
  // игроку с рейтингом ниже стартового — самый слабый соперник
  const k = bot.pity ? (p.rating < START_RATING ? rnd(0.3, 0.55) : rnd(0.4, 0.7)) : rnd(0.75, 1.05) + (bot.skill - 0.5) * 0.5;
  if (bot.idx !== undefined) bot.rating = db.bots[bot.idx].r;   // рейтинг бота на начало этого боя
  bot.target = Math.max(200, Math.round((p.avg || BOT_START_AVG) * k / 10) * 10);
  room.state = 'playing';
  room.rated = !room.friendly;          // вызов бота из списка друзей — без рейтинга
  room.check = new Map([[ws, { score: 0, claimed: 0, combo: 0, miss: 0, cnt: 0, at: Date.now(), tok: MOVE_BURST, bad: 0 }]]);
  room.scores = new Map([[ws, 0]]);
  room.ready = new Set();
  room.endAt = Date.now() + COUNTDOWN + DURATION;
  room.last = new Map();
  ws.lastEnd = null;
  send(ws, { t: 'start', hold: HOLD_MS, countdown: COUNTDOWN, duration: DURATION, opponent: bot.name, ranked: room.rated, why: '', kind: room.friendly ? 'friend' : undefined, opp: bot.av,
    sim: { target: bot.target, skin: bot.skin, ...(process.env.BB_DEBUG ? { pity: !!bot.pity } : {}) } });
  room.endTimer = setTimeout(() => finishBot(room), COUNTDOWN + DURATION + GRACE);
  // Иногда бот присылает смайлик посреди боя
  if (Math.random() < 0.4) setTimeout(() => { if (room.state === 'playing') send(room.players[0], { t: 'emoji', e: Math.floor(Math.random() * 5) }); }, COUNTDOWN + rnd(0.2, 0.9) * DURATION);
}

function finishBot(room, left = false) {
  room.state = 'ended';
  clearTimeout(room.endTimer);
  const ws = room.players[0];
  const p = ws && db.players[ws.pid];
  if (!p) return;
  const sa = room.scores.get(ws) || 0, sb = room.bot.target;
  const won = left ? false : sa > sb ? true : sa < sb ? false : null;
  if (!room.rated) {                    // товарищеский бой: рейтинг не меняется ни у кого
    ws.lastEnd = left ? { t: 'rejoinNo', res: 'loss', you: sa, them: sb } : { t: 'end', you: sa, them: sb };
    if (!left) {
      send(ws, ws.lastEnd);
      room.botLeave = setTimeout(() => { if (room.state === 'ended') send(ws, { t: 'oppLeft' }); }, rnd(6000, 14000));
    }
    return;
  }
  rollSeason(p);                       // неделя могла смениться посреди боя — считаем по рейтингу нового сезона
  if (room.bot.idx !== undefined) room.bot.rating = db.bots[room.bot.idx].r;
  const before = p.rating;
  const delta = settle(p, won, room.bot.rating, left ? 0 : sa), floor = settle.floor || undefined;
  // Бот — такой же участник рейтинга: победа и поражение меняют и его очки
  const bt = room.bot.idx !== undefined && db.bots[room.bot.idx];
  if (bt) {
    bt.g++;
    if (won === true) bt.r = Math.max(Math.min(bt.r, RATING_FLOOR), bt.r + points(before, bt.r)[1]);
    else if (won === false) { bt.r += points(bt.r, before)[0]; bt.w++; }
    saveDb();
  }
  if (won === true && p.rating >= START_RATING) room.bot.pity = false;   // реванш: слабым бот остаётся, пока игрок ниже стартового
  ws.lastEnd = left ? { t: 'rejoinNo', res: 'loss', you: sa, them: sb, rating: p.rating, delta, floor } : { t: 'end', you: sa, them: sb, rating: p.rating, delta, floor };
  if (left) return;
  send(ws, ws.lastEnd);
  // Не дождавшись реванша, бот «уходит», как ушёл бы человек
  room.botLeave = setTimeout(() => { if (room.state === 'ended') send(ws, { t: 'oppLeft' }); }, rnd(6000, 14000));
}

function unqueue(ws) {
  const i = queue.findIndex(q => q.ws === ws);
  if (i >= 0) queue.splice(i, 1);
}

// Подбор пар: чем дольше ждёшь, тем шире допустимая разница рейтинга
function matchQueue() {
  const now = Date.now();
  for (let i = 0; i < queue.length; i++) {
    const a = queue[i];
    const ra = db.players[a.ws.pid]?.rating ?? START_RATING;
    let best = -1, bestDiff = Infinity;
    if (a.pity) continue;                    // новичку после серии поражений нужен бот, а не живой соперник
    for (let j = i + 1; j < queue.length; j++) {
      const b = queue[j];
      if (b.pity || b.ws.pid === a.ws.pid) continue;   // один игрок в двух окнах
      const rb = db.players[b.ws.pid]?.rating ?? START_RATING;
      const diff = Math.abs(ra - rb);
      const allow = 150 + 40 * Math.min((now - a.since) / 1000, (now - b.since) / 1000);
      if (diff <= allow && diff < bestDiff) { best = j; bestDiff = diff; }
    }
    if (best < 0) continue;
    const b = queue[best];
    queue.splice(best, 1);
    queue.splice(i, 1);
    i--;
    const code = newCode();
    const r = { code, players: [a.ws, b.ws], state: 'waiting', ranked: true };
    rooms.set(code, r);
    a.ws.room = r;
    b.ws.room = r;
    startMatch(r);
  }
}
// Кому живой соперник не нашёлся вовремя — бот (только игрокам, чья версия игры это умеет)
function botQueue() {
  const now = Date.now();
  for (let i = queue.length - 1; i >= 0; i--) {
    const q = queue[i];
    if (!q.sim || now < q.botAt) continue;
    queue.splice(i, 1);
    startBotMatch(q.ws, q.pity);
  }
}
setInterval(() => { matchQueue(); botQueue(); }, 500);

function leave(ws) {
  unqueue(ws);
  clearTimeout(ws.holdTimer);
  if (ws.gone && held.get(ws.pid) === ws) held.delete(ws.pid);
  const room = ws.room;
  if (!room) return;
  if (room.bot) {
    if (room.state === 'playing') finishBot(room, true);   // вышел из боя — поражение
    clearTimeout(room.endTimer); clearTimeout(room.botLeave);
    room.state = 'ended';
  }
  ws.room = null;
  room.players = room.players.filter(p => p !== ws);
  const rest = room.players[0];
  if (rest) {
    const msg = { t: 'oppLeft' };
    if (room.state === 'playing') {
      clearTimeout(room.endTimer);
      room.state = 'ended';
      const lost = { t: 'rejoinNo', res: 'loss', you: room.scores.get(ws) || 0, them: room.scores.get(rest) || 0 };
      if (room.rated) { applyRating(rest, ws, 1, msg, lost); countRated(rest, ws); }   // вышел из рейтингового боя — поражение
      ws.lastEnd = lost;
      rest.lastEnd = msg;              // соперник сам без связи — узнает о победе, когда вернётся
    }
    send(rest, msg);
  }
  if (!room.players.length) {
    clearTimeout(room.endTimer);
    clearTimeout(room.waitTimer);
    rooms.delete(room.code);
  }
}

// ---------- Обрыв связи в бою ----------
// Соединение пропало посреди боя — место игрока держим HOLD_MS: в комнате остаётся его старое соединение
// с пометкой gone. Игра подключается заново и присылает rejoin с тем же секретным id — новое соединение
// встаёт на место старого вместе со счётом, серией и полем. Время боя не останавливается.
const held = new Map();      // id игрока → его соединение, пропавшее посреди боя
const dropped = new Map();   // id игрока → итог боя, в который он не успел вернуться (отдаём при позднем rejoin)
function drop(ws) {
  const room = ws.room;
  if (ws.gone) return;                 // close и error могут прийти оба — место уже держим
  if (!room || room.state !== 'playing' || !validId(ws.pid)) return leave(ws);
  unqueue(ws);
  ws.gone = true;
  held.set(ws.pid, ws);
  ws.holdTimer = setTimeout(() => holdExpired(ws), HOLD_MS);
  send(other(room, ws), { t: 'oppAway', ms: HOLD_MS });
}
function holdExpired(ws) {
  const room = ws.room;
  if (!room) return;
  const opp = other(room, ws);
  // Оба без связи и первый так и не вернулся — бой заканчивается по очкам, а не победой второго
  if (room.state === 'playing' && !room.bot && opp && opp.gone) { clearTimeout(room.endTimer); finish(room); }
  leave(ws);
  if (ws.lastEnd) {
    for (const [id, d] of dropped) if (Date.now() - d.at > 10 * 60 * 1000) dropped.delete(id);
    const e = ws.lastEnd;
    dropped.set(ws.pid, { at: Date.now(), msg: { ...e, t: 'rejoinNo', res: e.t === 'end' ? 'score' : e.t === 'oppLeft' ? 'win' : 'loss' } });
  }
}
// Игрок начал что-то новое (поиск, комната) — прежний бой, из которого он выпал, для него закончен
function dropHeld(id) {
  const old = held.get(id);
  if (old) holdExpired(old);
}
// Возврат в бой. Пускаем только по id игрока, который в этом бою был; чужой id получает отказ.
function rejoin(ws, m) {
  const id = m.id;
  if (!validId(id) || ws.room) return send(ws, { t: 'rejoinNo' });
  let old = held.get(id);
  if (!old) {
    // Сервер ещё не заметил обрыв (так бывает при смене Wi-Fi на мобильную сеть): игрок уже пришёл заново,
    // а старое соединение числится живым. Новое соединение занимает его место.
    for (const r of rooms.values()) {
      if (r.state !== 'playing') continue;
      const same = r.players.filter(p => p.pid === id);
      if (same.length === 1) { old = same[0]; break; }
    }
    if (old) { old.gone = true; old.terminate(); }
  }
  if (!old || !old.room) {
    const d = dropped.get(id);
    dropped.delete(id);
    return send(ws, d ? d.msg : { t: 'rejoinNo' });
  }
  const room = old.room;
  clearTimeout(old.holdTimer);
  held.delete(id);
  old.room = null;
  for (const k of ['pid', 'name', 'av', 'emojiAt', 'lastEnd']) ws[k] = old[k];
  if (!ws.ver) ws.ver = old.ver;
  ws.room = room;
  room.players = room.players.map(p => (p === old ? ws : p));
  for (const map of [room.check, room.scores, room.last]) {
    if (map && map.has(old)) { map.set(ws, map.get(old)); map.delete(old); }
  }
  if (room.ready.delete(old)) room.ready.add(ws);
  goOnline(ws, id);
  const opp = other(room, ws);
  if (room.state !== 'playing') return send(ws, ws.lastEnd || { t: 'rejoinNo' });   // бой кончился, пока связи не было
  const st = room.check.get(ws);
  send(ws, { t: 'rejoined', seq: st.seq || 0, score: st.score, combo: st.combo, miss: st.miss, cnt: st.cnt,
    left: Math.max(0, room.endAt - Date.now()), opp: (opp && room.last.get(opp)) || undefined, oppAway: !!(opp && opp.gone) || undefined });
  send(opp, { t: 'oppBack' });
}

// Адрес игрока. Сервер стоит за прокси (Caddy/nginx), и настоящий адрес приходит в X-Forwarded-For.
// Заголовку верим, только если соединение пришло от прокси — с этой же машины или из частной сети
// (Caddy в Docker). Кто подключился к серверу напрямую, свой адрес этим заголовком не подменит.
// Берём последний адрес в списке: его дописал наш прокси, а всё, что левее, мог прислать сам клиент.
// (Caddy по умолчанию и так заменяет присланный клиентом заголовок своим.) Если перед Caddy стоит
// ещё один прокси, например Cloudflare, задайте XFF_HOPS=2.
const XFF_HOPS = Number(process.env.XFF_HOPS) || 1;
const bareIp = a => String(a || '').replace(/^::ffff:/, '');
const isPrivateIp = a => /^(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|::1$|f[cd][0-9a-f]{2}:)/i.test(a);
function clientIp(req) {
  const remote = bareIp(req.socket.remoteAddress);
  if (!isPrivateIp(remote)) return remote;
  const list = String(req.headers['x-forwarded-for'] || '').split(',').map(x => bareIp(x.trim())).filter(x => net.isIP(x));
  return list[Math.max(0, list.length - XFF_HOPS)] || remote;
}

wss.on('connection', (ws, req) => {
  ws.alive = true;
  ws.on('pong', () => { ws.alive = true; });
  ws.ip = clientIp(req);
  const conns = (connByIp.get(ws.ip) || 0) + 1;
  connByIp.set(ws.ip, conns);
  ws.on('close', () => {
    const left = (connByIp.get(ws.ip) || 1) - 1;
    if (left > 0) connByIp.set(ws.ip, left); else connByIp.delete(ws.ip);
  });
  if (conns > MAX_CONN_PER_IP) { hit('conn'); send(ws, { t: 'error', msg: 'Слишком много подключений' }); return ws.close(); }
  ws.msgAt = Date.now();
  ws.msgN = 0;

  ws.on('message', raw => {
    // Не больше MAX_MSG_PER_10S сообщений за 10 секунд с одного соединения
    const tnow = Date.now();
    if (tnow - ws.msgAt > 10000) { ws.msgAt = tnow; ws.msgN = 0; }
    if (++ws.msgN > MAX_MSG_PER_10S) { if (ws.msgN === MAX_MSG_PER_10S + 1) hit('msgs'); return; }
    let m;
    try { m = JSON.parse(raw); } catch (e) { return; }
    if (!m || typeof m !== 'object') return;
    const room = ws.room;

    switch (m.t) {
      case 'hello': {
        // Профиль игрока: рейтинг и число боёв
        const p = profile(m.id, m.name ? cleanName(m.name) : undefined, ws.ip, ws);
        if (!p) return send(ws, { t: 'error', msg: 'Нет профиля' });
        ws.pid = m.id;
        goOnline(ws, m.id);
        buildOf(ws, m);                      // запоминаем сборку этого соединения; профиль отдаём любой
        ws.av = cleanAv(m.av);
        if (ws.av) { p.av = ws.av; saveDb(); }
        send(ws, publicProfile(p));
        break;
      }
      case 'quick': {
        if (needUpdate(ws, m)) return;
        const p = profile(m.id, cleanName(m.name), ws.ip, ws);
        if (!p) return send(ws, { t: 'error', msg: 'Нет профиля' });
        leave(ws);
        dropHeld(m.id);
        ws.pid = m.id;
        goOnline(ws, m.id);
        seenOnNet(ws);
        ws.name = p.name;
        ws.av = cleanAv(m.av);
        if (ws.av) p.av = ws.av;
        // Слабого бота без ожидания получают: новичок после серии поражений и любой, чей рейтинг
        // опустился ниже стартового, — чтобы отыграться и не проваливаться дальше
        const low = p.rating < START_RATING;
        const pity = !!m.sim && (low || (p.games < NEWBIE_GAMES && (p.lossStreak || 0) >= (p.pityAt || 2)));
        queue.push({ ws, since: Date.now(), sim: !!m.sim, pity, botAt: Date.now() + (pity ? rnd(0.3, 0.6) * BOT_AFTER_MS : BOT_AFTER_MS) });
        send(ws, { ...publicProfile(p), t: 'queued' });
        matchQueue();
        break;
      }
      case 'daily': {
        // Результат ежедневного вызова; без score — просто запрос таблицы
        if (!validId(m.id)) return send(ws, { t: 'error', msg: 'Нет профиля' });
        if (needUpdate(ws, m)) return;       // в таблице дня — только результаты по одним правилам очков
        const today = dayStr(), yesterday = dayStr(Date.now() - 86400000);
        const day = m.day === yesterday ? yesterday : today;   // партия могла начаться до полуночи
        const raw = Math.floor(Number(m.score));
        // Результат принимаем, если он правдоподобен, не слишком частый и профиль не из потока новых с одного IP
        if (m.score !== undefined && m.score !== null && raw >= 0 && raw <= DAILY_MAX_SCORE
            && Date.now() - (ws.dailyAt || 0) >= DAILY_MIN_GAP) {
          const b = db.daily[day] || (db.daily[day] = {});
          const e = b[m.id];
          if (e || allowNewId(ws.ip, ws)) {
            ws.dailyAt = Date.now();
            const dn = db.players[m.id] ? db.players[m.id].name : guestName(cleanName(m.name));   // в таблице дня — ник профиля
            if (!e || raw > e.score) b[m.id] = { name: dn, score: raw };
            else e.name = dn;
            pruneDaily();
            saveDb();
          }
        }
        send(ws, dailyReply(day, m.id));
        break;
      }
      case 'top': {
        // Сто лучших этого сезона (готовый список, обновляется раз в 5 минут) и своё место
        // scope: 'league' — сто лучших своей лиги, 'friends' — друзья и сам игрок; место считается в том же списке
        const L = getLadder();
        const me = validId(m.id) ? db.players[m.id] : null;
        const scope = m.scope === 'league' || m.scope === 'friends' ? m.scope : 'all';
        const mine = me ? L.all.find(e => e.id === m.id) : null;      // своя строка в таблице (если играл в этом сезоне)
        const myRating = mine ? mine.rating : me && me.season === seasonId() ? me.rating : START_RATING;
        let list = L.top, place = placeOf(me);
        if (scope === 'league') {
          const pool = L.all.filter(e => leagueOf(e.rating) === leagueOf(myRating));
          list = pool.slice(0, LADDER_SIZE);
          place = { rank: mine ? pool.indexOf(mine) + 1 : 0, total: pool.length };
        } else if (scope === 'friends') {
          const rows = [];
          for (const k of (me && me.friends) || []) {
            const fr = friendRow(k);
            if (!fr) continue;
            const e = L.all.find(x => ladderKey(x) === k) || { id: k.slice(1), name: fr.name, rating: fr.rating, games: 0, av: fr.av };
            rows.push({ ...e, online: fr.online || undefined });
          }
          if (me) rows.push(mine || { id: m.id, name: me.name, rating: myRating, games: 0, av: me.av || undefined });
          rows.sort((x, y) => y.rating - x.rating || y.games - x.games);
          list = rows.slice(0, LADDER_SIZE);
          place = { rank: rows.findIndex(e => e.id === m.id) + 1, total: rows.length };
        }
        send(ws, {
          t: 'topList', scope, ...place, at: L.at, next: Math.max(0, Math.round((L.at + LADDER_TTL - Date.now()) / 1000)),
          league: leagueOf(myRating),
          season: { id: seasonId(), left: Math.max(0, Math.round((seasonEnd() - Date.now()) / 1000)) },
          me: me ? { ...topRow(mine || { id: m.id, name: me.name, rating: myRating, games: 0, av: me.av || undefined }, m.id), world: placeOf(me).rank } : undefined,
          top: list.map(e => topRow(e, m.id)),
        });
        break;
      }
      case 'create': {
        if (needUpdate(ws, m)) return;
        leave(ws);
        dropHeld(m.id);
        const code = newCode();
        const r = { code, players: [ws], state: 'waiting' };
        r.waitTimer = setTimeout(() => { if (r.state === 'waiting') { send(ws, { t: 'error', msg: 'Время ожидания вышло' }); leave(ws); } }, WAIT_TTL);
        rooms.set(code, r);
        ws.room = r;
        ws.name = roomName(m);
        ws.av = cleanAv(m.av);
        if (validId(m.id)) ws.pid = m.id;
        send(ws, { t: 'created', code });
        break;
      }
      case 'join': {
        if (needUpdate(ws, m)) return;
        const r = rooms.get(String(m.code || '').trim());
        if (!r || !r.players.length) return send(ws, { t: 'error', msg: 'Комната не найдена' });
        if (r.players.includes(ws)) return;
        if (r.players.length >= 2) return send(ws, { t: 'error', msg: 'В этой комнате уже играют' });
        leave(ws);
        dropHeld(m.id);
        ws.name = roomName(m);
        ws.av = cleanAv(m.av);
        if (validId(m.id)) ws.pid = m.id;
        r.players.push(ws);
        ws.room = r;
        startMatch(r);
        break;
      }
      case 'state': {
        // Ход игрока: запоминаем очки и пересылаем поле сопернику
        if (!room || room.state !== 'playing') return;
        if (Date.now() > room.endAt + GRACE) return;
        // Счёт принимаем, только если ход возможен по правилам; иначе остаётся последний честный
        const st = room.check.get(ws);
        if (!st) return;
        // Номер хода: после обрыва игра досылает ходы, которые сервер мог не получить.
        // Уже принятый ход второй раз не считаем — иначе счёт игры и сервера разойдутся.
        const seq = Math.floor(Number(m.seq)) || 0;
        if (seq > 0) {
          if (seq <= (st.seq || 0)) return;
          st.seq = seq;
        }
        if (!checkMove(st, m, Date.now())) {
          if (++st.bad === 1 || process.env.BB_DEBUG) console.warn(`подозрительный ход: ${ws.name} (${ws.ip}) счёт ${m.score} при ${st.score}, n=${m.n} placed=${(m.placed || []).length} cleared=${(m.cleared || []).length} combo=${st.combo} cnt=${st.cnt}`);
        }
        const score = st.score;
        room.scores.set(ws, score);
        const fwd = { ...m, t: 'opp', score };
        room.last.set(ws, { ...fwd, placed: undefined, cleared: undefined, n: 0, gained: 0, reset: undefined });   // поле без анимации хода — для вернувшегося соперника
        send(other(room, ws), fwd);
        break;
      }
      case 'friends':
      case 'friendAdd':
      case 'friendDel': {
        const p = profile(m.id, undefined, ws.ip, ws);
        if (!p) return send(ws, { t: 'error', msg: 'Нет профиля' });
        goOnline(ws, m.id);
        let err = '';
        if (m.t !== 'friends') {
          const key = friendKey(cleanName(m.name));
          p.friends = p.friends || [];
          if (m.t === 'friendDel') p.friends = p.friends.filter(k => k !== key);
          else if (!key) err = 'notFound';
          else if (key === 'p' + m.id) err = 'self';
          else if (p.friends.includes(key)) err = 'already';
          else if (p.friends.length >= FRIENDS_MAX) err = 'full';
          else p.friends.push(key);
          saveDb();
        }
        send(ws, friendsReply(p, err));
        break;
      }
      case 'invite': {
        // Вызвать друга на бой: друг получает приглашение, бой идёт в комнате без рейтинга
        const p = db.players[ws.pid];
        if (!p || Date.now() - (ws.inviteAt || 0) < 2500) return;
        ws.inviteAt = Date.now();
        if (needUpdate(ws, m)) return;
        dropHeld(ws.pid);
        const key = friendKey(cleanName(m.name));
        if (!key || !(p.friends || []).includes(key)) return send(ws, { t: 'inviteNo', why: 'notFriend' });
        ws.name = p.name;
        ws.av = cleanAv(m.av) || ws.av;
        if (key[0] === 'b') {
          const i = Number(key.slice(1));
          if (!botOnline(i)) return send(ws, { t: 'inviteNo', why: 'offline' });
          const r = inviteRoom(ws);
          send(ws, { t: 'created', code: r.code, invite: botStatic(i).name });
          // Бот отвечает как человек: подумает пару секунд, чаще соглашается
          setTimeout(() => {
            if (ws.room !== r || r.state !== 'waiting') return;
            if (Math.random() < 0.75) {
              clearTimeout(r.waitTimer);
              r.ranked = true; r.friendly = true;
              r.bot = { idx: i, name: botStatic(i).name, rating: db.bots[i].r, av: botStatic(i).av, skill: botStatic(i).skill, skin: Math.floor(Math.random() * 20) };
              startBotRound(r);
            } else { send(ws, { t: 'inviteNo', why: 'declined' }); leave(ws); }
          }, rnd(2000, 4500));
          break;
        }
        const tws = online.get(key.slice(1));
        if (!tws) return send(ws, { t: 'inviteNo', why: 'offline' });
        if (tws.room) return send(ws, { t: 'inviteNo', why: 'busy' });
        if (buildOf(tws, {}) < MIN_BUILD) return send(ws, { t: 'inviteNo', why: 'busy' });   // у друга старая сборка — в бой ему нельзя
        const r = inviteRoom(ws);
        send(ws, { t: 'created', code: r.code, invite: db.players[key.slice(1)].name });
        send(tws, { t: 'invited', from: p.name, code: r.code, av: ws.av || undefined });
        break;
      }
      case 'inviteNo': {
        // Друг отказался от вызова (или занят) — сообщаем пригласившему и закрываем комнату
        const r = rooms.get(String(m.code || ''));
        if (!r || !r.invite || r.state !== 'waiting' || !r.players[0]) return;
        const host = r.players[0];
        send(host, { t: 'inviteNo', why: m.why === 'busy' ? 'busy' : 'declined' });
        leave(host);
        break;
      }
      case 'ev': {
        // Обезличенные события игры (запуск, сыгранная партия) — для статистики
        if (!validId(m.id) || !Array.isArray(m.list)) return;
        goOnline(ws, m.id);
        m.ip = ws.ip;
        trackEvents(m);
        buildOf(ws, m);
        send(ws, { t: 'evAck', latest: LATEST.code });
        break;
      }
      case 'backup': {
        // Сохранить копию прогресса; в ответ — код восстановления (один на игрока, не меняется)
        if (!validId(m.id) || typeof m.data !== 'string' || m.data.length > BACKUP_MAX) return send(ws, { t: 'error', msg: 'Копия не сохранена' });
        try { if (typeof JSON.parse(m.data) !== 'object') throw 0; } catch (e) { return send(ws, { t: 'error', msg: 'Копия не сохранена' }); }
        let b = db.backups[m.id];
        if (!b) {
          if (!allowNewId(ws.ip, ws)) return send(ws, { t: 'error', msg: 'Копия не сохранена' });
          b = db.backups[m.id] = { code: newBackupCode() };
          db.codes[b.code] = m.id;
        }
        b.data = m.data;
        b.at = Date.now();
        saveDb();
        send(ws, { t: 'backupOk', code: fmtCode(b.code) });
        break;
      }
      case 'restore': {
        // Вернуть прогресс по коду
        if (!restoreAllowed(ws.ip)) return send(ws, { t: 'restoreData', err: 'tooMany' });
        const id = db.codes[normCode(m.code)];
        const b = id && db.backups[id];
        if (!b) return send(ws, { t: 'restoreData', err: 'notFound' });
        send(ws, { t: 'restoreData', data: b.data, at: b.at });
        break;
      }
      case 'name': {
        // Свободен ли ник (игра спрашивает, пока игрок печатает); ничего не меняет
        const want = cleanName(m.name);
        const ok = validId(m.id) && !isDefaultName(want) && nameFree(m.id, want);
        send(ws, { t: 'nameRes', name: want, ok, suggest: ok ? undefined : freeName(want) });
        break;
      }
      case 'emoji': {
        // Реакция сопернику: номер смайлика, не чаще раза в секунду
        const e = Math.floor(Number(m.e));
        if (!room || !(e >= 0 && e < 16) || Date.now() - (ws.emojiAt || 0) < 900) return;
        ws.emojiAt = Date.now();
        if (room.bot) {   // бот иногда отвечает смайликом
          if (Math.random() < 0.35) setTimeout(() => { if (ws.room === room) send(ws, { t: 'emoji', e: Math.floor(Math.random() * 5) }); }, rnd(900, 2500));
          break;
        }
        send(other(room, ws), { t: 'emoji', e });
        break;
      }
      case 'rewardAck': {
        // Клиент получил награду за сезон — больше не присылаем
        const p = db.players[ws.pid];
        if (p && p.reward && p.reward.season === m.season) { delete p.reward; saveDb(); }
        break;
      }
      case 'rematch': {
        if (room && room.bot && room.state === 'ended' && !room.botAnswer) {
          // Бот отвечает на реванш как человек: подумает пару секунд и чаще соглашается
          clearTimeout(room.botLeave);
          room.botAnswer = setTimeout(() => {
            room.botAnswer = null;
            if (ws.room !== room || room.state !== 'ended') return;
            if (Math.random() < 0.65) startBotRound(room); else send(ws, { t: 'oppLeft' });
          }, rnd(1200, 3500));
          return;
        }
        if (!room || room.state !== 'ended' || room.players.length < 2) return;
        room.ready.add(ws);
        send(other(room, ws), { t: 'oppRematch' });
        if (room.ready.size === 2) startMatch(room);
        break;
      }
      case 'rejoin':
        buildOf(ws, m);
        rejoin(ws, m);
        break;
      case 'ping':
        // Игра в бою проверяет связь: молчание сервера дольше нескольких секунд для неё — обрыв
        send(ws, { t: 'pong' });
        break;
      case 'leave':
      case 'cancel':
        leave(ws);
        break;
    }
  });

  ws.on('close', () => { drop(ws); goOffline(ws); });
  ws.on('error', () => { drop(ws); goOffline(ws); });
});

// Пинг раз в 25 с: держит соединение через прокси и выкидывает «мёртвые» сокеты
setInterval(() => {
  for (const ws of wss.clients) {
    if (!ws.alive) { ws.terminate(); continue; }
    ws.alive = false;
    ws.ping();
  }
}, 25000);

if (!process.env.STATS_KEY) saveDb();   // ключ статистики создан при первом запуске — сохраняем
// Правила очков менялись: 1.26 (линии ×5) и 1.28 (5 очков за убранную клетку × серия — счёт примерно
// в 14 раз меньше, чем в 1.26). Средний счёт игроков пересчитываем один раз: от него считается сила
// бота-соперника, и без пересчёта первые бои бот был бы в разы сильнее игрока.
if (db.scoreRules !== 3) {
  const k = db.scoreRules === 2 ? 1 / 14 : 4 / 14;
  for (const p of Object.values(db.players)) if (p.avg) p.avg = Math.max(1, Math.round(p.avg * k));
  db.scoreRules = 3;
  saveDb();
}
indexNames();                            // ники: заняты ботами и игроками, повторы убраны
simBots();                               // боты догоняют время, пока сервер был выключен
setInterval(simBots, BOT_TICK);
server.listen(PORT, HOST, () => {
  console.log(`Block Boom сервер: http://localhost:${PORT}  (WebSocket: /ws)`);
});
