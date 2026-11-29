// Таблица рейтинга: сто лучших, боты уступают места игрокам, кэш, место игрока
const path = require('path'), fs = require('fs'), os = require('os');
const { spawn } = require('child_process');
const root = path.join(__dirname, "..");
const WS = require(path.join(root, 'server', 'node_modules', 'ws'));
const PORT = 8696, DATA = path.join(os.tmpdir(), 'bb-ladder.json');
const d = new Date();
const cur = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() - (d.getUTCDay() + 6) % 7)).toISOString().slice(0, 10);
const id = n => n.toString(16).padStart(32, '0');
const players = {};
// 30 игроков сыграли в этом сезоне (рейтинг 1002…1060 и один лидер 1500), один — только в прошлом
for (let k = 1; k <= 30; k++) players[id(k)] = { id: id(k), name: 'P' + k, rating: k === 30 ? 1500 : 1000 + k * 2, games: 5, wins: 2, season: cur, seasonGames: 3 };
players[id(99)] = { id: id(99), name: 'Old', rating: 1900, games: 9, wins: 9, season: '2020-01-06', seasonGames: 4 };
fs.writeFileSync(DATA, JSON.stringify({ players, daily: {} }));
const srv = spawn(process.execPath, [path.join(root, 'server', 'server.js')], { env: { ...process.env, PORT, HOST: '127.0.0.1', DATA_FILE: DATA, LADDER_TTL_MS: '1500' }, stdio: 'ignore' });
let fails = 0;
const check = (ok, what) => { console.log((ok ? 'ok   ' : 'FAIL ') + what); if (!ok) fails++; };
const ask = (msg, want) => new Promise((r, j) => { const w = new WS(`ws://127.0.0.1:${PORT}/ws`, { headers: { 'X-Forwarded-For': '10.5.5.5' } });
  w.on('open', () => w.send(JSON.stringify(msg))); w.on('message', m => { const o = JSON.parse(m); if (o.t === want) { r(o); w.close(); } }); setTimeout(() => j(new Error('нет ответа ' + want)), 4000); });
setTimeout(async () => {
  const t1 = await ask({ t: 'top', id: id(30) }, 'topList');
  check(t1.top.length === 100 && t1.total > 100 && t1.total <= 130, `в таблице 100 строк из ${t1.total} участников: игроки и боты наравне`);
  check(t1.top.every((e, i) => i === 0 || t1.top[i - 1].rating >= e.rating), 'строки отсортированы по рейтингу');
  check(t1.top[0].name === 'P30' && t1.top[0].you === true && t1.rank === 1, `лидер — настоящий игрок, его место ${t1.rank}`);
  check(!t1.top.some(e => e.name === 'Old'), 'игрок, не игравший в этом сезоне, в таблицу не попал');
  const names = new Set(t1.top.map(e => e.name));
  check(names.size === 100 && t1.top.every(e => e.name), `все имена в таблице разные (${names.size})`);
  const tails = t1.top.filter(e => !/^P[0-9]+$/.test(e.name)).map(e => (e.name.match(/[0-9]+$/) || [''])[0]).filter(x => x);   // без тестовых игроков P1…P30
  check(new Set(tails).size === tails.length, `ни у каких двух имён нет одинаковых цифр в конце (с цифрами ${tails.length})`);
  const botRows = t1.top.filter(e => e.av && !/^P[0-9]+$/.test(e.name));
  check(botRows.length >= 60 && new Set(botRows.map(e => e.rating)).size >= 12, `у ботов разные рейтинги от сыгранных боёв (ботов в сотне ${botRows.length}, разных рейтингов ${new Set(botRows.map(e => e.rating)).size})`);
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
  console.log(fails ? 'ЕСТЬ ОШИБКИ' : 'ВСЁ ХОРОШО');
  srv.kill(); process.exit(fails ? 1 : 0);
}, 1200);
