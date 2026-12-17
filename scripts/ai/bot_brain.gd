class_name BotBrain
extends RefCounted
## NPC controller. Produces a PlayerInput each tick, exactly like a human,
## so bots can fill empty slots in online matches too.
##
## Each tick: pick a goal (_goal), path to it on the level's NavGraph, then
## steer toward the next waypoint and jump when the path goes up or over a gap.
##
## Bot level 1..9 (like fighting-game CPU levels) scales reaction time, guard
## zone, run speed, hesitation, jump precision, chase lead, and how often bots
## dash and use abilities. Levels 1-4 also run slower, hesitate and miss jumps;
## level 5 plays like the original bots.

enum Role { ATTACK, DEFEND }

const MIN_LEVEL := 1
const MAX_LEVEL := 9

var role: Role
var skill := 5
var _hesitate := 0.0       # low-level bots sometimes stop for a moment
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
var _climb_x := -1.0       # overhang jump: column to rise in (world x), -1 = none
var _climb_top := 0.0      # ...until our feet are above this y
var _overhang_wait := 0.0
var _seen: Player = null   # intruder we are reacting to
var _react := 0.0          # seconds until we start chasing _seen


func _init(r: Role, seed_value: int, level := 5) -> void:
	role = r
	rng.seed = seed_value
	_t = rng.randf() * 10.0
	skill = clampi(level, MIN_LEVEL, MAX_LEVEL)


## Value for this bot's level: `easy` at level 1, `normal` (the original
## tuning) at level 5, `hard` at level 9.
func _lv(easy: float, normal: float, hard: float) -> float:
	if skill <= 5:
		return lerpf(easy, normal, float(skill - 1) / 4.0)
	return lerpf(normal, hard, float(skill - 5) / 4.0)


## Handicaps (slower running, hesitating, sloppy jumps) only below level 5:
## `easy` at level 1, `normal` from level 5 up.
func _handicap(easy: float, normal: float) -> float:
	return lerpf(easy, normal, clampf(float(skill - 1) / 4.0, 0.0, 1.0))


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
		_repath = _lv(0.8, 0.35, 0.25)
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
		if on_floor and rise > 0 and _overhang(w.level, Vector2i(my_cell), Vector2i(next_cell)):
			# The ledge above sticks out over us: line up under the clear
			# column, stop, jump straight up, and only move over once our
			# feet are above the ledge (see _climb_x below).
			var col := (my_cell.x + 0.5) * tile
			var off := col - p.global_position.x
			var aligned := absf(off) <= 5.0 and absf(p.velocity.x) < 100.0
			if aligned:
				dir = 0
			elif absf(off) > 5.0:
				dir = 1 if off > 0.0 else -1
			else:
				dir = -1 if p.velocity.x > 0.0 else 1   # brake
			_overhang_wait += delta
			# Don't wait forever (e.g. pushed around): jump anyway after a moment.
			if aligned or _overhang_wait > 0.6:
				dir = 0
				want_jump = true
				hold = 0.12 + (rise + 1) * 0.06
				_climb_x = col
				_climb_top = next_cell.y * tile + tile  # top of the target's floor
				_overhang_wait = 0.0
		elif on_floor and rise > 0:
			want_jump = true
			hold = 0.12 + rise * 0.06               # just enough height, no overshoot
			var err := _handicap(0.07, 0.0)          # sloppier jumps at low levels
			hold = maxf(hold + rng.randf_range(-err, err), 0.04)
		elif on_floor and across >= 2 and dir != 0 \
				and not w.level.is_solid(int(my_cell.x) + dir, int(my_cell.y) + 1):
			want_jump = true                        # at the edge of a gap: short hop
			hold = 0.06 if rise < 0 else 0.15
		# Going up: rise first, only drift sideways once nothing is in the way.
		if not on_floor and rise > 0 and p.test_move(p.global_transform, Vector2(dir * 8, -6)):
			dir = 0
	# Overhang jump in progress: hold the clear column until our feet are
	# above the ledge, then step over onto it.
	if _climb_x >= 0.0:
		var feet_y := p.global_position.y + Player.SIZE.y * 0.5
		if on_floor and _jump_hold <= 0.0 and not want_jump:
			_climb_x = -1.0
		elif feet_y > _climb_top - 2.0:
			if p.velocity.y > 0.0 and feet_y > _climb_top + tile:
				_climb_x = -1.0  # fell short; re-plan from the ground
			else:
				var off := _climb_x - p.global_position.x
				dir = 0 if absf(off) < 2.0 else (1 if off > 0.0 else -1)
		else:
			_climb_x = -1.0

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

	inp.move = dir * _handicap(0.8, 1.0)
	# Low levels hesitate now and then.
	if _hesitate > 0.0:
		_hesitate -= delta
		inp.move = 0.0
	elif rng.randf() < _handicap(0.45, 0.0) * delta:
		_hesitate = rng.randf_range(0.2, 0.5)
	_use_ability(p, w, inp, goal - p.global_position)
	if want_jump and _jump_hold <= 0.0:
		inp.jump_pressed = true
		_jump_hold = hold
	if _jump_hold > 0.0:
		inp.jump = true
		_jump_hold -= delta
	return inp


## True if the jump from `from` up to `to` passes a ledge that sticks out
## over open space right beside us: a running jump would carry us under it
## and bonk. Then we go straight up first and step over at the top. (A plain
## step, solid down to our feet, is not an overhang.)
static func _overhang(level: LevelData, from: Vector2i, to: Vector2i) -> bool:
	if to.x == from.x:
		return false
	var x := from.x + (1 if to.x > from.x else -1)
	if level.is_solid(x, from.y):
		return false  # a step face: an ordinary jump handles it
	for y in range(to.y + 1, from.y):
		if level.is_solid(x, y):
			return true
	return false


## Ultra mode: simple rules for when each class fires its ability.
func _use_ability(p: Player, w: MatchWorld, inp: PlayerInput, to_goal: Vector2) -> void:
	if not p.ability_ready() or (p.hook_on and p.class_id != Loadouts.Id.GRAPPLER):
		return
	var on_enemy_side := w.level.side_of(p.global_position.x) != p.team
	var threat := w.nearest_enemy_on_side(p, w.level.side_of(p.global_position.x))
	var threat_d := p.global_position.distance_to(threat.global_position) if threat != null else INF
	var often := _lv(0.25, 1.0, 1.8)  # scales the random chances below
	match Loadouts.ability(p.class_id):
		Loadouts.Ability.TELEPORT:
			# Blink toward the goal when it's far, or away from a chaser while carrying the flag.
			inp.aim = to_goal
			if p.carrying_flag != null and threat_d < _lv(40.0, 120.0, 140.0):
				inp.aim = (p.global_position - threat.global_position).normalized() * Loadouts.BLINK_DISTANCE
				inp.ability_pressed = true
			else:
				inp.ability_pressed = to_goal.length() > 200.0 and rng.randf() < 0.02 * often
		Loadouts.Ability.SHIELD:
			inp.ability_pressed = on_enemy_side and threat_d < _lv(30.0, 70.0, 85.0)
		Loadouts.Ability.SMOKE:
			inp.ability_pressed = on_enemy_side and (p.carrying_flag != null or threat_d < 160.0) and rng.randf() < 0.05 * often
		Loadouts.Ability.HOLOGRAM:
			# Send the decoy ahead toward the goal to pull defenders away.
			inp.aim = to_goal.limit_length(500.0)
			inp.ability_pressed = on_enemy_side and threat_d < 320.0 and rng.randf() < 0.03 * often
		Loadouts.Ability.GRAPPLE:
			# Only hook when it would catch somewhere that gets us clearly closer
			# to the goal (checked with the same raycast the hook uses).
			if to_goal.y < -40.0 and rng.randf() < 0.08 * often:
				var goal := p.global_position + to_goal
				for aim in [to_goal, Vector2(to_goal.x * 0.5, to_goal.y), Vector2(signf(to_goal.x) * 60.0, -200.0)]:
					var hit := Player.hook_hit(w.level, p.global_position, (aim as Vector2).normalized(),
						Loadouts.grapple_range(p.ability_level()))
					if hit != Vector2.INF and hit.distance_to(goal) < to_goal.length() - 90.0 and hit.y < p.global_position.y - 30.0:
						inp.aim = aim
						inp.ability_pressed = true
						break


func _goal(p: Player, w: MatchWorld, inp: PlayerInput, delta: float) -> Vector2:
	var own := w.flags[p.team]
	var enemy_flag := w.flags[1 - p.team]
	var home_dir := -1.0 if p.team == 0 else 1.0

	if p.carrying_flag != null:
		return own.home  # run it home; crossing the center line scores

	# Anyone near an enemy carrying our flag on our half helps chase.
	var thief := own.carrier
	var thief_here := thief != null and w.level.side_of(thief.global_position.x) == p.team \
		and not w.concealed_from(thief, p.team)
	if role == Role.DEFEND or (thief_here and p.global_position.distance_to(thief.global_position) < 350.0):
		var intruder: Player = thief if thief_here else w.nearest_enemy_on_side(p, p.team)
		# Defenders guard a zone around the flag instead of the whole half.
		if intruder != null and intruder != thief \
				and intruder.global_position.distance_to(own.home) > _lv(320.0, 520.0, 700.0):
			intruder = null
		if intruder != _seen:
			_seen = intruder
			_react = rng.randf_range(_lv(0.8, 0.35, 0.1), _lv(1.4, 0.8, 0.3))  # reaction time
		_react -= delta
		if intruder != null and _react <= 0.0:
			inp.lock = skill >= 3
			if p.global_position.distance_to(intruder.global_position) < 110.0 and p.dash_ready() \
					and rng.randf() < 0.05 * _lv(0.2, 1.0, 2.0):
				inp.dash_pressed = true
			# Better bots lead their target instead of chasing where it was.
			return intruder.global_position + intruder.velocity * _lv(0.0, 0.0, 0.3)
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
				and rng.randf() < 0.08 * _lv(0.2, 1.0, 2.0):
			inp.dash_pressed = true
			break
	return enemy_flag.position
