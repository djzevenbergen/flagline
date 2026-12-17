class_name LevelData
extends RefCounted
## A level as plain data: a tile grid plus flag and spawn cells.
## Generated levels and (later) player-built levels share this format,
## and to_dict()/from_dict() is what gets saved, shared and sent to clients.

const TILE := 24
const FORMAT_VERSION := 2
const EMPTY := 0
const SOLID := 1
const WATER := 2   # not solid; slows you down (see Player)

var width := 0
var height := 0
var seed_value := 0
var base_width := 11
var tiles := PackedByteArray()          # EMPTY, SOLID or WATER
var theme := ""                         # look of the map (MapThemes id); "" = default
var title := ""                         # display name for preset maps
var flag_cells: Array[Vector2i] = []    # [team] -> cell
var spawn_cells: Array = []             # [team] -> Array[Vector2i]


func _init(w := 0, h := 0) -> void:
	width = w
	height = h
	tiles.resize(w * h)
	tiles.fill(0)


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height


func is_solid(x: int, y: int) -> bool:
	if not in_bounds(x, y):
		return true
	return tiles[y * width + x] == SOLID


func is_water(x: int, y: int) -> bool:
	return in_bounds(x, y) and tiles[y * width + x] == WATER


## True if this world position is inside a water tile.
func water_at(world_pos: Vector2) -> bool:
	var c := Vector2i((world_pos / TILE).floor())
	return is_water(c.x, c.y)


func tile(x: int, y: int) -> int:
	return tiles[y * width + x] if in_bounds(x, y) else SOLID


func set_tile(x: int, y: int, t: int) -> void:
	if in_bounds(x, y):
		tiles[y * width + x] = t


func set_solid(x: int, y: int, solid: bool) -> void:
	if in_bounds(x, y):
		tiles[y * width + x] = SOLID if solid else EMPTY


func pixel_size() -> Vector2:
	return Vector2(width, height) * TILE


func center_x() -> float:
	return width * TILE * 0.5


## Which team's half a world x position is on (0 = left, 1 = right).
func side_of(world_x: float) -> int:
	return 0 if world_x < center_x() else 1


## True if a body of this size centered here overlaps no solid tile.
func body_fits(center: Vector2, size: Vector2) -> bool:
	var r := Rect2(center - size * 0.5, size).grow(-1.0)
	var c0 := Vector2i((r.position / TILE).floor())
	var c1 := Vector2i((r.end / TILE).floor())
	for y in range(c0.y, c1.y + 1):
		for x in range(c0.x, c1.x + 1):
			if is_solid(x, y):
				return false
	return true


func cell_center(c: Vector2i) -> Vector2:
	return (Vector2(c) + Vector2(0.5, 0.5)) * TILE


## Solid frame around the level so nobody can fall or walk out of it.
func enforce_border() -> void:
	for x in width:
		set_solid(x, 0, true)
		set_solid(x, height - 1, true)
	for y in height:
		set_solid(0, y, true)
		set_solid(width - 1, y, true)


func copy() -> LevelData:
	return LevelData.from_dict(to_dict())


## A flat starter level for the editor.
static func blank(w: int, h: int) -> LevelData:
	var d := LevelData.new(w, h)
	for y in range(h - 3, h):
		for x in w:
			d.set_solid(x, y, true)
	d.enforce_border()
	var y0 := h - 4
	d.flag_cells = [Vector2i(4, y0), Vector2i(w - 5, y0)]
	var left: Array[Vector2i] = [Vector2i(2, y0), Vector2i(7, y0), Vector2i(9, y0)]
	var right: Array[Vector2i] = []
	for c in left:
		right.append(Vector2i(w - 1 - c.x, c.y))
	d.spawn_cells = [left, right]
	return d


func to_dict() -> Dictionary:
	var spawns := []
	for team_cells: Array in spawn_cells:
		spawns.append(team_cells.map(func(c: Vector2i) -> Array: return [c.x, c.y]))
	return {
		"version": FORMAT_VERSION,
		"width": width,
		"height": height,
		"seed": seed_value,
		"base_width": base_width,
		"tiles": Marshalls.raw_to_base64(tiles),
		"flags": flag_cells.map(func(c: Vector2i) -> Array: return [c.x, c.y]),
		"spawns": spawns,
		"theme": theme,
		"title": title,
	}


static func from_dict(d: Dictionary) -> LevelData:
	var level := LevelData.new(int(d["width"]), int(d["height"]))
	level.seed_value = int(d.get("seed", 0))
	level.base_width = int(d.get("base_width", 11))
	level.tiles = Marshalls.base64_to_raw(d["tiles"])
	level.theme = String(d.get("theme", ""))
	level.title = String(d.get("title", ""))
	for c: Array in d["flags"]:
		level.flag_cells.append(Vector2i(int(c[0]), int(c[1])))
	for team_cells: Array in d["spawns"]:
		var cells: Array[Vector2i] = []
		for c: Array in team_cells:
			cells.append(Vector2i(int(c[0]), int(c[1])))
		level.spawn_cells.append(cells)
	return level
