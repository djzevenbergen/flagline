class_name App
extends Node
## Entry point and screen router: menu, offline setup, lobby, game, editor,
## settings. Also runs the dedicated server and the automated test modes.
##
## Command-line options (after `--`):
##   --server [--port=N]      dedicated headless server (no local player)
##   --host / --join=ADDR     skip the menu and host or join
##   --name=NAME              player name for this run
##   --autopilot              a bot drives your player (online testing)
##   --autostart=N            as lobby leader, start once N players are in
##   --team-size=N --score=N  match settings for --autostart / offline
##   --proximity              proximity voice on (with --autostart)
##   --voice-tone             send a test tone as voice (headless voice test)
##   --voice-channel=all|team
##   --no-mic                 voice off for this run (no mic permission prompt)
##   --quit-after-match       print a summary and quit when the match ends
##   --duration=SECONDS       print a summary and quit after this long in a match
##   --seed=N                 fixed level seed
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
	RenderingServer.set_default_clear_color(LevelView.BG)
	port = int(args.get("port", Net.DEFAULT_PORT))
	if args.has("name"):
		Settings.player_name = String(args["name"])
	if args.has("voice-channel"):
		Settings.voice_channel = Settings.VoiceChannel.ALL if args["voice-channel"] == "all" else Settings.VoiceChannel.TEAM
	Voice.test_tone = args.has("voice-tone")
	if args.has("no-mic"):
		Settings.voice_mode = Settings.VoiceMode.OFF  # this run only; not saved
	offline_config.team_size = clampi(int(args.get("team-size", 3)), 1, 3)
	offline_config.score_to_win = int(args.get("score", 3))
	if args.has("seed"):
		offline_config.map_kind = MatchConfig.MapKind.SEED
		offline_config.seed_value = int(args["seed"])

	Net.match_started.connect(_on_net_match_started)
	Net.returned_to_lobby.connect(func() -> void:
		_autostart_sent = false
		show_lobby())
	Net.lobby_changed.connect(_maybe_autostart)
	Net.left.connect(func(reason: String) -> void:
		if args.has("quit-after-match"):
			print("LEFT: %s" % reason)
			get_tree().quit()
		show_menu(reason))

	if args.has("server"):
		var err := Net.host(port, true)
		print("Dedicated server %s on port %d" % ["listening" if err == OK else "FAILED (%s)" % error_string(err), port])
		return
	if args.has("sim") or args.has("bots-only"):
		offline_config.human_players = 0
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


func show_offline_setup() -> void:
	_set_screen(OfflineSetup.new(self))


func show_settings() -> void:
	_set_screen(SettingsScreen.new(self))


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
	var lvl := level if level != null else LevelGenerator.generate(cfg.seed_value)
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
		get_tree().create_timer(float(args["duration"])).timeout.connect(func() -> void:
			if is_instance_valid(gs):
				_print_summary_and_quit(gs.world))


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
	if args.has("seed"):
		cfg.map_kind = MatchConfig.MapKind.SEED
		cfg.seed_value = int(args["seed"])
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

func _process(_delta: float) -> void:
	_frames += 1
	if args.has("screenshot") and _frames == int(args.get("frames", 120)):
		get_viewport().get_texture().get_image().save_png(String(args["screenshot"]))
		get_tree().quit()


func _physics_process(delta: float) -> void:
	if not args.has("sim") or not (_screen is GameScreen):
		return
	var world := (_screen as GameScreen).world
	_sim_time += delta
	if args.has("trace") and int(_sim_time * 60.0) % 600 == 0:
		var parts := []
		for p in world.players:
			parts.append("%s(t%d)@%d,%d" % [p.display_name, p.team, p.global_position.x / 24.0, p.global_position.y / 24.0])
		print("[%6.1fs] %s" % [_sim_time, "  ".join(parts)])
	if _sim_time >= float(args["sim"]) or world.is_over:
		print("RESULT seed=%d score=%d-%d captures=%d tags=%d time=%.1fs" % [
			world.config.seed_value, world.scores[0], world.scores[1],
			world.capture_count, world.tag_count, _sim_time])
		get_tree().quit()
