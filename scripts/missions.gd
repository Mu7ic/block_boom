extends Node
## Autoload "Missions": три задания на день, ключи за выполнение и сундук с наградой.
## Игра сообщает о событиях: Missions.add("lines", 2), Missions.reach("combo", 4).
## За каждое выполненное задание — 🔑; три ключа открывают сундук с новым стилем или эффектом.

signal done(text: String)

const KEYS_PER_CHEST := 3

## id: [текст с %d, варианты цели]
const POOL := {
	"lines": ["Очисти %d линий", [20, 30, 45]],
	"triple": ["Снеси 3+ линии за ход: %d раз", [1, 2]],
	"combo": ["Сделай комбо ×%d", [8, 12, 18]],
	"score": ["Набери %d очков за одну игру", [100000, 200000, 400000]],
	"perfect": ["Очисти поле целиком", [1]],
	"win": ["Победи бота или соперника: %d раз", [1, 2]],
	"arcade": ["Пройди уровни Аркады: %d", [1, 2]],
	"pieces": ["Поставь %d фигур", [50, 80, 120]],
	"fruit": ["Собери %d фруктов в Аркаде", [10, 20]],
	"daily": ["Сыграй вызов дня", [1]],
}
## Задания, где важен лучший результат, а не сумма
const MAX_KIND := ["combo", "score"]


func _ready() -> void:
	ensure_today()


## Новый день — новые задания (по местной дате; у каждого игрока свой набор)
func ensure_today() -> void:
	var day := Time.get_date_string_from_system()
	var cur: Dictionary = Save.get_v("missions", {})
	if cur.get("day", "") == day:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(day + Save.player_id)
	var ids := POOL.keys()
	var list := []
	while list.size() < 3:
		var id: String = ids[rng.randi() % ids.size()]
		if list.any(func(m): return m.id == id):
			continue
		var opts: Array = POOL[id][1]
		list.append({"id": id, "target": opts[rng.randi() % opts.size()], "prog": 0, "done": false})
	Save.set_v("missions", {"day": day, "list": list})


func list() -> Array:
	ensure_today()
	return Save.get_v("missions", {}).get("list", [])


func text(m: Dictionary) -> String:
	var t: String = tr(POOL[m.id][0])
	return t % m.target if t.contains("%d") else t


func done_count() -> int:
	return list().filter(func(m): return m.done).size()


var keys: int:
	get: return Save.get_v("keys", 0)
	set(v): Save.set_v("keys", v)


func chest_ready() -> bool:
	return keys >= KEYS_PER_CHEST


## Сумма: линии, фигуры, победы…
func add(id: String, amount := 1) -> void:
	_update(id, func(m): m.prog += amount)


## Лучший результат: комбо, очки за игру
func reach(id: String, value: int) -> void:
	_update(id, func(m): m.prog = maxi(m.prog, value))


func _update(id: String, change: Callable) -> void:
	ensure_today()
	var cur: Dictionary = Save.get_v("missions", {})
	var changed := false
	for m in cur.list:
		if m.id != id or m.done:
			continue
		change.call(m)
		changed = true
		if m.prog >= m.target:
			m.prog = m.target
			m.done = true
			keys += 1
			done.emit(text(m))
	if changed:
		Save.set_v("missions", cur)


## Сундук: случайная закрытая награда — стиль блоков, эффект очистки, фон или фон поля.
## Часть наград редкие; редкая выпадает с шансом RARE_CHANCE и гарантированно не позже,
## чем на RARE_PITY-й сундук подряд без редкой. Призовых стилей (за лигу и место) в сундуке нет.
## Возвращает {kind, id, name, rare}; kind == "" — всё уже собрано.
const RARE_CHANCE := 0.15
const RARE_PITY := 12


func chest_pool() -> Array:
	var pool := []
	var got := Save.got()
	for i in BB.SKINS.size():
		var kind := BB.skin_kind(i)
		if (kind == "" or kind == "chest") and not got.has(BB.SKINS[i][0]):
			pool.append({"kind": "skin", "id": BB.SKINS[i][0], "name": BB.SKINS[i][1], "rare": kind == "chest"})
	var eff := Save.effects_got()
	for e in BB.EFFECTS:
		if not eff.has(e[0]):
			pool.append({"kind": "effect", "id": e[0], "name": e[1], "rare": false})
	var th := Save.themes_got()
	for e in BB.THEMES:
		if not th.has(e[0]):
			pool.append({"kind": "theme", "id": e[0], "name": e[1], "rare": e.size() > 4})
	var bd := Save.boards_got()
	for e in BB.BOARDS:
		if not bd.has(e[0]):
			pool.append({"kind": "board", "id": e[0], "name": e[1], "rare": e.size() > 4})
	return pool


## Сколько сундуков осталось до гарантированной редкой награды
func rare_in() -> int:
	return maxi(1, RARE_PITY - int(Save.get_v("chest_dry", 0)))


func open_chest() -> Dictionary:
	if not chest_ready():
		return {}
	keys -= KEYS_PER_CHEST
	var pool := chest_pool()
	if pool.is_empty():
		return {"kind": "", "id": "", "name": "", "rare": false}
	var rares := pool.filter(func(x): return x.rare)
	var commons := pool.filter(func(x): return not x.rare)
	var dry := int(Save.get_v("chest_dry", 0))
	var want_rare := dry + 1 >= RARE_PITY or randf() < RARE_CHANCE
	var from: Array = rares if (want_rare and not rares.is_empty()) or commons.is_empty() else commons
	var r: Dictionary = from[randi() % from.size()]
	Save.set_v("chest_dry", 0 if r.rare else dry + 1)
	match r.kind:
		"skin":
			Save.add_skin(r.id)
		"effect":
			Save.add_effect(r.id)
		"theme":
			Save.add_theme(r.id)
		"board":
			Save.add_board(r.id)
	return r


# ---------- Награда за вход: 7 дней по кругу ----------
## Ключей за каждый день; на седьмой — целый сундук
const LOGIN_REWARDS := [1, 1, 2, 1, 2, 2, 3]


## {n: номер дня 0…6, который сейчас можно забрать, can: не забрана ли награда сегодня}
func login_state() -> Dictionary:
	var st: Dictionary = Save.get_v("login", {})
	return {"n": int(st.get("n", 0)) % LOGIN_REWARDS.size(), "can": st.get("last", "") != Time.get_date_string_from_system()}


## Забрать награду дня; возвращает число ключей (0 — уже забрана)
func claim_login() -> int:
	var st := login_state()
	if not st.can:
		return 0
	var k: int = LOGIN_REWARDS[st.n]
	keys += k
	Save.set_v("login", {"last": Time.get_date_string_from_system(), "n": int(Save.get_v("login", {}).get("n", 0)) + 1})
	return k


# ---------- Уровень игрока ----------
signal level_up(level: int)

const XP_PIECE := 1      ## опыт за поставленную фигуру
const XP_LINE := 5       ## за каждую очищенную линию
const XP_WIN := 40       ## за победу в бою или пройденный уровень Аркады


static func xp_need(level: int) -> int:
	return 100 + (level - 1) * 60


## {level, cur, need}: уровень, опыт внутри него и сколько нужно до следующего
func level_info() -> Dictionary:
	var rest: int = Save.get_v("xp", 0)
	var lvl := 1
	while rest >= xp_need(lvl):
		rest -= xp_need(lvl)
		lvl += 1
	return {"level": lvl, "cur": rest, "need": xp_need(lvl)}


## Опыт; за каждый новый уровень — ключ, на уровнях из BB.LEVEL_CHESTS — ещё и целый сундук
func add_xp(n: int) -> void:
	var before: int = level_info().level
	Save.set_v("xp", int(Save.get_v("xp", 0)) + n)
	var after: int = level_info().level
	if after > before:
		keys += after - before
		sync_level_rewards()
		level_up.emit(after)


## Выдать сундуки за уровни, которые ещё не отмечены (в том числе набранные до появления наград).
## Возвращает число выданных сундуков.
var last_skins: Array = []     ## названия стилей, выданных последним вызовом sync_level_rewards


func sync_level_rewards() -> int:
	last_skins = []
	var lvl: int = level_info().level
	var claimed := int(Save.get_v("lvl_claimed", 1))
	if lvl <= claimed:
		return 0
	var chests := 0
	for l in range(claimed + 1, lvl + 1):
		if BB.LEVEL_CHESTS.has(l):
			chests += 1
		if BB.LEVEL_SKINS.has(l):
			# Стиль за уровень: случайный из обычных, ещё не открытых
			var got := Save.got()
			var pool := []
			for i in BB.BASE_SKINS:
				if not got.has(BB.SKINS[i][0]):
					pool.append(i)
			if not pool.is_empty():
				var pick: int = pool[randi() % pool.size()]
				Save.add_skin(BB.SKINS[pick][0])
				last_skins.append(BB.SKINS[pick][1])
	Save.set_v("lvl_claimed", lvl)
	keys += chests * KEYS_PER_CHEST
	return chests


## Данные профиля для соперника и таблицы: номер аватара, рамка, уровень
func av_info() -> Dictionary:
	return {"a": Save.avatar, "f": Save.frame, "l": level_info().level}
