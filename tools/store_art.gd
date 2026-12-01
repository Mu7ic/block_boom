extends Node
## Графика для страницы в Google Play: значок 512×512 и картинка для описания 1024×500.
## Запуск:  Godot --path . res://tools/store_art.tscn      → файлы в папке store/
## Значок — тот же рисунок, что у приложения (design/icons/v4.svg).

const OUT := "res://store/"
const TOP := [["B", "ff5d6c"], ["L", "ffa94d"], ["O", "ffd84d"], ["C", "4fd08a"], ["K", "3cc8ff"]]
const BOTTOM := [["B", "ff8fd1"], ["O", "b57cff"], ["O", "3cc8ff"], ["M", "ffd84d"]]

var font: SystemFont
var art: ImageTexture


func _svg(path: String, px: int) -> Image:
	var im := Image.new()
	im.load_svg_from_buffer(FileAccess.get_file_as_bytes(path), px / 512.0)
	im.convert(Image.FORMAT_RGBA8)
	return im


func _ready() -> void:
	var icon := _svg("res://design/icons/v4.svg", 512)
	icon.convert(Image.FORMAT_RGB8)          # без прозрачности: Google сам скругляет углы
	icon.save_png(OUT + "icon_512.png")

	font = SystemFont.new()
	font.font_names = PackedStringArray(["Segoe UI Black", "Arial Black", "Segoe UI", "sans-serif"])
	font.font_weight = 900
	art = ImageTexture.create_from_image(_svg("res://design/icons/v4_fg.svg", 470))

	var vp := SubViewport.new()
	vp.size = Vector2i(1024, 500)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var c := Control.new()
	c.size = Vector2(1024, 500)
	c.draw.connect(func(): _paint(c))
	vp.add_child(c)
	add_child(vp)
	for k in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.save_png(OUT + "feature_1024x500.png")
	print("store art done")
	get_tree().quit()


func _tile(c: Control, r: Rect2, col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(r.size.x * 0.2))
	c.draw_style_box(sb, r)


func _word(c: Control, letters: Array, x: float, y: float, px: int) -> void:
	for l in letters:
		var w := font.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		c.draw_string(font, Vector2(x, y + 7), l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(0, 0, 0, 0.3))
		c.draw_string(font, Vector2(x, y), l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(l[1]))
		x += w + 4


func _paint(c: Control) -> void:
	var a := Color("1d2757")
	var b := Color("3b2a7a")
	c.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(1024, 0), Vector2(1024, 500), Vector2(0, 500)]),
		PackedColorArray([a, a.lerp(b, 0.5), b, a.lerp(b, 0.5)]))
	# Бледные блоки на фоне — постоянный рисунок (свой генератор чисел)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pal := ["ff5d6c", "ffa94d", "ffd84d", "4fd08a", "3cc8ff", "b57cff", "ff8fd1"]
	for k in 26:
		var s := rng.randf_range(34, 84)
		var p := Vector2(rng.randf_range(-20, 1000), rng.randf_range(-20, 480))
		var col := Color(pal[k % pal.size()])
		col.a = 0.09
		_tile(c, Rect2(p, Vector2(s, s)), col)
	c.draw_texture(art, Vector2(782 - 235, 250 - 235))
	_word(c, TOP, 62, 232, 128)
	_word(c, BOTTOM, 62, 372, 128)
