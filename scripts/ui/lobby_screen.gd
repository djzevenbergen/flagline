class_name LobbyScreen
extends Control
## Online lobby: teams, match settings (leader edits), start.

var app: App
var _info: Label
var _teams: Array[VBoxContainer] = []
var _setup: MatchSetup
var _start: Button
var _status: Label
var _refresh_t := 0.0


func _init(a: App) -> void:
	app = a
	var box := UiTheme.screen(self, "Lobby", 760)
	_info = UiTheme.label("Connecting...", 15, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
	box.add_child(_info)
	if Net.room_code != "":
		var link := Net.room_link(Net.room_server, Net.room_code)
		var code_label := UiTheme.label("Room code  " + Net.room_code, 26, UiTheme.ACCENT, HORIZONTAL_ALIGNMENT_CENTER)
		var copy := UiTheme.button("Copy invite link", func() -> void: pass)
		copy.pressed.connect(func() -> void:
			DisplayServer.clipboard_set(link)
			copy.text = "Copied!")
		box.add_child(UiTheme.row([UiTheme.expand(code_label), copy]))

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	for t in 2:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UiTheme.label(MatchWorld.TEAM_NAMES[t], 22, MatchWorld.TEAM_COLORS[t]))
		var names := VBoxContainer.new()
		col.add_child(names)
		_teams.append(names)
		var team := t
		col.add_child(UiTheme.button("Join %s" % MatchWorld.TEAM_NAMES[t], func() -> void: Net.request_team(team)))
		cols.add_child(col)
	box.add_child(cols)

	box.add_child(HSeparator.new())
	_setup = MatchSetup.new(true)
	_setup.changed.connect(func(d: Dictionary) -> void: Net.request_config(d))
	box.add_child(_setup)

	_status = UiTheme.label("", 15, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
	box.add_child(_status)
	_start = UiTheme.button("Start match", _on_start)
	box.add_child(UiTheme.row([
		UiTheme.expand(UiTheme.button("Leave", func() -> void: Net.leave())),
		UiTheme.expand(_start),
	]))
	box.add_child(UiTheme.label("Voice: hold V to talk, B switches Team / All. Empty slots are filled with bots.",
		13, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))


func _ready() -> void:
	Net.lobby_changed.connect(_refresh)
	_refresh()


func _process(delta: float) -> void:
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = 0.25
		_refresh_names()  # talking indicators


func _refresh() -> void:
	if Net.lobby.is_empty():
		_info.text = "Connecting..."
		_start.visible = false
		return
	if Net.is_server() and not Net.dedicated:
		_info.text = "Hosting on port %d. Others join with one of: %s" % [app.port, ", ".join(_lan_addresses())]
	else:
		_info.text = "Connected. %d / %d players" % [Net.lobby_players().size(), Net.MAX_HUMANS]
		if Net.room_code != "":
			_info.text += ". Friends join by typing the code or pasting the invite link into Join."
	_setup.set_config(Net.lobby["config"], Net.is_leader())
	_start.visible = Net.is_leader()
	_status.text = "Match in progress. You'll join next round." if Net.lobby["in_match"] \
		else ("" if Net.is_leader() else "Waiting for the host to start...")
	_refresh_names()


func _refresh_names() -> void:
	if Net.lobby.is_empty():
		return
	for t in 2:
		for c in _teams[t].get_children():
			c.queue_free()
	var players := Net.lobby_players()
	for id: int in players:
		var p: Dictionary = players[id]
		var text := String(p["name"])
		if id == int(Net.lobby["leader"]):
			text += "  (host)" if id == 1 and not Net.dedicated else "  (leader)"
		if id == Net.my_id():
			text += "  - you"
		if (id == Net.my_id() and Voice.transmitting) or Voice.is_talking(id):
			text += "  [talking]"
		_teams[int(p["team"])].add_child(UiTheme.label(text, 17))


func _on_start() -> void:
	var cfg := _setup.get_config()
	var custom := {}
	if cfg.map_kind == MatchConfig.MapKind.CUSTOM:
		var level := LevelStore.load_level(cfg.custom_level_name)
		var problem := "Couldn't load that level." if level == null else LevelStore.validate(level)
		if problem != "":
			_status.text = problem
			return
		custom = level.to_dict()
	Net.request_start(custom)


static func _lan_addresses() -> PackedStringArray:
	var out := PackedStringArray()
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	if out.is_empty():
		out.append("127.0.0.1")
	return out
