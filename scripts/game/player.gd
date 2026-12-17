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
# Water: slower running, floaty falls, weaker jumps and dashes.
const WATER_SPEED := 0.55
const WATER_GRAVITY := 0.45
const WATER_MAX_FALL := 240.0
const WATER_JUMP := 0.8
const WATER_DASH := 0.7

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

# Classes and abilities (see Loadouts). Each class is a character with its own art.
var class_id := 0:
	set(v):
		if v == class_id:
			return
		class_id = v
		if is_inside_tree():
			_apply_art()
var level: LevelData                  # tile grid, for teleport and grapple checks
var ability_cd := 0.0                # time until the next charge comes back
var ability_charges := -1            # uses stored up (-1 = refill to max)
var _ability_lock := 0.0             # short lockout after a missed grapple
var pending_ability := false          # shield/smoke/hologram: MatchWorld spawns it
var blinked_from := Vector2.INF       # set on the tick of a teleport, for the effect
var hook_on := false
var hook_point := Vector2.ZERO
var is_hologram := false
var hologram_owner: Player = null
var holo_target := Vector2.ZERO      # where a hologram runs to
var class_xp := {}                   # class id -> XP this match (each class levels separately)
var pending_class := -1              # class to switch to on next respawn
var _hook_t := 0.0
var _air_jumps := 0
var _climbing := false
var in_water := false

var _coyote := 0.0
var _buffer := 0.0
var _wall_lock := 0.0
var _dash_t := 0.0
var _dash_cd := 0.0
var _dash_dir := Vector2.ZERO
var _squash := 1.0
var _trail: Array[Vector2] = []
var _shape: CollisionShape2D

# Sprite art (see PlayerArt). Without art, _draw() draws built-in shapes.
var anim := "idle"           # chosen each tick; sent to clients for remote players
var _sprite: AnimatedSprite2D
var _land_t := 0.0
var _wall_jump_t := 0.0
var _respawn_t := 0.0


func _ready() -> void:
	_shape = CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = SIZE
	_shape.shape = rect
	add_child(_shape)
	collision_layer = 2  # players pass through each other; tags are checked by MatchWorld
	collision_mask = 1
	floor_snap_length = 6.0
	_apply_art()


## Use this character's sprites (or the built-in shapes if it has none).
func _apply_art() -> void:
	var art := PlayerArt.frames(class_id)
	if art == null:
		if _sprite != null:
			_sprite.queue_free()
			_sprite = null
		queue_redraw()
		return
	if _sprite == null:
		_sprite = AnimatedSprite2D.new()
		_sprite.position = Vector2(0, -2)  # 32x32 frame, feet on the bottom row = hitbox bottom
		_sprite.material = PlayerArt.team_material(team)
		add_child(_sprite)
	if _sprite.sprite_frames != art:
		_sprite.sprite_frames = art
		_sprite.play(PlayerArt.resolve(art, anim))
	queue_redraw()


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
	in_water = level != null and (level.water_at(global_position)
		or level.water_at(global_position + Vector2(0, SIZE.y * 0.5 - 2.0)))

	_coyote = COYOTE if on_floor else maxf(_coyote - delta, 0.0)
	_buffer = JUMP_BUFFER if input.jump_pressed else maxf(_buffer - delta, 0.0)
	_wall_lock = maxf(_wall_lock - delta, 0.0)
	_dash_cd = maxf(_dash_cd - delta, 0.0)
	_tick_charges(delta)
	blinked_from = Vector2.INF
	if on_floor or wall != 0:
		_air_jumps = Loadouts.leaper_air_jumps(ability_level()) if class_id == Loadouts.Id.LEAPER else 0

	if lock_target != null:
		facing = 1 if lock_target.global_position.x > global_position.x else -1
	elif absf(input.move) > 0.1:
		facing = 1 if input.move > 0 else -1

	if input.ability_pressed and ability_ready():
		_use_ability()
	if hook_on:
		_hook_tick(delta, on_floor, visuals)
		return

	if input.dash_pressed and dash_ready():
		_start_dash()
	if _dash_t > 0.0:
		_dash_t -= delta
		velocity = _dash_dir * DASH_SPEED * (WATER_DASH if in_water else 1.0)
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
	var target := move * RUN_SPEED * (WATER_SPEED if in_water else 1.0)
	if on_floor:
		var rate := GROUND_ACCEL if absf(move) > 0.1 else GROUND_FRICTION
		velocity.x = move_toward(velocity.x, target, rate * delta)
	elif absf(move) > 0.1:
		# Air control accelerates up to run speed but never eats extra momentum.
		if absf(velocity.x) < RUN_SPEED * (WATER_SPEED if in_water else 1.0) or signf(move) != signf(velocity.x):
			velocity.x = move_toward(velocity.x, target, AIR_ACCEL * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, AIR_DRAG * delta)

	var g := GRAVITY_UP if (velocity.y < 0.0 and input.jump) else GRAVITY_DOWN
	if in_water:
		g *= WATER_GRAVITY
		velocity.x = clampf(velocity.x, -RUN_SPEED * WATER_SPEED * 1.4, RUN_SPEED * WATER_SPEED * 1.4)  # water drags momentum
	velocity.y = minf(velocity.y + g * delta, WATER_MAX_FALL if in_water else MAX_FALL)

	var pushing_wall := wall != 0 and absf(move) > 0.1 and signf(move) == float(wall)
	# Climbers can start straight from the ground, so check the wall directly.
	_climbing = class_id == Loadouts.Id.CLIMBER and absf(move) > 0.1 \
		and test_move(global_transform, Vector2(signf(move) * 3.0, 0))
	if _climbing:
		velocity.y = -Loadouts.climb_speed(ability_level())
		add_xp(Loadouts.CLIMB_XP_PER_SEC * delta)
	elif pushing_wall and velocity.y > 0.0:
		velocity.y = minf(velocity.y, WALL_SLIDE_MAX)

	var jump_v := JUMP_VELOCITY * (Loadouts.leaper_jump_scale(ability_level()) if class_id == Loadouts.Id.LEAPER else 1.0)
	if in_water:
		jump_v *= WATER_JUMP
	if _buffer > 0.0:
		if _coyote > 0.0:
			velocity.y = -jump_v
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
				_wall_jump_t = 0.2
		elif _air_jumps > 0:
			_air_jumps -= 1
			velocity.y = -jump_v * Loadouts.DOUBLE_JUMP_SCALE
			_buffer = 0.0
			add_xp(Loadouts.DOUBLE_JUMP_XP)
			if visuals:
				_squash = 1.25

	move_and_slide()
	if visuals:
		_finish_tick(on_floor, delta)


# --- Abilities ---------------------------------------------------------------

func ability_level() -> int:
	return Loadouts.level_for(class_xp.get(class_id, 0.0))


func xp() -> float:
	return class_xp.get(class_id, 0.0)


func add_xp(amount: float, for_class := -1) -> void:
	var c := class_id if for_class < 0 else for_class
	class_xp[c] = minf(float(class_xp.get(c, 0.0)) + amount, Loadouts.LEVEL_XP[-1])


## Switch class now (pick phase, testing mode, or on respawn).
func set_class_now(id: int) -> void:
	if id == class_id:
		return
	class_id = id
	release_hook()
	ability_cd = 0.0
	ability_charges = -1
	_air_jumps = 0


func max_charges() -> int:
	return Loadouts.max_charges(class_id, ability_level())


func ability_ready() -> bool:
	if ability_charges < 0:
		return true
	return ability_charges > 0 and _ability_lock <= 0.0


func _tick_charges(delta: float) -> void:
	var mx := max_charges()
	if ability_charges < 0:
		ability_charges = mx
	_ability_lock = maxf(_ability_lock - delta, 0.0)
	if ability_charges >= mx:
		ability_cd = 0.0
		return
	ability_cd -= delta
	if ability_cd <= 0.0:
		ability_charges += 1
		ability_cd = Loadouts.cooldown_at(class_id, ability_level()) if ability_charges < mx else 0.0


func _spend_charge(cd: float) -> void:
	ability_charges -= 1
	if ability_cd <= 0.0:
		ability_cd = cd  # start recharging (if already recharging, keep that timer)


func _use_ability() -> void:
	var lv := ability_level()
	var cd := Loadouts.cooldown_at(class_id, lv)
	match Loadouts.ability(class_id):
		Loadouts.Ability.TELEPORT:
			_blink(lv)
			_spend_charge(cd)
			add_xp(Loadouts.cooldown(class_id))
		Loadouts.Ability.GRAPPLE:
			if _fire_hook(lv):  # firing again while hooked re-aims the rope
				_spend_charge(cd)
				add_xp(Loadouts.cooldown(class_id))
			else:
				_ability_lock = Loadouts.GRAPPLE_MISS_COOLDOWN
		Loadouts.Ability.SHIELD, Loadouts.Ability.SMOKE, Loadouts.Ability.HOLOGRAM:
			pending_ability = true  # the authority spawns it (see MatchWorld)
			_spend_charge(cd)
			add_xp(Loadouts.cooldown(class_id))


func _blink(lv: int) -> void:
	var dir := Vector2(facing, 0)
	var d := Loadouts.blink_distance(lv)
	if input.aim.length() > 8.0:
		dir = input.aim.normalized()
		d = clampf(input.aim.length(), 24.0, d)
	else:
		if absf(input.move) > 0.1:
			dir.x = signf(input.move)
		if input.jump:
			dir = Vector2(dir.x, -1.0).normalized()
	while d >= 16.0:
		var target := global_position + dir * d
		if level == null or level.body_fits(target, SIZE):
			blinked_from = global_position
			global_position = target
			velocity.y = minf(velocity.y, 0.0)
			_dash_t = 0.0
			return
		d -= 8.0


## Which way the hook goes for this aim (no aim: up and forward).
func hook_dir(aim: Vector2) -> Vector2:
	return aim.normalized() if aim.length() > 8.0 else Vector2(facing * 0.57, -0.82)


## Where a hook fired from here along `dir` would bite, or Vector2.INF if it misses.
## Shared by the simulation and the aim preview, so the preview is exact.
static func hook_hit(lvl: LevelData, from: Vector2, dir: Vector2, max_range: float) -> Vector2:
	if lvl == null:
		return Vector2.INF
	var d := 12.0
	while d <= max_range:
		var pt := from + dir * d
		var cell := Vector2i((pt / LevelData.TILE).floor())
		if lvl.is_solid(cell.x, cell.y):
			return pt
		d += 4.0
	return Vector2.INF


## True if the hook bit into a solid tile.
func _fire_hook(lv: int) -> bool:
	var hit := hook_hit(level, global_position, hook_dir(input.aim), Loadouts.grapple_range(lv))
	if hit == Vector2.INF:
		return false
	hook_on = true
	hook_point = hit
	_hook_t = Loadouts.GRAPPLE_MAX_TIME
	_dash_t = 0.0
	return true


func _hook_tick(delta: float, on_floor: bool, visuals: bool) -> void:
	_hook_t -= delta
	var to_hook := hook_point - global_position
	if to_hook.length() < 20.0 or _hook_t <= 0.0 or input.jump_pressed:
		hook_on = false
		if input.jump_pressed:
			velocity.y = minf(velocity.y, -JUMP_VELOCITY * 0.6)  # hop off the rope
	else:
		velocity = to_hook.normalized() * Loadouts.grapple_speed(ability_level())
	var before := global_position
	move_and_slide()
	if hook_on and before.distance_to(global_position) < 1.0:
		hook_on = false  # snagged on something
	if visuals:
		_finish_tick(on_floor, delta)


func release_hook() -> void:
	hook_on = false
	_hook_t = 0.0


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
		_land_t = 0.15
	_squash = move_toward(_squash, 1.0, delta * 3.0)
	_land_t = maxf(_land_t - delta, 0.0)
	_wall_jump_t = maxf(_wall_jump_t - delta, 0.0)
	_respawn_t = maxf(_respawn_t - delta, 0.0)
	if _dash_t <= 0.0 and not _trail.is_empty():
		_trail.pop_back()
	anim = _choose_anim()
	queue_redraw()


func _choose_anim() -> String:
	if _respawn_t > 0.0:
		return "respawn"
	if _dash_t > 0.0:
		return "dash"
	if hook_on:
		return "grapple"
	if is_on_floor():
		if _land_t > 0.0:
			return "land"
		return "run" if absf(velocity.x) > 30.0 else "idle"
	if _climbing:
		return "climb"
	if _wall_jump_t > 0.0:
		return "wall_jump"
	if wall_side() != 0 and velocity.y > 0.0:
		return "wall_slide"
	if velocity.y < -120.0:
		return "jump_rise"
	if velocity.y < 120.0:
		return "jump_peak"
	return "fall"


# --- Networking ------------------------------------------------------------

## Everything the server sends about this player each snapshot. Indexes:
## 0-1 pos, 2-3 vel, 4 facing, 5 bits (1 alive, 2 dashing), 6 last input seq
## the server applied, 7 lock target slot, 8-14 movement timers, 15 animation,
## 16 class, 17 ability cooldown, 18 hook on, 19-20 hook point, 21 hook time,
## 22 air jumps left, 23 XP per class, 24 class queued for next respawn,
## 25 ability charges, 26 missed-grapple lockout.
func net_state(ack_seq: int) -> Array:
	return [
		global_position.x, global_position.y, velocity.x, velocity.y, facing,
		int(alive) | int(is_dashing()) << 1, ack_seq,
		lock_target.slot if lock_target != null else -1,
		_coyote, _buffer, _wall_lock, _dash_t, _dash_cd, _dash_dir.x, _dash_dir.y,
		PlayerArt.NAMES.find(anim),
		class_id, ability_cd, int(hook_on), hook_point.x, hook_point.y, _hook_t, _air_jumps,
		_xp_list(), pending_class, ability_charges, _ability_lock,
	]


func _xp_list() -> Array:
	var out := []
	for id: int in Loadouts.CHOICES:
		out.append(snappedf(float(class_xp.get(id, 0.0)), 0.01))
	return out


func apply_xp_list(list: Array) -> void:
	for i in mini(list.size(), Loadouts.CHOICES.size()):
		class_xp[Loadouts.CHOICES[i]] = float(list[i])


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
	ability_cd = s[17]
	hook_on = int(s[18]) != 0
	hook_point = Vector2(s[19], s[20])
	_hook_t = s[21]
	_air_jumps = int(s[22])
	if s.size() > 24:
		class_id = int(s[16])
		apply_xp_list(s[23])
		pending_class = int(s[24])
	if s.size() > 26:
		ability_charges = int(s[25])
		_ability_lock = s[26]


## Place a remote (interpolated) player.
func show_remote(pos: Vector2, face: int, dashing: bool, anim_id := 0) -> void:
	anim = PlayerArt.NAMES[clampi(anim_id, 0, PlayerArt.NAMES.size() - 1)]
	if dashing:
		_trail.push_front(global_position)
		if _trail.size() > 8:
			_trail.pop_back()
	elif not _trail.is_empty():
		_trail.pop_back()
	velocity.x = (pos.x - global_position.x) * Engine.physics_ticks_per_second  # for run speed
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
	if _sprite != null:
		_sprite.position = Vector2(0, -2) + visual_offset
		_sprite.flip_h = facing < 0
		var a := PlayerArt.resolve(_sprite.sprite_frames, anim)
		if _sprite.animation != a:
			_sprite.play(a)
		_sprite.speed_scale = clampf(absf(velocity.x) / RUN_SPEED, 0.5, 1.5) if a == "run" else 1.0


func kill(respawn_after: float) -> void:
	alive = false
	respawn_timer = respawn_after
	visible = false
	velocity = Vector2.ZERO
	lock_target = null
	_dash_t = 0.0
	hook_on = false
	pending_ability = false
	_trail.clear()
	_shape.set_deferred("disabled", true)
	if _sprite != null and _sprite.sprite_frames.has_animation("tagged") and get_parent() != null:
		# One-shot "tagged" animation left where we were, since the player hides now.
		var fx := AnimatedSprite2D.new()
		fx.sprite_frames = _sprite.sprite_frames
		fx.material = _sprite.material
		fx.flip_h = _sprite.flip_h
		fx.position = position + _sprite.position
		get_parent().add_child(fx)
		fx.animation_finished.connect(fx.queue_free)
		fx.play("tagged")


func respawn() -> void:
	alive = true
	global_position = spawn_position
	velocity = Vector2.ZERO
	visible = true
	_squash = 0.7
	_shape.set_deferred("disabled", false)
	if _sprite != null and _sprite.sprite_frames.has_animation("respawn"):
		var sf := _sprite.sprite_frames
		_respawn_t = sf.get_frame_count("respawn") / sf.get_animation_speed("respawn")
		anim = "respawn"


func _draw() -> void:
	var col: Color = MatchWorld.TEAM_COLORS[team]
	draw_set_transform(visual_offset)
	for i in _trail.size():
		draw_circle(to_local(_trail[i]), maxf(7.0 - i * 0.7, 2.0), Color(col, 0.35 - i * 0.04))

	var h := SIZE.y * _squash
	var w := SIZE.x / _squash
	var bottom := SIZE.y * 0.5
	var top := bottom - h
	if _sprite != null:
		top = -SIZE.y * 0.5  # sprite art: keep overlays at a fixed height
		w = SIZE.x
	else:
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
