class_name MatchConfig
extends RefCounted
## Settings chosen when a match is created. Sent from the lobby leader to the
## server, and from the server to every client, as a plain Dictionary.

enum MapKind { RANDOM, SEED, CUSTOM, PRESET }  # PRESET: a fixed map from MapPresets
enum GameMode { CLASSIC, ULTRA }  # ULTRA: pick a class with an ability before the match

var game_mode := GameMode.CLASSIC
var team_size := 3          # 1..3 players per team
var score_to_win := 3
var map_kind := MapKind.RANDOM
var seed_value := 0
var custom_level_name := ""
var preset_id := ""         # MapKind.PRESET: which preset map (MapPresets id)
var show_minimap := true    # chosen before the match; can't be changed during it
var human_players := 1      # offline only: 0 = bots only (spectate / headless sim)
var respawn_time := 2.0
var proximity_voice := false  # if on, you only hear players on your screen
var bot_level := 5          # 1 (easy) .. 9 (hardest), like CPU levels
var free_class_swap := false  # testing: class changes apply at once instead of on respawn
# Story mode (offline only): which character, difficulty and stage (-1 = not story).
var story_character := 0
var story_tier := 0
var story_stage := -1


func is_story() -> bool:
	return story_stage >= 0


func to_dict() -> Dictionary:
	return {
		"game_mode": game_mode,
		"team_size": team_size,
		"score_to_win": score_to_win,
		"map_kind": map_kind,
		"seed": seed_value,
		"custom_level_name": custom_level_name,
		"preset_id": preset_id,
		"show_minimap": show_minimap,
		"respawn_time": respawn_time,
		"proximity_voice": proximity_voice,
		"bot_level": bot_level,
		"free_class_swap": free_class_swap,
		"story_character": story_character,
		"story_tier": story_tier,
		"story_stage": story_stage,
	}


static func from_dict(d: Dictionary) -> MatchConfig:
	var c := MatchConfig.new()
	c.game_mode = clampi(int(d.get("game_mode", GameMode.CLASSIC)), 0, 1) as GameMode
	c.team_size = clampi(int(d.get("team_size", 3)), 1, 3)
	c.score_to_win = clampi(int(d.get("score_to_win", 3)), 1, 20)
	c.map_kind = int(d.get("map_kind", MapKind.RANDOM)) as MapKind
	c.seed_value = int(d.get("seed", 0))
	c.custom_level_name = String(d.get("custom_level_name", ""))
	c.preset_id = String(d.get("preset_id", ""))
	c.show_minimap = bool(d.get("show_minimap", true))
	c.respawn_time = float(d.get("respawn_time", 2.0))
	c.proximity_voice = bool(d.get("proximity_voice", false))
	c.bot_level = clampi(int(d.get("bot_level", 5)), 1, 9)
	c.free_class_swap = bool(d.get("free_class_swap", false))
	c.story_character = int(d.get("story_character", 0))
	c.story_tier = int(d.get("story_tier", 0))
	c.story_stage = int(d.get("story_stage", -1))
	return c
