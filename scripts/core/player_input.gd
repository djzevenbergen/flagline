class_name PlayerInput
extends RefCounted
## One tick of intent for one player. Humans, bots and (later) network
## clients all produce this; the simulation only ever reads this.

var move := 0.0           # -1..1 (analog on gamepads)
var jump := false         # held
var jump_pressed := false # pressed this tick
var dash_pressed := false
var lock := false         # lock-on held


static func from_local() -> PlayerInput:
	var i := PlayerInput.new()
	i.move = Input.get_axis("move_left", "move_right")
	i.jump = Input.is_action_pressed("jump")
	i.jump_pressed = Input.is_action_just_pressed("jump")
	i.dash_pressed = Input.is_action_just_pressed("dash")
	i.lock = Input.is_action_pressed("lock_target")
	return i


## Same held state, without the one-tick presses (used when an input is late).
func held_copy() -> PlayerInput:
	var i := PlayerInput.new()
	i.move = move
	i.jump = jump
	i.lock = lock
	return i


## Keep presses from an input we are about to drop.
func merge_presses(other: PlayerInput) -> void:
	jump_pressed = jump_pressed or other.jump_pressed
	dash_pressed = dash_pressed or other.dash_pressed


## Compact form for sending over the network.
func pack() -> PackedByteArray:
	var bits := int(jump) | int(jump_pressed) << 1 | int(dash_pressed) << 2 | int(lock) << 3
	return PackedByteArray([int(round((move + 1.0) * 127.0)), bits])


static func unpack(b: PackedByteArray) -> PlayerInput:
	var i := PlayerInput.new()
	if b.size() < 2:
		return i
	i.move = clampf(b[0] / 127.0 - 1.0, -1.0, 1.0)
	i.jump = b[1] & 1 != 0
	i.jump_pressed = b[1] & 2 != 0
	i.dash_pressed = b[1] & 4 != 0
	i.lock = b[1] & 8 != 0
	return i
