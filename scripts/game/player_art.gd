class_name PlayerArt
extends RefCounted
## Loads sprite strips. Each character has its own folder,
## assets/sprites/characters/<name>/ (e.g. characters/grappler/); Classic mode
## and any character without art use assets/sprites/player/.
##
## Each animation is one horizontal strip of 32x32 frames named
## player_<animation>.png (frame count = width / 32). Missing animations fall
## back to a similar one, and if there's no idle strip at all the player is
## drawn with the built-in shapes instead.

const DIR := "res://assets/sprites/player"
const CHARACTER_DIR := "res://assets/sprites/characters"
const FRAME := Vector2i(32, 32)

## name -> [fps, loops]
const ANIMS := {
	"idle": [8.0, true],
	"run": [14.0, true],
	"jump_rise": [10.0, true],
	"jump_peak": [10.0, false],
	"fall": [10.0, true],
	"land": [18.0, false],
	"wall_slide": [10.0, true],
	"wall_jump": [16.0, false],
	"dash": [18.0, true],
	"tagged": [14.0, false],
	"respawn": [14.0, false],
	"climb": [12.0, true],
	"grapple": [12.0, true],
}

## Order matters: the index is what gets sent over the network.
const NAMES: Array[String] = ["idle", "run", "jump_rise", "jump_peak", "fall", "land",
	"wall_slide", "wall_jump", "dash", "tagged", "respawn", "climb", "grapple"]

## If an animation isn't drawn yet, use this one instead.
const FALLBACK := {
	"run": "idle", "jump_rise": "fall", "jump_peak": "jump_rise", "fall": "idle",
	"land": "idle", "wall_slide": "fall", "wall_jump": "jump_rise", "dash": "run",
	"climb": "wall_slide", "grapple": "jump_rise",
}

static var _cache := {}  # character id -> SpriteFrames (or null: draw built-in shapes)
static var _materials := {}


## Folder for a character's art, e.g. res://assets/sprites/characters/grappler
static func character_dir(id: int) -> String:
	return "%s/%s" % [CHARACTER_DIR, Loadouts.class_name_of(id).to_lower()]


## The character's animations, or null if there is no art at all.
static func frames(id := 0) -> SpriteFrames:
	if _cache.has(id):
		return _cache[id]
	var sf: SpriteFrames = null
	if id != Loadouts.Id.RUNNER:
		sf = _load_dir(character_dir(id))
	if sf == null:
		sf = _load_dir(DIR)
	_cache[id] = sf
	return sf


static func _load_dir(dir: String) -> SpriteFrames:
	var sf := SpriteFrames.new()
	sf.remove_animation("default")
	for anim_name: String in ANIMS:
		var path := "%s/player_%s.png" % [dir, anim_name]
		if not ResourceLoader.exists(path):
			continue
		var tex: Texture2D = load(path)
		var count := maxi(int(tex.get_width()) / FRAME.x, 1)
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, ANIMS[anim_name][0])
		sf.set_animation_loop(anim_name, ANIMS[anim_name][1])
		for i in count:
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(i * FRAME.x, 0, FRAME.x, FRAME.y)
			sf.add_frame(anim_name, atlas)
	return sf if sf.has_animation("idle") else null


## The animation to actually play for a wanted one (following fallbacks).
static func resolve(sf: SpriteFrames, wanted: String) -> String:
	var a := wanted
	for i in 6:
		if sf.has_animation(a):
			return a
		a = FALLBACK.get(a, "idle")
	return "idle"


static func team_material(team: int) -> ShaderMaterial:
	if not _materials.has(team):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/team_recolor.gdshader")
		m.set_shader_parameter("team_color", MatchWorld.TEAM_COLORS[team])
		_materials[team] = m
	return _materials[team]
