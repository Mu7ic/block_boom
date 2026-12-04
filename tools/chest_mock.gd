extends Node
## Эскизы: как показывать награду из сундука значком, а не текстом. Три варианта → design/chest/*.png
## Запуск:  Godot --path . res://tools/chest_mock.tscn -- --test-save
## Это только картинки для выбора: в игру ничего не встроено.

const W := 720
const H := 1280
var vp: SubViewport
var main: Control
var skin := 0


func _ready() -> void:
	Save.set_v("lang", "ru")
	for i in BB.SKINS.size():
		if BB.SKINS[i][0] == "wood":
			skin = i
	vp = SubViewport.new()
	vp.size = Vector2i(W, H)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	main = load("res://scenes/main.tscn").instantiate()
	vp.add_child(main)
	_run.call_deferred()


func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _run() -> void:
	await wait(1.6)
	main.show_screen("menu")
	await wait(0.6)
	main.open_missions()
	main.show_screen("missions")
	await wait(0.8)
	for ch in main.get_children():
		if ch is Label and (ch as Label).text.begins_with("v"):
			ch.visible = false
	main.reward_l.text = ""
	for v in ["a", "b", "c"]:
		var o: Control = call("_variant_" + v)
		vp.add_child(o)
		await wait(0.5)
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		img.save_png("res://design/chest/variant_%s.png" % v)
		o.queue_free()
		await wait(0.2)
	print("chest mock done")
	get_tree().quit()


func _full() -> Control:
	var o := Control.new()
	o.size = Vector2(W, H)
	return o


func _dim(o: Control, a: float) -> void:
	var d := ColorRect.new()
	d.color = Color(0.04, 0.04, 0.12, a)
	d.size = Vector2(W, H)
	o.add_child(d)


func _lab(o: Control, text: String, y: float, size: int, col: Color, font: Font) -> Label:
	var l := UI.label(text, size, col, font)
	l.position = Vector2(0, y)
	l.size = Vector2(W, 0)
	o.add_child(l)
	return l


func _icon(o: Control, center: Vector2, cell: float) -> void:
	var p := Widgets.SkinPreview.new(skin, false, cell)
	p.position = center - Vector2.ONE * (cell * 2 + 5) * 0.5
	p.size = Vector2.ONE * (cell * 2 + 5)
	o.add_child(p)


func _btn(o: Control, text: String, r: Rect2, bg: Color, fg: Color) -> void:
	var b := UI.button(text, bg, fg, 30, r.size)
	b.position = r.position
	b.size = r.size
	o.add_child(b)


## А. Карточка награды поверх экрана
func _variant_a() -> Control:
	var o := _full()
	_dim(o, 0.78)
	var card := Panel.new()
	var sb := UI.box(Color("2b2a67"), 44)
	sb.border_color = BB.C_GOLD
	sb.set_border_width_all(4)
	card.add_theme_stylebox_override("panel", sb)
	card.position = Vector2(90, 330)
	card.size = Vector2(540, 680)
	o.add_child(card)
	_lab(o, "НОВЫЙ СТИЛЬ БЛОКОВ", 372, 24, BB.C_GOLD, UI.F_BLACK)
	var plate := Panel.new()
	plate.add_theme_stylebox_override("panel", UI.box(Color(0, 0, 0, 0.28), 36))
	plate.position = Vector2(215, 430)
	plate.size = Vector2(290, 290)
	o.add_child(plate)
	_icon(o, Vector2(360, 575), 110)
	_lab(o, BB.SKINS[skin][1], 742, 46, Color.WHITE, UI.F_BLACK)
	_btn(o, "Надеть", Rect2(140, 840, 440, 84), BB.C_GOLD, BB.C_INK)
	_lab(o, "Позже", 936, 26, Color(1, 1, 1, 0.6), UI.F_BOLD)
	return o


## Б. Плашка с наградой прямо на экране заданий, без затемнения
func _variant_b() -> Control:
	var o := _full()
	var r: Rect2 = main.reward_l.get_global_rect()
	var y := r.position.y + 6
	var card := Panel.new()
	var sb := UI.box(Color(0, 0, 0, 0.34), 30)
	sb.border_color = BB.C_GOLD
	sb.set_border_width_all(3)
	card.add_theme_stylebox_override("panel", sb)
	card.position = Vector2(60, y)
	card.size = Vector2(600, 150)
	o.add_child(card)
	_icon(o, Vector2(135, y + 75), 50)
	var cap := UI.label("Новый стиль блоков", 22, BB.C_GOLD, UI.F_BOLD, HORIZONTAL_ALIGNMENT_LEFT)
	cap.position = Vector2(210, y + 34)
	o.add_child(cap)
	var nm := UI.label(BB.SKINS[skin][1], 36, Color.WHITE, UI.F_BLACK, HORIZONTAL_ALIGNMENT_LEFT)
	nm.position = Vector2(210, y + 64)
	o.add_child(nm)
	_btn(o, "Надеть", Rect2(478, y + 40, 160, 70), BB.C_GOLD, BB.C_INK)
	return o


## В. Открытый сундук: награда вылетает из него в лучах
func _variant_c() -> Control:
	var o := _full()
	_dim(o, 0.92)
	var rays := Control.new()
	rays.size = Vector2(W, H)
	rays.draw.connect(func():
		var c := Vector2(360, 520)
		for k in 14:
			var a := TAU * k / 14.0 + 0.1
			var w := 0.11
			rays.draw_colored_polygon(PackedVector2Array([c, c + Vector2.from_angle(a - w) * 620, c + Vector2.from_angle(a + w) * 620]),
				Color(1, 0.85, 0.3, 0.10))
		for k in 5:
			rays.draw_circle(c, 250 - k * 36, Color(1, 0.85, 0.3, 0.05))
		rays.draw_circle(c, 150, Color("2b2a67"))
		rays.draw_arc(c, 150, 0, TAU, 64, BB.C_GOLD, 5, true)
		# Звёздочки вокруг
		for p in [Vector2(150, 360), Vector2(585, 400), Vector2(120, 640), Vector2(600, 660), Vector2(250, 250), Vector2(480, 270)]:
			var s := 14.0
			rays.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -s), p + Vector2(s * 0.28, -s * 0.28), p + Vector2(s, 0), p + Vector2(s * 0.28, s * 0.28),
				p + Vector2(0, s), p + Vector2(-s * 0.28, s * 0.28), p + Vector2(-s, 0), p + Vector2(-s * 0.28, -s * 0.28)]), Color(1, 1, 1, 0.9)))
	o.add_child(rays)
	_icon(o, Vector2(360, 520), 84)
	_lab(o, "Новый стиль блоков", 706, 26, BB.C_GOLD, UI.F_BOLD)
	_lab(o, BB.SKINS[skin][1], 744, 52, Color.WHITE, UI.F_BLACK)
	_lab(o, "🎁", 830, 150, Color.WHITE, UI.F_REG)
	_btn(o, "Надеть", Rect2(140, 1060, 440, 84), BB.C_GOLD, BB.C_INK)
	_lab(o, "Нажми в любом месте, чтобы закрыть", 1162, 22, Color(1, 1, 1, 0.5), UI.F_BOLD)
	return o
