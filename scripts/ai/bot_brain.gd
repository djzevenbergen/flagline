class_name BotBrain
extends RefCounted
## NPC controller. Produces a PlayerInput each tick, exactly like a human,
## so bots can fill empty slots in online matches too.
##
## Each tick: pick a goal (_goal), path to it on the level's NavGraph, then
## steer toward the next waypoint and jump when the path goes up or over a gap.

enum Role { ATTACK, DEFEND }

const GUARD_RADIUS := 520.0
const REPATH_TIME := 0.35

var role: Role
var rng := RandomNumberGenerator.new()
var _t := 0.0
var _path := PackedVector2Array()
var _repath := 0.0
var _last_goal_cell := Vector2(-999, -999)
var _last_x := 0.0
var _stuck := 0.0
var _detour := 0.0
var _detour_dir := 0
var _jump_hold := 0.0
var _seen: Player = null   # intruder we are reacting to
var _react := 0.0          # seconds until we start chasing _seen


func _init(r: Role, seed_value: int) -> void:
	role = r
	rng.seed = seed_value
	_t = rng.randf() * 10.0


func think(p: Player, w: MatchWorld, delta: float) -> PlayerInput:
	_t += delta
	var inp := PlayerInput.new()
	var goal := _goal(p, w, inp, delta)
	var tile := float(LevelData.TILE)
	var on_floor := p.is_on_floor()

	# Re-path on a timer or when the goal moves to another cell (only while
	# grounded, so a jump in progress keeps its waypoint).
	_repath -= delta
	var goal_cell := (goal / tile).floor()
	if on_floor and (_repath <= 0.0 or goal_cell != _last_goal_cell or _path.is_empty()):
		_path = w.nav.path_cells(p.global_position, goal)
		_repath = REPATH_TIME
		_last_goal_cell = goal_cell

	var feet := p.global_position + Vector2(0, Player.SIZE.y * 0.5 - 1.0)
	var my_cell := (feet / tile).floor()
	while not _path.is_empty() and Vector2i(_path[0]) == Vector2i(my_cell):
		_path.remove_at(0)

	var target := goal
	var next_cell := Vector2(-1, -1)
	if not _path.is_empty():
		next_cell = _path[0]
		target = (next_cell + Vector2(0.5, 0.5)) * tile

	var dx := target.x - p.global_position.x
	var dir := 0
	if absf(dx) > 4.0:
		dir = 1 if dx > 0.0 else -1

	var want_jump := false
	var hold := 0.4
	if next_cell.x >= 0.0:
		var rise := int(my_cell.y - next_cell.y)   # tiles up to the next waypoint
		var across := absi(int(next_cell.x - my_cell.x))
		if on_floor and rise > 0:
			want_jump = true
			hold = 0.12 + rise * 0.06               # just enough height, no overshoot
		elif on_floor and across >= 2 and dir != 0 \
				and not w.level.is_solid(int(my_cell.x) + dir, int(my_cell.y) + 1):
			want_jump = true                        # at the edge of a gap: short hop
			hold = 0.06 if rise < 0 else 0.15
		# Going up: rise first, only drift sideways once nothing is in the way.
		if not on_floor and rise > 0 and p.test_move(p.global_transform, Vector2(dir * 8, -6)):
			dir = 0

	# Fallback: if we're not moving, back off and hop.
	if _detour > 0.0:
		_detour -= delta
		dir = _detour_dir
		if on_floor and rng.randf() < 0.1:
			want_jump = true
	else:
		if dir != 0 and absf(p.global_position.x - _last_x) < 0.3:
			_stuck += delta
		else:
			_stuck = maxf(_stuck - delta * 2.0, 0.0)
		if _stuck > 0.7:
			_stuck = 0.0
			_detour = rng.randf_range(0.25, 0.6)
			_detour_dir = -dir
			_path = PackedVector2Array()
	_last_x = p.global_position.x

	# Wall jumps as a bonus climbing move.
	var wall := p.wall_side()
	if not on_floor and wall != 0 and wall == dir and p.velocity.y > 0.0 and target.y < p.global_position.y - tile:
		want_jump = true

	inp.move = dir
	if want_jump and _jump_hold <= 0.0:
		inp.jump_pressed = true
		_jump_hold = hold
	if _jump_hold > 0.0:
		inp.jump = true
		_jump_hold -= delta
	return inp


func _goal(p: Player, w: MatchWorld, inp: PlayerInput, delta: float) -> Vector2:
	var own := w.flags[p.team]
	var enemy_flag := w.flags[1 - p.team]
	var home_dir := -1.0 if p.team == 0 else 1.0

	if p.carrying_flag != null:
		return own.home  # run it home; crossing the center line scores

	# Anyone near an enemy carrying our flag on our half helps chase.
	var thief := own.carrier
	var thief_here := thief != null and w.level.side_of(thief.global_position.x) == p.team
	if role == Role.DEFEND or (thief_here and p.global_position.distance_to(thief.global_position) < 350.0):
		var intruder: Player = thief if thief_here else w.nearest_enemy_on_side(p, p.team)
		# Defenders guard a zone around the flag instead of the whole half.
		if intruder != null and intruder != thief \
				and intruder.global_position.distance_to(own.home) > GUARD_RADIUS:
			intruder = null
		if intruder != _seen:
			_seen = intruder
			_react = rng.randf_range(0.35, 0.8)  # human-ish reaction time
		_react -= delta
		if intruder != null and _react <= 0.0:
			inp.lock = true
			if p.global_position.distance_to(intruder.global_position) < 110.0 and p.dash_ready() \
					and rng.randf() < 0.05:
				inp.dash_pressed = true
			return intruder.global_position
		if role == Role.DEFEND:
			# Patrol between our flag and the middle.
			return own.home + Vector2(-home_dir * (140.0 + 110.0 * sin(_t * 0.8)), 0)

	if enemy_flag.carrier != null:
		# Escort the teammate who has the flag.
		return enemy_flag.carrier.global_position + Vector2(home_dir * 60.0, 0)

	# Sometimes dash past defenders while on their half.
	for other in w.players:
		if other.team != p.team and other.alive and p.dash_ready() \
				and w.level.side_of(p.global_position.x) != p.team \
				and p.global_position.distance_to(other.global_position) < 110.0 \
				and rng.randf() < 0.08:
			inp.dash_pressed = true
			break
	return enemy_flag.position
