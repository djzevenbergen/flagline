class_name LevelView
extends Node2D
## Turns LevelData into collision (merged rectangles) and draws it.

const BG := Color("0e1120")
const TILE_COLOR := Color("262b40")
const EDGE_COLOR := Color("8b93b8")

var data: LevelData
var _water: WaterLayer


func build(level: LevelData, with_collision := true) -> void:
	data = level
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED  # background texture tiles
	if _water == null:
		_water = WaterLayer.new()
		_water.view = self
		add_child(_water)
	refresh_water()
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


## Re-scan water cells (call after editing tiles).
func refresh_water() -> void:
	_water.cells.clear()
	for y in data.height:
		for x in data.width:
			if data.is_water(x, y):
				_water.cells.append(Vector2i(x, y))
	_water.queue_redraw()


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
	var theme := data.theme
	var bg_col := MapThemes.color(theme, "bg")
	var tile_col := MapThemes.color(theme, "tile")
	var edge_col := MapThemes.color(theme, "edge")
	var tile_tex := MapThemes.texture(theme, "tile")
	var top_tex := MapThemes.texture(theme, "top")
	var bg_tex := MapThemes.texture(theme, "background")

	draw_rect(Rect2(Vector2.ZERO, size), bg_col)
	if bg_tex != null:
		draw_texture_rect(bg_tex, Rect2(Vector2.ZERO, size), true)
	draw_rect(Rect2(0, 0, cx, size.y), Color(c0, 0.03))
	draw_rect(Rect2(cx, 0, cx, size.y), Color(c1, 0.03))
	if bg_tex == null:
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
			if tile_tex != null:
				draw_texture_rect(tile_tex, r, false, Color.WHITE.lerp(team_col, 0.12))
			else:
				draw_rect(r, tile_col.lerp(team_col, 0.10))
			if not data.is_solid(x, y - 1):
				if top_tex != null:
					draw_texture_rect(top_tex, Rect2(r.position, Vector2(t, top_tex.get_height())), false)
				else:
					draw_rect(Rect2(r.position, Vector2(t, 3)), edge_col.lerp(team_col, 0.45))
			if not data.is_solid(x - 1, y):
				draw_rect(Rect2(r.position, Vector2(2, t)), Color(edge_col, 0.35))
			if not data.is_solid(x + 1, y):
				draw_rect(Rect2(r.position + Vector2(t - 2, 0), Vector2(2, t)), Color(edge_col, 0.35))
			if not data.is_solid(x, y + 1):
				draw_rect(Rect2(r.position + Vector2(0, t - 2), Vector2(t, 2)), Color(0, 0, 0, 0.35))

	var y := 0.0
	while y < size.y:
		draw_line(Vector2(cx, y), Vector2(cx, y + 14), Color(1, 1, 1, 0.4), 3.0)
		y += 26.0
	_water.queue_redraw()


## Water is drawn above the players (they look submerged) and ripples.
class WaterLayer:
	extends Node2D
	var view: LevelView
	var cells: Array[Vector2i] = []
	var _t := 0.0

	func _ready() -> void:
		z_index = 5

	func _process(delta: float) -> void:
		if not cells.is_empty():
			_t += delta
			queue_redraw()

	func _draw() -> void:
		if view == null or view.data == null:
			return
		var data := view.data
		var t := float(LevelData.TILE)
		var col := MapThemes.color(data.theme, "water")
		var tex := MapThemes.texture(data.theme, "water")
		for c in cells:
			var r := Rect2(Vector2(c) * t, Vector2(t, t))
			if tex != null:
				draw_texture_rect(tex, r, false, Color(1, 1, 1, 0.55))
			else:
				draw_rect(r, Color(col, 0.45))
			if not data.is_water(c.x, c.y - 1):
				# Rippling surface line.
				var pts := PackedVector2Array()
				for i in 7:
					var px := r.position.x + i * t / 6.0
					pts.append(Vector2(px, r.position.y + 1.5 + sin(_t * 3.0 + px * 0.15) * 1.5))
				draw_polyline(pts, Color(col.lightened(0.5), 0.85), 2.0)
