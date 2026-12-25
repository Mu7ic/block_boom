extends Node
## Симуляция партий: ИИ-игроки разного уровня играют «Классику» (генератор фигур из игры)
## и вызов дня (случайные фигуры). Считаем ходы до проигрыша и очки по формуле игры (Scoring).
## По этим числам подбираются цели заданий и потолок результата вызова дня на сервере.
## Запуск:  Godot --headless --path . res://tools/classic_sim.tscn -- [games=40] [mode=classic|daily]
## mode=daily — только вызов дня: он считается быстро, можно взять games=1000.

const MAX_MOVES := 800


func _ready() -> void:
	var games := 40
	var modes := ["classic", "daily"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("games="):
			games = int(a.substr(6))
		if a.begins_with("mode="):
			modes = [a.substr(5)]
	for mode in modes:
		print("=== ", mode, " ===")
		for player in ["weak", "mid", "strong"]:
			var mv := []
			var sc := []
			var prev := []
			var max_combo := 0
			for g in games:
				seed(1000 + g)
				var r := play(player, mode)
				mv.append(r.moves)
				sc.append(r.score)
				prev.append(r.prev)
				max_combo = maxi(max_combo, r.max_combo)
			mv.sort()
			sc.sort()
			prev.sort()
			print("%-6s ходов: медиана %4d (90%% %4d) | очки: 10%% %8d, медиана %8d, 90%% %9d, макс %9d | по прежнему комбо: медиана %8d, макс %9d | макс. комбо %d" % [
				player, mv[games / 2], mv[games * 9 / 10], sc[games / 10], sc[games / 2], sc[games * 9 / 10], sc[games - 1],
				prev[games / 2], prev[games - 1], max_combo])
	get_tree().quit()


## Ход игрока: weak — случайный из 6 лучших мест, mid — из 2 лучших, strong — лучший
func choose(b: int, piece: Dictionary, player: String) -> Dictionary:
	if player == "strong":
		return BBAI.best_move(b, piece)
	var all := []
	BBAI.best_move(b, piece, all)
	if all.is_empty():
		return {}
	all.sort_custom(func(x, y): return x.score > y.score)
	var k := 6 if player == "weak" else 2
	return all[randi() % mini(k, all.size())]


func play(player: String, mode: String) -> Dictionary:
	var b := 0
	var gen := {"since": 0}
	var st := Scoring.new()
	# Прежнее правило (комбо +1 за ход с линиями) — для сравнения
	var prev := 0
	var pc := 0
	var pm := 0
	var moves := 0
	while moves < MAX_MOVES:
		var ids: Array = BBAI.smart_set(b, gen) if mode == "classic" else []
		var set := []
		if ids.is_empty():
			for t in 30:
				set = [randi() % BB.SHAPES.size(), randi() % BB.SHAPES.size(), randi() % BB.SHAPES.size()]
				if mode == "daily" or set.any(func(s): return BBAI.fits_anywhere(b, BB.SHAPES[s])):
					break
		else:
			set = ids
		# Игрок ставит по одной: каждый раз выбирает фигуру, для которой ход лучше
		var left := set.duplicate()
		while not left.is_empty():
			var best := {}
			var bi := -1
			for k in left.size():
				var m := choose(b, BB.SHAPES[left[k]], player)
				if not m.is_empty() and (best.is_empty() or m.score > best.score):
					best = m
					bi = k
			if bi < 0:
				return {"moves": moves, "score": st.score, "prev": prev, "max_combo": st.max_combo}
			var cells: int = BB.SHAPES[left[bi]].cells.size()
			var n := int(best.lines)
			left.remove_at(bi)
			var cleared: int = BBAI.popcount(b) + cells - BBAI.popcount(best.board)
			b = best.board
			moves += 1
			st.add(cells, n, n > 0 and b == 0, cleared)
			prev += cells * Scoring.PER_CELL
			if n > 0:
				pc += 1
				pm = 0
				prev += Scoring.line_points(n) * pc + (3000 if b == 0 else 0)
			else:
				pm += 1
				if pm >= Scoring.COMBO_GRACE:
					pc = 0
			if n >= 3:
				gen.since = 0
	return {"moves": moves, "score": st.score, "prev": prev, "max_combo": st.max_combo}
