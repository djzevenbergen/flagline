class_name LevelGenerator
extends RefCounted
## Builds a mirrored CTF level from a seed and a style. The left half is
## generated and the right half is its mirror image, so both teams get the
## same map. Every map is checked with NavGraph (each spawn can reach the
## enemy flag and get back) and rebuilt with a new sub-seed if not.
##
## A style (Dictionary, all keys optional) shapes the map; see DEFAULT_STYLE.
## Random maps pick a random style from the seed. Preset maps (MapPresets)
## use hand-picked styles and are saved as JSON so they never change.
##
## Reachability rules the generator keeps (tuned to Player's jump):
## - floor steps change by at most `floor_step` tiles, pillars are at most 3 tall;
## - tall walls ("towers") get step ledges on both sides every 4 tiles;
## - platform layers are 4 tiles apart, inside the ~6 tile max jump;
## - hanging walls leave at least 7 clear tiles above the floor;
## - raised flags sit on ledges 4 tiles up, with a step every 4 tiles;
## - tunnels are 3 tiles tall; shafts out of under-tunnels are 4 tiles deep.

const WIDTH := 120
const HEIGHT := 36
const BASE_WIDTH := 11
const BASE_FLOOR := 3
const SPAWN_XS := [2, 7, 9]

const DEFAULT_STYLE := {
	"floor_step": 2,          # max floor height change between segments
	"floor_max": 8,           # highest floor (tiles)
	"pillars": [2, 4],        # short pillars on the floor (min, max count)
	"hanging": [1, 3],        # walls hanging from the ceiling
	"towers": [0, 1],         # tall walls from the floor, with step ledges
	"tower_height": [6, 9],
	"water": [0, 1],          # pools
	"water_width": [3, 6],
	"water_deep": 0.5,        # chance a pool is a 2-deep pit (else a surface puddle)
	"flag_height": 0,         # 0 floor, 1 ledge (+4), 2 high ledge (+8); -1 random
	"flag_x": 4,              # tiles from the outer wall; -1 random (3..9)
	"platform_len": [3, 8],
	"platform_gap": [3, 7],
	"layer_step": 4,          # rows between platform layers
	"thick_chance": 0.2,
	"tunnels_under": 0,       # corridors under a raised stretch of floor, with shafts at the ends
	"tunnel_water": 0.0,      # chance an under-tunnel is flooded ankle-deep
	"tunnels_through": 0,     # big walls with a corridor through the bottom (and ledges over)
	"tunnels_over": 0,        # covered passages high up (may join across the center line)
}


## Same seed and style always give the same map.
static func generate(seed_value: int, style: Dictionary = {}) -> LevelData:
	var st := DEFAULT_STYLE.duplicate()
	if style.is_empty():
		st.merge(random_style(seed_value), true)
	else:
		st.merge(style, true)
	var d: LevelData
	for attempt in 40:
		d = _build(seed_value, hash([seed_value, attempt]), st)
		if is_playable(d):
			return d
	push_warning("LevelGenerator: no playable layout for seed %d" % seed_value)
	return d


## Random maps get a random mix of the newer features.
static func random_style(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["style", seed_value])
	return {
		"towers": [0, rng.randi_range(0, 2)],
		"water": [0, rng.randi_range(0, 2)],
		"flag_height": rng.randi_range(0, 2) if rng.randf() < 0.5 else 0,
		"flag_x": rng.randi_range(3, 9),
		"floor_step": rng.randi_range(1, 3),
		"tunnels_under": 1 if rng.randf() < 0.35 else 0,
		"tunnels_through": 1 if rng.randf() < 0.3 else 0,
		"tunnels_over": 1 if rng.randf() < 0.35 else 0,
		"tunnel_water": 0.3,
	}


## Each team can get from spawn to the enemy flag and back.
static func is_playable(d: LevelData) -> bool:
	var nav := NavGraph.new(d)
	for t in 2:
		for spawn: Vector2i in d.spawn_cells[t]:
			var enemy_flag := d.flag_cells[1 - t]
			if not nav.reachable(spawn, enemy_flag) or not nav.reachable(enemy_flag, spawn):
				return false
	return true


static func _range(rng: RandomNumberGenerator, r: Variant) -> int:
	if r is Array:
		return rng.randi_range(int(r[0]), int(r[1]))
	return int(r)


static func _build(seed_value: int, sub_seed: int, st: Dictionary) -> LevelData:
	var rng := RandomNumberGenerator.new()
	rng.seed = sub_seed
	var d := LevelData.new(WIDTH, HEIGHT)
	d.seed_value = seed_value
	d.base_width = BASE_WIDTH
	var half := WIDTH / 2

	var heights := _floor_profile(rng, half, st)
	_towers.clear()
	var unders := _raise_for_tunnels(rng, heights, half, st)
	for x in half:
		for y in range(HEIGHT - heights[x], HEIGHT):
			d.set_solid(x, y, true)
	for y in HEIGHT:
		d.set_solid(0, y, true)
	for x in half:
		d.set_solid(x, 0, true)

	var base_y := HEIGHT - BASE_FLOOR - 1
	_carve_under_tunnels(rng, d, heights, unders, st)
	var flag := _place_flag(rng, d, st, base_y)
	# Keep the climb to a raised flag open: no platforms around the flag ledge.
	if flag.y < base_y:
		_towers.append(Rect2i(0, flag.y - 4, flag.x + 9, base_y - flag.y + 5))
	_place_through_tunnels(rng, d, heights, half, st)
	_place_towers(rng, d, heights, half, st)
	_place_over_tunnels(rng, d, half, st)
	_place_pillars(rng, d, heights, half, st)
	_place_hanging_walls(rng, d, heights, half, st)
	_place_water(rng, d, heights, half, st)
	_place_platforms(rng, d, half, st)
	_fill_slots(d, half)
	_mirror(d, half)

	d.flag_cells = [flag, Vector2i(WIDTH - 1 - flag.x, flag.y)]
	var left: Array[Vector2i] = []
	var right: Array[Vector2i] = []
	for sx: int in SPAWN_XS:
		left.append(Vector2i(sx, base_y))
		right.append(Vector2i(WIDTH - 1 - sx, base_y))
	d.spawn_cells = [left, right]
	return d


static func _floor_profile(rng: RandomNumberGenerator, half: int, st: Dictionary) -> PackedInt32Array:
	var heights := PackedInt32Array()
	heights.resize(half)
	var h := BASE_FLOOR
	var x := 0
	var step := int(st["floor_step"])
	while x < half:
		var seg := rng.randi_range(4, 9)
		if x < BASE_WIDTH:
			seg = BASE_WIDTH - x
			h = BASE_FLOOR
		else:
			h = clampi(h + rng.randi_range(-step, step), 2, int(st["floor_max"]))
		for i in seg:
			if x >= half:
				break
			heights[x] = h
			x += 1
	# Flatten the run-up to the center line so the crossing is readable.
	var center_h := heights[half - 7]
	for i in range(half - 6, half):
		heights[i] = center_h
	return heights


static func _floor_top(heights: PackedInt32Array, x: int) -> int:
	return HEIGHT - heights[x]


## The flag sits on the base floor, or on a ledge 4 or 8 tiles up (with a
## step ledge in between), at a chosen distance from the outer wall.
static func _place_flag(rng: RandomNumberGenerator, d: LevelData, st: Dictionary, base_y: int) -> Vector2i:
	var fx := int(st["flag_x"])
	if fx < 0:
		fx = rng.randi_range(3, 9)
	var fh := int(st["flag_height"])
	if fh < 0:
		fh = rng.randi_range(0, 2)
	if fh == 0:
		return Vector2i(fx, base_y)
	# Top ledge under the flag.
	var top_y := base_y - 4 * fh + 1
	for x in range(maxi(fx - 2, 1), fx + 3):
		d.set_solid(x, top_y, true)
	if fh == 2:
		# Step ledge halfway up, kept over the flat base floor (toward the
		# middle if it fits, else toward the wall).
		var sx := fx + 3 if fx + 6 < BASE_WIDTH else fx - 6
		for x in range(maxi(sx, 1), sx + 4):
			d.set_solid(x, base_y - 3, true)
	return Vector2i(fx, top_y - 1)


## Tall walls from the floor with step ledges on both sides.
static func _place_towers(rng: RandomNumberGenerator, d: LevelData, heights: PackedInt32Array, half: int, st: Dictionary) -> void:
	for n in _range(rng, st["towers"]):
		var w := rng.randi_range(1, 2)
		var tall := _range(rng, st["tower_height"])
		var spots := _wall_spots(d, heights, half, w, tall)
		if spots.is_empty():
			break
		var x: int = spots[rng.randi() % spots.size()]
		_build_tower(d, x, w, _floor_top(heights, x), tall)


## Every x where a wall `w` wide and `tall` high fits: the wall's base is
## flat, the ground under the first ledges is level or one tile lower, the
## ground further out (under the outer ledges) is no higher, the space is
## empty, and it's clear of other features.
static func _wall_spots(d: LevelData, heights: PackedInt32Array, half: int, w: int, tall: int) -> Array:
	var spots := []
	for x in range(BASE_WIDTH + 7, half - w - 7):
		if _near_tower(x - 7, x + w + 7):
			continue
		var h := heights[x]
		var ok := true
		for xx in range(x - 7, x + w + 7):
			var inside := xx >= x and xx < x + w
			var near := xx >= x - 3 and xx < x + w + 3   # under the first (wall-hugging) ledges
			if (inside and heights[xx] != h) or heights[xx] > h or (near and heights[xx] < h - 1):
				ok = false
				break
		var floor_top := _floor_top(heights, x)
		if ok and floor_top - tall >= 6 \
				and _area_clear(d, x - 7, floor_top - tall - 2, x + w + 6, floor_top - 1):
			spots.append(x)
	return spots


## A wall `w` wide and `tall` high standing on floor_top, with step ledges
## every 4 tiles up both faces, zigzagging (one against the wall, the next 3
## tiles out) so the ledge above never blocks the jump.
static func _build_tower(d: LevelData, x: int, w: int, floor_top: int, tall: int) -> void:
	for i in w:
		for k in tall:
			d.set_solid(x + i, floor_top - 1 - k, true)
	var up := 4
	var out := false
	while up < tall + 1:
		var ly := floor_top - up
		var off := 3 if out else 0
		for k in 3:
			d.set_solid(x - 1 - k - off, ly, true)
			d.set_solid(x + w + k + off, ly, true)
		up += 4
		out = not out
	_towers.append(Rect2i(x - 7, 0, w + 14, HEIGHT))


## Pick stretches for under-tunnels and set the floor there to TUNNEL_FLOOR
## tiles high (ramping the neighbours so every step stays climbable).
const TUNNEL_FLOOR := 6


static func _raise_for_tunnels(rng: RandomNumberGenerator, heights: PackedInt32Array, half: int, st: Dictionary) -> Array:
	var out := []
	var want := _range(rng, st["tunnels_under"])
	for attempt in want * 10:
		if out.size() >= want:
			break
		var length := rng.randi_range(10, 16)
		var x0 := rng.randi_range(BASE_WIDTH + 4, half - 10 - length)
		if x0 < BASE_WIDTH + 4:
			continue
		var x1 := x0 + length - 1
		if _near_tower(x0 - 4, x1 + 4):
			continue
		for x in range(x0, x1 + 1):
			heights[x] = TUNNEL_FLOOR
		# Ramp outwards so neighbouring steps are at most 2 tiles.
		for x in range(x0 - 1, BASE_WIDTH - 1, -1):
			heights[x] = clampi(heights[x], heights[x + 1] - 2, heights[x + 1] + 2)
		for x in range(x1 + 1, half):
			heights[x] = clampi(heights[x], heights[x - 1] - 2, heights[x - 1] + 2)
		# Keep towers, pillars and water off it (platforms above are fine).
		_towers.append(Rect2i(x0 - 2, HEIGHT - TUNNEL_FLOOR - 4, length + 4, TUNNEL_FLOOR + 4))
		out.append(Vector2i(x0, x1))
	return out


## Hollow out the under-tunnels: a 3-tall corridor with a 1-tile roof and a
## 2-wide shaft down from the surface at each end.
static func _carve_under_tunnels(rng: RandomNumberGenerator, d: LevelData, heights: PackedInt32Array, unders: Array, st: Dictionary) -> void:
	for span: Vector2i in unders:
		var top := HEIGHT - TUNNEL_FLOOR          # surface row (the roof)
		var flooded := rng.randf() < float(st["tunnel_water"])
		for x in range(span.x, span.y + 1):
			for y in range(top + 1, top + 4):
				d.set_tile(x, y, LevelData.EMPTY)
			if flooded:
				d.set_tile(x, top + 3, LevelData.WATER)
		for x in [span.x, span.x + 1, span.y - 1, span.y]:
			d.set_tile(x, top, LevelData.EMPTY)


## A big wall with a 3-tall corridor through the bottom; you can go through
## it or climb its step ledges and go over.
static func _place_through_tunnels(rng: RandomNumberGenerator, d: LevelData, heights: PackedInt32Array, half: int, st: Dictionary) -> void:
	for n in _range(rng, st["tunnels_through"]):
		var w := rng.randi_range(5, 8)
		var tall := rng.randi_range(8, 10)
		var spots := _wall_spots(d, heights, half, w, tall)
		if spots.is_empty():
			w = 5
			spots = _wall_spots(d, heights, half, w, tall)
		if spots.is_empty():
			break
		var x: int = spots[rng.randi() % spots.size()]
		var floor_top := _floor_top(heights, x)
		_build_tower(d, x, w, floor_top, tall)
		for xx in range(x, x + w):
			for y in range(floor_top - 3, floor_top):
				d.set_tile(xx, y, LevelData.EMPTY)


## Covered passages high up: a roof and a floor 4 rows apart, open at both
## ends, with a step platform under each end. Some reach the center line and
## join their mirror image into one long tube across the middle.
static func _place_over_tunnels(rng: RandomNumberGenerator, d: LevelData, half: int, st: Dictionary) -> void:
	var want := _range(rng, st["tunnels_over"])
	var placed := 0
	for attempt in want * 20:
		if placed >= want:
			break
		var roof := rng.randi_range(5, 13)
		var cross := rng.randf() < 0.5
		var length := rng.randi_range(12, 20)
		var x0 := half - length if cross else rng.randi_range(BASE_WIDTH + 4, half - 6 - length)
		var x1 := half - 1 if cross else x0 + length - 1
		if x0 < BASE_WIDTH + 2 or _near_tower(x0 - 5, x1 + 5, roof + 4):
			continue
		if not _area_clear(d, x0 - 2, roof - 2, mini(x1 + 2, half - 1), roof + 7):
			continue
		placed += 1
		for x in range(x0, x1 + 1):
			d.set_solid(x, roof, true)
			d.set_solid(x, roof + 4, true)
		# Step platforms 4 below each open end.
		for k in 4:
			d.set_solid(x0 - 4 + k, roof + 8, true)
			if not cross:
				d.set_solid(x1 + 1 + k, roof + 8, true)
		_towers.append(Rect2i(x0 - 5, roof - 4, x1 - x0 + 10, 14))


## Columns taken by towers (other features keep out of them).
static var _towers: Array[Rect2i] = []


## Columns (and, for the flag area, rows) other features keep out of.
## y < 0 checks the columns only.
static func _near_tower(x0: int, x1: int, y := -1) -> bool:
	for r in _towers:
		if x1 >= r.position.x and x0 < r.end.x and (y < 0 or (y >= r.position.y - 1 and y <= r.end.y)):
			return true
	return false


static func _place_pillars(rng: RandomNumberGenerator, d: LevelData, heights: PackedInt32Array, half: int, st: Dictionary) -> void:
	for n in _range(rng, st["pillars"]):
		var x := rng.randi_range(BASE_WIDTH + 3, half - 10)
		var w := rng.randi_range(1, 2)
		if heights[x + w - 1] != heights[x] or _near_tower(x - 2, x + w + 2, _floor_top(heights, x)):
			continue  # only on flat ground, away from towers
		var top := _floor_top(heights, x)
		if d.is_solid(x, top - 1) or d.is_solid(x + w - 1, top - 1):
			continue
		var tall := rng.randi_range(2, 3)
		for i in w:
			for k in tall:
				d.set_solid(x + i, top - 1 - k, true)


static func _place_hanging_walls(rng: RandomNumberGenerator, d: LevelData, heights: PackedInt32Array, half: int, st: Dictionary) -> void:
	for n in _range(rng, st["hanging"]):
		var x := rng.randi_range(BASE_WIDTH + 2, half - 9)
		var w := rng.randi_range(1, 2)
		if _near_tower(x - 1, x + w):
			continue
		var floor_top := mini(_floor_top(heights, x), _floor_top(heights, x + w - 1))
		var max_len := floor_top - 1 - 7
		if max_len < 6:
			continue
		var length := rng.randi_range(6, mini(max_len, 16))
		for i in w:
			for y in range(1, length + 1):
				d.set_solid(x + i, y, true)


## Pools on flat floor: a puddle on top of the floor, or a pit 2 deep.
static func _place_water(rng: RandomNumberGenerator, d: LevelData, heights: PackedInt32Array, half: int, st: Dictionary) -> void:
	var want := _range(rng, st["water"])
	var placed := 0
	for attempt in want * 15:
		if placed >= want:
			break
		var w := _range(rng, st["water_width"])
		var x := rng.randi_range(BASE_WIDTH + 2, half - 8 - w)
		if _near_tower(x, x + w - 1, _floor_top(heights, x)):
			continue
		var top := _floor_top(heights, x)
		var flat := true
		# Nothing standing right beside a pool (a wall at the edge of a pit
		# can be too high to climb out of the water).
		for xx in [x - 2, x - 1, x + w, x + w + 1]:
			if d.tile(xx, top - 1) != LevelData.EMPTY or d.tile(xx, top - 2) != LevelData.EMPTY:
				flat = false
		for i in w:
			if heights[x + i] != heights[x] or d.tile(x + i, top - 1) != LevelData.EMPTY \
					or d.tile(x + i, top - 2) != LevelData.EMPTY:
				flat = false
		if not flat:
			w = mini(w, 3)  # try a smaller pool here
			flat = true
			for i in w:
				if heights[x + i] != heights[x] or d.tile(x + i, top - 1) != LevelData.EMPTY:
					flat = false
		if not flat:
			continue
		placed += 1
		if rng.randf() < float(st["water_deep"]) and heights[x] >= 4:
			for i in w:
				d.set_tile(x + i, top, LevelData.WATER)
				d.set_tile(x + i, top + 1, LevelData.WATER)
		else:
			for i in w:
				d.set_tile(x + i, top - 1, LevelData.WATER)


static func _place_platforms(rng: RandomNumberGenerator, d: LevelData, half: int, st: Dictionary) -> void:
	var y := HEIGHT - BASE_FLOOR - 5
	while y >= 4:
		var x := rng.randi_range(2, 6)
		while x < half - 3:
			var length := _range(rng, st["platform_len"])
			var py := y + rng.randi_range(-1, 1)  # jitter so layers don't read as shelves
			if x + length < half - 1 and py >= 4 and _area_clear(d, x - 1, py - 3, x + length, py + 3) \
					and not _near_tower(x - 1, x + length, py):
				var thick := rng.randf() < float(st["thick_chance"])
				for i in length:
					d.set_solid(x + i, py, true)
					if thick:
						d.set_solid(x + i, py + 1, true)
			x += length + _range(rng, st["platform_gap"])
		y -= int(st["layer_step"])


## Fill 1-tile-tall gaps (solid above and below): too low to fit through,
## they only snag players and bots.
static func _fill_slots(d: LevelData, half: int) -> void:
	for y in range(1, d.height - 1):
		for x in range(1, half):
			if d.tile(x, y) == LevelData.EMPTY and d.is_solid(x, y - 1) and d.is_solid(x, y + 1):
				d.set_solid(x, y, true)


static func _area_clear(d: LevelData, x0: int, y0: int, x1: int, y1: int) -> bool:
	for y in range(maxi(y0, 1), mini(y1, d.height - 1) + 1):
		for x in range(maxi(x0, 1), x1 + 1):
			if d.tile(x, y) != LevelData.EMPTY:
				return false
	return true


static func _mirror(d: LevelData, half: int) -> void:
	for y in d.height:
		for x in half:
			d.set_tile(d.width - 1 - x, y, d.tile(x, y))
