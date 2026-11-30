class_name FxLayer
extends Control
## Верхний слой: частицы, «призрак» перетаскиваемой фигуры, всплывающие надписи, летящие фрукты.

var parts: Array = []

# Призрак фигуры
var ghost = null             ## фигура или null
var ghost_pos := Vector2.ZERO   ## левый верхний угол (глобально)
var ghost_scale := 1.0
var ghost_cell := 74.0
var ghost_gap := 5.0
var ghost_skin := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Частицы из точки (глобально). effect — id из BB.EFFECTS; пусто — выбранный игроком.
func burst(pos: Vector2, color: Color, count: int, delay := 0.0, effect := "") -> void:
	if delay > 0.0:
		get_tree().create_timer(delay).timeout.connect(func(): burst(pos, color, count, 0.0, effect))
		return
	var e := effect if effect != "" else Save.effect
	var k := 1.8
	if e == "rings":
		parts.append({"k": e, "p": pos, "v": Vector2.ZERO, "g": 0.0, "s": 6.0, "life": 1.0, "c": color, "rot": 0.0, "vr": 0.0, "fade": 0.035})
		count = 2
	for i in count:
		var q := {
			"k": e, "p": pos, "v": Vector2((randf() - 0.5) * 7.0, -randf() * 6.0 - 1.0) * k,
			"s": (4.0 + randf() * 6.0) * k, "life": 1.0, "c": color, "g": 0.28 * k,
			"rot": randf() * 6.0, "vr": (randf() - 0.5) * 0.4, "fade": 0.02,
		}
		match e:
			"sparks":
				# Быстрые яркие штрихи во все стороны
				var a := randf() * TAU
				q.v = Vector2(cos(a), sin(a)) * (6.0 + randf() * 7.0) * k * 0.8
				q.g = 0.12 * k
				q.c = color.lerp(Color.WHITE, 0.5)
				q.fade = 0.035
			"stars":
				q.s *= 1.4
				q.c = color.lerp(BB.C_GOLD, 0.45)
				q.vr *= 0.5
			"hearts":
				q.v = Vector2((randf() - 0.5) * 4.0, -randf() * 3.0 - 2.0) * k
				q.g = -0.04 * k
				q.s *= 1.5
				q.c = color.lerp(BB.C_HOT, 0.5)
				q.fade = 0.016
			"bubbles":
				q.v = Vector2((randf() - 0.5) * 3.0, -randf() * 2.5 - 1.5) * k
				q.g = -0.03 * k
				q.s *= 1.3
				q.fade = 0.014
			"rings":
				q.s *= 0.6
				q.fade = 0.03
			"leaves":
				# Листья разлетаются и медленно опускаются, покачиваясь
				q.v = Vector2((randf() - 0.5) * 6.0, -randf() * 4.0 - 1.0) * k
				q.g = 0.07 * k
				q.s *= 1.5
				q.c = color.lerp(Color("5fd068"), 0.6)
				q.fade = 0.014
			"snow":
				q.v = Vector2((randf() - 0.5) * 5.0, -randf() * 3.0 - 0.5) * k
				q.g = 0.045 * k
				q.s *= 1.3
				q.c = color.lerp(Color.WHITE, 0.75)
				q.vr *= 0.6
				q.fade = 0.013
			"coins":
				q.v = Vector2((randf() - 0.5) * 6.0, -randf() * 7.0 - 2.0) * k
				q.g = 0.34 * k
				q.s *= 1.25
				q.c = BB.C_GOLD
				q.vr = 0.25 + randf() * 0.25
				q.fade = 0.018
		parts.append(q)


func ghost_size() -> Vector2:
	if ghost == null:
		return Vector2.ZERO
	return Vector2(ghost.w * ghost_cell + (ghost.w - 1) * ghost_gap, ghost.h * ghost_cell + (ghost.h - 1) * ghost_gap)


func _process(dt: float) -> void:
	var f := dt * 60.0
	for p in parts:
		var v: Vector2 = p.v
		v.y += p.g * f
		if p.k == "bubbles":
			v.x += sin(p.life * 14.0 + p.rot) * 0.15 * f
		p.v = v
		p.p += v * f
		p.rot += p.vr * f
		p.life -= p.fade * f
	parts = parts.filter(func(p): return p.life > 0.0)
	queue_redraw()


func _draw() -> void:
	var inv := get_global_transform().affine_inverse()
	for p in parts:
		_draw_part(inv, p)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if ghost != null:
		var t := Time.get_ticks_msec() / 1000.0
		var o: Vector2 = inv * ghost_pos
		var step := (ghost_cell + ghost_gap) * ghost_scale
		# Тень под фигурой
		for k in ghost.cells.size():
			var v: Vector2i = ghost.cells[k]
			var pos := o + Vector2(v.y, v.x) * step + Vector2(0, 14)
			Skins.rrect(self, Rect2(pos, Vector2.ONE * ghost_cell * ghost_scale), Color(0, 0, 0, 0.18), 10)
		Skins.reset_filters()
		for k in ghost.cells.size():
			var v: Vector2i = ghost.cells[k]
			var pos := o + Vector2(v.y, v.x) * step
			var half := Vector2.ONE * ghost_cell * 0.5
			var fr: String = ghost.fruits[k] if ghost.has("fruits") else ""
			Skins.block(self, pos + half * ghost_scale - half, ghost_cell, ghost.color, ghost_skin, t, v.x * ghost.w + v.y, fr, false, ghost_scale)


func _draw_part(inv: Transform2D, p: Dictionary) -> void:
	var a := maxf(p.life, 0.0)
	var col := Color(p.c, a)
	var s: float = p.s
	match p.k:
		"sparks":
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			var at: Vector2 = inv * p.p
			draw_line(at, at - p.v * 2.2, col, maxf(s * 0.35, 2.0), true)
			draw_circle(at, s * 0.3, Color(1, 1, 1, a))
		"stars":
			draw_set_transform(inv * p.p, p.rot, Vector2.ONE)
			var pts := PackedVector2Array()
			for k in 10:
				var r := s * (0.6 if k % 2 == 0 else 0.26)
				var ang := -PI / 2.0 + k * PI / 5.0
				pts.append(Vector2(cos(ang), sin(ang)) * r)
			draw_colored_polygon(pts, col)
		"hearts":
			draw_set_transform(inv * p.p, sin(p.rot) * 0.3, Vector2.ONE)
			draw_colored_polygon(Skins.heart_poly(Vector2.ZERO, s), col)
		"bubbles":
			draw_set_transform(inv * p.p, 0.0, Vector2.ONE)
			draw_circle(Vector2.ZERO, s * 0.5, Color(p.c, a * 0.18))
			draw_arc(Vector2.ZERO, s * 0.5, 0.0, TAU, 20, Color(p.c.lerp(Color.WHITE, 0.4), a * 0.9), 2.0, true)
			draw_circle(Vector2(-s * 0.17, -s * 0.17), s * 0.1, Color(1, 1, 1, a * 0.8))
		"leaves":
			draw_set_transform(inv * p.p, p.rot + sin(p.rot * 3.0) * 0.4, Vector2.ONE)
			var leaf := PackedVector2Array([Vector2(0, -s * 0.6), Vector2(s * 0.32, -s * 0.1), Vector2(s * 0.2, s * 0.4),
				Vector2(0, s * 0.6), Vector2(-s * 0.2, s * 0.4), Vector2(-s * 0.32, -s * 0.1)])
			draw_colored_polygon(leaf, col)
			draw_line(Vector2(0, -s * 0.5), Vector2(0, s * 0.55), Color(1, 1, 1, a * 0.5), 1.5, true)
		"snow":
			draw_set_transform(inv * p.p, p.rot, Vector2.ONE)
			for k in 3:
				var d := Vector2.RIGHT.rotated(PI * k / 3.0) * s * 0.55
				draw_line(-d, d, col, maxf(2.0, s * 0.16), true)
			draw_circle(Vector2.ZERO, s * 0.14, Color(1, 1, 1, a))
		"coins":
			# Монетка крутится: ширина меняется, как у диска, повёрнутого ребром
			var wdt := absf(cos(p.rot)) * 0.9 + 0.1
			draw_set_transform(inv * p.p, 0.0, Vector2(wdt, 1.0))
			draw_circle(Vector2.ZERO, s * 0.55, Color(Color("b8860b"), a))
			draw_circle(Vector2.ZERO, s * 0.44, col)
			draw_circle(Vector2(-s * 0.12, -s * 0.14), s * 0.14, Color(1, 1, 1, a * 0.7))
		"rings":
			draw_set_transform(inv * p.p, 0.0, Vector2.ONE)
			if p.v == Vector2.ZERO:
				var r := (1.0 - a) * 90.0 + 8.0
				draw_arc(Vector2.ZERO, r, 0.0, TAU, 40, Color(p.c.lerp(Color.WHITE, 0.3), a), 5.0 * a + 1.0, true)
			else:
				draw_circle(Vector2.ZERO, s * 0.4, col)
		_:
			draw_set_transform(inv * p.p, p.rot, Vector2.ONE)
			draw_rect(Rect2(-s / 2.0, -s / 2.0, s, s), col)


## Всплывающая надпись над точкой (глобально): крупный текст + мелкая подпись
func float_text(center: Vector2, main: String, sub: String, size := 1, gold := false) -> void:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", -6)
	var fs := int((30 + size * 5) * 1.8)
	var l := UI.label(main, fs, BB.C_GOLD if gold else Color.WHITE, UI.F_BLACK)
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.35))
	box.add_child(l)
	if sub != "":
		var s := UI.label(sub, 36, BB.C_YELLOW, UI.F_BLACK)
		s.add_theme_constant_override("outline_size", 8)
		s.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.35))
		box.add_child(s)
	add_child(box)
	box.reset_size()
	var sz := box.get_combined_minimum_size()
	box.size = sz
	box.pivot_offset = sz * 0.5
	var c: Vector2 = get_global_transform().affine_inverse() * center
	box.position = c - sz * 0.5 + Vector2(0, sz.y * 0.2)
	box.scale = Vector2.ONE * 0.7
	box.modulate.a = 0.0
	var tw := box.create_tween()
	tw.set_parallel(true)
	tw.tween_property(box, "modulate:a", 1.0, 0.15)
	tw.tween_property(box, "scale", Vector2.ONE * 1.1, 0.15)
	tw.tween_property(box, "position:y", c.y - sz.y * 0.5, 0.15)
	tw.chain().set_parallel(true)
	tw.tween_property(box, "scale", Vector2.ONE, 0.85).set_ease(Tween.EASE_OUT)
	tw.tween_property(box, "position:y", c.y - sz.y * 1.3, 0.85).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(box, "modulate:a", 0.0, 0.85).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(box.queue_free)


## Маленькое «+10» над клеткой: выскакивает, всплывает и гаснет
## hold — сколько секунд надпись стоит на месте, прежде чем всплыть и погаснуть (для смайликов)
func pop(center: Vector2, text: String, delay := 0.0, size := 30, hold := 0.0) -> void:
	var l := UI.label(text, size, Color.WHITE, UI.F_BLACK)
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	add_child(l)
	l.reset_size()
	var sz := l.size
	l.pivot_offset = sz * 0.5
	var c: Vector2 = get_global_transform().affine_inverse() * center
	l.position = c - sz * 0.5
	l.scale = Vector2.ONE * 0.3
	l.modulate.a = 0.0
	var tw := l.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(l, "modulate:a", 1.0, 0.08)
	tw.parallel().tween_property(l, "scale", Vector2.ONE * 1.2, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector2.ONE, 0.1)
	if hold > 0.0:
		# Пока стоит — слегка покачивается, чтобы взгляд за него цеплялся
		var sway := hold / 4.0
		for k in 2:
			tw.tween_property(l, "rotation", 0.12, sway).set_trans(Tween.TRANS_SINE)
			tw.tween_property(l, "rotation", -0.12, sway).set_trans(Tween.TRANS_SINE)
		tw.tween_property(l, "rotation", 0.0, 0.08)
	tw.tween_property(l, "position:y", c.y - sz.y * 0.5 - size * 1.4, 0.5).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_ease(Tween.EASE_IN)
	tw.tween_callback(l.queue_free)


## Фрукт летит из клетки в счётчик задания
func fly(text: String, from: Vector2, to: Vector2, size: int, done: Callable) -> void:
	var l := UI.label(text, size)
	add_child(l)
	l.reset_size()
	var sz := l.size
	var inv := get_global_transform().affine_inverse()
	l.position = inv * from - sz * 0.5
	var tw := l.create_tween()
	tw.tween_property(l, "position", inv * to - sz * 0.5, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(l, "scale", Vector2.ONE * 0.8, 0.6)
	tw.tween_callback(func():
		l.queue_free()
		done.call())
