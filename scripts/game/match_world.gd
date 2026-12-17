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
enum Fx { SHIELD, SMOKE, FLASH }

const TEAM_COLORS: Array[Color] = [Color("3fb8ff"), Color("ff7a45")]
const TEAM_NAMES: Array[String] = ["Blue", "Orange"]
const VIEW_SIZE := Vector2(1280, 720)  # world-space viewport at zoom 1
const BOT_NAMES := ["Vex", "Moth", "Pike", "Rook", "Juno", "Sable", "Quill", "Nyx", "Bram", "Tilde"]
const SNAPSHOT_EVERY := 2     # physics ticks between snapshots (30 Hz)
const INTERP_TICKS := 6.0     # how far in the past remote players are shown
const MAX_HISTORY := 180
const MAX_INPUT_BACKLOG := 4
const PICK_TIME := 15.0       # Ultra mode: seconds to choose a class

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
var match_time := 0.0     # seconds of play (after the pick phase), for leaderboards
var capture_count := 0
# Prediction stats (client): how far corrections moved the local player.
var correction_total := 0.0
var correction_count := 0
var correction_max := 0.0
# Ultra mode
var pick_left := 0.0      # > 0 while players are choosing classes (nobody moves)
var effects: Array = []   # {"type": Fx, "pos", "team", "owner" (slot), "t", "r"}
var holograms := {}       # owner slot -> Player (is_hologram)
var ability_uses := 0
var local_aim_active := false  # for drawing the aim reticle
var _holo_life := {}      # owner slot -> seconds left (authority)
var _holo_hop := {}       # owner slot -> seconds until the next show-off move
var _fx_rng := RandomNumberGenerator.new()
var _ready_peers := {}

## Testing (--bot-levels=A,B): a different bot level per team.
static var test_team_bot_levels: Array = []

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
	var team_count := [0, 0]  # teams can be uneven in story mode
	for e: Dictionary in roster:
		team_count[int(e["team"])] += 1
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
		p.level = level
		if e.has("class"):
			p.class_id = int(e["class"])  # story mode: set per character
		elif cfg.game_mode == MatchConfig.GameMode.ULTRA:
			# Bots pick at random; humans start on the first class until they choose.
			p.class_id = Loadouts.CHOICES[rng.randi() % Loadouts.CHOICES.size()] if p.is_bot else Loadouts.CHOICES[0]
		if e.has("xp"):
			p.add_xp(float(e["xp"]))
		add_child(p)
		players.append(p)
		if p.peer_id != 0 and p.peer_id == local_peer:
			local_player = p
		if p.is_bot and mode == Mode.AUTHORITY:
			var role := BotBrain.Role.ATTACK
			if team_count[p.team] >= 2 and bots_per_team[p.team] == 0:
				role = BotBrain.Role.DEFEND
			bots_per_team[p.team] += 1
			var bot_lv := cfg.bot_level if test_team_bot_levels.is_empty() else int(test_team_bot_levels[p.team])
			bot_lv = int(e.get("bot_level", bot_lv))
			_bots[p] = BotBrain.new(role, rng.randi(), bot_lv)

	var overlay := WorldOverlay.new()
	overlay.world = self
	add_child(overlay)
	for p in players:  # starting levels (story mode) aren't announced as level-ups
		for id: int in p.class_xp:
			_levels_seen[p.slot * 16 + id] = Loadouts.level_for(p.class_xp[id])
	if cfg.game_mode == MatchConfig.GameMode.ULTRA and not cfg.is_story():
		pick_left = PICK_TIME  # clients get the real value from snapshots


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
	if pick_left > 0.0:
		pick_left -= delta
		if pick_left <= 0.0 or _all_ready():
			pick_left = 0.0
			_event("msg", "Go!")
		if networked and tick % SNAPSHOT_EVERY == 0:
			Net.broadcast_snapshot(build_snapshot())
		return
	match_time += delta
	for p in players:
		if not p.alive:
			if p.peer_id != 0 and p != local_player:
				_next_remote_input(p.peer_id)  # keep acknowledging while dead
			p.respawn_timer -= delta
			if p.respawn_timer <= 0.0:
				if p.pending_class >= 0:
					p.set_class_now(p.pending_class)
					p.pending_class = -1
				p.respawn()
			continue
		p.input = _input_for(p, delta)
		_update_lock(p)
		p.simulate(delta)
		if p.pending_ability:
			p.pending_ability = false
			_spawn_ability(p)
		if p.blinked_from != Vector2.INF:
			ability_uses += 1
			_add_fx(Fx.FLASH, p.blinked_from, p.team, p.slot, 0.35, 22.0)
			_add_fx(Fx.FLASH, p.global_position, p.team, p.slot, 0.35, 22.0)
	_tick_holograms(delta)
	_tick_effects(delta)
	_resolve_flags()
	_resolve_tags()
	_announce_level_ups()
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
	var holos := []
	for slot: int in holograms:
		var h: Player = holograms[slot]
		holos.append([slot, h.global_position.x, h.global_position.y, h.facing, PlayerArt.NAMES.find(h.anim)])
	var fx := []
	for e: Dictionary in effects:
		fx.append([e["type"], e["pos"].x, e["pos"].y, e["team"], e["owner"], e["t"], e["r"]])
	return [tick, ps, fl, scores, pick_left, holos, fx]


# --- Abilities (authority) ------------------------------------------------------

## A player picked a class. Before the match it applies at once; during the
## match it waits for their next respawn, unless the match allows free swaps.
func set_class(peer: int, class_id: int, ready: bool) -> void:
	if config.game_mode != MatchConfig.GameMode.ULTRA or config.is_story():
		return
	var p := player_for_peer(peer)
	if p == null or not (class_id in Loadouts.CHOICES):
		return
	if pick_left > 0.0:
		p.set_class_now(class_id)
		if ready:
			_ready_peers[peer] = true
	elif config.free_class_swap and p.alive:
		_pop_hologram(p.slot, false)
		p.set_class_now(class_id)
		p.pending_class = -1
	else:
		p.pending_class = class_id if class_id != p.class_id else -1


func _all_ready() -> bool:
	for p in players:
		if p.peer_id != 0 and not _ready_peers.has(p.peer_id):
			return false
	return true


func _add_fx(type: Fx, pos: Vector2, team: int, owner: int, t: float, r: float) -> void:
	effects.append({"type": type, "pos": pos, "team": team, "owner": owner, "t": t, "r": r})


func _spawn_ability(p: Player) -> void:
	ability_uses += 1
	var lv := p.ability_level()
	match Loadouts.ability(p.class_id):
		Loadouts.Ability.SHIELD:
			_add_fx(Fx.SHIELD, p.global_position, p.team, p.slot, Loadouts.shield_time(lv), Loadouts.shield_radius(lv))
		Loadouts.Ability.SMOKE:
			_add_fx(Fx.SMOKE, p.global_position, p.team, p.slot, Loadouts.smoke_time(lv), Loadouts.smoke_radius(lv))
		Loadouts.Ability.HOLOGRAM:
			_pop_hologram(p.slot, false)
			var h := _make_hologram(p)
			h.global_position = p.global_position
			h.velocity = p.velocity
			var aim := p.input.aim
			if aim.length() < 8.0:
				aim = Vector2(p.facing * Loadouts.HOLOGRAM_DEFAULT_RUN, 0)
			aim = aim.limit_length(Loadouts.HOLOGRAM_MAX_RANGE)
			h.holo_target = p.global_position + aim
			h.facing = 1 if aim.x >= 0.0 else -1
			holograms[p.slot] = h
			_holo_life[p.slot] = Loadouts.hologram_time(lv)
			_holo_hop[p.slot] = 0.0


func _make_hologram(owner: Player) -> Player:
	var h := Player.new()
	h.class_id = owner.class_id
	h.is_hologram = true
	h.hologram_owner = owner
	h.slot = owner.slot
	h.team = owner.team
	h.display_name = owner.display_name
	h.is_bot = owner.is_bot
	h.level = level
	add_child(h)
	return h


func _tick_holograms(delta: float) -> void:
	for slot: int in holograms.keys():
		var h: Player = holograms[slot]
		var owner := players[slot]
		_holo_life[slot] -= delta
		if _holo_life[slot] <= 0.0 or not owner.alive:
			_pop_hologram(slot, true)
			continue
		h.input = _decoy_input(h, slot, delta)
		h.simulate(delta)
		for e in players:
			if e.team != h.team and e.alive and _touching(e, h):
				_pop_hologram(slot, true)
				owner.add_xp(Loadouts.HOLOGRAM_POP_XP, Loadouts.Id.PHANTOM)  # it did its job
				_event("msg", "%s popped a hologram" % e.display_name)
				break


## The hologram runs to its target, jumping over whatever is in the way, then
## hangs around there hopping, turning and dashing to look like a real player.
func _decoy_input(h: Player, slot: int, delta: float) -> PlayerInput:
	var inp := PlayerInput.new()
	var to := h.holo_target - h.global_position
	var arrived := absf(to.x) < 14.0
	_holo_hop[slot] = float(_holo_hop[slot]) - delta
	if not arrived:
		inp.move = signf(to.x)
		var blocked := h.is_on_wall() or h.wall_side() != 0
		var below_target := to.y < -30.0 and absf(to.x) < 160.0
		if h.is_on_floor() and (blocked or below_target):
			inp.jump_pressed = true
		inp.jump = h.velocity.y < 0.0  # hold for full height
		if blocked and not h.is_on_floor():
			inp.jump_pressed = true  # wall-jump up
	elif _holo_hop[slot] <= 0.0:
		# Distracting stuff: hop, turn around, dash.
		_holo_hop[slot] = _fx_rng.randf_range(0.35, 0.7)
		h.holo_target.x += _fx_rng.randf_range(-70.0, 70.0)
		inp.jump_pressed = _fx_rng.randf() < 0.7
		inp.dash_pressed = _fx_rng.randf() < 0.25
	inp.jump = inp.jump or inp.jump_pressed
	return inp


func _pop_hologram(slot: int, flash: bool) -> void:
	if not holograms.has(slot):
		return
	var h: Player = holograms[slot]
	if flash:
		_add_fx(Fx.FLASH, h.global_position, h.team, slot, 0.35, 26.0)
	holograms.erase(slot)
	_holo_life.erase(slot)
	_holo_hop.erase(slot)
	h.queue_free()


func _tick_effects(delta: float) -> void:
	for e: Dictionary in effects:
		e["t"] -= delta
		if e["type"] == Fx.SHIELD:
			var owner := players[int(e["owner"])]
			if owner.alive:
				e["pos"] = owner.global_position  # the bubble moves with its caster
	effects = effects.filter(func(e: Dictionary) -> bool: return e["t"] > 0.0)


## True if p is inside a teammate's shield. The first block each shield makes
## gives its caster bonus XP.
func _shielded(p: Player) -> bool:
	for e: Dictionary in effects:
		if e["type"] == Fx.SHIELD and e["team"] == p.team and p.global_position.distance_to(e["pos"]) <= e["r"]:
			if not e.get("blocked", false):
				e["blocked"] = true
				players[int(e["owner"])].add_xp(Loadouts.SHIELD_BLOCK_XP, Loadouts.Id.WARDEN)
			return true
	return false


var _levels_seen := {}  # slot * 16 + class -> level announced


func _announce_level_ups() -> void:
	if config.game_mode != MatchConfig.GameMode.ULTRA:
		return
	for p in players:
		for id: int in p.class_xp:
			var key := p.slot * 16 + id
			var lv := Loadouts.level_for(p.class_xp[id])
			if lv > int(_levels_seen.get(key, 1)):
				_levels_seen[key] = lv
				var who := p.display_name if p.display_name.begins_with(Loadouts.class_name_of(id)) \
					else "%s's %s" % [p.display_name, Loadouts.class_name_of(id)]
				_event("msg", "%s reached level %d" % [who, lv])


## True if `target` is hidden from players on `viewer_team` by enemy smoke.
func concealed_from(target: Player, viewer_team: int) -> bool:
	if viewer_team < 0 or target.team == viewer_team:
		return false
	for e: Dictionary in effects:
		if e["type"] == Fx.SMOKE and e["team"] != viewer_team \
				and target.global_position.distance_to(e["pos"]) <= e["r"]:
			return true
	return false


func _touching(a: Player, b: Player) -> bool:
	var d := (a.global_position - b.global_position).abs()
	return d.x < Player.SIZE.x + 2.0 and d.y < Player.SIZE.y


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
	if snap.size() > 6:
		pick_left = float(snap[4])
		for p in players:
			p.class_id = int(snap[1][p.slot][16])
		_sync_holograms(snap[5])
		effects.clear()
		for f: Array in snap[6]:
			effects.append({"type": int(f[0]), "pos": Vector2(f[1], f[2]), "team": int(f[3]),
				"owner": int(f[4]), "t": float(f[5]), "r": float(f[6])})
	_pending_snap = snap  # reconcile inside the physics tick


func _sync_holograms(list: Array) -> void:
	var seen := {}
	for hs: Array in list:
		var slot := int(hs[0])
		seen[slot] = true
		if not holograms.has(slot):
			var h := _make_hologram(players[slot])
			h.global_position = Vector2(hs[1], hs[2])
			holograms[slot] = h
		var holo: Player = holograms[slot]
		holo.show_remote(holo.global_position.lerp(Vector2(hs[1], hs[2]), 0.6), int(hs[3]), false, int(hs[4]))
	for slot: int in holograms.keys():
		if not seen.has(slot):
			(holograms[slot] as Player).queue_free()
			holograms.erase(slot)


func _replica_tick(delta: float) -> void:
	_server_tick += 1.0
	if not _pending_snap.is_empty():
		_reconcile(_pending_snap, delta)
		_pending_snap = []
	var lp := local_player
	if lp != null and lp.alive and not is_over and pick_left <= 0.0:
		var inp := local_brain.think(lp, self, delta) if local_brain != null else PlayerInput.from_local()
		inp.aim = PlayerInput.unpack(inp.pack()).aim  # predict with exactly what the server will get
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
	if err.length() > 20.0 and OS.get_cmdline_user_args().has("--trace-corr"):  # debug: log big prediction corrections
		print("CORR %.0f class=%s anim=%s hook=%s cd=%.2f hist=%d" % [err.length(), Loadouts.class_name_of(lp.class_id), lp.anim, lp.hook_on, lp.ability_cd, _history.size()])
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
			p.show_remote(Vector2(sa[0], sa[1]).lerp(Vector2(sb[0], sb[1]), t), int(sb[4]), int(sb[5]) & 2 != 0,
				int(sb[15]) if sb.size() > 15 else 0)
			if sb.size() > 20:
				p.hook_on = int(sb[18]) != 0
				p.hook_point = Vector2(sb[19], sb[20])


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
	return other.alive and view_rect_for(viewer).has_point(other.global_position) \
		and not concealed_from(other, viewer.team)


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
			if level.side_of(b.global_position.x) != a.team or _shielded(b):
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


## Bots use this to pick who to chase; holograms fool them, smoke hides from them.
func nearest_enemy_on_side(p: Player, side: int) -> Player:
	var best: Player = null
	var best_d := INF
	var candidates: Array[Player] = players.duplicate()
	for h: Player in holograms.values():
		candidates.append(h)
	for other in candidates:
		if other.team == p.team or not other.alive or level.side_of(other.global_position.x) != side \
				or concealed_from(other, p.team):
			continue
		var d := p.global_position.distance_squared_to(other.global_position)
		if d < best_d:
			best_d = d
			best = other
	return best
