class_name Leaderboard
extends RefCounted
## Local best times (user://leaderboard.json). Each board is a stable id such
## as "story/grappler/hard/07"; entries are kept sorted, fastest first.
##
## Built to be uploaded to an online (overall) leaderboard later: entries carry
## the game version, the map id and whether the minimap was on, so the server
## can bucket or verify them. Nothing here talks to the network yet.

static var path := "user://leaderboard.json"  # tests point this elsewhere
const KEEP := 10

static var _data := {}
static var _loaded := false


static func story_board(character: int, tier: int, stage: int) -> String:
	return "story/%s/%s/%02d" % [Loadouts.class_name_of(character).to_lower(),
		String(Story.TIER_NAMES[tier]).to_lower(), stage + 1]


## Forget cached data (tests, or after changing `path`).
static func reset() -> void:
	_data = {}
	_loaded = false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			_data = parsed


static func _save() -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_data, "\t"))


## Add a time. Returns its rank (1 = best) or 0 if it didn't make the top KEEP.
static func submit(board: String, player_name: String, seconds: float, extra: Dictionary = {}) -> int:
	_load()
	var list: Array = _data.get(board, [])
	var entry := {
		"name": player_name,
		"time": snappedf(seconds, 0.01),
		"date": Time.get_datetime_string_from_system(),
		"version": String(ProjectSettings.get_setting("application/config/version", "dev")),
	}
	entry.merge(extra)
	list.append(entry)
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["time"]) < float(b["time"]))
	var rank := list.find(entry) + 1
	if list.size() > KEEP:
		list.resize(KEEP)
	_data[board] = list
	_save()
	return rank if rank <= KEEP else 0


static func top(board: String, n := KEEP) -> Array:
	_load()
	var list: Array = _data.get(board, [])
	return list.slice(0, n)


## Best time in seconds, or -1 if none yet.
static func best(board: String) -> float:
	var t := top(board, 1)
	return float(t[0]["time"]) if not t.is_empty() else -1.0


static func format_time(seconds: float) -> String:
	if seconds < 0.0:
		return "--:--.--"
	var m := int(seconds) / 60
	return "%d:%05.2f" % [m, seconds - m * 60]
