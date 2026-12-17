class_name WorldOverlay
extends Node2D
## World-space effects drawn above players: lock-on reticle, grapple ropes,
## shield bubbles, smokescreens and teleport flashes.

var world: MatchWorld
var _t := 0.0


func _ready() -> void:
	z_index = 10


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


## The team whose point of view we draw from (-1 = spectator, sees all).
func _viewer_team() -> int:
	return world.local_player.team if world.local_player != null else -1


func _draw() -> void:
	var viewer := _viewer_team()
	for p in world.players:
		if p.alive and p.hook_on and p.visible:
			draw_line(p.global_position, p.hook_point, Color(0.85, 0.88, 1.0, 0.8), 1.5)
			draw_circle(p.hook_point, 3.0, Color.WHITE)

	for e: Dictionary in world.effects:
		var col: Color = MatchWorld.TEAM_COLORS[int(e["team"])]
		var pos: Vector2 = e["pos"]
		var r: float = e["r"]
		match int(e["type"]):
			MatchWorld.Fx.SHIELD:
				var owner := world.players[int(e["owner"])]
				if owner.alive:
					pos = owner.global_position
				var pulse := 1.0 + sin(_t * 18.0) * 0.03
				draw_circle(pos, r * pulse, Color(col, 0.16))
				draw_arc(pos, r * pulse, 0.0, TAU, 48, Color(col.lightened(0.4), 0.9), 2.5)
			MatchWorld.Fx.SMOKE:
				# Opaque to the other team, see-through for the team that dropped it.
				var own := viewer == int(e["team"]) or viewer < 0
				var fade := clampf(float(e["t"]), 0.0, 1.0)  # thins out in the last second
				var base := Color(0.55, 0.58, 0.66, (0.28 if own else 0.93) * fade)
				for i in 9:
					var a := float(i) / 9.0 * TAU + _t * 0.15
					var off := Vector2(cos(a), sin(a)) * r * 0.45
					draw_circle(pos + off, r * 0.62, base)
				draw_circle(pos, r * 0.7, base)
				if own:
					draw_arc(pos, r, 0.0, TAU, 40, Color(col, 0.5), 1.5)
			MatchWorld.Fx.FLASH:
				var k := clampf(float(e["t"]) / 0.35, 0.0, 1.0)
				draw_arc(pos, r * (1.6 - k), 0.0, TAU, 24, Color(col.lightened(0.5), k), 3.0)

	_draw_aim()
	var p := world.local_player
	if p == null or p.lock_target == null:
		return
	var t := p.lock_target.global_position
	var lcol: Color = MatchWorld.TEAM_COLORS[p.lock_target.team]
	draw_line(p.global_position, t, Color(1, 1, 1, 0.12), 1.0)
	var s := 24.0 + sin(_t * 8.0) * 2.0
	var arm := 9.0
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := t + Vector2(sx * s, sy * s)
			draw_line(corner, corner + Vector2(-sx * arm, 0), Color.WHITE, 2.0)
			draw_line(corner, corner + Vector2(0, -sy * arm), Color.WHITE, 2.0)
	draw_arc(t, 5.0, 0.0, TAU, 16, lcol, 2.0)


## Where the next teleport / hook / hologram will go.
func _draw_aim() -> void:
	var p := world.local_player
	if p == null or not p.alive or not world.local_aim_active or world.pick_left > 0.0:
		return
	var aim := AbilityStick.aim if AbilityStick.aiming else PlayerInput.local_aim
	if aim.length() < 8.0:
		return
	var ready := p.ability_ready()
	var col := Color(1, 1, 1, 0.75 if ready else 0.25)
	var from := p.global_position
	var lv := p.ability_level()
	match Loadouts.ability(p.class_id):
		Loadouts.Ability.GRAPPLE:
			# Same raycast the hook uses, so the preview shows exactly where it bites.
			var dir := p.hook_dir(aim)
			var reach := Loadouts.grapple_range(lv)
			var hit := Player.hook_hit(world.level, from, dir, reach)
			if hit != Vector2.INF:
				draw_line(from, hit, Color(col, col.a * 0.6), 1.5)
				draw_circle(hit, 4.0, col)
				draw_arc(hit, 8.0, 0.0, TAU, 16, col, 1.5)
			else:
				var end := from + dir * reach
				draw_dashed_line(from, end, Color(1, 0.45, 0.45, col.a * 0.5), 1.5, 6.0)
				var miss := Color(1, 0.45, 0.45, col.a)
				draw_line(end + Vector2(-5, -5), end + Vector2(5, 5), miss, 2.0)
				draw_line(end + Vector2(-5, 5), end + Vector2(5, -5), miss, 2.0)
		Loadouts.Ability.TELEPORT:
			var to := from + aim.limit_length(Loadouts.blink_distance(lv))
			draw_rect(Rect2(to - Player.SIZE * 0.5, Player.SIZE), col, false, 1.5)
		Loadouts.Ability.HOLOGRAM:
			var to := from + aim.limit_length(Loadouts.HOLOGRAM_MAX_RANGE)
			draw_line(to + Vector2(-6, 0), to + Vector2(6, 0), col, 1.5)
			draw_line(to + Vector2(0, -6), to + Vector2(0, 6), col, 1.5)
			draw_arc(to, 10.0, 0.0, TAU, 20, col, 1.5)
