extends Node
## Проверка «на дым»: проходит все режимы ходами ИИ и снимает скриншоты экранов.
## Запуск:  Godot --path . res://tools/smoke.tscn -- --test-save [--shots | --shots-hd]
## --shots-hd — снимки 1080×1920 для страницы в магазине: игра рисуется в отдельное полотно,
## потому что окно выше экрана компьютера сделать нельзя.
## Скриншоты — в user://shots/. Прогресс игрока не трогает (отдельный файл сохранения).

var main: Control
var shots := false
var shot_vp: SubViewport      ## полотно 1080×1920 для --shots-hd
var errors := 0


func _ready() -> void:
	shots = "--shots" in OS.get_cmdline_user_args()
	main = load("res://scenes/main.tscn").instantiate()
	if "--shots-hd" in OS.get_cmdline_user_args():
		shots = true
		shot_vp = SubViewport.new()
		shot_vp.size = Vector2i(1080, 1920)
		shot_vp.size_2d_override = Vector2i(720, 1280)
		shot_vp.size_2d_override_stretch = true
		shot_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(shot_vp)
		shot_vp.add_child(main)
		# Номер сборки внизу экрана на снимках для магазина не нужен
		for ch in main.get_children():
			if ch is Label and (ch as Label).text.begins_with("v%s" % BB.VERSION):
				ch.visible = false
	else:
		add_child(main)
	_run.call_deferred()


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func shot(name: String) -> void:
	if not shots:
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("user://shots")
	var vp: Viewport = shot_vp if shot_vp != null else get_viewport()
	vp.get_texture().get_image().save_png("user://shots/%s%s.png" % ["hd_" if shot_vp != null else "", name])
	print("shot ", name)


func check(cond: bool, what: String) -> void:
	if not cond:
		errors += 1
		push_error("FAIL: " + what)
	else:
		print("ok   ", what)


## Один ход игрока: лучшая из доступных фигур через ИИ
func ai_move(g: GameScreen) -> bool:
	var b := GameScreen.bits(g.board)
	var best := {}
	for i in 3:
		var p = g.pieces[i]
		if p == null:
			continue
		var m := BBAI.best_move(b, p)
		if not m.is_empty() and (best.is_empty() or m.lines * 1000 + m.score > best.v):
			best = {"i": i, "m": m, "v": m.lines * 1000 + m.score}
	if best.is_empty():
		return false
	g.place(best.i, g.pieces[best.i], best.m.r, best.m.c)
	return true


## Ход ИИ; если новая тройка ещё подбирается в фоне — ждём её
func play_one(g: GameScreen) -> bool:
	for k in 120:
		if not g.pieces.all(func(x): return x == null):
			break
		await get_tree().process_frame
	return ai_move(g)


## Правила серии и помощь в полной очистке поля
func _check_combo_rules() -> void:
	var st := Scoring.new()
	st.add(4, 1, false, 8)
	var r1 := st.add(4, 1, true, 8)
	check(st.combo == 2 + Scoring.PERFECT_COMBO and r1.gained == 4 * Scoring.PER_CELL + 8 * Scoring.PER_CLEARED_PERFECT * st.combo,
		"combo: a cleared board adds %d to the streak at once (combo %d, +%d)" % [Scoring.PERFECT_COMBO, st.combo, r1.gained])
	for k in Scoring.COMBO_GRACE - 1:
		st.add(1, 0, false)
	check(st.combo > 0 and st.moves_left() == 1, "combo: survives %d moves without lines" % (Scoring.COMBO_GRACE - 1))
	st.add(1, 0, false)
	check(st.combo == 0, "combo: resets after %d moves without lines" % Scoring.COMBO_GRACE)
	# Нижняя строка без двух клеток: одна фигура очищает поле
	var b := 0
	for c in 6:
		b |= 1 << (7 * 8 + c)
	var p1 := BBAI.find_perfect(b)
	check(p1.get("s", []).size() == 1 and BB.SHAPES[p1.s[0]].cells.size() == 2, "perfect: one piece that empties the board is found")
	# Две строки в разных концах поля, в каждой не хватает двух клеток: нужны две фигуры
	for c in 6:
		b |= 1 << c
	var t0 := Time.get_ticks_usec()
	var p2 := BBAI.find_perfect(b)
	check(p2.get("s", []).size() == 2, "perfect: two pieces that empty the board are found (%s)" % str(p2.get("s", [])))
	# Разбросанные клетки: очистки нет, и поиск не тормозит выдачу фигур
	b = 0
	for k in 20:
		b |= 1 << ((k * 7 + 3) % 64)
	var t1 := Time.get_ticks_usec()
	var p3 := BBAI.find_perfect(b)
	print("PERF find_perfect: two pieces %.1f ms, none %.1f ms" % [(t1 - t0) / 1000.0, (Time.get_ticks_usec() - t1) / 1000.0])
	check(p3.is_empty(), "perfect: nothing offered when the board cannot be emptied")
	# Тройка фигур для почти пустого поля содержит очищающую фигуру (в большинстве выдач)
	b = 0
	for c in 6:
		b |= 1 << (7 * 8 + c)
	var hits := 0
	for k in 40:
		var ids: Array = BBAI.smart_set(b, {"since": 0})
		for id in ids:
			var m := BBAI.best_move(b, BB.SHAPES[id])
			if not m.is_empty() and m.board == 0:
				hits += 1
				break
	check(hits >= 20, "perfect: the piece set helps to empty the board (%d of 40 sets)" % hits)


func _run() -> void:
	var g: GameScreen = main.game
	_check_combo_rules()
	await wait(1.6)
	await shot("01_splash")
	main.show_screen("menu")
	await wait(1.2)
	await shot("02_menu")

	# Скорость ИИ-генерации на заполненном поле
	var t0 := Time.get_ticks_msec()
	var gen := {"since": 5}
	var b := 0
	for i in 40:
		if i % 3 != 0:
			b |= 1 << (i * 7 % 64)
	for k in 5:
		BBAI.smart_set(b, gen)
	print("smart_set avg ms: ", (Time.get_ticks_msec() - t0) / 5.0)

	# Классика: играем ИИ до конца или 120 ходов
	g.start_game("classic")
	await wait(0.6)
	await shot("03_classic_start")
	var moves := 0
	while not g.finished and moves < 120:
		if not await play_one(g):
			break
		moves += 1
		if moves == 6:
			await wait(0.1)
			await shot("04_classic_play")
		await get_tree().process_frame
	print("classic moves=", moves, " score=", g.score, " skin=", g.skin_idx)
	check(g.score > 0, "classic scored")
	check(Save.best == g.score or Save.best >= g.score, "best saved")

	# Перетаскивание: фигура над полем показывает подсветку
	g.start_game("classic")
	await wait(0.5)
	var tr := g.tray.get_global_rect()
	var over := g.board_view.get_global_rect().get_center()
	g._start_drag(0, tr.get_center())
	g._move_drag(over + Vector2(0, g.drag.lift))
	await wait(0.1)
	await shot("05_drag")
	# Настоящая мышь над окном могла сдвинуть фигуру — ставим её снова и проверяем в том же кадре
	g._move_drag(over + Vector2(0, g.drag.lift))
	check(not g.board_view.preview.is_empty(), "drag preview over board")
	g._end_drag()
	await wait(0.4)
	check(g.pieces.count(null) == 1, "drag placed a piece")

	# Все стили на одном поле
	for s in BB.SKINS.size():
		g.apply_skin(s, false)
		for i in 64:
			if g.board[i] == null and (i + s) % 3 != 0:
				g.board[i] = {"c": BB.COLORS[i % 8], "f": ""}
		g.render_board()
		await get_tree().process_frame
		if s % 4 == 0 or s == BB.SKINS.size() - 1 or "--all-skins" in OS.get_cmdline_user_args():
			await shot("06_skin_%02d_%s" % [s, BB.SKINS[s][0]])

	# Аркада: уровень 12 — цели и камни из генератора, раскладка одинаковая при каждой попытке
	var def12 := BB.level_def(12)
	g.start_game("arcade", 12)
	await wait(0.5)
	check(g.goals.size() == def12.goals.size(), "arcade 12 goals=%d" % g.goals.size())
	var stones := g.board.filter(func(c): return c != null and c.c == BB.STONE).size()
	check(stones == def12.stones, "arcade 12 stones=%d" % stones)
	var layout := GameScreen.bits(g.board)
	g.start_game("arcade", 12)
	await wait(0.3)
	check(GameScreen.bits(g.board) == layout, "arcade: same stones on restart")
	# Уровни без конца: далёкие уровни тоже собираются и не выходят за пределы
	var far_ok := true
	for n in [1, 9, 10, 31, 99, 100, 1000, 54321]:
		var d := BB.level_def(n)
		var tot := 0
		for gl in d.goals:
			tot += gl.need
			far_ok = far_ok and gl.need >= 3 and gl.need <= 30
		far_ok = far_ok and d.stones <= 24 and d.par > 0 and not d.goals.is_empty()
		print("level ", n, ": world ", d.world, " boss ", d.boss, " goals ", d.goals.map(func(x): return "%s%d" % [x.f, x.need]), " stones ", d.stones, " par ", d.par)
	check(far_ok, "endless levels generate sanely")
	await shot("07_arcade")
	moves = 0
	while not g.finished and moves < 150:
		if not await play_one(g):
			break
		moves += 1
		await get_tree().process_frame
	var left := 0
	for gl in g.goals:
		left += gl.left
	print("arcade moves=", moves, " fruits left=", left, " unlocked=", Save.unlocked, " finished=", g.finished)
	await wait(2.0)
	await shot("08_arcade_end")

	# Против бота: бот должен сходить за ~6 с
	g.start_game("duel")
	await wait(0.6)
	for k in 5:
		ai_move(g)
		await wait(0.2)
	await wait(6.0)
	check(g.bot.score > 0, "bot made moves (score %d)" % g.bot.score)
	check(g.duel.time_left < 180, "duel timer runs")
	await shot("09_duel")
	g.duel.time_left = 1
	await wait(1.6)
	check(g.ov_duel.root.visible, "duel result shown")
	await shot("10_duel_end")

	# Онлайн-бой: сообщения сервера в формате веб-версии
	main._on_net({"t": "start", "countdown": 1000, "duration": 4000, "opponent": "Вася"})
	await wait(0.2)
	check(g.mode == "online" and g.finished, "online: countdown blocks moves")
	await wait(1.3)
	check(not g.finished, "online: match started after countdown")
	for k in 3:
		await play_one(g)
	# Своё состояние → JSON → как будто от соперника (проверка совместимости формата)
	var msg: Dictionary = JSON.parse_string(JSON.stringify(g.state_msg({"placed": [0, 1], "cleared": [[8, "#ff5d5d"]], "gained": 120, "n": 1})))
	msg.t = "opp"
	msg.score = 777
	main._on_net(msg)
	check(g.bot.score == 777 and g.opp_score_l.text == "777", "online: opponent score shown")
	check(GameScreen.bits(g.bot.board) == GameScreen.bits(g.board), "online: opponent board mirrored")
	check(g.bot.pieces.filter(func(p): return p != null).size() == g.pieces.filter(func(p): return p != null).size(), "online: opponent tray mirrored")
	# Сообщение из браузера (числа приходят как float, цвета строками)
	main._on_net({"t": "opp", "score": 900.0, "skin": 3.0, "board": range(64).map(func(i): return "#36c3ff" if i < 8 else null),
		"tray": [{"w": 2.0, "h": 1.0, "color": "#ff6fc8", "cells": [[0.0, 0.0], [0.0, 1.0]]}, null, null], "n": 0})
	check(g.bot.score == 900 and g.bot_board.skin == 3, "online: browser message parsed")
	await shot("15_online_match")
	await wait(3.0)
	main._on_net({"t": "end", "you": float(g.score), "them": 900.0})
	await wait(0.6)
	check(g.ov_duel.root.visible, "online: result shown")
	await shot("16_online_end")
	main._on_net({"t": "oppLeft"})
	check(not g.ov_duel.right.visible, "online: rematch hidden after opponent left")

	# Вызов дня: у всех одинаковое стартовое поле и фигуры
	g.start_game("daily")
	await wait(0.4)
	var filled := g.board.filter(func(c): return c != null).size()
	check(filled == 10, "daily: 10 start blocks (%d)" % filled)
	var sig := func() -> String:
		return str(GameScreen.bits(g.board)) + ":" + ",".join(g.pieces.map(func(p): return "%d/%s" % [p.s, p.color.to_html()]))
	var first: String = sig.call()
	g.start_game("daily")
	await wait(0.2)
	check(sig.call() == first, "daily: same board and pieces on restart")
	await shot("17_daily")
	moves = 0
	while not g.finished and moves < 200:
		if not await play_one(g):
			break
		moves += 1
		await get_tree().process_frame
	await wait(2.0)
	print("daily moves=", moves, " score=", g.score)
	check(g.ov_lose.root.visible, "daily: result shown")
	check(Save.daily_best(BB.today()) == g.score or Save.daily_best(BB.today()) > 0, "daily: best saved")
	check(Save.daily_streak == 1, "daily: streak 1 (%d)" % Save.daily_streak)
	await wait(5.5)   # ответ сервера или «нет связи»
	print("daily overlay: ", g.ov_lose.text.text.replace("\n", " | "))
	check(not g.ov_lose.text.text.contains("Загружаем"), "daily: table loaded or offline note")
	await shot("18_daily_end")

	# Задания дня и сундук
	var ml := Missions.list()
	check(ml.size() == 3, "missions: 3 today")
	print("missions: ", ml.map(func(m): return "%s %d/%d" % [m.id, m.prog, m.target]))
	Missions.keys = 3
	var before := Save.got().size() + Save.effects_got().size() + Save.themes_got().size() + Save.boards_got().size()
	main.open_missions()
	await wait(0.3)
	main.open_chest()
	check(Save.got().size() + Save.effects_got().size() + Save.themes_got().size() + Save.boards_got().size() == before + 1 and Missions.keys == 0, "missions: chest gives a reward")
	await wait(0.9)
	check(main.reward_root.visible and not main.reward_l.text.contains(tr(str(main._reward.name))), "chest: reward is shown as an icon screen, not as text")
	await shot("19_chest_reward")
	# «Надеть» включает то, что выпало
	main.use_reward()
	var rw: Dictionary = main._reward
	var on: bool = {"skin": BB.SKINS[Save.skin][0], "effect": Save.effect, "theme": Save.bg_theme, "board": Save.board_style}[rw.kind] == rw.id
	check(on, "chest: the reward button turns the %s on (%s)" % [rw.kind, rw.id])
	main.close_reward()
	check(not main.reward_root.visible, "chest: reward screen closes")
	# Значок есть для каждого вида награды
	for kind in ["skin", "effect", "theme", "board"]:
		var one: Array = Missions.chest_pool().filter(func(x): return x.kind == kind)
		if one.is_empty():
			continue
		main.show_reward(one[0])
		await wait(0.9)
		check(main.reward_root.visible, "chest: reward screen for %s" % kind)
		await shot("19_reward_%s" % kind)
		main.close_reward()
	await wait(0.2)
	await shot("19_missions")

	# Эффекты очистки
	for e in BB.EFFECTS:
		Save.add_effect(e[0])
	main.open_collection()
	await wait(0.3)
	var c0 := main.get_global_rect().get_center()
	for k in BB.EFFECTS.size():
		main.fx.burst(c0 + Vector2((k % 5 - 2.0) * 120, (k / 5) * 170 - 80), BB.COLORS[k % BB.COLORS.size()], 6, 0.0, BB.EFFECTS[k][0])
	await wait(0.35)
	await shot("20_effects")
	Save.effect = "stars"
	main.show_screen("menu")
	await wait(0.6)
	await shot("21_menu_new")

	# Лобби: поиск соперника
	main.open_online()
	await wait(0.2)
	main.lobby_view("search")
	await wait(0.5)
	await shot("22_search")
	main.lobby_view("main")

	# Экраны
	main.open_collection()
	await wait(0.8)
	await shot("11_collection")
	main.open_levels()
	await wait(0.3)
	var nodes: Dictionary = main.level_map._nodes
	check(nodes.size() == 30 and nodes[13].text == "13", "level map: %d nodes, unlocked=%d" % [nodes.size(), Save.unlocked])
	check(Save.level_stars(12) > 0, "level 12 stars saved (%d)" % Save.level_stars(12))
	await shot("12_levels")
	main.open_online()
	await wait(0.3)
	await shot("13_online")
	main.show_screen("menu")
	main.open_tutorial()
	for k in 4:
		await wait(1.2)
		await shot("14_tutorial_%d" % k)
		main.tut_next.pressed.emit()
	main._close_tutorial()

	# Английский язык: подписи переводятся, тексты с числами тоже
	I18N.apply("en")
	main.show_screen("menu")
	await wait(0.6)
	check(tr("Вызов дня 📅") == "Daily Challenge 📅", "en: translation active")
	I18N.apply("ru")
	check(tr("Вызов дня 📅") == "Вызов дня 📅", "ru: stays russian")
	I18N.apply("en")
	check(main.mis_btn.text.begins_with("🎯 Missions"), "en: dynamic text translated (%s)" % main.mis_btn.text)
	await shot("23_en_menu")
	g.start_game("classic")
	await wait(0.4)
	for k in 4:
		await play_one(g)
	await wait(0.4)
	await shot("24_en_game")
	main.open_missions()
	await wait(0.3)
	check(main.renew_l.text.begins_with("New missions"), "en: missions screen")
	await shot("25_en_missions")
	main.open_online()
	await wait(0.3)
	await shot("26_en_online")
	I18N.apply("ru")

	# Фоны: выбор темы
	Save.add_theme("sunset")
	Save.bg_theme = "sunset"
	main.open_collection()
	await wait(0.4)
	var sc: ScrollContainer = main.screens["collection"].get_child(0)
	sc.scroll_vertical = 100000
	await wait(0.3)
	await shot("27_themes")
	Save.bg_theme = "night"
	main.queue_redraw()

	# Удержание: серия комбо, полоска рекорда, продолжение партии, второй шанс
	Save.best = 500
	g.start_game("classic")
	await wait(0.4)
	for k in 12:
		await play_one(g)
	await wait(0.22)
	await shot("29a_cell_points")
	await wait(0.6)
	var run_score := g.score
	var run_bits := GameScreen.bits(g.board)
	check(not Save.run.is_empty(), "run: saved after moves")
	check(is_instance_valid(g.rec_bar), "record bar shown")
	check(g.combo_pill.visible == (g.scoring.combo > 0), "combo pill follows the streak (combo %d)" % g.scoring.combo)
	await shot("29_combo")
	g.leave_game()
	main.show_screen("menu")
	await wait(0.3)
	g.start_game("classic", 1, true)
	await wait(0.9)
	check(g.score == run_score and GameScreen.bits(g.board) == run_bits, "run: resumed with the same board and score")
	await shot("30_resume")
	for i in 64:
		g.board[i] = {"c": BB.COLORS[0], "f": ""} if (i / 8 + i % 8) % 2 == 0 else null
	g.pieces = [g.new_piece(BBAI.BIG[0]), null, null]
	g.render_board()
	g._after_move(0.0, {"placed": [], "cleared": [], "gained": 0, "n": 0})
	await wait(2.2)
	check(g.finished and g.ov_lose.root.visible and g.ov_lose.revive.visible, "lose: second chance offered")
	check(Save.run.is_empty(), "run: cleared on loss")
	await shot("31_second_chance")
	g.revive()
	await wait(1.6)
	check(not g.finished and g.revive_used and g.pieces.any(func(x): return x != null), "revive: game continues")
	check(not Save.run.is_empty(), "revive: run saved again")
	await shot("32_revived")
	g.leave_game()
	main.show_screen("menu")

	# Награда за вход, уровень игрока, смайлики
	var keys0 := Missions.keys
	check(Missions.login_state().can, "login: reward available on a new day")
	main.open_login()
	await wait(0.5)
	check(main.login_root.visible and main.login_grid.get_child_count() == 7, "login: calendar with 7 days")
	await shot("33_login")
	main.claim_login()
	await wait(0.4)
	check(Missions.keys == keys0 + Missions.LOGIN_REWARDS[0] and not Missions.login_state().can, "login: keys granted once a day")
	check(Missions.claim_login() == 0, "login: no second claim")
	var lv0: int = Missions.level_info().level
	keys0 = Missions.keys
	Missions.add_xp(Missions.xp_need(lv0))
	# На уровнях из BB.LEVEL_CHESTS к ключу добавляется целый сундук
	var lv_keys: int = 1 + (Missions.KEYS_PER_CHEST if BB.LEVEL_CHESTS.has(lv0 + 1) else 0)
	check(Missions.level_info().level == lv0 + 1 and Missions.keys == keys0 + lv_keys, "level: xp raises level and gives a key")
	main.show_screen("menu")
	await wait(0.5)
	check(main.lvl_l.text.contains(str(lv0 + 1)), "level: shown in menu (%s)" % main.lvl_l.text)
	await shot("34_menu_level")
	main.season = {"id": "2026-11-23", "left": 200000}
	main.update_rating_label()
	check(main.season_l.text != "", "season: lobby line (%s)" % main.season_l.text)
	check(g.on_net({"t": "emoji", "e": 1}), "emoji: message handled")

	# Без сети: проверочные сцены не ходят на боевой сервер, вызов дня откладывает результат
	check(Save.server.begins_with("ws://127.0.0.1"), "offline: tests never use the live server (%s)" % Save.server)
	Save.daily_pending = {}
	g.start_game("daily")
	await wait(0.4)
	for k in 3:
		await play_one(g)
	for i in 64:
		g.board[i] = {"c": BB.COLORS[0], "f": ""} if (i / 8 + i % 8) % 2 == 0 else null
	g.pieces = [g.new_piece(BBAI.BIG[0]), null, null]
	g._after_move(0.0, {"placed": [], "cleared": [], "gained": 0, "n": 0})
	await wait(9.5)
	check(Save.daily_pending.get("day", "") == BB.today() and int(Save.daily_pending.get("score", 0)) == g.score, "offline: daily result kept for later (%s)" % str(Save.daily_pending))
	check(g.ov_lose.text.text.contains(tr("Нет интернета — результат сохранён.\nОн попадёт в таблицу дня, когда появится сеть")), "offline: daily note shown")
	await shot("35_daily_offline")
	g.leave_game()
	main.show_screen("menu")

	# Статистика и обновления: события копятся без сети, номер сборки везде один
	var evq: Array = Save.get_v("ev_q", [])
	check(evq.any(func(e): return e.get("k") == "game" and e.get("m") == "classic"), "stats: finished games are queued (%d events)" % evq.size())
	var presets := FileAccess.get_file_as_string("res://export_presets.cfg")
	var vj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://site/version.json"))
	check(presets.contains("version/code=%d
" % BB.BUILD) and int(vj.code) == BB.BUILD, "version: BUILD, export preset and site/version.json match (%d)" % BB.BUILD)
	Save.set_v("latest", BB.BUILD + 1)
	main.show_screen("menu")
	await wait(0.5)
	check(main.upd_btn.visible, "update: button shown when the server has a newer build")
	await shot("36_update")
	Save.set_v("latest", BB.BUILD)
	main.update_menu()
	check(not main.upd_btn.visible, "update: hidden on the latest build")

	# Системная кнопка «Назад»: двойной сигнал за одно нажатие не должен закрывать игру
	main.show_screen("missions")
	main._back_at = -1000
	main._go_back()
	main._go_back()
	check(main.current == "menu", "back: one press (double signal) goes to menu, not out of the game")

	# Копия прогресса: выгрузка → JSON → загрузка не меняет ни значений, ни типов
	var snap := Save.export_all()
	var before_best: int = Save.best
	var back = JSON.parse_string(JSON.stringify(snap))
	Save.best = 1
	Save.import_all(back)
	check(Save.best == before_best and typeof(Save.get_v("best")) == TYPE_INT, "backup: numbers survive the round trip as integers")
	check(JSON.stringify(Save.export_all()) == JSON.stringify(snap), "backup: export → import → export is identical")
	check(not snap.has("ev_q") and not snap.has("server") and snap.has("pid"), "backup: local-only keys stay on the device")
	main.open_backup()
	await wait(0.4)
	check(main.bk_get.visible and not main.bk_copy.visible, "backup: screen offers a code when there is none")
	main.bk_in.text = "abcd"
	main.do_restore()
	check(main.bk_status.text != "", "backup: short code is rejected with a hint")
	await shot("37_backup")
	main.show_screen("menu")

	# Сундуки: редкие награды и гарантия; призовых стилей в сундуке нет
	var pool0 := Missions.chest_pool()
	check(pool0.any(func(x): return x.rare) and pool0.any(func(x): return x.kind == "board"), "chest: pool has rare items and board backgrounds")
	check(not pool0.any(func(x): return x.kind == "skin" and BB.skin_kind(BB.skin_index(x.id)) not in ["", "chest"]), "chest: prize styles are never in a chest")
	Save.set_v("chest_dry", Missions.RARE_PITY - 1)
	Missions.keys = Missions.KEYS_PER_CHEST
	var rr := Missions.open_chest()
	check(rr.rare and int(Save.get_v("chest_dry", -1)) == 0, "chest: rare reward is guaranteed after %d dry chests (%s)" % [Missions.RARE_PITY - 1, rr.id])
	var rares := 0
	for k in 400:
		Save.set_v("chest_dry", 0)
		Save.set_v("got", ["classic"])
		Save.set_v("themes", ["night"])
		Save.set_v("boards", ["navy"])
		Save.set_v("effects", ["confetti"])
		Missions.keys = Missions.KEYS_PER_CHEST
		if Missions.open_chest().rare:
			rares += 1
	check(rares > 25 and rares < 110, "chest: rare chance is about 15%% (%d of 400)" % rares)
	# Призы сезона: стиль за лигу, призы за место
	Save.set_v("got", ["classic"])
	check(BB.prize_for_league(1000, Save.got()) == "", "prize: Bronze gets no prize style")
	var pz := BB.prize_for_league(1200, Save.got())
	check(pz != "" and BB.skin_kind(BB.skin_index(pz)) == "gold", "prize: Gold league gets a Gold style (%s)" % pz)
	Missions.keys = 0
	Save.set_v("season_rewarded", "")
	main._season_from({"reward": {"season": "2026-11-23", "rating": 1650, "keys": 6, "rank": 1}})
	var gotp := Save.got()
	check(gotp.has("champion") and gotp.has("void") and gotp.any(func(id): return BB.skin_kind(BB.skin_index(id)) == "diamond"),
		"season: 1st place in Diamond gets Champion, Black hole and a Diamond style")
	check(Missions.keys == 6 + Missions.KEYS_PER_CHEST, "season: league keys plus a chest for the top 10 (%d keys)" % Missions.keys)
	await shot("38_season_reward")
	Missions.keys = 0
	main._season_from({"reward": {"season": "2026-11-23", "rating": 1650, "keys": 6, "rank": 1}})
	check(Missions.keys == 0, "season: the same reward is never granted twice")
	check(BB.week_theme().size() == 5, "week theme: picked from the worlds (%s)" % BB.week_theme()[0])
	Save.skin = BB.skin_index("champion")
	g.start_game("classic")
	await wait(0.5)
	for k in 6:
		await play_one(g)
	await wait(0.4)
	await shot("39_prize_skin")
	g.leave_game()
	Save.skin = 0
	main.show_screen("menu")

	# Профиль: звания, аватары и рамки по уровню, сундуки за уровни, новые пороги лиг
	check(BB.league(1099)[1] == "Бронза" and BB.league(1100)[1] == "Серебро" and BB.league(1180)[1] == "Золото" and BB.league(1350)[1] == "Алмаз", "leagues: thresholds 1100 / 1180 / 1260 / 1350")
	check(BB.title_for(1) == "Новичок" and BB.title_for(10) == "Мастер" and BB.title_for(35) == "Легенда", "profile: titles by level")
	Save.set_v("xp", 0)
	Save.set_v("lvl_claimed", 1)
	Missions.keys = 0
	var xp_to_9 := 0
	for l in range(1, 9):
		xp_to_9 += Missions.xp_need(l)
	Missions.add_xp(xp_to_9)
	check(Missions.level_info().level == 9 and Missions.keys == 8 + 2 * Missions.KEYS_PER_CHEST, "level: a key per level plus chests at levels 4 and 8 (%d keys)" % Missions.keys)
	check(Missions.sync_level_rewards() == 0, "level: chests are not granted twice")
	Save.set_v("lvl_claimed", 1)
	check(Missions.sync_level_rewards() == 2, "level: chests for levels earned before the update are granted later")
	Save.avatar = 12
	Save.frame = "rainbow"
	main.open_profile()
	await wait(0.5)
	check(Save.avatar == 0 and Save.frame == "none", "profile: locked avatar and frame are reset")
	check(main.prof_title.text.contains("9") and main.prof_track.get_child_count() > 0, "profile: title line and reward track (%s)" % main.prof_title.text)
	Save.avatar = 7
	Save.frame = "bronze"
	main.open_profile()
	await wait(0.4)
	check(Save.avatar == 7 and Save.frame == "bronze", "profile: unlocked avatar and frame stay selected")
	check(Missions.av_info() == {"a": 7, "f": "bronze", "l": 9}, "profile: info sent to the server")
	await shot("40_profile")
	main.show_screen("menu")
	await wait(0.5)
	await shot("41_menu_avatar")

	# Страница стилей: время кадра и время выбора стиля (все стили открыты — самый тяжёлый случай)
	var all_ids := []
	for sk in BB.SKINS:
		all_ids.append(sk[0])
	Save.set_v("got", all_ids)
	main.open_collection()
	await wait(0.6)
	var draws0: int = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var t_c := Time.get_ticks_usec()
	for k in 90:
		await get_tree().process_frame
	var frame_ms := (Time.get_ticks_usec() - t_c) / 90000.0
	var t_s := Time.get_ticks_usec()
	Save.skin = 5
	main.select_skin(5) if main.has_method("select_skin") else main.open_collection()
	var pick_ms := (Time.get_ticks_usec() - t_s) / 1000.0
	print("PERF collection: frame %.2f ms, pick %.1f ms, items redrawn per frame %d, draw calls %d" % [frame_ms, pick_ms, Widgets.SkinPreview.redraws if "redraws" in Widgets.SkinPreview else -1, draws0])
	await shot("42_collection_all")
	Save.skin = 0
	main.show_screen("menu")

	# Таблица рейтинга: сто строк, своё место, место на странице онлайн-боя
	check(main.place_text(0, 5000) == tr("Сыграй быстрый бой, чтобы попасть в таблицу"), "ladder: no place before the first ranked battle")
	check(main.place_text(57, 15000).contains("57") and not main.place_text(57, 15000).contains("~"), "ladder: exact place inside the top 100 (%s)" % main.place_text(57, 15000))
	check(main.place_text(12400, 15000).contains("~12 400") and main.place_text(12400, 15000).contains("15 000"), "ladder: approximate place outside (%s)" % main.place_text(12400, 15000))
	var fake_top := []
	for k in 100:
		fake_top.append({"name": ["Артём", "Малика", "ruslan4ik", "Vadim1993", "egor_ka", "MrBoom", "serega_nn", "Нодир"][k % 8] if k < 8 else "Player%d" % k, "rating": 1400 - k * 5, "games": 9, "you": k == 5, "move": [0, 2, -1, 0, 5, 0, -3, 1][k % 8], "av": {"a": k % 13, "f": ["none", "bronze", "silver", "gold", "rainbow"][k % 5], "l": 1 + k % 30}})
	main.show_screen("top")
	Save.rating = 1002
	var rs: RatingScreen = main.rating
	main.season = {"id": "2026-11-23", "left": 200000}
	Save.set_v("rank_seen", {"s": "2026-11-23", "r": 9})
	rs.scope = "all"
	rs._show_me({}, {})
	check(rs.me_rating.text == "1002" and rs.me_next.text.contains("98") and rs.me_badge.idx == 0, "league: own bar shows rating, emblem and points to the next league (%s / %s)" % [rs.me_rating.text, rs.me_next.text])
	var fake_me: Dictionary = fake_top[5].duplicate()
	fake_me.world = 6
	var fake_reply := {"top": fake_top, "rank": 6, "total": 100, "me": fake_me, "season": {"id": "2026-11-23", "left": 200000}}
	rs.show_data(fake_reply)
	await wait(3.5)      # строки списка создаются по одной за кадр
	check(rs.podium.slots.size() == 3 and rs.list.get_child_count() == 97, "ladder: top three on the podium, the other 97 in the list (%d / %d)" % [rs.podium.slots.size(), rs.list.get_child_count()])
	check(rs.me_rank.text == "#6" and rs.bar.get_parent() == rs and not rs.scroll.is_ancestor_of(rs.bar), "ladder: own row is pinned below the list (%s)" % rs.me_rank.text)
	check(rs.me_move.text == "▲3" and Save.get_v("rank_seen", {}).r == 6, "ladder: place change since the last visit is shown (%s)" % rs.me_move.text)
	check(rs.season_chip.text.contains("2") and rs.season_chip.get_parent().visible, "season: time left on the rating screen (%s)" % rs.season_chip.text)
	await shot("43_top100")
	rs.show_card(fake_top[0], 1)
	await wait(0.5)
	check(rs.card != null, "player card: opens on tap")
	await shot("43b_player_card")
	check(rs.close_popups() and rs.card == null and not rs.close_popups(), "player card: closes, Back has nothing more to close")
	rs.scope = "friends"
	rs._paint_tabs()
	rs.show_data({"top": fake_top.slice(0, 2), "rank": 2, "total": 2, "me": fake_top[1]})
	await wait(1.4)
	check(rs.podium.slots.size() == 2 and not rs._list_panel.visible and rs.me_place.text.contains("2"), "friends tab: two players on the podium, no empty list (%s)" % rs.me_place.text)
	rs.show_league_up(2)
	await wait(0.9)
	check(rs.promo != null, "league up: congratulation is shown")
	await shot("43c_league_up")
	rs.close_popups()
	rs.scope = "all"
	rs._paint_tabs()
	main._place_from({"rank": 12400, "total": 15000})
	main.open_online()
	await wait(0.5)
	check(main.place_l.text.contains("~12 400"), "ladder: place on the Online Battle page (%s)" % main.place_l.text)
	await shot("44_lobby_place")
	main.show_screen("menu")

	# Смена стиля: только среди открытых, новые стили сами не открываются
	Save.set_v("got", ["classic"])
	Save.skin = 0
	Save.skin_shuffle = true
	g.start_game("classic")
	await wait(0.3)
	check(g.next_owned_skin() == 0, "styles: one owned style — nothing to switch to")
	g.apply_skin(0)
	check(Save.got() == ["classic"], "styles: playing does not unlock styles any more")
	Save.set_v("got", ["classic", "neon", "champion"])
	check(g.next_owned_skin() == BB.skin_index("neon"), "styles: next owned style after Classic is Neon")
	g.apply_skin(BB.skin_index("neon"))
	check(g.next_owned_skin() == BB.skin_index("champion"), "styles: then the prize style the player owns")
	g.apply_skin(BB.skin_index("champion"))
	check(g.next_owned_skin() == 0, "styles: and back to the first one")
	Save.skin_shuffle = false
	check(g.next_owned_skin() == g.skin_idx, "styles: switching can be turned off")
	Save.skin_shuffle = true
	g.leave_game()
	Save.set_v("got", ["classic"])
	Save.set_v("xp", 0)
	Save.set_v("lvl_claimed", 1)
	Missions.add_xp(Missions.xp_need(1) + Missions.xp_need(2))
	check(Save.got().size() == 3 and Missions.last_skins.size() == 2, "styles: levels 2 and 3 each give a new style (%s)" % str(Save.got()))
	Save.skin = 0
	main.show_screen("menu")

	# Прокрутка: панели и карточки не перехватывают касание, поэтому список листается пальцем по строкам
	main.show_screen("top")
	main.rating.show_data({"top": fake_top, "rank": 42, "total": 100})
	await wait(0.8)
	var blocking := []
	var stack: Array = [main.rating.scroll, main.rating.bar, main.screens["collection"], main.screens["profile"]]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		if nd is Control and nd.mouse_filter == Control.MOUSE_FILTER_STOP and not (nd is BaseButton or nd is LineEdit or nd is ScrollContainer or nd is ScrollBar):
			blocking.append(nd.get_class())
		stack.append_array(nd.get_children())
	check(blocking.is_empty(), "scroll: nothing inside the lists swallows touches (%s)" % str(blocking))
	main.show_screen("menu")

	# Ники: сервер сообщает ник игрока; если просили занятый — выдан другой
	main.open_online()
	await wait(0.3)
	main.name_in.text = "Metal"
	main._name_from({"name": "Metal42", "nameTaken": "Metal"})
	check(Save.player_name == "Metal42" and main.name_in.text == "Metal42", "names: a taken name is replaced by the one the server gave (%s)" % main.name_in.text)
	await shot("45_name_taken")
	main._name_from({"name": "Metal42"})
	check(Save.player_name == "Metal42", "names: own name stays")
	main.hide_toast()
	main.show_screen("menu")

	# Аркада: крепкие камни, бомбы, продолжение уровня
	var d25 := BB.level_def(25)
	var d35 := BB.level_def(35)
	check(d25.hard > 0 and d25.bombs == 0 and d35.bombs > 0 and BB.level_def(12).hard == 0, "arcade: world 3 has tough stones, world 4 has bombs, early worlds have neither")
	check(BB.level_def(25) == d25, "arcade: mechanics are the same on every attempt")
	var one := -1
	for si in BB.SHAPES.size():
		if BB.SHAPES[si].cells.size() == 1:
			one = si
	g.start_game("arcade", 25)
	await wait(0.5)
	check(g.board.filter(func(c): return c != null and int(c.get("h", 1)) > 1).size() == d25.hard, "arcade: level 25 starts with %d tough stones" % d25.hard)
	await shot("46_arcade_hard")
	# Крепкий камень: первая очистка линии снимает броню, вторая убирает камень
	for i in 64:
		g.board[i] = null
	g.board[0] = {"c": BB.STONE, "f": "", "h": 2}
	for cidx in range(1, 7):
		g.board[cidx] = {"c": BB.COLORS[0], "f": ""}
	g.pieces = [g.new_piece(one), g.new_piece(one), g.new_piece(one)]
	g.place(0, g.pieces[0], 0, 7)
	await wait(0.5)
	check(g.board[0] != null and int(g.board[0].get("h", 1)) == 1 and g.board[3] == null, "arcade: a tough stone survives the first clear without its armour")
	for cidx in range(1, 7):
		g.board[cidx] = {"c": BB.COLORS[0], "f": ""}
	g.pieces = [g.new_piece(one), g.new_piece(one), g.new_piece(one)]
	g.place(0, g.pieces[0], 0, 7)
	await wait(0.5)
	check(g.board[0] == null, "arcade: the second clear removes it")
	# Бомба: линия с ней обезвреживает, таймер до нуля — проигрыш
	g.start_game("arcade", 35)
	await wait(0.5)
	check(g.board.filter(func(c): return c != null and c.has("b")).size() == d35.bombs, "arcade: level 35 starts with %d bomb(s)" % d35.bombs)
	await shot("47_arcade_bomb")
	for i in 64:
		g.board[i] = null
	g.board[8] = {"c": BB.BOMB, "f": "", "b": 2}
	for cidx in range(9, 15):
		g.board[cidx] = {"c": BB.COLORS[0], "f": ""}
	g.pieces = [g.new_piece(one), g.new_piece(one), g.new_piece(one)]
	g.place(0, g.pieces[0], 1, 7)
	await wait(0.5)
	check(g.board[8] == null and not g.bomb_boom and not g.finished, "arcade: clearing the bomb's line defuses it")
	g.board[40] = {"c": BB.BOMB, "f": "", "b": 1}
	g.pieces = [g.new_piece(one), g.new_piece(one), g.new_piece(one)]
	g.place(0, g.pieces[0], 7, 7)
	await wait(2.4)
	check(g.bomb_boom and g.finished and g.ov_lose.root.visible and g.ov_lose.title.text == tr("Бомба взорвалась 💥"), "arcade: the timer reaching zero loses the level (%s)" % g.ov_lose.title.text)
	await shot("48_arcade_boom")
	# Продолжение уровня: выход на карту его не сбрасывает
	g.start_game("arcade", 25)
	await wait(0.5)
	for k in 4:
		await play_one(g)
	await wait(0.8)
	var a_bits := GameScreen.bits(g.board)
	var a_moves := g.moves
	var a_left: Array = g.goals.map(func(x): return x.left)
	var a_hard := g.board.filter(func(c): return c != null and int(c.get("h", 1)) > 1).size()
	check(int(Save.arun.get("level", 0)) == 25, "arcade: the level is saved after each move")
	g.leave_game()
	main.open_levels()
	await wait(0.4)
	g.start_game("arcade", 25, true)
	await wait(0.8)
	check(GameScreen.bits(g.board) == a_bits and g.moves == a_moves and g.goals.map(func(x): return x.left) == a_left
		and g.board.filter(func(c): return c != null and int(c.get("h", 1)) > 1).size() == a_hard, "arcade: reopening the level continues it (move %d)" % g.moves)
	g.start_game("arcade", 26, true)
	await wait(0.5)
	check(g.moves == 0, "arcade: another level starts fresh")
	g.start_game("arcade", 25)
	await wait(0.4)
	check(g.moves == 0 and Save.arun.is_empty(), "arcade: Restart begins the level again")
	g.leave_game()
	main.show_screen("menu")

	# Друзья: список по рейтингу вместе с собой, кнопка вызова только у тех, кто в сети; окно вызова
	main.show_screen("friends")
	main.show_friends({"me": {"name": "Metal", "rating": 1042, "av": {"a": 8, "f": "silver", "l": 11}}, "list": [
		{"name": "Малика", "rating": 1156, "av": {"a": 1, "f": "bronze", "l": 7}, "online": true},
		{"name": "serega_nn", "rating": 1010, "av": {"a": 6, "f": "none", "l": 4}, "online": false},
		{"name": "Boris", "rating": 990, "av": {"a": 3, "f": "none", "l": 2}, "online": true, "busy": true}]})
	await wait(0.4)
	check(main.fr_list.get_child_count() == 4, "friends: list shows friends and yourself (%d rows)" % main.fr_list.get_child_count())
	var fights: Array = main.fr_list.find_children("", "Button", true, false).filter(func(b): return b.text == "⚔")
	check(fights.size() == 3 and fights.filter(func(b): return not b.disabled).size() == 1, "friends: only an online, free friend can be challenged")
	await shot("49_friends")
	main._on_invited({"from": "Малика", "code": "1234", "av": {"a": 1, "f": "bronze", "l": 7}})
	await wait(0.4)
	check(main.invite_root.visible and main.invite_text.text.contains("Малика"), "friends: a challenge shows a prompt (%s)" % main.invite_text.text)
	await shot("50_invite")
	main.answer_invite(false)
	check(not main.invite_root.visible, "friends: declining closes the prompt")
	main.show_screen("menu")

	# Готовые картинки блоков: стиль подготавливается за доли секунды и рисуется из картинки
	Save.set_v("got", ["classic", "galaxy", "dice"])
	g.start_game("classic")
	g.apply_skin(BB.skin_index("galaxy"), false)
	for i in 64:
		g.board[i] = {"c": BB.COLORS[i % BB.COLORS.size()], "f": ""} if (i * 7) % 10 < 7 else null
	g.render_board()
	await shot("51_galaxy_direct")
	await wait(1.2)
	check(SkinAtlas.is_ready(BB.skin_index("galaxy")), "atlas: block pictures for the current style are ready within a second")
	check(SkinAtlas.is_ready(BB.skin_index("dice")), "atlas: the next owned style is prepared ahead")
	# В картинке заполнены все кадры: пустой кадр — это пропавший или мигающий блок на поле
	var aimg: Image = SkinAtlas._atlases[BB.skin_index("galaxy")].tex.get_image()
	var holes := 0
	for cy in BB.COLORS.size() * SkinAtlas._rows_per_color():
		for cx in SkinAtlas.COLS:
			if aimg.get_pixel(cx * SkinAtlas.STRIDE + 64, cy * SkinAtlas.STRIDE + 64).a < 0.5:
				holes += 1
	check(holes == 0, "atlas: every frame of every colour is filled (empty: %d)" % holes)
	# Блок с цветом из сохранённой партии (восстановлен из строки) тоже берётся из картинки
	check(SkinAtlas._color_idx.has(Color.html(BB.COLORS[3].to_html()).to_rgba32()), "atlas: a colour restored from a saved game is recognised")
	BoardView.draw_usec = 0
	BoardView.draws = 0
	for k in 30:
		await get_tree().process_frame
	print("PERF board draw with atlas: %.2f ms" % (BoardView.draw_usec / 1000.0 / maxi(1, BoardView.draws)))
	await shot("52_galaxy_atlas")
	g.apply_skin(BB.skin_index("dice"), false)
	await wait(0.3)
	await shot("53_dice_atlas")
	SkinAtlas.enabled = false
	BoardView.draw_usec = 0
	BoardView.draws = 0
	g.apply_skin(BB.skin_index("galaxy"), false)
	for k in 30:
		await get_tree().process_frame
	print("PERF board draw without atlas: %.2f ms" % (BoardView.draw_usec / 1000.0 / maxi(1, BoardView.draws)))
	SkinAtlas.enabled = true
	g.leave_game()
	Save.skin = 0
	main.show_screen("menu")

	# Лучшие игроки (без сервера — сообщение о связи)
	main.open_top()
	await wait(13.0)   # подключение до 6 с + ответ до 5 с
	check(main.rating.status.text != "Загружаем…", "top: loaded or offline note (%s)" % main.rating.status.text)
	await shot("28_top")

	print("DONE errors=", errors)
	get_tree().quit(1 if errors else 0)
