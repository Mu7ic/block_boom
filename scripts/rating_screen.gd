class_name RatingScreen
extends Control
## Экран рейтинга: тройка лидеров на пьедестале, остальные списком, вкладки «Мир / Моя лига / Друзья»,
## своя строка закреплена внизу, по нажатию на игрока — его карточка. Данные — ответ сервера «topList».

const MEDAL := [Color("ffd84d"), Color("cfd8e8"), Color("f0a468")]
const TABS := [["all", "Мир"], ["league", "Моя лига"], ["friends", "Друзья"]]
const UP := Color("7dffa0")
const DOWN := Color("ff9db5")
## Таблица на сервере обновляется раз в 5 минут — чаще её и не запрашиваем
const TTL := 300.0

var main: Node                    ## главный экран: сеть, всплывающие подписи, частицы
var scope := "all"
var _data := {}                   ## вкладка → последний ответ сервера
var _at := {}                     ## вкладка → когда получен
var _tok := 0
var _tab_btns := {}
var season_chip: Label
var _season_left := -1
var _season_t := 0.0
var _tick := 0.0
var status: Label
var scroll: ScrollContainer
var podium: Podium
var list: VBoxContainer
var _list_panel: PanelContainer
# Своя строка внизу
var bar: PanelContainer
var me_rank: Label
var me_move: Label
var me_av: Widgets.AvatarView
var me_name: Label
var me_place: Label
var me_next: Label
var me_bar: ProgressBar
var me_badge: Widgets.LeagueBadge
var me_rating: Label
var _me := {}                     ## своя строка из ответа сервера (для карточки)
var _me_rank := 0
var card: Control                 ## карточка игрока (или null)
var promo: Control                ## «Новая лига!» (или null)


func build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := UI.label("Рейтинг", 42, Color.WHITE, UI.F_BLACK)
	UI.shadow(title)
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 20
	title.offset_bottom = 84
	add_child(title)
	# Сезон: сколько осталось до конца
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0.3), 999, Vector4(18, 8, 18, 8)))
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	chip.offset_left = -20
	chip.offset_right = -20
	chip.offset_top = 28
	add_child(chip)
	season_chip = UI.label("", 21, BB.C_GOLD, UI.F_BOLD)
	season_chip.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	chip.add_child(season_chip)
	chip.visible = false
	# Вкладки
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 10)
	tabs.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	tabs.offset_top = 98
	tabs.offset_bottom = 158
	add_child(tabs)
	for t in TABS:
		var b := UI.button(t[1], Color(1, 1, 1, 0.12), Color.WHITE, 26, Vector2(214, 60))
		b.pressed.connect(set_scope.bind(t[0]))
		tabs.add_child(b)
		_tab_btns[t[0]] = b
	status = UI.label("", 21, Color(1, 1, 1, 0.55), UI.F_REG)
	status.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	status.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	status.offset_top = 164
	status.offset_bottom = 196
	add_child(status)
	# Прокручиваемая часть: пьедестал и список
	scroll = ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.offset_top = 200
	scroll.offset_bottom = -162
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)
	podium = Podium.new()
	podium.picked.connect(func(e: Dictionary, place: int): show_card(e, place))
	v.add_child(UI.centered(podium))
	_list_panel = PanelContainer.new()
	_list_panel.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0.24), 30, Vector4(12, 14, 12, 14)))
	_list_panel.custom_minimum_size = Vector2(676, 0)
	v.add_child(UI.centered(_list_panel))
	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	_list_panel.add_child(list)
	var tail := Control.new()
	tail.custom_minimum_size = Vector2(0, 16)
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(tail)
	_build_bar()
	_paint_tabs()


## Своя строка: закреплена внизу и не прокручивается вместе со списком
func _build_bar() -> void:
	bar = PanelContainer.new()
	var sb := UI.box(Color(0.1, 0.09, 0.3, 0.97), 34, Vector4(18, 12, 22, 12))
	sb.border_color = BB.C_GOLD
	sb.set_border_width_all(3)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 14
	bar.add_theme_stylebox_override("panel", sb)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 18
	bar.offset_right = -18
	bar.offset_top = -152
	bar.offset_bottom = -18
	add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	bar.add_child(row)
	var rv := VBoxContainer.new()
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.add_theme_constant_override("separation", -2)
	rv.custom_minimum_size = Vector2(92, 0)
	row.add_child(rv)
	me_rank = UI.label("—", 34, BB.C_GOLD, UI.F_BLACK)
	me_rank.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	rv.add_child(me_rank)
	me_move = UI.label("", 20, UP, UI.F_BLACK)
	me_move.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	rv.add_child(me_move)
	me_av = Widgets.AvatarView.new(68)
	me_av.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(me_av)
	var mv := VBoxContainer.new()
	mv.alignment = BoxContainer.ALIGNMENT_CENTER
	mv.add_theme_constant_override("separation", 3)
	mv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(mv)
	me_name = UI.label("", 27, BB.C_GOLD, UI.F_BLACK, HORIZONTAL_ALIGNMENT_LEFT)
	me_name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	me_name.clip_text = true
	mv.add_child(me_name)
	me_place = UI.label("", 20, Color(1, 1, 1, 0.75), UI.F_BOLD, HORIZONTAL_ALIGNMENT_LEFT)
	me_place.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	me_place.clip_text = true
	mv.add_child(me_place)
	me_bar = ProgressBar.new()
	me_bar.show_percentage = false
	me_bar.custom_minimum_size = Vector2(0, 10)
	me_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	me_bar.add_theme_stylebox_override("background", UI.box(Color(1, 1, 1, 0.14), 6))
	mv.add_child(me_bar)
	me_next = UI.label("", 19, Color(1, 1, 1, 0.6), UI.F_REG, HORIZONTAL_ALIGNMENT_LEFT)
	me_next.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	me_next.clip_text = true
	mv.add_child(me_next)
	me_badge = Widgets.LeagueBadge.new(64)
	me_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(me_badge)
	me_rating = UI.label("", 34, Color.WHITE, UI.F_BLACK, HORIZONTAL_ALIGNMENT_RIGHT)
	me_rating.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	me_rating.custom_minimum_size = Vector2(84, 0)
	row.add_child(me_rating)
	main._selectable(bar, func():
		if not _me.is_empty():
			show_card(_me, int(_me.get("world", 0))))


func _paint_tabs() -> void:
	for k in _tab_btns:
		var on: bool = k == scope
		UI.style_button(_tab_btns[k], BB.C_YELLOW if on else Color(1, 1, 1, 0.12), BB.C_INK if on else Color.WHITE, 26)


func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	_tick += dt
	if _tick >= 1.0:
		_tick = 0.0
		_show_season()


func _show_season() -> void:
	var chip := season_chip.get_parent() as Control
	if _season_left < 0:
		chip.visible = false
		return
	var left := maxi(0, _season_left - int(main.now() - _season_t))
	chip.visible = true
	if left >= 86400:
		season_chip.text = tr("⏱ Сезон: %d д %d ч") % [left / 86400, left % 86400 / 3600]
	elif left >= 3600:
		season_chip.text = tr("⏱ Сезон: %d ч %d мин") % [left / 3600, left % 3600 / 60]
	else:
		season_chip.text = tr("⏱ Сезон: %d мин") % maxi(1, left / 60)
	# Последние сутки сезона — счётчик краснеет
	season_chip.add_theme_color_override("font_color", BB.C_GOLD if left >= 86400 else Color("ff9db5"))


func _take_season(s) -> void:
	if s is Dictionary and s.has("left"):
		_season_left = int(s.left)
		_season_t = main.now()
		_show_season()


func open() -> void:
	close_popups()
	_take_season(main.season if main.season is Dictionary and not main.season.is_empty() else null)
	if main.season is Dictionary and not main.season.is_empty():
		_season_t = main._season_t
	_show_me({}, {})
	set_scope("all")
	check_league_up()


func set_scope(s: String) -> void:
	scope = s
	_paint_tabs()
	scroll.scroll_vertical = 0
	if _data.has(s) and main.now() - float(_at.get(s, -10000.0)) < TTL:
		show_data(_data[s])
		return
	_tok += 1
	var tok := _tok
	_clear()
	status.text = tr("Загружаем…")
	var r: Dictionary = await Net.request(Save.server, {"t": "top", "id": Save.player_id, "scope": s}, "topList", 5.0)
	if tok != _tok or scope != s:
		return
	if r.is_empty():
		if main.current == "top":
			status.text = tr("Нет связи с сервером")
		return
	_data[s] = r
	_at[s] = main.now()
	if s == "all":
		main._place_from(r)
	if main.current == "top":
		show_data(r)


var _built: Dictionary = {}     ## ответ сервера, по которому собран список на экране
var _built_done := false        ## все его строки созданы


func _clear() -> void:
	_built = {}
	_built_done = false
	for ch in list.get_children():
		ch.queue_free()
	podium.set_top([])
	_list_panel.visible = false


## Показать ответ сервера: тройка — на пьедестал, остальные — в список, своя строка — вниз
func show_data(r: Dictionary) -> void:
	_tok += 1
	var tok := _tok
	_take_season(r.get("season"))
	var top: Array = r.get("top", []) if r.get("top") is Array else []
	var rank := int(r.get("rank", 0))
	_show_me(r, r.get("me", {}) if r.get("me") is Dictionary else {})
	# Тот же ответ уже разложен по строкам (вернулись на экран) — список не пересобираем
	if is_same(r, _built) and _built_done:
		if scope == "all":
			_rank_changed(rank)
		return
	_clear()
	_built = r
	_built_done = false
	if top.is_empty():
		status.text = tr("Пока никто не играл рейтинговые бои")
		return
	match scope:
		"league":
			status.text = tr("Лучшие в лиге %s · участников: %s") % [tr(BB.LEAGUES[clampi(int(r.get("league", 0)), 0, BB.LEAGUES.size() - 1)][1]), main._num(int(r.get("total", 0)))]
		"friends":
			status.text = tr("Добавляй друзей в онлайн-лобби и соревнуйся с ними") if top.size() <= 1 else tr("Ты и твои друзья · участников: %d") % top.size()
		_:
			status.text = tr("Сто лучших сезона · таблица обновляется раз в 5 минут")
	var head := []
	for k in mini(top.size(), 3):
		if top[k] is Dictionary:
			head.append(top[k])
	podium.set_top(head)
	_list_panel.visible = top.size() > 3
	if scope == "all":
		_rank_changed(rank)
	for k in range(3, mini(top.size(), 100)):
		# Строка стоит телефону около 6 мс (вёрстка и текст), поэтому по одной за кадр:
		# порции по 20 давали пять кадров по 130 мс — пьедестал вырастал рывками
		await get_tree().process_frame
		if tok != _tok:
			return
		var e = top[k]
		if e is Dictionary:
			list.add_child(_row(e, k))
	_built_done = true


## Строка списка (места с четвёртого): место и движение, аватар, ник, эмблема лиги, рейтинг
func _row(e: Dictionary, k: int) -> Control:
	var you: bool = e.get("you", false)
	var plate := PanelContainer.new()
	var sb := UI.box(Color(1, 1, 1, 0.06 if k % 2 == 1 else 0.0), 18, Vector4(10, 6, 16, 6))
	if you:
		sb.bg_color = Color(BB.C_GOLD, 0.16)
		sb.border_color = BB.C_GOLD
		sb.set_border_width_all(3)
	plate.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	plate.add_child(row)
	var pv := VBoxContainer.new()
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_theme_constant_override("separation", -6)
	pv.custom_minimum_size = Vector2(54, 0)
	row.add_child(pv)
	var n := UI.label(str(k + 1), 26, Color(1, 1, 1, 0.7), UI.F_BLACK)
	n.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	pv.add_child(n)
	# Стрелка: поднялся или опустился с прошлого обновления таблицы
	var mv := int(e.get("move", 0))
	if mv != 0:
		var ml := UI.label(("▲%d" if mv > 0 else "▼%d") % absi(mv), 17, UP if mv > 0 else DOWN, UI.F_BLACK)
		ml.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		pv.add_child(ml)
	var rt := int(e.get("rating", 0))
	var av: Dictionary = e.get("av", {}) if e.get("av") is Dictionary else {}
	var avv := Widgets.AvatarView.new(50)
	avv.set_avatar(int(av.get("a", 0)), str(av.get("f", "none")))
	row.add_child(avv)
	var nm := UI.label(str(e.get("name", "?")), 26, BB.C_GOLD if you else Color.WHITE, UI.F_BLACK if you else UI.F_BOLD, HORIZONTAL_ALIGNMENT_LEFT)
	nm.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true
	row.add_child(nm)
	if e.get("online", false) and not you:
		var dot := UI.label("●", 16, UP, UI.F_BOLD)
		dot.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		row.add_child(dot)
	var bd := Widgets.LeagueBadge.new(40, BB.league_index(rt))
	bd.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bd)
	var rl := UI.label(str(rt), 28, BB.C_GOLD if you else BB.league(rt)[3], UI.F_BLACK, HORIZONTAL_ALIGNMENT_RIGHT)
	rl.custom_minimum_size = Vector2(78, 0)
	rl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	row.add_child(rl)
	main._selectable(plate, show_card.bind(e, k + 1))
	# Первые строки въезжают по очереди
	if k < 14:
		plate.modulate.a = 0.0
		var tw := plate.create_tween()
		tw.tween_interval(0.35 + (k - 3) * 0.04)
		tw.tween_property(plate, "modulate:a", 1.0, 0.2)
	return plate


## Своя строка внизу. Без ответа сервера — то, что игра знает сама (ник, рейтинг, лига)
func _show_me(r: Dictionary, me: Dictionary) -> void:
	_me = me.duplicate()
	var rating := int(me.get("rating", Save.rating))
	var av: Dictionary = me.get("av", {}) if me.get("av") is Dictionary else {}
	me_av.set_avatar(int(av.get("a", Save.avatar)), str(av.get("f", Save.frame)))
	me_name.text = tr("Ты · %s") % str(me.get("name", main.player_name()))
	me_rating.text = str(rating)
	var i := BB.league_index(rating)
	var l: Array = BB.LEAGUES[i]
	me_badge.set_league(i)
	me_rating.add_theme_color_override("font_color", l[3])
	me_bar.add_theme_stylebox_override("fill", UI.box(l[3], 6))
	if i + 1 < BB.LEAGUES.size():
		var nx: Array = BB.LEAGUES[i + 1]
		var from: int = maxi(int(l[0]), 950)   # у Бронзы порог 0, а рейтинг не опускается ниже 950
		me_bar.max_value = float(int(nx[0]) - from)
		me_bar.value = float(clampi(rating - from, 0, int(nx[0]) - from))
		me_next.text = tr("%s · до лиги %s — %d") % [tr(l[1]), tr(nx[1]), int(nx[0]) - rating]
	else:
		me_bar.max_value = 1.0
		me_bar.value = 1.0
		me_next.text = tr("%s · высшая лига") % tr(l[1])
	_me_rank = int(r.get("rank", 0))
	var total := int(r.get("total", 0))
	me_rank.text = _rank_text(_me_rank)
	var mv := int(me.get("move", 0))
	me_move.text = "" if mv == 0 or _me_rank <= 0 else ("▲%d" if mv > 0 else "▼%d") % absi(mv)
	me_move.add_theme_color_override("font_color", UP if mv > 0 else DOWN)
	if r.is_empty():
		me_place.text = ""
	elif _me_rank <= 0:
		me_place.text = tr("Сыграй быстрый бой — и попадёшь в таблицу")
	else:
		var where := {"league": tr("в лиге"), "friends": tr("среди друзей")}
		me_place.text = tr("Место %s из %s") % [_rank_text(_me_rank).trim_prefix("#"), main._num(total)] + (" " + where[scope] if where.has(scope) else "")


## «#6» в сотне, «~12 400» дальше, «—» пока не играл
func _rank_text(rank: int) -> String:
	if rank <= 0:
		return "—"
	return "#%d" % rank if rank <= 100 else "~" + main._num(rank)


## Место изменилось с прошлого захода: цифра пересчитывается на глазах, рядом — на сколько мест.
## Вход в тройку лучших отмечается отдельно.
func _rank_changed(rank: int) -> void:
	var sid := str(main.season.get("id", "")) if main.season is Dictionary else ""
	if sid == "" or rank <= 0:
		return
	var seen: Dictionary = Save.get_v("rank_seen", {}) if Save.get_v("rank_seen", {}) is Dictionary else {}
	var was := int(seen.get("r", 0)) if str(seen.get("s", "")) == sid else 0
	Save.set_v("rank_seen", {"s": sid, "r": rank})
	if was > 0 and was != rank:
		play_rank_move(was, rank)
	if rank <= 3 and (was <= 0 or was > 3):
		celebrate_top3()


func play_rank_move(was: int, rank: int) -> void:
	var up := rank < was
	me_move.text = ("▲%d" if up else "▼%d") % absi(was - rank)
	me_move.add_theme_color_override("font_color", UP if up else DOWN)
	me_move.pivot_offset = me_move.size * 0.5
	me_rank.pivot_offset = me_rank.size * 0.5
	var tw := create_tween()
	tw.tween_method(func(v: float): me_rank.text = _rank_text(roundi(v)), float(was), float(rank), 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(me_rank, "scale", Vector2.ONE * 1.25, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(me_rank, "scale", Vector2.ONE, 0.25)
	var tm := me_move.create_tween()
	me_move.scale = Vector2.ZERO
	tm.tween_interval(0.5)
	tm.tween_property(me_move, "scale", Vector2.ONE * 1.5, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tm.tween_property(me_move, "scale", Vector2.ONE, 0.2)
	var flash := bar.create_tween()
	flash.tween_property(bar, "modulate", Color(0.7, 1.4, 0.9) if up else Color(1.4, 0.8, 0.9), 0.3)
	flash.tween_property(bar, "modulate", Color.WHITE, 0.6)
	Audio.sfx("record" if up else "tick")


## Игрок вошёл в тройку лучших: салют над пьедесталом и подпись
func celebrate_top3() -> void:
	Audio.sfx("win")
	main.toast(tr("Ты в тройке лучших! 🏆"))
	var c := podium.global_position + Vector2(podium.size.x * 0.5, 150)
	for k in 9:
		main.fx.burst(c + Vector2(randf_range(-260, 260), randf_range(-90, 120)), Widgets.PAL[k % Widgets.PAL.size()], 12, 0.15 + k * 0.12, "confetti")


# ---------- Карточка игрока ----------
func show_card(e: Dictionary, place: int) -> void:
	close_popups()
	var rt := int(e.get("rating", 0))
	var li := BB.league_index(rt)
	var l: Array = BB.LEAGUES[li]
	card = Control.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card.z_index = 20
	add_child(card)
	var dim := Button.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "focus"]:
		dim.add_theme_stylebox_override(st, UI.box(Color(0.03, 0.03, 0.12, 0.72), 0))
	dim.pressed.connect(close_popups)
	card.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(cc)
	var p := PanelContainer.new()
	var sb := UI.box(Color(0.13, 0.12, 0.36), 40, Vector4(34, 30, 34, 30))
	sb.border_color = l[3]
	sb.set_border_width_all(4)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 24
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(620, 0)
	cc.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	var av: Dictionary = e.get("av", {}) if e.get("av") is Dictionary else {}
	var avv := Widgets.AvatarView.new(140)
	avv.set_avatar(int(av.get("a", 0)), str(av.get("f", "none")))
	v.add_child(UI.centered(avv))
	var nm := UI.label(str(e.get("name", "?")), 40, BB.C_GOLD if e.get("you", false) else Color.WHITE, UI.F_BLACK)
	nm.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	nm.clip_text = true
	nm.custom_minimum_size = Vector2(540, 0)
	v.add_child(nm)
	var lr := UI.hrow(v, 14)
	lr.add_child(Widgets.LeagueBadge.new(72, li))
	var lv := VBoxContainer.new()
	lv.alignment = BoxContainer.ALIGNMENT_CENTER
	lv.add_theme_constant_override("separation", -2)
	lr.add_child(lv)
	var ln := UI.label(tr("Лига %s") % tr(l[1]), 30, l[3], UI.F_BLACK, HORIZONTAL_ALIGNMENT_LEFT)
	ln.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lv.add_child(ln)
	var place_t := tr("Рейтинг %d") % rt + ("" if place <= 0 else "  ·  " + tr("место %s") % _rank_text(place).trim_prefix("#"))
	var pl := UI.label(place_t, 24, Color(1, 1, 1, 0.75), UI.F_BOLD, HORIZONTAL_ALIGNMENT_LEFT)
	pl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lv.add_child(pl)
	var w := int(e.get("w", 0))
	var lo := int(e.get("l", 0))
	var pk := maxi(int(e.get("pk", rt)), rt)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(UI.centered(grid))
	grid.add_child(_tile(str(w), "Победы", UP))
	grid.add_child(_tile(str(lo), "Поражения", DOWN))
	grid.add_child(_tile("—" if w + lo == 0 else "%d%%" % roundi(100.0 * w / (w + lo)), "Винрейт", BB.C_GOLD))
	grid.add_child(_tile(str(pk), "Макс. рейтинг", BB.league(pk)[3]))
	var close := UI.button("Закрыть", BB.C_YELLOW, BB.C_INK, 30, Vector2(300, 76))
	close.pressed.connect(close_popups)
	v.add_child(UI.centered(close))
	Audio.sfx("click")
	p.pivot_offset = Vector2(310, 300)
	p.scale = Vector2.ONE * 0.86
	card.modulate.a = 0.0
	var tw := card.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.16)
	tw.parallel().tween_property(p, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _tile(value: String, caption: String, col: Color) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0.26), 24, Vector4(12, 10, 12, 12)))
	p.custom_minimum_size = Vector2(264, 104)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -4)
	p.add_child(v)
	var n := UI.label(value, 42, col, UI.F_BLACK)
	n.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	v.add_child(n)
	v.add_child(UI.label(caption, 21, Color(1, 1, 1, 0.65), UI.F_BOLD))
	return p


## Закрыть карточку игрока и «Новую лигу». Возвращает true, если было что закрывать (кнопка «Назад»)
func close_popups() -> bool:
	var had := card != null or promo != null
	if card:
		card.queue_free()
		card = null
	if promo:
		promo.queue_free()
		promo = null
	return had


# ---------- Повышение лиги ----------
## Лига выросла с прошлого захода в этом сезоне — показываем поздравление
func check_league_up() -> void:
	var sid := str(main.season.get("id", "")) if main.season is Dictionary else ""
	if sid == "":
		return
	var i := BB.league_index(Save.rating)
	var seen: Dictionary = Save.get_v("lg_seen", {}) if Save.get_v("lg_seen", {}) is Dictionary else {}
	var up := str(seen.get("s", "")) == sid and i > int(seen.get("i", 0))
	if str(seen.get("s", "")) != sid or int(seen.get("i", 0)) != i:
		Save.set_v("lg_seen", {"s": sid, "i": i})
	if up and not "--test-save" in OS.get_cmdline_user_args():
		show_league_up(i)


func show_league_up(i: int) -> void:
	close_popups()
	var l: Array = BB.LEAGUES[clampi(i, 0, BB.LEAGUES.size() - 1)]
	promo = Control.new()
	promo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	promo.z_index = 25
	main.add_child(promo)   # поверх любого экрана: поздравление показывается и в онлайн-лобби
	var dim := Button.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "focus"]:
		dim.add_theme_stylebox_override(st, UI.box(Color(0.03, 0.03, 0.12, 0.82), 0))
	dim.pressed.connect(close_popups)
	promo.add_child(dim)
	var mid := Control.new()
	mid.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	promo.add_child(mid)
	var rays := Widgets.RewardRays.new(false)
	rays.position = Vector2(0, -120)
	mid.add_child(rays)
	var badge := Widgets.LeagueBadge.new(300, i)
	badge.position = Vector2(-150, -270)
	badge.pivot_offset = Vector2(150, 150)
	mid.add_child(badge)
	var t1 := UI.label("Новая лига!", 40, BB.C_GOLD, UI.F_BLACK)
	t1.position = Vector2(-330, 60)
	t1.size = Vector2(660, 56)
	mid.add_child(t1)
	var t2 := UI.label(tr(l[1]), 76, l[3], UI.F_BLACK)
	UI.shadow(t2, 6, 0.4)
	t2.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	t2.position = Vector2(-330, 112)
	t2.size = Vector2(660, 100)
	mid.add_child(t2)
	var t3 := UI.label(tr("Награда в конце сезона: 🔑×%d") % BB.season_keys(Save.rating), 26, Color(1, 1, 1, 0.8), UI.F_BOLD)
	t3.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	t3.position = Vector2(-330, 222)
	t3.size = Vector2(660, 40)
	mid.add_child(t3)
	Audio.sfx("win")
	badge.scale = Vector2.ZERO
	badge.rotation = -0.5
	promo.modulate.a = 0.0
	var tw := promo.create_tween()
	tw.tween_property(promo, "modulate:a", 1.0, 0.2)
	tw.parallel().tween_property(badge, "scale", Vector2.ONE * 1.18, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(badge, "rotation", 0.0, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(badge, "scale", Vector2.ONE, 0.2)
	for tl in [t1, t2, t3]:
		tl.modulate.a = 0.0
		var tt: Tween = tl.create_tween()
		tt.tween_interval(0.35 + 0.12 * [t1, t2, t3].find(tl))
		tt.tween_property(tl, "modulate:a", 1.0, 0.3)
	var c: Vector2 = size * 0.5 + Vector2(0, -120)
	for k in 8:
		main.fx.burst(c + Vector2.from_angle(TAU * k / 8.0) * 170, l[3] if k % 2 == 0 else Widgets.PAL[k % Widgets.PAL.size()], 12, 0.3 + k * 0.05, "confetti")
	var me := promo
	get_tree().create_timer(4.5).timeout.connect(func():
		if promo == me:
			close_popups())


# ---------- Пьедестал ----------
## Три ступени: 2 — слева, 1 — в центре, 3 — справа. Ступени вырастают по очереди, над ними —
## аватар, ник и рейтинг с эмблемой лиги; у первого места — корона и лучи.
class Podium extends Control:
	signal picked(entry: Dictionary, place: int)
	const W := 680.0
	const H := 486.0
	const PW := 216.0                                   ## ширина ступени
	const CX := [340.0, 124.0, 556.0]                   ## центры ступеней: 1-е, 2-е, 3-е место
	const PH := [176.0, 128.0, 96.0]                    ## высоты ступеней
	const FRONT := [[Color("ffe066"), Color("ff9f1c")], [Color("e6eefb"), Color("8c9dc0")], [Color("f7b27a"), Color("c2652b")]]
	const TOPC := [Color("fff3b0"), Color("ffffff"), Color("ffd3ae")]
	const AV := [116.0, 94.0, 94.0]
	var grow := 0.0:
		set(v):
			grow = v
			_place()
			queue_redraw()
	var top: Array = []
	var slots: Array = []      ## по одному узлу на место
	var _t := 0.0
	var _tw: Tween

	func _init() -> void:
		custom_minimum_size = Vector2(W, H)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_top(list: Array) -> void:
		for s in slots:
			s.queue_free()
		slots.clear()
		top = list
		visible = not top.is_empty()
		if _tw:
			_tw.kill()
		for k in top.size():
			slots.append(_slot(top[k], k))
		grow = 0.0
		if top.is_empty():
			return
		_tw = create_tween()
		_tw.tween_interval(0.15)      # первый кадр после появления экрана длинный — рост начинается после него
		_tw.tween_property(self, "grow", 1.0, 1.1)

	## Насколько выросла ступень k (0…1): третья начинает первой, первая — последней
	func _g(k: int) -> float:
		var x := clampf(grow * 2.0 - [0.9, 0.45, 0.0][k], 0.0, 1.0)
		return ease(x, 0.35) if x < 1.0 else 1.0

	func _slot(e: Dictionary, k: int) -> Control:
		var root := VBoxContainer.new()
		root.alignment = BoxContainer.ALIGNMENT_END
		root.add_theme_constant_override("separation", 2)
		root.custom_minimum_size = Vector2(PW, 0)
		add_child(root)
		var you: bool = e.get("you", false)
		if k == 0:
			var crown := UI.label("👑", 46)
			crown.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			root.add_child(crown)
			crown.pivot_offset = Vector2(PW * 0.5, 40)
			var tw := crown.create_tween().set_loops()
			tw.tween_property(crown, "rotation", 0.12, 0.8).set_trans(Tween.TRANS_SINE)
			tw.tween_property(crown, "rotation", -0.12, 0.8).set_trans(Tween.TRANS_SINE)
		var av: Dictionary = e.get("av", {}) if e.get("av") is Dictionary else {}
		var ring := Ring.new(AV[k], RatingScreen.MEDAL[k])
		ring.av.set_avatar(int(av.get("a", 0)), str(av.get("f", "none")))
		root.add_child(UI.centered(ring))
		var nm := UI.label(str(e.get("name", "?")), 25 if k == 0 else 22, BB.C_GOLD if you else Color.WHITE, UI.F_BLACK)
		nm.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		nm.clip_text = true
		nm.custom_minimum_size = Vector2(PW - 8, 0)
		UI.shadow(nm, 3, 0.35)
		root.add_child(nm)
		var rt := int(e.get("rating", 0))
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0.32), 999, Vector4(10, 3, 16, 3)))
		root.add_child(UI.centered(chip))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		chip.add_child(h)
		h.add_child(Widgets.LeagueBadge.new(34, BB.league_index(rt)))
		var rl := UI.label(str(rt), 26, RatingScreen.MEDAL[k], UI.F_BLACK)
		rl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		h.add_child(rl)
		var mv := int(e.get("move", 0))
		if mv != 0:
			var ml := UI.label(("▲%d" if mv > 0 else "▼%d") % absi(mv), 18, RatingScreen.UP if mv > 0 else RatingScreen.DOWN, UI.F_BLACK)
			ml.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			h.add_child(ml)
		root.mouse_filter = Control.MOUSE_FILTER_PASS
		root.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var st := {"p": Vector2.INF}
		root.gui_input.connect(func(ev: InputEvent):
			if not (ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT):
				return
			if ev.pressed:
				st.p = ev.global_position
				return
			var tap: bool = st.p != Vector2.INF and st.p.distance_to(ev.global_position) < 28.0
			st.p = Vector2.INF
			if tap:
				picked.emit(e, k + 1))
		return root

	## Узлы игроков стоят на своих ступенях и появляются, когда ступень почти выросла
	func _place() -> void:
		for k in slots.size():
			var s: Control = slots[k]
			var g := _g(k)
			var hgt := s.get_combined_minimum_size().y
			s.size = Vector2(PW, hgt)
			s.position = Vector2(CX[k] - PW * 0.5, H - 8.0 - PH[k] * g - 22.0 - hgt)
			s.modulate.a = clampf((g - 0.55) / 0.45, 0.0, 1.0)

	func _process(dt: float) -> void:
		if is_visible_in_tree() and not top.is_empty():
			_t += dt
			queue_redraw()

	func _draw() -> void:
		var font := UI.F_BLACK
		var base := H - 8.0
		# Лучи за первым местом
		if top.size() > 0 and grow > 0.5:
			var c := Vector2(CX[0], base - PH[0] - 150.0)
			var a := (grow - 0.5) * 2.0
			for k in 12:
				var ang := TAU * k / 12.0 + _t * 0.25
				draw_colored_polygon(PackedVector2Array([c, c + Vector2.from_angle(ang - 0.1) * 330, c + Vector2.from_angle(ang + 0.1) * 330]), Color(1, 0.88, 0.4, 0.07 * a))
		draw_rect(Rect2(20, base - 2, W - 40, 12), Color(0, 0, 0, 0.22))
		for k in [2, 1, 0]:
			if k >= top.size():
				continue
			var g := _g(k)
			var x0: float = CX[k] - PW * 0.5
			var x1: float = CX[k] + PW * 0.5
			var y: float = base - PH[k] * g
			var f: Array = FRONT[k]
			# передняя грань — переход цвета сверху вниз, верхняя — светлая площадка
			draw_polygon(PackedVector2Array([Vector2(x0, y), Vector2(x1, y), Vector2(x1, base), Vector2(x0, base)]), PackedColorArray([f[0], f[0], f[1], f[1]]))
			draw_colored_polygon(PackedVector2Array([Vector2(x0, y), Vector2(x0 + 16, y - 20), Vector2(x1 - 16, y - 20), Vector2(x1, y)]), TOPC[k])
			draw_rect(Rect2(x0, y, 10, base - y), Color(1, 1, 1, 0.18))
			draw_rect(Rect2(x1 - 10, y, 10, base - y), Color(0, 0, 0, 0.1))
			var fs: int = [112, 84, 66][k]
			var num := str(k + 1)
			var tw: float = font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var ty: float = y + (base - y) * 0.5 + fs * 0.34
			if base - y > fs * 0.8:
				draw_string(font, Vector2(CX[k] - tw * 0.5, ty + 5), num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, 0.22))
				draw_string(font, Vector2(CX[k] - tw * 0.5, ty), num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


## Аватар в цветном кольце медали (золото, серебро, бронза)
class Ring extends Control:
	var av: Widgets.AvatarView
	var col: Color
	var d := 96.0

	func _init(size_px: float, c: Color) -> void:
		d = size_px
		col = c
		custom_minimum_size = Vector2(d + 16, d + 16)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		av = Widgets.AvatarView.new(d)
		av.position = Vector2(8, 8)
		add_child(av)

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, d * 0.5 + 8, Color(col, 0.25), true, -1.0, true)
		draw_arc(c, d * 0.5 + 4, 0.0, TAU, 64, col, 5.0, true)
