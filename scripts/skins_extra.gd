class_name SkinsX
extends RefCounted
## Дополнительные стили блоков: 5 для сундуков и 20 призовых за лигу и место в рейтинге.
## Рисуются теми же приёмами, что и основные (Skins): блок уже отцентрирован, R — его квадрат.
## draw() возвращает false, если такого стиля нет.

const NIGHT := Color("141a3a")


static func _star(c: Vector2, r1: float, r2: float, n := 5, rot := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in n * 2:
		var a := PI * k / n + rot
		var r := r1 if k % 2 == 0 else r2
		pts.append(c + Vector2(sin(a), -cos(a)) * r)
	return pts


static func _poly(ci: CanvasItem, pts: Array, col: Color) -> void:
	ci.draw_colored_polygon(PackedVector2Array(pts), Skins.fc(col))


static func _line(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, w: float) -> void:
	ci.draw_line(a, b, Skins.fc(col), maxf(1.0, w), true)


static func _hsv(h: float, s: float, v: float) -> Color:
	return Color.from_hsv(fposmod(h, 1.0), s, v)


static func draw(ci: CanvasItem, R: Rect2, s: float, rad: float, col: Color, id: String, t: float, i: int) -> bool:
	var h := s * 0.5
	var P := func(x: float, y: float) -> Vector2: return Vector2(-h + x * s, -h + y * s)
	var In := R.grow(-s * 0.06)          # внутренний квадрат — чтобы не вылезать за скруглённые углы
	var wd := i * Skins.W
	match id:
		# ---------- для сундуков ----------
		"brick":
			Skins.bevel(ci, R, col, rad, s)
			var m := Color(0, 0, 0, 0.28)
			var lw := s * 0.045
			for y in [0.36, 0.68]:
				ci.draw_rect(Rect2(-h + s * 0.04, -h + s * y, s * 0.92, lw), Skins.fc(m))
			for seg in [[0.5, 0.06, 0.36], [0.28, 0.36, 0.68], [0.72, 0.36, 0.68], [0.5, 0.68, 0.92]]:
				ci.draw_rect(Rect2(-h + s * seg[0], -h + s * seg[1], lw, s * (seg[2] - seg[1])), Skins.fc(m))
		"plaid":
			Skins.rrect(ci, R, col.darkened(0.12), rad)
			for x in [0.22, 0.62]:
				ci.draw_rect(Rect2(-h + s * x, -h + s * 0.03, s * 0.16, s * 0.94), Skins.fc(Color(1, 1, 1, 0.22)))
				ci.draw_rect(Rect2(-h + s * 0.03, -h + s * x, s * 0.94, s * 0.16), Skins.fc(Color(0, 0, 0, 0.2)))
			for x in [0.3, 0.7]:
				ci.draw_rect(Rect2(-h + s * x - s * 0.012, -h + s * 0.03, s * 0.024, s * 0.94), Skins.fc(Color(1, 1, 1, 0.55)))
				ci.draw_rect(Rect2(-h + s * 0.03, -h + s * x - s * 0.012, s * 0.94, s * 0.024), Skins.fc(Color(1, 1, 1, 0.55)))
		"gum":
			Skins.rrect(ci, R, col.darkened(0.2), rad * 2.2)
			Skins.rrect(ci, Rect2(R.position, Vector2(s, s * 0.93)), col.lerp(Color.WHITE, 0.18), rad * 2.2)
			Skins.ellipse(ci, P.call(0.36, 0.3), s * 0.2, s * 0.11, Color(1, 1, 1, 0.55))
			Skins.circ(ci, P.call(0.68, 0.24), s * 0.04, Color(1, 1, 1, 0.7))
		"plate":
			Skins.rrect(ci, R, Color("5d6675"), rad)
			Skins.vgrad(ci, In, [[0.0, Color("dfe5ee").lerp(col, 0.25)], [0.5, Color("a9b3c4").lerp(col, 0.35)], [1.0, Color("7b8698").lerp(col, 0.25)]])
			for d in [[0.2, 0.2], [0.8, 0.2], [0.2, 0.8], [0.8, 0.8]]:
				Skins.circ(ci, P.call(d[0], d[1]), s * 0.065, Color(0, 0, 0, 0.3))
				Skins.circ(ci, P.call(d[0] - 0.012, d[1] - 0.012), s * 0.045, Color(1, 1, 1, 0.75))
		"paper":
			Skins.rrect(ci, R, col, rad)
			_poly(ci, [In.position, Vector2(In.end.x, In.position.y), Vector2(In.position.x, In.end.y)], Color(1, 1, 1, 0.3))
			_poly(ci, [Vector2(In.end.x, In.position.y), In.end, Vector2(In.position.x, In.end.y)], Color(0, 0, 0, 0.16))
			_poly(ci, [Vector2.ZERO, P.call(0.94, 0.5), In.end, P.call(0.5, 0.94)], Color(0, 0, 0, 0.12))
		# ---------- призовые: Серебро ----------
		"crystal":
			Skins.rrect(ci, R, col.darkened(0.3), rad)
			var a := In.position
			var b := Vector2(In.end.x, In.position.y)
			var c := In.end
			var d := Vector2(In.position.x, In.end.y)
			_poly(ci, [a, b, Vector2.ZERO], col.lerp(Color.WHITE, 0.5))
			_poly(ci, [a, Vector2.ZERO, d], col.lerp(Color.WHITE, 0.2))
			_poly(ci, [b, c, Vector2.ZERO], col.darkened(0.12))
			_poly(ci, [d, Vector2.ZERO, c], col.darkened(0.32))
			var tw := Skins.wave(Skins.ph(t, 2.2, wd))
			_poly(ci, [P.call(0.5, 0.3), P.call(0.7, 0.5), P.call(0.5, 0.7), P.call(0.3, 0.5)], Color(1, 1, 1, 0.18 + 0.3 * tw))
		"chrome":
			Skins.rrect(ci, R, Color("6c7686"), rad)
			Skins.vgrad(ci, In, [[0.0, Color("f4f7fb")], [0.46, Color("aab4c6")], [0.5, col.lerp(Color("596273"), 0.45)], [1.0, Color("e3e9f2")]])
			var x := -h + s * (Skins.ph(t, 2.6, wd) * 1.6 - 0.3)
			Skins.clip_poly(ci, PackedVector2Array([Vector2(x, -h), Vector2(x + s * 0.16, -h), Vector2(x + s * 0.02, h), Vector2(x - s * 0.14, h)]), In, Color(1, 1, 1, 0.5))
		"target":
			Skins.rrect(ci, R, Color("f6f1e7"), rad)
			var k := 1.0 + 0.05 * Skins.wave(Skins.ph(t, 1.6, wd))
			for ring in [[0.42, col], [0.31, Color("f6f1e7")], [0.2, col], [0.085, Color("f6f1e7")]]:
				Skins.circ(ci, Vector2.ZERO, s * ring[0] * k, ring[1])
		"stripes":
			Skins.rrect(ci, R, col, rad)
			var off := Skins.ph(t, 1.8) * s * 0.4
			for n in range(-3, 4):
				var x0 := -h + n * s * 0.4 + off
				Skins.clip_poly(ci, PackedVector2Array([Vector2(x0, -h), Vector2(x0 + s * 0.2, -h), Vector2(x0 - s * 0.3, h), Vector2(x0 - s * 0.5, h)]), In, Color(1, 1, 1, 0.42))
		"dice":
			Skins.rrect(ci, R, col.darkened(0.25), rad * 1.6)
			Skins.rrect(ci, Rect2(R.position, Vector2(s, s * 0.93)), Color("fbf7ee"), rad * 1.6)
			var pips := [[[0.5, 0.47]], [[0.3, 0.27], [0.7, 0.67]], [[0.3, 0.27], [0.5, 0.47], [0.7, 0.67]],
				[[0.3, 0.27], [0.7, 0.27], [0.3, 0.67], [0.7, 0.67]], [[0.3, 0.27], [0.7, 0.27], [0.5, 0.47], [0.3, 0.67], [0.7, 0.67]],
				[[0.3, 0.25], [0.7, 0.25], [0.3, 0.47], [0.7, 0.47], [0.3, 0.69], [0.7, 0.69]]]
			for d in pips[i % 6]:
				Skins.circ(ci, P.call(d[0], d[1]), s * 0.085, col.darkened(0.15))
		"frost":
			Skins.rrect(ci, R, col.lerp(Color("7fb6e6"), 0.6), rad)
			Skins.vgrad(ci, In, [[0.0, Color("ffffff")], [1.0, col.lerp(Color("bfe3ff"), 0.7)]])
			var fc2 := col.lerp(Color("3b83c4"), 0.6)
			for k in 3:
				var dir := Vector2.RIGHT.rotated(PI * k / 3.0 + 0.2 * Skins.wave(Skins.ph(t, 5.0, wd))) * s * 0.34
				_line(ci, -dir, dir, fc2, s * 0.06)
				for sgn in [-1.0, 1.0]:
					var tip: Vector2 = dir * sgn
					_line(ci, tip * 0.6, tip * 0.6 + tip.rotated(0.9) * 0.3, fc2, s * 0.045)
					_line(ci, tip * 0.6, tip * 0.6 + tip.rotated(-0.9) * 0.3, fc2, s * 0.045)
			Skins.circ(ci, Vector2.ZERO, s * 0.06, Color.WHITE)
		# ---------- призовые: Золото ----------
		"honey":
			var amber := col.lerp(Color("f0a81e"), 0.7)
			Skins.rrect(ci, R, Color("7a4a08"), rad)
			Skins.rrect(ci, In, amber.darkened(0.2), rad * 0.5)
			var drip := Skins.wave(Skins.ph(t, 2.4, wd))
			for c in [[0.3, 0.33], [0.7, 0.33], [0.5, 0.68]]:
				var hex := PackedVector2Array()
				for k in 6:
					hex.append(P.call(c[0], c[1]) + Vector2.UP.rotated(TAU * k / 6.0) * s * 0.2)
				ci.draw_colored_polygon(hex, Skins.fc(amber.lerp(Color("ffe08a"), 0.25 + 0.3 * drip)))
				Skins.circ(ci, P.call(c[0] - 0.05, c[1] - 0.06), s * 0.035, Color(1, 1, 1, 0.6))
		"stained":
			Skins.rrect(ci, R, Color("17131f"), rad)
			var glow := 0.75 + 0.25 * Skins.wave(Skins.ph(t, 3.0, wd))
			var q := s * 0.39
			var g := s * 0.045
			var shades := [col.lerp(Color.WHITE, 0.25), _hsv(col.h + 0.09, col.s, col.v), _hsv(col.h - 0.09, col.s, col.v), col.darkened(0.2)]
			for k in 4:
				var o := Vector2(-q - g * 0.5 if k % 2 == 0 else g * 0.5, -q - g * 0.5 if k < 2 else g * 0.5)
				var sh: Color = shades[k]
				Skins.rrect(ci, Rect2(o, Vector2(q, q)), Color(sh.r * glow, sh.g * glow, sh.b * glow), s * 0.05)
			Skins.circ(ci, Vector2.ZERO, s * 0.1, Color("17131f"))
			Skins.circ(ci, Vector2.ZERO, s * 0.06, Color("ffe9a8"))
		"star":
			Skins.rrect(ci, R, col.darkened(0.45), rad)
			Skins.rrect(ci, In, col.darkened(0.25), rad * 0.6)
			var k := 0.9 + 0.12 * Skins.wave(Skins.ph(t, 1.4, wd))
			ci.draw_colored_polygon(_star(Vector2(0, s * 0.03), s * 0.4 * k, s * 0.17 * k), Skins.fc(Color(0, 0, 0, 0.25)))
			ci.draw_colored_polygon(_star(Vector2.ZERO, s * 0.4 * k, s * 0.17 * k), Skins.fc(Color("ffd84d")))
			ci.draw_colored_polygon(_star(Vector2(0, -s * 0.02), s * 0.2 * k, s * 0.085 * k), Skins.fc(Color("fff3b0")))
		"moon":
			var sky := NIGHT.lerp(col, 0.3)
			Skins.rrect(ci, R, sky, rad)
			Skins.circ(ci, P.call(0.48, 0.5), s * 0.3, Color("fff1c4"))
			Skins.circ(ci, P.call(0.6, 0.42), s * 0.26, sky)
			for d in [[0.76, 0.24, 0.0], [0.82, 0.66, 0.9], [0.24, 0.2, 1.7]]:
				Skins.circ(ci, P.call(d[0], d[1]), s * (0.025 + 0.02 * Skins.wave(Skins.ph(t, 1.8, d[2] + wd))), Color.WHITE)
		"royal":
			Skins.rrect(ci, R, Color("d9a520"), rad)
			Skins.rrect(ci, In, col.lerp(Color("4b1d7a"), 0.55), rad * 0.5)
			var pul := Skins.wave(Skins.ph(t, 2.0, wd))
			_poly(ci, [P.call(0.5, 0.2), P.call(0.74, 0.5), P.call(0.5, 0.8), P.call(0.26, 0.5)], Color("ffd84d"))
			_poly(ci, [P.call(0.5, 0.2), P.call(0.74, 0.5), P.call(0.5, 0.5)], Color("fff0a8"))
			_poly(ci, [P.call(0.5, 0.8), P.call(0.26, 0.5), P.call(0.5, 0.5)], Color("c88a12"))
			for d in [[0.18, 0.18], [0.82, 0.18], [0.18, 0.82], [0.82, 0.82]]:
				Skins.circ(ci, P.call(d[0], d[1]), s * (0.04 + 0.015 * pul), Color("ffd84d"))
		# ---------- призовые: Платина ----------
		"circuit":
			Skins.rrect(ci, R, col.lerp(Color("123a52"), 0.75), rad)
			Skins.rrect(ci, In, Color("081520"), rad * 0.5)
			var neon := col.lerp(Color.WHITE, 0.35)
			var lw := s * 0.05
			var path := [P.call(0.16, 0.26), P.call(0.46, 0.26), P.call(0.46, 0.6), P.call(0.84, 0.6)]
			var path2 := [P.call(0.16, 0.78), P.call(0.3, 0.78), P.call(0.3, 0.46)]
			var path3 := [P.call(0.84, 0.22), P.call(0.66, 0.22), P.call(0.66, 0.42)]
			for pth in [path, path2, path3]:
				for k in range(1, pth.size()):
					_line(ci, pth[k - 1], pth[k], Color(neon, 0.7), lw)
				Skins.circ(ci, pth[0], s * 0.055, neon)
				Skins.circ(ci, pth[pth.size() - 1], s * 0.055, neon)
			# огонёк бежит по главной дорожке
			var u := Skins.ph(t, 1.6, wd) * 3.0
			var seg := mini(int(u), 2)
			Skins.circ(ci, (path[seg] as Vector2).lerp(path[seg + 1], u - seg), s * 0.07, Color.WHITE)
		"aurora":
			Skins.rrect(ci, R, Color("070b24"), rad)
			Skins.animated = true
			var sh := t * 0.12 + i * 0.045
			Skins.vgrad(ci, In, [[0.0, Color("070b24")], [0.3, _hsv(0.42 + 0.12 * sin(sh * TAU), 0.8, 0.9)],
				[0.6, _hsv(0.72 + 0.1 * sin(sh * TAU + 1.3), 0.7, 0.8)], [1.0, Color("0d1138").lerp(col, 0.35)]])
			for d in [[0.2, 0.14], [0.55, 0.1], [0.82, 0.18]]:
				Skins.circ(ci, P.call(d[0], d[1]), s * 0.022, Color(1, 1, 1, 0.9))
		"flame":
			Skins.rrect(ci, R, Color("3a0c06"), rad)
			Skins.vgrad(ci, In, [[0.0, Color("3a0c06")], [1.0, col.lerp(Color("c2330a"), 0.7)]])
			var f := Skins.wave(Skins.ph(t, 0.7, wd))
			var top := 0.14 + 0.07 * f
			var sway := (f - 0.5) * 0.08
			_poly(ci, [P.call(0.5 + sway, top), P.call(0.74, 0.52), P.call(0.68, 0.8), P.call(0.5, 0.9), P.call(0.32, 0.8), P.call(0.26, 0.52)], Color("ff8a1e"))
			_poly(ci, [P.call(0.5 + sway * 0.5, top + 0.2), P.call(0.63, 0.6), P.call(0.58, 0.8), P.call(0.5, 0.86), P.call(0.42, 0.8), P.call(0.37, 0.6)], Color("ffd84d"))
			Skins.circ(ci, P.call(0.5, 0.74), s * 0.07, Color("fff6cf"))
		"plasma":
			Skins.rrect(ci, R, col.darkened(0.75), rad)
			var pu := Skins.ph(t, 1.5, wd)
			Skins.radial(ci, Vector2.ZERO, s * 0.44, col.darkened(0.6), col.lerp(Color.WHITE, 0.55), 6)
			for k in 2:
				var rr := fposmod(pu + k * 0.5, 1.0)
				ci.draw_arc(Vector2.ZERO, s * (0.1 + 0.34 * rr), 0.0, TAU, 28, Skins.fc(Color(1, 1, 1, 0.75 * (1.0 - rr))), maxf(1.0, s * 0.04), true)
			Skins.circ(ci, Vector2.ZERO, s * 0.09, Color.WHITE)
		# ---------- призовые: Алмаз ----------
		"lava":
			Skins.rrect(ci, R, Color("120806"), rad)
			Skins.rrect(ci, In, Color("2a1410"), rad * 0.5)
			var hot := Skins.wave(Skins.ph(t, 1.9, wd))
			var lc := Color("ff5a12").lerp(Color("ffd84d"), hot).lerp(col, 0.2)
			var cr := [[P.call(0.1, 0.34), P.call(0.34, 0.46), P.call(0.46, 0.3), P.call(0.68, 0.42), P.call(0.9, 0.28)],
				[P.call(0.34, 0.46), P.call(0.4, 0.7), P.call(0.24, 0.9)], [P.call(0.68, 0.42), P.call(0.6, 0.66), P.call(0.8, 0.86)]]
			for pth in cr:
				for k in range(1, pth.size()):
					_line(ci, pth[k - 1], pth[k], Color(lc, 0.35), s * 0.13)
				for k in range(1, pth.size()):
					_line(ci, pth[k - 1], pth[k], lc, s * 0.055)
			Skins.circ(ci, P.call(0.34, 0.46), s * 0.06, Color("fff3b0"))
			Skins.outline(ci, R, Color(lc, 0.55), rad, s * 0.045)
		"obsidian":
			Skins.rrect(ci, R, col.lerp(Color.WHITE, 0.2), rad)
			Skins.rrect(ci, R.grow(-s * 0.05), Color("0a0a12"), rad * 0.7)
			_poly(ci, [P.call(0.1, 0.1), P.call(0.56, 0.1), P.call(0.1, 0.56)], Color(1, 1, 1, 0.13))
			_poly(ci, [P.call(0.9, 0.9), P.call(0.6, 0.9), P.call(0.9, 0.6)], Color(col, 0.35))
			var gl := Skins.wave(Skins.ph(t, 2.8, wd))
			if gl > 0.01:   # погасший блик не рисуем: из звёздочки нулевого размера полигон не собрать
				ci.draw_colored_polygon(_star(P.call(0.3, 0.3), s * 0.12 * gl, s * 0.03 * gl, 4), Skins.fc(Color.WHITE))
		"rainbow":
			Skins.animated = true
			var hu := t * 0.18 + i * 0.035
			Skins.rrect(ci, R, _hsv(hu + 0.3, 0.7, 0.6), rad)
			Skins.vgrad(ci, In, [[0.0, _hsv(hu, 0.75, 1.0)], [0.5, _hsv(hu + 0.14, 0.75, 1.0)], [1.0, _hsv(hu + 0.28, 0.75, 0.95)]])
			Skins.rrect(ci, Rect2(P.call(0.16, 0.13), Vector2(s * 0.68, s * 0.1)), Color(1, 1, 1, 0.45), s * 0.05)
		# ---------- призовые: тройка лучших ----------
		"void":
			Skins.rrect(ci, R, col.darkened(0.5), rad)
			Skins.rrect(ci, R.grow(-s * 0.05), Color("05040c"), rad * 0.7)
			var rot := Skins.ph(t, 3.0, wd) * TAU
			for k in 3:
				var a0 := rot + TAU * k / 3.0
				ci.draw_arc(Vector2.ZERO, s * 0.3, a0, a0 + 1.5, 14, Skins.fc(col.lerp(Color.WHITE, 0.3 + 0.2 * k)), maxf(1.0, s * 0.075), true)
			ci.draw_arc(Vector2.ZERO, s * 0.18, -rot, -rot + 4.2, 18, Skins.fc(Color(1, 1, 1, 0.55)), maxf(1.0, s * 0.03), true)
			Skins.circ(ci, Vector2.ZERO, s * 0.11, Color.BLACK)
			for d in [[0.16, 0.2], [0.84, 0.3], [0.2, 0.84]]:
				Skins.circ(ci, P.call(d[0], d[1]), s * 0.02, Color(1, 1, 1, 0.8))
		"champion":
			Skins.rrect(ci, R, Color("a8700c"), rad)
			Skins.vgrad(ci, In, [[0.0, Color("fff0a8")], [0.5, Color("ffd03a")], [1.0, Color("e09a16")]])
			ci.draw_colored_polygon(_star(Vector2(0, s * 0.03), s * 0.36, s * 0.15), Skins.fc(Color("a8700c")))
			ci.draw_colored_polygon(_star(Vector2.ZERO, s * 0.36, s * 0.15), Skins.fc(Color("fffdf2")))
			Skins.circ(ci, Vector2.ZERO, s * 0.07, col)
			var sx := -h + s * (Skins.ph(t, 2.2, wd) * 1.7 - 0.35)
			Skins.clip_poly(ci, PackedVector2Array([Vector2(sx, -h), Vector2(sx + s * 0.18, -h), Vector2(sx - s * 0.02, h), Vector2(sx - s * 0.2, h)]), In, Color(1, 1, 1, 0.55))
		_:
			return false
	return true
