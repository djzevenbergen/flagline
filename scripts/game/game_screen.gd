class_name GameScreen
extends Node
## A running match: world, camera, HUD, touch controls and the pause menu.
## The same screen is used offline, as host, as client and on a dedicated server.

signal leave_requested
signal rematch_requested(new_map: bool)  # offline only

var world: MatchWorld
var camera: Camera2D
var hud: Hud
var networked := false
var _restart_in := -1.0
var _pause: Control


func start(cfg: MatchConfig, level: LevelData, roster: Array, authority: bool, local_peer: int,
		is_networked: bool, autopilot := false) -> void:
	networked = is_networked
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
	add_child(TouchControls.new())
	_build_pause_menu()

	if networked:
		Net.attach_world(world)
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
	if Input.is_action_just_pressed("pause"):
		_toggle_pause()
	if not networked:
		if Input.is_action_just_pressed("regenerate") and not _pause.visible:
			rematch_requested.emit(true)
		if _restart_in > 0.0:
			_restart_in -= delta
			if _restart_in <= 0.0:
				rematch_requested.emit(true)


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
	if not networked:
		box.add_child(UiTheme.button("New map", func() -> void: rematch_requested.emit(true)))
	box.add_child(UiTheme.button("Leave match", func() -> void: leave_requested.emit()))


func _toggle_pause() -> void:
	_pause.visible = not _pause.visible
	if not networked:
		get_tree().paused = _pause.visible  # only pause offline games
