// Проверка защиты сервера от накруток. Сам поднимает сервер на свободном порту с короткими боями.
// Запуск:  node tools/anticheat_test.js
const path = require('path');
const os = require('os');
const fs = require('fs');
const { spawn } = require('child_process');
const WS = require(path.join(__dirname, '..', 'server', 'node_modules', 'ws'));

// Номер сборки, который игра шлёт серверу: в бои и вызов дня сервер пускает только сборки не старее MIN_BUILD
const VER = Number(/const BUILD := (\d+)/.exec(fs.readFileSync(path.join(__dirname, '..', 'scripts', 'data.gd'), 'utf8'))[1]);
const PORT = 8790 + Math.floor(Math.random() * 100);
const DATA = path.join(os.tmpdir(), `bb-anticheat-${PORT}.json`);
fs.writeFileSync(DATA, '{"players":{},"daily":{}}');
const srv = spawn(process.execPath, [path.join(__dirname, '..', 'server', 'server.js')], {
  env: { ...process.env, PORT, HOST: '127.0.0.1', DATA_FILE: DATA, DURATION_MS: '1200', MAX_NEW_IDS_PER_IP_DAY: '4', BOT_AFTER_MS: '1500', BB_DEBUG: '1', LADDER_TTL_MS: '300' },
  stdio: 'ignore',
});

let fails = 0;
const check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if (!ok) fails++; };
const sleep = ms => new Promise(r => setTimeout(r, ms));
const id = ch => ch.repeat(32);

function open(ip) {
  return new Promise((res, rej) => {
    const w = new WS(`ws://127.0.0.1:${PORT}/ws`, { headers: { 'X-Forwarded-For': ip } });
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
      }, 15);
    });
  });
}
const board = cells => { const b = Array(64).fill(null); cells.forEach(i => { b[i] = '#ff0000'; }); return b; };

(async () => {
  await sleep(1200);
  // --- 1. Честные ходы засчитываются, невозможный счёт — нет
  const a = await open('10.0.0.1'), b = await open('10.0.0.2');
  a.tx({ t: 'quick', id: id('a'), name: 'A' });
  b.tx({ t: 'quick', id: id('b'), name: 'B' });
  let sa = await a.rx('start'); await b.rx('start');
  check(sa.ranked === true && sa.why === '', 'разные сети: бой рейтинговый');
  await sleep(3100);   // отсчёт
  // 4 клетки — 4 очка; линия из 8 клеток с чистым полем: серия 1 + 5, 8 клеток × 10 × 6 = 480, и 4 за фигуру
  a.tx({ t: 'state', score: 4, board: board([0, 1, 2, 3]), placed: [0, 1, 2, 3], cleared: [], n: 0 });
  await sleep(200);
  a.tx({ t: 'state', score: 488, board: board([]), placed: [4, 5, 6, 7], cleared: [0, 1, 2, 3, 4, 5, 6, 7].map(i => [i, '#f00']), n: 1 });
  let o = await b.rx('opp'); o = await b.rx('opp');
  check(o.score === 488, `честный ход с линией и чистым полем принят (${o.score})`);
  b.tx({ t: 'state', score: 999999, board: board([10]), placed: [10], cleared: [], n: 0 });
  o = await a.rx('opp');
  check(o.score === 1, `миллион за одну клетку урезан до 1 (${o.score})`);
  await sleep(200);
  b.tx({ t: 'state', score: 1999999, board: board([10, 11]), placed: [11], cleared: Array(39).fill([0, '#f00']), n: 6 });
  o = await a.rx('opp');
  check(o.score === 1, `линии без клеток на поле не засчитаны (${o.score})`);
  let ea = await a.rx('end'), eb = await b.rx('end');
  check(ea.you === 488 && eb.you === 1 && ea.delta === 10 && eb.delta === -10, `итог боя по честному счёту: ${ea.you}:${eb.you}, рейтинг ${ea.delta}/${eb.delta}`);

  // --- 2. Одна пара — не больше 3 рейтинговых боёв в день
  for (let k = 2; k <= 4; k++) {
    a.tx({ t: 'rematch' }); b.tx({ t: 'rematch' });
    sa = await a.rx('start'); await b.rx('start');
    if (k <= 3) check(sa.ranked === true, `бой ${k} этой пары — рейтинговый`);
    else check(sa.ranked === false && sa.why === 'pairLimit', `бой ${k} этой пары — без рейтинга (${sa.why})`);
    ea = await a.rx('end'); await b.rx('end');
    if (k === 4) check(ea.delta === undefined, 'после лимита рейтинг не меняется');
  }
  a.close(); b.close();

  // --- 3. Одна сеть (семья, два своих телефона): в рейтинг идут 3 боя в день, дальше — без рейтинга
  const c = await open('10.0.0.9'), d = await open('10.0.0.9');
  c.tx({ t: 'quick', id: id('c'), name: 'C' });
  d.tx({ t: 'quick', id: id('d'), name: 'D' });
  let sc = await c.rx('start'); await d.rx('start');
  check(sc.ranked === true, 'одна сеть: первый бой рейтинговый');
  let ec = await c.rx('end'); await d.rx('end');
  check(ec.delta === 0, `ничья 0:0 рейтинг не меняет (${ec.delta})`);
  for (let k = 2; k <= 3; k++) {
    c.tx({ t: 'rematch' }); d.tx({ t: 'rematch' });
    await c.rx('start'); await d.rx('start'); await c.rx('end'); await d.rx('end');
  }
  d.close();
  const x = await open('10.0.0.9');
  c.tx({ t: 'quick', id: id('c'), name: 'C' });
  x.tx({ t: 'quick', id: id('7'), name: 'X' });
  sc = await c.rx('start');
  check(sc.ranked === false && sc.why === 'sameNet', `одна сеть: четвёртый бой за день — без рейтинга (${sc.why})`);
  c.close(); x.close();

  // --- 4. Новые профили с одного IP ограничены (в тесте — 4 в день; три уже заняты)
  const e = await open('10.0.0.9');
  const got = [];
  for (const ch of ['1', '2']) {
    e.tx({ t: 'hello', id: id(ch), name: 'X' });
    await sleep(150);
    got.push(e.q.splice(0).map(m => m.t).join(','));
  }
  check(got[0] === 'profile' && got[1] === 'error', `пятый новый профиль с IP отклонён (${got.join(' | ')})`);
  e.tx({ t: 'hello', id: id('c'), name: 'C' });
  check((await e.rx('profile')).rating > 0, 'старый профиль с этого IP работает');
  e.close();

  // --- 5. Вызов дня: неправдоподобный счёт не попадает в таблицу
  const f = await open('10.0.0.20');
  f.tx({ t: 'daily', id: id('f'), name: 'F', score: 50000000 });
  let t = await f.rx('dailyTop');
  check(t.total === 0, `50 миллионов в вызове дня отклонены (в таблице ${t.total})`);
  f.tx({ t: 'daily', id: id('f'), name: 'F', score: 12000 });
  t = await f.rx('dailyTop');
  check(t.total === 1 && t.top[0].score === 12000, 'обычный результат принят');
  f.tx({ t: 'daily', id: id('f'), name: 'F', score: 90000 });
  t = await f.rx('dailyTop');
  check(t.top[0].score === 12000, 'повторная отправка через секунду не принята');
  f.close();

  // --- 6. Поток сообщений с одного соединения обрезается
  const g = await open('10.0.0.30');
  for (let k = 0; k < 200; k++) g.tx({ t: 'top', id: id('9') });
  await sleep(600);
  const n = g.q.filter(m => m.t === 'topList').length;
  check(n > 0 && n <= 80, `из 200 запросов подряд обработано ${n}`);
  g.close();

  // --- 8. Бот-соперник: старая версия игры ждёт человека, новая через 1,5 с (в тесте) получает бота
  const old = await open('10.0.0.60');
  old.tx({ t: 'quick', id: id('5'), name: 'Old' });
  await sleep(2600);
  check(!old.q.some(m => m.t === 'start'), 'игра без поддержки бота-соперника остаётся в очереди');
  old.close();
  const h = await open('10.0.0.61');
  const hello = async () => { h.tx({ t: 'hello', id: id('6'), name: 'H' }); return (await h.rx('profile')).rating; };
  const table = async () => { h.tx({ t: 'top', id: id('6') }); return (await h.rx('topList')).top; };
  const before = await table();
  h.tx({ t: 'quick', id: id('6'), name: 'H', sim: 1 });
  let sb = await h.rx('start', 5000);
  check(before.some(e => e.name === sb.opponent), `соперник «${sb.opponent}» — участник таблицы рейтинга`);
  check(sb.sim && sb.sim.target >= 600 && sb.ranked === true && typeof sb.opponent === 'string' && sb.opponent.length > 1,
    `через 1,5 с — бой с ботом «${sb.opponent}», его итог ${sb.sim && sb.sim.target}`);
  check(sb.sim.pity === false, 'первый бот — обычной силы');
  await sleep(3100);
  h.tx({ t: 'state', score: 4, board: board([0, 1, 2, 3]), placed: [0, 1, 2, 3], cleared: [], n: 0 });
  let eh = await h.rx('end');
  check(eh.you === 4 && eh.them === sb.sim.target && eh.delta < 0, `итог объявляет сервер: ${eh.you}:${eh.them}, рейтинг ${eh.delta}`);
  await sleep(400);
  const r0 = before.find(e => e.name === sb.opponent), r1b = (await table()).find(e => e.name === sb.opponent);
  check(r0 && r1b && [10, 12].includes(r1b.rating - r0.rating) && r1b.games === r0.games + 1,
    `победа над игроком подняла рейтинг бота: ${r0 && r0.rating} → ${r1b && r1b.rating}`);
  // второе поражение — выходом из боя
  h.tx({ t: 'leave' });
  const r1 = await hello();
  h.tx({ t: 'quick', id: id('6'), name: 'H', sim: 1 });
  sb = await h.rx('start', 5000);
  await sleep(500);
  h.tx({ t: 'leave' });
  const r2 = await hello();
  check(r2 < r1, `выход из боя с ботом — поражение (${r1} → ${r2})`);
  // после двух поражений новичку достаётся бот послабее
  let pity = false;
  for (let k = 0; k < 2 && !pity; k++) {   // порог — 2 или 3 поражения подряд
    h.tx({ t: 'quick', id: id('6'), name: 'H', sim: 1 });
    sb = await h.rx('start', 5000);
    pity = sb.sim.pity === true;
    await sleep(300);
    if (!pity) h.tx({ t: 'leave' });
  }
  check(pity, 'после 2–3 поражений подряд новичок получает бота послабее');
  await sleep(3000);
  h.tx({ t: 'state', score: 4, board: board([0, 1, 2, 3]), placed: [0, 1, 2, 3], cleared: [], n: 0 });
  await h.rx('end');
  h.tx({ t: 'rematch' });
  await sleep(4200);
  const ans = h.q.map(m => m.t).filter(t => t === 'start' || t === 'oppLeft');
  check(ans.length === 1, `бот отвечает на реванш как человек: ${ans[0] === 'start' ? 'согласился' : 'ушёл'}`);
  h.close();

  // --- 9. Победа над соперником с рейтингом выше: +12, а он теряет 8 (у H после поражений рейтинг ниже 1000)
  const u = await open('10.0.0.50'), v = await open('10.0.0.51');
  u.tx({ t: 'quick', id: id('6'), name: 'H' });
  v.tx({ t: 'quick', id: id('8'), name: 'New' });
  await u.rx('start'); await v.rx('start');
  await sleep(3100);
  u.tx({ t: 'state', score: 4, board: board([0, 1, 2, 3]), placed: [0, 1, 2, 3], cleared: [], n: 0 });
  const eu = await u.rx('end'), ev = await v.rx('end');
  check(eu.delta === 12 && ev.delta === -8, `слабый победил сильного: ${eu.delta}/${ev.delta}`);
  u.close(); v.close();
})().catch(e => { console.log('FAIL ' + e.message); fails++; }).finally(() => {
  srv.kill();
  try { fs.unlinkSync(DATA); } catch (e) { /* уже удалён */ }
  console.log(fails ? `ОШИБОК: ${fails}` : 'ВСЁ ХОРОШО');
  process.exit(fails ? 1 : 0);
});
