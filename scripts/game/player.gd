class_name Player
extends CharacterBody2D
## Momentum platformer body. Only reads `input` (a PlayerInput), so the same
## code runs for the local player, bots and, later, on the server for remote
## players.

const SIZE := Vector2(16, 28)

# Movement tuning (pixels, seconds). Tiles are 24px.
const RUN_SPEED := 330.0
const GROUND_ACCEL := 2400.0
const GROUND_FRICTION := 2800.0
const AIR_ACCEL := 1300.0
const AIR_DRAG := 220.0
const GRAVITY_UP := 1150.0      # rising with jump held: floaty, high jumps
const GRAVITY_DOWN := 1900.0    # falling or jump released: snappy
const MAX_FALL := 950.0
const JUMP_VELOCITY := 580.0    # ~6 tiles at full hold
const WALL_SLIDE_MAX := 170.0
const WALL_JUMP_X := 360.0
const WALL_JUMP_Y := 540.0
const WALL_JUMP_LOCK := 0.13    # brief loss of air control after a wall jump
const COYOTE := 0.08
const JUMP_BUFFER := 0.1
const DASH_SPEED := 640.0
const DASH_TIME := 0.16
const DASH_COOLDOWN := 0.9
const DASH_EXIT_KEEP := 0.55

var slot := 0          # index in MatchWorld.players, same on every peer
var peer_id := 0       # network peer controlling this player; 0 = bot
var team := 0
var display_name := ""
var is_bot := true
var talking := false   # voice indicator
var visual_offset := Vector2.ZERO  # smooths out prediction corrections
var input := PlayerInput.new()
var facing := 1
var carrying_flag: Flag = null
var lock_target: Player = null
var alive := true
var respawn_timer := 0.0
var spawn_position := Vector2.ZERO

var _coyote := 0.0
var _buffer := 0.0
var _wall_lock := 0.0
var _dash_t := 0.0
var _dash_cd := 0.0
var _dash_dir := Vector2.ZERO
var _squash := 1.0
var _trail: Array[Vector2] = []
var _shape: CollisionShape2D


func _ready() -> void:
	_shape = CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = SIZE
	_shape.shape = rect
	add_child(_shape)
	collision_layer = 2  # players pass through each other; tags are checked by MatchWorld
	collision_mask = 1
	floor_snap_length = 6.0


func dash_ready() -> bool:
	return _dash_cd <= 0.0 and _dash_t <= 0.0


func is_dashing() -> bool:
	return _dash_t > 0.0


## -1 / 1 if touching a wall on that side while airborne, else 0.
func wall_side() -> int:
	if is_on_floor():
		return 0
	if test_move(global_transform, Vector2(3, 0)):
		return 1
	if test_move(global_transform, Vector2(-3, 0)):
		return -1
	return 0


func simulate(delta: float, visuals := true) -> void:
	if not alive:
		return
	var on_floor := is_on_floor()
	var wall := wall_side()

	_coyote = COYOTE if on_floor else maxf(_coyote - delta, 0.0)
	_buffer = JUMP_BUFFER if input.jump_pressed else maxf(_buffer - delta, 0.0)
	_wall_lock = maxf(_wall_lock - delta, 0.0)
	_dash_cd = maxf(_dash_cd - delta, 0.0)

	if lock_target != null:
		facing = 1 if lock_target.global_position.x > global_position.x else -1
	elif absf(input.move) > 0.1:
		facing = 1 if input.move > 0 else -1

	if input.dash_pressed and dash_ready():
		_start_dash()
	if _dash_t > 0.0:
		_dash_t -= delta
		velocity = _dash_dir * DASH_SPEED
		if visuals:
			_trail.push_front(global_position)
			if _trail.size() > 8:
				_trail.pop_back()
		move_and_slide()
		if _dash_t <= 0.0:
			velocity *= DASH_EXIT_KEEP
		if visuals:
			_finish_tick(on_floor, delta)
		return

	var move := input.move if _wall_lock <= 0.0 else 0.0
	var target := move * RUN_SPEED
	if on_floor:
		var rate := GROUND_ACCEL if absf(move) > 0.1 else GROUND_FRICTION
		velocity.x = move_toward(velocity.x, target, rate * delta)
	elif absf(move) > 0.1:
		# Air control accelerates up to run speed but never eats extra momentum.
		if absf(velocity.x) < RUN_SPEED or signf(move) != signf(velocity.x):
			velocity.x = move_toward(velocity.x, target, AIR_ACCEL * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, AIR_DRAG * delta)

	var g := GRAVITY_UP if (velocity.y < 0.0 and input.jump) else GRAVITY_DOWN
	velocity.y = minf(velocity.y + g * delta, MAX_FALL)

	var pushing_wall := wall != 0 and absf(move) > 0.1 and signf(move) == float(wall)
	if pushing_wall and velocity.y > 0.0:
		velocity.y = minf(velocity.y, WALL_SLIDE_MAX)

	if _buffer > 0.0:
		if _coyote > 0.0:
			velocity.y = -JUMP_VELOCITY
			_buffer = 0.0
			_coyote = 0.0
			if visuals:
				_squash = 1.25
		elif wall != 0:
			velocity.x = -wall * WALL_JUMP_X
			velocity.y = -WALL_JUMP_Y
			_wall_lock = WALL_JUMP_LOCK
			facing = -wall
			_buffer = 0.0
			if visuals:
				_squash = 1.25

	move_and_slide()
	if visuals:
		_finish_tick(on_floor, delta)


func _start_dash() -> void:
	var dir := Vector2(facing, 0)
	if lock_target != null and lock_target.alive:
		dir = (lock_target.global_position - global_position).normalized()
	elif absf(input.move) > 0.1:
		dir = Vector2(signf(input.move), 0)
	_dash_dir = dir
	_dash_t = DASH_TIME
	_dash_cd = DASH_COOLDOWN


func _finish_tick(was_on_floor: bool, delta: float) -> void:
	if is_on_floor() and not was_on_floor:
		_squash = 0.72
	_squash = move_toward(_squash, 1.0, delta * 3.0)
	if _dash_t <= 0.0 and not _trail.is_empty():
		_trail.pop_back()
	queue_redraw()


# --- Networking ------------------------------------------------------------

## Everything the server sends about this player each snapshot. Indexes:
## 0-1 pos, 2-3 vel, 4 facing, 5 bits (1 alive, 2 dashing), 6 last input seq
## the server applied, 7 lock target slot, 8.. movement timers.
func net_state(ack_seq: int) -> Array:
	return [
		global_position.x, global_position.y, velocity.x, velocity.y, facing,
		int(alive) | int(is_dashing()) << 1, ack_seq,
		lock_target.slot if lock_target != null else -1,
		_coyote, _buffer, _wall_lock, _dash_t, _dash_cd, _dash_dir.x, _dash_dir.y,
	]


## Restore movement state from a snapshot (used to re-simulate on the client).
func apply_net_state(s: Array) -> void:
	global_position = Vector2(s[0], s[1])
	velocity = Vector2(s[2], s[3])
	facing = int(s[4])
	_coyote = s[8]
	_buffer = s[9]
	_wall_lock = s[10]
	_dash_t = s[11]
	_dash_cd = s[12]
	_dash_dir = Vector2(s[13], s[14])


## Place a remote (interpolated) player.
func show_remote(pos: Vector2, face: int, dashing: bool) -> void:
	if dashing:
		_trail.push_front(global_position)
		if _trail.size() > 8:
			_trail.pop_back()
	elif not _trail.is_empty():
		_trail.pop_back()
	global_position = pos
	facing = face
	queue_redraw()


func add_visual_offset(o: Vector2) -> void:
	visual_offset += o
	if visual_offset.length() > 64.0:
		visual_offset = Vector2.ZERO  # big corrections just snap


func _process(delta: float) -> void:
	if visual_offset != Vector2.ZERO:
		visual_offset = visual_offset.move_toward(Vector2.ZERO, maxf(visual_offset.length() * 12.0, 20.0) * delta)
		queue_redraw()
	if talking:
		queue_redraw()


func kill(respawn_after: float) -> void:
	alive = false
	respawn_timer = respawn_after
	visible = false
	velocity = Vector2.ZERO
	lock_target = null
	_dash_t = 0.0
	_trail.clear()
	_shape.set_deferred("disabled", true)


func respawn() -> void:
	alive = true
	global_position = spawn_position
	velocity = Vector2.ZERO
	visible = true
	_squash = 0.7
	_shape.set_deferred("disabled", false)


func _draw() -> void:
	var col: Color = MatchWorld.TEAM_COLORS[team]
	draw_set_transform(visual_offset)
	for i in _trail.size():
		draw_circle(to_local(_trail[i]), maxf(7.0 - i * 0.7, 2.0), Color(col, 0.35 - i * 0.04))

	var h := SIZE.y * _squash
	var w := SIZE.x / _squash
	var bottom := SIZE.y * 0.5
	var top := bottom - h
	var r := minf(w, h) * 0.5
	draw_rect(Rect2(-w * 0.5, top + r, w, h - 2.0 * r), col)
	draw_circle(Vector2(0, top + r), r, col)
	draw_circle(Vector2(0, bottom - r), r, col)
	# Visor shows which way you face.
	draw_rect(Rect2(facing * w * 0.22 - w * 0.31, top + 7.0, w * 0.62, 4.0), Color("0b0e17"))
	draw_rect(Rect2(facing * w * 0.22 + facing * w * 0.15 - 1.0, top + 7.0, 2.0, 2.0), Color(1, 1, 1, 0.8))

	if carrying_flag != null:
		var fcol: Color = MatchWorld.TEAM_COLORS[carrying_flag.team]
		var base := Vector2(-facing * 4.0, top)
		draw_line(base, base + Vector2(0, -22), Color.WHITE, 2.0)
		draw_colored_polygon(PackedVector2Array([
			base + Vector2(0, -22), base + Vector2(-facing * 14.0, -17), base + Vector2(0, -12)]), fcol)
	elif not is_bot:
		draw_colored_polygon(PackedVector2Array([
			Vector2(-5, top - 12), Vector2(5, top - 12), Vector2(0, top - 6)]), Color(1, 1, 1, 0.85))

	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-50, top - 16), display_name, HORIZONTAL_ALIGNMENT_CENTER, 100, 10, Color(1, 1, 1, 0.6))
	if talking:
		# Sound waves beside the head.
		var phase := fmod(Time.get_ticks_msec() / 300.0, 1.0)
		for i in 2:
			var rr := 6.0 + (i + phase) * 5.0
			draw_arc(Vector2(w * 0.5 + 2.0, top + 9.0), rr, -0.7, 0.7, 8, Color(1, 1, 1, 0.8 - (i + phase) * 0.35), 1.5)
