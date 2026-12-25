// Старые и новые сборки: в бой и в вызов дня попадают только сборки с одинаковыми правилами очков.
// Сам поднимает сервер на свободном порту. Запуск:  node tools/versions_test.js
const path = require('path');
const os = require('os');
const fs = require('fs');
const { spawn } = require('child_process');
const root = path.join(__dirname, '..');
const WS = require(path.join(root, 'server', 'node_modules', 'ws'));
const read = f => fs.readFileSync(path.join(root, f), 'utf8');

const MIN = Number(/const MIN_BUILD = (\d+)/.exec(read('server/server.js'))[1]);      // с какой сборки сервер пускает в бои
const APP = Number(/const BUILD := (\d+)/.exec(read('scripts/data.gd'))[1]);          // сборка приложения в проекте
const WEB = Number(/const BUILD = (\d+)/.exec(read('index.html'))[1]);                // по правилам какой сборки считает веб-версия
const OLD = 22;                                                                       // 1.21 — APK, который сейчас лежит на сайте

const PORT = 9090 + Math.floor(Math.random() * 100);
const DATA = path.join(os.tmpdir(), `bb-versions-${PORT}.json`);
const id = ch => ch.repeat(32);
// Статистика (событие ev) уже знает сборки двух игроков: c — 1.28, которая номер в бой не шлёт, d — 1.21
fs.writeFileSync(DATA, JSON.stringify({ players: {}, daily: {}, act: { [id('c')]: { f: '2026-12-01', d: [], v: MIN }, [id('d')]: { f: '2026-12-01', d: [], v: OLD } } }));
const srv = spawn(process.execPath, [path.join(root, 'server', 'server.js')], {
  env: { ...process.env, PORT, HOST: '127.0.0.1', DATA_FILE: DATA, DURATION_MS: '1500', BOT_AFTER_MS: '600000', BB_DEBUG: '1' }, stdio: 'ignore',
});

let fails = 0, ipN = 0;
const check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if (!ok) fails++; };
const sleep = ms => new Promise(r => setTimeout(r, ms));
function open() {
  return new Promise((res, rej) => {
    const w = new WS(`ws://127.0.0.1:${PORT}/ws`, { headers: { 'X-Forwarded-For': '10.7.0.' + (++ipN) } });
    w.q = [];
    w.on('message', m => w.q.push(JSON.parse(m)));
    w.on('open', () => res(w));
    w.on('error', rej);
    w.tx = m => w.send(JSON.stringify(m));
    w.rx = (t, ms = 5000) => new Promise((r, j) => {
      const t0 = Date.now();
      const i = setInterval(() => {
        const k = w.q.findIndex(m => m.t === t);
        if (k >= 0) { clearInterval(i); r(w.q.splice(k, 1)[0]); }
        else if (Date.now() - t0 > ms) { clearInterval(i); j(new Error('нет ответа ' + t)); }
      }, 15);
    });
    w.has = t => w.q.some(m => m.t === t);
  });
}
const isUpdate = e => e.code === 'update' && /Обнови игру/.test(e.msg) && e.min === MIN;
const board = cells => { const b = Array(64).fill(null); cells.forEach(i => { b[i] = '#ff0000'; }); return b; };

(async () => {
  await sleep(1200);

  // --- 0. Номера сборок и правила очков в проекте согласованы
  check(APP >= MIN && WEB >= MIN, `приложение (${APP}) и веб-версия (${WEB}) не старее минимальной сборки сервера (${MIN})`);
  // Формула из index.html даёт за те же ходы те же очки, что scripts/scoring.gd сборки 1.28
  // (ход: клеток в фигуре, линий, поле очищено, убрано клеток; ожидаемые очки посчитаны самим scoring.gd)
  const html = read('index.html');
  const src = html.slice(html.indexOf('const SCORE = {'), html.indexOf('function placesCount'));
  const web = new Function(src + '; return { newScoring, scoreMove };')();
  const moves = [[4, 0, false, 0], [4, 1, false, 8], [3, 2, false, 15], [5, 0, false, 0], [4, 1, false, 8], [9, 3, false, 21], [4, 1, true, 8]];
  const want = [4, 44, 228, 5, 164, 744, 1044];
  const st = web.newScoring();
  const got = moves.map(m => web.scoreMove(st, m[0], m[1], m[2], m[3]).gained);
  check(got.join() === want.join(), `веб-версия считает как scripts/scoring.gd: ${got.join(', ')} (в сумме ${got.reduce((x, y) => x + y, 0)})`);

  // --- 1. Старая и новая сборка ищут бой одновременно и друг к другу не попадают
  const a = await open(), d = await open();
  a.tx({ t: 'quick', id: id('a'), name: 'NewA', ver: MIN });
  d.tx({ t: 'quick', id: id('d'), name: 'OldD' });          // 1.21 номер не шлёт — сервер знает его из статистики
  const ed = await d.rx('error');
  check(isUpdate(ed), `старая сборка в быстром бою получила «${ed.msg}»`);
  await a.rx('queued');
  await sleep(1500);                                        // подбор пар идёт каждые полсекунды
  check(!a.has('start') && !d.has('start') && !d.has('queued'), 'новая сборка осталась в очереди, старая в очередь не попала');
  const b = await open();
  b.tx({ t: 'quick', id: id('b'), name: 'NewB', ver: MIN });
  const sa = await a.rx('start'), sb = await b.rx('start');
  check(sa.opponent === 'NewB' && sb.opponent === 'NewA' && sa.ranked === true, `две новые сборки встретились: ${sa.opponent} и ${sb.opponent}`);

  // --- 2. В бою действуют только нынешние правила: очки по прежним правилам не засчитываются
  await sleep(3100);   // отсчёт
  a.tx({ t: 'state', score: 40, board: board([0, 1, 2, 3]), placed: [0, 1, 2, 3], cleared: [], n: 0 });
  let o = await b.rx('opp');
  check(o.score === 4, `4 клетки: по правилам до 1.26 это 40 очков, засчитано ${o.score}`);
  await sleep(200);
  a.tx({ t: 'state', score: 3180, board: board([]), placed: [4, 5, 6, 7], cleared: [0, 1, 2, 3, 4, 5, 6, 7].map(i => [i, '#f00']), n: 1 });
  o = await b.rx('opp');
  check(o.score === 488, `линия с чистым полем: по правилам 1.21 всего 3180, засчитано ${o.score}`);
  await a.rx('end'); await b.rx('end');
  a.tx({ t: 'leave' }); b.tx({ t: 'leave' });

  // --- 3. Сборка 1.28 номер в бой не шлёт — он берётся из статистики
  const c = await open();
  c.tx({ t: 'quick', id: id('c'), name: 'C128' });
  await c.rx('queued');
  check(!c.has('error'), 'сборка 1.28 без номера в сообщении допущена в быстрый бой (номер из db.act)');
  c.tx({ t: 'cancel' });
  // то же по событию ev в этом же соединении, даже если в статистике игрока ещё нет
  const e = await open();
  e.tx({ t: 'ev', id: id('e'), ver: MIN, plat: 'Android', list: [{ k: 'open' }] });
  await e.rx('evAck');
  e.tx({ t: 'quick', id: id('e'), name: 'E128' });
  await e.rx('queued');
  check(!e.has('error'), 'номер сборки из события ev действует для всего соединения');
  e.tx({ t: 'cancel' });

  // --- 4. Комната по коду: старая сборка не создаёт и не входит; неизвестная сборка считается старой
  d.q.length = 0;
  d.tx({ t: 'create', id: id('d'), name: 'OldD' });
  check(isUpdate(await d.rx('error')), 'старая сборка не может создать комнату');
  const g = await open();                                   // без номера и без статистики: веб-версия, сохранённая файлом
  g.tx({ t: 'create', name: 'Guest' });
  check(isUpdate(await g.rx('error')), 'игра без номера сборки не может создать комнату');
  a.tx({ t: 'create', id: id('a'), name: 'NewA', ver: MIN });
  const code = (await a.rx('created')).code;
  d.tx({ t: 'join', code, id: id('d'), name: 'OldD' });
  check(isUpdate(await d.rx('error')), 'старая сборка не может войти в комнату новой');
  g.tx({ t: 'join', code, name: 'Guest' });
  check(isUpdate(await g.rx('error')), 'игра без номера сборки не может войти в комнату');
  await sleep(300);
  check(!a.has('start'), 'хозяин комнаты всё ещё ждёт соперника');
  const w = await open();                                   // веб-версия с сервера: гость без профиля, номер шлёт
  w.tx({ t: 'join', code, name: 'WebGuest', ver: WEB });
  const s2 = await a.rx('start');
  await w.rx('start');
  check(s2.opponent === 'WebGuest' && s2.ranked === false, 'веб-версия с номером сборки вошла в комнату приложения (бой без рейтинга)');
  a.tx({ t: 'leave' }); w.close();

  // --- 5. Вызов дня: в таблицу попадают только результаты по нынешним правилам
  d.q.length = 0;
  d.tx({ t: 'daily', id: id('d'), name: 'OldD', score: 9000 });
  check(isUpdate(await d.rx('error')), 'результат вызова дня от старой сборки не принят');
  c.tx({ t: 'daily', id: id('c'), name: 'C128', score: 1500 });
  let t = await c.rx('dailyTop');
  check(t.total === 1 && t.top[0].score === 1500, `результат сборки 1.28 принят, в таблице дня ${t.total} игрок`);

  // --- 6. Остальное у старой сборки работает: профиль и подсказка об обновлении приходят
  d.tx({ t: 'hello', id: id('d'), name: 'OldD' });
  const pr = await d.rx('profile');
  check(pr.rating > 0 && pr.latest !== undefined, `старая сборка получает профиль (рейтинг ${pr.rating}) и номер последней версии`);

  // --- 7. Вызов друга: друга со старой сборкой вызвать нельзя
  a.tx({ t: 'hello', id: id('a'), name: 'NewA', ver: MIN });
  await a.rx('profile');
  a.tx({ t: 'friendAdd', id: id('a'), name: 'OldD' });
  const fr = await a.rx('friends');
  a.tx({ t: 'invite', name: 'OldD', ver: MIN });
  const no = await a.rx('inviteNo');
  check(fr.list.length === 1 && no.why === 'busy' && !d.has('invited'), 'друг со старой сборкой вызов не получает, пригласившему — отказ');
  for (const x of [a, b, c, d, e, g]) x.close();
})().catch(e => { console.log('FAIL ' + e.message); fails++; }).finally(() => {
  srv.kill();
  try { fs.unlinkSync(DATA); } catch (e) { /* уже удалён */ }
  console.log(fails ? `ОШИБОК: ${fails}` : 'ВСЁ ХОРОШО');
  process.exit(fails ? 1 : 0);
});
