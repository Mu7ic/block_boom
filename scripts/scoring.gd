class_name Scoring
extends RefCounted
## Очки «Классики», вызова дня и боёв — одна формула для игрока, бота и симуляции.
##   фигура:      1 за каждую поставленную клетку
##   линии:       5 за каждую убранную клетку, умноженные на серию:
##                ряд из 8 клеток — 40, при серии ×23 — 23 · (8 · 5) = 920
##   серия:       каждая очищенная линия прибавляет к серии единицу (три линии разом — сразу +3);
##                серия не рвётся, пока между очищениями не больше COMBO_GRACE ходов без линий
##   чистое поле: убранная клетка стоит 10 вместо 5, и серия сразу растёт на PERFECT_COMBO

const PER_CELL := 1
const PER_CLEARED := 5           ## очков за убранную клетку (умножается на серию)
const PER_CLEARED_PERFECT := 10  ## то же, если ход очистил поле целиком
const PERFECT_COMBO := 5    ## на сколько вырастает серия за полностью очищенное поле
const COMBO_GRACE := 3      ## сколько ходов подряд без линий можно сделать, не потеряв серию
const PER_LINE := 100       ## прежняя формула — осталась только для сравнения в tools/classic_sim.gd

var score := 0
var combo := 0              ## текущая серия очищений
var miss := 0               ## ходов подряд без линий
var max_combo := 0


## Очки за ход; возвращает {gained, bonus, combo, kept}
## cells — клеток в поставленной фигуре, n — убрано линий, cleared — убрано клеток
func add(cells: int, n: int, perfect: bool, cleared := 0) -> Dictionary:
	var gained := cells * PER_CELL
	var bonus := 0
	if n > 0:
		combo += n          # две линии за ход — серия растёт на два, три — на три
		if perfect:
			combo += PERFECT_COMBO
		miss = 0
		max_combo = maxi(max_combo, combo)
		bonus = cleared * (PER_CLEARED_PERFECT if perfect else PER_CLEARED) * combo
		gained += bonus
	else:
		miss += 1
		if miss >= COMBO_GRACE:
			combo = 0
	score += gained
	return {"gained": gained, "bonus": bonus, "combo": combo}


## Сколько ходов осталось, чтобы продлить серию (0 — серии нет)
func moves_left() -> int:
	return COMBO_GRACE - miss if combo > 0 else 0


static func line_points(n: int) -> int:
	return PER_LINE * n * (n + 1) / 2
