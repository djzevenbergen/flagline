class_name WorldOverlay
extends Node2D
## World-space effects drawn above players: the lock-on reticle.

var world: MatchWorld
var _t := 0.0


func _ready() -> void:
	z_index = 10


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var p := world.local_player
	if p == null or p.lock_target == null:
		return
	var t := p.lock_target.global_position
	var col: Color = MatchWorld.TEAM_COLORS[p.lock_target.team]
	draw_line(p.global_position, t, Color(1, 1, 1, 0.12), 1.0)
	var s := 24.0 + sin(_t * 8.0) * 2.0
	var arm := 9.0
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := t + Vector2(sx * s, sy * s)
			draw_line(corner, corner + Vector2(-sx * arm, 0), Color.WHITE, 2.0)
			draw_line(corner, corner + Vector2(0, -sy * arm), Color.WHITE, 2.0)
	draw_arc(t, 5.0, 0.0, TAU, 16, col, 2.0)
