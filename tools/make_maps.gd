extends SceneTree
## Writes the preset maps (MapPresets.PRESETS) to res://maps/<id>.json.
## Existing files are kept (they may have been edited) unless you pass --force.
##
## Usage: godot --headless -s tools/make_maps.gd [-- --force]


func _init() -> void:
	var force := "--force" in OS.get_cmdline_user_args()
	for id: String in MapPresets.ids():
		if FileAccess.file_exists(MapPresets.path(id)) and not force:
			print("skip %s (already saved; use --force to regenerate)" % id)
			continue
		var level := MapPresets.generate(id)
		var ok := LevelGenerator.is_playable(level)
		var water := 0
		for t in level.tiles:
			water += 1 if t == LevelData.WATER else 0
		MapPresets.save_preset(id, level)
		print("wrote %s: %s  flag %s  water tiles %d  %s" % [MapPresets.path(id), level.title,
			level.flag_cells[0], water, "OK" if ok else "NOT PLAYABLE"])
	quit()
