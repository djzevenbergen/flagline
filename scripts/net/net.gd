extends Node
## Online play: lobby, match start, input/snapshot relay and voice routing.
##
## The server is either a hosting player (peer 1 plays too) or a dedicated
## headless instance (`--server`). It runs MatchWorld in AUTHORITY mode;
## clients send PlayerInput and render snapshots. Transport is WebSockets,
## which works on every Godot export including browsers.

signal lobby_changed
signal match_started(config: MatchConfig, level: LevelData, roster: Array, authority: bool)
signal returned_to_lobby
signal left(reason: String)

const DEFAULT_PORT := 9080
const MAX_HUMANS := 6
const MAX_PER_TEAM := 3
const RETURN_TO_LOBBY_DELAY := 6.0

var online := false
var dedicated := false
var world: MatchWorld = null
## {"leader": peer, "in_match": bool, "config": Dictionary,
##  "players": {peer: {"name": String, "team": int}}}
var lobby := {}
var _current_match: Array = []
## Set while in a room from the room service (see server/README.md).
var room_code := ""
var room_server := ""
var _local_sender := 0  # set while the host calls server functions directly


func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: _shutdown("Could not connect to the server."))
	multiplayer.server_disconnected.connect(func() -> void: _shutdown("Disconnected from the server."))
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func is_server() -> bool:
	return online and multiplayer.is_server()


## True once the connection is actually up (joining takes a moment).
func connected() -> bool:
	return online and multiplayer.multiplayer_peer != null \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func my_id() -> int:
	return multiplayer.get_unique_id()


func is_leader() -> bool:
	return online and int(lobby.get("leader", 0)) == my_id()


func lobby_players() -> Dictionary:
	return lobby.get("players", {})


func team_count(team: int) -> int:
	var n := 0
	for id: int in lobby_players():
		if int(lobby_players()[id]["team"]) == team:
			n += 1
	return n


# --- Connecting -------------------------------------------------------------

func host(port: int, dedicated_server: bool) -> Error:
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_server(port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	dedicated = dedicated_server
	var cfg := MatchConfig.new()
	cfg.show_minimap = false  # online matches default to no minimap (the leader can turn it on)
	lobby = {"leader": 0, "in_match": false, "config": cfg.to_dict(), "players": {}}
	if not dedicated:
		lobby["players"][1] = {"name": Settings.player_name, "team": 0}
		lobby["leader"] = 1
		Voice.start_mic()
	_broadcast_lobby()
	return OK


## address: "host", "host:port", a full ws:// / wss:// URL, a room link
## (https://server/r/CODE) or a room code (uses Settings.online_server).
func join(address: String) -> Error:
	var url := address.strip_edges()
	var room := parse_room(url)
	room_code = ""
	room_server = ""
	if not room.is_empty():
		room_code = room["code"]
		room_server = room["server"]
		url = room_ws_url(room_server, room_code)
	elif not url.contains("://"):
		if not url.contains(":"):
			url += ":%d" % DEFAULT_PORT
		url = "ws://" + url
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_client(url)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	dedicated = false
	lobby = {}
	return OK


## {"server", "code"} if text is a room link or a room code, else {}.
static func parse_room(text: String) -> Dictionary:
	var t := text.strip_edges()
	var i := t.find("/r/")
	if i > 0:
		var code := t.substr(i + 3).trim_suffix("/").to_upper()
		if _is_code(code):
			return {"server": normalize_server(t.substr(0, i)), "code": code}
	if _is_code(t.to_upper()) and Settings.online_server.strip_edges() != "":
		return {"server": normalize_server(Settings.online_server), "code": t.to_upper()}
	return {}


static func _is_code(c: String) -> bool:
	if c.length() != 5:
		return false
	for ch in c:
		if not ((ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9")):
			return false
	return true


## "example.com" -> "https://example.com"; trailing slashes removed.
static func normalize_server(s: String) -> String:
	var t := s.strip_edges().trim_suffix("/")
	if not t.contains("://"):
		t = "https://" + t
	return t


static func room_ws_url(server: String, code: String) -> String:
	return server.replace("https://", "wss://").replace("http://", "ws://") + "/play/" + code


static func room_link(server: String, code: String) -> String:
	return server + "/r/" + code


func leave() -> void:
	_shutdown("")


func _shutdown(reason: String) -> void:
	if not online:
		return
	online = false
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	world = null
	lobby = {}
	_current_match = []
	room_code = ""
	room_server = ""
	Voice.stop_mic()
	left.emit(reason)


func _on_connected() -> void:
	register.rpc_id(1, Settings.player_name)
	Voice.start_mic()


func _on_peer_disconnected(id: int) -> void:
	if not is_server():
		return
	lobby_players().erase(id)
	if int(lobby["leader"]) == id:
		var ids := lobby_players().keys()
		ids.sort()
		lobby["leader"] = ids[0] if not ids.is_empty() else 0
	if world != null:
		world.peer_left(id)
	_broadcast_lobby()
	if dedicated and lobby_players().is_empty() and lobby["in_match"]:
		_end_match()


# --- Lobby ------------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func register(player_name: String) -> void:
	if not is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if lobby_players().size() >= MAX_HUMANS:
		_rejected.rpc_id(id, "That server is full.")
		return
	var clean := player_name.strip_edges().substr(0, 16)
	lobby_players()[id] = {"name": clean if clean != "" else "Player", "team": 0 if team_count(0) <= team_count(1) else 1}
	if int(lobby["leader"]) == 0:
		lobby["leader"] = id
	_broadcast_lobby()
	if lobby["in_match"] and not _current_match.is_empty():
		# Joined mid-match: watch now, play next round.
		_start_match.rpc_id(id, _current_match[0], _current_match[1], _current_match[2])


@rpc("authority", "call_remote", "reliable")
func _rejected(reason: String) -> void:
	_shutdown(reason)


func _broadcast_lobby() -> void:
	_lobby_state.rpc(lobby)
	lobby_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _lobby_state(state: Dictionary) -> void:
	lobby = state
	lobby_changed.emit()


func request_team(team: int) -> void:
	_call_server(&"_req_team", [team])


func request_config(cfg: Dictionary) -> void:
	_call_server(&"_req_config", [cfg])


## custom_level: the leader's saved level as a dict, when the map is CUSTOM.
func request_start(custom_level: Dictionary) -> void:
	_call_server(&"_req_start", [custom_level])


func _call_server(method: StringName, args: Array) -> void:
	if is_server():
		_local_sender = my_id()
		callv(method, args)
		_local_sender = 0
	elif online:
		callv(&"rpc_id", [1, method] + args)


func _sender() -> int:
	if _local_sender != 0:
		return _local_sender  # may be inside another peer's RPC, so don't ask multiplayer
	var s := multiplayer.get_remote_sender_id()
	return s if s != 0 else my_id()


@rpc("any_peer", "call_remote", "reliable")
func _req_team(team: int) -> void:
	var id := _sender()
	if not is_server() or lobby["in_match"] or not lobby_players().has(id):
		return
	team = clampi(team, 0, 1)
	if int(lobby_players()[id]["team"]) == team or team_count(team) >= MAX_PER_TEAM:
		return
	lobby_players()[id]["team"] = team
	_broadcast_lobby()


@rpc("any_peer", "call_remote", "reliable")
func _req_config(cfg: Dictionary) -> void:
	if not is_server() or _sender() != int(lobby["leader"]) or lobby["in_match"]:
		return
	lobby["config"] = MatchConfig.from_dict(cfg).to_dict()
	_broadcast_lobby()


@rpc("any_peer", "call_remote", "reliable")
func _req_start(custom_level: Dictionary) -> void:
	if not is_server() or _sender() != int(lobby["leader"]) or lobby["in_match"]:
		return
	var cfg := MatchConfig.from_dict(lobby["config"])
	var level: LevelData = null
	if cfg.map_kind == MatchConfig.MapKind.CUSTOM and not custom_level.is_empty():
		level = LevelData.from_dict(custom_level)
		if LevelStore.validate(level) != "":
			level = null
	if level == null:
		if cfg.map_kind != MatchConfig.MapKind.SEED:
			cfg.seed_value = randi() % 1000000
		level = MapPresets.level_for_config(cfg)  # preset maps are sent to clients like any level
	var humans := []
	for id: int in lobby_players():
		humans.append({"peer": id, "name": lobby_players()[id]["name"], "team": lobby_players()[id]["team"]})
	var roster := MatchWorld.make_roster(cfg, humans)
	lobby["in_match"] = true
	_current_match = [cfg.to_dict(), level.to_dict(), roster]
	_broadcast_lobby()
	_start_match.rpc(_current_match[0], _current_match[1], _current_match[2])


@rpc("authority", "call_local", "reliable")
func _start_match(cfg: Dictionary, level: Dictionary, roster: Array) -> void:
	match_started.emit(MatchConfig.from_dict(cfg), LevelData.from_dict(level), roster, multiplayer.is_server())


## Called by GameScreen once the world exists.
func attach_world(w: MatchWorld) -> void:
	world = w
	if is_server():
		w.match_over.connect(func(_winner: int) -> void:
			await get_tree().create_timer(RETURN_TO_LOBBY_DELAY).timeout
			if online and world == w:
				_end_match())


func _end_match() -> void:
	lobby["in_match"] = false
	_current_match = []
	_broadcast_lobby()
	_back_to_lobby.rpc()


@rpc("authority", "call_local", "reliable")
func _back_to_lobby() -> void:
	world = null
	returned_to_lobby.emit()


# --- Match traffic ------------------------------------------------------------

## Ultra mode class pick (ready = locked in).
func request_class(class_id: int, ready: bool) -> void:
	_call_server(&"_req_class", [class_id, ready])


@rpc("any_peer", "call_remote", "reliable")
func _req_class(class_id: int, ready: bool) -> void:
	if is_server() and world != null:
		world.set_class(_sender(), class_id, ready)


func send_input(seq: int, data: PackedByteArray) -> void:
	if not connected():
		return
	_input_frame.rpc_id(1, seq, data)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _input_frame(seq: int, data: PackedByteArray) -> void:
	if is_server() and world != null:
		world.queue_input(multiplayer.get_remote_sender_id(), seq, data)


func broadcast_snapshot(snap: Array) -> void:
	_snapshot.rpc(snap)


@rpc("authority", "call_remote", "unreliable_ordered")
func _snapshot(snap: Array) -> void:
	if world != null:
		world.apply_snapshot(snap)


func broadcast_event(kind: String, data: Variant) -> void:
	_event.rpc(kind, data)


@rpc("authority", "call_remote", "reliable")
func _event(kind: String, data: Variant) -> void:
	if world != null:
		world.apply_event(kind, data)


# --- Voice ------------------------------------------------------------------
# Clients send voice frames to the server, which forwards each one only to
# the players allowed to hear it (channel, team and proximity rules).

func send_voice(channel: int, data: PackedByteArray) -> void:
	if not connected():
		return
	if is_server():
		_route_voice(my_id(), channel, data)
	else:
		_voice_up.rpc_id(1, channel, data)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _voice_up(channel: int, data: PackedByteArray) -> void:
	if is_server():
		_route_voice(multiplayer.get_remote_sender_id(), channel, data)


func _route_voice(speaker: int, channel: int, data: PackedByteArray) -> void:
	for listener: int in lobby_players():
		if listener == speaker or not can_hear(listener, speaker, channel):
			continue
		if listener == my_id():
			Voice.play(speaker, data)
		else:
			_voice_down.rpc_id(listener, speaker, data)


@rpc("authority", "call_remote", "unreliable_ordered")
func _voice_down(speaker: int, data: PackedByteArray) -> void:
	Voice.play(speaker, data)


func team_of(peer: int) -> int:
	if world != null:
		var p := world.player_for_peer(peer)
		if p != null:
			return p.team
	if lobby_players().has(peer):
		return int(lobby_players()[peer]["team"])
	return -1


## Who hears whom:
## - Teammates always hear each other, near or far.
## - On the "All" channel enemies hear you too; with proximity voice on,
##   only enemies within PROXIMITY_RANGE of you.
## - On the "Team" channel enemies never hear you.
func can_hear(listener: int, speaker: int, channel: int) -> bool:
	var same_team := team_of(listener) == team_of(speaker)
	if same_team:
		return true
	if channel == Settings.VoiceChannel.TEAM:
		return false
	if world != null and lobby.get("in_match", false) and world.config.proximity_voice:
		var lp := world.player_for_peer(listener)
		var sp := world.player_for_peer(speaker)
		if lp == null or sp == null:
			return false  # spectators don't hear players' open chat in proximity matches
		return lp.global_position.distance_to(sp.global_position) <= PROXIMITY_RANGE
	return true


## Proximity voice range in pixels (about 15 tiles: the enemy right around you).
const PROXIMITY_RANGE := 360.0
