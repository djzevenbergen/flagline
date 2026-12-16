class_name MatchWorld
extends Node2D
## One CTF match: level, players, flags and rules.
##
## Mode.AUTHORITY runs the real simulation (offline, or on the server).
## Mode.REPLICA is an online client: it predicts the local player from its
## own inputs, corrects against server snapshots by re-simulating unacknowledged
## inputs, and interpolates everyone else slightly in the past.
##
## Rules:
## - Touch an enemy flag to pick it up. Carry it across the center line onto
##   your own half to score.
## - Touch an enemy while they are on YOUR half to tag them. Tagged players
##   respawn at their base after a short delay, and a carried flag goes home.

signal message(text: String)
signal score_changed(scores: Array)
signal match_over(winner: int)

enum Mode { AUTHORITY, REPLICA }

const TEAM_COLORS: Array[Color] = [Color("3fb8ff"), Color("ff7a45")]
const TEAM_NAMES: Array[String] = ["Blue", "Orange"]
const VIEW_SIZE := Vector2(1280, 720)  # world-space viewport at zoom 1
const BOT_NAMES := ["Vex", "Moth", "Pike", "Rook", "Juno", "Sable", "Quill", "Nyx", "Bram", "Tilde"]
const SNAPSHOT_EVERY := 2     # physics ticks between snapshots (30 Hz)
const INTERP_TICKS := 6.0     # how far in the past remote players are shown
const MAX_HISTORY := 180
const MAX_INPUT_BACKLOG := 4

var config: MatchConfig
var level: LevelData
var level_view: LevelView
var nav: NavGraph
var mode := Mode.AUTHORITY
var networked := false
var players: Array[Player] = []
var flags: Array[Flag] = []
var scores := [0, 0]
var local_player: Player = null
var local_brain: BotBrain = null  # autopilot for automated tests
var is_over := false
var tick := 0
var tag_count := 0
var capture_count := 0
# Prediction stats (client): how far corrections moved the local player.
var correction_total := 0.0
var correction_count := 0
var correction_max := 0.0

var _bots := {}           # Player -> BotBrain (authority)
var _input_queues := {}   # peer -> Array of [seq, PlayerInput] (authority)
var _last_input := {}     # peer -> PlayerInput
var _last_seq := {}       # peer -> int, last input applied
var _snaps: Array = []    # recent snapshots (replica)
var _pending_snap: Array = []
var _server_tick := 0.0
var _seq := 0
var _history: Array = []  # [seq, PlayerInput] not yet acknowledged (replica)


## Assign humans to team slots (moving extras to the other team if one is
## full) and fill the rest with bots. Each entry: {slot, team, name, peer};
## peer 0 means a bot.
static func make_roster(cfg: MatchConfig, humans: Array) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = cfg.seed_value
	var names := BOT_NAMES.duplicate()
	for i in range(names.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: String = names[i]
		names[i] = names[j]
		names[j] = tmp
	var teams := [[], []]
	var overflow := []
	for h: Dictionary in humans:
		var t := clampi(int(h["team"]), 0, 1)
		if teams[t].size() < cfg.team_size:
			teams[t].append(h)
		else:
			overflow.append(h)
	for h: Dictionary in overflow:
		for t in 2:
			if teams[t].size() < cfg.team_size:
				teams[t].append(h)
				break
	var roster := []
	for t in 2:
		for i in cfg.team_size:
			var entry := {"slot": roster.size(), "team": t, "name": "", "peer": 0}
			if i < teams[t].size():
				entry["name"] = teams[t][i]["name"]
				entry["peer"] = int(teams[t][i]["peer"])
			else:
				entry["name"] = String(names.pop_back())
			roster.append(entry)
	return roster


func setup(cfg: MatchConfig, lvl: LevelData, roster: Array, world_mode: Mode, local_peer: int, is_networked: bool) -> void:
	config = cfg
	level = lvl
	mode = world_mode
	networked = is_networked
	level_view = LevelView.new()
	add_child(level_view)
	level_view.build(level)
	nav = NavGraph.new(level)

	for t in 2:
		var f := Flag.new()
		f.team = t
		f.home = level.cell_center(level.flag_cells[t])
		f.position = f.home
		add_child(f)
		flags.append(f)

	var rng := RandomNumberGenerator.new()
	rng.seed = cfg.seed_value
	var per_team := [0, 0]
	var bots_per_team := [0, 0]
	for e: Dictionary in roster:
		var p := Player.new()
		p.slot = int(e["slot"])
		p.team = int(e["team"])
		p.peer_id = int(e["peer"])
		p.is_bot = p.peer_id == 0
		p.display_name = String(e["name"])
		var spawns: Array = level.spawn_cells[p.team]
		var cell: Vector2i = spawns[per_team[p.team] % spawns.size()]
		per_team[p.team] += 1
		# Cell center is 12px above the floor; the body is 28px tall.
		p.spawn_position = level.cell_center(cell) + Vector2(0, -2)
		p.position = p.spawn_position
		add_child(p)
		players.append(p)
		if p.peer_id != 0 and p.peer_id == local_peer:
			local_player = p
		if p.is_bot and mode == Mode.AUTHORITY:
			var role := BotBrain.Role.ATTACK
			if cfg.team_size >= 2 and bots_per_team[p.team] == 0:
				role = BotBrain.Role.DEFEND
			bots_per_team[p.team] += 1
			_bots[p] = BotBrain.new(role, rng.randi())

	var overlay := WorldOverlay.new()
	overlay.world = self
	add_child(overlay)


## The player the camera should follow.
func camera_focus() -> Player:
	if local_player != null:
		return local_player
	return players[0] if not players.is_empty() else null


func player_for_peer(peer: int) -> Player:
	if peer == 0:
		return null
	for p in players:
		if p.peer_id == peer:
			return p
	return null


func _physics_process(delta: float) -> void:
	tick += 1
	if mode == Mode.REPLICA:
		_replica_tick(delta)
		return
	if is_over:
		return
	for p in players:
		if not p.alive:
			if p.peer_id != 0 and p != local_player:
				_next_remote_input(p.peer_id)  # keep acknowledging while dead
			p.respawn_timer -= delta
			if p.respawn_timer <= 0.0:
				p.respawn()
			continue
		p.input = _input_for(p, delta)
		_update_lock(p)
		p.simulate(delta)
	_resolve_flags()
	_resolve_tags()
	if networked and tick % SNAPSHOT_EVERY == 0:
		Net.broadcast_snapshot(build_snapshot())


func _input_for(p: Player, delta: float) -> PlayerInput:
	if p.peer_id == 0:
		return (_bots[p] as BotBrain).think(p, self, delta)
	if p == local_player:
		return local_brain.think(p, self, delta) if local_brain != null else PlayerInput.from_local()
	return _next_remote_input(p.peer_id)


# --- Server side of networking ----------------------------------------------

func queue_input(peer: int, seq: int, packed: PackedByteArray) -> void:
	var q: Array = _input_queues.get(peer, [])
	if not q.is_empty() and seq <= int(q[-1][0]):
		return
	if seq <= int(_last_seq.get(peer, -1)):
		return
	q.append([seq, PlayerInput.unpack(packed)])
	_input_queues[peer] = q


func _next_remote_input(peer: int) -> PlayerInput:
	var q: Array = _input_queues.get(peer, [])
	if q.is_empty():
		# Late input: keep holding what they held, without repeating presses.
		var last: PlayerInput = _last_input.get(peer, PlayerInput.new())
		return last.held_copy()
	while q.size() > MAX_INPUT_BACKLOG:
		var dropped: Array = q.pop_front()
		(q[0][1] as PlayerInput).merge_presses(dropped[1])
	var e: Array = q.pop_front()
	_last_seq[peer] = int(e[0])
	_last_input[peer] = e[1]
	return e[1]


func build_snapshot() -> Array:
	var ps := []
	for p in players:
		ps.append(p.net_state(int(_last_seq.get(p.peer_id, -1)) if p.peer_id != 0 else -1))
	var fl := []
	for f in flags:
		fl.append(f.carrier.slot if f.carrier != null else -1)
	return [tick, ps, fl, scores]


## A human left mid-match: a bot takes over their player.
func peer_left(peer: int) -> void:
	var p := player_for_peer(peer)
	if p == null:
		return
	p.peer_id = 0
	p.is_bot = true
	_bots[p] = BotBrain.new(BotBrain.Role.ATTACK, randi())
	_event("msg", "%s left; a bot took over" % p.display_name)


func _event(kind: String, data: Variant) -> void:
	apply_event(kind, data)
	if networked:
		Net.broadcast_event(kind, data)


func apply_event(kind: String, data: Variant) -> void:
	match kind:
		"msg":
			message.emit(String(data))
		"score":
			scores = (data as Array).duplicate()
			score_changed.emit(scores)
		"over":
			is_over = true
			match_over.emit(int(data))


# --- Client side of networking ----------------------------------------------

func apply_snapshot(snap: Array) -> void:
	if mode != Mode.REPLICA:
		return
	if not _snaps.is_empty() and int(snap[0]) <= int(_snaps[-1][0]):
		return
	_snaps.append(snap)
	if _snaps.size() > 40:
		_snaps.pop_front()
	_server_tick = maxf(_server_tick, float(snap[0]))
	for i in flags.size():
		var carrier_slot := int(snap[2][i])
		flags[i].set_carrier(players[carrier_slot] if carrier_slot >= 0 else null)
	scores = (snap[3] as Array).duplicate()
	_pending_snap = snap  # reconcile inside the physics tick


func _replica_tick(delta: float) -> void:
	_server_tick += 1.0
	if not _pending_snap.is_empty():
		_reconcile(_pending_snap, delta)
		_pending_snap = []
	var lp := local_player
	if lp != null and lp.alive and not is_over:
		var inp := local_brain.think(lp, self, delta) if local_brain != null else PlayerInput.from_local()
		_seq += 1
		Net.send_input(_seq, inp.pack())
		_history.append([_seq, inp])
		if _history.size() > MAX_HISTORY:
			_history.pop_front()
		lp.input = inp
		_update_lock(lp)
		lp.simulate(delta)
	_interpolate_remotes()


func _reconcile(snap: Array, delta: float) -> void:
	var lp := local_player
	if lp == null:
		return
	var s: Array = snap[1][lp.slot]
	var alive := int(s[5]) & 1 != 0
	if not alive:
		if lp.alive:
			lp.kill(config.respawn_time)
		_history.clear()
		return
	if not lp.alive:
		lp.respawn()
	var ack := int(s[6])
	while not _history.is_empty() and int(_history[0][0]) <= ack:
		_history.pop_front()
	var before := lp.global_position
	lp.apply_net_state(s)
	for h: Array in _history:
		lp.input = h[1]
		lp.simulate(delta, false)
	var err := before - lp.global_position
	correction_total += err.length()
	correction_count += 1
	correction_max = maxf(correction_max, err.length())
	lp.add_visual_offset(err)


func _interpolate_remotes() -> void:
	if _snaps.is_empty():
		return
	var rt := _server_tick - INTERP_TICKS
	var a: Array = _snaps[0]
	var b: Array = _snaps[0]
	for i in range(_snaps.size() - 1, -1, -1):
		if float(_snaps[i][0]) <= rt:
			a = _snaps[i]
			b = _snaps[mini(i + 1, _snaps.size() - 1)]
			break
	var t := 0.0
	if int(b[0]) > int(a[0]):
		t = clampf((rt - float(a[0])) / float(int(b[0]) - int(a[0])), 0.0, 1.0)
	for p in players:
		if p == local_player:
			continue
		var sa: Array = a[1][p.slot]
		var sb: Array = b[1][p.slot]
		var alive := int(sb[5]) & 1 != 0
		if alive != p.alive:
			if alive:
				p.respawn()
			else:
				p.kill(0.0)
		if alive:
			p.show_remote(Vector2(sa[0], sa[1]).lerp(Vector2(sb[0], sb[1]), t), int(sb[4]), int(sb[5]) & 2 != 0)


# --- Lock-on ---------------------------------------------------------------

## The world-space rect a player can see. Lock-on and proximity voice both
## use it ("whoever is on my screen").
func view_rect_for(p: Player) -> Rect2:
	var size := level.pixel_size()
	var half := VIEW_SIZE * 0.5
	var c := p.global_position
	c.x = clampf(c.x, half.x, maxf(size.x - half.x, half.x))
	c.y = clampf(c.y, half.y, maxf(size.y - half.y, half.y))
	return Rect2(c - half, VIEW_SIZE)


func can_see(viewer: Player, other: Player) -> bool:
	return other.alive and view_rect_for(viewer).has_point(other.global_position)


func _update_lock(p: Player) -> void:
	if not p.input.lock:
		p.lock_target = null
		return
	if p.lock_target != null and can_see(p, p.lock_target):
		return  # keep the lock while L is held and the target is on screen
	p.lock_target = null
	var best := INF
	for other in players:
		if other.team == p.team or not can_see(p, other):
			continue
		var d := p.global_position.distance_squared_to(other.global_position)
		if d < best:
			best = d
			p.lock_target = other


# --- Rules (authority only) ------------------------------------------------

func _resolve_flags() -> void:
	for f in flags:
		if f.carrier != null:
			var c := f.carrier
			if level.side_of(c.global_position.x) == c.team:
				_capture(c, f)
			continue
		for p in players:
			if p.alive and p.team != f.team and p.carrying_flag == null \
					and p.global_position.distance_to(f.position) < 22.0:
				f.pick_up(p)
				_event("msg", "%s grabbed the %s flag" % [p.display_name, TEAM_NAMES[f.team]])
				break


func _resolve_tags() -> void:
	for a in players:
		if not a.alive:
			continue
		for b in players:
			if b.team == a.team or not b.alive:
				continue
			# a tags b when b is trespassing on a's half.
			if level.side_of(b.global_position.x) != a.team:
				continue
			var d := (a.global_position - b.global_position).abs()
			if d.x < Player.SIZE.x + 2.0 and d.y < Player.SIZE.y:
				_tag(b, a)


func _tag(victim: Player, by: Player) -> void:
	tag_count += 1
	var had_flag := victim.carrying_flag != null
	if had_flag:
		victim.carrying_flag.reset()
	victim.kill(config.respawn_time)
	var suffix := " and returned the flag" if had_flag else ""
	_event("msg", "%s tagged %s%s" % [by.display_name, victim.display_name, suffix])


func _capture(carrier: Player, f: Flag) -> void:
	capture_count += 1
	f.reset()
	var new_scores := scores.duplicate()
	new_scores[carrier.team] += 1
	_event("msg", "%s captured the %s flag!" % [carrier.display_name, TEAM_NAMES[f.team]])
	_event("score", new_scores)
	if new_scores[carrier.team] >= config.score_to_win:
		_event("over", carrier.team)


func nearest_enemy_on_side(p: Player, side: int) -> Player:
	var best: Player = null
	var best_d := INF
	for other in players:
		if other.team == p.team or not other.alive or level.side_of(other.global_position.x) != side:
			continue
		var d := p.global_position.distance_squared_to(other.global_position)
		if d < best_d:
			best_d = d
			best = other
	return best
