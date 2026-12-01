class_name SkinAtlas
extends RefCounted
## Готовые картинки блоков. Рисовать блок стиля «с нуля» дорого: десятки вызовов на блок,
## на телефоне полное поле сложного стиля занимало 20–58 мс на кадр (замер tools: BENCH в main.gd).
## Здесь блоки стиля один раз рисуются в общую картинку — все 8 цветов × FRAMES кадров анимации, —
## и дальше поле, лоток и фигура в руке просто выводят из неё нужный кусочек.
##
## Картинка готовится постепенно, по столбцу за кадр, чтобы не было рывка. Пока она не готова,
## Skins.block рисует блок по-старому. Стили запрашиваются явно (request): стиль игрока,
## следующий по очереди и стиль соперника; старые картинки выгружаются.

const PX := 128                ## размер блока в картинке, пикс.
const STRIDE := PX + 4         ## шаг сетки (с зазором, чтобы соседние блоки не подтекали)
const FPS := 10.0              ## кадров анимации в секунду
const FRAMES := 36             ## кадров в цикле (3,6 с)
const COLS := 18               ## кадров в ряду; на цвет — FRAMES / COLS рядов
const KEEP := 4                ## сколько стилей держать одновременно

static var enabled := true
static var _host: Node
static var _atlases := {}      ## номер стиля → {vp, baker, tex, ready, animated, used}
static var _tick := 0
static var _color_idx := {}   ## цвет (rgba32) → номер в BB.COLORS


static func _rows_per_color() -> int:
	return FRAMES / COLS


## Попросить подготовить стиль (ничего не делает, если он уже есть или это «Классика»)
static func request(skin: int) -> void:
	if not enabled or skin <= 0 or skin >= BB.SKINS.size():
		return
	_tick += 1
	if _atlases.has(skin):
		_atlases[skin].used = _tick
		return
	if _host == null or not is_instance_valid(_host):
		var tree := Engine.get_main_loop() as SceneTree
		if tree == null:
			return
		_host = Node.new()
		_host.name = "SkinAtlasHost"
		tree.root.add_child.call_deferred(_host)
	# Лишние картинки выгружаем: давно не использованные — первыми
	while _atlases.size() >= KEEP:
		var oldest := -1
		for k in _atlases:
			if oldest < 0 or _atlases[k].used < _atlases[oldest].used:
				oldest = k
		drop(oldest)
	var vp := SubViewport.new()
	vp.size = Vector2i(COLS * STRIDE, BB.COLORS.size() * _rows_per_color() * STRIDE)
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var baker := Baker.new()
	baker.skin = skin
	vp.add_child(baker)
	_atlases[skin] = {"vp": vp, "baker": baker, "tex": vp.get_texture(), "ready": false, "animated": true, "used": _tick}
	_host.add_child.call_deferred(vp)


static func drop(skin: int) -> void:
	if _atlases.has(skin):
		var vp: SubViewport = _atlases[skin].vp
		if is_instance_valid(vp):
			vp.queue_free()
		_atlases.erase(skin)


## Всё заново (после возврата приложения из фона картинки могли пропасть)
static func rebuild_all() -> void:
	var skins := _atlases.keys()
	for s in skins:
		drop(s)
	for s in skins:
		request(s)


static func is_ready(skin: int) -> bool:
	return _atlases.has(skin) and _atlases[skin].ready


## Нарисовать блок из картинки. false — картинки нет (или цвет не из набора): рисуйте по-старому.
## Учитывает фильтры Skins.ALPHA / BRIGHT / GRAY.
static func draw(ci: CanvasItem, pos: Vector2, s: float, col: Color, skin: int, t: float, i: int, scale: float) -> bool:
	var a = _atlases.get(skin)
	if a == null or not a.ready or not enabled:
		return false
	# Подсветка и обесцвечивание меняют цвета внутри рисунка — такие блоки рисуем по-старому
	# (их немного: линия, которая вот-вот соберётся, фигура, которой нет места)
	if Skins.GRAY > 0.0 or Skins.BRIGHT > 1.0:
		return false
	# Цвет ищем по 8-битному значению: у блоков из сохранённой партии он восстановлен из строки
	# и в последних знаках может не совпасть с BB.COLORS
	if _color_idx.is_empty():
		for k in BB.COLORS.size():
			_color_idx[BB.COLORS[k].to_rgba32()] = k
	var ci_col: int = _color_idx.get(col.to_rgba32(), -1)
	if ci_col < 0:
		return false
	a.used = _tick
	var half := s * 0.5
	var dst := Rect2(pos + Vector2(half, half) * (1.0 - scale), Vector2(s, s) * scale)
	var v := Skins.BRIGHT
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if not a.animated:
		ci.draw_texture_rect_region(a.tex, dst, _src(ci_col, posmod(i, FRAMES)), Color(v, v, v, Skins.ALPHA))
		return true
	# Анимация: два соседних кадра с плавным переходом между ними — движение без рывков
	var ft := fposmod((t + i * Skins.W) * FPS, float(FRAMES))
	var f := int(ft) % FRAMES
	var k := ft - floorf(ft)
	# Прозрачность двух кадров подобрана так, чтобы вместе они всегда давали ровно Skins.ALPHA.
	# Иначе полупрозрачный блок (тень фигуры на поле) становился то плотнее, то бледнее
	# десять раз в секунду — мигал.
	if k < 0.02:
		k = 0.0
	var a2 := Skins.ALPHA * k
	var a1 := Skins.ALPHA * (1.0 - k) / maxf(0.001, 1.0 - a2)
	ci.draw_texture_rect_region(a.tex, dst, _src(ci_col, f), Color(v, v, v, a1))
	if k > 0.0:
		ci.draw_texture_rect_region(a.tex, dst, _src(ci_col, (f + 1) % FRAMES), Color(v, v, v, a2))
	return true


static func _src(color_i: int, f: int) -> Rect2:
	return Rect2((f % COLS) * STRIDE, (color_i * _rows_per_color() + f / COLS) * STRIDE, PX, PX)


## Рисует блоки стиля в картинку: по столбцу за кадр
class Baker extends Control:
	var skin := 0
	var col := 0            ## какой столбец рисуем
	var animated := true
	var _probed := false

	var _frames := 0
	var _done_at := 0

	func _process(_dt: float) -> void:
		_frames += 1
		if col <= SkinAtlas.COLS:
			queue_redraw()

	func _draw() -> void:
		var a = SkinAtlas._atlases.get(skin)
		if a == null:
			return
		# Первые кадры пропускаем: пока картинка не начала обновляться, нарисованный столбец
		# в неё не попадает (так терялся первый столбец — блоки пропадали и мигали)
		if _frames < 3:
			return
		if col >= SkinAtlas.COLS:
			if col == SkinAtlas.COLS:
				if _done_at == 0:
					_done_at = _frames
				if _frames < _done_at + 2:
					return                     # даём последнему столбцу попасть в картинку
				# Последний столбец уже на экране картинки — больше её не перерисовываем
				a.animated = animated
				a.tex = (a.vp as SubViewport).get_texture()
				a.ready = true
				if OS.is_debug_build():
					# Самопроверка в отладочной сборке: пустых кадров быть не должно
					var img: Image = a.tex.get_image()
					var holes := 0
					for cy in BB.COLORS.size() * SkinAtlas._rows_per_color():
						for cx in SkinAtlas.COLS:
							if img.get_pixel(cx * SkinAtlas.STRIDE + 64, cy * SkinAtlas.STRIDE + 64).a < 0.5:
								holes += 1
					print("ATLAS skin=%s animated=%s empty frames=%d" % [BB.SKINS[skin][0], animated, holes])
				(a.vp as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
				col += 1
				set_process(false)
			return
		Skins.reset_filters()
		var was := SkinAtlas.enabled
		SkinAtlas.enabled = false       # рисуем «с нуля», не из картинок
		Skins.LOOP = SkinAtlas.FRAMES / SkinAtlas.FPS
		if not _probed:
			# Анимирован ли стиль: обращается ли он ко времени при рисовании
			_probed = true
			Skins.animated = false
			Skins.block(self, Vector2(-9999, -9999), SkinAtlas.PX, BB.COLORS[0], skin, 0.0, 0)
			animated = Skins.animated
		var rows := SkinAtlas._rows_per_color()
		for c in BB.COLORS.size():
			for r in rows:
				var f := r * SkinAtlas.COLS + col
				var p := Vector2(col * SkinAtlas.STRIDE, (c * rows + r) * SkinAtlas.STRIDE)
				# Анимированный стиль: кадр f — момент времени; неподвижный: кадр f — номер клетки
				# (у некоторых стилей рисунок зависит от клетки — например, точки на костях)
				if animated:
					Skins.block(self, p, SkinAtlas.PX, BB.COLORS[c], skin, f / SkinAtlas.FPS, 0)
				else:
					Skins.block(self, p, SkinAtlas.PX, BB.COLORS[c], skin, 0.35, f)
		SkinAtlas.enabled = was
		Skins.LOOP = 0.0
		Skins.reset_filters()
		col += 1
