// Ограничения по сети: много людей на одном адресе (мобильный оператор) не должны получать отказ,
// а поток с одной машины — должен. Адрес игрока берётся из X-Forwarded-For только от своего прокси.
// Запуск:  node tools/net_test.js
const path = require('path'), fs = require('fs'), os = require('os');
const { spawn } = require('child_process');
const root = path.join(__dirname, '..');
const WS = require(path.join(root, 'server', 'node_modules', 'ws'));
const VER = Number(/const BUILD := (\d+)/.exec(fs.readFileSync(path.join(root, 'scripts', 'data.gd'), 'utf8'))[1]);
const src = fs.readFileSync(path.join(root, 'server', 'server.js'), 'utf8');
const num = k => Number(new RegExp(`const ${k} = (?:Number\\(process\\.env\\.${k}\\) \\|\\| )?(\\d+)`).exec(src)[1]);
const MAX_CONN = num('MAX_CONN_PER_IP'), PER_CONN = num('MAX_NEW_IDS_PER_CONN'), SHARED_IDS = num('SHARED_NET_IDS');

const sleep = ms => new Promise(r => setTimeout(r, ms));
let fails = 0, idN = 0;
const check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if (!ok) fails++; };
const newId = () => (++idN).toString(16).padStart(4, '0').repeat(8);
function server(port, env = {}) {
  const data = path.join(os.tmpdir(), `bb-net-${port}.json`);
  fs.writeFileSync(data, '{"players":{},"daily":{}}');
  const s = { port, log: '' };
  s.proc = spawn(process.execPath, [path.join(root, 'server', 'server.js')], {
    env: { ...process.env, PORT: port, HOST: '127.0.0.1', DATA_FILE: data, DURATION_MS: '1000', BOT_AFTER_MS: '600000', LADDER_BOTS: '0', LIMITS_LOG_MS: '400', ...env }, stdio: ['ignore', 'pipe', 'inherit'] });
  s.proc.stdout.on('data', d => { s.log += d; });
  s.stop = () => { s.proc.kill(); try { fs.unlinkSync(data); } catch (e) { /* уже удалён */ } };
  s.open = (xff, host = '127.0.0.1') => new Promise((res, rej) => {
    const w = new WS(`ws://${host}:${port}/ws`, xff ? { headers: { 'X-Forwarded-For': xff } } : {});
    w.q = [];
    w.on('message', m => w.q.push(JSON.parse(m)));
    w.on('open', () => res(w));
    w.on('error', rej);
    w.tx = m => w.send(JSON.stringify({ ver: VER, ...m }));
    w.rx = (t, ms = 8000) => new Promise((r, j) => {
      const t0 = Date.now();
      const i = setInterval(() => {
        const k = w.q.findIndex(m => m.t === t || (t !== 'error' && m.t === 'error'));
        if (k >= 0) { clearInterval(i); r(w.q.splice(k, 1)[0]); }
        else if (Date.now() - t0 > ms) { clearInterval(i); j(new Error('нет ответа ' + t)); }
      }, 10);
    });
    w.refused = async () => { await sleep(150); return w.q.some(m => m.t === 'error' && /много подключений/.test(m.msg)); };
  });
  return s;
}

(async () => {
  const timer = setTimeout(() => { console.log('FAIL: время вышло'); process.exit(1); }, 150000);
  const PORT = 9500 + Math.floor(Math.random() * 100);

  // --- 1. Тридцать игроков с одного адреса мобильного оператора
  const A = server(PORT);
  await sleep(1200);
  const ADDR = '85.9.128.7';
  const pl = [];
  let refused = 0, noProfile = 0;
  for (let k = 0; k < 30; k++) {
    const w = await A.open(ADDR);
    if (await w.refused()) refused++;
    pl.push({ w, id: newId(), name: 'Mob' + k });
  }
  check(refused === 0, `30 соединений с одного адреса: отказов ${refused}`);
  // Четыре круга боёв; каждый раз у игрока новый соперник с того же адреса
  let fights = 0, unranked = 0;
  const why = {};
  for (let round = 0; round < 4; round++) {
    const starts = [];
    for (let i = 0; i < 15; i++) {
      const a = pl[i], b = pl[15 + (i + round) % 15];
      a.w.tx({ t: 'quick', id: a.id, name: a.name }); b.w.tx({ t: 'quick', id: b.id, name: b.name });
      const sa = await a.w.rx('start'), sb = await b.w.rx('start');
      if (sa.t === 'error' || sb.t === 'error') { noProfile++; continue; }
      fights++;
      if (!sa.ranked) { unranked++; why[sa.why] = (why[sa.why] || 0) + 1; }
      starts.push([a, b]);
    }
    await Promise.all(starts.flatMap(([a, b]) => [a.w.rx('end'), b.w.rx('end')]));
  }
  check(noProfile === 0, `30 новых профилей с одного адреса за день: отказов ${noProfile}`);
  check(fights === 60 && unranked === 0, `60 быстрых боёв между игроками одного адреса (по 4 у каждого): без рейтинга ${unranked} ${JSON.stringify(why)}`);
  // Пара всё равно ограничена: четвёртый бой за день с тем же соперником — без рейтинга
  const [a, b] = pl;
  let last = null;
  for (let k = 0; k < 4; k++) {
    a.w.q.length = 0; b.w.q.length = 0;
    a.w.tx({ t: 'quick', id: a.id, name: a.name }); b.w.tx({ t: 'quick', id: b.id, name: b.name });
    last = await a.w.rx('start'); await b.w.rx('start');
    await a.w.rx('end'); await b.w.rx('end');
  }
  check(last.ranked === false && last.why === 'pairLimit', 'на общем адресе от договорных боёв защищает предел на пару: 4-й бой пары без рейтинга');
  for (const p of pl) p.w.terminate();
  await sleep(300);

  // --- 2. Поток с одной машины по-прежнему останавливается
  const flood = [];
  for (let k = 0; k < MAX_CONN; k++) flood.push(A.open('85.9.128.8'));
  const opened = await Promise.all(flood);
  const extra = await A.open('85.9.128.8');
  check(await extra.refused(), `${MAX_CONN + 1}-е соединение с одного адреса получает отказ`);
  const other = await A.open('85.9.128.9');
  check(!(await other.refused()), 'другому адресу это не мешает');
  for (const w of opened) w.terminate();
  // Одно соединение не может наделать много профилей
  let made = 0;
  for (let k = 0; k < PER_CONN + 2; k++) { other.tx({ t: 'hello', id: newId(), name: 'Fake' + k }); if ((await other.rx('profile')).t === 'profile') made++; }
  check(made === PER_CONN, `с одного соединения создаётся не больше ${PER_CONN} профилей (создано ${made})`);

  // --- 3. Журнал: сколько раз сработал каждый предел, без адресов
  await sleep(900);
  const lines = A.log.split('\n').filter(l => /пределы за/.test(l));
  const line = lines[lines.length - 1] || '';
  console.log('     ' + line.trim());
  check(/соединений с адреса — 1\b/.test(line) && /новых профилей с соединения — 2\b/.test(line) && /боёв пары \(без рейтинга\) — 1\b/.test(line), 'в журнале есть счётчики сработавших пределов за день');
  check(!/\d+\.\d+\.\d+\.\d+/.test(lines.join('\n')) && !/[0-9a-f]{16}/.test(lines.join('\n')), 'в журнале пределов нет адресов и id игроков');
  A.stop();

  // --- 4. Домашняя сеть (мало игроков на адресе): четвёртый бой за день с соперником из своей сети — без рейтинга
  const B = server(PORT + 1, { MAX_CONN_PER_IP: '2' });
  await sleep(1200);
  const home = { w: await B.open('91.200.1.1'), id: newId() };
  let s4 = null;
  for (let k = 0; k < 4; k++) {
    const kin = { w: await B.open('91.200.1.1'), id: newId() };
    home.w.q.length = 0;
    home.w.tx({ t: 'quick', id: home.id, name: 'Home' }); kin.w.tx({ t: 'quick', id: kin.id, name: 'Kin' + k });
    s4 = await home.w.rx('start'); await kin.w.rx('start');
    await home.w.rx('end');
    kin.w.terminate();
    await sleep(100);
  }
  check(5 < SHARED_IDS && s4.ranked === false && s4.why === 'sameNet', 'домашняя сеть: 4-й бой за день с соперником из своей сети — без рейтинга, как раньше');
  home.w.terminate();
  await sleep(200);

  // --- 5. Адрес игрока и X-Forwarded-For (на сервере B предел — 2 соединения с адреса)
  // Через прокси (соединение с этой машины): адрес — тот, что дописал прокси, последний в списке
  const p1 = await B.open('1.1.1.1, 77.7.7.7'), p2 = await B.open('2.2.2.2, 77.7.7.7'), p3 = await B.open('3.3.3.3, 77.7.7.7');
  check(!(await p1.refused()) && !(await p2.refused()) && await p3.refused(), 'за прокси: поддельные адреса в начале X-Forwarded-For не помогают обойти предел');
  const q1 = await B.open('77.7.7.8'), q2 = await B.open('77.7.7.9');
  check(!(await q1.refused()) && !(await q2.refused()), 'за прокси: разные игроки считаются по своим адресам');
  B.stop();
  // Сама функция: кто подключился к серверу напрямую, заголовком адрес не подменит
  const fn = new Function('net', 'process', src.slice(src.indexOf('const XFF_HOPS'), src.indexOf("wss.on('connection'")) + '; return clientIp;');
  const ip = (remote, xff, hops) => fn(require('net'), { env: hops ? { XFF_HOPS: hops } : {} })({ socket: { remoteAddress: remote }, headers: xff === undefined ? {} : { 'x-forwarded-for': xff } });
  check(ip('203.0.113.5', '1.2.3.4') === '203.0.113.5' && ip('::ffff:203.0.113.5', '1.2.3.4') === '203.0.113.5', 'прямое соединение из интернета: X-Forwarded-For не учитывается');
  check(ip('127.0.0.1', '85.9.128.7') === '85.9.128.7' && ip('::1', '85.9.128.7') === '85.9.128.7' && ip('::ffff:172.18.0.3', '85.9.128.7') === '85.9.128.7', 'Caddy на этой машине или в Docker: адрес игрока из X-Forwarded-For');
  check(ip('127.0.0.1', undefined) === '127.0.0.1' && ip('127.0.0.1', 'мусор, <script>') === '127.0.0.1', 'нет заголовка или в нём мусор: берётся адрес соединения');
  check(ip('127.0.0.1', '6.6.6.6, 85.9.128.7, 104.16.0.1', '2') === '85.9.128.7', 'ещё один прокси перед Caddy (XFF_HOPS=2): адрес игрока — второй с конца');

  clearTimeout(timer);
  console.log(fails ? `ОШИБОК: ${fails}` : 'ВСЁ ХОРОШО: ограничения по сети');
  process.exit(fails ? 1 : 0);
})().catch(e => { console.log('FAIL ' + e.message); process.exit(1); });
