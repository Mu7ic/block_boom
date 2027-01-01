// Таблица рейтинга: сто лучших, боты уступают места игрокам, кэш, место игрока
const path = require('path'), fs = require('fs'), os = require('os');
const { spawn } = require('child_process');
const root = path.join(__dirname, "..");
const WS = require(path.join(root, 'server', 'node_modules', 'ws'));
// Номер сборки, который игра шлёт серверу: в бои и вызов дня сервер пускает только сборки не старее MIN_BUILD
const VER = Number(/const BUILD := (\d+)/.exec(fs.readFileSync(path.join(__dirname, '..', 'scripts', 'data.gd'), 'utf8'))[1]);
const PORT = 8696, DATA = path.join(os.tmpdir(), 'bb-ladder.json');
const d = new Date();
const cur = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() - (d.getUTCDay() + 6) % 7)).toISOString().slice(0, 10);
const id = n => n.toString(16).padStart(32, '0');
const players = {};
// 30 игроков сыграли в этом сезоне (рейтинг 1002…1060 и один лидер 1500), один — только в прошлом
for (let k = 1; k <= 30; k++) players[id(k)] = { id: id(k), name: 'P' + k, rating: k === 30 ? 1500 : 1000 + k * 2, games: 5, wins: 2, season: cur, seasonGames: 3 };
// опытный игрок, опустившийся ниже стартового рейтинга, и опытный игрок выше него
players[id(70)] = { id: id(70), name: 'Low', rating: 960, games: 80, wins: 30, season: cur, seasonGames: 12, avg: 20000 };
players[id(71)] = { id: id(71), name: 'Fine', rating: 1040, games: 80, wins: 45, season: cur, seasonGames: 12, avg: 20000 };
// игрок на самом полу рейтинга
players[id(72)] = { id: id(72), name: 'Floor', rating: 954, games: 80, wins: 20, season: cur, seasonGames: 12, avg: 20000 };
// два старых профиля с одинаковым ником и профиль без ника — сервер должен развести их при запуске
players[id(80)] = { id: id(80), name: 'Twin', rating: 1000, games: 9, wins: 1, season: cur, seasonGames: 0 };
players[id(81)] = { id: id(81), name: 'twin', rating: 1000, games: 2, wins: 1, season: cur, seasonGames: 0 };
players[id(82)] = { id: id(82), name: 'Игрок', rating: 1000, games: 1, wins: 0, season: cur, seasonGames: 0 };
players[id(99)] = { id: id(99), name: 'Old', rating: 1900, games: 9, wins: 9, season: '2020-01-06', seasonGames: 4 };
fs.writeFileSync(DATA, JSON.stringify({ players, daily: {}, scoreRules: 3 }));   // средний счёт уже по новым правилам
const srv = spawn(process.execPath, [path.join(root, 'server', 'server.js')], { env: { ...process.env, PORT, HOST: '127.0.0.1', DATA_FILE: DATA, LADDER_TTL_MS: '1500', BB_DEBUG: '1', BOT_AFTER_MS: '4000', BOT_TICK_MS: '20000' }, stdio: 'ignore' });
let fails = 0;
const check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if (!ok) fails++; };
const ask = (msg, want) => new Promise((r, j) => { const w = new WS(`ws://127.0.0.1:${PORT}/ws`, { headers: { 'X-Forwarded-For': '10.5.5.5' } });
  w.on('open', () => w.send(JSON.stringify({ ver: VER, ...msg }))); w.on('message', m => { const o = JSON.parse(m); if (o.t === want) { r(o); w.close(); } }); setTimeout(() => j(new Error('нет ответа ' + want)), 7000); });
setTimeout(async () => {
  const t1 = await ask({ t: 'top', id: id(30) }, 'topList');
  check(t1.top.length === 100 && t1.total >= 130 && t1.total <= 140, `в таблице 100 строк из ${t1.total} участников: игроки и боты наравне`);
  check(t1.top.every((e, i) => i === 0 || t1.top[i - 1].rating >= e.rating), 'строки отсортированы по рейтингу');
  check(t1.top[0].name === 'P30' && t1.top[0].you === true && t1.rank === 1, `лидер — настоящий игрок, его место ${t1.rank}`);
  check(!t1.top.some(e => e.name === 'Old'), 'игрок, не игравший в этом сезоне, в таблицу не попал');
  const names = new Set(t1.top.map(e => e.name));
  check(names.size === 100 && t1.top.every(e => e.name), `все имена в таблице разные (${names.size})`);
  const tails = t1.top.filter(e => !/^P[0-9]+$/.test(e.name)).map(e => (e.name.match(/[0-9]+$/) || [''])[0]).filter(x => x);   // без тестовых игроков P1…P30
  check(new Set(tails).size === tails.length, `ни у каких двух имён нет одинаковых цифр в конце (с цифрами ${tails.length})`);
  // Карточка игрока, своя строка, сезон и вкладки «Моя лига» / «Друзья»
  check(t1.top.every(e => e.w >= 0 && e.l >= 0 && e.pk >= e.rating), 'у каждой строки есть победы, поражения и лучший рейтинг');
  check(t1.top[0].w === 2 && t1.top[0].l === 3 && t1.top[0].pk === 1500, `карточка игрока: победы ${t1.top[0].w}, поражения ${t1.top[0].l}, максимум ${t1.top[0].pk}`);
  check(t1.scope === 'all' && t1.me && t1.me.you === true && t1.me.rating === 1500 && t1.me.world === 1, 'своя строка приходит отдельно — её видно и вне сотни');
  check(t1.season && t1.season.left > 0 && t1.season.left <= 7 * 86400 && t1.league === 4, `сезон: осталось ${t1.season && t1.season.left} с, лига игрока ${t1.league}`);
  const lgTop = await ask({ t: 'top', id: id(30), scope: 'league' }, 'topList');
  check(lgTop.scope === 'league' && lgTop.top.length >= 1 && lgTop.top.every(e => e.rating >= 1350) && lgTop.rank === 1 && lgTop.total === lgTop.top.length, `моя лига (Алмаз): ${lgTop.top.length} участников, место ${lgTop.rank}`);
  const lgLow = await ask({ t: 'top', id: id(5), scope: 'league' }, 'topList');
  check(lgLow.league === 0 && lgLow.top.every(e => e.rating < 1100) && lgLow.rank >= 1 && lgLow.total < t1.total && (lgLow.rank > 100 || lgLow.top[lgLow.rank - 1].you === true), `моя лига (Бронза): место ${lgLow.rank} из ${lgLow.total}`);
  await ask({ t: 'friendAdd', id: id(5), name: 'P7' }, 'friends');
  const frTop = await ask({ t: 'top', id: id(5), scope: 'friends' }, 'topList');
  check(frTop.scope === 'friends' && frTop.top.map(e => e.name).join() === 'P7,P5' && frTop.rank === 2 && frTop.total === 2 && frTop.top[1].you === true, `друзья: ${frTop.top.map(e => e.name).join()}, место ${frTop.rank} из ${frTop.total}`);
  await ask({ t: 'friendDel', id: id(5), name: 'P7' }, 'friends');
  const noob = await ask({ t: 'top', id: id(80), scope: 'league' }, 'topList');
  check(noob.rank === 0 && noob.league === 0 && noob.me && noob.me.rating === 1000, 'не игравший в сезоне: места нет, лига — Бронза, своя строка есть');
  const botRows = t1.top.filter(e => e.av && !/^P[0-9]+$/.test(e.name));
  const young = Date.now() - Date.parse(cur + 'T00:00:00Z') < 48 * 3600000;   // в первые два дня сезона боты сыграли ещё мало боёв
  check(botRows.length >= 60 && (young || new Set(botRows.map(e => e.rating)).size >= 8), `у ботов разные рейтинги от сыгранных боёв (ботов в сотне ${botRows.length}, разных рейтингов ${new Set(botRows.map(e => e.rating)).size})`);
  const t2 = await ask({ t: 'top', id: id(5) }, 'topList');
  check(t2.at === t1.at, 'второй запрос сразу — тот же готовый список, без пересчёта');
  const mine = t2.top.findIndex(e => e.you) + 1;
  check(mine > 0 && t2.rank === mine, `место игрока P5 совпадает со строкой в списке (${t2.rank})`);
  const pr = await ask({ t: 'hello', id: id(5), name: 'P5' }, 'profile');
  check(pr.rank === t2.rank && pr.total === t2.total, `то же место приходит в профиле для страницы онлайн-боя (${pr.rank} из ${pr.total})`);
  const nw = await ask({ t: 'hello', id: id(500), name: 'New' }, 'profile');
  check(nw.rank === 0, 'у игрока без боёв в сезоне места нет');
  await new Promise(r => setTimeout(r, 1700));
  const t3 = await ask({ t: 'top', id: id(5) }, 'topList');
  check(t3.at > t1.at, 'после истечения срока таблица пересчитана');
  // Ниже 1000 — слабый бот сразу, без десяти секунд поиска; выше — обычный бот после ожидания
  const t0 = Date.now();
  const low = await ask({ t: 'quick', id: id(70), name: 'Low', sim: 1 }, 'start');
  const waited = Date.now() - t0;
  check(low.sim && low.sim.pity === true && waited < 3200 && low.sim.target <= 20000 * 0.55,
    `рейтинг 960: слабый бот через ${(waited / 1000).toFixed(1)} с, его итог ${low.sim && low.sim.target} при среднем счёте игрока 20000`);
  const t1q = Date.now();
  const fine = await ask({ t: 'quick', id: id(71), name: 'Fine', sim: 1 }, 'start').catch(() => null);
  check(fine && fine.sim && fine.sim.pity === false && Date.now() - t1q >= 3500, `рейтинг 1040: обычный бот после ожидания ${((Date.now() - t1q) / 1000).toFixed(1)} с`);
  // Пол рейтинга 950: два поражения подряд с 954 — сначала до 950, дальше ни на очко
  const floorRun = () => new Promise((r, j) => { const w = new WS(`ws://127.0.0.1:${PORT}/ws`, { headers: { 'X-Forwarded-For': '10.5.5.9' } });
    const seen = []; let step = 0;
    const hello = () => w.send(JSON.stringify({ t: 'hello', id: id(72), name: 'Floor', ver: VER }));
    w.on('open', () => w.send(JSON.stringify({ t: 'quick', id: id(72), name: 'Floor', sim: 1, ver: VER })));
    w.on('message', m => { const o = JSON.parse(m);
      if (o.t === 'start') setTimeout(() => { w.send(JSON.stringify({ t: 'leave' })); hello(); }, 300);   // выход из боя — поражение
      if (o.t === 'profile') { seen.push(o.rating); if (++step < 2) w.send(JSON.stringify({ t: 'quick', id: id(72), name: 'Floor', sim: 1, ver: VER })); else { r(seen); w.close(); } } });
    setTimeout(() => j(new Error('нет ответа')), 12000); });
  const fr = await floorRun();
  check(fr[0] === 950 && fr[1] === 950, `пол рейтинга: 954 → ${fr[0]} → ${fr[1]}`);
  const tf = await ask({ t: 'top', id: id(72) }, 'topList');
  // Ники уникальны
  const hello = (n, name) => ask(name === undefined ? { t: 'hello', id: id(n) } : { t: 'hello', id: id(n), name }, 'profile');
  const a80 = await hello(80), a81 = await hello(81), a82 = await hello(82);
  check(a80.name === 'Twin' && a81.name !== 'Twin' && a81.name.toLowerCase() !== 'twin', `старый повтор разведён: больше игравший остался «${a80.name}», второй стал «${a81.name}»`);
  check(/^Player[0-9]+$/.test(a82.name), `профиль без ника получил свой: «${a82.name}»`);
  const n1 = await hello(600, 'Zvezda');
  check(n1.name === 'Zvezda' && !n1.nameTaken, 'свободный ник выдан');
  const n2 = await hello(601, 'zVEZDA');
  check(n2.nameTaken === 'zVEZDA' && n2.name.toLowerCase() !== 'zvezda' && n2.name.toLowerCase().startsWith('zvezda'), `тот же ник в другом регистре занят: выдан «${n2.name}»`);
  const n3 = await hello(602, 'NightOwl');
  check(n3.nameTaken === 'NightOwl' && n3.name !== 'NightOwl', `ник бота занят: выдан «${n3.name}»`);
  const n4 = await hello(600, 'Zvezda');
  check(n4.name === 'Zvezda' && !n4.nameTaken, 'свой ник при повторном входе остаётся');
  const q1 = await ask({ t: 'name', id: id(601), name: 'Zvezda' }, 'nameRes');
  const q2 = await ask({ t: 'name', id: id(600), name: 'Zvezda' }, 'nameRes');
  const q3 = await ask({ t: 'name', id: id(601), name: 'Kometa' }, 'nameRes');
  check(q1.ok === false && !!q1.suggest && q2.ok === true && q3.ok === true, `проверка ника: чужой занят (предложен «${q1.suggest}»), свой и свободный — нет`);
  await hello(600, 'Kometa2');
  const n5 = await hello(601, 'Zvezda');
  check(n5.name === 'Zvezda' && !n5.nameTaken, 'после смены ника старый освобождается');
  // Выданный сервером ник не должен меняться: ни при входе без ника, ни когда игра присылает его же
  const g1 = await hello(700, '');
  const g2 = await hello(700, '');
  const g3 = await hello(700, g1.name);
  const g4 = await ask({ t: 'quick', id: id(700), name: g1.name, sim: 1 }, 'start').then(() => hello(700, 'Player')).catch(() => hello(700, 'Player'));
  check(/^Player[0-9]+$/.test(g1.name) && g2.name === g1.name && g3.name === g1.name && g4.name === g1.name, `выданный ник «${g1.name}» остаётся при повторных входах`);
  const tn = await ask({ t: 'top', id: id(600) }, 'topList');
  check(new Set(tn.top.map(e => e.name.toLowerCase())).size === tn.top.length, 'в таблице нет двух одинаковых ников');
  console.log(fails ? 'ЕСТЬ ОШИБКИ' : 'ВСЁ ХОРОШО');
  srv.kill(); process.exit(fails ? 1 : 0);
}, 1200);
