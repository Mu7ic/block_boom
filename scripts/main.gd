extends Control
## Корень игры: фон, экраны (заставка, меню, уровни, коллекция, онлайн-лобби, игра),
## обучение, всплывающие подсказки, отсчёт перед онлайн-боем.

var screens := {}
var current := ""
var game: GameScreen
var fx: FxLayer

# меню
var coll_btn: Button
var coll_dot: Control
var tog_sound: Widgets.Toggle
var tog_music: Widgets.Toggle
var tog_vibro: Widgets.Toggle
var menu_logo: Widgets.Logo
var daily_btn: Button
var bg_override: Array = []     ## фон мира Аркады во время уровня
var level_map: LevelMap
var level_scroll: ScrollContainer
var stars_l: Label
var lang_btn: Button
# лучшие игроки
var top_list: VBoxContainer
var top_me: Label
var theme_grid: GridContainer
var mis_btn: Button
var lvl_l: Label
var lvl_bar: ProgressBar
var login_root: Control
var login_grid: GridContainer
var login_btn: Button
var season_l: Label
var week_l: Label
var place_l: Label
var fr_in: LineEdit             ## экран «Друзья»: поле ника
var fr_status: Label
var fr_list: VBoxContainer
var fr_tok := 0
var invite_root: Control        ## окно «тебя зовут в бой»
var invite_text: Label
var invite_av: Widgets.AvatarView
var invite_code := ""
var invite_wait := ""           ## ник друга, которого вызвали и ждём
var top_scroll: ScrollContainer
var top_note: Label
var top_league: Label           ## «Твоя лига» на экране таблицы
var top_league_bar: ProgressBar
var top_league_next: Label
var my_rank := 0                ## место в рейтинге сезона (0 — ещё не играл) и сколько всего участников
var my_total := 0
var menu_av: Widgets.AvatarView
var prof_av: Widgets.AvatarView
var prof_title: Label
var prof_bar: ProgressBar
var prof_xp: Label
var prof_avatars: GridContainer
var prof_frames: HBoxContainer
var prof_track: VBoxContainer
var board_grid: GridContainer
var cloud_btn: Button
var cloud_dot: Control
var bk_code_l: Label
var bk_note: Label
var bk_get: Button
var bk_copy: Button
var bk_in: LineEdit
var bk_restore: Button
var bk_status: Label
var _restore_armed := ""        ## код, для которого уже спросили подтверждение
var _bk_busy := false
var upd_btn: Button             ## «Есть обновление» — когда сервер знает сборку новее
var _ev_busy := false
var season := {}                ## {id, left} с сервера: текущий сезон и секунд до конца
var _season_t := 0.0
var mis_dot: Control
# задания
var mis_box: VBoxContainer
var keys_l: Label
var chest_btn: Button
var reward_l: Label
var reward_root: Control      ## экран награды из сундука (поверх заданий)
var _reward: Dictionary = {}  ## что сейчас показано на экране награды
var _reward_at := 0           ## когда экран открылся, мс — первое касание не должно его сразу закрыть
var renew_l: Label
var eff_grid: GridContainer
# уровни / коллекция
var coll_grid: GridContainer
var coll_bar: ProgressBar
var coll_text: Label
# лобби
var name_in: LineEdit
var name_note: Label            ## «ник свободен / занят» под полем
var _name_tok := 0
var server_in: LineEdit
var code_in: LineEdit
var lobby_main: Control
var lobby_wait: Control
var lobby_search: Control
var lobby_status: Label
var rating_l: Label
var search_l: Label
var search_time_l: Label
var bot_offer: Button
var search_t0 := 0.0
const BOT_OFFER_AFTER := 15.0   ## через сколько секунд поиска предложить бота
var big_code: Label
var wait_label: Label
var wait_note: Label                  ## «Бой по коду — без рейтинга» на экране ожидания соперника
var lobby_code := ""
# обучение
var tut_root: Control
var tut_demo: Widgets.TutDemo
var tut_title: Label
var tut_text: Label
var tut_dots: HBoxContainer
var tut_next: Button
var tut_skip: Button
var tut_card: Control
var tut_step := 0
# подсказки и отсчёт
var toast_node: Control
var cd_label: Label

const TUT := [
	["Перетаскивай фигуры", "Бери фигуру снизу и ставь на поле. Хватать можно за любое место вокруг фигуры."],
	["Собирай линии", "Заполни строку или столбец целиком — они исчезнут и дадут очки. Каждая убранная линия прибавляет к комбо единицу — несколько линий за ход считаются все. Комбо не сгорает, пока между линиями не больше двух ходов. Очисти поле целиком — комбо вырастет сразу на 5."],
	["Несколько линий сразу", "Чем больше линий за один ход, тем больше очков. 3 и больше — блоки меняют стиль на следующий из твоей коллекции. Новые стили — в сундуках и за уровни."],
	["Четыре режима", "Классика — играй на рекорд.\nАркада — 30 уровней, собирай фрукты.\nПротив бота и онлайн — кто больше за 3 минуты."],
]


func _ready() -> void:
	UI.init_fonts()
	I18N.setup()
	Skins.font = UI.F_BOLD
	theme = UI.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_tree().set_auto_accept_quit(true)
	get_tree().set_quit_on_go_back(false)
	# Стартовая «Классика» открыта и не считается новинкой
	Save.add_skin(BB.SKINS[Save.skin][0])
	if Save.get_v("seen") == null:
		Save.mark_seen()

	# Панели по умолчанию перехватывают касание, и страницу нельзя листать, ведя пальцем по списку
	# или карточке. Делаем все панели «прозрачными» для прокрутки: касание уходит родителю.
	# Так же ведут себя пустые распорки, полоски прогресса и обёртки для выравнивания.
	# Кнопки, поля ввода и сама прокрутка касание по-прежнему забирают.
	get_tree().node_added.connect(func(n: Node):
		if n is Control and n.mouse_filter == Control.MOUSE_FILTER_STOP 				and not (n is BaseButton or n is LineEdit or n is TextEdit or n is ScrollContainer or n is ScrollBar or n is Slider):
			n.mouse_filter = Control.MOUSE_FILTER_PASS)
	fx = FxLayer.new()
	_build_splash()
	_build_menu()
	_build_levels()
	_build_collection()
	_build_missions()
	_build_friends()
	_build_profile()
	_build_backup()
	_build_online()
	_build_top()
	game = GameScreen.new()
	game.main = self
	game.fx = fx
	add_child(game)
	screens["game"] = game
	_build_tutorial()
	add_child(fx)
	fx.z_index = 30
	# Номер сборки внизу экрана — чтобы было видно, какая версия стоит
	var ver := Label.new()
	ver.text = "v%s (%d)" % [BB.VERSION, BB.BUILD]
	ver.add_theme_font_size_override("font_size", 18)
	ver.modulate = Color(1, 1, 1, 0.38)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ver.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	ver.offset_top = -34
	ver.offset_bottom = -8
	ver.z_index = 20
	add_child(ver)
	Net.message.connect(_on_net)
	Missions.done.connect(func(txt: String):
		toast(tr("🎯 Задание выполнено! +🔑") + "\n" + txt)
		Audio.sfx("record"))
	Missions.level_up.connect(func(lvl: int):
		var txt := tr("⭐ Уровень %d! +🔑") % lvl
		for nm in Missions.last_skins:
			txt += "\n" + tr("Новый стиль блоков: %s! 🎨") % tr(nm)
		toast(txt)
		Audio.sfx("record"))
	_build_login()
	_build_reward()
	show_screen("splash")


func _draw() -> void:
	# Фон: диагональный градиент как в веб-версии, цвета — из выбранной темы
	var s := size
	var th := BB.theme_def(Save.bg_theme)
	var c1: Color = th[2]
	var c2: Color = th[3]
	if bg_override.size() == 2:
		c1 = bg_override[1]
		c2 = bg_override[0]
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x, 0), s, Vector2(0, s.y)]),
		PackedColorArray([c1, c1.lerp(c2, 0.45), c2, c1.lerp(c2, 0.55)]))


## Текущие цвета фона [верх, низ]: тема игрока или фон мира / темы недели
func bg_colors() -> Array:
	if bg_override.size() == 2:
		return [bg_override[1], bg_override[0]]
	var th := BB.theme_def(Save.bg_theme)
	return [th[2], th[3]]


func set_bg(cols: Array) -> void:
	if cols != bg_override:
		bg_override = cols
		queue_redraw()


var _fps_t := 0.0


## Замер скорости стилей на устройстве. Отладочная сборка, файл user://bench.txt:
## поле заполняется блоками, каждый стиль рисуется 90 кадров, в журнал идёт FPS и время рисования поля.
func bench_skins() -> void:
	game.start_game("classic")
	await get_tree().create_timer(1.0).timeout
	for i in 64:
		game.board[i] = {"c": BB.COLORS[i % BB.COLORS.size()], "f": ""} if (i * 7) % 10 < 7 else null
	game.render_board()
	for s in BB.SKINS.size():
		game.apply_skin(s, false)
		for k in 45:   # даём время подготовить картинку блоков
			await get_tree().process_frame
		BoardView.draw_usec = 0
		BoardView.draws = 0
		var t0 := Time.get_ticks_usec()
		for k in 90:
			await get_tree().process_frame
		var sec := (Time.get_ticks_usec() - t0) / 1000000.0
		print("BENCH %-9s atlas=%s fps=%3d  board=%5.2f ms/draw  draws/s=%3d  board load=%2d%%" % [BB.SKINS[s][0], "yes" if SkinAtlas.is_ready(s) else "no ", roundi(90.0 / sec),
			BoardView.draw_usec / 1000.0 / maxi(1, BoardView.draws), roundi(BoardView.draws / sec), roundi(BoardView.draw_usec / 10000.0 / sec)])
	print("BENCH done")
	game.apply_skin(Save.skin, false)
	game.leave_game()
	show_screen("menu")


func _process(dt: float) -> void:
	# Отладочная сборка печатает FPS страницы стилей — так его видно в журнале телефона
	if current != "collection" or not OS.is_debug_build():
		return
	_fps_t += dt
	if _fps_t >= 1.0:
		_fps_t = 0.0
		print("PERF collection fps=%d previews=%d draw=%dms" % [Engine.get_frames_per_second(), Widgets.SkinPreview.redraws, Widgets.SkinPreview.draw_usec / 1000])
		Widgets.SkinPreview.redraws = 0
		Widgets.SkinPreview.draw_usec = 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		SkinAtlas.rebuild_all()   # после возврата из фона готовые картинки блоков могли пропасть
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_cancel"):
		_go_back()


var _back_at := -1000


func _go_back() -> void:
	# На Android одно нажатие «Назад» приходит дважды (уведомлением и клавишей) —
	# без этой защиты игра уходила в меню и тут же закрывалась
	var t := Time.get_ticks_msec()
	if t - _back_at < 350:
		return
	_back_at = t
	if reward_root.visible:
		close_reward()
	elif login_root.visible:
		login_root.visible = false
	elif tut_root.visible:
		_close_tutorial()
	elif current == "game":
		game._on_back()
	elif current == "menu":
		get_tree().quit()
	elif current == "online":
		if lobby_search.visible or lobby_wait.visible:
			cancel_search()
		else:
			Net.send({"t": "leave"})
			show_screen("menu")
	elif current == "top":
		open_online()
	elif current != "splash":
		show_screen("menu")


# ---------- Экраны ----------
func _screen(id: String) -> Control:
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	screens[id] = c
	return c


func show_screen(id: String) -> void:
	current = id
	for k in screens:
		screens[k].visible = k == id
	game.hide_overlays()
	hide_toast()
	clear_countdown()
	if id != "game":
		game.leave_game()
	if id == "menu":
		update_menu()
		# Награда за вход — раз в день, когда открывается меню (обучение показываем раньше)
		if Missions.login_state().can and Save.get_v("tut", false) and not "--test-save" in OS.get_cmdline_user_args():
			open_login()


func _back_button(parent: Control, cb: Callable) -> Button:
	var b := UI.corner("← Меню")
	b.position = Vector2(22, 22)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# ---------- Заставка ----------
func _build_splash() -> void:
	var s := _screen("splash")
	s.mouse_filter = Control.MOUSE_FILTER_STOP
	var v := UI.center_box(s, 60)
	var grid := Widgets.SplashGrid.new()
	v.add_child(UI.centered(grid))
	var logo := Widgets.Logo.new(100, 1.2)
	v.add_child(UI.centered(logo))
	var hint := UI.label("Коснись, чтобы начать", 32, Color.WHITE, UI.F_BOLD)
	v.add_child(hint)
	logo.modulate.a = 0.0
	var tw := logo.create_tween()
	tw.tween_interval(1.2)
	tw.tween_property(logo, "modulate:a", 1.0, 0.4)
	var ht := hint.create_tween().set_loops()
	ht.tween_interval(0.8)
	ht.tween_property(hint, "modulate:a", 0.3, 0.8).set_trans(Tween.TRANS_SINE)
	ht.tween_property(hint, "modulate:a", 0.85, 0.8).set_trans(Tween.TRANS_SINE)
	# Средние ряды «взрываются» частицами
	get_tree().create_timer(1.1).timeout.connect(func():
		for n in 8:
			var i := 4 + n
			fx.burst(grid.cell_center_global(i), Widgets.PAL[(i * 5) % 8], 6, (n % 4) * 0.04))
	var done := [false]
	s.gui_input.connect(func(ev: InputEvent):
		if done[0] or not (ev is InputEventMouseButton and ev.pressed):
			return
		done[0] = true
		Audio.sfx("boom")
		Audio.buzz(40)
		show_screen("menu")
		if OS.is_debug_build() and FileAccess.file_exists("user://bench.txt"):
			bench_skins()
			return
		track("open")
		get_tree().create_timer(1.5).timeout.connect(sync_collection)   # страница стилей готовится заранее
		# При запуске тихо отправляем результат вызова дня, сыгранного без сети
		if not Save.daily_pending.is_empty():
			get_tree().create_timer(2.0).timeout.connect(flush_daily)
		if not Save.get_v("tut", false):
			get_tree().create_timer(0.25).timeout.connect(open_tutorial))


# ---------- Меню ----------
func _build_menu() -> void:
	var s := _screen("menu")
	# Уровень игрока — сверху по центру
	var lv := UI.hrow(s, 16)
	lv.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	lv.grow_horizontal = Control.GROW_DIRECTION_BOTH
	lv.position.y = 44
	lv.alignment = BoxContainer.ALIGNMENT_CENTER
	lv.position.y = 30
	menu_av = Widgets.AvatarView.new(64)
	lv.add_child(menu_av)
	lvl_l = UI.label("", 30, BB.C_GOLD, UI.F_BLACK)
	lv.add_child(lvl_l)
	lvl_bar = ProgressBar.new()
	lvl_bar.show_percentage = false
	lvl_bar.custom_minimum_size = Vector2(260, 16)
	lvl_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lvl_bar.add_theme_stylebox_override("background", UI.box(Color(1, 1, 1, 0.16), 8))
	lvl_bar.add_theme_stylebox_override("fill", UI.box(BB.C_GOLD, 8))
	lv.add_child(lvl_bar)
	# Нажатие на строку уровня открывает профиль
	var prof_tap := Button.new()
	prof_tap.flat = true
	prof_tap.focus_mode = Control.FOCUS_NONE
	prof_tap.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	prof_tap.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prof_tap.custom_minimum_size = Vector2(520, 84)
	prof_tap.position.y = 20
	prof_tap.pressed.connect(func():
		Audio.sfx("click")
		open_profile())
	s.add_child(prof_tap)
	upd_btn = UI.button("⬆ Есть обновление — скачать", BB.C_GREEN, BB.C_INK, 24, Vector2(0, 56))
	_pad(upd_btn, 26)
	upd_btn.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	upd_btn.grow_horizontal = Control.GROW_DIRECTION_BOTH
	upd_btn.position.y = 108
	upd_btn.visible = false
	upd_btn.pressed.connect(func(): OS.shell_open(BB.DOWNLOAD_URL))
	s.add_child(upd_btn)
	var v := UI.center_box(s, 22)
	menu_logo = Widgets.Logo.new(72)
	v.add_child(UI.centered(menu_logo))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	v.add_child(gap)
	var b1 := UI.big_button("Классика", "играй на рекорд", BB.C_YELLOW)
	b1.pressed.connect(func(): game.start_game("classic", 1, true))   # продолжит незаконченную партию
	v.add_child(UI.centered(b1))
	daily_btn = UI.big_button("Вызов дня 📅", "", Color("ffa93b"))
	daily_btn.pressed.connect(func(): game.start_game("daily"))
	v.add_child(UI.centered(daily_btn))
	var b2 := UI.big_button("Аркада", "уровни с фруктами", BB.C_BLUE)
	b2.pressed.connect(open_levels)
	v.add_child(UI.centered(b2))
	var b3 := UI.big_button("Против бота 🤖", "кто больше за 3 минуты", BB.C_PINK)
	b3.pressed.connect(func(): game.start_game("duel"))
	v.add_child(UI.centered(b3))
	var b4 := UI.big_button("Онлайн-бой 🌐", "рейтинг и бои с друзьями", BB.C_GREEN)
	b4.pressed.connect(open_online)
	v.add_child(UI.centered(b4))

	for b in [b1, daily_btn, b2, b3, b4]:
		b.custom_minimum_size.y = 104

	var row := UI.hrow(v, 18)
	coll_btn = UI.button("🎨 Коллекция", Color(1, 1, 1, 0.14), Color.WHITE, 27, Vector2(0, 74))
	_pad(coll_btn, 26)
	coll_btn.pressed.connect(open_collection)
	row.add_child(coll_btn)
	coll_dot = _dot(coll_btn)
	mis_btn = UI.button("🎯 Задания", Color(1, 1, 1, 0.14), Color.WHITE, 27, Vector2(0, 74))
	_pad(mis_btn, 26)
	mis_btn.pressed.connect(open_missions)
	row.add_child(mis_btn)
	mis_dot = _dot(mis_btn)

	var row2 := UI.hrow(v, 18)
	tog_sound = Widgets.Toggle.new("🔊")
	tog_sound.pressed.connect(func():
		Audio.set_sound(not Save.sound)
		refresh_toggles())
	row2.add_child(tog_sound)
	tog_music = Widgets.Toggle.new("🎵")
	tog_music.pressed.connect(func():
		Audio.set_music(not Save.music)
		refresh_toggles())
	row2.add_child(tog_music)
	tog_vibro = Widgets.Toggle.new("📳")
	tog_vibro.pressed.connect(func():
		Save.vibro = not Save.vibro
		refresh_toggles()
		Audio.buzz(40))
	tog_vibro.visible = OS.has_feature("mobile")   # на компьютере вибрации нет
	row2.add_child(tog_vibro)
	for t in [tog_sound, tog_music, tog_vibro]:
		t.pressed.connect(func(): Audio.sfx("click"))
	lang_btn = Widgets.Toggle.new(I18N.current().to_upper())
	lang_btn.add_theme_font_size_override("font_size", 30)
	lang_btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lang_btn.pressed.connect(func():
		Audio.sfx("click")
		var langs: Array = I18N.LANGS
		I18N.apply(langs[(langs.find(I18N.current()) + 1) % langs.size()])
		update_menu())
	row2.add_child(lang_btn)
	cloud_btn = Widgets.Toggle.new("☁️")
	cloud_btn.pressed.connect(func():
		Audio.sfx("click")
		open_backup())
	row2.add_child(cloud_btn)
	cloud_dot = _dot(cloud_btn)
	var help := Widgets.Toggle.new("❓")
	help.pressed.connect(func():
		Audio.sfx("click")
		open_tutorial())
	row2.add_child(help)
	refresh_toggles()


func _dot(parent: Control) -> Control:
	var d := Panel.new()
	d.add_theme_stylebox_override("panel", UI.box(BB.C_HOT))
	d.size = Vector2(16, 16)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(d)
	return d


func _pad(b: Button, p: int) -> void:
	for k in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat = b.get_theme_stylebox(k).duplicate()
		sb.content_margin_left = p
		sb.content_margin_right = p
		b.add_theme_stylebox_override(k, sb)


func refresh_toggles() -> void:
	tog_sound.set_on(Save.sound)
	tog_music.set_on(Save.music)
	tog_vibro.set_on(Save.vibro)


func update_menu() -> void:
	coll_btn.text = tr("🎨 Коллекция %d/%d") % [Save.got().size(), BB.SKINS.size()]
	coll_dot.visible = Save.has_new_skins()
	mis_btn.text = tr("🎯 Задания %d/3") % Missions.done_count()
	lang_btn.text = I18N.current().to_upper()
	mis_dot.visible = Missions.chest_ready()
	# Точка на облаке: есть что терять (уровень 3+), а кода восстановления ещё нет
	cloud_dot.visible = Save.get_v("backup_code", "") == "" and Missions.level_info().level >= 3
	cloud_dot.position = Vector2(68, 8)
	auto_backup()
	upd_btn.visible = int(Save.get_v("latest", 0)) > BB.BUILD
	# Сундуки за уровни, набранные до появления наград, выдаём при первом входе
	var late := Missions.sync_level_rewards()
	if late > 0 or not Missions.last_skins.is_empty():
		var lines := []
		if late > 0:
			lines.append(tr("Награды за уровень: 🎁×%d\nОткрой сундуки в заданиях") % late)
		for nm in Missions.last_skins:
			lines.append(tr("Новый стиль блоков: %s! 🎨") % tr(nm))
		toast("\n".join(lines))
	var li := Missions.level_info()
	menu_av.set_avatar(Save.avatar, Save.frame)
	lvl_l.text = tr("⭐ Ур. %d") % li.level
	lvl_bar.max_value = li.need
	lvl_bar.value = li.cur
	await get_tree().process_frame
	coll_dot.position = Vector2(coll_btn.size.x - 24, 6)
	mis_dot.position = Vector2(mis_btn.size.x - 24, 6)
	menu_logo.restart()
	refresh_toggles()
	var sub: Label = daily_btn.get_child(0).get_child(1)
	var st := Save.daily_streak
	var best := Save.daily_best(BB.today())
	sub.text = (tr("🔥 серия %d дн.") % st if st > 0 else tr("одни фигуры для всех")) + (tr(" · лучший %d") % best if best > 0 else "")


# ---------- Карта Аркады ----------
func _build_levels() -> void:
	var s := _screen("levels")
	level_scroll = ScrollContainer.new()
	level_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	level_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	level_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	s.add_child(level_scroll)
	level_map = LevelMap.new()
	level_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_map.play.connect(func(n: int): game.start_game("arcade", n, true))   # продолжит незаконченный уровень
	level_scroll.add_child(level_map)
	# Шапка поверх карты
	var head := PanelContainer.new()
	head.add_theme_stylebox_override("panel", UI.box(Color(0.05, 0.06, 0.16, 0.55), 0, Vector4(0, 0, 0, 0)))
	head.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	head.custom_minimum_size = Vector2(0, 104)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.add_child(head)
	stars_l = UI.label("", 34, BB.C_GOLD, UI.F_BLACK)
	stars_l.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	stars_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stars_l.position = Vector2(-260, 26)
	stars_l.size = Vector2(236, 56)
	s.add_child(stars_l)
	_back_button(s, func(): show_screen("menu"))


func open_levels() -> void:
	show_screen("levels")
	stars_l.text = "★ %d" % Save.total_stars()
	level_map.rebuild()
	# Прокрутка к текущему уровню (после раскладки)
	await get_tree().process_frame
	await get_tree().process_frame
	level_scroll.scroll_vertical = int(level_map.level_pos(Save.unlocked).y - level_scroll.size.y * 0.55)


# ---------- Коллекция стилей ----------
func _build_collection() -> void:
	var s := _screen("collection")
	var sc := ScrollContainer.new()
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 22)
	sc.add_child(v)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 100)
	v.add_child(sp)
	v.add_child(UI.label("Коллекция стилей", 48, Color.WHITE, UI.F_BLACK))
	var prog := UI.hrow(v, 22)
	coll_bar = ProgressBar.new()
	coll_bar.show_percentage = false
	coll_bar.custom_minimum_size = Vector2(290, 18)
	coll_bar.add_theme_stylebox_override("background", UI.box(Color(0, 0, 0, 0.3), 9))
	coll_bar.add_theme_stylebox_override("fill", UI.box(BB.C_HOT.lerp(BB.C_GOLD, 0.5), 9))
	coll_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prog.add_child(coll_bar)
	coll_text = UI.label("", 28)
	prog.add_child(coll_text)
	coll_grid = GridContainer.new()
	coll_grid.columns = 4
	coll_grid.add_theme_constant_override("h_separation", 16)
	coll_grid.add_theme_constant_override("v_separation", 16)
	v.add_child(UI.centered(coll_grid))
	var hint := UI.label("Новые стили — в сундуках, за уровни и за лигу в конце сезона. Нажми на стиль — начнёшь игру с ним.", 25, Color(1, 1, 1, 0.6), UI.F_REG)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(560, 0)
	v.add_child(UI.centered(hint))
	# Смена стиля после 3+ линий: по кругу среди открытых стилей; можно выключить и играть одним
	shuffle_btn = UI.button("", Color(1, 1, 1, 0.14), Color.WHITE, 25, Vector2(0, 68))
	_pad(shuffle_btn, 28)
	shuffle_btn.pressed.connect(func():
		Audio.sfx("click")
		Save.skin_shuffle = not Save.skin_shuffle
		_refresh_shuffle())
	v.add_child(UI.centered(shuffle_btn))
	_refresh_shuffle()
	var sp2 := Control.new()
	sp2.custom_minimum_size = Vector2(0, 16)
	v.add_child(sp2)
	v.add_child(UI.label("Эффекты очистки", 40, Color.WHITE, UI.F_BLACK))
	eff_grid = GridContainer.new()
	eff_grid.columns = 3
	eff_grid.add_theme_constant_override("h_separation", 16)
	eff_grid.add_theme_constant_override("v_separation", 16)
	v.add_child(UI.centered(eff_grid))
	var hint2 := UI.label("Новые эффекты — в сундуке за задания дня 🎁", 25, Color(1, 1, 1, 0.6), UI.F_REG)
	v.add_child(UI.centered(hint2))
	var sp3 := Control.new()
	sp3.custom_minimum_size = Vector2(0, 16)
	v.add_child(sp3)
	v.add_child(UI.label("Фон", 40, Color.WHITE, UI.F_BLACK))
	theme_grid = GridContainer.new()
	theme_grid.columns = 3
	theme_grid.add_theme_constant_override("h_separation", 16)
	theme_grid.add_theme_constant_override("v_separation", 16)
	v.add_child(UI.centered(theme_grid))
	v.add_child(UI.centered(UI.label("Новые фоны — тоже в сундуке 🎁", 25, Color(1, 1, 1, 0.6), UI.F_REG)))
	var sp5 := Control.new()
	sp5.custom_minimum_size = Vector2(0, 16)
	v.add_child(sp5)
	v.add_child(UI.label("Фон поля", 40, Color.WHITE, UI.F_BLACK))
	board_grid = GridContainer.new()
	board_grid.columns = 3
	board_grid.add_theme_constant_override("h_separation", 16)
	board_grid.add_theme_constant_override("v_separation", 16)
	v.add_child(UI.centered(board_grid))
	var sp4 := Control.new()
	sp4.custom_minimum_size = Vector2(0, 40)
	v.add_child(sp4)
	var bottom := Control.new()
	bottom.custom_minimum_size = Vector2(0, 50)
	v.add_child(bottom)
	_back_button(s, func(): show_screen("menu"))


## Карточки стилей пересобираются, только если изменился набор открытых стилей: создание 45 карточек
## на телефоне занимает заметное время. Выбор стиля меняет одни рамки (select_skin).
var shuffle_btn: Button


func _refresh_shuffle() -> void:
	shuffle_btn.text = tr("🔀 Менять стиль после 3 линий: да") if Save.skin_shuffle else tr("🔒 Играть одним стилем: смена выключена")
	shuffle_btn.modulate.a = 1.0 if Save.skin_shuffle else 0.75


var _coll_sig := ""
var _coll_cards: Array = []     ## [{i, sb}] — рамки карточек стилей


func select_skin(i: int) -> void:
	Save.skin = i
	for c in _coll_cards:
		var on: bool = c.i == i
		c.sb.border_color = BB.C_GOLD if on else Color(0, 0, 0, 0)
		c.sb.set_border_width_all(4 if on else 0)


## Собрать страницу стилей, если что-то изменилось. Зовётся и заранее, вскоре после запуска,
## чтобы первое открытие страницы не давало рывка.
func sync_collection() -> void:
	var got := Save.got()
	var seen := Save.seen()
	var sig := "|".join([",".join(got), ",".join(seen), ",".join(Save.effects_got()), ",".join(Save.themes_got()),
		",".join(Save.boards_got()), I18N.current()])
	if sig == _coll_sig:
		return
	_coll_sig = sig
	_build_skin_cards(got, seen)
	_fill_effects()
	_fill_themes()
	_fill_boards()


func open_collection() -> void:
	var got := Save.got()
	sync_collection()
	select_skin(Save.skin)
	coll_text.text = tr("Собрано %d из %d") % [got.size(), BB.SKINS.size()]
	coll_bar.max_value = BB.SKINS.size()
	coll_bar.value = 0
	coll_bar.create_tween().tween_property(coll_bar, "value", float(got.size()), 0.6)
	Save.mark_seen()
	show_screen("collection")


## Карточка-кнопка: нажатие выбирает стиль или эффект
## Касание проходит дальше, к прокрутке страницы, поэтому список можно листать, начав с карточки.
## Выбор срабатывает на отпускании и только если палец почти не сдвинулся — иначе это прокрутка.
func _selectable(card: Control, cb: Callable) -> void:
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var st := {"p": Vector2.INF}
	card.gui_input.connect(func(ev: InputEvent):
		if not (ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT):
			return
		if ev.pressed:
			st.p = ev.global_position
			return
		var tap: bool = st.p != Vector2.INF and st.p.distance_to(ev.global_position) < 28.0
		st.p = Vector2.INF
		if tap:
			Audio.sfx("click")
			cb.call())


var _coll_tok := 0


## Карточки создаются порциями по 8 за кадр — 45 карточек разом давали заметную паузу
func _build_skin_cards(got: Array, seen: Array) -> void:
	_coll_tok += 1
	var tok := _coll_tok
	for ch in coll_grid.get_children():
		ch.queue_free()
	_coll_cards.clear()
	for i in BB.SKINS.size():
		if i > 0 and i % 8 == 0:
			await get_tree().process_frame
			if tok != _coll_tok:
				return   # страницу начали собирать заново
		var id: String = BB.SKINS[i][0]
		var open := got.has(id)
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(150, 0)
		var sb := UI.box(Color(0, 0, 0, 0.22), 26, Vector4(6, 20, 6, 14))
		_coll_cards.append({"i": i, "sb": sb})
		if i == Save.skin:
			sb.border_color = BB.C_GOLD
			sb.set_border_width_all(4)
		card.add_theme_stylebox_override("panel", sb)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 12)
		card.add_child(cv)
		var prev := Widgets.SkinPreview.new(i, not open, 40)
		cv.add_child(UI.centered(prev))
		if not open:
			var lock := UI.label("🔒", 38)
			lock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			prev.add_child(lock)
		var kind := BB.skin_kind(i)
		var nm := UI.label(BB.SKINS[i][1] if open else (BB.PRIZE_HINT[kind] if kind != "" else "???"), 20, Color(1, 1, 1, 0.9 if open else 0.55), UI.F_BOLD)
		if not open and kind != "" and kind != "chest":
			sb.bg_color = Color(0.25, 0.2, 0.05, 0.35)   # призовые выделены
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nm.custom_minimum_size = Vector2(138, 52)
		cv.add_child(nm)
		coll_grid.add_child(card)
		if open:
			_selectable(card, func(): select_skin(i))
		if open and not seen.has(id):
			var badge := UI.label("NEW", 18, Color.WHITE, UI.F_BLACK)
			badge.add_theme_stylebox_override("normal", UI.box(BB.C_HOT, 14, Vector4(10, 2, 10, 2)))
			badge.position = Vector2(56, -34)
			prev.add_child(badge)


func _fill_effects() -> void:
	for ch in eff_grid.get_children():
		ch.queue_free()
	var got := Save.effects_got()
	for e in BB.EFFECTS:
		var id: String = e[0]
		var open := got.has(id)
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(196, 0)
		var sb := UI.box(Color(0, 0, 0, 0.22), 26, Vector4(6, 16, 6, 14))
		if id == Save.effect:
			sb.border_color = BB.C_GOLD
			sb.set_border_width_all(4)
		card.add_theme_stylebox_override("panel", sb)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 6)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(cv)
		cv.add_child(UI.label(e[2] if open else "🔒", 52))
		cv.add_child(UI.label(e[1] if open else "???", 22, Color(1, 1, 1, 0.9 if open else 0.4), UI.F_BOLD))
		eff_grid.add_child(card)
		if open:
			_selectable(card, func():
				Save.effect = id
				var c := card.get_global_rect().get_center()
				_fill_effects()
				for k in 4:
					fx.burst(c, BB.COLORS[(k * 3) % 8], 5, k * 0.05, id))


func _fill_themes() -> void:
	for ch in theme_grid.get_children():
		ch.queue_free()
	var got := Save.themes_got()
	for th in BB.THEMES:
		var id: String = th[0]
		var open := got.has(id)
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(196, 0)
		var sb := UI.box(Color(0, 0, 0, 0.22), 26, Vector4(14, 14, 14, 12))
		if id == Save.bg_theme:
			sb.border_color = BB.C_GOLD
			sb.set_border_width_all(4)
		card.add_theme_stylebox_override("panel", sb)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 8)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(cv)
		var sw := TextureRect.new()
		var gt := GradientTexture2D.new()
		gt.gradient = Gradient.new()
		gt.gradient.set_color(0, th[2])
		gt.gradient.set_color(1, th[3])
		gt.fill_to = Vector2(1, 1)
		sw.texture = gt
		sw.custom_minimum_size = Vector2(160, 70)
		sw.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not open:
			sw.modulate = Color(0.35, 0.35, 0.35)
			var lock := UI.label("🔒", 34)
			lock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			sw.add_child(lock)
		cv.add_child(sw)
		cv.add_child(UI.label(th[1] if open else ("🔒 " + tr("редкий") if th.size() > 4 else "???"), 22, Color(1, 1, 1, 0.9 if open else 0.4), UI.F_BOLD))
		theme_grid.add_child(card)
		if open:
			_selectable(card, func():
				Save.bg_theme = id
				queue_redraw()
				_fill_themes())


func _fill_boards() -> void:
	for ch in board_grid.get_children():
		ch.queue_free()
	var got := Save.boards_got()
	for bd in BB.BOARDS:
		var id: String = bd[0]
		var open := got.has(id)
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(196, 0)
		var sb := UI.box(Color(0, 0, 0, 0.22), 26, Vector4(14, 14, 14, 12))
		if id == Save.board_style:
			sb.border_color = BB.C_GOLD
			sb.set_border_width_all(4)
		card.add_theme_stylebox_override("panel", sb)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 8)
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(cv)
		# Образец: кусочек поля с пустыми клетками
		var sw := PanelContainer.new()
		sw.add_theme_stylebox_override("panel", UI.box(bd[2], 14, Vector4(10, 10, 10, 10)))
		sw.custom_minimum_size = Vector2(160, 70)
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var row := UI.hrow(sw, 8)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		for k in 3:
			var cell := Panel.new()
			cell.add_theme_stylebox_override("panel", UI.box(bd[3], 8))
			cell.custom_minimum_size = Vector2(40, 40)
			cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(cell)
		if not open:
			sw.modulate = Color(0.45, 0.45, 0.45)
		cv.add_child(sw)
		cv.add_child(UI.label(bd[1] if open else ("🔒 " + tr("редкий") if bd.size() > 4 else "🔒"), 22, Color(1, 1, 1, 0.9 if open else 0.5), UI.F_BOLD))
		board_grid.add_child(card)
		if open:
			_selectable(card, func():
				Save.board_style = id
				_fill_boards())


# ---------- Лучшие игроки ----------
func _build_top() -> void:
	var s := _screen("top")
	var sc := ScrollContainer.new()
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.add_child(sc)
	top_scroll = sc
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 16)
	sc.add_child(v)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 100)
	v.add_child(sp)
	v.add_child(UI.label("Лучшие игроки 🏆", 50, Color.WHITE, UI.F_BLACK))
	top_me = UI.label("", 28, BB.C_GOLD, UI.F_BLACK)
	top_me.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top_me.custom_minimum_size = Vector2(600, 0)
	v.add_child(UI.centered(top_me))
	# Твоя лига: значок, название, рейтинг и сколько осталось до следующей
	var lcard := PanelContainer.new()
	lcard.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0.25), 26, Vector4(28, 16, 28, 18)))
	lcard.custom_minimum_size = Vector2(660, 0)
	v.add_child(UI.centered(lcard))
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	lcard.add_child(lv)
	top_league = UI.label("", 34, Color.WHITE, UI.F_BLACK)
	top_league.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lv.add_child(top_league)
	top_league_bar = ProgressBar.new()
	top_league_bar.show_percentage = false
	top_league_bar.custom_minimum_size = Vector2(0, 16)
	top_league_bar.add_theme_stylebox_override("background", UI.box(Color(1, 1, 1, 0.14), 8))
	lv.add_child(top_league_bar)
	top_league_next = UI.label("", 24, Color(1, 1, 1, 0.7), UI.F_BOLD)
	top_league_next.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lv.add_child(top_league_next)
	top_note = UI.label("", 22, Color(1, 1, 1, 0.5), UI.F_REG)
	v.add_child(top_note)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0.22), 30, Vector4(12, 14, 12, 14)))
	panel.custom_minimum_size = Vector2(660, 0)
	v.add_child(UI.centered(panel))
	top_list = VBoxContainer.new()
	top_list.add_theme_constant_override("separation", 4)
	panel.add_child(top_list)
	var bottom := Control.new()
	bottom.custom_minimum_size = Vector2(0, 80)
	v.add_child(bottom)
	_back_button(s, open_online)


## Таблица на сервере обновляется раз в 5 минут — чаще её и не запрашиваем
const TOP_TTL := 300.0
var _top_data := {}
var _top_at := -10000.0
var _top_tok := 0


## Плашка «Твоя лига»: полоска показывает путь от порога своей лиги до порога следующей
func _show_league() -> void:
	var r := Save.rating
	var i := BB.league_index(r)
	var l: Array = BB.LEAGUES[i]
	top_league.text = tr("Твоя лига: %s %s · %d") % [l[2], tr(l[1]), r]
	top_league.add_theme_color_override("font_color", l[3])
	top_league_bar.add_theme_stylebox_override("fill", UI.box(l[3], 8))
	if i + 1 < BB.LEAGUES.size():
		var nx: Array = BB.LEAGUES[i + 1]
		var from: int = maxi(int(l[0]), 950)   # у Бронзы порог 0, а рейтинг не опускается ниже 950
		top_league_bar.max_value = float(int(nx[0]) - from)
		top_league_bar.value = float(clampi(r - from, 0, int(nx[0]) - from))
		top_league_next.text = tr("До лиги %s %s — %d очков") % [nx[2], tr(nx[1]), int(nx[0]) - r]
	else:
		top_league_bar.max_value = 1.0
		top_league_bar.value = 1.0
		top_league_next.text = tr("Это высшая лига 💎")


func open_top() -> void:
	show_screen("top")
	_show_league()
	top_scroll.scroll_vertical = 0
	if not _top_data.is_empty() and now() - _top_at < TOP_TTL:
		_show_top(_top_data)
		return
	for ch in top_list.get_children():
		ch.queue_free()
	top_me.text = tr("Загружаем…")
	top_note.text = ""
	var r: Dictionary = await Net.request(Save.server, {"t": "top", "id": Save.player_id}, "topList", 5.0)
	if r.is_empty():
		if current == "top":
			top_me.text = tr("Нет связи с сервером")
		return
	_top_data = r
	_top_at = now()
	_place_from(r)
	if current == "top":
		_show_top(r)


func _show_top(r: Dictionary) -> void:
	_top_tok += 1
	var tok := _top_tok
	for ch in top_list.get_children():
		ch.queue_free()
	var top: Array = r.get("top", []) if r.get("top") is Array else []
	if top.is_empty():
		top_me.text = tr("Пока никто не играл рейтинговые бои")
		return
	var rank := int(r.get("rank", 0))
	top_me.text = place_text(rank, int(r.get("total", 0)))
	top_note.text = tr("Сто лучших сезона · таблица обновляется раз в 5 минут")
	var you_row: Control = null
	for k in mini(top.size(), 100):
		# Строки создаются порциями, чтобы длинный список не давал рывка
		if k > 0 and k % 20 == 0:
			await get_tree().process_frame
			if tok != _top_tok:
				return
		var e = top[k]
		if not (e is Dictionary):
			continue
		var you: bool = e.get("you", false)
		# Строка — плашка: у тройки лидеров свой цвет, своя строка обведена золотом, остальные через одну
		var plate := PanelContainer.new()
		var tint := Color(1, 1, 1, 0.05 if k % 2 == 0 else 0.0)
		if k < 3:
			tint = Color([Color("ffd84d"), Color("cfd8e8"), Color("d9935a")][k], 0.2)
		var sb := UI.box(tint, 18, Vector4(10, 6, 16, 6))
		if you:
			sb.bg_color = Color(BB.C_GOLD, 0.16)
			sb.border_color = BB.C_GOLD
			sb.set_border_width_all(3)
			you_row = plate
		plate.add_theme_stylebox_override("panel", sb)
		top_list.add_child(plate)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		plate.add_child(row)
		var col := BB.C_GOLD if you else Color.WHITE
		# Место: у тройки — медаль, дальше номер; прижато к левому краю
		var n := UI.label(["🥇", "🥈", "🥉"][k] if k < 3 else str(k + 1), 34 if k < 3 else 24, Color(1, 1, 1, 0.6), UI.F_BLACK)
		n.custom_minimum_size = Vector2(52, 0)
		n.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		row.add_child(n)
		var rt := int(e.get("rating", 0))
		var av: Dictionary = e.get("av", {}) if e.get("av") is Dictionary else {}
		var avv := Widgets.AvatarView.new(56 if k < 3 else 48)
		avv.set_avatar(int(av.get("a", 0)), str(av.get("f", "none")))
		row.add_child(avv)
		var nm := UI.label(str(e.get("name", "?")), 28 if k < 3 else 26, col, UI.F_BLACK if k < 3 or you else UI.F_BOLD, HORIZONTAL_ALIGNMENT_LEFT)
		nm.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		row.add_child(nm)
		# Стрелка: поднялся или опустился с прошлого обновления таблицы
		var mv := int(e.get("move", 0))
		if mv != 0:
			var ml := UI.label(("▲%d" if mv > 0 else "▼%d") % absi(mv), 20, Color("7dffa0") if mv > 0 else Color("ff9db5"), UI.F_BOLD)
			ml.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			row.add_child(ml)
		var lg := UI.label(str(BB.league(rt)[2]), 24)
		lg.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		row.add_child(lg)
		var rl := UI.label(str(rt), 28, BB.league(rt)[3] if not you else BB.C_GOLD, UI.F_BLACK, HORIZONTAL_ALIGNMENT_RIGHT)
		rl.custom_minimum_size = Vector2(78, 0)
		rl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		row.add_child(rl)
		# Первые строки въезжают по очереди
		if k < 14:
			plate.modulate.a = 0.0
			var tw := plate.create_tween()
			tw.tween_interval(k * 0.035)
			tw.tween_property(plate, "modulate:a", 1.0, 0.18)
	# Своя строка мягко пульсирует, чтобы её было видно при прокрутке
	if you_row:
		var pt := you_row.create_tween().set_loops()
		pt.tween_property(you_row, "modulate", Color(1.25, 1.2, 1.0), 0.8).set_trans(Tween.TRANS_SINE)
		pt.tween_property(you_row, "modulate", Color.WHITE, 0.8).set_trans(Tween.TRANS_SINE)


## Место игрока одной строкой: точное в сотне, примерное («~12 400») дальше
func place_text(rank: int, total: int) -> String:
	if rank <= 0:
		return tr("Сыграй быстрый бой, чтобы попасть в таблицу")
	if rank <= 100:
		return tr("Твоё место: %s из %s") % [_num(rank), _num(total)]
	return tr("Твоё место: ~%s из %s") % [_num(rank), _num(total)]


## 12400 → «12 400»
static func _num(n: int) -> String:
	var t := str(n)
	var out := ""
	for i in t.length():
		if i > 0 and (t.length() - i) % 3 == 0:
			out += " "
		out += t[i]
	return out


## Место из ответа сервера — показываем на странице онлайн-боя
func _place_from(r: Dictionary) -> void:
	if r.has("rank"):
		my_rank = int(r.get("rank", 0))
		my_total = int(r.get("total", 0))
		if current == "online":
			update_rating_label()


# ---------- Задания дня ----------
func _build_missions() -> void:
	var s := _screen("missions")
	var v := UI.center_box(s, 22)
	v.add_child(UI.label("Задания дня 🎯", 50, Color.WHITE, UI.F_BLACK))
	renew_l = UI.label("", 25, Color(1, 1, 1, 0.55), UI.F_REG)
	v.add_child(renew_l)
	mis_box = VBoxContainer.new()
	mis_box.add_theme_constant_override("separation", 16)
	v.add_child(UI.centered(mis_box))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	v.add_child(gap)
	keys_l = UI.label("", 44, BB.C_GOLD, UI.F_BLACK)
	v.add_child(keys_l)
	chest_btn = UI.big_button("🎁 Открыть сундук", "новый стиль, эффект или фон", BB.C_GOLD)
	chest_btn.pressed.connect(open_chest)
	v.add_child(UI.centered(chest_btn))
	reward_l = UI.label("", 32, Color.WHITE, UI.F_BLACK)
	reward_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reward_l.custom_minimum_size = Vector2(600, 90)
	v.add_child(UI.centered(reward_l))
	_back_button(s, func(): show_screen("menu"))


func open_missions() -> void:
	for ch in mis_box.get_children():
		ch.queue_free()
	for m in Missions.list():
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(600, 0)
		var sb := UI.box(Color(0.31, 0.84, 0.48, 0.3) if m.done else Color(0, 0, 0, 0.22), 26, Vector4(28, 18, 28, 18))
		card.add_theme_stylebox_override("panel", sb)
		mis_box.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 10)
		card.add_child(cv)
		var h := HBoxContainer.new()
		cv.add_child(h)
		var t := UI.label(Missions.text(m), 28, Color.WHITE, UI.F_BOLD, HORIZONTAL_ALIGNMENT_LEFT)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(t)
		h.add_child(UI.label("✓ 🔑" if m.done else "%d/%d" % [m.prog, m.target], 28, BB.C_GOLD if m.done else Color(1, 1, 1, 0.7), UI.F_BLACK))
		if not m.done:
			var bar := ProgressBar.new()
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(0, 14)
			bar.add_theme_stylebox_override("background", UI.box(Color(0, 0, 0, 0.3), 7))
			bar.add_theme_stylebox_override("fill", UI.box(BB.C_YELLOW, 7))
			bar.max_value = m.target
			bar.value = m.prog
			cv.add_child(bar)
	reward_l.text = ""
	_update_chest()
	var now_d := Time.get_datetime_dict_from_system()
	var left: int = (23 - now_d.hour) * 60 + (59 - now_d.minute)
	renew_l.text = tr("Новые задания через %d ч %d мин") % [left / 60, left % 60]
	show_screen("missions")


func _update_chest() -> void:
	var k := Missions.keys
	keys_l.text = "🔑 %d / %d" % [mini(k, Missions.KEYS_PER_CHEST), Missions.KEYS_PER_CHEST] + ("  (+%d)" % (k - Missions.KEYS_PER_CHEST) if k > Missions.KEYS_PER_CHEST else "")
	if reward_l.text == "" and Missions.chest_pool().any(func(x): return x.rare):
		reward_l.text = tr("Редкая награда выпадет не позже чем через %d сундуков") % Missions.rare_in()
	chest_btn.disabled = not Missions.chest_ready()
	chest_btn.modulate.a = 1.0 if Missions.chest_ready() else 0.55


func open_chest() -> void:
	var r := Missions.open_chest()
	if r.is_empty():
		return
	var c := chest_btn.get_global_rect().get_center()
	chest_btn.pivot_offset = chest_btn.size * 0.5
	var tw := chest_btn.create_tween()
	tw.tween_property(chest_btn, "scale", Vector2.ONE * 1.15, 0.12)
	tw.tween_property(chest_btn, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)
	for k in 8:
		fx.burst(c, BB.COLORS[k], 6, k * 0.04, "confetti")
	Audio.sfx("skin")
	Audio.buzz([30, 40, 80])
	reward_l.text = ""
	if r.kind == "":
		reward_l.text = tr("Ты уже собрал всё! 🏆")
	else:
		show_reward(r)       # награду показываем значком на отдельном экране, а не строкой текста
	_update_chest()


# ---------- Экран награды из сундука ----------
func _build_reward() -> void:
	reward_root = Control.new()
	reward_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reward_root.mouse_filter = Control.MOUSE_FILTER_STOP
	reward_root.visible = false
	reward_root.z_index = 27
	reward_root.gui_input.connect(func(e: InputEvent):
		var tap: bool = (e is InputEventMouseButton and e.pressed) or (e is InputEventScreenTouch and e.pressed)
		if tap and Time.get_ticks_msec() - _reward_at > 450:
			close_reward())
	add_child(reward_root)


## Показать награду r = {kind, id, name, rare}: значок в лучах над сундуком, название и кнопка «Надеть»
func show_reward(r: Dictionary) -> void:
	for ch in reward_root.get_children():
		ch.queue_free()
	_reward = r
	_reward_at = Time.get_ticks_msec()
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.04, 0.12, 0.92)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reward_root.add_child(dim)
	# Всё содержимое — в столбце 720×1000 по центру экрана
	var box := Control.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.offset_left = -360
	box.offset_right = 360
	box.offset_top = -500
	box.offset_bottom = 500
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reward_root.add_child(box)
	var rare: bool = r.get("rare", false)
	var center := Vector2(360, 300)
	var rays := Widgets.RewardRays.new(rare)
	rays.position = center
	box.add_child(rays)
	var icon := Widgets.RewardIcon.new(r)
	icon.position = center - icon.size * 0.5
	icon.pivot_offset = icon.size * 0.5
	box.add_child(icon)
	var caption: String = {"skin": "Новый стиль блоков", "effect": "Новый эффект", "theme": "Новый фон", "board": "Новый фон поля"}[r.kind]
	var y := 480.0
	if rare:
		_reward_label(box, tr("✨ Редкая награда! ✨"), 64, 30, BB.C_GOLD, UI.F_BLACK)
	_reward_label(box, tr(caption), y, 26, BB.C_GOLD, UI.F_BOLD)
	_reward_label(box, tr(r.name), y + 38, 50, Color.WHITE, UI.F_BLACK)
	var chest := _reward_label(box, "🎁", 610, 150, Color.WHITE, UI.F_REG)
	chest.pivot_offset = Vector2(360, 190)
	var use := UI.button("Надеть" if r.kind == "skin" else "Включить", BB.C_GOLD, BB.C_INK, 32, Vector2(440, 84))
	use.position = Vector2(140, 840)
	use.size = Vector2(440, 84)
	use.pressed.connect(func():
		use_reward()
		close_reward())
	box.add_child(use)
	_reward_label(box, tr("Нажми в любом месте, чтобы закрыть"), 944, 22, Color(1, 1, 1, 0.5), UI.F_BOLD)
	reward_root.visible = true
	# Появление: сундук подпрыгивает, значок вылетает из него и встаёт в круг
	reward_root.modulate.a = 0.0
	icon.scale = Vector2.ONE * 0.15
	icon.position.y += 380
	var tw := reward_root.create_tween().set_parallel(true)
	tw.tween_property(reward_root, "modulate:a", 1.0, 0.15)
	tw.tween_property(icon, "position:y", center.y - icon.size.y * 0.5, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.1)
	tw.tween_property(icon, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.1)
	var ct := chest.create_tween()
	ct.tween_property(chest, "scale", Vector2(1.18, 0.86), 0.1)
	ct.tween_property(chest, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var at: Vector2 = box.get_global_rect().position + center
	for k in 8:
		fx.burst(at, BB.COLORS[k], 6, 0.45 + k * 0.03, "confetti")
	if rare:
		for k in 8:
			fx.burst(at, BB.C_GOLD, 8, 0.6 + k * 0.05, "stars")


func _reward_label(box: Control, text: String, y: float, size: int, col: Color, font: Font) -> Label:
	var l := UI.label(text, size, col, font)
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # текст уже переведён
	l.position = Vector2(0, y)
	l.size = Vector2(720, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(l)
	return l


## Включить то, что выпало из сундука (кнопка на экране награды)
func use_reward() -> void:
	var r := _reward
	match r.get("kind", ""):
		"skin":
			select_skin(BB.skin_index(r.id))
		"effect":
			Save.effect = r.id
		"theme":
			Save.bg_theme = r.id
			queue_redraw()
		"board":
			Save.board_style = r.id
	_coll_sig = ""           # страница коллекции пересоберётся с новым выбором
	toast(tr("Выбрано: %s") % tr(r.get("name", "")))


func close_reward() -> void:
	reward_root.visible = false
	for ch in reward_root.get_children():
		ch.queue_free()


# ---------- Друзья ----------
const INVITE_NO := {"offline": "Друг не в сети", "busy": "Друг сейчас в бою", "declined": "Друг отказался от боя",
	"noAnswer": "Друг не ответил", "notFriend": "Сначала добавь его в друзья"}
const FRIEND_ERR := {"notFound": "Игрока с таким ником нет", "self": "Это твой собственный ник",
	"already": "Он уже у тебя в друзьях", "full": "Список друзей заполнен"}


func _build_friends() -> void:
	var s := _screen("friends")
	var sc := ScrollContainer.new()
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 16)
	sc.add_child(v)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 100)
	v.add_child(sp)
	v.add_child(UI.label("Друзья 👥", 50, Color.WHITE, UI.F_BLACK))
	v.add_child(UI.label("Добавь друга по нику и зови его в бой", 24, Color(1, 1, 1, 0.6), UI.F_REG))
	var row := UI.hrow(v, 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	fr_in = LineEdit.new()
	fr_in.placeholder_text = "Ник друга"
	fr_in.max_length = 16
	fr_in.alignment = HORIZONTAL_ALIGNMENT_CENTER
	fr_in.custom_minimum_size = Vector2(380, 80)
	fr_in.text_submitted.connect(func(_t: String): friend_request("friendAdd", fr_in.text))
	row.add_child(fr_in)
	var add := UI.button("Добавить", BB.C_YELLOW, BB.C_INK, 28, Vector2(220, 80))
	add.pressed.connect(func(): friend_request("friendAdd", fr_in.text))
	row.add_child(add)
	fr_status = UI.label("", 24, Color(1, 1, 1, 0.75), UI.F_BOLD)
	fr_status.custom_minimum_size = Vector2(0, 34)
	v.add_child(fr_status)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0.22), 30, Vector4(12, 14, 12, 14)))
	panel.custom_minimum_size = Vector2(660, 0)
	v.add_child(UI.centered(panel))
	fr_list = VBoxContainer.new()
	fr_list.add_theme_constant_override("separation", 6)
	panel.add_child(fr_list)
	var bottom := Control.new()
	bottom.custom_minimum_size = Vector2(0, 80)
	v.add_child(bottom)
	_back_button(s, open_online)
	# Окно вызова на бой — поверх любого экрана
	invite_root = Control.new()
	invite_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	invite_root.visible = false
	invite_root.z_index = 26
	add_child(invite_root)
	invite_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.05, 0.12, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	invite_root.add_child(dim)
	var iv := UI.center_box(invite_root, 22)
	invite_av = Widgets.AvatarView.new(150)
	iv.add_child(UI.centered(invite_av))
	invite_text = UI.label("", 40, Color.WHITE, UI.F_BLACK)
	invite_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	invite_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	invite_text.custom_minimum_size = Vector2(600, 0)
	iv.add_child(UI.centered(invite_text))
	iv.add_child(UI.label("Бой с другом — без рейтинга", 24, Color(1, 1, 1, 0.6), UI.F_REG))
	var ir := UI.hrow(iv, 20)
	ir.alignment = BoxContainer.ALIGNMENT_CENTER
	var no := UI.button("Отказаться", Color(1, 1, 1, 0.14), Color.WHITE, 30, Vector2(240, 88))
	no.pressed.connect(func(): answer_invite(false))
	ir.add_child(no)
	var yes := UI.button("⚔ В бой!", BB.C_YELLOW, BB.C_INK, 32, Vector2(260, 88))
	yes.pressed.connect(func(): answer_invite(true))
	ir.add_child(yes)


func open_friends() -> void:
	show_screen("friends")
	fr_status.text = ""
	friend_request("friends", "")


## Запрос к серверу: список друзей, добавить или убрать (ответ один и тот же — свежий список)
func friend_request(kind: String, nick: String) -> void:
	fr_tok += 1
	var tok := fr_tok
	var want := nick.strip_edges().substr(0, 16)
	if kind == "friendAdd" and want == "":
		return
	fr_status.text = tr("Загружаем…")
	var r: Dictionary = await Net.request(Save.server, {"t": kind, "id": Save.player_id, "name": want}, "friends", 5.0)
	if tok != fr_tok or current != "friends":
		return
	if r.is_empty():
		fr_status.text = tr("Нет связи с сервером")
		return
	var err := str(r.get("err", ""))
	fr_status.text = tr(FRIEND_ERR.get(err, "")) if err != "" else ""
	if kind == "friendAdd" and err == "":
		fr_in.text = ""
		Audio.sfx("record")
	show_friends(r)


## Список друзей по рейтингу вместе с собой — «таблица среди своих»
func show_friends(r: Dictionary) -> void:
	for ch in fr_list.get_children():
		ch.queue_free()
	var rows: Array = (r.get("list", []) as Array).duplicate() if r.get("list") is Array else []
	var me = r.get("me")
	if me is Dictionary:
		var mine: Dictionary = me.duplicate()
		mine.you = true
		rows.append(mine)
	rows.sort_custom(func(x, y): return int(x.get("rating", 0)) > int(y.get("rating", 0)))
	if rows.size() <= 1:
		fr_status.text = tr("Пока никого. Ник друга виден у него в онлайн-лобби") if fr_status.text == "" else fr_status.text
	for k in rows.size():
		var e: Dictionary = rows[k]
		var you: bool = e.get("you", false)
		var nick := str(e.get("name", "?"))
		var plate := PanelContainer.new()
		var sb := UI.box(Color(1, 1, 1, 0.05 if k % 2 == 0 else 0.0), 18, Vector4(10, 8, 10, 8))
		if you:
			sb.bg_color = Color(BB.C_GOLD, 0.16)
			sb.border_color = BB.C_GOLD
			sb.set_border_width_all(3)
		plate.add_theme_stylebox_override("panel", sb)
		fr_list.add_child(plate)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		plate.add_child(row)
		var n := UI.label(str(k + 1), 24, Color(1, 1, 1, 0.6), UI.F_BLACK)
		n.custom_minimum_size = Vector2(40, 0)
		n.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		row.add_child(n)
		var av: Dictionary = e.get("av", {}) if e.get("av") is Dictionary else {}
		var avv := Widgets.AvatarView.new(52)
		avv.set_avatar(int(av.get("a", 0)), str(av.get("f", "none")))
		row.add_child(avv)
		var info := VBoxContainer.new()
		info.add_theme_constant_override("separation", -2)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(info)
		var nm := UI.label(nick, 26, BB.C_GOLD if you else Color.WHITE, UI.F_BLACK, HORIZONTAL_ALIGNMENT_LEFT)
		nm.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		nm.clip_text = true
		info.add_child(nm)
		var rt := int(e.get("rating", 0))
		var on: bool = e.get("online", false)
		var busy: bool = e.get("busy", false)
		var state := tr("это ты") if you else (tr("в бою") if busy else (tr("в сети") if on else tr("не в сети")))
		var st := UI.label("%s %d  ·  %s" % [BB.league(rt)[2], rt, state], 21, Color("7dffa0") if on and not you else Color(1, 1, 1, 0.55), UI.F_BOLD, HORIZONTAL_ALIGNMENT_LEFT)
		st.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		info.add_child(st)
		if you:
			continue
		var fight := UI.button("⚔", BB.C_YELLOW if on and not busy else Color(1, 1, 1, 0.1), BB.C_INK, 30, Vector2(84, 64))
		fight.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		fight.disabled = not on or busy
		fight.pressed.connect(func(): invite_friend(nick))
		row.add_child(fight)
		var del := UI.button("✕", Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.6), 24, Vector2(60, 64))
		del.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		del.pressed.connect(func(): friend_request("friendDel", nick))
		row.add_child(del)


## Вызвать друга: сервер создаёт комнату и зовёт его; дальше — обычное ожидание соперника
func invite_friend(nick: String) -> void:
	if not Net.is_open():
		fr_status.text = tr("Нет связи с сервером")
		return
	Audio.sfx("click")
	Net.send({"t": "invite", "name": nick, "av": Missions.av_info(), "ver": BB.BUILD})


## Пришёл вызов от друга. В онлайн-бою отвечаем «занят», иначе показываем окно поверх экрана.
func _on_invited(m: Dictionary) -> void:
	var code := str(m.get("code", ""))
	if code == "" or invite_root.visible or (current == "game" and game.mode == "online" and not game.duel.is_empty()):
		Net.send({"t": "inviteNo", "code": code, "why": "busy"})
		return
	invite_code = code
	var av: Dictionary = m.get("av", {}) if m.get("av") is Dictionary else {}
	invite_av.set_avatar(int(av.get("a", 0)), str(av.get("f", "none")))
	invite_text.text = tr("%s зовёт в бой ⚔") % str(m.get("from", "?")).substr(0, 16)
	invite_root.visible = true
	invite_root.modulate.a = 0.0
	invite_root.create_tween().tween_property(invite_root, "modulate:a", 1.0, 0.2)
	Audio.sfx("record")
	Audio.buzz([40, 60, 40])
	# Без ответа за 20 секунд — считаем отказом
	get_tree().create_timer(20.0).timeout.connect(func():
		if invite_root.visible and invite_code == code:
			answer_invite(false))


func answer_invite(yes: bool) -> void:
	invite_root.visible = false
	var code := invite_code
	invite_code = ""
	if code == "":
		return
	if not yes:
		Net.send({"t": "inviteNo", "code": code, "why": "declined"})
		return
	if current == "game":
		game.leave_game()
	Net.send({"t": "join", "code": code, "name": Save.player_name, "id": Save.player_id, "av": Missions.av_info(), "ver": BB.BUILD})


# ---------- Профиль: аватар, рамка, звание, награды за уровень ----------
func _build_profile() -> void:
	var s := _screen("profile")
	var sc := ScrollContainer.new()
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 18)
	sc.add_child(v)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 110)
	v.add_child(sp)
	prof_av = Widgets.AvatarView.new(180)
	v.add_child(UI.centered(prof_av))
	prof_title = UI.label("", 40, Color.WHITE, UI.F_BLACK)
	prof_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	v.add_child(prof_title)
	var xr := UI.hrow(v, 18)
	xr.alignment = BoxContainer.ALIGNMENT_CENTER
	prof_bar = ProgressBar.new()
	prof_bar.show_percentage = false
	prof_bar.custom_minimum_size = Vector2(330, 18)
	prof_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prof_bar.add_theme_stylebox_override("background", UI.box(Color(1, 1, 1, 0.16), 9))
	prof_bar.add_theme_stylebox_override("fill", UI.box(BB.C_GOLD, 9))
	xr.add_child(prof_bar)
	prof_xp = UI.label("", 26, Color(1, 1, 1, 0.75), UI.F_BOLD)
	prof_xp.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	xr.add_child(prof_xp)
	v.add_child(UI.label("Аватар", 36, Color.WHITE, UI.F_BLACK))
	prof_avatars = GridContainer.new()
	prof_avatars.columns = 5
	prof_avatars.add_theme_constant_override("h_separation", 14)
	prof_avatars.add_theme_constant_override("v_separation", 14)
	v.add_child(UI.centered(prof_avatars))
	v.add_child(UI.label("Рамка", 36, Color.WHITE, UI.F_BLACK))
	prof_frames = HBoxContainer.new()
	prof_frames.add_theme_constant_override("separation", 14)
	v.add_child(UI.centered(prof_frames))
	v.add_child(UI.label("Награды за уровень", 36, Color.WHITE, UI.F_BLACK))
	v.add_child(UI.label("За каждый уровень — ключ 🔑, а ещё:", 24, Color(1, 1, 1, 0.6), UI.F_REG))
	prof_track = VBoxContainer.new()
	prof_track.add_theme_constant_override("separation", 12)
	v.add_child(UI.centered(prof_track))
	var bottom := Control.new()
	bottom.custom_minimum_size = Vector2(0, 80)
	v.add_child(bottom)
	_back_button(s, func(): show_screen("menu"))


func open_profile() -> void:
	var li := Missions.level_info()
	var lvl: int = li.level
	# Сбрасываем выбор, если рамка или аватар оказались недоступны (например, после переноса прогресса)
	if BB.AVATARS[Save.avatar][1] > lvl:
		Save.avatar = 0
	if not BB.FRAMES.any(func(f): return f[0] == Save.frame and f[2] <= lvl):
		Save.frame = "none"
	prof_av.set_avatar(Save.avatar, Save.frame)
	prof_title.text = "%s · %s" % [tr("Ур. %d") % lvl, tr(BB.title_for(lvl))]
	prof_bar.max_value = li.need
	prof_bar.value = li.cur
	prof_xp.text = "%d / %d" % [li.cur, li.need]
	for ch in prof_avatars.get_children():
		ch.queue_free()
	for i in BB.AVATARS.size():
		var open: bool = BB.AVATARS[i][1] <= lvl
		prof_avatars.add_child(_pick_card(i, "none", open, i == Save.avatar, tr("Ур. %d") % BB.AVATARS[i][1], func():
			Save.avatar = i
			open_profile()))
	for ch in prof_frames.get_children():
		ch.queue_free()
	for f in BB.FRAMES:
		var open: bool = f[2] <= lvl
		var id: String = f[0]
		prof_frames.add_child(_pick_card(Save.avatar, id, open, id == Save.frame, tr("Ур. %d") % f[2], func():
			Save.frame = id
			open_profile()))
	for ch in prof_track.get_children():
		ch.queue_free()
	var shown := 0
	for l in range(lvl + 1, lvl + 60):
		var rw := BB.level_rewards(l)
		if rw.is_empty():
			continue
		var parts := []
		for r in rw:
			parts.append(tr(r[1]) % tr(r[2]) if str(r[1]).contains("%s") else "%s %s" % [r[0], tr(r[1])])
		var row := PanelContainer.new()
		row.custom_minimum_size = Vector2(600, 0)
		row.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0.22), 22, Vector4(24, 14, 24, 14)))
		var h := UI.hrow(row, 18)
		var ll := UI.label(tr("Ур. %d") % l, 28, BB.C_GOLD, UI.F_BLACK)
		ll.custom_minimum_size = Vector2(120, 0)
		ll.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		h.add_child(ll)
		var tl := UI.label(", ".join(parts), 25, Color.WHITE, UI.F_BOLD, HORIZONTAL_ALIGNMENT_LEFT)
		tl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(tl)
		prof_track.add_child(row)
		shown += 1
		if shown >= 6:
			break
	show_screen("profile")


## Карточка выбора аватара или рамки: закрытая показывает уровень, с которого откроется
func _pick_card(avatar: int, frame: String, open: bool, current: bool, lock_text: String, cb: Callable) -> Control:
	var card := PanelContainer.new()
	var sb := UI.box(Color(0, 0, 0, 0.22), 24, Vector4(10, 10, 10, 8))
	if current:
		sb.border_color = BB.C_GOLD
		sb.set_border_width_all(4)
	card.add_theme_stylebox_override("panel", sb)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 2)
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(cv)
	var av := Widgets.AvatarView.new(92)
	av.set_avatar(avatar, frame, not open)
	cv.add_child(UI.centered(av))
	var l := UI.label("" if open else lock_text, 18, Color(1, 1, 1, 0.6), UI.F_BOLD)
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.custom_minimum_size = Vector2(0, 24)
	cv.add_child(l)
	if open:
		_selectable(card, cb)
	return card


# ---------- Копия прогресса: код восстановления ----------
func _build_backup() -> void:
	var s := _screen("backup")
	var v := UI.center_box(s, 20)
	v.add_child(UI.label("Сохранение прогресса ☁️", 46, Color.WHITE, UI.F_BLACK))
	bk_note = UI.label("", 25, Color(1, 1, 1, 0.65), UI.F_REG)
	bk_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bk_note.custom_minimum_size = Vector2(600, 0)
	v.add_child(UI.centered(bk_note))
	bk_code_l = UI.label("", 50, BB.C_GOLD, UI.F_BLACK)
	bk_code_l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	v.add_child(bk_code_l)
	bk_get = UI.big_button("Получить код", "нужен интернет", BB.C_GOLD)
	bk_get.pressed.connect(func(): do_backup(true))
	v.add_child(UI.centered(bk_get))
	bk_copy = UI.button("📋 Скопировать код", Color(1, 1, 1, 0.14), Color.WHITE, 26, Vector2(0, 66))
	_pad(bk_copy, 28)
	bk_copy.pressed.connect(func():
		DisplayServer.clipboard_set(str(Save.get_v("backup_code", "")))
		toast(tr("Код скопирован. Сохрани его там, где не потеряешь")))
	v.add_child(UI.centered(bk_copy))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 26)
	v.add_child(gap)
	v.add_child(UI.label("Вернуть прогресс по коду", 30, Color.WHITE, UI.F_BLACK))
	bk_in = LineEdit.new()
	bk_in.placeholder_text = "XXXX-XXXX-XXXX"
	bk_in.alignment = HORIZONTAL_ALIGNMENT_CENTER
	bk_in.max_length = 20
	bk_in.custom_minimum_size = Vector2(440, 84)
	bk_in.add_theme_font_size_override("font_size", 34)
	bk_in.text_changed.connect(func(_t: String): _restore_armed = "")
	v.add_child(UI.centered(bk_in))
	bk_restore = UI.button("Вернуть прогресс", Color(1, 1, 1, 0.14), Color.WHITE, 28, Vector2(360, 76))
	bk_restore.pressed.connect(do_restore)
	v.add_child(UI.centered(bk_restore))
	bk_status = UI.label("", 25, Color(1, 1, 1, 0.75), UI.F_REG)
	bk_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bk_status.custom_minimum_size = Vector2(600, 70)
	v.add_child(UI.centered(bk_status))
	# Ссылка на политику конфиденциальности: Google Play требует, чтобы она была и в самой игре
	var priv := UI.button("Политика конфиденциальности", Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.6), 22, Vector2(0, 52))
	priv.pressed.connect(func(): OS.shell_open(BB.PRIVACY_URL))
	v.add_child(UI.centered(priv))
	_back_button(s, func(): show_screen("menu"))


func open_backup() -> void:
	_restore_armed = ""
	bk_in.text = ""
	bk_status.text = ""
	_refresh_backup()
	show_screen("backup")


func _refresh_backup() -> void:
	var code := str(Save.get_v("backup_code", ""))
	bk_code_l.text = code
	bk_code_l.visible = code != ""
	bk_copy.visible = code != ""
	bk_get.visible = code == ""
	bk_restore.text = tr("Вернуть прогресс")
	if code == "":
		bk_note.text = tr("Получи код восстановления. С ним прогресс, коллекцию и рейтинг можно вернуть на другом телефоне или после переустановки игры.")
	else:
		bk_note.text = tr("Твой код восстановления. Запиши его и никому не показывай: с ним можно забрать весь прогресс. Копия обновляется сама, пока есть интернет.")


## Отправить копию прогресса на сервер. loud — по кнопке: показываем результат
func do_backup(loud := false) -> void:
	if _bk_busy:
		return
	_bk_busy = true
	if loud:
		bk_status.text = tr("Сохраняем…")
	var r: Dictionary = await Net.request(Save.server, {"t": "backup", "id": Save.player_id, "data": JSON.stringify(Save.export_all())}, "backupOk", 6.0)
	_bk_busy = false
	if r.is_empty():
		if loud:
			bk_status.text = tr("Не получилось: нет интернета или сервер недоступен")
		return
	Save.set_v("backup_code", str(r.get("code", "")))
	Save.set_v("backup_at", Time.get_unix_time_from_system())
	if loud:
		bk_status.text = ""
		Audio.sfx("record")
		_refresh_backup()


## Копия обновляется сама: не чаще раза в 5 минут и только если код уже получен
func auto_backup() -> void:
	if Save.get_v("backup_code", "") == "" or "--test-save" in OS.get_cmdline_user_args():
		return
	if Time.get_unix_time_from_system() - float(Save.get_v("backup_at", 0)) < 300:
		return
	do_backup(false)


## Вернуть прогресс по коду. Первое нажатие спрашивает подтверждение: текущий прогресс заменится
func do_restore() -> void:
	# Код можно ввести как угодно: строчными, с пробелами или без дефисов
	var rx := RegEx.create_from_string("[^A-Z0-9]")
	var code := rx.sub(bk_in.text.to_upper(), "", true)
	if code.length() != 12:
		bk_status.text = tr("Введи код целиком: 12 букв и цифр")
		return
	if _restore_armed != code:
		_restore_armed = code
		bk_restore.text = tr("Да, заменить прогресс")
		bk_status.text = tr("Прогресс на этом телефоне будет заменён сохранённым. Нажми ещё раз, чтобы подтвердить.")
		return
	bk_status.text = tr("Загружаем…")
	var r: Dictionary = await Net.request(Save.server, {"t": "restore", "code": code}, "restoreData", 6.0)
	_restore_armed = ""
	bk_restore.text = tr("Вернуть прогресс")
	if r.is_empty():
		bk_status.text = tr("Не получилось: нет интернета или сервер недоступен")
		return
	if r.has("err"):
		bk_status.text = tr("Слишком много попыток. Попробуй через час") if r.err == "tooMany" else tr("Такого кода нет. Проверь буквы и цифры")
		return
	var d = JSON.parse_string(str(r.get("data", "")))
	if not (d is Dictionary) or not d.has("pid"):
		bk_status.text = tr("Копия повреждена, прогресс не изменён")
		return
	Save.import_all(d)
	# Код, которым восстановились, остаётся кодом этого телефона: копия продолжит обновляться
	Save.set_v("backup_code", "%s-%s-%s" % [code.substr(0, 4), code.substr(4, 4), code.substr(8, 4)])
	Save.set_v("backup_at", Time.get_unix_time_from_system())
	Net.close()
	I18N.apply(I18N.current())
	if get_tree().current_scene == self:
		# Перезапускаем игру, чтобы все экраны прочитали новый прогресс
		get_tree().reload_current_scene()
	else:
		show_screen("menu")   # проверочные сцены: главный экран вложен в сцену теста


# ---------- Награда за вход ----------
func _build_login() -> void:
	login_root = Control.new()
	login_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	login_root.mouse_filter = Control.MOUSE_FILTER_STOP
	login_root.visible = false
	login_root.z_index = 25
	add_child(login_root)
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.05, 0.12, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	login_root.add_child(dim)
	var v := UI.center_box(login_root, 24)
	v.add_child(UI.label("Награда за вход 🎁", 50, Color.WHITE, UI.F_BLACK))
	v.add_child(UI.label("Заходи каждый день — на 7-й день целый сундук", 25, Color(1, 1, 1, 0.6), UI.F_REG))
	login_grid = GridContainer.new()
	login_grid.columns = 4
	login_grid.add_theme_constant_override("h_separation", 14)
	login_grid.add_theme_constant_override("v_separation", 14)
	v.add_child(UI.centered(login_grid))
	login_btn = UI.big_button("Забрать", "", BB.C_GOLD)
	login_btn.pressed.connect(claim_login)
	v.add_child(UI.centered(login_btn))


func open_login() -> void:
	var st := Missions.login_state()
	for ch in login_grid.get_children():
		ch.queue_free()
	for d in Missions.LOGIN_REWARDS.size():
		var today: bool = d == st.n and st.can
		var got: bool = d < st.n or (d == st.n and not st.can)
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(146, 146)
		var bg := Color(0.31, 0.84, 0.48, 0.35) if got else (Color(BB.C_GOLD, 0.9) if today else Color(1, 1, 1, 0.1))
		card.add_theme_stylebox_override("panel", UI.box(bg, 26, Vector4(8, 12, 8, 12)))
		login_grid.add_child(card)
		var cv := VBoxContainer.new()
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		cv.add_theme_constant_override("separation", 2)
		card.add_child(cv)
		var ink := BB.C_INK if today else Color.WHITE
		var dl := UI.label(tr("День %d") % (d + 1), 22, Color(ink, 0.75), UI.F_BOLD)
		dl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		cv.add_child(dl)
		var last: bool = d == Missions.LOGIN_REWARDS.size() - 1
		var rl := UI.label("✓" if got else ("🎁" if last else "🔑"), 46, ink, UI.F_BLACK)
		rl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		cv.add_child(rl)
		var kl := UI.label("×%d" % Missions.LOGIN_REWARDS[d], 24, ink, UI.F_BLACK)
		kl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		cv.add_child(kl)
	login_root.visible = true
	login_root.modulate.a = 0.0
	login_root.create_tween().tween_property(login_root, "modulate:a", 1.0, 0.25)


func claim_login() -> void:
	var k := Missions.claim_login()
	login_root.visible = false
	if k <= 0:
		return
	var c := size * Vector2(0.5, 0.45)
	for i in 8:
		fx.burst(c, BB.COLORS[i], 6, i * 0.04, "confetti")
	Audio.sfx("skin")
	Audio.buzz([30, 40, 80])
	toast(tr("Награда за вход: 🔑×%d") % k + ("\n" + tr("Сундук готов — открой его в заданиях!") if Missions.chest_ready() else ""))
	update_menu()


# ---------- Онлайн-лобби ----------
func _build_online() -> void:
	var s := _screen("online")
	var v := UI.center_box(s, 22)
	var t := UI.label("Онлайн-бой 🌐", 54, Color.WHITE, UI.F_BLACK)
	v.add_child(t)
	v.add_child(UI.label("3 минуты — у кого больше очков", 28, Color(1, 1, 1, 0.65), UI.F_REG))
	name_in = LineEdit.new()
	name_in.placeholder_text = "Твоё имя"
	name_in.max_length = 16
	name_in.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_in.custom_minimum_size = Vector2(470, 0)
	v.add_child(UI.centered(name_in))
	name_note = UI.label("", 23, Color(1, 1, 1, 0.6), UI.F_BOLD)
	name_note.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	v.add_child(name_note)
	name_in.text_changed.connect(func(_t: String): check_name())

	lobby_main = VBoxContainer.new()
	lobby_main.add_theme_constant_override("separation", 20)
	v.add_child(lobby_main)
	rating_l = UI.label("", 30, Color.WHITE, UI.F_BLACK)
	lobby_main.add_child(rating_l)
	place_l = UI.label("", 26, BB.C_GOLD, UI.F_BOLD)
	place_l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lobby_main.add_child(place_l)
	season_l = UI.label("", 23, Color(1, 1, 1, 0.6), UI.F_REG)
	season_l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lobby_main.add_child(season_l)
	week_l = UI.label("", 23, Color(1, 1, 1, 0.6), UI.F_REG)
	week_l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lobby_main.add_child(week_l)
	var quick := UI.big_button("⚡ Быстрый бой", "соперник по рейтингу", BB.C_YELLOW)
	quick.pressed.connect(quick_match)
	lobby_main.add_child(UI.centered(quick))
	lobby_main.add_child(UI.label("или с другом — без рейтинга", 25, Color(1, 1, 1, 0.5), UI.F_REG))
	var top_btn := UI.button("🏆 Лучшие", Color(1, 1, 1, 0.12), Color.WHITE, 26, Vector2(0, 62))
	_pad(top_btn, 28)
	top_btn.pressed.connect(open_top)
	var soc := UI.hrow(lobby_main, 14)
	soc.alignment = BoxContainer.ALIGNMENT_CENTER
	soc.add_child(top_btn)
	var fr_btn := UI.button("👥 Друзья", Color(1, 1, 1, 0.12), Color.WHITE, 26, Vector2(0, 62))
	_pad(fr_btn, 28)
	fr_btn.pressed.connect(open_friends)
	soc.add_child(fr_btn)
	var create := UI.button("Создать комнату", Color(1, 1, 1, 0.16), Color.WHITE, 30, Vector2(470, 84))
	create.pressed.connect(create_room)
	lobby_main.add_child(UI.centered(create))
	var jr := UI.hrow(lobby_main, 16)
	code_in = LineEdit.new()
	code_in.placeholder_text = "Код"
	code_in.max_length = 4
	code_in.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_in.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	code_in.custom_minimum_size = Vector2(270, 0)
	code_in.add_theme_font_size_override("font_size", 40)
	code_in.text_changed.connect(func(txt: String):
		var digits := ""
		for ch in txt:
			if ch >= "0" and ch <= "9":
				digits += ch
		if digits != txt:
			code_in.text = digits
			code_in.caret_column = digits.length())
	code_in.text_submitted.connect(func(_t): join_room())
	jr.add_child(code_in)
	var join := UI.button("Войти", Color(1, 1, 1, 0.16), Color.WHITE, 30, Vector2(184, 84))
	join.pressed.connect(join_room)
	jr.add_child(join)

	lobby_wait = VBoxContainer.new()
	lobby_wait.add_theme_constant_override("separation", 18)
	lobby_wait.visible = false
	v.add_child(lobby_wait)
	lobby_wait.add_child(UI.label("КОД КОМНАТЫ", 25, Color(1, 1, 1, 0.65), UI.F_BOLD))
	big_code = UI.label("----", 115, BB.C_GOLD, UI.F_BLACK)
	UI.shadow(big_code, 9)
	lobby_wait.add_child(big_code)
	wait_label = UI.label("Ждём соперника", 31, Color(1, 1, 1, 0.85), UI.F_BOLD)
	lobby_wait.add_child(wait_label)
	wait_note = UI.label("Бой по коду — без рейтинга", 25, Color(1, 1, 1, 0.6), UI.F_REG)
	lobby_wait.add_child(wait_note)
	var share := UI.button("📤 Скопировать для друга", Color(1, 1, 1, 0.14), Color.WHITE, 27, Vector2(0, 74))
	_pad(share, 30)
	share.pressed.connect(share_room)
	lobby_wait.add_child(UI.centered(share))
	var cancel := UI.button("Отмена", Color(1, 1, 1, 0.14), Color.WHITE, 30, Vector2(220, 80))
	cancel.pressed.connect(cancel_search)
	lobby_wait.add_child(UI.centered(cancel))

	# Быстрый бой: поиск соперника
	lobby_search = VBoxContainer.new()
	lobby_search.add_theme_constant_override("separation", 18)
	lobby_search.visible = false
	v.add_child(lobby_search)
	search_l = UI.label("Ищем соперника", 38, Color.WHITE, UI.F_BLACK)
	lobby_search.add_child(search_l)
	search_time_l = UI.label("0:00", 80, BB.C_GOLD, UI.F_BLACK)
	UI.shadow(search_time_l, 8)
	lobby_search.add_child(search_time_l)
	var hint := UI.label("Подбираем игрока с похожим рейтингом", 25, Color(1, 1, 1, 0.6), UI.F_REG)
	lobby_search.add_child(hint)
	bot_offer = UI.button("🤖 Пока сыграть с ботом", Color(1, 1, 1, 0.14), Color.WHITE, 27, Vector2(0, 74))
	_pad(bot_offer, 30)
	bot_offer.pressed.connect(func():
		cancel_search()
		game.start_game("duel"))
	lobby_search.add_child(UI.centered(bot_offer))
	var cancel2 := UI.button("Отмена", Color(1, 1, 1, 0.14), Color.WHITE, 30, Vector2(220, 80))
	cancel2.pressed.connect(cancel_search)
	lobby_search.add_child(UI.centered(cancel2))

	lobby_status = UI.label("", 27, Color("ffb3d9"), UI.F_BOLD)
	lobby_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby_status.custom_minimum_size = Vector2(560, 40)
	v.add_child(UI.centered(lobby_status))

	# Адрес сервера (тот же server.js, что у веб-версии)
	var srow := UI.hrow(v, 12)
	srow.add_child(UI.label("Сервер:", 22, Color(1, 1, 1, 0.45), UI.F_REG))
	server_in = LineEdit.new()
	server_in.custom_minimum_size = Vector2(440, 0)
	server_in.add_theme_font_size_override("font_size", 22)
	server_in.placeholder_text = Save.DEFAULT_SERVER
	server_in.text_changed.connect(func(txt: String): Save.server = txt.strip_edges())
	srow.add_child(server_in)

	_back_button(s, func():
		Net.send({"t": "leave"})
		show_screen("menu"))
	# «Ждём соперника...» — бегущие точки
	var dots := [0]
	var tm := Timer.new()
	tm.wait_time = 0.35
	tm.autostart = true
	tm.timeout.connect(func():
		dots[0] = (dots[0] + 1) % 4
		wait_label.text = (tr("Ждём ответа: %s") % invite_wait if invite_wait != "" else tr("Ждём соперника")) + ".".repeat(dots[0])
		search_l.text = tr("Ищем соперника") + ".".repeat(dots[0])
		if lobby_search.visible:
			var sec := int(now() - search_t0)
			search_time_l.text = "%d:%02d" % [sec / 60, sec % 60]
			bot_offer.visible = sec >= BOT_OFFER_AFTER)
	s.add_child(tm)


func now() -> float:
	return Time.get_ticks_msec() / 1000.0


func open_online() -> void:
	name_in.text = Save.player_name
	server_in.text = Save.server
	code_in.text = ""
	lobby_view("main")
	set_lobby_status("")
	update_rating_label()
	show_screen("online")
	# Лобби и рейтинговые бои — на фоне темы недели (меняется вместе с сезоном)
	var wt := BB.week_theme()
	set_bg([wt[2], wt[3]])
	week_l.text = tr("Тема недели: %s %s") % [wt[1], tr(wt[0])]
	refresh_profile()


## Состояние лобби: "main" — кнопки, "wait" — код комнаты, "search" — быстрый поиск
func lobby_view(state: String) -> void:
	lobby_main.visible = state == "main"
	lobby_wait.visible = state == "wait"
	lobby_search.visible = state == "search"
	name_in.visible = state == "main"
	name_note.visible = state == "main"
	if state == "search":
		search_t0 = now()
		search_time_l.text = "0:00"
		bot_offer.visible = false


func update_rating_label() -> void:
	var g := Save.rated_games
	var l := BB.league(Save.rating)
	rating_l.text = BB.league_text(Save.rating) + ("" if g == 0 else tr("  ·  боёв: %d") % g)
	rating_l.add_theme_color_override("font_color", l[3])
	place_l.text = place_text(my_rank, my_total) if my_total > 0 else ""
	# Сезон: сколько осталось и награда за текущую лигу
	if season.is_empty():
		season_l.text = ""
	else:
		var left := maxi(0, int(season.left) - int(now() - _season_t))
		season_l.text = tr("Сезон: ещё %d д. %d ч  ·  награда за лигу: 🔑×%d") % [left / 86400, left % 86400 / 3600, BB.season_keys(Save.rating)]


## Отложенный результат вызова дня — отправляем, когда сеть появилась (сервер принимает сегодня и вчера)
func flush_daily() -> void:
	var pend := Save.daily_pending
	if pend.is_empty():
		return
	var day := str(pend.get("day", ""))
	if day != BB.today() and day != BB.today(-86400):
		Save.daily_pending = {}   # слишком старый — таблица того дня уже закрыта
		return
	var nm: String = Save.player_name if Save.player_name != "" else tr("Игрок")
	var r: Dictionary = await Net.request(Save.server, {"t": "daily", "id": Save.player_id, "name": nm, "day": day, "score": int(pend.get("score", 0)), "ver": BB.BUILD}, "dailyTop", 5.0)
	if not r.is_empty() and Save.daily_pending.get("day", "") == day:
		Save.daily_pending = {}


## Рейтинг с сервера (тихо, без сообщений об ошибке)
func refresh_profile() -> void:
	var r: Dictionary = await Net.request(Save.server, {"t": "hello", "id": Save.player_id, "name": Save.player_name, "av": Missions.av_info(), "ver": BB.BUILD}, "profile", 4.0)
	if r.is_empty():
		return
	flush_daily()
	Save.rating = int(r.get("rating", Save.rating))
	Save.rated_games = int(r.get("games", Save.rated_games))
	_season_from(r)
	_latest_from(r)
	_place_from(r)
	_name_from(r)
	if current == "online":
		update_rating_label()


# ---------- Статистика и обновления ----------
## Обезличенное событие (запуск, сыгранная партия). Копится на телефоне и уходит, когда есть сеть.
func track(k: String, d := {}) -> void:
	d.k = k
	d.d = BB.today()
	var q: Array = Save.get_v("ev_q", [])
	q.append(d)
	if q.size() > 60:
		q = q.slice(q.size() - 60)
	Save.set_v("ev_q", q)
	flush_events()


func flush_events() -> void:
	var q: Array = Save.get_v("ev_q", [])
	if _ev_busy or q.is_empty():
		return
	_ev_busy = true
	var n := q.size()
	var r: Dictionary = await Net.request(Save.server, {"t": "ev", "id": Save.player_id, "ver": BB.BUILD,
		"plat": OS.get_name(), "lang": I18N.current(), "list": q}, "evAck", 5.0)
	_ev_busy = false
	if r.is_empty():
		return
	var cur: Array = Save.get_v("ev_q", [])
	Save.set_v("ev_q", cur.slice(n))
	_latest_from(r)


## Сервер знает сборку новее нашей — показываем кнопку обновления в меню
func _latest_from(r: Dictionary) -> void:
	var latest := int(r.get("latest", 0))
	if latest > 0 and latest != int(Save.get_v("latest", 0)):
		Save.set_v("latest", latest)
		if current == "menu":
			upd_btn.visible = latest > BB.BUILD


## Сезон из ответа сервера; если прошлый сезон закончился — награда по лиге
func _season_from(r: Dictionary) -> void:
	if r.get("season") is Dictionary:
		season = r.season
		_season_t = now()
	var rw = r.get("reward")
	if rw is Dictionary and str(rw.get("season", "")) != "":
		Net.send({"t": "rewardAck", "season": rw.season})
		if Save.get_v("season_rewarded", "") != str(rw.season):
			Save.set_v("season_rewarded", str(rw.season))
			var k := clampi(int(rw.get("keys", 0)), 0, 10)
			var rating := int(rw.get("rating", 1000))
			var rank := int(rw.get("rank", 0))
			var lines := [tr("🏆 Сезон завершён!"), tr("Твоя лига: %s") % BB.league_text(rating)]
			if rank > 0:
				lines.append(tr("Место в сезоне: %d") % rank)
			# Призы за место: 1-е — стиль «Чемпион», топ-3 — «Чёрная дыра», топ-10 — целый сундук
			var prizes := []
			if rank == 1:
				prizes.append("champion")
			if rank >= 1 and rank <= 3:
				prizes.append("void")
			if rank >= 1 and rank <= 10:
				k += Missions.KEYS_PER_CHEST
			# Приз за лигу: призовой стиль блоков, которого нет в сундуках
			var lp := BB.prize_for_league(rating, Save.got())
			if lp != "":
				prizes.append(lp)
			for id in prizes:
				if not Save.got().has(id):
					Save.add_skin(id)
					lines.append(tr("Призовой стиль: %s") % tr(BB.SKINS[BB.skin_index(id)][1]))
			Missions.keys += k
			lines.append(tr("Ключи: 🔑×%d") % k)
			toast("\n".join(lines))
			Audio.sfx("record")
			update_menu()


func quick_match() -> void:
	if not await ensure_connected():
		return
	Net.send({"t": "quick", "id": Save.player_id, "name": player_name(), "sim": 1, "av": Missions.av_info(), "ver": BB.BUILD})


func cancel_search() -> void:
	Net.send({"t": "cancel"})
	lobby_view("main")
	set_lobby_status("")


func set_lobby_status(t: String) -> void:
	lobby_status.text = t


## Ники уникальны: пока игрок печатает, спрашиваем сервер, свободен ли ник (с паузой после ввода)
func check_name() -> void:
	_name_tok += 1
	var tok := _name_tok
	var want := name_in.text.strip_edges().substr(0, 16)
	name_note.text = ""
	if want == "":
		return
	await get_tree().create_timer(0.7).timeout
	if tok != _name_tok or current != "online":
		return
	var r: Dictionary = await Net.request(Save.server, {"t": "name", "id": Save.player_id, "name": want}, "nameRes", 4.0)
	if tok != _name_tok or r.is_empty():
		return
	if r.get("ok", false):
		# Свободный ник сохраняем сразу и занимаем на сервере. Раньше он запоминался только при входе в бой:
		# ввёл ник, вышел из раздела — и ник пропадал.
		if want != Save.player_name:
			Save.player_name = want
			refresh_profile()
		name_note.text = tr("✓ Ник свободен")
		name_note.add_theme_color_override("font_color", Color("7dffa0"))
	else:
		name_note.text = tr("✗ Ник занят. Свободен: %s") % str(r.get("suggest", ""))
		name_note.add_theme_color_override("font_color", Color("ff9db5"))


## Сервер сообщает ник, под которым игрок записан. Если просили занятый — объясняем, какой выдан взамен.
func _name_from(r: Dictionary) -> void:
	var nm := str(r.get("name", ""))
	if nm == "":
		return
	var refused := str(r.get("nameTaken", ""))
	if refused != "":
		toast(tr("Ник «%s» занят.\nТы играешь как «%s» — сменить можно в поле имени") % [refused, nm])
	if nm != Save.player_name:
		Save.player_name = nm
		if name_in.text.strip_edges() != nm:
			_name_tok += 1   # это не ввод игрока — проверку не запускаем
			name_in.text = nm
			name_note.text = ""


func player_name() -> String:
	var n := name_in.text.strip_edges().substr(0, 16)
	Save.player_name = n
	return n if n != "" else tr("Игрок")


func ensure_connected() -> bool:
	set_lobby_status("Подключаемся…")
	var err: String = await Net.connect_to(Save.server)
	if err == "":
		set_lobby_status("")
		return true
	set_lobby_status("Укажи адрес сервера внизу" if err == "nourl" else "Нет интернета или сервер недоступен.\nБез сети работают Классика, Аркада, вызов дня и бой с ботом 🤖")
	return false


func create_room() -> void:
	if not await ensure_connected():
		return
	Net.send({"t": "create", "name": player_name(), "id": Save.player_id, "av": Missions.av_info(), "ver": BB.BUILD})


func join_room() -> void:
	var code := code_in.text.strip_edges()
	if code.length() != 4:
		set_lobby_status("Введи код из 4 цифр")
		return
	if not await ensure_connected():
		return
	Net.send({"t": "join", "code": code, "name": player_name(), "id": Save.player_id, "av": Missions.av_info(), "ver": BB.BUILD})


func share_room() -> void:
	DisplayServer.clipboard_set(tr("Го в «%s» онлайн! Код комнаты: %s") % [tr(BB.GAME_NAME), lobby_code])
	set_lobby_status("Скопировано — отправь другу")


func _on_net(m: Dictionary) -> void:
	var t := str(m.get("t", ""))
	match t:
		"created":
			lobby_code = str(m.get("code", ""))
			big_code.text = lobby_code
			# Вызов друга: комната создана сервером, ждём его ответа (экран мог быть «Друзья»)
			invite_wait = str(m.get("invite", ""))
			wait_note.text = "Бой с другом — без рейтинга" if invite_wait != "" else "Бой по коду — без рейтинга"
			if current != "online":
				show_screen("online")
			lobby_view("wait")
			set_lobby_status("")
			return
		"invited":
			_on_invited(m)
			return
		"inviteNo":
			invite_wait = ""
			if current == "online":
				lobby_view("main")
				set_lobby_status(tr(INVITE_NO.get(str(m.get("why", "")), "Друг не ответил")))
			return
		"queued":
			Save.rating = int(m.get("rating", Save.rating))
			Save.rated_games = int(m.get("games", Save.rated_games))
			_season_from(m)
			_place_from(m)
			_name_from(m)
			update_rating_label()
			lobby_view("search")
			set_lobby_status("")
			return
		"profile", "dailyTop", "topList", "evAck", "backupOk", "restoreData", "nameRes", "friends":
			return   # ответы на запросы (Net.request)
		"error":
			# Сборка старее, чем сервер пускает в бои (другие правила очков): зовём обновиться
			var old_build := str(m.get("code", "")) == "update"
			if old_build:
				_latest_from({"latest": maxi(int(m.get("min", 0)), BB.BUILD + 1)})
			if current == "online":
				lobby_view("main")
				set_lobby_status(tr("Обнови игру") if old_build else tr(str(m.get("msg", "Ошибка"))))
			return
	if game.on_net(m):
		return
	if current == "online":
		if t == "oppLeft":
			lobby_view("main")
			set_lobby_status("Соперник отключился")
		elif t == "closed":
			lobby_view("main")
			set_lobby_status("Связь с сервером потеряна")


# ---------- Отсчёт 3-2-1 ----------
func countdown(n: int, done: Callable, alive: Callable) -> void:
	if not alive.call():
		return
	clear_countdown()
	cd_label = UI.label(str(n) if n > 0 else "Старт!", 200 if n > 0 else 115, BB.C_GOLD, UI.F_BLACK)
	UI.shadow(cd_label, 14)
	cd_label.z_index = 35
	add_child(cd_label)
	cd_label.reset_size()
	var sz := cd_label.size
	cd_label.position = Vector2(size.x * 0.5, size.y * 0.42) - sz * 0.5
	cd_label.pivot_offset = sz * 0.5
	cd_label.scale = Vector2.ONE * 2.2
	cd_label.modulate.a = 0.0
	var l := cd_label
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.22).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 1.0, 0.22)
	tw.tween_interval(0.5)
	tw.tween_property(l, "scale", Vector2.ONE * 0.85, 0.18)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.18)
	tw.tween_callback(func():
		if is_instance_valid(l):
			l.queue_free())
	if n > 0:
		Audio.sfx("tick")
		Audio.buzz(15)
		get_tree().create_timer(1.0).timeout.connect(func(): countdown(n - 1, done, alive))
	else:
		Audio.sfx("skin")
		Audio.buzz(40)
		done.call()


func clear_countdown() -> void:
	if cd_label and is_instance_valid(cd_label):
		cd_label.queue_free()
	cd_label = null


# ---------- Подсказка при первом входе в режим ----------
func hint_once(key: String, text: String) -> void:
	if not Save.hint_once(key):
		return
	toast(text)


func hide_toast() -> void:
	if toast_node:
		toast_node.queue_free()
		toast_node = null


func toast(text: String) -> void:
	if toast_node:
		toast_node.queue_free()
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.box(Color(0.05, 0.06, 0.16, 0.93), 30, Vector4(32, 24, 32, 24)))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.z_index = 30
	var l := UI.label(text, 28, Color.WHITE, UI.F_BOLD)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(540, 0)
	p.add_child(l)
	add_child(p)
	toast_node = p
	p.reset_size()
	var sz := p.get_combined_minimum_size()
	p.size = sz
	p.position = Vector2((size.x - sz.x) * 0.5, size.y * 0.38)
	p.pivot_offset = sz * 0.5
	p.modulate.a = 0.0
	p.scale = Vector2.ONE * 0.9
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.3)
	tw.parallel().tween_property(p, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(3.9)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(func():
		if toast_node == p:
			toast_node = null
		p.queue_free())


# ---------- Обучение ----------
func _build_tutorial() -> void:
	tut_root = Control.new()
	tut_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tut_root.mouse_filter = Control.MOUSE_FILTER_STOP
	tut_root.visible = false
	tut_root.z_index = 40
	add_child(tut_root)
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.05, 0.12, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tut_root.add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI.box(Color("252f63"), 40, Vector4(36, 40, 36, 32)))
	card.custom_minimum_size = Vector2(610, 0)
	center.add_child(card)
	tut_card = card
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	card.add_child(v)
	tut_demo = Widgets.TutDemo.new()
	v.add_child(UI.centered(tut_demo))
	tut_title = UI.label("", 43, Color.WHITE, UI.F_BLACK)
	v.add_child(tut_title)
	tut_text = UI.label("", 27, Color(1, 1, 1, 0.85), UI.F_REG)
	tut_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tut_text.custom_minimum_size = Vector2(530, 120)
	tut_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	v.add_child(UI.centered(tut_text))
	tut_dots = UI.hrow(v, 11)
	var row := UI.hrow(v, 20)
	tut_skip = UI.button("Пропустить", Color(1, 1, 1, 0.14), Color.WHITE, 30, Vector2(230, 80))
	tut_skip.pressed.connect(_close_tutorial)
	row.add_child(tut_skip)
	tut_next = UI.button("Далее", BB.C_YELLOW, BB.C_INK, 30, Vector2(230, 80))
	tut_next.pressed.connect(func():
		if tut_step < TUT.size() - 1:
			tut_step += 1
			_render_tut()
		else:
			_close_tutorial())
	row.add_child(tut_next)


func open_tutorial() -> void:
	tut_step = 0
	_render_tut()
	tut_root.visible = true


func _render_tut() -> void:
	tut_demo.set_step(tut_step)
	tut_title.text = TUT[tut_step][0]
	tut_text.text = TUT[tut_step][1]   # Label переводит сам
	for ch in tut_dots.get_children():
		ch.queue_free()
	for i in TUT.size():
		var d := Panel.new()
		d.custom_minimum_size = Vector2(36 if i == tut_step else 14, 14)
		d.add_theme_stylebox_override("panel", UI.box(BB.C_GOLD if i == tut_step else Color(1, 1, 1, 0.25), 7))
		tut_dots.add_child(d)
	var last := tut_step == TUT.size() - 1
	tut_next.text = "Играть!" if last else "Далее"
	tut_skip.modulate.a = 0.0 if last else 1.0
	tut_skip.disabled = last
	tut_card.pivot_offset = tut_card.size * 0.5
	tut_card.scale = Vector2.ONE * 0.85
	tut_card.create_tween().tween_property(tut_card, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _close_tutorial() -> void:
	tut_root.visible = false
	Save.set_v("tut", true)
