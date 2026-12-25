// Друзья: добавление по нику, кто в сети, вызов на бой, отказ, боты в друзьях
// Запуск:  node tools/friends_test.js
const path = require('path'), fs = require('fs'), os = require('os');
const { spawn } = require('child_process');
const root = path.join(__dirname, '..');
const WS = require(path.join(root, 'server', 'node_modules', 'ws'));
// Номер сборки, который игра шлёт серверу: в бои и вызов дня сервер пускает только сборки не старее MIN_BUILD
const VER = Number(/const BUILD := (\d+)/.exec(fs.readFileSync(path.join(__dirname, '..', 'scripts', 'data.gd'), 'utf8'))[1]);
const PORT = 8697, DATA = path.join(os.tmpdir(), 'bb-friends.json');
fs.writeFileSync(DATA, '{"players":{},"daily":{}}');
const srv = spawn(process.execPath, [path.join(root, 'server', 'server.js')], { env: { ...process.env, PORT, HOST: '127.0.0.1', DATA_FILE: DATA, DURATION_MS: '1200' }, stdio: 'ignore' });
let fails = 0;
const check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if (!ok) fails++; };
const sleep = ms => new Promise(r => setTimeout(r, ms));
const id = c => c.repeat(32);
const open = ip => new Promise(res => { const w = new WS(`ws://127.0.0.1:${PORT}/ws`, { headers: { 'X-Forwarded-For': ip } });
  w.q = []; w.on('message', m => w.q.push(JSON.parse(m))); w.on('open', () => res(w)); w.tx = m => w.send(JSON.stringify({ ver: VER, ...m }));
  w.rx = (t, ms = 6000) => new Promise((r, j) => { const t0 = Date.now(); const i = setInterval(() => { const k = w.q.findIndex(m => m.t === t);
    if (k >= 0) { clearInterval(i); r(w.q.splice(k, 1)[0]); } else if (Date.now() - t0 > ms) { clearInterval(i); j(new Error('нет ответа ' + t)); } }, 15); }); });
setTimeout(async () => {
  const a = await open('10.6.0.1'), b = await open('10.6.0.2');
  a.tx({ t: 'hello', id: id('a'), name: 'Anna' }); await a.rx('profile');
  b.tx({ t: 'hello', id: id('b'), name: 'Boris' }); await b.rx('profile');
  a.tx({ t: 'friends', id: id('a') });
  let f = await a.rx('friends');
  check(f.list.length === 0 && f.me.name === 'Anna', 'сначала друзей нет');
  a.tx({ t: 'friendAdd', id: id('a'), name: 'nobody_here' }); f = await a.rx('friends');
  check(f.err === 'notFound', 'несуществующий ник — «игрока нет»');
  a.tx({ t: 'friendAdd', id: id('a'), name: 'anna' }); f = await a.rx('friends');
  check(f.err === 'self', 'себя добавить нельзя');
  a.tx({ t: 'friendAdd', id: id('a'), name: 'boris' }); f = await a.rx('friends');
  check(!f.err && f.list.length === 1 && f.list[0].name === 'Boris' && f.list[0].online === true, 'друг добавлен по нику без учёта регистра и виден «в сети»');
  a.tx({ t: 'friendAdd', id: id('a'), name: 'Boris' }); f = await a.rx('friends');
  check(f.err === 'already' && f.list.length === 1, 'повторно не добавляется');
  a.tx({ t: 'friendAdd', id: id('a'), name: 'NightOwl' }); f = await a.rx('friends');
  check(!f.err && f.list.length === 2 && f.list.some(e => e.name === 'NightOwl' && e.rating >= 950), 'бот из таблицы добавляется как обычный игрок');
  // Вызов на бой: друг получает приглашение, принимает — бой без рейтинга
  a.tx({ t: 'invite', name: 'Boris' });
  const cr = await a.rx('created'), inv = await b.rx('invited');
  check(cr.invite === 'Boris' && inv.from === 'Anna' && inv.code === cr.code, 'друг получил вызов от Anna');
  b.tx({ t: 'join', code: inv.code, name: 'Boris', id: id('b') });
  const sa = await a.rx('start'), sb = await b.rx('start');
  check(sa.opponent === 'Boris' && sb.opponent === 'Anna' && sa.ranked === false, 'бой начался, без рейтинга');
  a.tx({ t: 'friends', id: id('a') });   // во время боя друг помечен «в бою»
  const ea = await a.rx('end'); await b.rx('end');
  check(ea.delta === undefined, 'рейтинг после боя с другом не меняется');
  a.tx({ t: 'leave' }); b.tx({ t: 'leave' });
  await sleep(2700);
  // Отказ
  a.tx({ t: 'invite', name: 'Boris' });
  await a.rx('created'); const inv2 = await b.rx('invited');
  b.tx({ t: 'inviteNo', code: inv2.code, why: 'declined' });
  check((await a.rx('inviteNo')).why === 'declined', 'отказ доходит до пригласившего');
  await sleep(2700);
  // Друг не в сети
  b.close(); await sleep(300);
  a.tx({ t: 'invite', name: 'Boris' });
  check((await a.rx('inviteNo')).why === 'offline', 'друга не в сети вызвать нельзя');
  a.tx({ t: 'friends', id: id('a') }); a.q = a.q.filter(m => m.t !== 'friends'); a.tx({ t: 'friends', id: id('a') });
  f = await a.rx('friends');
  check(f.list.find(e => e.name === 'Boris').online === false, 'в списке он теперь «не в сети»');
  await sleep(2700);
  // Бот: либо не в сети, либо отвечает на вызов (соглашается или отказывается)
  a.q = [];
  a.tx({ t: 'invite', name: 'NightOwl' });
  await sleep(5200);
  const types = a.q.map(m => m.t + (m.why ? ':' + m.why : ''));
  const okBot = types.includes('inviteNo:offline') || (types.includes('created') && (types.includes('start') || types.includes('inviteNo:declined')));
  check(okBot, `вызов бота: ${types.join(', ')}`);
  a.tx({ t: 'friendDel', id: id('a'), name: 'NightOwl' }); a.q = a.q.filter(m => m.t !== 'friends');
  a.tx({ t: 'friends', id: id('a') });
  f = await a.rx('friends');
  check(!f.list.some(e => e.name === 'NightOwl'), 'друга можно убрать');
  console.log(fails ? 'ЕСТЬ ОШИБКИ' : 'ВСЁ ХОРОШО');
  srv.kill(); process.exit(fails ? 1 : 0);
}, 1200);
setTimeout(() => { console.log('FAIL: время вышло'); srv.kill(); process.exit(1); }, 60000);
