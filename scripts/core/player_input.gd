class_name PlayerInput
extends RefCounted
## One tick of intent for one player. Humans, bots and (later) network
## clients all produce this; the simulation only ever reads this.

var move := 0.0           # -1..1 (analog on gamepads)
var jump := false         # held
var jump_pressed := false # pressed this tick
var dash_pressed := false
var lock := false         # lock-on held
var ability_pressed := false
var aim := Vector2.ZERO   # offset from the player to the aim point; zero = no aim (use defaults)

const AIM_UNIT := 6.0     # network precision of aim, in pixels (range +-762)

## Set by GameScreen each frame from the mouse or right stick.
static var local_aim := Vector2.ZERO
## Set by GameScreen when the mouse is clicked in the game world (not on UI).
static var mouse_ability := false
## Set when a touch aim stick is released: fire with this exact aim.
static var _queued_aim := Vector2.ZERO
static var _has_queued_aim := false


static func queue_ability(with_aim: Vector2) -> void:
	mouse_ability = true
	_queued_aim = with_aim
	_has_queued_aim = true


static func from_local() -> PlayerInput:
	var i := PlayerInput.new()
	i.move = Input.get_axis("move_left", "move_right")
	i.jump = Input.is_action_pressed("jump")
	i.jump_pressed = Input.is_action_just_pressed("jump")
	i.dash_pressed = Input.is_action_just_pressed("dash")
	i.lock = Input.is_action_pressed("lock_target")
	i.ability_pressed = Input.is_action_just_pressed("ability") or mouse_ability
	mouse_ability = false
	i.aim = local_aim
	if _has_queued_aim:
		i.aim = _queued_aim
		_has_queued_aim = false
	return i


## Same held state, without the one-tick presses (used when an input is late).
func held_copy() -> PlayerInput:
	var i := PlayerInput.new()
	i.move = move
	i.jump = jump
	i.lock = lock
	i.aim = aim
	return i


## Keep presses from an input we are about to drop.
func merge_presses(other: PlayerInput) -> void:
	jump_pressed = jump_pressed or other.jump_pressed
	dash_pressed = dash_pressed or other.dash_pressed
	ability_pressed = ability_pressed or other.ability_pressed


## Compact form for sending over the network.
func pack() -> PackedByteArray:
	var bits := int(jump) | int(jump_pressed) << 1 | int(dash_pressed) << 2 | int(lock) << 3 | int(ability_pressed) << 4
	var ax := clampi(roundi(aim.x / AIM_UNIT), -127, 127)
	var ay := clampi(roundi(aim.y / AIM_UNIT), -127, 127)
	return PackedByteArray([int(round((move + 1.0) * 127.0)), bits, ax & 0xFF, ay & 0xFF])


static func unpack(b: PackedByteArray) -> PlayerInput:
	var i := PlayerInput.new()
	if b.size() < 2:
		return i
	i.move = clampf(b[0] / 127.0 - 1.0, -1.0, 1.0)
	i.jump = b[1] & 1 != 0
	i.jump_pressed = b[1] & 2 != 0
	i.dash_pressed = b[1] & 4 != 0
	i.lock = b[1] & 8 != 0
	i.ability_pressed = b[1] & 16 != 0
	if b.size() >= 4:
		var ax := b[2] - 256 if b[2] > 127 else b[2]
		var ay := b[3] - 256 if b[3] > 127 else b[3]
		i.aim = Vector2(ax, ay) * AIM_UNIT
	return i
