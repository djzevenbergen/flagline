extends SceneTree
## Writes PLACEHOLDER sprite strips for every character into
##   assets/sprites/characters/<name>/player_<animation>.png
## They are meant to be opened in Pixelorama and redrawn. Same format as
## docs/ASSETS.md: 32x32 frames in one horizontal strip, facing right, feet on
## the bottom row, body in the four reserved team greys (recoloured per team);
## each character's accent colours are left alone by the team shader.
##
## Usage: godot --headless -s tools/make_character_art.gd [-- --force]
## Without --force, a character folder that already has art is skipped, so
## your drawings are never overwritten.

const SH := Color8(90, 90, 90)      # team shadow
const MID := Color8(138, 138, 138)  # team mid
const LT := Color8(180, 180, 180)   # team light
const HI := Color8(220, 220, 220)   # team highlight
const INK := Color("0b0e17")

# name, visor, accent, accent dark (palette colours from assets_src/palettes/flagline.gpl)
const CHARACTERS := {
	"blink": [Color("9b5de5"), Color("9b5de5"), Color("4b2e6b")],
	"warden": [Color("ffd166"), Color("c9a227"), Color("ffd166")],
	"smoke": [Color("7bd389"), Color("7bd389"), Color("3e7c59")],
	"phantom": [Color("7df9ff"), Color("2ec4b6"), Color("7df9ff")],
	"climber": [Color("d8c3a5"), Color("8d6a5a"), Color("4a3a3a")],
	"grappler": [Color("ef476f"), Color("ef476f"), Color("8c2f4a")],
	"leaper": [Color("2ec4b6"), Color("ffd166"), Color("c9a227")],
}

# animation -> frame count (matches PlayerArt.ANIMS)
const FRAMES := {
	"idle": 4, "run": 6, "jump_rise": 2, "jump_peak": 2, "fall": 2, "land": 3,
	"wall_slide": 2, "wall_jump": 3, "dash": 3, "tagged": 6, "respawn": 6,
	"climb": 4, "grapple": 2,
}

var _img: Image
var _ox := 0  # x of the current frame in the strip


func _init() -> void:
	var force := "--force" in OS.get_cmdline_user_args()
	var root := ProjectSettings.globalize_path("res://assets/sprites/characters/")
	DirAccess.make_dir_recursive_absolute(root)
	for ch: String in CHARACTERS:
		var dir := root + ch + "/"
		if FileAccess.file_exists(dir + "player_idle.png") and not force:
			print("skip %s (already has art; use --force to overwrite)" % ch)
			continue
		DirAccess.make_dir_recursive_absolute(dir)
		for anim: String in FRAMES:
			var n: int = FRAMES[anim]
			_img = Image.create(32 * n, 32, false, Image.FORMAT_RGBA8)
			for i in n:
				_ox = i * 32
				_frame(ch, anim, i, n)
			_img.save_png(dir + "player_%s.png" % anim)
		print("wrote %s" % dir)
	quit()


# --- Poses ---------------------------------------------------------------------

func _frame(ch: String, anim: String, i: int, n: int) -> void:
	var p := {"bob": 0, "lean": 0, "fl": [0, 0], "bl": [0, 0], "fa": "down", "ba": "down", "lines": false}
	match anim:
		"idle":
			p.bob = [0, 0, 1, 1][i]
		"run":
			p.fl = [[3, 0], [2, 1], [0, 2], [-2, 1], [-1, 0], [1, 0]][i]
			p.bl = [[-3, 1], [-2, 0], [0, 0], [2, 0], [1, 1], [-1, 2]][i]
			p.bob = [0, 1, 1, 0, 1, 1][i]
			p.lean = 1
			p.fa = "forward" if i < 3 else "down"
			p.ba = "down" if i < 3 else "back"
		"jump_rise":
			p.fl = [1, 3]
			p.bl = [-1, 3]
			p.fa = "up" if i == 0 else "diag"
			p.ba = "up"
		"jump_peak":
			p.fl = [1, 2]
			p.bl = [-1, 2]
			p.fa = "forward"
			p.ba = "back"
		"fall":
			p.fl = [1 if i == 0 else 0, 0]
			p.bl = [-1 if i == 0 else 0, 1]
			p.fa = "up" if i == 0 else "diag"
			p.ba = "up"
		"land":
			p.bob = [3, 2, 1][i]
			p.fl = [2, 0]
			p.bl = [-2, 0]
		"wall_slide":
			p.bob = i
			p.fa = "wall"
			p.fl = [2, 1]
		"wall_jump":
			p.lean = -2 + i
			p.fl = [3, 2]
			p.bl = [-3, 1]
			p.fa = "back"
			p.ba = "up"
		"dash":
			p.lean = 3
			p.bob = 1
			p.fl = [-1, 1]
			p.bl = [-3, 2]
			p.fa = "back"
			p.ba = "back"
			p.lines = true
		"climb":
			p.fa = "wall_up" if i % 2 == 0 else "wall"
			p.ba = "up" if i % 2 == 1 else "down"
			p.fl = [2, 2 if i % 2 == 0 else 0]
			p.bl = [0, 0 if i % 2 == 0 else 2]
			p.bob = i % 2
		"grapple":
			p.fa = "diag"
			p.ba = "back"
			p.fl = [-1, 2]
			p.bl = [-2, 3 - i]
		"tagged", "respawn":
			pass
	_body(ch, p)
	if anim == "tagged":
		_dissolve(i, n)
	elif anim == "respawn":
		_materialize(i, n)


## The whole character for one pose.
func _body(ch: String, p: Dictionary) -> void:
	var colors: Array = CHARACTERS[ch]
	var visor: Color = colors[0]
	var b: int = p.bob
	var l: int = p.lean
	if p.lines:
		for y in [12, 17, 22]:
			for x in range(1, 7):
				_px(x - (y % 3), y + b, Color(1, 1, 1, 0.35))
	_back_feature(ch, colors, b, l)
	_arm(p.ba, b, l, true)
	# Legs: back leg darker, front leg lighter.
	_leg(12 + p.bl[0], p.bl[1], SH)
	_leg(16 + p.fl[0], p.fl[1], MID)
	# Torso
	_rect(11 + l, 15 + b, 10, 11 - b, MID)
	_rect(11 + l, 15 + b, 1, 11 - b, SH)
	_rect(20 + l, 15 + b, 1, 11 - b, LT)
	_rect(12 + l, 15 + b, 8, 1, LT)
	# Head (rounded)
	_rect(11 + l, 5 + b, 10, 10, LT)
	for c in [Vector2i(11, 5), Vector2i(20, 5), Vector2i(11, 14), Vector2i(20, 14)]:
		_clear(c.x + l, c.y + b)
	_rect(11 + l, 6 + b, 1, 8, SH)
	_rect(12 + l, 14 + b, 8, 1, SH)
	_rect(13 + l, 6 + b, 3, 1, HI)
	_rect(12 + l, 7 + b, 1, 2, HI)
	# Visor
	_rect(16 + l, 8 + b, 5, 3, visor)
	_rect(16 + l, 11 + b, 5, 1, INK)
	_px(19 + l, 9 + b, Color(1, 1, 1, 0.9))
	_head_feature(ch, colors, b, l)
	_arm(p.fa, b, l, false)
	_front_feature(ch, colors, p.fa, b, l)


func _leg(x: int, lift: int, col: Color) -> void:
	var top := 25
	var bottom := 31 - lift
	_rect(x, top, 3, bottom - top + 1, col)
	_rect(x, bottom, 4, 1, SH)


## Arm shapes. Back arm is drawn behind the torso in the shadow grey.
func _arm(mode: String, b: int, l: int, back: bool) -> void:
	var col := SH if back else LT
	var x := (10 if back else 20) + l
	match mode:
		"down":
			_rect(x, 16 + b, 2, 6, col)
		"forward":
			_rect(x, 17 + b, 6, 2, col)
		"back":
			_rect(x - 5, 17 + b, 6, 2, col)
		"up":
			_rect(x, 9 + b, 2, 7, col)
		"diag":
			for k in 6:
				_rect(x + k, 16 + b - k, 2, 2, col)
		"wall":
			_rect(x + 1, 13 + b, 2, 6, col)
		"wall_up":
			_rect(x + 1, 6 + b, 2, 9, col)


# --- Character features (accent colours, not recoloured by team) ----------------

func _back_feature(ch: String, colors: Array, b: int, l: int) -> void:
	match ch:
		"climber":  # backpack
			_rect(7 + l, 16 + b, 4, 8, colors[1])
			_rect(7 + l, 16 + b, 4, 1, colors[2])
			_rect(8 + l, 19 + b, 2, 1, colors[2])
		"grappler":  # rope coil
			for a in 12:
				var v := Vector2(cos(a * TAU / 12), sin(a * TAU / 12)) * 3.0
				_px(9 + l + roundi(v.x), 20 + b + roundi(v.y), colors[2])
		"smoke":  # scarf tail
			_rect(6 + l, 16 + b, 5, 2, colors[1])
			_px(5 + l, 17 + b + (b % 2), colors[2])
		"phantom":  # afterimage
			for y in range(6, 26):
				if (y + b) % 2 == 0:
					_px(8 + l, y + b, Color(colors[1], 0.45))


func _head_feature(ch: String, colors: Array, b: int, l: int) -> void:
	match ch:
		"blink":  # pointed hood
			_rect(11 + l, 4 + b, 6, 1, colors[2])
			_px(10 + l, 3 + b, colors[2])
			_px(9 + l, 2 + b, colors[1])
		"warden":  # crest
			_rect(13 + l, 4 + b, 6, 1, colors[1])
			_rect(15 + l, 2 + b, 2, 2, colors[2])
		"smoke":  # scarf around the neck
			_rect(11 + l, 14 + b, 10, 2, colors[1])
			_rect(11 + l, 15 + b, 10, 1, colors[2])
		"phantom":  # antenna
			_rect(14 + l, 2 + b, 1, 3, colors[1])
			_px(14 + l, 1 + b, colors[2])
		"leaper":  # fins
			_px(12 + l, 3 + b, colors[1])
			_rect(12 + l, 4 + b, 2, 1, colors[1])
			_px(18 + l, 4 + b, colors[2])
		"climber":  # goggles strap
			_rect(11 + l, 8 + b, 5, 1, colors[2])


func _front_feature(ch: String, colors: Array, arm: String, b: int, l: int) -> void:
	var hand := _hand(arm, b, l)
	match ch:
		"warden":  # round shield on the arm
			var c := Vector2(22 + l, 20 + b)
			for y in range(-4, 5):
				for x in range(-3, 4):
					if Vector2(x * 1.2, y).length() <= 4.2:
						_px(c.x + x, c.y + y, colors[2] if Vector2(x, y).length() < 1.6 else colors[1])
		"grappler":  # hook launcher on the hand
			_rect(hand.x - 1, hand.y - 1, 3, 3, Color("6b7499"))
			_px(hand.x + 2, hand.y, colors[1])
			_px(hand.x + 2, hand.y - 1, colors[1])
		"climber":  # claws
			_px(hand.x + 2, hand.y - 1, Color("f4f6ff"))
			_px(hand.x + 2, hand.y + 1, Color("f4f6ff"))
		"leaper":  # spring boots
			_rect(11 + l, 30, 10, 2, colors[1])
			_rect(11 + l, 30, 10, 1, colors[2])
		"blink":  # spark in the hand
			_px(hand.x + 2, hand.y - 1, Color("ffd166"))
			_px(hand.x + 3, hand.y - 2, Color(1, 1, 1, 0.8))


func _hand(arm: String, b: int, l: int) -> Vector2i:
	match arm:
		"forward":
			return Vector2i(26 + l, 17 + b)
		"up":
			return Vector2i(21 + l, 8 + b)
		"diag":
			return Vector2i(26 + l, 10 + b)
		"back":
			return Vector2i(14 + l, 17 + b)
		"wall", "wall_up":
			return Vector2i(22 + l, 13 + b)
	return Vector2i(21 + l, 22 + b)


# --- Effects ---------------------------------------------------------------------

## Tagged: flash white, then break apart and drift up.
func _dissolve(i: int, n: int) -> void:
	for y in 32:
		for x in 32:
			var c := _img.get_pixel(_ox + x, y)
			if c.a == 0.0:
				continue
			if i < 2:
				_img.set_pixel(_ox + x, y, HI)
			elif ((x * 7 + y * 13) % 5) < i - 1:
				_img.set_pixel(_ox + x, y, Color(0, 0, 0, 0))
	if i >= 2:
		var shifted := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		shifted.blit_rect(_img, Rect2i(_ox, 0, 32, 32), Vector2i(0, -(i - 1)))
		_img.fill_rect(Rect2i(_ox, 0, 32, 32), Color(0, 0, 0, 0))
		_img.blit_rect(shifted, Rect2i(0, 0, 32, 32), Vector2i(_ox, 0))


## Respawn: built from the feet up with a bright scan line.
func _materialize(i: int, n: int) -> void:
	var line := 31 - int((i + 1) * 28.0 / n)
	for y in range(0, line):
		for x in 32:
			_img.set_pixel(_ox + x, y, Color(0, 0, 0, 0))
	if i < n - 1:
		for x in range(8, 24):
			_px(x, line, HI)


# --- Pixel helpers -----------------------------------------------------------------

func _px(x: int, y: int, c: Color) -> void:
	if x < 0 or x >= 32 or y < 0 or y >= 32:
		return
	if c.a < 1.0:
		c = _img.get_pixel(_ox + x, y).blend(c)
	_img.set_pixel(_ox + x, y, c)


func _rect(x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			_px(xx, yy, c)


func _clear(x: int, y: int) -> void:
	if x >= 0 and x < 32 and y >= 0 and y < 32:
		_img.set_pixel(_ox + x, y, Color(0, 0, 0, 0))
