class_name LevelView
extends Node2D
## Turns LevelData into collision (merged rectangles) and draws it.

const BG := Color("0e1120")
const TILE_COLOR := Color("262b40")
const EDGE_COLOR := Color("8b93b8")

var data: LevelData


func build(level: LevelData, with_collision := true) -> void:
	data = level
	if not with_collision:
		queue_redraw()
		return
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	for r in _merged_rects(level):
		var cs := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = Vector2(r.size) * LevelData.TILE
		cs.shape = shape
		cs.position = (Vector2(r.position) + Vector2(r.size) * 0.5) * LevelData.TILE
		body.add_child(cs)
	add_child(body)
	queue_redraw()


## Greedy merge: widest run in a row first, then extend down while the
## whole span stays solid. Keeps walkable surfaces as single shapes.
static func _merged_rects(level: LevelData) -> Array[Rect2i]:
	var used := PackedByteArray()
	used.resize(level.width * level.height)
	used.fill(0)
	var rects: Array[Rect2i] = []
	for y in level.height:
		for x in level.width:
			if not level.is_solid(x, y) or used[y * level.width + x]:
				continue
			var x2 := x
			while x2 + 1 < level.width and level.is_solid(x2 + 1, y) and not used[y * level.width + x2 + 1]:
				x2 += 1
			var y2 := y
			while y2 + 1 < level.height:
				var ok := true
				for xi in range(x, x2 + 1):
					if not level.is_solid(xi, y2 + 1) or used[(y2 + 1) * level.width + xi]:
						ok = false
						break
				if not ok:
					break
				y2 += 1
			for yy in range(y, y2 + 1):
				for xx in range(x, x2 + 1):
					used[yy * level.width + xx] = 1
			rects.append(Rect2i(x, y, x2 - x + 1, y2 - y + 1))
	return rects


func _draw() -> void:
	if data == null:
		return
	var t := float(LevelData.TILE)
	var size := data.pixel_size()
	var cx := size.x * 0.5
	var c0: Color = MatchWorld.TEAM_COLORS[0]
	var c1: Color = MatchWorld.TEAM_COLORS[1]

	draw_rect(Rect2(Vector2.ZERO, size), BG)
	draw_rect(Rect2(0, 0, cx, size.y), Color(c0, 0.03))
	draw_rect(Rect2(cx, 0, cx, size.y), Color(c1, 0.03))
	for gx in range(0, data.width + 1, 4):
		draw_line(Vector2(gx * t, 0), Vector2(gx * t, size.y), Color(1, 1, 1, 0.025))
	for gy in range(0, data.height + 1, 4):
		draw_line(Vector2(0, gy * t), Vector2(size.x, gy * t), Color(1, 1, 1, 0.025))
	var bw := data.base_width * t
	draw_rect(Rect2(0, 0, bw, size.y), Color(c0, 0.07))
	draw_rect(Rect2(size.x - bw, 0, bw, size.y), Color(c1, 0.07))

	for y in data.height:
		for x in data.width:
			if not data.is_solid(x, y):
				continue
			var team_col := c0 if x * t < cx else c1
			var r := Rect2(x * t, y * t, t, t)
			draw_rect(r, TILE_COLOR.lerp(team_col, 0.10))
			if not data.is_solid(x, y - 1):
				draw_rect(Rect2(r.position, Vector2(t, 3)), EDGE_COLOR.lerp(team_col, 0.45))
			if not data.is_solid(x - 1, y):
				draw_rect(Rect2(r.position, Vector2(2, t)), Color(EDGE_COLOR, 0.35))
			if not data.is_solid(x + 1, y):
				draw_rect(Rect2(r.position + Vector2(t - 2, 0), Vector2(2, t)), Color(EDGE_COLOR, 0.35))
			if not data.is_solid(x, y + 1):
				draw_rect(Rect2(r.position + Vector2(0, t - 2), Vector2(t, 2)), Color(0, 0, 0, 0.35))

	var y := 0.0
	while y < size.y:
		draw_line(Vector2(cx, y), Vector2(cx, y + 14), Color(1, 1, 1, 0.4), 3.0)
		y += 26.0
