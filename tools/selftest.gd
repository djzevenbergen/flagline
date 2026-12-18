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

	var ai := PlayerInput.new()
	ai.aim = Vector2(-300, 123)
	var ai2 := PlayerInput.unpack(ai.pack())
	check("aim survives packing", ai2.aim.distance_to(ai.aim) <= PlayerInput.AIM_UNIT)
	check("touch tap = no aim", AbilityStick.aim_for_drag(Vector2(5, 5), Loadouts.Ability.GRAPPLE) == Vector2.ZERO)
	var full := AbilityStick.aim_for_drag(Vector2(0, -200), Loadouts.Ability.TELEPORT)
	check("touch full drag = max blink up", full.is_equal_approx(Vector2(0, -Loadouts.BLINK_DISTANCE)))
	var half := AbilityStick.aim_for_drag(Vector2(54, 0), Loadouts.Ability.HOLOGRAM)
	check("level 1 at 0 xp", Loadouts.level_for(0.0) == 1)
	check("level 2 at 40 xp", Loadouts.level_for(40.0) == 2 and Loadouts.level_for(39.9) == 1)
	check("max level at 280 xp", Loadouts.level_for(500.0) == Loadouts.MAX_LEVEL)
	var lp := Player.new()
	lp.class_id = Loadouts.Id.GRAPPLER
	lp.add_xp(110.0)
	lp.set_class_now(Loadouts.Id.BLINK)
	lp.add_xp(10.0)
	lp.set_class_now(Loadouts.Id.GRAPPLER)
	check("class levels kept when switching", lp.ability_level() == 3 and Loadouts.level_for(lp.class_xp[Loadouts.Id.BLINK]) == 1)
	var lp2 := Player.new()
	lp2.apply_xp_list(lp._xp_list())
	check("class xp survives network", is_equal_approx(float(lp2.class_xp[Loadouts.Id.GRAPPLER]), 110.0))
	lp.free()
	lp2.free()
	var bc := MatchConfig.new()
	bc.bot_level = 8
	bc.free_class_swap = true
	var bc2 := MatchConfig.from_dict(bc.to_dict())
	check("bot level + free swap round trip", bc2.bot_level == 8 and bc2.free_class_swap)
	check("touch half drag = mid hologram range", half.x > 200.0 and half.x < 300.0 and half.y == 0.0)

	_class_swap_rules()
	_charges_and_story()
	await _maps_and_leaderboard()
	_controller_bindings()
	_room_links()

	print("%d failure(s)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## Mid-match class changes wait for respawn unless the match allows free swaps.
func _class_swap_rules() -> void:
	var cfg := MatchConfig.new()
	cfg.game_mode = MatchConfig.GameMode.ULTRA
	cfg.team_size = 1
	var w := MatchWorld.new()
	add_child(w)
	w.setup(cfg, LevelGenerator.generate(7), MatchWorld.make_roster(cfg, [{"peer": 1, "name": "T", "team": 0}]),
		MatchWorld.Mode.AUTHORITY, 1, false)
	var me := w.local_player
	w.set_class(1, Loadouts.Id.BLINK, true)
	check("pick phase sets class at once", me.class_id == Loadouts.Id.BLINK)
	w.pick_left = 0.0
	me.add_xp(50.0)
	w.set_class(1, Loadouts.Id.GRAPPLER, true)
	check("mid-match pick waits for respawn", me.class_id == Loadouts.Id.BLINK and me.pending_class == Loadouts.Id.GRAPPLER)
	me.kill(0.1)
	for i in 20:
		w._physics_process(1.0 / 60.0)
	check("respawn applies the new class", me.alive and me.class_id == Loadouts.Id.GRAPPLER and me.pending_class == -1)
	check("old class keeps its level", Loadouts.level_for(me.class_xp[Loadouts.Id.BLINK]) == 2)
	w.config.free_class_swap = true
	w.set_class(1, Loadouts.Id.LEAPER, true)
	check("testing mode swaps at once", me.class_id == Loadouts.Id.LEAPER)
	w.queue_free()


func _charges_and_story() -> void:
	var g := Player.new()
	g.class_id = Loadouts.Id.GRAPPLER
	g._tick_charges(0.0)
	check("grapple starts with 2 charges", g.ability_charges == 2 and g.ability_ready())
	g._spend_charge(2.5)
	g._spend_charge(2.5)
	check("two grapples in a row, then empty", g.ability_charges == 0 and not g.ability_ready())
	g._tick_charges(2.6)
	check("a charge comes back after the cooldown", g.ability_charges == 1 and g.ability_cd > 0.0)
	g.add_xp(Loadouts.LEVEL_XP[-1])
	check("grapple gets 3 charges at max level", g.max_charges() == 3)
	g.free()
	check("other characters have 1 charge", Loadouts.max_charges(Loadouts.Id.BLINK, 5) == 1)

	check("20 story stages", Story.STAGES.size() == Story.STAGE_COUNT)
	var all_ok := true
	for i in Story.STAGE_COUNT:
		var n := (Story.stage(i)["enemies"] as Array).size()
		all_ok = all_ok and n >= 1 and n <= 3
	check("every stage has 1-3 opponents", all_ok)
	check("bot levels rise through a story", Story.enemy_level(0, Story.Tier.MEDIUM) < Story.enemy_level(19, Story.Tier.MEDIUM))
	check("harder tiers have stronger bots", Story.enemy_level(10, Story.Tier.BEGINNER) < Story.enemy_level(10, Story.Tier.HARD))
	check("you level up through the story", Story.player_level(0) == 1 and Story.player_level(19) == Loadouts.MAX_LEVEL)
	var roster := Story.roster_for(Loadouts.Id.PHANTOM, Story.Tier.EASY, 19, "Me")
	var rivals := roster.filter(func(e: Dictionary) -> bool: return e["team"] == 1 and e["class"] == Loadouts.Id.PHANTOM)
	check("rival is your own character", rivals.size() >= 1)
	check("characters have their own art", PlayerArt.frames(Loadouts.Id.WARDEN) != PlayerArt.frames(Loadouts.Id.BLINK))


func _room_links() -> void:
	var r := Net.parse_room("https://box.example.ts.net/r/kx7pq/")
	check("room link parses", r.get("server") == "https://box.example.ts.net" and r.get("code") == "KX7PQ")
	check("room ws url", Net.room_ws_url(r["server"], r["code"]) == "wss://box.example.ts.net/play/KX7PQ")
	check("local room link", Net.room_ws_url(Net.parse_room("http://127.0.0.1:8080/r/AB2CD")["server"], "AB2CD") == "ws://127.0.0.1:8080/play/AB2CD")
	var saved := Settings.online_server
	Settings.online_server = "games.example.com"
	var c := Net.parse_room("ab2cd")
	check("bare room code uses the game server", c.get("server") == "https://games.example.com" and c.get("code") == "AB2CD")
	check("plain address isn't a room", Net.parse_room("192.168.1.20").is_empty() and Net.parse_room("host:9080").is_empty())
	Settings.online_server = ""
	check("code without a server isn't a room", Net.parse_room("AB2CD").is_empty())
	Settings.online_server = saved

	var before_name := Settings.player_name
	Settings.set_temporary("player_name", "Tmp")
	check("command-line settings aren't saved", Settings.player_name == "Tmp" and Settings._saved("player_name") == before_name)
	Settings.player_name = before_name
	Settings.make_permanent("player_name")


func _controller_bindings() -> void:
	var saved: Dictionary = InputSetup.pad_bindings.duplicate()
	InputSetup.set_pad_bindings({})
	check("default pad layout is Shoulders", InputSetup.layout_name() == "Shoulders"
		and InputSetup.pad_label("jump") == "A" and InputSetup.pad_label("dash") == "LB" and InputSetup.pad_label("ability") == "RB")
	var lb := InputEventJoypadButton.new()
	lb.button_index = JOY_BUTTON_LEFT_SHOULDER
	lb.pressed = true
	check("LB triggers dash", lb.is_action("dash") and not lb.is_action("push_to_talk"))
	var rt := InputEventJoypadMotion.new()
	rt.axis = JOY_AXIS_TRIGGER_RIGHT
	rt.axis_value = 1.0
	check("RT triggers lock-on", rt.is_action("lock_target"))
	InputSetup.bind("dash", "x")
	check("rebinding dash to X", InputSetup.pad_label("dash") == "X" and not lb.is_action("dash") and InputSetup.layout_name() == "")
	InputSetup.bind("jump", "x")
	check("taken button swaps", InputSetup.pad_label("jump") == "X" and InputSetup.pad_label("dash") == "A")
	InputSetup.set_pad_bindings(InputSetup.PAD_LAYOUTS["Face buttons"])
	check("Face buttons layout", InputSetup.layout_name() == "Face buttons" and InputSetup.pad_label("ability") == "Y")
	InputSetup.set_pad_bindings(saved)


func _maps_and_leaderboard() -> void:
	var all_ok := true
	var themes := {}
	for id: String in MapPresets.ids():
		var a := MapPresets.load_preset(id)
		var b := MapPresets.load_preset(id)
		all_ok = all_ok and a.tiles == b.tiles and LevelGenerator.is_playable(a) and a.theme == id
		themes[a.theme] = true
	check("every preset map loads the same each time and is playable", all_ok)
	check("each preset has its own look", themes.size() == MapPresets.ids().size())
	var water := 0
	for t in MapPresets.load_preset("smoke").tiles:
		water += 1 if t == LevelData.WATER else 0
	check("Fogmarsh has water pools", water > 0)
	var raised := 0
	for id: String in MapPresets.ids():
		if MapPresets.load_preset(id).flag_cells[0].y < LevelGenerator.HEIGHT - LevelGenerator.BASE_FLOOR - 1:
			raised += 1
	check("some presets have raised flags", raised >= 2)
	check("story stage plays on its boss's map", Story.map_for(Loadouts.Id.BLINK, 5) == "grappler")
	check("rival stages use your character's map", Story.map_for(Loadouts.Id.LEAPER, 3) == "leaper")

	var cfg := MatchConfig.new()
	cfg.map_kind = MatchConfig.MapKind.PRESET
	cfg.preset_id = "warden"
	cfg.show_minimap = false
	var cfg2 := MatchConfig.from_dict(cfg.to_dict())
	check("preset + minimap settings round trip", cfg2.map_kind == MatchConfig.MapKind.PRESET and cfg2.preset_id == "warden" and not cfg2.show_minimap)
	var lvl := MapPresets.level_for_config(cfg2)
	var lvl2 := LevelData.from_dict(lvl.to_dict())
	check("preset level survives the network (theme, water)", lvl2.theme == "warden" and lvl2.tiles == lvl.tiles)

	# Water slows a runner down.
	var dry: float = await _run_speed(false)
	var wet: float = await _run_speed(true)
	check("water slows you down (%.0f vs %.0f px/s)" % [wet, dry], wet < dry * 0.7)

	Leaderboard.path = "user://leaderboard_selftest.json"
	Leaderboard.reset()
	var board := "test/board"
	Leaderboard.submit(board, "a", 50.0)
	var r := Leaderboard.submit(board, "b", 40.0)
	Leaderboard.submit(board, "c", 60.0)
	check("leaderboard keeps fastest first", r == 1 and Leaderboard.best(board) == 40.0 and Leaderboard.top(board)[2]["name"] == "c")
	check("time format", Leaderboard.format_time(83.456) == "1:23.46")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Leaderboard.path))
	Leaderboard.path = "user://leaderboard.json"
	Leaderboard.reset()


## Run right for 1.5s on a flat floor, optionally flooded; returns speed.
func _run_speed(flooded: bool) -> float:
	var l := LevelData.blank(40, 12)
	if flooded:
		for x in range(1, 39):
			l.set_tile(x, 8, LevelData.WATER)
	var view := LevelView.new()
	add_child(view)
	view.build(l)
	var p := Player.new()
	p.level = l
	add_child(p)
	p.global_position = l.cell_center(Vector2i(3, 8)) + Vector2(0, -2)
	var inp := PlayerInput.new()
	inp.move = 1.0
	p.input = inp
	await get_tree().physics_frame
	await get_tree().physics_frame
	var start := p.global_position.x
	for i in 90:
		await get_tree().physics_frame
		p.simulate(1.0 / 60.0, false)
	var speed := (p.global_position.x - start) / 1.5
	p.queue_free()
	view.queue_free()
	return speed
