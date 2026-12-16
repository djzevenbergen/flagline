class_name LevelStore
extends RefCounted
## Saves and loads player-built levels (JSON in user://levels) and checks
## that a level is playable.

const DIR := "user://levels"


static func list() -> PackedStringArray:
	var names := PackedStringArray()
	var dir := DirAccess.open(DIR)
	if dir == null:
		return names
	for f in dir.get_files():
		if f.ends_with(".json"):
			names.append(f.trim_suffix(".json"))
	names.sort()
	return names


static func sanitize(level_name: String) -> String:
	var out := ""
	for ch in level_name.strip_edges().substr(0, 32):
		out += ch if (ch.is_valid_identifier() or ch.is_valid_int() or ch == "-") else "_"
	return out


static func save(level_name: String, level: LevelData) -> Error:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open("%s/%s.json" % [DIR, sanitize(level_name)], FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(level.to_dict()))
	return OK


static func load_level(level_name: String) -> LevelData:
	var path := "%s/%s.json" % [DIR, sanitize(level_name)]
	if not FileAccess.file_exists(path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return LevelData.from_dict(parsed)
	return null


## Empty string if the level is playable, otherwise what's wrong.
static func validate(level: LevelData) -> String:
	if level.flag_cells.size() != 2:
		return "Place both flags."
	for t in 2:
		if level.side_of(level.cell_center(level.flag_cells[t]).x) != t:
			return "The %s flag must be on the %s half." % [MatchWorld.TEAM_NAMES[t], "left" if t == 0 else "right"]
		var spawns: Array = level.spawn_cells[t] if level.spawn_cells.size() > t else []
		if spawns.is_empty():
			return "%s needs at least one spawn point." % MatchWorld.TEAM_NAMES[t]
		for c: Vector2i in spawns:
			if level.side_of(level.cell_center(c).x) != t:
				return "%s spawns must be on their own half." % MatchWorld.TEAM_NAMES[t]
	var nav := NavGraph.new(level)
	for t in 2:
		if not nav.standable(level.flag_cells[t].x, level.flag_cells[t].y):
			return "The %s flag must sit on the ground with 2 tiles of headroom." % MatchWorld.TEAM_NAMES[t]
		for c: Vector2i in level.spawn_cells[t]:
			if not nav.standable(c.x, c.y):
				return "Spawn %s must sit on the ground with 2 tiles of headroom." % str(c)
	if not LevelGenerator.is_playable(level):
		return "Some spawn can't reach the enemy flag and get back."
	return ""
