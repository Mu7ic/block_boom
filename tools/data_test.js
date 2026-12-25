// Сохранность данных сервера (data.json). Все данные в тесте выдуманные, лежат во временной папке.
// Запуск:  node tools/data_test.js
// Остановку по SIGTERM/SIGINT можно проверить только на Linux (в Windows сигналов нет, процесс просто убивают):
//   docker run --rm -v "D:/Games/block_boom_godot:/app:ro" node:22-alpine node /app/tools/data_test.js
const path = require('path'), fs = require('fs'), os = require('os'), http = require('http');
const { spawn } = require('child_process');
const root = path.join(__dirname, '..');
const WS = require(path.join(root, 'server', 'node_modules', 'ws'));
const VER = Number(/const BUILD := (\d+)/.exec(fs.readFileSync(path.join(root, 'scripts', 'data.gd'), 'utf8'))[1]);
const LINUX = process.platform !== 'win32';

const sleep = ms => new Promise(r => setTimeout(r, ms));
let fails = 0, portN = 9600 + Math.floor(Math.random() * 200), idN = 0;
const check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if (!ok) fails++; };
const newId = () => (++idN).toString(16).padStart(4, '0').repeat(8);
const day = (shift = 0) => new Date(Date.now() + shift * 86400000).toISOString().slice(0, 10);
const weekStart = ms => { const d = new Date(ms); return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() - (d.getUTCDay() + 6) % 7); };
const season = (ms = Date.now()) => new Date(weekStart(ms)).toISOString().slice(0, 10);
// Выдуманная база: n игроков, у каждого копия прогресса заданного размера
function fakeDb(n, backupBytes = 0, mark = 1000, seasonId = season()) {
  const db = { players: {}, daily: {}, act: {}, stats: {}, backups: {}, codes: {}, scoreRules: 3, statsKey: 'k'.repeat(24) };
  const blob = backupBytes ? JSON.stringify({ pid: 'x', pad: 'я'.repeat(Math.floor(backupBytes / 2)) }) : '';
  for (let k = 0; k < n; k++) {
    const id = k.toString(16).padStart(8, '0').repeat(4);
    db.players[id] = { id, name: 'P' + k, rating: mark + (k % 300), games: 10, wins: 5, season: seasonId, seasonGames: 3, avg: 2000 };
    if (blob) { const code = 'C' + String(k).padStart(11, '0'); db.backups[id] = { code, data: blob, at: 1 }; db.codes[code] = id; }
  }
  return db;
}
const firstId = (0).toString(16).padStart(8, '0').repeat(4);

// Папка с данными одного сервера
function box(name) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), `bb-data-${name}-`));
  const b = { dir, file: path.join(dir, 'data.json'), copies: path.join(dir, 'backups'), port: ++portN, out: '', code: null };
  b.put = (text, f = b.file) => { fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, typeof text === 'string' ? text : JSON.stringify(text)); };
  b.copy = (d, text) => b.put(text, path.join(b.copies, `data-${d}.json`));
  b.read = () => { try { return JSON.parse(fs.readFileSync(b.file, 'utf8')); } catch (e) { return null; } };
  b.list = () => { try { return fs.readdirSync(b.copies).filter(f => /^data-\d{4}-\d\d-\d\d\.json$/.test(f)).sort(); } catch (e) { return []; } };
  b.start = async (env = {}) => {
    b.out = ''; b.code = null;
    b.proc = spawn(process.execPath, [path.join(root, 'server', 'server.js')], {
      env: { ...process.env, PORT: b.port, HOST: '127.0.0.1', DATA_FILE: b.file, LADDER_BOTS: '0', BOT_AFTER_MS: '600000', ...env }, stdio: ['ignore', 'pipe', 'pipe'] });
    b.proc.stdout.on('data', d => { b.out += d; });
    b.proc.stderr.on('data', d => { b.out += d; });
    b.exited = new Promise(r => b.proc.on('exit', c => { b.code = c; r(c); }));
    for (let k = 0; k < 150 && b.code === null; k++) {         // ждём, пока ответит /health (или сервер выйдет)
      if (await new Promise(r => http.get(`http://127.0.0.1:${b.port}/health`, x => { x.resume(); r(x.statusCode === 200); }).on('error', () => r(false)))) return true;
      await sleep(100);
    }
    return false;
  };
  b.ws = () => new Promise((res, rej) => {
    const w = new WS(`ws://127.0.0.1:${b.port}/ws`);
    w.q = [];
    w.on('message', m => w.q.push(JSON.parse(m)));
    w.on('open', () => res(w));
    w.on('error', rej);
    w.tx = m => w.send(JSON.stringify({ ver: VER, ...m }));
    w.rx = (t, ms = 15000) => new Promise((r, j) => {
      const t0 = Date.now();
      const i = setInterval(() => {
        const k = w.q.findIndex(m => m.t === t);
        if (k >= 0) { clearInterval(i); r(w.q.splice(k, 1)[0]); }
        else if (Date.now() - t0 > ms) { clearInterval(i); j(new Error('нет ответа ' + t)); }
      }, 10);
    });
  });
  // Новый игрок: меняет базу (сервер должен это записать)
  b.hello = async (id = newId(), name = 'N' + idN) => { const w = await b.ws(); w.tx({ t: 'hello', id, name }); const p = await w.rx('profile'); w.close(); return { id, ...p }; };
  b.kill = async () => { if (b.proc && b.code === null) { b.proc.kill('SIGKILL'); await b.exited; } b.w = null; };
  b.clean = async () => { await b.kill(); fs.rmSync(dir, { recursive: true, force: true }); };
  return b;
}

const tests = {
  // --- 1а. Файла нет — первый запуск, пустая база
  async firstRun() {
    const b = box('first');
    const up = await b.start();
    const p = await b.hello();
    await sleep(1800);
    const db = b.read();
    check(up && p.rating === 1000 && db && db.players[p.id] && Object.keys(db.players).length === 1, 'файла нет: первый запуск, пустая база, новый игрок записан');
    await b.clean();
  },
  // --- 1б. Файл повреждён, есть исправная копия
  async corruptWithCopy() {
    const b = box('corrupt');
    const good = fakeDb(5, 0, 1234);
    const broken = JSON.stringify(good).slice(0, 300);        // запись оборвалась на полуслове
    b.put(broken);
    b.copy(day(-2), fakeDb(5, 0, 1111));
    b.copy(day(-1), good);
    const up = await b.start();
    const p = up ? await b.hello(firstId, 'P0') : {};
    await b.hello();                                          // и ещё изменение: сервер запишет базу
    await sleep(1800);
    const db = b.read();
    check(up && p.rating === 1234, `файл повреждён: сервер взял последнюю исправную копию (рейтинг игрока ${p.rating}, в копии 1234)`);
    check(!!db && Object.keys(db.players).length === 6, `файл повреждён: после запуска в базе прежние игроки и новый (${db ? Object.keys(db.players).length : 0} из 6)`);
    const kept = fs.readdirSync(b.dir).filter(f => /^data\.json\.corrupt/.test(f));
    check(kept.length === 1 && fs.readFileSync(path.join(b.dir, kept[0]), 'utf8') === broken, 'файл повреждён: повреждённый файл сохранён рядом как был');
    check(/поврежд/i.test(b.out) && !/[0-9a-f]{32}/.test(b.out), 'файл повреждён: в журнале написано, что случилось');
    await b.clean();
  },
  // --- 1в. Последняя копия тоже испорчена — берётся предыдущая
  async corruptCopyToo() {
    const b = box('corrupt2');
    b.put('');                                                // пустой файл — тоже повреждение
    b.copy(day(-2), fakeDb(3, 0, 1300));
    b.copy(day(-1), '{"players":');
    const up = await b.start();
    const p = up ? await b.hello(firstId, 'P0') : {};
    check(up && p.rating === 1300, 'последняя копия тоже испорчена: взята предыдущая исправная');
    await b.clean();
  },
  // --- 1г. Файл повреждён, исправной копии нет — сервер не запускается
  async corruptNoCopy() {
    const b = box('nocopy');
    const broken = '{"players":{"abc":{"rating":15';
    b.put(broken);
    const up = await b.start();
    if (up) { await b.hello(); await sleep(1800); }           // нынешний сервер запустится — посмотрим, что станет с файлом
    check(!up && b.code !== null && b.code !== 0, `повреждён и копий нет: сервер не запустился (код выхода ${b.code})`);
    check(/data\.json/.test(b.out) && /копи/i.test(b.out), 'повреждён и копий нет: в журнале причина и что делать');
    check(fs.readFileSync(b.file, 'utf8') === broken, 'повреждён и копий нет: сам файл не тронут');
    await b.clean();
  },
  // --- 1д. В файле не база (например, пустой массив) — тоже считается повреждением
  async notADb() {
    const b = box('notdb');
    b.put('[]');
    const up = await b.start();
    check(!up && b.code !== 0, 'в файле не база игроков: сервер не запускается с пустой базой');
    await b.clean();
  },
  // --- 2. Записи идут строго по очереди, даже когда одна запись длится дольше паузы между ними
  async queue() {
    const b = box('queue');
    b.put(fakeDb(200, 2000));
    const up = await b.start({ SAVE_LOG: '1', SAVE_SLOW_MS: '1500' });   // каждая запись искусственно длится 1,5 с
    const ids = [];
    let bad = 0, reads = 0;
    const poll = setInterval(() => { reads++; if (!b.read()) bad++; }, 40);
    for (let k = 0; k < 40 && up; k++) { ids.push((await b.hello()).id); await sleep(150); }   // 6 секунд изменений
    await sleep(4500);
    clearInterval(poll);
    const marks = (b.out.match(/запись data\.json: (начало|конец)/g) || []).map(s => s.endsWith('начало') ? 'B' : 'E').join('');
    check(marks.length >= 6 && /^(BE)+$/.test(marks), `очередь записей: каждая начинается после конца предыдущей (${marks || 'сервер не пишет о записях'})`);
    check(reads > 50 && bad === 0, `очередь записей: файл data.json цел при каждом из ${reads} чтений во время записи (битых ${bad})`);
    const db = b.read();
    check(!!db && ids.every(id => db.players[id]) && !/data\.json: (?!запись)/.test(b.out.replace(/запись data\.json[^\n]*/g, '')), 'очередь записей: все 40 изменений в файле, ошибок записи нет');
    await b.clean();
  },
  // --- 3. Остановка: сервер дописывает данные и только потом выходит
  async stop() {
    if (!LINUX) {
      // В Windows сигналов нет: остановка — это мгновенное убийство процесса. Проверяем то, что можно:
      // изменение, сделанное за 300 мс до убийства, пропадает (так ведёт себя сервер без обработки остановки)
      console.log('skip остановка по SIGTERM/SIGINT проверяется только на Linux (см. команду с docker в начале файла)');
      return;
    }
    for (const sig of ['SIGTERM', 'SIGINT']) {
      const b = box('stop');
      b.put(fakeDb(50, 1000));
      await b.start();
      const p = await b.hello();
      await sleep(200);                                        // запись ещё не началась (она отложена на секунду)
      b.proc.kill(sig);
      const code = await b.exited;
      const db = b.read();
      check(!!db && !!db.players[p.id] && Object.keys(db.players).length === 51, `${sig}: изменение за 0,2 с до остановки записано`);
      check(code === 0 && /останов/i.test(b.out), `${sig}: сервер вышел сам, с кодом 0, после записи`);
      await b.clean();
    }
    // Остановка посреди идущей записи, когда уже есть новые изменения
    const b = box('stop2');
    b.put(fakeDb(50, 1000));
    await b.start({ SAVE_LOG: '1', SAVE_SLOW_MS: '1500' });
    const p1 = await b.hello();
    await sleep(1400);                                         // первая запись началась и идёт
    const p2 = await b.hello();
    b.proc.kill('SIGTERM');
    const t0 = Date.now();
    await b.exited;
    const db = b.read();
    check(!!db && !!db.players[p1.id] && !!db.players[p2.id], `SIGTERM посреди записи: сервер дождался её и дописал новое (выход через ${((Date.now() - t0) / 1000).toFixed(1)} с)`);
    check(!fs.existsSync(b.file + '.tmp'), 'SIGTERM посреди записи: недописанных временных файлов не осталось');
    await b.clean();
  },
  // --- 4. Копия раз в день, хранятся последние 7
  async dailyCopies() {
    const b = box('copies');
    const db0 = fakeDb(20, 500);
    b.put(db0);
    for (let k = 9; k >= 1; k--) b.copy(day(-k), fakeDb(1));  // девять копий за прошлые дни
    const up = await b.start();
    await sleep(400);
    const list = b.list();
    check(up && list.length === 7 && list[6] === `data-${day()}.json` && list[0] === `data-${day(-6)}.json`, `копии: сделана сегодняшняя, хранятся последние 7 (${list.length}: ${list[0]} … ${list[list.length - 1]})`);
    const copy = (() => { try { return JSON.parse(fs.readFileSync(path.join(b.copies, `data-${day()}.json`), 'utf8')); } catch (e) { return null; } })();
    check(!!copy && Object.keys(copy.players).length === 20 && Object.keys(copy.backups).length === 20, 'копии: в копии вся база, включая копии прогресса игроков');
    await b.clean();
  },
  // --- 4б. Сервер работает через полночь (UTC): появляется копия нового дня
  async midnight() {
    const b = box('midnight');
    const shift = (Math.floor(Date.now() / 86400000) + 1) * 86400000 - 4000 - Date.now();   // часы сервера: 4 с до полуночи
    b.put(fakeDb(5, 0, 1000, season(Date.now() + shift)));
    const up = await b.start({ CLOCK_SHIFT_MS: String(shift), BACKUP_CHECK_MS: '300' });
    const d1 = new Date(Date.now() + shift).toISOString().slice(0, 10);
    const p = await b.hello();
    await sleep(6500);
    const d2 = new Date(Date.now() + shift).toISOString().slice(0, 10);
    const list = b.list();
    const c2 = (() => { try { return JSON.parse(fs.readFileSync(path.join(b.copies, `data-${d2}.json`), 'utf8')); } catch (e) { return null; } })();
    check(up && d1 !== d2 && list.includes(`data-${d1}.json`) && !!c2 && !!c2.players[p.id], `копии: после полуночи сделана копия нового дня (${list.join(', ')})`);
    await b.clean();
  },
  // --- 5. Файл пропал, а копии есть — это не первый запуск
  async lostFile() {
    const b = box('lost');
    b.copy(day(-1), fakeDb(4, 0, 1400));
    const up = await b.start();
    const p = up ? await b.hello(firstId, 'P0') : {};
    check(up && p.rating === 1400, 'файла нет, но копии есть: сервер поднял базу из копии, а не начал с пустой');
    await b.clean();
  },
};

(async () => {
  const timer = setTimeout(() => { console.log('FAIL: время вышло'); process.exit(1); }, 170000);
  const only = process.argv[2];
  await Promise.all(Object.entries(tests).filter(([k]) => !only || k === only).map(([k, f]) => f().catch(e => check(false, `${k}: ${e.message}`))));
  clearTimeout(timer);
  console.log(fails ? `ОШИБОК: ${fails}` : 'ВСЁ ХОРОШО: данные сервера в сохранности');
  process.exit(fails ? 1 : 0);
})();
