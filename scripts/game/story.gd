class_name Story
extends RefCounted
## Story mode: each character has a 20-stage story at four difficulties.
##
## - Every stage is a match on a fixed map against 1-3 NPC characters, some
##   with NPC allies. Stages get slightly harder as you go: more and stronger
##   opponents, bigger scores to reach, and a few "outnumbered" stages.
## - Difficulty sets the NPC bot levels (see TIER_BOT_LEVELS).
## - Your character gets stronger as you progress: your ability starts at
##   level 1 and gains a level every 4 stages (level 5 for stages 17-20).
##   Within a match it keeps leveling up from there as you use it.
## - Clearing a stage unlocks the next one; progress is saved per character
##   and difficulty in user://story.cfg.
##
## Edit STAGES to rebalance. Opponent names are character names, plus
## "Rival" = the character you are playing.

enum Tier { BEGINNER, EASY, MEDIUM, HARD }

const TIER_NAMES := ["Beginner", "Easy", "Medium", "Hard"]
## NPC bot level (1-9) at stage 1 and at stage 20, per difficulty.
const TIER_BOT_LEVELS := [[1, 3], [2, 5], [3, 7], [5, 9]]
const STAGE_COUNT := 20
const SAVE_PATH := "user://story.cfg"

const STAGES := [
	{"name": "First Steps", "enemies": ["Climber"], "allies": [], "score": 1},
	{"name": "Sidestep", "enemies": ["Leaper"], "allies": [], "score": 1},
	{"name": "Smoke Signals", "enemies": ["Smoke"], "allies": [], "score": 1},
	{"name": "Mirror Match", "enemies": ["Rival"], "allies": [], "score": 2},
	{"name": "Two's Company", "enemies": ["Blink", "Warden"], "allies": ["Climber"], "score": 2},
	{"name": "Hooked", "enemies": ["Grappler"], "allies": [], "score": 2},
	{"name": "Seeing Double", "enemies": ["Phantom"], "allies": [], "score": 2},
	{"name": "Holding the Line", "enemies": ["Warden", "Smoke"], "allies": ["Leaper"], "score": 2},
	{"name": "Fast Hands", "enemies": ["Blink", "Grappler"], "allies": ["Smoke"], "score": 2},
	{"name": "Rival Returns", "enemies": ["Rival", "Phantom"], "allies": ["Warden"], "score": 2},
	{"name": "Outnumbered", "enemies": ["Leaper", "Climber"], "allies": [], "score": 2},
	{"name": "Fog of War", "enemies": ["Smoke", "Smoke"], "allies": ["Blink"], "score": 2},
	{"name": "Wall to Wall", "enemies": ["Climber", "Grappler", "Leaper"], "allies": ["Warden", "Smoke"], "score": 2},
	{"name": "Blink and Miss It", "enemies": ["Blink", "Blink"], "allies": ["Phantom"], "score": 3},
	{"name": "The Wardens", "enemies": ["Warden", "Warden", "Grappler"], "allies": ["Climber", "Leaper"], "score": 3},
	{"name": "Ghost Squad", "enemies": ["Phantom", "Phantom", "Smoke"], "allies": ["Grappler", "Warden"], "score": 3},
	{"name": "Alone", "enemies": ["Grappler", "Blink"], "allies": [], "score": 3},
	{"name": "Full Squad", "enemies": ["Blink", "Warden", "Phantom"], "allies": ["Smoke"], "score": 3},
	{"name": "Last Stand", "enemies": ["Rival", "Grappler", "Smoke"], "allies": ["Warden", "Climber"], "score": 3},
	{"name": "Flagline", "enemies": ["Rival", "Phantom", "Warden"], "allies": ["Blink"], "score": 3},
]


static func stage(index: int) -> Dictionary:
	return STAGES[clampi(index, 0, STAGE_COUNT - 1)]


## NPC level for a stage: climbs from the tier's low to high value.
static func enemy_level(index: int, tier: int) -> int:
	var r: Array = TIER_BOT_LEVELS[tier]
	return clampi(roundi(lerpf(r[0], r[1], float(index) / (STAGE_COUNT - 1))), 1, 9)


## Allies are a notch below the opponents.
static func ally_level(index: int, tier: int) -> int:
	return maxi(enemy_level(index, tier) - 1, 1)


## Your ability level at the start of a stage: +1 every 4 stages.
static func player_level(index: int) -> int:
	return clampi(1 + index / 4, 1, Loadouts.MAX_LEVEL)


static func _character_id(name: String, rival: int) -> int:
	if name == "Rival":
		return rival
	for id: int in Loadouts.CHOICES:
		if Loadouts.class_name_of(id) == name:
			return id
	return Loadouts.CHOICES[0]


## The stage's boss: its first opponent (your own character for "Rival").
static func boss(character: int, index: int) -> int:
	return _character_id(String(stage(index)["enemies"][0]), character)


## The stage is played on the boss's home map, so each opponent always has
## the same map.
static func map_for(character: int, index: int) -> String:
	return MapPresets.for_character(boss(character, index))


## Match settings for a stage. Same map every time you play it.
static func config_for(character: int, tier: int, index: int, minimap := true) -> MatchConfig:
	var s := stage(index)
	var c := MatchConfig.new()
	c.game_mode = MatchConfig.GameMode.ULTRA
	c.map_kind = MatchConfig.MapKind.PRESET
	c.preset_id = map_for(character, index)
	c.seed_value = 4000 + index * 37  # bot behaviour seed
	c.show_minimap = minimap
	c.score_to_win = int(s["score"])
	c.team_size = maxi((s["allies"] as Array).size() + 1, (s["enemies"] as Array).size())
	c.story_character = character
	c.story_tier = tier
	c.story_stage = index
	return c


## You and your allies on team 0, opponents on team 1. Bots are named after
## their character. Entries carry "class", "bot_level" and "xp".
static func roster_for(character: int, tier: int, index: int, player_name: String) -> Array:
	var s := stage(index)
	var roster := []
	var used := {}
	roster.append({"slot": 0, "team": 0, "name": player_name, "peer": 1, "class": character,
		"xp": Loadouts.LEVEL_XP[player_level(index) - 1]})
	for n: String in s["allies"]:
		roster.append(_npc(roster.size(), 0, _character_id(n, character), ally_level(index, tier), used))
	for n: String in s["enemies"]:
		roster.append(_npc(roster.size(), 1, _character_id(n, character), enemy_level(index, tier), used))
	return roster


static func _npc(slot: int, team: int, id: int, lv: int, used: Dictionary) -> Dictionary:
	var name := Loadouts.class_name_of(id)
	used[name] = int(used.get(name, 0)) + 1
	if used[name] > 1:
		name += " %d" % used[name]
	# NPC abilities level with the story too, a bit behind yours on easier tiers.
	var xp_lv := clampi(1 + (lv - 1) / 2, 1, Loadouts.MAX_LEVEL)
	return {"slot": slot, "team": team, "name": name, "peer": 0, "class": id,
		"bot_level": lv, "xp": Loadouts.LEVEL_XP[xp_lv - 1]}


## Short description of who you face, for the stage list.
static func describe(character: int, index: int) -> String:
	var s := stage(index)
	var foes := []
	for n: String in s["enemies"]:
		foes.append(Loadouts.class_name_of(_character_id(n, character)) + (" (rival)" if n == "Rival" else ""))
	var text := "vs " + ", ".join(foes)
	var allies: Array = s["allies"]
	if allies.is_empty():
		text += "  (solo)" if foes.size() > 1 else ""
	else:
		text += "   with " + ", ".join(allies)
	return text + "   first to %d" % int(s["score"])


# --- Progress -------------------------------------------------------------------

## Number of stages cleared for this character and difficulty (0-20).
static func cleared(character: int, tier: int) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return 0
	return int(cfg.get_value(Loadouts.class_name_of(character), TIER_NAMES[tier], 0))


static func mark_cleared(character: int, tier: int, index: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	var key: String = TIER_NAMES[tier]
	var section := Loadouts.class_name_of(character)
	if index + 1 > int(cfg.get_value(section, key, 0)):
		cfg.set_value(section, key, index + 1)
		cfg.save(SAVE_PATH)


static func unlocked(character: int, tier: int, index: int) -> bool:
	return index <= cleared(character, tier)
