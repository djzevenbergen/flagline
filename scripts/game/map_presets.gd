class_name MapPresets
extends RefCounted
## Fixed, hand-styled maps: one home map per character. Story mode plays a
## stage on its boss's map, and every preset can be picked for offline and
## online matches.
##
## Each preset is saved as a level file in res://maps/<id>.json, so it is
## exactly the same every time and you can open it in the level editor,
## change it and save it back ("Save preset" in the editor). If a file is
## missing it is regenerated from the seed and style below.
## Regenerate all files: godot --headless -s tools/make_maps.gd [-- --force]

const DIR := "res://maps"

## id -> seed + generator style (see LevelGenerator.DEFAULT_STYLE). The id is
## also the visual theme (MapThemes) and the character whose home map it is.
const PRESETS := {
	"blink": {"seed": 7101, "style": {
		"flag_height": 2, "flag_x": 5, "towers": 0, "water": 0, "pillars": [1, 2],
		"platform_len": [2, 5], "platform_gap": [4, 8], "hanging": [0, 1]}},
	"warden": {"seed": 7202, "style": {
		"flag_height": 1, "flag_x": 6, "towers": [2, 3], "tower_height": [7, 9],
		"pillars": [3, 5], "thick_chance": 0.5, "water": 0, "tunnels_through": 1}},
	"smoke": {"seed": 7303, "style": {
		"flag_height": 0, "flag_x": 7, "water": [3, 4], "water_width": [4, 8], "water_deep": 0.5,
		"floor_step": 1, "towers": [0, 1], "hanging": [1, 2], "tunnels_under": 1, "tunnel_water": 1.0}},
	"phantom": {"seed": 7404, "style": {
		"flag_height": 1, "flag_x": 3, "platform_len": [4, 6], "platform_gap": [3, 4],
		"hanging": [2, 3], "towers": [0, 1], "water": [0, 1], "tunnels_over": [1, 2]}},
	"climber": {"seed": 7505, "style": {
		"flag_height": 2, "flag_x": 4, "floor_step": 3, "floor_max": 10, "towers": [2, 3],
		"tower_height": [8, 9], "hanging": 0, "water": 0}},
	"grappler": {"seed": 7606, "style": {
		"flag_height": 1, "flag_x": 8, "hanging": [3, 4], "towers": 1, "platform_gap": [6, 10],
		"layer_step": 5, "water": 1, "water_deep": 1.0, "tunnels_under": 1}},
	"leaper": {"seed": 7707, "style": {
		"flag_height": 2, "flag_x": 8, "platform_len": [2, 4], "platform_gap": [5, 8],
		"water": 1, "water_deep": 0.0, "towers": 1}},
}


static func ids() -> Array:
	return PRESETS.keys()


static func title(id: String) -> String:
	return String(MapThemes.get_theme(id)["name"])


## The home map of a character (its preset id).
static func for_character(class_id: int) -> String:
	var id := Loadouts.class_name_of(class_id).to_lower()
	return id if PRESETS.has(id) else PRESETS.keys()[0]


static func path(id: String) -> String:
	return "%s/%s.json" % [DIR, id]


## Build a preset from its seed and style (what tools/make_maps.gd saves).
static func generate(id: String) -> LevelData:
	var p: Dictionary = PRESETS[id]
	var level := LevelGenerator.generate(int(p["seed"]), p["style"])
	level.theme = id
	level.title = title(id)
	return level


## The saved preset (or a freshly generated one if the file is missing).
static func load_preset(id: String) -> LevelData:
	if not PRESETS.has(id):
		return null
	var file := path(id)
	if FileAccess.file_exists(file):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
		if parsed is Dictionary:
			var level := LevelData.from_dict(parsed)
			if level.theme == "":
				level.theme = id
			if level.title == "":
				level.title = title(id)
			return level
	return generate(id)


## Write a preset file (only works when running from the project folder,
## not in an exported game).
static func save_preset(id: String, level: LevelData) -> Error:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var f := FileAccess.open(path(id), FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(level.to_dict(), "\t"))
	return OK


## The level a match config asks for. CUSTOM levels are loaded by the caller.
static func level_for_config(cfg: MatchConfig) -> LevelData:
	if cfg.map_kind == MatchConfig.MapKind.PRESET and PRESETS.has(cfg.preset_id):
		return load_preset(cfg.preset_id)
	return LevelGenerator.generate(cfg.seed_value)
