extends Node
## Registers every input action in code, so keyboard, gamepad and touch
## (see TouchControls) all share one set of action names on every platform.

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
}

const PAD_BUTTONS := {
	"move_left": [JOY_BUTTON_DPAD_LEFT],
	"move_right": [JOY_BUTTON_DPAD_RIGHT],
	"jump": [JOY_BUTTON_A],
	"dash": [JOY_BUTTON_X],
	"lock_target": [JOY_BUTTON_RIGHT_SHOULDER],
	"regenerate": [JOY_BUTTON_BACK],
	"push_to_talk": [JOY_BUTTON_LEFT_SHOULDER],
	"voice_channel": [JOY_BUTTON_DPAD_UP],
	"pause": [JOY_BUTTON_START],
}

# action -> [axis, direction]
const PAD_AXES := {
	"move_left": [JOY_AXIS_LEFT_X, -1.0],
	"move_right": [JOY_AXIS_LEFT_X, 1.0],
	"lock_target": [JOY_AXIS_TRIGGER_RIGHT, 1.0],
}


func _ready() -> void:
	for action: String in KEYS:
		_ensure(action)
		for key: Key in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action: String in PAD_BUTTONS:
		_ensure(action)
		for button: JoyButton in PAD_BUTTONS[action]:
			var ev := InputEventJoypadButton.new()
			ev.button_index = button
			InputMap.action_add_event(action, ev)
	for action: String in PAD_AXES:
		_ensure(action)
		var ev := InputEventJoypadMotion.new()
		ev.axis = PAD_AXES[action][0]
		ev.axis_value = PAD_AXES[action][1]
		InputMap.action_add_event(action, ev)


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.25)
