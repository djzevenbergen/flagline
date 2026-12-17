class_name GameScreen
extends Node
## A running match: world, camera, HUD, touch controls and the pause menu.
## The same screen is used offline, as host, as client and on a dedicated server.

signal leave_requested
signal rematch_requested(new_map: bool)  # offline only
signal story_next  # story mode: go to the next stage

var world: MatchWorld
var camera: Camera2D
var hud: Hud
var networked := false
var _restart_in := -1.0
var _pause: Control
var _picker: ClassPicker
var _local_peer := 1
var story_rank := 0  # set by App when a story win makes the local leaderboard
var _aim_with_mouse := not (DisplayServer.is_touchscreen_available() or TouchControls.forced)


func start(cfg: MatchConfig, level: LevelData, roster: Array, authority: bool, local_peer: int,
		is_networked: bool, autopilot := false) -> void:
	networked = is_networked
	_local_peer = local_peer
	world = MatchWorld.new()
	add_child(world)
	var mode := MatchWorld.Mode.AUTHORITY if authority else MatchWorld.Mode.REPLICA
	world.setup(cfg, level, roster, mode, local_peer, networked)
	if autopilot and world.local_player != null:
		world.local_brain = BotBrain.new(BotBrain.Role.ATTACK, randi())

	camera = Camera2D.new()
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 7.0
	var size := level.pixel_size()
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(size.x)
	camera.limit_bottom = int(size.y)
	world.add_child(camera)
	camera.make_current()
	camera.global_position = _camera_goal()
	camera.reset_smoothing()

	hud = Hud.new()
	add_child(hud)
	hud.bind(world, networked)
	var touch := TouchControls.new()
	touch.world = world
	add_child(touch)
	_build_pause_menu()
	if cfg.game_mode == MatchConfig.GameMode.ULTRA and world.local_player != null and not cfg.is_story():
		var layer := CanvasLayer.new()
		layer.layer = 15
		add_child(layer)
		_picker = ClassPicker.new()
		_picker.chosen.connect(_on_class_chosen)
		layer.add_child(_picker)

	if networked:
		Net.attach_world(world)
	elif cfg.is_story():
		# Deferred so App records the time (and story_rank) first.
		world.match_over.connect(func(w: int) -> void: _show_story_result.call_deferred(w))
	else:
		world.match_over.connect(func(_winner: int) -> void: _restart_in = 6.0)


func _camera_goal() -> Vector2:
	var focus := world.camera_focus()
	if focus == null:
		return world.level.pixel_size() * 0.5
	var goal := focus.global_position
	if focus.lock_target != null:
		goal = goal.lerp(focus.lock_target.global_position, 0.4)
	return goal


func _process(delta: float) -> void:
	camera.global_position = _camera_goal()
	for p in world.players:
		if p.peer_id == 0:
			p.talking = false
		elif p == world.local_player:
			p.talking = Voice.transmitting
		else:
			p.talking = Voice.is_talking(p.peer_id)
	_update_visibility()
	_update_aim()
	if _picker != null:
		if world.pick_left > 0.0:
			_picker.visible = true
			_picker.set_time_left(world.pick_left)
		elif not _picker.mid_match:
			_picker.visible = false
		if _picker.visible and world.local_player != null:
			_picker.show_levels(world.local_player.class_xp)
		if Input.is_action_just_pressed("change_class") and world.pick_left <= 0.0 and not _pause.visible:
			if _picker.visible:
				_picker.close()
			else:
				_open_class_menu()
	if Input.is_action_just_pressed("pause"):
		_toggle_pause()
	if not networked:
		if Input.is_action_just_pressed("regenerate") and not _pause.visible and not world.config.is_story():
			rematch_requested.emit(true)
		if _restart_in > 0.0:
			_restart_in -= delta
			if _restart_in <= 0.0:
				rematch_requested.emit(true)


## Aim comes from the mouse, or the right stick once it's pushed.
func _update_aim() -> void:
	var p := world.local_player
	if p == null:
		PlayerInput.local_aim = Vector2.ZERO
		return
	var stick := Vector2.ZERO
	for pad in Input.get_connected_joypads():
		var v := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		if v.length() > stick.length():
			stick = v
	if AbilityStick.aiming:
		PlayerInput.local_aim = Vector2.ZERO  # the touch stick sends its aim when released
		world.local_aim_active = true
		return
	if stick.length() > 0.35:
		_aim_with_mouse = false
		PlayerInput.local_aim = stick.normalized() * lerpf(60.0, 420.0, clampf((stick.length() - 0.35) / 0.6, 0.0, 1.0))
	elif _aim_with_mouse:
		PlayerInput.local_aim = world.get_global_mouse_position() - p.global_position
	else:
		PlayerInput.local_aim = Vector2.ZERO  # stick let go: abilities use their defaults
	world.local_aim_active = _aim_with_mouse or stick.length() > 0.35


func _unhandled_input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION or TouchControls.forced:
		return  # a touch screen tap, already handled by the touch buttons
	if event is InputEventMouseMotion:
		_aim_with_mouse = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_aim_with_mouse = true
		if not _pause.visible and world.pick_left <= 0.0 and not (_picker != null and _picker.visible):
			PlayerInput.mouse_ability = true


## Ultra mode: change class mid-match (applies on respawn, or now in testing mode).
func _open_class_menu() -> void:
	var p := world.local_player
	if _picker == null or p == null or world.pick_left > 0.0:
		return
	if _pause.visible:
		_toggle_pause()
	_picker.open_mid_match(p.class_id, p.pending_class, world.config.free_class_swap)


func _on_class_chosen(class_id: int, ready: bool) -> void:
	Settings.last_class = class_id
	Settings.save()
	if networked:
		Net.request_class(class_id, ready)
	else:
		world.set_class(_local_peer, class_id, ready)


## Smoke hides enemies from our team; our own hologram shows see-through to us.
func _update_visibility() -> void:
	var viewer := world.local_player.team if world.local_player != null else -1
	for p in world.players:
		p.visible = p.alive and not world.concealed_from(p, viewer)
	for h: Player in world.holograms.values():
		h.visible = not world.concealed_from(h, viewer)
		h.modulate.a = 0.55 if h.hologram_owner == world.local_player else 1.0


## Story mode: stage cleared / failed, with next, retry and back buttons.
func _show_story_result(winner: int) -> void:
	var cfg := world.config
	var won := winner == 0
	var layer := CanvasLayer.new()
	layer.layer = 18
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	layer.add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(380, 0)
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var last := cfg.story_stage + 1 >= Story.STAGE_COUNT
	var title := ("Story complete!" if last else "Stage cleared!") if won else "Defeated"
	box.add_child(UiTheme.label(title, 30, UiTheme.ACCENT if won else Color("ff9b7a"), HORIZONTAL_ALIGNMENT_CENTER))
	box.add_child(UiTheme.label("%s  ·  %s  ·  Stage %d: %s" % [Loadouts.class_name_of(cfg.story_character),
		Story.TIER_NAMES[cfg.story_tier], cfg.story_stage + 1, Story.stage(cfg.story_stage)["name"]],
		14, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	if won:
		var board := Leaderboard.story_board(cfg.story_character, cfg.story_tier, cfg.story_stage)
		var time_text := "Time  %s" % Leaderboard.format_time(world.match_time)
		if story_rank == 1:
			time_text += "   New best!"
		elif story_rank > 0:
			time_text += "   #%d on your leaderboard" % story_rank
		box.add_child(UiTheme.label(time_text, 20, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
		box.add_child(UiTheme.label("Best  %s" % Leaderboard.format_time(Leaderboard.best(board)),
			14, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	if won and not last and Story.player_level(cfg.story_stage + 1) > Story.player_level(cfg.story_stage):
		box.add_child(UiTheme.label("Your %s starts the next stage at Lv %d" % [
			Loadouts.class_name_of(cfg.story_character), Story.player_level(cfg.story_stage + 1)],
			15, Color(1, 0.85, 0.4), HORIZONTAL_ALIGNMENT_CENTER))
	if won and not last:
		var next := UiTheme.button("Next stage", func() -> void: story_next.emit())
		box.add_child(next)
		next.grab_focus()
	var retry := UiTheme.button("Play again" if won else "Retry", func() -> void: rematch_requested.emit(false))
	box.add_child(retry)
	if not won:
		retry.grab_focus()
	box.add_child(UiTheme.button("Story menu", func() -> void: leave_requested.emit()))


func _build_pause_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_pause = Control.new()
	_pause.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.theme = UiTheme.get_theme()
	_pause.visible = false
	layer.add_child(_pause)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(320, 0)
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	box.add_child(UiTheme.label("Paused" if not networked else "Menu", 28, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	box.add_child(UiTheme.button("Resume", _toggle_pause))
	if world.config.game_mode == MatchConfig.GameMode.ULTRA and world.local_player != null and not world.config.is_story():
		box.add_child(UiTheme.button("Change character", _open_class_menu))
	if world.config.is_story():
		box.add_child(UiTheme.button("Restart stage", func() -> void: rematch_requested.emit(false)))
	if not networked and not world.config.is_story():
		box.add_child(UiTheme.button("New map", func() -> void: rematch_requested.emit(true)))
	box.add_child(UiTheme.button("Leave match", func() -> void: leave_requested.emit()))


func _toggle_pause() -> void:
	_pause.visible = not _pause.visible
	if not networked:
		get_tree().paused = _pause.visible  # only pause offline games
