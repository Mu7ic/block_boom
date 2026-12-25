// Правила рейтинга на настоящем локальном сервере с двумя игроками. Печатает таблицу «до, после, ожидалось».
// Победа +10, поражение −10; победил игрок с меньшим рейтингом — ему +12, проигравшему −8; ничья 0;
// ниже 950 рейтинг не опускается; сезон — неделя, в понедельник (UTC) сброс к 1000.
// Запуск:  node tools/rating_test.js
const path = require('path'), fs = require('fs'), os = require('os');
const { spawn } = require('child_process');
const root = path.join(__dirname, '..');
const WS = require(path.join(root, 'server', 'node_modules', 'ws'));
const VER = Number(/const BUILD := (\d+)/.exec(fs.readFileSync(path.join(root, 'scripts', 'data.gd'), 'utf8'))[1]);

const weekStart = ms => { const d = new Date(ms); return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() - (d.getUTCDay() + 6) % 7); };
const seasonOf = ms => new Date(weekStart(ms)).toISOString().slice(0, 10);
const sleep = ms => new Promise(r => setTimeout(r, ms));
let fails = 0, idN = 0, ipN = 0;
const rows = [];
const check = (ok, what) => { if (!ok) { console.log('FAIL ' + what); fails++; } };
const newId = () => (++idN).toString(16).padStart(4, '0').repeat(8);
const newIp = () => '10.9.' + Math.floor(++ipN / 250) + '.' + (ipN % 250);

// Сервер со своей базой; shift — сдвиг его часов (для смены недели)
function server(port, shift = 0, dur = 1200) {
  const data = path.join(os.tmpdir(), `bb-rating-${port}.json`);
  const players = {};
  const srv = { port, data, players, shift, season: seasonOf(Date.now() + shift) };
  // Игрок с заданным рейтингом, уже игравший в этом сезоне
  srv.player = (name, rating) => { const id = newId(); players[id] = { id, name, rating, games: 30, wins: 15, season: srv.season, seasonGames: 5, avg: 3000 }; return { id, name, ip: newIp(), was: rating }; };
  srv.start = async () => {
    fs.writeFileSync(data, JSON.stringify({ players, daily: {}, scoreRules: 3 }));
    srv.proc = spawn(process.execPath, [path.join(root, 'server', 'server.js')], {
      env: { ...process.env, PORT: port, HOST: '127.0.0.1', DATA_FILE: data, DURATION_MS: String(dur), BOT_AFTER_MS: '900', LADDER_BOTS: '20', CLOCK_SHIFT_MS: String(shift), HOLD_MS: '600' }, stdio: ['ignore', 'ignore', 'inherit'] });
    await sleep(1200);
  };
  srv.stop = () => { srv.proc.kill(); try { fs.unlinkSync(data); } catch (e) { /* уже удалён */ } };
  srv.open = ip => new Promise((res, rej) => {
    const w = new WS(`ws://127.0.0.1:${port}/ws`, { headers: { 'X-Forwarded-For': ip } });
    w.q = [];
    w.on('message', m => w.q.push(JSON.parse(m)));
    w.on('open', () => res(w));
    w.on('error', rej);
    w.tx = m => w.send(JSON.stringify({ ver: VER, ...m }));
    w.rx = (t, ms = 9000) => new Promise((r, j) => {
      const t0 = Date.now();
      const i = setInterval(() => {
        const k = w.q.findIndex(m => m.t === t);
        if (k >= 0) { clearInterval(i); r(w.q.splice(k, 1)[0]); }
        else if (Date.now() - t0 > ms) { clearInterval(i); j(new Error('нет ответа ' + t)); }
      }, 10);
    });
  });
  // Рейтинг, как его хранит сервер: спрашиваем профиль отдельным соединением
  srv.rating = async p => { const w = await srv.open(newIp()); w.tx({ t: 'hello', id: p.id }); const r = await w.rx('profile'); w.close(); return r.rating; };
  // Очередь поиска одна: пары подбираем по очереди
  let lock = Promise.resolve();
  srv.pair = (a, b) => { const r = lock.then(async () => {
    a.w = a.w || await srv.open(a.ip); b.w = b.w || await srv.open(b.ip);
    a.w.tx({ t: 'quick', id: a.id, name: a.name }); b.w.tx({ t: 'quick', id: b.id, name: b.name });
    return [await a.w.rx('start'), await b.w.rx('start')];
  }); lock = r.catch(() => {}); return r; };
  return srv;
}
const board = cells => { const b = Array(64).fill(null); cells.forEach(i => { b[i] = '#ff0000'; }); return b; };
const win = w => { w.tx({ t: 'state', score: 0, board: board([]) }); w.tx({ t: 'state', score: 4, board: board([0, 1, 2, 3]), placed: [0, 1, 2, 3], cleared: [], n: 0 }); };
const sign = d => (d > 0 ? '+' : d < 0 ? '−' : '') + Math.abs(d);

// Строка таблицы: игроки a и b, что пришло в итоге боя (ea, eb) и что ожидалось
async function row(srv, what, a, b, ea, eb, wantA, wantB, extra = '', base = null) {
  const ra = await srv.rating(a), rb = await srv.rating(b);
  // сообщение игре должно совпадать с тем, что записано на сервере
  const wasA = base ? base[0] : a.was, wasB = base ? base[1] : b.was;   // base — рейтинг после сброса недели
  const ok = ra === wantA && rb === wantB
    && (!ea || ea.rating === undefined || ea.rating === ra) && (!eb || eb.rating === undefined || eb.rating === rb)
    && (!ea || ea.delta === undefined || ea.delta === ra - wasA) && (!eb || eb.delta === undefined || eb.delta === rb - wasB);
  rows.push([what, `${a.was} / ${b.was}`, `${ra} (${sign(ra - a.was)}) / ${rb} (${sign(rb - b.was)})`, `${wantA} / ${wantB}`, (ok ? 'да' : 'НЕТ') + extra]);
  if (!ok) { fails++; }
  a.was = ra; b.was = rb;
  return ok;
}

const main = server(9300 + Math.floor(Math.random() * 50));
const tests = [
  function equal() {
    const a = main.player('EqA', 1000), b = main.player('EqB', 1000);
    return async () => {
    await main.pair(a, b); win(a.w);
    await row(main, 'Обычная победа (равный рейтинг)', a, b, await a.w.rx('end'), await b.w.rx('end'), 1010, 990);
    // --- реванш: второй, третий бой — рейтинговые, четвёртый за день с тем же соперником — нет
    for (const [k, wa, wb] of [[2, 1020, 980], [3, 1030, 970]]) {
      a.w.tx({ t: 'rematch' }); b.w.tx({ t: 'rematch' });
      const s = await a.w.rx('start'); await b.w.rx('start'); win(a.w);
      check(s.ranked === true, `реванш ${k}: бой рейтинговый`);
      await row(main, `Реванш, бой ${k} с тем же соперником`, a, b, await a.w.rx('end'), await b.w.rx('end'), wa, wb);
    }
    a.w.tx({ t: 'rematch' }); b.w.tx({ t: 'rematch' });
    const s4 = await a.w.rx('start'); await b.w.rx('start'); win(a.w);
    const e4 = await a.w.rx('end'); await b.w.rx('end');
    await row(main, 'Четвёртый бой за день с тем же соперником', a, b, e4, null, 1030, 970, s4.ranked === false && s4.why === 'pairLimit' && e4.rating === undefined ? ' · без рейтинга, причина pairLimit пришла до боя' : ' · НЕТ причины');
    check(s4.ranked === false && s4.why === 'pairLimit', 'четвёртый бой пары: без рейтинга, причина в сообщении start');
    };
  },
  function upset() {
    const a = main.player('Weak', 1000), b = main.player('Strong', 1100);
    return async () => {
    await main.pair(a, b); win(a.w);
    await row(main, 'Победил слабый (1000 против 1100)', a, b, await a.w.rx('end'), await b.w.rx('end'), 1012, 1092);
    };
  },
  function favourite() {
    const a = main.player('Strong2', 1100), b = main.player('Weak2', 1000);
    return async () => {
    await main.pair(a, b); win(a.w);
    await row(main, 'Победил сильный (1100 против 1000)', a, b, await a.w.rx('end'), await b.w.rx('end'), 1110, 990);
    };
  },
  function draw() {
    const a = main.player('DrA', 1040), b = main.player('DrB', 1000);
    return async () => {
    await main.pair(a, b);
    const ea = await a.w.rx('end'), eb = await b.w.rx('end');
    await row(main, 'Ничья (0 : 0)', a, b, ea, eb, 1040, 1000, ea.delta === 0 && eb.delta === 0 ? '' : ' · в сообщении не 0');
    };
  },
  function exit() {
    const a = main.player('Quit', 1000), b = main.player('Stay', 1000);
    return async () => {
    await main.pair(a, b); win(a.w);                       // вышедший вёл в счёте — всё равно поражение
    await sleep(300);
    a.w.tx({ t: 'leave' });
    await row(main, 'Выход кнопкой посреди боя (вышел первый)', a, b, null, await b.w.rx('oppLeft'), 990, 1010);
    };
  },
  function exitStrong() {
    const a = main.player('QuitS', 1100), b = main.player('StayW', 1000);
    return async () => {
    await main.pair(a, b);
    await sleep(300);
    a.w.terminate();                                       // обрыв без возврата — то же поражение
    await row(main, 'Обрыв без возврата у сильного (1100 против 1000)', a, b, null, await b.w.rx('oppLeft'), 1092, 1012);
    };
  },
  function floor950() {
    const a = main.player('Win950', 1000), b = main.player('On950', 950);
    return async () => {
    await main.pair(a, b); win(a.w);
    const ea = await a.w.rx('end'), eb = await b.w.rx('end');
    await row(main, 'Проигравший с рейтингом 950', a, b, ea, eb, 1010, 950, eb.delta === 0 && eb.floor === true ? ' · игре пришло «на минимуме»' : ' · нет пометки «на минимуме»');
    };
  },
  function floor954() {
    const a = main.player('Win954', 1000), b = main.player('On954', 954);
    return async () => {
    await main.pair(a, b); win(a.w);
    const ea = await a.w.rx('end'), eb = await b.w.rx('end');
    await row(main, 'Проигравший с рейтингом 954', a, b, ea, eb, 1010, 950, eb.delta === -4 && eb.floor === true ? ' · игре пришло −4 и «на минимуме»' : ' · нет пометки «на минимуме»');
    };
  },
  function sameNet() { return async () => {
    // Один адрес (домашний Wi-Fi): три боя с соперниками из своей сети идут в рейтинг, четвёртый — нет
    const ip = newIp();
    const a = { ...main.playerLate('Home', 1000), ip };
    let want = 1000;
    for (let k = 1; k <= 4; k++) {
      const b = { ...main.playerLate('Kin' + k, 1000), ip };
      const [s] = await main.pair(a, b); win(a.w);
      const ea = await a.w.rx('end'), eb = await b.w.rx('end');
      if (k < 4) want += 10;
      const note = k < 4 ? (s.ranked ? '' : ' · НЕ рейтинговый') : (s.ranked === false && s.why === 'sameNet' ? ' · без рейтинга, причина sameNet пришла до боя' : ' · НЕТ причины');
      await row(main, `Одна сеть, бой ${k} за день (соперник ${k})`, a, b, ea, eb, want, k < 4 ? 990 : 1000, note);
      if (k === 4) check(s.ranked === false && s.why === 'sameNet', 'четвёртый бой в своей сети: без рейтинга');
      b.w.close(); a.w.q.length = 0;
    }
  }; },
];
// Игрок, которого создаём уже на работающем сервере (hello с новым id): рейтинг стартовый
main.playerLate = (name, rating) => ({ id: newId(), name, was: rating });

// Смена недели во время боя: часы второго сервера стоят за несколько секунд до понедельника 00:00 UTC
async function weekChange() {
  const BEFORE = 9000;
  const shift = weekStart(Date.now()) + 7 * 86400000 - BEFORE - Date.now();
  const srv = server(main.port + 60, shift, 5000);
  const a = srv.player('OldTop', 1200), b = srv.player('OldMid', 1000), c = srv.player('OldSolo', 1100);
  await srv.start();
  const monday = Date.now() + BEFORE - 1200;                 // когда на сервере наступит понедельник (по нашим часам)
  const [sa] = await srv.pair(a, b);
  const started = Date.now();
  win(b.w);                                                  // побеждает тот, у кого в прошлом сезоне было меньше
  const cw = await srv.open(c.ip);
  cw.tx({ t: 'quick', id: c.id, name: c.name, sim: 1 });     // и ещё бой с ботом через ту же границу
  const sc = await cw.rx('start');
  const cStarted = Date.now();
  const ea = await a.w.rx('end', 15000), eb = await b.w.rx('end');
  const ended = Date.now();
  const ec = await cw.rx('end', 15000);
  check(started < monday && ended > monday && cStarted < monday, `бой начался до смены недели (за ${((monday - started) / 1000).toFixed(1)} с) и кончился после`);
  check(sa.ranked === true && !!sc.sim, 'оба боя на границе недели — рейтинговые');
  await row(srv, 'Смена недели во время боя (победил 1000 у 1200)', a, b, ea, eb, 990, 1010, ' · оба сброшены к 1000, потом −10 и +10', [1000, 1000]);
  const rc = await srv.rating(c);
  rows.push(['Смена недели во время боя с ботом (поражение, было 1100)', '1100', `${rc} (${sign(ec.delta)} в новом сезоне)`, '990', rc === 990 && ec.delta === -10 && ec.rating === 990 ? 'да' : 'НЕТ']);
  if (!(rc === 990 && ec.delta === -10)) fails++;
  // награда за прошлый сезон считается по рейтингу до сброса
  const w = await srv.open(newIp()); w.tx({ t: 'hello', id: a.id }); const pr = await w.rx('profile');
  check(pr.reward && pr.reward.rating === 1200 && pr.season.id === seasonOf(Date.now() + shift), 'награда за прошлую неделю — по рейтингу до сброса (1200)');
  srv.stop();
}

(async () => {
  const timer = setTimeout(() => { console.log('FAIL: время вышло'); process.exit(1); }, 120000);
  const runs = tests.map(f => [f.name, f()]);                 // игроки с нужным рейтингом попадают в базу до запуска сервера
  await main.start();
  await Promise.all([...runs.map(([name, f]) => f().catch(e => { console.log(`FAIL ${name}: ${e.message}`); fails++; })), weekChange().catch(e => { console.log(`FAIL weekChange: ${e.message}`); fails++; })]);
  main.stop();
  clearTimeout(timer);
  const head = ['Случай', 'До (первый / второй)', 'После', 'Ожидалось', 'Совпало'];
  const wd = head.map((h, i) => Math.max(h.length, ...rows.map(r => r[i].length)));
  for (const r of [head, ...rows]) console.log(r.map((c, i) => c.padEnd(wd[i])).join(' | '));
  console.log(fails ? `ОШИБОК: ${fails}` : 'ВСЁ ХОРОШО: рейтинг считается по правилам');
  process.exit(fails ? 1 : 0);
})();
