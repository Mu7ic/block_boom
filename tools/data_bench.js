// Замер: сколько длится запись data.json и на сколько при этом замирает сервер.
// База выдуманная: N игроков, у каждого копия прогресса заданного размера.
// Запуск:  node tools/data_bench.js            (1 000 и 10 000 игроков, копии 3 КБ и 16 КБ)
const path = require('path'), fs = require('fs'), os = require('os'), http = require('http');
const { spawn } = require('child_process');
const root = path.join(__dirname, '..');
const WS = require(path.join(root, 'server', 'node_modules', 'ws'));
const VER = Number(/const BUILD := (\d+)/.exec(fs.readFileSync(path.join(root, 'scripts', 'data.gd'), 'utf8'))[1]);
const sleep = ms => new Promise(r => setTimeout(r, ms));
const med = a => a.slice().sort((x, y) => x - y)[Math.floor(a.length / 2)];

async function run(n, kb, port) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'bb-bench-'));
  const file = path.join(dir, 'data.json');
  const db = { players: {}, daily: {}, act: {}, stats: {}, backups: {}, codes: {}, scoreRules: 3, statsKey: 'k'.repeat(24) };
  // копия прогресса — строка JSON с кириллицей и цифрами, как настоящее сохранение
  const blob = JSON.stringify({ pid: 'x', pad: 'рейтинг 1234 '.repeat(Math.round(kb * 1000 / 13 / 1.9)) }).slice(0, kb * 1000);
  const today = new Date().toISOString().slice(0, 10);
  for (let k = 0; k < n; k++) {
    const id = k.toString(16).padStart(8, '0').repeat(4);
    db.players[id] = { id, name: 'Player' + k, rating: 1000 + (k % 300), games: 40, wins: 20, season: '2000-01-03', seasonGames: 0, avg: 2500, av: { a: 3, f: 'gold', l: 12 }, friends: ['b1', 'b2'] };
    db.act[id] = { f: today, d: [today], v: VER };
    const code = 'C' + String(k).padStart(11, '0');
    db.backups[id] = { code, data: blob, at: 1 };
    db.codes[code] = id;
  }
  fs.writeFileSync(file, JSON.stringify(db));
  const mb = fs.statSync(file).size / 1e6;
  const t0 = Date.now();
  const srv = spawn(process.execPath, [path.join(root, 'server', 'server.js')], {
    env: { ...process.env, PORT: port, HOST: '127.0.0.1', DATA_FILE: file, LADDER_BOTS: '0', SAVE_LOG: '1' }, stdio: ['ignore', 'pipe', 'inherit'] });
  let out = '';
  srv.stdout.on('data', d => { out += d; });
  for (;;) { if (await new Promise(r => http.get(`http://127.0.0.1:${port}/health`, x => { x.resume(); r(true); }).on('error', () => r(false)))) break; await sleep(20); }
  const startMs = Date.now() - t0;
  await sleep(3000);                                    // первая запись после запуска и копия дня — мимо замера
  // «Игрок»: спрашивает сервер каждые 10 мс; задержка ответа — это и есть подвисание
  // (спрашиваем /health: у сообщений по WebSocket на сервере есть предел частоты)
  const agent = new http.Agent({ keepAlive: true, maxSockets: 50 });
  let worst = 0, idleWorst = 0, measuring = false;
  const ping = setInterval(() => {
    const at = Date.now(), m = measuring;
    http.get({ host: '127.0.0.1', port, path: '/health', agent }, x => { x.resume(); const d = Date.now() - at; if (m) worst = Math.max(worst, d); else idleWorst = Math.max(idleWorst, d); }).on('error', () => {});
  }, 10);
  await sleep(1500);
  measuring = true;
  const before = (out.match(/конец #/g) || []).length;
  for (let k = 0; k < 5; k++) {                          // пять изменений базы — пять записей
    const c = new WS(`ws://127.0.0.1:${port}/ws`);
    c.on('open', () => { c.send(JSON.stringify({ t: 'hello', ver: VER, id: (k + 1).toString(16).padStart(4, '0').repeat(8), name: 'New' + k })); setTimeout(() => c.close(), 200); });
    for (let i = 0; i < 400 && (out.match(/конец #/g) || []).length < before + k + 1; i++) await sleep(50);
    await sleep(300);
  }
  clearInterval(ping);
  const saves = [...out.matchAll(/конец #\d+ \(([\d.]+) МБ, упаковка (\d+) мс, всего (\d+) мс\)/g)].slice(before).map(m => ({ pack: +m[2], all: +m[3] }));
  srv.kill();
  await sleep(300);
  fs.rmSync(dir, { recursive: true, force: true });
  return { n, kb, mb, startMs, pack: med(saves.map(s => s.pack)), all: med(saves.map(s => s.all)), worst, idleWorst, saves: saves.length };
}

(async () => {
  const rows = [];
  let port = 9800 + Math.floor(Math.random() * 100);
  for (const [n, kb] of [[1000, 3], [1000, 16], [10000, 3], [10000, 16], [10000, 0]]) {   // последняя строка — база без копий прогресса
    const r = await run(n, kb, port++);
    rows.push(r);
    console.log(`${String(r.n).padStart(6)} игроков, копия ${String(r.kb).padStart(2)} КБ: файл ${r.mb.toFixed(1).padStart(6)} МБ · запуск ${String(r.startMs).padStart(5)} мс · запись ${String(r.all).padStart(4)} мс, из них сервер замирает на ${String(r.pack).padStart(4)} мс`
      + ` · ответ игроку: до ${r.worst} мс во время записи (без записи до ${r.idleWorst} мс) · записей ${r.saves}`);
  }
  process.exit(0);
})();
