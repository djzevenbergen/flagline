class_name TouchControls
extends CanvasLayer
## On-screen buttons for phones and tablets. They fire the same input
## actions as keyboard and gamepad, and are hidden on non-touch devices.
## The ability button is an AbilityStick (drag to aim).

const RADIUS := 46
# [action, label, corner (0 = bottom-left, 1 = bottom-right), offset from corner]
const BUTTONS := [
	["move_left", "<", 0, Vector2(40, -130)],
	["move_right", ">", 0, Vector2(150, -130)],
	["lock_target", "LOCK", 1, Vector2(-330, -130)],
	["dash", "DASH", 1, Vector2(-220, -170)],
	["jump", "JUMP", 1, Vector2(-120, -120)],
]

var _buttons: Array = []  # [TouchScreenButton, corner, offset]
var world: MatchWorld
var _stick: AbilityStick

## --touch on the command line: show touch controls on desktop and let the mouse act as a finger.
static var forced := false

const STICK_OFFSET := Vector2(-300, -270)


## True when the on-screen controls are showing.
static func active() -> bool:
	return forced or DisplayServer.is_touchscreen_available()


func _ready() -> void:
	layer = 5
	if not (DisplayServer.is_touchscreen_available() or forced):
		visible = false
		return
	var tex := _circle_texture(RADIUS)
	for b: Array in BUTTONS:
		var btn := TouchScreenButton.new()
		btn.texture_normal = tex
		btn.action = b[0]
		btn.passby_press = b[0].begins_with("move")
		btn.visibility_mode = TouchScreenButton.VISIBILITY_ALWAYS if forced else TouchScreenButton.VISIBILITY_TOUCHSCREEN_ONLY
		var label := Label.new()
		label.text = b[1]
		label.size = Vector2(RADIUS * 2, RADIUS * 2)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		btn.add_child(label)
		add_child(btn)
		_buttons.append([btn, b[2], b[3]])
	_stick = AbilityStick.new()
	_stick.world = world
	add_child(_stick)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	for entry: Array in _buttons:
		var corner := Vector2(0, vs.y) if entry[1] == 0 else vs
		(entry[0] as TouchScreenButton).position = corner + (entry[2] as Vector2)
	if _stick != null:
		_stick.position = vs + STICK_OFFSET


static func _circle_texture(r: int) -> ImageTexture:
	var img := Image.create(r * 2, r * 2, false, Image.FORMAT_RGBA8)
	for y in r * 2:
		for x in r * 2:
			var d := Vector2(x - r + 0.5, y - r + 0.5).length()
			var a := 0.0
			if d < r:
				a = 0.18 if d < r - 3 else 0.5
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)
