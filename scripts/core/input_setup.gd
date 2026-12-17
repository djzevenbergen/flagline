extends Node
## Registers every input action in code, so keyboard, gamepad and touch
## (see TouchControls) all share one set of action names on every platform.
##
## Also makes every menu work with a controller: A confirms, B goes back,
## and whenever you're using a pad and nothing has focus, the first button
## of the menu on top gets it (d-pad / left stick then move between buttons).

## True while the last input came from a controller (HUD shows pad hints).
var using_pad := false

## Buttons B presses when the menu on top has one (first match wins).
const BACK_TEXTS := ["Back", "Resume", "Cancel", "Close", "Done"]

const KEYS := {
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE, KEY_W, KEY_UP],
	"dash": [KEY_K, KEY_SHIFT],
	"lock_target": [KEY_L],
	"regenerate": [KEY_R],
	"push_to_talk": [KEY_V],
	"voice_channel": [KEY_B],
	"pause": [KEY_ESCAPE],
	"ability": [KEY_E],
	"change_class": [KEY_C],
}

## Controller buttons that can't be rebound (moving and pausing).
const PAD_FIXED := {
	"move_left": [JOY_BUTTON_DPAD_LEFT],
	"move_right": [JOY_BUTTON_DPAD_RIGHT],
	"pause": [JOY_BUTTON_START],
}

# action -> [axis, direction]
const PAD_AXES := {
	"move_left": [JOY_AXIS_LEFT_X, -1.0],
	"move_right": [JOY_AXIS_LEFT_X, 1.0],
}

## Actions you can rebind in Settings > Controller, in display order.
const REMAPPABLE := ["jump", "dash", "ability", "lock_target", "push_to_talk", "voice_channel", "change_class", "regenerate"]
const ACTION_NAMES := {
	"jump": "Jump", "dash": "Dash", "ability": "Ability", "lock_target": "Lock on (hold)",
	"push_to_talk": "Push to talk", "voice_channel": "Switch voice channel",
	"change_class": "Change character", "regenerate": "New map (offline)",
}

## Buttons you can bind. Triggers are axes, so they get negative ids.
const TRIGGER_LEFT := -1
const TRIGGER_RIGHT := -2
const PAD_CODES := {
	"a": JOY_BUTTON_A, "b": JOY_BUTTON_B, "x": JOY_BUTTON_X, "y": JOY_BUTTON_Y,
	"lb": JOY_BUTTON_LEFT_SHOULDER, "rb": JOY_BUTTON_RIGHT_SHOULDER,
	"lt": TRIGGER_LEFT, "rt": TRIGGER_RIGHT,
	"ls": JOY_BUTTON_LEFT_STICK, "rs": JOY_BUTTON_RIGHT_STICK,
	"dup": JOY_BUTTON_DPAD_UP, "ddown": JOY_BUTTON_DPAD_DOWN, "back": JOY_BUTTON_BACK,
}
const PAD_LABELS := {
	"a": "A", "b": "B", "x": "X", "y": "Y", "lb": "LB", "rb": "RB", "lt": "LT", "rt": "RT",
	"ls": "Left stick click", "rs": "Right stick click",
	"dup": "D-pad up", "ddown": "D-pad down", "back": "Select",
}

## Ready-made layouts. The first one is the default.
const PAD_LAYOUTS := {
	"Shoulders": {"jump": "a", "dash": "lb", "ability": "rb", "lock_target": "rt", "push_to_talk": "lt",
		"voice_channel": "dup", "change_class": "ddown", "regenerate": "back"},
	"Face buttons": {"jump": "a", "dash": "x", "ability": "y", "lock_target": "rb", "push_to_talk": "lb",
		"voice_channel": "dup", "change_class": "ddown", "regenerate": "back"},
}

## Current controller layout: action -> code from PAD_CODES.
var pad_bindings := {}

var _capture := Callable()  # set while Settings waits for "press a button"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # menus also work while the game is paused
	_add_pad_button("ui_accept", JOY_BUTTON_A)
	_add_pad_button("ui_cancel", JOY_BUTTON_B)
	for action: String in KEYS:
		_ensure(action)
		for key: Key in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action: String in PAD_FIXED:
		_ensure(action)
		for button: JoyButton in PAD_FIXED[action]:
			var ev := InputEventJoypadButton.new()
			ev.button_index = button
			InputMap.action_add_event(action, ev)
	for action: String in PAD_AXES:
		_ensure(action)
		var ev := InputEventJoypadMotion.new()
		ev.axis = PAD_AXES[action][0]
		ev.axis_value = PAD_AXES[action][1]
		InputMap.action_add_event(action, ev)
	set_pad_bindings(Settings.pad_bindings)


## Use these controller bindings (missing actions get the default layout).
func set_pad_bindings(bindings: Dictionary) -> void:
	var b: Dictionary = default_layout().duplicate()
	for action: String in bindings:
		if action in REMAPPABLE and PAD_CODES.has(bindings[action]):
			b[action] = bindings[action]
	pad_bindings = b
	for action: String in REMAPPABLE:
		_ensure(action)
		for e in InputMap.action_get_events(action):
			if e is InputEventJoypadButton or e is InputEventJoypadMotion:
				InputMap.action_erase_event(action, e)
		var code: int = PAD_CODES[b[action]]
		if code < 0:
			var m := InputEventJoypadMotion.new()
			m.axis = JOY_AXIS_TRIGGER_LEFT if code == TRIGGER_LEFT else JOY_AXIS_TRIGGER_RIGHT
			m.axis_value = 1.0
			InputMap.action_add_event(action, m)
		else:
			var ev := InputEventJoypadButton.new()
			ev.button_index = code as JoyButton
			InputMap.action_add_event(action, ev)


static func default_layout() -> Dictionary:
	return PAD_LAYOUTS[PAD_LAYOUTS.keys()[0]]


## Bind one action; whatever had that button before gets this action's old one.
func bind(action: String, code: String) -> void:
	var b := pad_bindings.duplicate()
	for other: String in b:
		if other != action and b[other] == code:
			b[other] = b[action]
	b[action] = code
	set_pad_bindings(b)


## Name of the layout the bindings match, or "" if they're custom.
func layout_name() -> String:
	for n: String in PAD_LAYOUTS:
		if PAD_LAYOUTS[n] == pad_bindings:
			return n
	return ""


## Button label for an action, e.g. "LB".
func pad_label(action: String) -> String:
	return PAD_LABELS.get(pad_bindings.get(action, ""), "?")


## Call on_done(code) with the next controller button pressed ("" if
## cancelled with Start or Escape). Nothing else sees that press.
func capture_next(on_done: Callable) -> void:
	_capture = on_done


func capturing() -> bool:
	return _capture.is_valid()


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.25)


func _add_pad_button(action: String, button: JoyButton) -> void:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and e.button_index == button:
			return
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


func _input(event: InputEvent) -> void:
	if _capture.is_valid() and _try_capture(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		using_pad = true
	elif event is InputEventKey or event is InputEventMouseButton \
			or (event is InputEventMouseMotion and event.relative.length() > 3.0) or event is InputEventScreenTouch:
		using_pad = false


## Returns true if the event belongs to the capture (and swallows it).
func _try_capture(event: InputEvent) -> bool:
	var code := ""
	if event is InputEventJoypadButton:
		if not event.pressed:
			return true
		if event.button_index == JOY_BUTTON_START:
			code = "cancel"
		else:
			for c: String in PAD_CODES:
				if PAD_CODES[c] == event.button_index:
					code = c
			if code == "":
				return true  # d-pad left/right etc. can't be bound
	elif event is InputEventJoypadMotion:
		if event.axis == JOY_AXIS_TRIGGER_LEFT and event.axis_value > 0.6:
			code = "lt"
		elif event.axis == JOY_AXIS_TRIGGER_RIGHT and event.axis_value > 0.6:
			code = "rt"
		else:
			return true
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		code = "cancel"
	else:
		return event is InputEventKey
	var done := _capture
	_capture = Callable()
	done.call("" if code == "cancel" else code)
	return true


func _unhandled_input(event: InputEvent) -> void:
	# B = back (Escape keeps its own meaning: the pause menu).
	if event is InputEventJoypadButton and event.is_action_pressed("ui_cancel"):
		var buttons := _menu_buttons()
		for text: String in BACK_TEXTS:
			for b: BaseButton in buttons:
				if b is Button and (b as Button).text == text:
					get_viewport().set_input_as_handled()
					b.pressed.emit()
					return


func _process(_delta: float) -> void:
	if not using_pad:
		return
	var owner := get_viewport().gui_get_focus_owner()
	var buttons := _menu_buttons()
	if buttons.is_empty():
		return
	# Refocus when nothing has focus, or a menu opened on top of the focused one.
	if owner == null or not owner.is_visible_in_tree() or _layer_of(owner) < _layer_of(buttons[0]):
		buttons[0].grab_focus()


## Focusable, visible buttons/sliders of the menu drawn on top (the highest
## canvas layer that has any), in tree order.
func _menu_buttons() -> Array[Control]:
	var best_layer := -1000000
	var out: Array[Control] = []
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for i in range(n.get_child_count() - 1, -1, -1):
			stack.append(n.get_child(i))
		if not (n is BaseButton or n is Range) or not (n as Control).is_visible_in_tree():
			continue
		var c := n as Control
		if c.focus_mode == Control.FOCUS_NONE or (c is BaseButton and (c as BaseButton).disabled):
			continue
		var layer := _layer_of(c)
		if layer > best_layer:
			best_layer = layer
			out.clear()
		if layer == best_layer:
			out.append(c)
	return out


static func _layer_of(n: Node) -> int:
	while n != null:
		if n is CanvasLayer:
			return (n as CanvasLayer).layer
		n = n.get_parent()
	return 0
