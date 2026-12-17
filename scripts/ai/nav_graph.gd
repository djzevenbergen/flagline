class_name NavGraph
extends RefCounted
## Platformer navigation over a LevelData tile grid.
##
## Nodes are "standable" cells (two empty cells with solid ground below).
## Edges are walks, jumps (straight up, then across) and drops or gap jumps
## (across at head height, then down). The jump checks are conservative, so
## any edge here is one a bot can actually make. Generated levels are
## validated with this graph too.

const MAX_JUMP_UP := 5      # tiles; the player's full jump is ~6
const MAX_JUMP_UP_WATER := 3
const MAX_JUMP_ACROSS := 5
const MAX_DROP := 12

var level: LevelData
var astar := AStar2D.new()


func _init(l: LevelData) -> void:
	level = l
	for y in level.height:
		for x in level.width:
			if standable(x, y):
				astar.add_point(_id(x, y), Vector2(x, y))
	for y in level.height:
		for x in level.width:
			if standable(x, y):
				_connect_from(x, y)


func _id(x: int, y: int) -> int:
	return y * level.width + x


func standable(x: int, y: int) -> bool:
	return level.in_bounds(x, y) and not level.is_solid(x, y) and not level.is_solid(x, y - 1) \
		and level.is_solid(x, y + 1)


func _empty(x: int, y: int) -> bool:
	return level.in_bounds(x, y) and not level.is_solid(x, y)


func _connect_from(x: int, y: int) -> void:
	var from := _id(x, y)
	for dir in [-1, 1]:
		# Walk to a neighbour on the same row.
		if standable(x + dir, y):
			astar.connect_points(from, _id(x + dir, y), false)
		for dx in range(1, MAX_JUMP_ACROSS + 1):
			var tx: int = x + dir * dx
			# Jump up: column above us clear to above the target's head,
			# then the target's row (and head row) clear across.
			# Jumps out of water are weaker (see Player.WATER_JUMP).
			var max_up := MAX_JUMP_UP_WATER if level.is_water(x, y) else MAX_JUMP_UP
			for up in range(1, max_up + 1):
				var ty := y - up
				if standable(tx, ty) and _jump_up_clear(x, y, tx, ty, dir):
					astar.connect_points(from, _id(tx, ty), false)
			# Drop or gap jump: across at our head height, then down.
			if dx > 1 and standable(x + dir, y):
				continue  # just walk there instead
			for down in range(0, MAX_DROP + 1):
				var ty := y + down
				if down == 0 and dx == 1:
					continue  # that's a walk
				if standable(tx, ty) and _across_down_clear(x, y, tx, ty, dir):
					astar.connect_points(from, _id(tx, ty), false)
					break


func _jump_up_clear(x: int, y: int, tx: int, ty: int, dir: int) -> bool:
	for yy in range(ty - 2, y + 1):
		if not _empty(x, yy):
			return false
	var xx := x
	while xx != tx:
		xx += dir
		if not _empty(xx, ty) or not _empty(xx, ty - 1) or not _empty(xx, ty - 2):
			return false
	return true


func _across_down_clear(x: int, y: int, tx: int, ty: int, dir: int) -> bool:
	var xx := x
	while xx != tx:
		xx += dir
		if not _empty(xx, y) or not _empty(xx, y - 1):
			return false
	for yy in range(y, ty + 1):
		if not _empty(tx, yy):
			return false
	return true


## Closest node to a world position (prefers the cell under the feet).
func node_near(world_pos: Vector2) -> int:
	var c := Vector2i((world_pos / LevelData.TILE).floor())
	for dy in [0, 1, -1, 2]:
		if standable(c.x, c.y + dy):
			return _id(c.x, c.y + dy)
	return astar.get_closest_point(Vector2(c))


func path_cells(from_world: Vector2, to_world: Vector2) -> PackedVector2Array:
	var a := node_near(from_world)
	var b := node_near(to_world)
	if a < 0 or b < 0:
		return PackedVector2Array()
	return astar.get_point_path(a, b)


func reachable(a: Vector2i, b: Vector2i) -> bool:
	if not astar.has_point(_id(a.x, a.y)) or not astar.has_point(_id(b.x, b.y)):
		return false
	return not astar.get_id_path(_id(a.x, a.y), _id(b.x, b.y)).is_empty()
