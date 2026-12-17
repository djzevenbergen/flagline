class_name Loadouts
extends RefCounted
## Classes for Ultra mode. Each has one active ability (E / gamepad Y) or a
## passive. Classic mode gives everyone RUNNER (no ability).
## All the tuning numbers for abilities live here.

enum Id { RUNNER, BLINK, WARDEN, SMOKE, PHANTOM, CLIMBER, GRAPPLER, LEAPER }
enum Ability { NONE, TELEPORT, SHIELD, SMOKE, HOLOGRAM, GRAPPLE }

# Teleport
const BLINK_DISTANCE := 144.0       # 6 tiles
# Shield bubble
const SHIELD_TIME := 1.2
const SHIELD_RADIUS := 64.0
# Smokescreen
const SMOKE_TIME := 6.0
const SMOKE_RADIUS := 110.0
# Hologram
const HOLOGRAM_TIME := 3.5
const HOLOGRAM_DEFAULT_RUN := 400.0  # no aim: run this far ahead
const HOLOGRAM_MAX_RANGE := 480.0
# Grappling hook
const GRAPPLE_RANGE := 288.0        # 12 tiles
const GRAPPLE_SPEED := 720.0
const GRAPPLE_MAX_TIME := 0.7
const GRAPPLE_MISS_COOLDOWN := 0.4
# Climber
const CLIMB_SPEED := 190.0
# Leaper
const LEAPER_JUMP_SCALE := 1.12
const LEAPER_AIR_JUMPS := 1
const DOUBLE_JUMP_SCALE := 0.92

const INFO := {
	Id.RUNNER: {"name": "Runner", "ability": Ability.NONE, "cooldown": 0.0,
		"desc": "No ability. Classic movement."},
	Id.BLINK: {"name": "Blink", "ability": Ability.TELEPORT, "cooldown": 6.0,
		"desc": "Teleport to where you aim, up to 6 tiles away."},
	Id.WARDEN: {"name": "Warden", "ability": Ability.SHIELD, "cooldown": 14.0,
		"desc": "Burst out a bubble shield for a moment. You and teammates inside can't be tagged."},
	Id.SMOKE: {"name": "Smoke", "ability": Ability.SMOKE, "cooldown": 16.0,
		"desc": "Drop a smokescreen. Only your team can see who's inside it."},
	Id.PHANTOM: {"name": "Phantom", "ability": Ability.HOLOGRAM, "cooldown": 15.0,
		"desc": "Send a decoy of yourself running to where you click. It jumps around for a few seconds and pops if touched."},
	Id.CLIMBER: {"name": "Climber", "ability": Ability.NONE, "cooldown": 0.0,
		"desc": "Passive: hold toward a wall to climb straight up it."},
	Id.GRAPPLER: {"name": "Grappler", "ability": Ability.GRAPPLE, "cooldown": 2.5,
		"desc": "Fire a hook where you aim and get yanked to wherever it bites. 2 charges. Jump to let go."},
	Id.LEAPER: {"name": "Leaper", "ability": Ability.NONE, "cooldown": 0.0,
		"desc": "Passive: higher jumps, plus a double jump."},
}

## What players can pick in Ultra mode.
const CHOICES: Array[Id] = [Id.BLINK, Id.WARDEN, Id.SMOKE, Id.PHANTOM, Id.CLIMBER, Id.GRAPPLER, Id.LEAPER]


static func info(id: int) -> Dictionary:
	return INFO.get(id, INFO[Id.RUNNER])


static func ability(id: int) -> Ability:
	return info(id)["ability"]


static func cooldown(id: int) -> float:
	return info(id)["cooldown"]


static func class_name_of(id: int) -> String:
	return info(id)["name"]


static func ability_name(id: int) -> String:
	match ability(id):
		Ability.TELEPORT:
			return "Teleport"
		Ability.SHIELD:
			return "Shield"
		Ability.SMOKE:
			return "Smokescreen"
		Ability.HOLOGRAM:
			return "Hologram"
		Ability.GRAPPLE:
			return "Grapple"
	return ""


# --- Ability levels ----------------------------------------------------------
# Each class levels up separately within a match (1..MAX_LEVEL) as you use it.
# XP: an active ability gives its cooldown in seconds per use (so every class
# levels at about the same pace); Climber gets XP per second climbing, Leaper
# per double jump. Shield blocks and popped holograms give bonus XP.

const MAX_LEVEL := 5
const LEVEL_XP: Array[float] = [0.0, 40.0, 100.0, 180.0, 280.0]  # total XP to reach level 1..5
const CLIMB_XP_PER_SEC := 4.0
const DOUBLE_JUMP_XP := 4.0
const SHIELD_BLOCK_XP := 8.0
const HOLOGRAM_POP_XP := 6.0


static func level_for(xp: float) -> int:
	var lv := 1
	for i in range(1, LEVEL_XP.size()):
		if xp >= LEVEL_XP[i]:
			lv = i + 1
	return lv


## 0..1 progress toward the next level (1 at max level).
static func level_progress(xp: float) -> float:
	var lv := level_for(xp)
	if lv >= MAX_LEVEL:
		return 1.0
	return (xp - LEVEL_XP[lv - 1]) / (LEVEL_XP[lv] - LEVEL_XP[lv - 1])


## Each level above 1 makes the ability a little stronger.
static func cooldown_at(id: int, lv: int) -> float:
	return cooldown(id) * (1.0 - 0.06 * (lv - 1))

static func blink_distance(lv: int) -> float:
	return BLINK_DISTANCE + 12.0 * (lv - 1)

static func shield_time(lv: int) -> float:
	return SHIELD_TIME + 0.15 * (lv - 1)

static func shield_radius(lv: int) -> float:
	return SHIELD_RADIUS + 6.0 * (lv - 1)

static func smoke_time(lv: int) -> float:
	return SMOKE_TIME + 0.75 * (lv - 1)

static func smoke_radius(lv: int) -> float:
	return SMOKE_RADIUS + 8.0 * (lv - 1)

static func hologram_time(lv: int) -> float:
	return HOLOGRAM_TIME + 0.5 * (lv - 1)

static func grapple_range(lv: int) -> float:
	return GRAPPLE_RANGE + 24.0 * (lv - 1)

static func grapple_speed(lv: int) -> float:
	return GRAPPLE_SPEED + 40.0 * (lv - 1)

static func climb_speed(lv: int) -> float:
	return CLIMB_SPEED + 15.0 * (lv - 1)

static func leaper_jump_scale(lv: int) -> float:
	return LEAPER_JUMP_SCALE + 0.02 * (lv - 1)

## Uses stored up. Each charge recharges on the cooldown. Grapple starts with 2.
static func max_charges(id: int, lv: int) -> int:
	if id == Id.GRAPPLER:
		return 2 + (1 if lv >= MAX_LEVEL else 0)
	return 1


static func leaper_air_jumps(lv: int) -> int:
	return LEAPER_AIR_JUMPS + (1 if lv >= MAX_LEVEL else 0)


## One line per level for the class picker.
static func level_perk(id: int) -> String:
	match id:
		Id.BLINK:
			return "+12px range, -6% cooldown"
		Id.WARDEN:
			return "+0.15s, bigger bubble, -6% cooldown"
		Id.SMOKE:
			return "+0.75s, bigger cloud, -6% cooldown"
		Id.PHANTOM:
			return "+0.5s hologram, -6% cooldown"
		Id.GRAPPLER:
			return "+1 tile, faster pull, -6% cd; 3 charges at Lv 5"
		Id.CLIMBER:
			return "Faster climbing"
		Id.LEAPER:
			return "Higher jumps; triple jump at Lv 5"
	return ""
