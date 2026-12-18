class_name App
extends Node
## Entry point and screen router: menu, offline setup, lobby, game, editor,
## settings. Also runs the dedicated server and the automated test modes.
##
## Command-line options (after `--`):
##   --server [--port=N]      dedicated headless server (no local player)
##   --create-room=URL        create a room on that room service and join it (not saved)
##   --idle-exit=SECONDS      with --server: quit after that long with nobody connected
##   --host / --join=ADDR     skip the menu and host or join
##   --name=NAME              player name for this run
##   --autopilot              a bot drives your player (online testing)
##   --autostart=N            as lobby leader, start once N players are in
##   --team-size=N --score=N  match settings for --autostart / offline
##   --mode=ultra             Ultra mode (classes and abilities)
##   --bot-level=1..9         bot difficulty (default 5)
##   --map=ID                 a preset map (blink, warden, smoke, phantom, climber, grappler, leaper)
##   --no-minimap             hide the minimap
##   --free-swap              testing: class changes apply instantly
##   --bot-levels=A,B         testing: bot level for team 1 and team 2
##   --touch                  show touch controls; the mouse acts as a finger
##   --touch-demo=hold|release|direct  fake a drag on the ability stick (with --screenshot)
##   --pad-demo=down,a,...    fake controller presses (with --screenshot) to test menus
##   --class-menu             open the mid-match class menu before the screenshot
##   --proximity              proximity voice on (with --autostart)
##   --team=0|1               online testing: ask to join this team
##   --voice-tone             send a test tone as voice (headless voice test)
##   --voice-channel=all|team
##   --no-mic                 voice off for this run (no mic permission prompt)
##   --quit-after-match       print a summary and quit when the match ends
##   --duration=SECONDS       print a summary and quit after this long in a match
##   --seed=N                 fixed level seed
##   --play                   skip the menu: you vs bots (add --mode=ultra for characters)
##   --story=Name,tier,stage  play a story stage (tier 0-3 = Beginner..Hard, stage 1-20);
##                            add --autopilot --sim=SECONDS to test it headless
##   --bots-only              offline, all slots bots, camera follows a bot
##   --sim=SECONDS            headless offline test: bots only, print events, quit
##   --trace                  with --sim, print every player's tile position every 10s
##   --editor                 open the level editor
##   --screenshot=PATH        save a screenshot after --frames=N frames, then quit

var args := {}
var port := Net.DEFAULT_PORT
var offline_config := MatchConfig.new()
var editor_level: LevelData = null
var editor_level_name := ""
var _screen: Node
var _frames := 0
var _sim_time := 0.0
var _autostart_sent := false


func _ready() -> void:
	_parse_args()
	randomize()
	get_tree().process_frame.connect(_test_hooks)
	RenderingServer.set_default_clear_color(LevelView.BG)
	port = int(args.get("port", Net.DEFAULT_PORT))
	if args.has("name"):
		Settings.set_temporary("player_name", String(args["name"]))
	if args.has("voice-channel"):
		Settings.set_temporary("voice_channel",
			Settings.VoiceChannel.ALL if args["voice-channel"] == "all" else Settings.VoiceChannel.TEAM)
	Voice.test_tone = args.has("voice-tone")
	if args.has("no-mic"):
		Settings.set_temporary("voice_mode", Settings.VoiceMode.OFF)
	offline_config.team_size = clampi(int(args.get("team-size", 3)), 1, 3)
	offline_config.score_to_win = int(args.get("score", 3))
	offline_config.bot_level = clampi(int(args.get("bot-level", 5)), 1, 9)
	offline_config.free_class_swap = args.has("free-swap")
	if args.has("bot-levels"):
		var parts := String(args["bot-levels"]).split(",")
		MatchWorld.test_team_bot_levels = [int(parts[0]), int(parts[1])]
	if args.has("touch"):
		TouchControls.forced = true
		Input.emulate_touch_from_mouse = true
	if args.get("mode", "") == "ultra":
		offline_config.game_mode = MatchConfig.GameMode.ULTRA
	if args.has("seed"):
		offline_config.map_kind = MatchConfig.MapKind.SEED
		offline_config.seed_value = int(args["seed"])
	if args.has("map"):  # --map=warden etc: a preset map
		offline_config.map_kind = MatchConfig.MapKind.PRESET
		offline_config.preset_id = String(args["map"])
	if args.has("no-minimap"):
		offline_config.show_minimap = false
		StoryScreen.minimap = false

	Net.match_started.connect(_on_net_match_started)
	Net.returned_to_lobby.connect(func() -> void:
		_autostart_sent = false
		show_lobby())
	Net.lobby_changed.connect(_maybe_autostart)
	if args.has("team"):  # testing: ask for a team once we're in the lobby
		Net.lobby_changed.connect(func() -> void:
			var me: Dictionary = Net.lobby_players().get(Net.my_id(), {})
			if not me.is_empty() and int(me["team"]) != int(args["team"]):
				Net.request_team(int(args["team"])))
	Net.left.connect(func(reason: String) -> void:
		if args.has("quit-after-match"):
			print("LEFT: %s" % reason)
			get_tree().quit()
		show_menu(reason))

	if args.has("server"):
		Engine.max_fps = 60  # nothing to draw; don't spin the CPU
		var err := Net.host(port, true)
		print("Dedicated server %s on port %d" % ["listening" if err == OK else "FAILED (%s)" % error_string(err), port])
		if err != OK:
			get_tree().quit(1)
		elif args.has("idle-exit"):
			_quit_when_idle(float(args["idle-exit"]))
		return
	if args.has("create-room"):
		create_room(String(args["create-room"]))
		return
	if args.has("story"):
		# --story=Character,tier(0-3),stage(1-20), e.g. --story=Grappler,1,5
		var parts := String(args["story"]).split(",")
		start_story(Story._character_id(parts[0], Loadouts.CHOICES[0]), int(parts[1]) if parts.size() > 1 else 1,
			(int(parts[2]) - 1) if parts.size() > 2 else 0)
	elif args.has("sim") or args.has("bots-only"):
		offline_config.human_players = 0
		start_offline(offline_config, null, false)
	elif args.has("story-menu"):
		show_story()
	elif args.has("play"):
		start_offline(offline_config, null, false)
	elif args.has("host"):
		host_game()
	elif args.has("join"):
		join_game(String(args["join"]))
	elif args.has("editor"):
		show_editor()
	else:
		show_menu()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var s := a.trim_prefix("--")
		var eq := s.find("=")
		if eq >= 0:
			args[s.substr(0, eq)] = s.substr(eq + 1)
		else:
			args[s] = true


func _set_screen(node: Node) -> void:
	get_tree().paused = false
	if _screen != null:
		remove_child(_screen)
		_screen.queue_free()
	_screen = node
	add_child(node)


# --- Screens ----------------------------------------------------------------

func show_menu(status := "") -> void:
	_set_screen(MainMenu.new(self, status))


func show_story() -> void:
	_set_screen(StoryScreen.new(self))


## Play a story stage. Winning unlocks the next one.
func start_story(character: int, tier: int, stage: int) -> void:
	var cfg := Story.config_for(character, tier, stage, StoryScreen.minimap)
	var roster := Story.roster_for(character, tier, stage, Settings.player_name)
	var gs := GameScreen.new()
	_set_screen(gs)
	gs.start(cfg, MapPresets.level_for_config(cfg), roster, true, 1, false, args.has("autopilot"))
	gs.world.match_over.connect(func(winner: int) -> void:
		if winner == 0 and not args.has("sim") and not args.has("autopilot"):
			Story.mark_cleared(character, tier, stage)  # test runs don't touch your progress
			gs.story_rank = Leaderboard.submit(Leaderboard.story_board(character, tier, stage),
				Settings.player_name, gs.world.match_time,
				{"map": cfg.preset_id, "minimap": cfg.show_minimap})
		if args.has("sim"):
			print("STORY %s %s stage %d: %s" % [Loadouts.class_name_of(character), Story.TIER_NAMES[tier],
				stage + 1, "WIN" if winner == 0 else "LOSS"]))
	gs.story_next.connect(func() -> void:
		if stage + 1 < Story.STAGE_COUNT:
			StoryScreen.stage = stage + 1
			start_story(character, tier, stage + 1)
		else:
			show_story())
	gs.rematch_requested.connect(func(_new_map: bool) -> void: start_story(character, tier, stage))
	gs.leave_requested.connect(show_story)
	if args.has("sim"):
		gs.world.message.connect(func(t: String) -> void: print("[%6.1fs] %s" % [_sim_time, t]))


func show_offline_setup() -> void:
	_set_screen(OfflineSetup.new(self))


## Dedicated server: quit once nobody has been connected for `limit` seconds
## (counted from startup too, so a room nobody joins goes away).
func _quit_when_idle(limit: float) -> void:
	var idle := {"t": 0.0}
	var timer := Timer.new()
	timer.wait_time = 5.0
	timer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(timer)
	timer.timeout.connect(func() -> void:
		idle["t"] = idle["t"] + 5.0 if Net.lobby_players().is_empty() else 0.0
		if idle["t"] >= limit:
			print("Idle for %ds, shutting down." % int(limit))
			get_tree().quit())
	timer.start()


func show_settings() -> void:
	_set_screen(SettingsScreen.new(self))


func show_controller() -> void:
	_set_screen(ControllerScreen.new(self))


func show_editor() -> void:
	_set_screen(EditorScreen.new(self))


func show_lobby() -> void:
	if args.has("server"):
		_set_screen(Node.new())  # dedicated server: nothing to show
		return
	_set_screen(LobbyScreen.new(self))


func host_game() -> void:
	var err := Net.host(port, false)
	if err != OK:
		show_menu("Couldn't host on port %d (%s)." % [port, error_string(err)])
		return
	show_lobby()


## Ask the room service for a new room, then join it as its first player
## (which makes you the lobby leader).
func create_room(server_override := "") -> void:
	var server := server_override if server_override != "" else Settings.online_server.strip_edges()
	if server == "":
		show_menu("Set the game server in Settings first.")
		return
	server = Net.normalize_server(server)
	var req := HTTPRequest.new()
	req.timeout = 15.0
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		var data = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
		if result != HTTPRequest.RESULT_SUCCESS:
			show_menu("Couldn't reach the game server at %s." % server)
		elif code != 200 or not (data is Dictionary) or not data.has("code"):
			var msg: String = data.get("error", "") if data is Dictionary else ""
			show_menu(msg if msg != "" else "The game server couldn't make a room (HTTP %d)." % code)
		else:
			print("ROOM %s" % Net.room_link(server, String(data["code"])))
			join_game(Net.room_link(server, String(data["code"]))))
	var err := req.request(server + "/api/rooms", [], HTTPClient.METHOD_POST, "")
	if err != OK:
		req.queue_free()
		show_menu("Couldn't reach the game server at %s." % server)
		return
	show_menu("Creating a room...")


func join_game(address: String) -> void:
	var err := Net.join(address)
	if err != OK:
		show_menu("Couldn't connect to %s (%s)." % [address, error_string(err)])
		return
	show_lobby()


# --- Matches ----------------------------------------------------------------

## level: a custom level, or null to generate from the config.
func start_offline(cfg: MatchConfig, level: LevelData, from_editor: bool) -> void:
	if cfg.map_kind == MatchConfig.MapKind.RANDOM:
		cfg.seed_value = randi() % 1000000
	var lvl := level if level != null else MapPresets.level_for_config(cfg)
	var humans := []
	if cfg.human_players > 0:
		humans.append({"peer": 1, "name": Settings.player_name, "team": 0})
	var gs := GameScreen.new()
	_set_screen(gs)
	gs.start(cfg, lvl, MatchWorld.make_roster(cfg, humans), true, 1, false)
	gs.rematch_requested.connect(func(_new_map: bool) -> void: start_offline(cfg, level, from_editor))
	gs.leave_requested.connect(func() -> void:
		if from_editor:
			show_editor()
		else:
			show_menu())
	if args.has("sim"):
		gs.world.message.connect(func(t: String) -> void: print("[%6.1fs] %s" % [_sim_time, t]))


func _on_net_match_started(cfg: MatchConfig, level: LevelData, roster: Array, authority: bool) -> void:
	var gs := GameScreen.new()
	_set_screen(gs)
	gs.start(cfg, level, roster, authority, Net.my_id(), true, args.has("autopilot"))
	gs.leave_requested.connect(func() -> void: Net.leave())
	var who := "server" if Net.dedicated else Settings.player_name
	if args.has("server") or args.has("quit-after-match"):
		gs.world.message.connect(func(t: String) -> void: print("[%s] %s" % [who, t]))
	if args.has("quit-after-match"):
		gs.world.match_over.connect(func(_winner: int) -> void: _print_summary_and_quit(gs.world))
	if args.has("duration"):
		var gs_ref: WeakRef = weakref(gs)  # the screen may be gone by the time this fires
		get_tree().create_timer(float(args["duration"])).timeout.connect(func() -> void:
			var live: GameScreen = gs_ref.get_ref()
			if live != null:
				_print_summary_and_quit(live.world))


func _maybe_autostart() -> void:
	if _autostart_sent or not args.has("autostart") or not Net.is_leader() or Net.lobby.get("in_match", false):
		return
	if Net.lobby_players().size() < int(args["autostart"]):
		return
	_autostart_sent = true  # the requests below re-emit lobby_changed on a host
	var cfg := MatchConfig.new()
	cfg.team_size = offline_config.team_size
	cfg.score_to_win = offline_config.score_to_win
	cfg.proximity_voice = args.has("proximity")
	cfg.game_mode = offline_config.game_mode
	cfg.bot_level = offline_config.bot_level
	cfg.free_class_swap = offline_config.free_class_swap
	cfg.map_kind = offline_config.map_kind
	cfg.preset_id = offline_config.preset_id
	cfg.seed_value = offline_config.seed_value
	cfg.show_minimap = offline_config.show_minimap
	Net.request_config(cfg.to_dict())
	Net.request_start({})


func _print_summary_and_quit(w: MatchWorld) -> void:
	var avg := w.correction_total / maxi(w.correction_count, 1)
	var local_slot := w.local_player.slot if w.local_player != null else -1
	print("SUMMARY %s slot=%d score=%d-%d corrections=%d avg_err=%.2fpx max_err=%.1fpx voice_sent=%d voice_received=%s" % [
		Settings.player_name, local_slot, w.scores[0], w.scores[1], w.correction_count, avg, w.correction_max,
		Voice.frames_sent, str(Voice.frames_received)])
	await get_tree().create_timer(0.5).timeout
	get_tree().quit()


# --- Test hooks ----------------------------------------------------------------

const PAD_DEMO_BUTTONS := {"up": JOY_BUTTON_DPAD_UP, "down": JOY_BUTTON_DPAD_DOWN, "left": JOY_BUTTON_DPAD_LEFT,
	"right": JOY_BUTTON_DPAD_RIGHT, "a": JOY_BUTTON_A, "b": JOY_BUTTON_B, "start": JOY_BUTTON_START,
	"x": JOY_BUTTON_X, "y": JOY_BUTTON_Y, "lb": JOY_BUTTON_LEFT_SHOULDER, "rb": JOY_BUTTON_RIGHT_SHOULDER}


## --pad-demo=down,down,a: fake controller presses, one every 20 frames from
## frame 30, to test menus with a controller (combine with --screenshot).
func _pad_demo() -> void:
	var steps := String(args["pad-demo"]).split(",")
	var i := (_frames - 30) / 20
	var phase := (_frames - 30) % 20
	if _frames < 30 or i >= steps.size() or (phase != 0 and phase != 4):
		return
	var ev := InputEventJoypadButton.new()
	ev.button_index = PAD_DEMO_BUTTONS.get(steps[i], JOY_BUTTON_A)
	ev.pressed = phase == 0
	Input.parse_input_event(ev)

## Test hooks run every frame, even while the game is paused (pause menu).
func _test_hooks() -> void:
	_frames += 1
	if args.has("touch-demo"):
		_touch_demo()
	if args.has("pad-demo"):
		_pad_demo()
	if args.has("class-menu") and _frames == int(args.get("frames", 120)) - 10 and _screen is GameScreen:
		(_screen as GameScreen)._open_class_menu()
	if args.has("screenshot") and _frames == int(args.get("frames", 120)):
		get_viewport().get_texture().get_image().save_png(String(args["screenshot"]))
		get_tree().quit()


## --touch-demo=release|hold (with --touch --screenshot): fakes a finger on the
## ability stick dragging up-right, to check touch aiming without a device.
func _touch_demo() -> void:
	var f := int(args.get("frames", 120))
	var start := f - 40
	var center := get_viewport().get_visible_rect().size + TouchControls.STICK_OFFSET
	var drag := center + Vector2(50, -60)
	if args["touch-demo"] == "direct":
		drag = center + Vector2(-560, -330)  # far past the ring: aims at the spot under the finger
	if _frames == start:
		var t := InputEventScreenTouch.new()
		t.index = 3
		t.position = center
		t.pressed = true
		Input.parse_input_event(t)
	elif _frames > start and _frames <= start + 10:
		var d := InputEventScreenDrag.new()
		d.index = 3
		d.position = center.lerp(drag, (_frames - start) / 10.0)
		Input.parse_input_event(d)
	elif _frames == start + 14 and args["touch-demo"] == "release":
		var r := InputEventScreenTouch.new()
		r.index = 3
		r.position = drag
		r.pressed = false
		Input.parse_input_event(r)


func _physics_process(delta: float) -> void:
	if not args.has("sim") or not (_screen is GameScreen):
		return
	var world := (_screen as GameScreen).world
	_sim_time += delta
	if args.has("trace") and int(_sim_time * 60.0) % int(60.0 * float(args["trace"] if String(args["trace"]).is_valid_float() else 10.0)) == 0:
		var parts := []
		for p in world.players:
			parts.append("%s(t%d)@%d,%d" % [p.display_name, p.team, p.global_position.x / 24.0, p.global_position.y / 24.0])
		print("[%6.1fs] %s" % [_sim_time, "  ".join(parts)])
	if _sim_time >= float(args["sim"]) or world.is_over:
		print("RESULT seed=%d score=%d-%d captures=%d tags=%d abilities=%d time=%.1fs" % [
			world.config.seed_value, world.scores[0], world.scores[1],
			world.capture_count, world.tag_count, world.ability_uses, _sim_time])
		for p in world.players:
			if not p.class_xp.is_empty():
				var lv := []
				for id: int in p.class_xp:
					lv.append("%s L%d" % [Loadouts.class_name_of(id), Loadouts.level_for(p.class_xp[id])])
				print("  LEVELS %s: %s" % [p.display_name, ", ".join(lv)])
		get_tree().quit()
