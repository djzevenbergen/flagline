class_name AbilityStick
extends Node2D
## Touch ability button that doubles as an aim stick.
## - Tap: quick-cast (aims at your lock-on target, or the ability's default).
## - Drag out and release: cast where you aimed (the world shows the aim marker).
## - Drag out, come back to the middle and release: cancel.
## - Drag well past the ring: aim straight at the spot under your finger.

const RADIUS := 52.0
const DEADZONE := 18.0
const MAX_DRAG := 90.0
const DIRECT_AIM_DIST := 150.0  # finger this far from the stick aims at the world point under it

## While a finger is aiming, GameScreen reads these.
static var aiming := false
static var aim := Vector2.ZERO

var world: MatchWorld
var _finger := -1
var _drag := Vector2.ZERO
var _was_out := false
var _finger_pos := Vector2.ZERO  # viewport position of the aiming finger
var _direct := false
var _font := ThemeDB.fallback_font


## Drag on the stick (pixels from its center) -> aim offset in the world.
static func aim_for_drag(drag: Vector2, ability: Loadouts.Ability, lv := 1) -> Vector2:
	var len := drag.length()
	if len < DEADZONE:
		return Vector2.ZERO
	var k := clampf((len - DEADZONE) / (MAX_DRAG - DEADZONE), 0.0, 1.0)
	var dir := drag / len
	match ability:
		Loadouts.Ability.TELEPORT:
			return dir * lerpf(24.0, Loadouts.blink_distance(lv), k)
		Loadouts.Ability.HOLOGRAM:
			return dir * lerpf(60.0, Loadouts.HOLOGRAM_MAX_RANGE, k)
		Loadouts.Ability.GRAPPLE:
			return dir * Loadouts.grapple_range(lv)
	return dir * 100.0  # shield / smoke don't aim


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _finger < 0 and t.position.distance_to(global_position) <= RADIUS * 1.2:
			_finger = t.index
			_finger_pos = t.position
			_direct = false
			_drag = Vector2.ZERO
			_was_out = false
			aiming = true
			aim = Vector2.ZERO
			get_viewport().set_input_as_handled()
		elif not t.pressed and t.index == _finger:
			_release()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _finger:
			_finger_pos = d.position
			var raw := d.position - global_position
			_drag = raw.limit_length(MAX_DRAG)
			if _drag.length() >= DEADZONE:
				_was_out = true
			_direct = raw.length() >= DIRECT_AIM_DIST
			aim = _current_aim()
			get_viewport().set_input_as_handled()


func _release() -> void:
	var inside := _drag.length() < DEADZONE
	if inside and _was_out:
		pass  # cancelled
	elif inside:
		PlayerInput.queue_ability(_quick_aim())
	else:
		PlayerInput.queue_ability(_current_aim())
	_finger = -1
	_direct = false
	_drag = Vector2.ZERO
	aiming = false
	aim = Vector2.ZERO


## Stick-style aim near the button; past DIRECT_AIM_DIST, aim at the world
## point under the finger (drag onto where you want to go).
func _current_aim() -> Vector2:
	var p := world.local_player if world != null else null
	if p == null:
		return Vector2.ZERO
	if _direct:
		var world_pos := world.get_canvas_transform().affine_inverse() * _finger_pos
		return world_pos - p.global_position
	return aim_for_drag(_drag, _ability(), p.ability_level())


func _quick_aim() -> Vector2:
	var p := world.local_player if world != null else null
	if p != null and p.lock_target != null and p.lock_target.alive:
		return p.lock_target.global_position - p.global_position
	return Vector2.ZERO  # ability default (forward)


func _ability() -> Loadouts.Ability:
	var p := world.local_player if world != null else null
	return Loadouts.ability(p.class_id) if p != null else Loadouts.Ability.NONE


func _process(_delta: float) -> void:
	var p := world.local_player if world != null else null
	visible = p != null and world.config.game_mode == MatchConfig.GameMode.ULTRA \
		and world.pick_left <= 0.0 and _ability() != Loadouts.Ability.NONE
	if not visible and _finger >= 0:
		_finger = -1
		aiming = false
	queue_redraw()


func _draw() -> void:
	var p := world.local_player if world != null else null
	var ready := p != null and p.ability_ready()
	var cancel := _finger >= 0 and _was_out and _drag.length() < DEADZONE
	var ring := Color(1, 0.4, 0.4, 0.8) if cancel else Color(1, 1, 1, 0.5 if ready else 0.2)
	draw_circle(Vector2.ZERO, RADIUS, Color(1, 1, 1, 0.12 if ready else 0.05))
	draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU, 40, ring, 3.0)
	if p != null and p.max_charges() > 1:
		# Charge pips across the top of the button.
		var mx := p.max_charges()
		var have := mx if p.ability_charges < 0 else p.ability_charges
		for i in mx:
			var x := (i - (mx - 1) * 0.5) * 12.0
			draw_circle(Vector2(x, -RADIUS + 12.0), 4.0, Color(0.5, 1, 0.6, 0.9) if i < have else Color(1, 1, 1, 0.2))
	if p != null and p.ability_cd > 0.0:
		var frac := 1.0 - clampf(p.ability_cd / maxf(Loadouts.cooldown_at(p.class_id, p.ability_level()), 0.01), 0.0, 1.0)
		draw_arc(Vector2.ZERO, RADIUS - 5.0, -PI / 2, -PI / 2 + TAU * frac, 40, Color(0.5, 1, 0.6, 0.7), 4.0)
	if _finger >= 0:
		draw_arc(Vector2.ZERO, MAX_DRAG, 0.0, TAU, 48, Color(1, 1, 1, 0.15), 2.0)
		if _direct:
			var f := _finger_pos - global_position
			draw_line(Vector2.ZERO, f, Color(1, 1, 1, 0.2), 2.0)
			draw_arc(f, 16.0, 0.0, TAU, 24, Color(1, 1, 1, 0.7), 2.0)
		else:
			draw_circle(_drag, 22.0, Color(1, 1, 1, 0.45))
	var label := "X" if cancel else ("ABIL" if p == null else Loadouts.ability_name(p.class_id).to_upper())
	draw_string(_font, Vector2(-RADIUS, 3), label, HORIZONTAL_ALIGNMENT_CENTER, RADIUS * 2, 12, Color(1, 1, 1, 0.85))
	if p != null and not cancel:
		var lv := p.ability_level()
		draw_string(_font, Vector2(-RADIUS, 20), "LV %d" % lv if lv < Loadouts.MAX_LEVEL else "MAX",
			HORIZONTAL_ALIGNMENT_CENTER, RADIUS * 2, 11, Color(1, 0.85, 0.4, 0.9))
