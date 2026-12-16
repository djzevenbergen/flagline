class_name MatchConfig
extends RefCounted
## Settings chosen when a match is created. Sent from the lobby leader to the
## server, and from the server to every client, as a plain Dictionary.

enum MapKind { RANDOM, SEED, CUSTOM }

var team_size := 3          # 1..3 players per team
var score_to_win := 3
var map_kind := MapKind.RANDOM
var seed_value := 0
var custom_level_name := ""
var human_players := 1      # offline only: 0 = bots only (spectate / headless sim)
var respawn_time := 2.0
var proximity_voice := false  # if on, you only hear players on your screen


func to_dict() -> Dictionary:
	return {
		"team_size": team_size,
		"score_to_win": score_to_win,
		"map_kind": map_kind,
		"seed": seed_value,
		"custom_level_name": custom_level_name,
		"respawn_time": respawn_time,
		"proximity_voice": proximity_voice,
	}


static func from_dict(d: Dictionary) -> MatchConfig:
	var c := MatchConfig.new()
	c.team_size = clampi(int(d.get("team_size", 3)), 1, 3)
	c.score_to_win = clampi(int(d.get("score_to_win", 3)), 1, 20)
	c.map_kind = int(d.get("map_kind", MapKind.RANDOM)) as MapKind
	c.seed_value = int(d.get("seed", 0))
	c.custom_level_name = String(d.get("custom_level_name", ""))
	c.respawn_time = float(d.get("respawn_time", 2.0))
	c.proximity_voice = bool(d.get("proximity_voice", false))
	return c
