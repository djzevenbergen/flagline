extends Node
## Quick logic checks. Usage: godot --headless res://tools/selftest.tscn

var failures := 0


func check(name: String, ok: bool) -> void:
	print(("PASS  " if ok else "FAIL  ") + name)
	if not ok:
		failures += 1


func _ready() -> void:
	# mu-law round trip stays within codec error.
	var worst := 0.0
	for i in 200:
		var x := sin(i * 0.1) * 0.9
		worst = maxf(worst, absf(Mulaw.decode_sample(Mulaw.encode_sample(x)) - x))
	check("mu-law round trip error < 3%% (got %.4f)" % worst, worst < 0.03)

	# Input packing.
	var inp := PlayerInput.new()
	inp.move = -1.0
	inp.jump = true
	inp.dash_pressed = true
	var back := PlayerInput.unpack(inp.pack())
	check("input pack/unpack", is_equal_approx(back.move, -1.0) and back.jump and back.dash_pressed and not back.lock)

	# Level format round trip.
	var gen := LevelGenerator.generate(123)
	var copy := LevelData.from_dict(JSON.parse_string(JSON.stringify(gen.to_dict())))
	check("level JSON round trip", copy.tiles == gen.tiles and copy.flag_cells == gen.flag_cells
		and copy.spawn_cells[1] == gen.spawn_cells[1])

	# Validation.
	check("generated level validates", LevelStore.validate(gen) == "")
	check("blank level validates", LevelStore.validate(LevelData.blank(120, 36)) == "")
	var walled := LevelData.blank(120, 36)
	for y in 36:
		walled.set_solid(60, y, true)
	check("level split by a wall fails", LevelStore.validate(walled) != "")
	var swapped := LevelData.blank(120, 36)
	swapped.flag_cells = [swapped.flag_cells[1], swapped.flag_cells[0]]
	check("flag on wrong half fails", LevelStore.validate(swapped) != "")

	# Rosters: overflow humans move to the other team, bots fill the rest.
	var cfg := MatchConfig.new()
	cfg.team_size = 2
	var humans := [
		{"peer": 10, "name": "a", "team": 0}, {"peer": 11, "name": "b", "team": 0},
		{"peer": 12, "name": "c", "team": 0},
	]
	var roster := MatchWorld.make_roster(cfg, humans)
	var team1_humans := roster.filter(func(e: Dictionary) -> bool: return e["team"] == 1 and e["peer"] != 0)
	check("roster size", roster.size() == 4)
	check("roster overflow moves a human to team 2", team1_humans.size() == 1)

	# Config round trip.
	cfg.map_kind = MatchConfig.MapKind.CUSTOM
	cfg.custom_level_name = "x"
	cfg.proximity_voice = true
	var c2 := MatchConfig.from_dict(cfg.to_dict())
	check("config round trip", c2.team_size == 2 and c2.map_kind == MatchConfig.MapKind.CUSTOM and c2.proximity_voice)

	print("%d failure(s)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
