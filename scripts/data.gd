class_name BB
extends RefCounted
## Общие константы игры: поле, цвета, фигуры, фрукты, стили, уровни Аркады.
## Порт с index.html (веб-версия) — значения совпадают, чтобы баланс был тот же.

const N := 8
const GAME_NAME := "Block Boom"
## Номер сборки: как version/code в export_presets.cfg и code в site/version.json.
## Сервер сообщает последнюю — если она больше, в меню появляется «Есть обновление».
const BUILD := 29
const VERSION := "1.28"   ## имя версии — то же, что в export_presets.cfg и site/version.json
const DOWNLOAD_URL := "https://kyrbo.com/blockboom/"
const PRIVACY_URL := "https://kyrbo.com/blockboom/privacy"
const COLORS := [
	Color("ff5d5d"), Color("ffa93b"), Color("ffd84d"), Color("4fd67a"),
	Color("36c3ff"), Color("5d7bff"), Color("b45dff"), Color("ff6fc8"),
]
const STONE := Color("5a6396")
const BOMB := Color("b3364a")     ## бомба с таймером в Аркаде
const FRUITS := ["🍓", "🍋", "🍇", "🍊", "🍏", "🍒"]

# Цвета интерфейса
const C_BG1 := Color("1d2757")
const C_BG2 := Color("3a2d78")
const C_BOARD := Color("121a3c")
const C_CELL := Color("222b57")
const C_YELLOW := Color("ffe14d")
const C_GOLD := Color("ffd84d")
const C_INK := Color("1d2757")
const C_PINK := Color("ff8fc8")
const C_HOT := Color("ff6fc8")
const C_BLUE := Color("36c3ff")
const C_GREEN := Color("4fd67a")

## Фигуры: '#' — блок, '.' — пусто
const RAW := [
	"#",
	"##", "#\n#",
	"###", "#\n#\n#",
	"####", "#\n#\n#\n#",
	"#####", "#\n#\n#\n#\n#",
	"##\n##",
	"###\n###", "##\n##\n##",
	"###\n###\n###",
	"##\n#.", "##\n.#", "#.\n##", ".#\n##",
	"###\n#..\n#..", "###\n..#\n..#", "#..\n#..\n###", "..#\n..#\n###",
	"#.\n#.\n##", ".#\n.#\n##", "##\n#.\n#.", "##\n.#\n.#",
	"#..\n###", "..#\n###", "###\n#..", "###\n..#",
	"###\n.#.", ".#.\n###", "#.\n##\n#.", ".#\n##\n.#",
	"##.\n.##", ".##\n##.", "#.\n##\n.#", ".#\n##\n#.",
]

## Стили блоков: [id, название]. Рисуются в skins.gd, порядок как в веб-версии
## (онлайн-соперник присылает номер стиля).
const SKINS := [
	["classic", "Классика"],
	["disco", "Диско-шар ✨"],
	["melon", "Арбузики 🍉"],
	["egg", "Яичница 🍳"],
	["neon", "Неон"],
	["candy", "Карамельки 🍬"],
	["jelly", "Желе"],
	["eyes", "Глазастики 👀"],
	["ice", "Лёд ❄️"],
	["gold", "Золото 👑"],
	["pixel", "Пиксели"],
	["water", "Аквариум 🌊"],
	["donut", "Пончики 🍩"],
	["cookie", "Печеньки 🍪"],
	["wood", "Дерево"],
	["galaxy", "Космос 🌌"],
	["bubble", "Пузыри 🔵"],
	["heart", "Сердечки 💖"],
	["matrix", "Матрица"],
	["pizza", "Пицца 🍕"],
	# Редкие стили из сундука
	["brick", "Кирпичи 🧱", "chest"],
	["plaid", "Шотландка", "chest"],
	["gum", "Жвачка", "chest"],
	["plate", "Броня", "chest"],
	["paper", "Оригами", "chest"],
	# Призовые: за лигу в конце сезона (в сундуках их нет)
	["crystal", "Кристалл 💠", "silver"],
	["chrome", "Хром", "silver"],
	["target", "Мишень 🎯", "silver"],
	["stripes", "Леденец", "silver"],
	["dice", "Кости 🎲", "silver"],
	["frost", "Иней ❄️", "silver"],
	["honey", "Соты 🍯", "gold"],
	["stained", "Витраж", "gold"],
	["star", "Звезда ⭐", "gold"],
	["moon", "Луна 🌙", "gold"],
	["royal", "Королевский 👑", "gold"],
	["circuit", "Микросхема", "platinum"],
	["aurora", "Сияние", "platinum"],
	["flame", "Пламя 🔥", "platinum"],
	["plasma", "Плазма", "platinum"],
	["lava", "Лава 🌋", "diamond"],
	["obsidian", "Обсидиан", "diamond"],
	["rainbow", "Радуга 🌈", "diamond"],
	# Призовые: за место в рейтинге сезона
	["void", "Чёрная дыра", "top3"],
	["champion", "Чемпион 🏆", "top1"],
]
## Первые 20 стилей открываются игрой (3+ линии за ход) и сундуком; дальше — редкие и призовые
const BASE_SKINS := 20
## За что дают призовой стиль: лига (порог рейтинга как в LEAGUES) или место в сезоне
const PRIZE_TIERS := ["silver", "gold", "platinum", "diamond"]
const PRIZE_HINT := {"silver": "🥈 лига Серебро", "gold": "🥇 лига Золото", "platinum": "💠 лига Платина",
	"diamond": "💎 лига Алмаз", "top3": "🏅 топ-3 сезона", "top1": "🏆 1-е место сезона", "chest": "🎁 редкий, из сундука"}


## "" — обычный стиль, "chest" — редкий из сундука, иначе — призовой (лига или место)
static func skin_kind(i: int) -> String:
	return SKINS[i][2] if SKINS[i].size() > 2 else ""


## Номер лиги 0…4 по рейтингу (Бронза…Алмаз)
static func league_index(rating: int) -> int:
	return LEAGUES.find(league(rating))


## Призовой стиль за лигу: случайный ещё не открытый из своей лиги, а если там всё собрано — из лиг ниже
static func prize_for_league(rating: int, got: Array) -> String:
	for tier in range(league_index(rating) - 1, -1, -1):
		var pool := []
		for sk in SKINS:
			if sk.size() > 2 and sk[2] == PRIZE_TIERS[tier] and not got.has(sk[0]):
				pool.append(sk[0])
		if not pool.is_empty():
			return pool[randi() % pool.size()]
	return ""


# ---------- Тема недели: меняется вместе с сезоном (понедельник, UTC) ----------
static func week_theme() -> Array:
	var week := int((Time.get_unix_time_from_system() / 86400.0 + 3.0) / 7.0)
	return WORLDS[week % WORLDS.size()]

## Разобранные фигуры: {cells: Array[Vector2i(r, c)], h, w, base: int (битовая маска в углу поля)}
static var SHAPES: Array = _build_shapes()


static func _build_shapes() -> Array:
	var out := []
	for s in RAW:
		var rows: PackedStringArray = String(s).split("\n")
		var cells: Array[Vector2i] = []
		var w := 0
		var base := 0
		for r in rows.size():
			w = maxi(w, rows[r].length())
			for c in rows[r].length():
				if rows[r][c] == "#":
					cells.append(Vector2i(r, c))
					base |= 1 << (r * N + c)
		out.append({"cells": cells, "h": rows.size(), "w": w, "base": base})
	return out


static func skin_index(id: String) -> int:
	for i in SKINS.size():
		if SKINS[i][0] == id:
			return i
	return 0


# ---------- Аркада: бесконечная карта ----------
## Мир — 10 уровней со своим фоном и набором фруктов. После последнего мира
## карта идёт по кругу, а уровни продолжают усложняться.
## [название, значок, цвет фона снизу, цвет фона сверху, фрукты]
const WORLDS := [
	["Сад", "🌷", Color("1f4a3a"), Color("2b6a45"), ["🍓", "🍏", "🍒"]],
	["Цитрусовая роща", "🍋", Color("5a4a16"), Color("8a6420"), ["🍋", "🍊", "🍏"]],
	["Ягодный лес", "🌲", Color("2a1f4f"), Color("4a2d6e"), ["🍇", "🍓", "🍒"]],
	["Остров", "🏝", Color("0f3d5a"), Color("16707e"), ["🍊", "🍇", "🍋"]],
	["Ледник", "❄️", Color("23406e"), Color("4a78a8"), ["🍏", "🍇", "🍒"]],
	["Вулкан", "🌋", Color("4a1a1a"), Color("8a3220"), ["🍓", "🍊", "🍋"]],
]
const LEVELS_PER_WORLD := 10


static func world_of(n: int) -> int:
	return (n - 1) / LEVELS_PER_WORLD


static func world_def(w: int) -> Array:
	return WORLDS[w % WORLDS.size()]


## Уровень n (с 1, без верхней границы). Всё зависит только от n:
## у всех игроков и при каждой попытке уровень одинаковый.
static func level_def(n: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("blockboom-arcade-%d" % n)
	var w := world_of(n)
	var i := (n - 1) % LEVELS_PER_WORLD        # место в мире: 0…9
	var boss := i == LEVELS_PER_WORLD - 1      # каждый 10-й — «босс»: больше камней и фруктов
	# Сложность растёт быстро в начале и плавно выходит на плато, но не останавливается
	var d := 1.0 - exp(-float(n) / 35.0)
	var loop := w / WORLDS.size()
	var kinds := 1 if n <= 3 else (2 if n <= 12 else 3)
	if boss and n > 3:
		kinds = mini(3, kinds + 1)
	var fruits: Array = world_def(w)[4].duplicate()
	# Порядок фруктов в мире перемешиваем от номера уровня
	for k in range(fruits.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var tmp = fruits[k]
		fruits[k] = fruits[j]
		fruits[j] = tmp
	var goals := []
	var total := 0
	for k in kinds:
		var need := 3 + roundi(8.0 * d) + i / 3 + loop - k * 2 + rng.randi_range(-1, 1)
		if boss:
			need = roundi(need * 1.3)
		need = clampi(need, 3, 30)
		total += need
		goals.append({"f": fruits[k], "need": need, "left": need})
	var stones := 0
	if n >= 3:
		stones = clampi(3 + roundi(15.0 * d) + rng.randi_range(-2, 2) + (4 if boss else 0), 0, 24)
	# Механики мира. Считаются отдельным генератором, чтобы раскладка камней старых уровней не изменилась.
	#   крепкий камень — выдерживает одну очистку: линию с ним нужно убрать дважды
	#   бомба — таймер ходов; убери линию с ней раньше, чем он дойдёт до нуля, иначе уровень проигран
	var mech := RandomNumberGenerator.new()
	mech.seed = hash("blockboom-arcade-mech-%d" % n)
	var kind: int = w % WORLDS.size()
	var hard := 0
	var bombs := 0
	if kind == 2 or loop > 0:
		hard = 2 + mech.randi_range(0, 2)
	if kind == 4:
		hard = 4 + mech.randi_range(0, 3)
	if kind == 5:
		hard = 2 + mech.randi_range(0, 1)
	if kind == 3 or (loop > 0 and kind < 3):
		bombs = 2 if boss else 1
	if kind == 5:
		bombs = 3 if boss else 2
	hard = mini(hard, stones)
	var bomb_timer := maxi(7, (12 if kind != 5 else 10) - loop)
	# Ходов на три звезды: подобрано по прохождениям ИИ (tools/arcade_calib.gd)
	var par := ceili(total * PAR_PER_FRUIT + stones * PAR_PER_STONE + PAR_BASE + hard * 1.0 + bombs * 0.5)
	return {"goals": goals, "stones": stones, "par": par, "world": w, "boss": boss, "seed": rng.randi(),
		"hard": hard, "bombs": bombs, "bomb_timer": bomb_timer}


const PAR_PER_FRUIT := 1.2
const PAR_PER_STONE := 0.0
const PAR_BASE := 5.0


## Звёзды за пройденный уровень по числу ходов
static func level_stars(moves: int, par: int) -> int:
	if moves <= par:
		return 3
	if moves <= ceili(par * 1.5):
		return 2
	return 1


## Ключей в награду за сезон — по лиге на его конец (как на сервере, SEASON_KEYS)
static func season_keys(rating: int) -> int:
	for row in [[1350, 6], [1260, 4], [1180, 3], [1100, 2]]:
		if rating >= row[0]:
			return row[1]
	return 1


static func color_hex(c: Color) -> String:
	return "#" + c.to_html(false)


static func is_color_str(v) -> bool:
	if typeof(v) != TYPE_STRING:
		return false
	var s: String = v
	return s.length() == 7 and s[0] == "#" and s.substr(1).is_valid_hex_number()


# ---------- Лиги онлайн-рейтинга ----------
## [порог рейтинга, название, значок, цвет]
const LEAGUES := [
	[0, "Бронза", "🥉", Color("d9935a")],
	[1100, "Серебро", "🥈", Color("cfd8e8")],
	[1180, "Золото", "🥇", Color("ffd84d")],
	[1260, "Платина", "💠", Color("6fe0e0")],
	[1350, "Алмаз", "💎", Color("9fb4ff")],
]
## Пороги под рейтинг ±10 за бой и недельный сброс: Серебро — 10 побед сверх поражений,
## Золото — 18, Платина — 26, Алмаз — 35. Те же числа — на сервере (SEASON_KEYS).


# ---------- Профиль игрока: аватар, рамка, звание — всё открывается уровнем ----------
## [значок, с какого уровня доступен]
const AVATARS := [["🙂", 1], ["😎", 1], ["🐱", 1], ["🐶", 1], ["🐼", 1], ["🐸", 1],
	["🦊", 3], ["🦁", 5], ["🐲", 10], ["🤖", 15], ["👑", 20], ["🦄", 25], ["🔥", 30]]
## [id, название, с какого уровня доступна]
const FRAMES := [["none", "Без рамки", 1], ["bronze", "Бронзовая", 5], ["silver", "Серебряная", 10],
	["gold", "Золотая", 20], ["rainbow", "Радужная", 30]]
## [с какого уровня, звание]
const TITLES := [[1, "Новичок"], [5, "Игрок"], [10, "Мастер"], [20, "Эксперт"], [30, "Легенда"]]
## На этих уровнях дают новый стиль блоков (случайный из обычных, ещё не открытых) —
## чтобы у новичка быстро появилось несколько стилей, между которыми меняются блоки
const LEVEL_SKINS := [2, 3, 5, 7, 9, 11, 14, 17]
## На этих уровнях кроме обычного ключа дают целый сундук
const LEVEL_CHESTS := [4, 8, 12, 16, 20, 25, 30, 40, 50]


static func title_for(level: int) -> String:
	var t: String = TITLES[0][1]
	for row in TITLES:
		if level >= row[0]:
			t = row[1]
	return t


## Что откроется на уровне lvl: список строк для ленты наград (пусто — только обычный ключ)
static func level_rewards(lvl: int) -> Array:
	var out := []
	for row in TITLES:
		if row[0] == lvl and lvl > 1:
			out.append(["🎖", "звание «%s»", row[1]])
	for f in FRAMES:
		if f[2] == lvl and lvl > 1:
			out.append(["🖼", "рамка «%s»", f[1]])
	for a in AVATARS:
		if a[1] == lvl and lvl > 1:
			out.append([a[0], "аватар %s", a[0]])
	if LEVEL_SKINS.has(lvl):
		out.append(["🎨", "стиль блоков", ""])
	if LEVEL_CHESTS.has(lvl):
		out.append(["🎁", "сундук", ""])
	return out


static func league(rating: int) -> Array:
	var out: Array = LEAGUES[0]
	for l in LEAGUES:
		if rating >= l[0]:
			out = l
	return out


## «🥈 Серебро · 1180»
static func league_text(rating: int) -> String:
	var l := league(rating)
	return "%s %s · %d" % [l[2], I18N.t(l[1]), rating]


## День по UTC, как у сервера: «2026-11-27»
static func today(shift_sec := 0) -> String:
	return Time.get_date_string_from_unix_time(int(Time.get_unix_time_from_system()) + shift_sec)


# ---------- Эффекты очистки линий ----------
## [id, название, значок] — открываются в сундуке заданий
const EFFECTS := [
	["confetti", "Конфетти", "🎊"],
	["sparks", "Искры", "✨"],
	["stars", "Звёзды", "⭐"],
	["hearts", "Сердечки", "💖"],
	["bubbles", "Пузыри", "🔵"],
	["rings", "Волны", "🌀"],
	["leaves", "Листья", "🍃"],
	["snow", "Снежинки", "❄️"],
	["coins", "Монетки", "💰"],
]


# ---------- Фоны ----------
## [id, название, цвет сверху-слева, цвет снизу-справа]
const THEMES := [
	["night", "Сумерки", Color("1d2757"), Color("3a2d78")],
	["ocean", "Океан", Color("0b3550"), Color("16707e")],
	["sunset", "Закат", Color("4a1f4f"), Color("b04a3c")],
	["forest", "Лес", Color("0f3328"), Color("2c6236")],
	["space", "Космос", Color("07071c"), Color("281450")],
	["candy", "Карамель", Color("5c2463"), Color("c2557f")],
	["mint", "Мята", Color("0c3b3a"), Color("2aa38a")],
	["storm", "Гроза", Color("141a26"), Color("3f5873")],
	# редкие
	["aurora", "Сияние", Color("07162e"), Color("3a2a8c"), true],
	["ember", "Угли", Color("2a0a08"), Color("b5451b"), true],
	["royal", "Королевский", Color("1f0f3d"), Color("7b2fb0"), true],
]

# ---------- Фон игрового поля (награды из сундука) ----------
## [id, название, цвет поля, цвет пустой клетки, редкий]
const BOARDS := [
	["navy", "Классика", Color("131a3d"), Color("1d2757")],
	["graphite", "Графит", Color("17181c"), Color("26282f")],
	["plum", "Слива", Color("2a1238"), Color("3d1d52")],
	["teal", "Лагуна", Color("0b2c33"), Color("12424b")],
	["wine", "Вишня", Color("33101a"), Color("4a1a28"), true],
	["gold", "Золото", Color("3a2a08"), Color("57400f"), true],
]


static func board_def(id: String) -> Array:
	for b in BOARDS:
		if b[0] == id:
			return b
	return BOARDS[0]


static func theme_def(id: String) -> Array:
	for t in THEMES:
		if t[0] == id:
			return t
	return THEMES[0]


static func effect_index(id: String) -> int:
	for i in EFFECTS.size():
		if EFFECTS[i][0] == id:
			return i
	return 0
