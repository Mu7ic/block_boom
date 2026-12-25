// Настоящий бой: игра (Godot) против локального сервера. Сверяет счёт игры со счётом сервера.
// Запуск:  node tools/online_e2e.js "путь/к/Godot_console.exe"        — бой с живым соперником
//          node tools/online_e2e.js "путь/к/Godot_console.exe" bot    — соперника нет, сервер даёт бота
const path = require('path');
const os = require('os');
const fs = require('fs');
const { spawn } = require('child_process');
const WS = require(path.join(__dirname, '..', 'server', 'node_modules', 'ws'));

// Номер сборки, который игра шлёт серверу: в бои и вызов дня сервер пускает только сборки не старее MIN_BUILD
const VER = Number(/const BUILD := (\d+)/.exec(fs.readFileSync(path.join(__dirname, '..', 'scripts', 'data.gd'), 'utf8'))[1]);
const GODOT = process.argv[2];
const BOT = process.argv[3] === 'bot';
const PORT = 8890 + Math.floor(Math.random() * 100);
const DATA = path.join(os.tmpdir(), `bb-e2e-${PORT}.json`);
fs.writeFileSync(DATA, '{"players":{},"daily":{}}');
const srv = spawn(process.execPath, [path.join(__dirname, '..', 'server', 'server.js')], {
  env: { ...process.env, PORT, HOST: '127.0.0.1', DATA_FILE: DATA, DURATION_MS: '30000', BB_DEBUG: '1', BOT_AFTER_MS: '1500' }, stdio: ['ignore', 'ignore', 'inherit'],
});
const done = code => { srv.kill(); try { fs.unlinkSync(DATA); } catch (e) { /* уже удалён */ } process.exit(code); };

setTimeout(() => {
  // Соперник «из другой сети» — стоит в очереди и не ходит
  const w = new WS(`ws://127.0.0.1:${PORT}/ws`, { headers: { 'X-Forwarded-For': '10.1.1.1' } });
  let serverScore = -1, ranked = null;
  w.on('open', () => { if (!BOT) w.send(JSON.stringify({ t: 'quick', id: 'e'.repeat(32), name: 'Rival', ver: VER })); });
  w.on('message', raw => {
    const m = JSON.parse(raw);
    if (m.t === 'start') ranked = m.ranked;
    if (m.t === 'end') serverScore = m.them;
  });
  const g = spawn(GODOT, ['--path', path.join(__dirname, '..'), 'res://tools/online_e2e.tscn', '--', '--test-save', `port=${PORT}`]);
  let out = '';
  g.stdout.on('data', d => { out += d; });
  g.on('exit', async () => {
    for (let k = 0; k < 40 && serverScore < 0 && !BOT; k++) await new Promise(r => setTimeout(r, 100));
    const line = (out.match(/E2E .*/) || ['E2E нет вывода'])[0];
    console.log(line);
    if (BOT) {
      // Бой с ботом: итог объявил сервер — свой счёт совпал с принятым, счёт бота равен выбранному сервером
      const n = k => Number((line.match(new RegExp(k + '=(-?[0-9]+)')) || [])[1]);
      const res = (line.match(/result=\[(\d+), (\d+)\]/) || []).slice(1).map(Number);
      const okBot = n('score') > 0 && res[0] === n('score') && res[1] === n('target') && n('target') >= 600
        && n('shown_max') > 0 && n('shown_max') <= n('target') && /ranked=true/.test(line) && n('rating') !== 1000 && /head=⚡ /.test(line);
      console.log(okBot ? 'ВСЁ ХОРОШО: бой с ботом-соперником прошёл как рейтинговый' : 'FAIL: бой с ботом-соперником');
      return done(okBot ? 0 : 1);
    }
    const gameScore = Number((line.match(/score=(\d+)/) || [])[1]);
    console.log(`сервер принял счёт: ${serverScore}, рейтинговый: ${ranked}`);
    const ok = gameScore > 0 && gameScore === serverScore && ranked === true;
    console.log(ok ? 'ВСЁ ХОРОШО: счёт игры и сервера совпал' : 'FAIL: счёт игры и сервера разошёлся');
    done(ok ? 0 : 1);
  });
}, 1200);
setTimeout(() => { console.log('FAIL: время вышло'); done(1); }, 110000);
