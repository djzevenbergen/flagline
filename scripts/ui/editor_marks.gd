class_name EditorMarks
extends Node2D
## Editor overlay: flags, spawns, hovered cell.

var editor: EditorScreen


func _ready() -> void:
	z_index = 5


func _draw() -> void:
	var level := editor.level
	var t := float(LevelData.TILE)
	for team in level.flag_cells.size():
		var p := level.cell_center(level.flag_cells[team])
		var col: Color = MatchWorld.TEAM_COLORS[team]
		draw_line(p + Vector2(0, 12), p + Vector2(0, -22), Color.WHITE, 2.0)
		draw_colored_polygon(PackedVector2Array([p + Vector2(1, -22), p + Vector2(20, -16), p + Vector2(1, -9)]), col)
	for team in level.spawn_cells.size():
		var col: Color = MatchWorld.TEAM_COLORS[team]
		for c: Vector2i in level.spawn_cells[team]:
			var p := level.cell_center(c)
			draw_rect(Rect2(p - Vector2(8, 14), Vector2(16, 28)), Color(col, 0.5))
			draw_rect(Rect2(p - Vector2(8, 14), Vector2(16, 28)), col, false, 2.0)
	var hover := Vector2i((get_global_mouse_position() / t).floor())
	if level.in_bounds(hover.x, hover.y):
		draw_rect(Rect2(Vector2(hover) * t, Vector2(t, t)), Color(1, 1, 1, 0.6), false, 2.0)
		if editor.mirror:
			draw_rect(Rect2(Vector2(level.width - 1 - hover.x, hover.y) * t, Vector2(t, t)), Color(1, 1, 1, 0.25), false, 2.0)
