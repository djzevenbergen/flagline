class_name Flag
extends Node2D
## A team's flag. Sits at home until an enemy grabs it; while carried it is
## drawn on the carrier instead.

var team := 0
var home := Vector2.ZERO
var carrier: Player = null
var _t := 0.0


func pick_up(p: Player) -> void:
	carrier = p
	p.carrying_flag = self
	visible = false


## Used by clients to mirror the server's flag state.
func set_carrier(p: Player) -> void:
	if p == carrier:
		return
	if p == null:
		reset()
		return
	if carrier != null:
		carrier.carrying_flag = null
	pick_up(p)


func reset() -> void:
	if carrier != null:
		carrier.carrying_flag = null
	carrier = null
	position = home
	visible = true


func _process(delta: float) -> void:
	_t += delta
	if carrier != null:
		position = carrier.position
	queue_redraw()


func _draw() -> void:
	var col: Color = MatchWorld.TEAM_COLORS[team]
	draw_circle(Vector2(0, 12), 18.0 + sin(_t * 3.0) * 2.0, Color(col, 0.12))
	draw_rect(Rect2(-10, 10, 20, 2), Color(col, 0.8))
	draw_line(Vector2(0, 12), Vector2(0, -22), Color.WHITE, 2.0)
	var wave := sin(_t * 6.0) * 3.0
	draw_colored_polygon(PackedVector2Array([
		Vector2(1, -22), Vector2(20, -16 + wave), Vector2(1, -9)]), col)
