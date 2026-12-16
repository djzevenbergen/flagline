class_name LevelGenerator
extends RefCounted
## Builds a mirrored CTF level from a seed. The left half is generated and
## the right half is its mirror image, so both teams get the same map.
##
## Reachability rules the generator keeps (tuned to Player's jump):
## - floor steps change by at most 2 tiles, pillars are at most 3 tall,
##   so the floor route from base to base is always walkable;
## - the first platform layer is 5 tiles above the base floor and layers
##   are 4 tiles apart, inside the ~6 tile max jump;
## - hanging walls leave at least 7 clear tiles above the floor.

const WIDTH := 120
const HEIGHT := 36
const BASE_WIDTH := 11
const BASE_FLOOR := 3
const FLAG_X := 4
const SPAWN_XS := [2, 7, 9]


## Same seed always gives the same map. Maps that fail the reachability
## check are rebuilt with the next attempt's sub-seed.
static func generate(seed_value: int) -> LevelData:
	var d: LevelData
	for attempt in 30:
		d = _build(seed_value, hash([seed_value, attempt]))
		if is_playable(d):
			return d
	push_warning("LevelGenerator: no playable layout for seed %d" % seed_value)
	return d


## Each team can get from spawn to the enemy flag and back.
static func is_playable(d: LevelData) -> bool:
	var nav := NavGraph.new(d)
	for t in 2:
		for spawn: Vector2i in d.spawn_cells[t]:
			var enemy_flag := d.flag_cells[1 - t]
			if not nav.reachable(spawn, enemy_flag) or not nav.reachable(enemy_flag, spawn):
				return false
	return true


static func _build(seed_value: int, sub_seed: int) -> LevelData:
	var rng := RandomNumberGenerator.new()
	rng.seed = sub_seed
	var d := LevelData.new(WIDTH, HEIGHT)
	d.seed_value = seed_value
	d.base_width = BASE_WIDTH
	var half := WIDTH / 2

	var heights := _floor_profile(rng, half)
	for x in half:
		for y in range(HEIGHT - heights[x], HEIGHT):
			d.set_solid(x, y, true)
	for y in HEIGHT:
		d.set_solid(0, y, true)
	for x in half:
		d.set_solid(x, 0, true)

	_place_pillars(rng, d, heights, half)
	_place_hanging_walls(rng, d, heights, half)
	_place_platforms(rng, d, half)
	_mirror(d, half)

	var base_y := HEIGHT - BASE_FLOOR - 1
	d.flag_cells = [Vector2i(FLAG_X, base_y), Vector2i(WIDTH - 1 - FLAG_X, base_y)]
	var left: Array[Vector2i] = []
	var right: Array[Vector2i] = []
	for sx: int in SPAWN_XS:
		left.append(Vector2i(sx, base_y))
		right.append(Vector2i(WIDTH - 1 - sx, base_y))
	d.spawn_cells = [left, right]
	return d


static func _floor_profile(rng: RandomNumberGenerator, half: int) -> PackedInt32Array:
	var heights := PackedInt32Array()
	heights.resize(half)
	var h := BASE_FLOOR
	var x := 0
	while x < half:
		var seg := rng.randi_range(4, 9)
		if x < BASE_WIDTH:
			seg = BASE_WIDTH - x
			h = BASE_FLOOR
		else:
			h = clampi(h + rng.randi_range(-2, 2), 2, 8)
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


static func _place_pillars(rng: RandomNumberGenerator, d: LevelData, heights: PackedInt32Array, half: int) -> void:
	for n in rng.randi_range(2, 4):
		var x := rng.randi_range(BASE_WIDTH + 3, half - 10)
		var w := rng.randi_range(1, 2)
		if heights[x + w - 1] != heights[x]:
			continue  # only on flat ground
		var top := _floor_top(heights, x)
		var tall := rng.randi_range(2, 3)
		for i in w:
			for k in tall:
				d.set_solid(x + i, top - 1 - k, true)


static func _place_hanging_walls(rng: RandomNumberGenerator, d: LevelData, heights: PackedInt32Array, half: int) -> void:
	for n in rng.randi_range(1, 3):
		var x := rng.randi_range(BASE_WIDTH + 2, half - 9)
		var w := rng.randi_range(1, 2)
		var floor_top := mini(_floor_top(heights, x), _floor_top(heights, x + w - 1))
		var max_len := floor_top - 1 - 7
		if max_len < 6:
			continue
		var length := rng.randi_range(6, mini(max_len, 16))
		for i in w:
			for y in range(1, length + 1):
				d.set_solid(x + i, y, true)


static func _place_platforms(rng: RandomNumberGenerator, d: LevelData, half: int) -> void:
	var y := HEIGHT - BASE_FLOOR - 5
	while y >= 4:
		var x := rng.randi_range(2, 6)
		while x < half - 3:
			var length := rng.randi_range(3, 8)
			var py := y + rng.randi_range(-1, 1)  # jitter so layers don't read as shelves
			if x + length < half - 1 and py >= 4 and _area_clear(d, x - 1, py - 3, x + length, py + 3):
				var thick := rng.randf() < 0.2
				for i in length:
					d.set_solid(x + i, py, true)
					if thick:
						d.set_solid(x + i, py + 1, true)
			x += length + rng.randi_range(3, 7)
		y -= 4


static func _area_clear(d: LevelData, x0: int, y0: int, x1: int, y1: int) -> bool:
	for y in range(maxi(y0, 1), mini(y1, d.height - 1) + 1):
		for x in range(maxi(x0, 1), x1 + 1):
			if d.is_solid(x, y):
				return false
	return true


static func _mirror(d: LevelData, half: int) -> void:
	for y in d.height:
		for x in half:
			d.set_solid(d.width - 1 - x, y, d.is_solid(x, y))
