// Обрыв связи в бою: сервер держит место игрока HOLD_MS, игра возвращается по своему секретному id.
// Сам поднимает сервер на свободном порту.
// Запуск:  node tools/reconnect_test.js                          — только сервер (быстро)
//          node tools/reconnect_test.js "путь/к/Godot_console.exe" — ещё и настоящая игра: бой 60 с, посреди обрыв
const path = require('path');
const os = require('os');
const fs = require('fs');
const net = require('net');
const { spawn } = require('child_process');
const root = path.join(__dirname, '..');
const WS = require(path.join(root, 'server', 'node_modules', 'ws'));
const VER = Number(/const BUILD := (\d+)/.exec(fs.readFileSync(path.join(root, 'scripts', 'data.gd'), 'utf8'))[1]);
const GODOT = process.argv[2];

const HOLD = 1500;                       // в этом тесте сервер держит место полторы секунды, а не 20
const PORT = 9200 + Math.floor(Math.random() * 100);
const DATA = path.join(os.tmpdir(), `bb-reconnect-${PORT}.json`);
fs.writeFileSync(DATA, '{"players":{},"daily":{}}');
const srv = spawn(process.execPath, [path.join(root, 'server', 'server.js')], {
  env: { ...process.env, PORT, HOST: '127.0.0.1', DATA_FILE: DATA, DURATION_MS: '5000', HOLD_MS: String(HOLD), BOT_AFTER_MS: '700', LADDER_BOTS: '20' }, stdio: ['ignore', 'ignore', 'inherit'],
});

let fails = 0, ipN = 0, idN = 0;
const check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if (!ok) fails++; };
const sleep = ms => new Promise(r => setTimeout(r, ms));
const newId = () => (++idN).toString(16).padStart(4, '0').repeat(8);
function open(port = PORT) {
  return new Promise((res, rej) => {
    const w = new WS(`ws://127.0.0.1:${port}/ws`, { headers: { 'X-Forwarded-For': '10.8.' + Math.floor(++ipN / 250) + '.' + (ipN % 250) } });
    w.q = [];
    w.on('message', m => w.q.push({ ...JSON.parse(m), at: Date.now() }));
    w.on('open', () => res(w));
    w.on('error', rej);
    w.tx = m => w.send(JSON.stringify({ ver: VER, ...m }));
    w.rx = (t, ms = 5000) => new Promise((r, j) => {
      const t0 = Date.now();
      const i = setInterval(() => {
        const k = w.q.findIndex(m => m.t === t);
        if (k >= 0) { clearInterval(i); r(w.q.splice(k, 1)[0]); }
        else if (Date.now() - t0 > ms) { clearInterval(i); j(new Error('нет ответа ' + t)); }
      }, 10);
    });
    w.has = t => w.q.some(m => m.t === t);
    w.count = t => w.q.filter(m => m.t === t).length;
  });
}
const board = cells => { const b = Array(64).fill(null); cells.forEach(i => { b[i] = '#ff0000'; }); return b; };
// Ходы по правилам: фигура из 4 клеток без линий — 4 очка
const MOVES = [
  { seq: 1, score: 0, board: board([]) },
  { seq: 2, score: 4, board: board([0, 1, 2, 3]), placed: [0, 1, 2, 3], cleared: [], n: 0 },
  { seq: 3, score: 8, board: board([0, 1, 2, 3, 8, 9, 10, 11]), placed: [8, 9, 10, 11], cleared: [], n: 0 },
  { seq: 4, score: 12, board: board([0, 1, 2, 3, 8, 9, 10, 11, 16, 17, 18, 19]), placed: [16, 17, 18, 19], cleared: [], n: 0 },
];
const move = (w, k) => w.tx({ t: 'state', ...MOVES[k - 1] });
// Проверки идут одновременно, а очередь поиска на сервере одна: пары подбираем по очереди,
// чтобы игроки из разных проверок не попали друг к другу
let matching = Promise.resolve();
function oneByOne(f) {
  const r = matching.then(f);
  matching = r.catch(() => {});
  return r;
}
// Два игрока в рейтинговом бою
const fight = () => oneByOne(async () => {
  const ia = newId(), ib = newId();
  const a = await open(), b = await open();
  a.tx({ t: 'quick', id: ia, name: 'A' + idN });
  b.tx({ t: 'quick', id: ib, name: 'B' + idN });
  const sa = await a.rx('start'), sb = await b.rx('start');
  return { a, b, ia, ib, sa, sb };
});
// Игрок, которому соперника не нашлось: сервер даёт бой с ботом
const botFight = name => oneByOne(async () => {
  const ia = newId();
  const a = await open();
  a.tx({ t: 'quick', id: ia, name, sim: 1 });
  return { a, ia, s: await a.rx('start') };
});
async function back(id) {
  const w = await open();
  w.tx({ t: 'rejoin', id });
  return w;
}

const tests = {
  // --- 1. Обрыв и возврат: бой продолжается, ход в момент обрыва засчитан один раз
  async back() {
    const { a, b, ia, sa } = await fight();
    check(sa.hold === HOLD && sa.ranked === true, 'сервер сообщает игре, что держит место при обрыве');
    move(a, 1); move(a, 2);
    await b.rx('opp'); await b.rx('opp');
    const t0 = Date.now();
    a.terminate();
    const away = await b.rx('oppAway');
    check(away.ms === HOLD, 'обрыв: сопернику пришло «Соперник переподключается»');
    await sleep(HOLD / 2);
    check(!b.has('oppLeft') && !b.has('end'), 'обрыв: пока сервер держит место, бой не закончен и рейтинг не тронут');
    const a2 = await back(ia);
    const r = await a2.rx('rejoined');
    check(r.seq === 2 && r.score === 4 && r.cnt === 4 && r.combo === 0 && r.miss === 1, `возврат: сервер отдал своё состояние (ход ${r.seq}, счёт ${r.score}, клеток ${r.cnt}, ходов без линий ${r.miss})`);
    check(r.left > 0 && r.left < sa.countdown + sa.duration - (Date.now() - t0) + 50, `возврат: время боя шло, осталось ${(r.left / 1000).toFixed(1)} с`);
    await b.rx('oppBack');
    // Игра досылает ходы 2 и 3: второй сервер уже получил до обрыва, третий — нет
    move(a2, 2); move(a2, 3);
    const o = await b.rx('opp');
    await sleep(200);
    check(o.score === 8 && b.count('opp') === 0, 'возврат: уже принятый ход второй раз не засчитан, пропавший — засчитан (счёт 8)');
    move(a2, 4);
    const ea = await a2.rx('end', 14000), eb = await b.rx('end');
    check(ea.you === 12 && eb.them === 12 && ea.delta > 0 && eb.delta < 0, `возврат: бой доигран, счёт сервера ${ea.you} совпал с игрой, рейтинг ${ea.delta > 0 ? '+' : ''}${ea.delta}`);
  },
  // --- 2. Не вернулся: поражение через HOLD_MS, поздний возврат получает итог и снятый рейтинг
  async noReturn() {
    const { a, b, ia } = await fight();
    move(a, 1); move(a, 2);
    const t0 = Date.now();
    a.terminate();
    const l = await b.rx('oppLeft');
    check(l.at - t0 >= HOLD - 100 && l.at - t0 < HOLD + 700 && l.delta > 0, `не вернулся: сопернику победа через ${((l.at - t0) / 1000).toFixed(1)} с, рейтинг +${l.delta}`);
    const a2 = await back(ia);
    const no = await a2.rx('rejoinNo');
    check(no.res === 'loss' && no.delta < 0 && no.rating === 1000 + no.delta && no.you === 4, `не вернулся: игра узнаёт итог — поражение, рейтинг ${no.delta}`);
    a2.tx({ t: 'rejoin', id: ia });
    const again = await a2.rx('rejoinNo');
    check(again.res === undefined, 'не вернулся: второй раз итог не отдаётся');
  },
  // --- 3. Обрыв у обоих: оба возвращаются — бой идёт дальше
  async both() {
    const { a, b, ia, ib } = await fight();
    move(a, 1); move(a, 2); move(b, 1); move(b, 2); move(b, 3);
    await sleep(150);
    a.terminate(); b.terminate();
    await sleep(HOLD / 3);
    const a2 = await back(ia);
    const ra = await a2.rx('rejoined');
    check(ra.oppAway === true && ra.score === 4 && ra.opp && ra.opp.score === 8, 'обрыв у обоих: первый вернулся, видит счёт соперника и что тот без связи');
    const b2 = await back(ib);
    const rb = await b2.rx('rejoined');
    await a2.rx('oppBack');
    check(rb.score === 8 && rb.seq === 3 && !rb.oppAway, 'обрыв у обоих: второй вернулся, счёт и номер хода на месте');
    const ea = await a2.rx('end', 14000), eb = await b2.rx('end');
    check(ea.you === 4 && ea.them === 8 && eb.delta > 0, 'обрыв у обоих: бой доигран по очкам');
  },
  // --- 3б. Обрыв у обоих, никто не вернулся: итог по очкам, а не победа того, кто отпал позже
  async bothGone() {
    const { a, b, ia, ib } = await fight();
    move(a, 1); move(a, 2); move(a, 3); move(b, 1); move(b, 2);
    await sleep(150);
    a.terminate();
    await sleep(300);
    b.terminate();
    await sleep(HOLD + 700);
    const na = await (await back(ia)).rx('rejoinNo'), nb = await (await back(ib)).rx('rejoinNo');
    check(na.res === 'score' && na.you === 8 && na.delta > 0 && nb.res === 'score' && nb.delta < 0, 'обрыв у обоих без возврата: победил тот, у кого больше очков');
  },
  // --- 4. Выход кнопкой — поражение сразу, без ожидания
  async leave() {
    const { a, b, ia } = await fight();
    move(a, 1);
    const t0 = Date.now();
    a.tx({ t: 'leave' });
    const l = await b.rx('oppLeft');
    check(l.at - t0 < 400 && l.delta > 0 && !b.has('oppAway'), `выход кнопкой: поражение сразу (${l.at - t0} мс), сопернику +${l.delta}`);
    a.tx({ t: 'rejoin', id: ia });
    const no = await a.rx('rejoinNo');
    check(no.res === undefined, 'выход кнопкой: вернуться в этот бой нельзя');
  },
  // --- 5. Чужой id в бой не попадает
  async stranger() {
    const { a, b, ia } = await fight();
    move(a, 1); move(a, 2);
    await b.rx('opp'); await b.rx('opp');
    a.terminate();
    await b.rx('oppAway');
    const c = await open();
    const ic = newId();
    c.tx({ t: 'hello', id: ic, name: 'Stranger' });
    await c.rx('profile');
    c.tx({ t: 'rejoin', id: ic });
    const n1 = await c.rx('rejoinNo');
    c.tx({ t: 'rejoin', id: 'не id' });
    const n2 = await c.rx('rejoinNo');
    c.tx({ t: 'rejoin' });
    const n3 = await c.rx('rejoinNo');
    move(c, 3);
    await sleep(150);
    check(!n1.res && !n2.res && !n3.res && !b.has('oppBack') && !b.has('opp'), 'чужой id: в бой не пустили, ходить за игрока нельзя');
    const a2 = await back(ia);
    const r = await a2.rx('rejoined');
    check(r.score === 4, 'чужой id: настоящий игрок после этого вернулся на своё место');
  },
  // --- 6. Сервер ещё не заметил обрыв (смена сети), а игра уже пришла заново
  async takeover() {
    const { a, b, ia } = await fight();
    move(a, 1); move(a, 2);
    await b.rx('opp'); await b.rx('opp');
    const a2 = await back(ia);
    const r = await a2.rx('rejoined');
    await new Promise(res => { if (a.readyState === 3) res(); else a.on('close', res); });
    move(a2, 3);
    const o = await b.rx('opp');
    await sleep(HOLD + 400);
    check(r.score === 4 && o.score === 8 && !b.has('oppLeft') && !b.has('oppAway'), 'старое соединение ещё числилось живым: новое заняло его место, бой идёт');
  },
  // --- 7. Игрок без связи ушёл искать новый бой — прежний сразу засчитан как поражение
  async newSearch() {
    const { a, b, ia } = await fight();
    a.terminate();
    await b.rx('oppAway');
    await oneByOne(async () => {
      const a2 = await open();
      const t0 = Date.now();
      a2.tx({ t: 'quick', id: ia, name: 'A' });
      const l = await b.rx('oppLeft');
      check(l.at - t0 < 400 && l.delta > 0, 'начал новый поиск, не вернувшись: прежний бой — поражение сразу');
      a2.tx({ t: 'cancel' });
      await sleep(100);
    });
  },
  // --- 8. Обрыв после конца боя (экран итогов) — как раньше: соперник сразу видит, что реванша не будет
  async afterEnd() {
    const { a, b } = await fight();
    move(a, 1); move(a, 2);
    const ea = await a.rx('end', 14000);
    await b.rx('end');
    const t0 = Date.now();
    a.terminate();
    const l = await b.rx('oppLeft');
    check(l.at - t0 < 400 && l.delta === undefined && ea.delta > 0, 'обрыв на экране итогов: место не держим, рейтинг второй раз не меняется');
  },
  // --- 9. Бой с ботом: обрыв и возврат
  async botBack() {
    const { a, ia, s } = await botFight('Solo');
    move(a, 1); move(a, 2);
    await sleep(150);
    a.terminate();
    await sleep(HOLD / 2);
    const a2 = await back(ia);
    const r = await a2.rx('rejoined');
    move(a2, 2); move(a2, 3);
    const e = await a2.rx('end', 14000);
    check(!!s.sim && s.hold === HOLD && r.score === 4 && r.seq === 2 && e.you === 8 && e.them === s.sim.target && e.delta !== undefined, `бой с ботом: вернулся, счёт ${e.you} на месте, итог рейтинговый (${e.delta > 0 ? '+' : ''}${e.delta})`);
  },
  // --- 10. Бой с ботом: не вернулся — поражение
  async botNoReturn() {
    const { a, ia } = await botFight('Solo2');
    move(a, 1);
    await sleep(150);
    a.terminate();
    await sleep(HOLD + 500);
    const no = await (await back(ia)).rx('rejoinNo');
    check(no.res === 'loss' && no.delta < 0 && no.rating === 1000 + no.delta, `бой с ботом: не вернулся — поражение, рейтинг ${no.delta}`);
  },
  // --- 11. Время боя вышло, пока связи не было: при возврате игра получает обычный итог
  async endWhileAway() {
    const { a, b, ia, sa } = await fight();
    move(a, 1); move(a, 2); move(a, 3);
    await sleep(sa.countdown + sa.duration + 1500 - HOLD + 300);   // обрыв незадолго до конца боя
    a.terminate();
    const eb = await b.rx('end', 4000);
    const a2 = await back(ia);
    const ea = await a2.rx('end');
    check(ea.you === 8 && ea.delta > 0 && eb.them === 8 && !a2.has('rejoined'), 'бой кончился, пока связи не было: вернувшийся получил итог по очкам');
    a2.tx({ t: 'rematch' });
    await b.rx('oppRematch');
    check(true, 'после такого возврата доступен реванш');
  },
};

// ---------- Настоящая игра (Godot) через «плохую сеть» ----------
// Между игрой и сервером стоит посредник. Он умеет рвать соединение и не пускать новые (cut),
// либо молча терять данные (silent) — так выглядит смена Wi-Fi на мобильную сеть.
function e2e(name, { kind, at, forMs, bot }) {
  return new Promise(resolve => {
    const port = PORT + 100 + Object.keys(e2e.n = e2e.n || {}).length * 2, pport = port + 1;
    e2e.n[name] = 1;
    const data = path.join(os.tmpdir(), `bb-reconnect-${port}.json`);
    fs.writeFileSync(data, '{"players":{},"daily":{}}');
    const s = spawn(process.execPath, [path.join(root, 'server', 'server.js')], {
      env: { ...process.env, PORT: port, HOST: '127.0.0.1', DATA_FILE: data, DURATION_MS: '60000', BOT_AFTER_MS: '1500', HOLD_MS: '' }, stdio: ['ignore', 'ignore', 'inherit'],
    });
    let down = false;
    const socks = new Set();
    const proxy = net.createServer(c => {
      if (down) return c.destroy();
      const u = net.connect(port, '127.0.0.1');
      const pair = { c, u, mute: false };
      socks.add(pair);
      c.on('data', d => { if (!pair.mute) u.write(d); });
      u.on('data', d => { if (!pair.mute) c.write(d); });
      const kill = () => { c.destroy(); u.destroy(); socks.delete(pair); };
      for (const x of [c, u]) { x.on('error', kill); x.on('close', kill); }
    }).listen(pport, '127.0.0.1');
    const t0 = Date.now();
    const ev = [];
    const breakLink = () => {
      down = true;
      ev.push(['cut', Date.now()]);
      for (const p of socks) { if (kind === 'silent') p.mute = true; else { p.c.destroy(); p.u.destroy(); } }
      setTimeout(() => { down = false; }, forMs);
    };
    setTimeout(async () => {
      const w = bot ? null : await open(port);
      let end = null;
      if (w) {
        w.on('message', raw => { const m = JSON.parse(raw); if (m.t !== 'opp') ev.push([m.t, Date.now(), m]); if (m.t === 'end') end = m; if (m.t === 'start') setTimeout(breakLink, m.countdown + at); });
        w.tx({ t: 'quick', id: 'e'.repeat(32), name: 'Rival' });
      } else setTimeout(breakLink, 1000 + 1500 + 3000 + 2500 + at);
      const g = spawn(GODOT, ['--path', root, 'res://tools/online_e2e.tscn', '--', '--test-save', `port=${pport}`]);
      let out = '';
      g.stdout.on('data', d => { out += d; });
      g.on('exit', async () => {
        await sleep(1500);
        const line = (out.match(/E2E .*/) || ['E2E нет вывода'])[0];
        const n = k => Number((line.match(new RegExp(k + '=(-?[0-9]+)')) || [])[1]);
        const res = (line.match(/result=\[(\d+), (\d+)\]/) || []).slice(1).map(Number);
        s.kill(); proxy.close(); if (w) w.terminate();
        try { fs.unlinkSync(data); } catch (e) { /* уже удалён */ }
        resolve({ name, line, n, res, end, ev, has: t => ev.some(e => e[0] === t), before: (x, y) => ev.findIndex(e => e[0] === x) >= 0 && ev.findIndex(e => e[0] === x) < ev.findIndex(e => e[0] === y), when: t => ((ev.find(e => e[0] === t) || [0, 0])[1] - (ev.find(e => e[0] === 'cut') || [0, 0])[1]) / 1000, msg: t => (ev.find(e => e[0] === t) || [])[2], secs: (Date.now() - t0) / 1000 });
      });
    }, 1200);
  });
}

(async () => {
  await sleep(1200);
  const timer = setTimeout(() => { console.log('FAIL: время вышло'); srv.kill(); process.exit(1); }, 170000);
  const runs = Object.entries(tests).map(([k, f]) => f().catch(e => check(false, `${k}: ${e.message}`)));
  const games = GODOT ? Promise.all([
    e2e('cut', { kind: 'cut', at: 30000, forMs: 5000 }),
    e2e('silent', { kind: 'silent', at: 20000, forMs: 5000 }),
    e2e('late', { kind: 'cut', at: 15000, forMs: 26000 }),
    e2e('bot', { kind: 'cut', at: 25000, forMs: 5000, bot: true }),
  ]) : null;
  await Promise.all(runs);
  if (games) {
    console.log('--- настоящая игра, бой 60 секунд ---');
    for (const r of await games) {
      console.log(`[${r.name}] ${r.line}`);
      if (r.name === 'cut') {
        check(r.has('oppAway') && r.has('oppBack') && !r.before('oppLeft', 'end'), `обрыв на 5 с: соперник видел «переподключается» и возврат через ${r.when('oppBack').toFixed(1)} с, бой не прерван`);
        check(r.n('score') > 0 && r.end && r.end.them === r.n('score') && r.res[0] === r.n('score') && r.n('rating') !== 1000, `обрыв на 5 с: счёт игры ${r.n('score')} совпал со счётом сервера ${r.end && r.end.them}, рейтинг начислен`);
      }
      if (r.name === 'silent') {
        check(r.n('drops') === 1 && r.has('oppBack') && !r.before('oppLeft', 'end'), `данные молча терялись 5 с: игра сама заметила обрыв и вернулась через ${r.when('oppBack').toFixed(1)} с`);
        check(r.n('resent') >= 3 && r.n('score') > 0 && r.end && r.end.them === r.n('score'), `ходы, сделанные без связи (${r.n('resent')}), досланы и засчитаны по одному разу: счёт ${r.n('score')} = счёт сервера ${r.end && r.end.them}`);
      }
      if (r.name === 'late') {
        const l = r.msg('oppLeft') || {};
        check(r.when('oppLeft') > 19 && r.when('oppLeft') < 22 && l.delta > 0, `обрыв на 26 с: сопернику победа через ${r.when('oppLeft').toFixed(1)} с`);
        check(r.n('rating') === 1000 - l.delta && /lost=true/.test(line(r)), `обрыв на 26 с: игра показала поражение и снятый рейтинг (${r.n('rating')})`);
      }
      if (r.name === 'bot') {
        check(r.n('score') > 0 && r.res[0] === r.n('score') && r.res[1] === r.n('target') && r.n('rating') !== 1000 && r.n('drops') === 1, `бой с ботом, обрыв на 5 с: вернулся, итог ${r.res.join(' : ')}, счёт игры и сервера совпал`);
      }
    }
  }
  clearTimeout(timer);
  srv.kill();
  try { fs.unlinkSync(DATA); } catch (e) { /* уже удалён */ }
  console.log(fails ? `ОШИБОК: ${fails}` : 'ВСЁ ХОРОШО: обрыв связи в бою');
  process.exit(fails ? 1 : 0);
})();
function line(r) { return r.line; }
