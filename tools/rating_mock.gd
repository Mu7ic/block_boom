extends Node
## Картинки нового экрана рейтинга на выдуманных данных → build/rating_mock/*.png
## Запуск:  Godot --path . res://tools/rating_mock.tscn -- --test-save
## Сервер не нужен: ответы «topList» подставляются прямо в экран.

const W := 720
const H := 1280
var vp: SubViewport
var main: Control


func _ready() -> void:
	Save.set_v("lang", "ru")
	vp = SubViewport.new()
	vp.size = Vector2i(W, H)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	main = load("res://scenes/main.tscn").instantiate()
	vp.add_child(main)
	_run.call_deferred()


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://build/rating_mock")
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.save_png("res://build/rating_mock/%s%s.png" % [name, "_en" if "lang=en" in OS.get_cmdline_user_args() else ""])
	print("shot ", name)


func fake(n: int, you_at: int, base := 1400, step := 6) -> Array:
	var names := ["Vadim1993", "Артём", "Малика", "Джамшед", "egor_ka", "Оля", "Комрон", "blok_master", "MrBoom", "serega_nn", "Нодир", "Zarina"]
	var out := []
	for k in n:
		out.append({"name": names[k] if k < names.size() else "Player%d" % k, "rating": base - k * step, "games": 9, "you": k == you_at,
			"move": [0, 2, -1, 0, 3, 0, -2, 1][k % 8], "w": 40 - k % 17, "l": 12 + k % 9, "pk": base - k * step + (k % 5) * 14,
			"av": {"a": k % 13, "f": ["gold", "silver", "bronze", "none", "rainbow"][k % 5], "l": 1 + k % 30}})
	return out


func show(scope: String, r: Dictionary) -> void:
	main.show_screen("top")
	main.rating.close_popups()
	main.rating.scope = scope
	main.rating._paint_tabs()
	main.rating.show_data(r)
	await wait(2.2)


func _run() -> void:
	await wait(1.6)
	for ch in main.get_children():
		if ch is Label and (ch as Label).text.begins_with("v"):
			ch.visible = false
	main.season = {"id": "2027-01-04", "left": 3 * 86400 + 14 * 3600}
	main._season_t = main.now()
	var lang := "en" if "lang=en" in OS.get_cmdline_user_args() else "ru"
	Save.set_v("lang", lang)
	TranslationServer.set_locale(lang)
	var season := {"id": "2027-01-04", "left": 3 * 86400 + 14 * 3600}
	# 1. Мир: игрок на 6-м месте
	Save.rating = 1370
	var top := fake(100, 5)
	var me: Dictionary = top[5].duplicate()
	me.world = 6
	await show("all", {"scope": "all", "top": top, "rank": 6, "total": 1240, "me": me, "season": season, "league": 4})
	await shot("1_world")
	main.rating.scroll.scroll_vertical = 700
	await wait(0.3)
	await shot("2_world_scrolled")
	main.rating.play_rank_move(9, 6)
	await wait(0.75)
	await shot("3_rank_move")
	# 2. Карточка игрока
	main.rating.show_card(top[0], 1)
	await wait(0.6)
	await shot("4_player_card")
	# 3. Моя лига: игрок вне сотни
	Save.rating = 1062
	var lt := fake(100, -1, 1098, 1)
	await show("league", {"scope": "league", "top": lt, "rank": 412, "total": 903, "league": 0, "season": season,
		"me": {"name": "Muzich", "rating": 1062, "you": true, "move": 4, "w": 21, "l": 17, "pk": 1131, "av": {"a": 3, "f": "silver"}, "world": 640}})
	await shot("5_my_league")
	# 4. Друзья
	var ft := fake(4, 1, 1190, 38)
	await show("friends", {"scope": "friends", "top": ft, "rank": 2, "total": 4, "league": 1, "season": {"id": "2027-01-04", "left": 5 * 3600 + 120},
		"me": ft[1]})
	await shot("6_friends")
	# 5. Игрок в тройке лучших
	Save.rating = 1388
	var t3 := fake(100, 2)
	var me3: Dictionary = t3[2].duplicate()
	me3.world = 3
	await show("all", {"scope": "all", "top": t3, "rank": 3, "total": 1240, "me": me3, "season": season, "league": 4})
	main.rating.celebrate_top3()
	await wait(0.9)
	await shot("7_top3")
	await wait(4.5)
	# 6. Новая лига
	Save.rating = 1184
	main.rating.show_league_up(2)
	await wait(1.1)
	await shot("8_league_up")
	main.rating.close_popups()
	# 7. Эмблемы лиг крупно
	var o := ColorRect.new()
	o.color = Color("2b2a67")
	o.size = Vector2(W, H)
	vp.add_child(o)
	for i in BB.LEAGUES.size():
		for j in 3:
			var d: float = [220.0, 96.0, 40.0][j]
			var b := Widgets.LeagueBadge.new(d, i)
			b.position = Vector2([40.0, 300.0, 430.0][j], 30 + i * 245 + (220 - d) * 0.5)
			o.add_child(b)
		var l := UI.label(str(BB.LEAGUES[i][1]), 34, BB.LEAGUES[i][3], UI.F_BLACK, HORIZONTAL_ALIGNMENT_LEFT)
		l.position = Vector2(500, 30 + i * 245 + 88)
		o.add_child(l)
	await wait(0.4)
	await shot("9_league_badges")
	print("rating mock done")
	get_tree().quit()
