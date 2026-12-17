class_name EditorScreen
extends Node
## Level editor. Paint tiles, place flags and spawns, check, save, playtest.
##
## Mouse: left = use tool, right = erase, middle-drag or WASD/arrows = pan,
## wheel = zoom. Mirror (on by default) keeps both halves identical so the
## map stays fair; flags and spawns mirror too.
##
## Preset maps (MapPresets) can be loaded, edited and, when running from the
## project folder, saved back to res://maps with "Save preset".

enum Tool { PAINT, ERASE, FLAG, SPAWN, WATER }

var app: App
var level: LevelData
var tool := Tool.PAINT
var mirror := true
var _view: LevelView
var _marks: EditorMarks
var _camera: Camera2D
var _stroke := 0          # 0 none, 1 paint, -1 erase
var _panning := false
var _status: Label
var _name: LineEdit
var _load: OptionButton
var _tool_buttons: Array[Button] = []
var _theme: OptionButton
var _preset_id := ""   # set when a preset map is loaded


func _init(a: App) -> void:
	app = a
	level = app.editor_level if app.editor_level != null else LevelData.blank(LevelGenerator.WIDTH, LevelGenerator.HEIGHT)
	app.editor_level = level


func _ready() -> void:
	_view = LevelView.new()
	add_child(_view)
	_view.build(level, false)
	_marks = EditorMarks.new()
	_marks.editor = self
	add_child(_marks)
	_camera = Camera2D.new()
	_camera.position = level.pixel_size() * 0.5
	_camera.zoom = Vector2(0.45, 0.45)
	add_child(_camera)
	_camera.make_current()
	_build_ui()
	_select_tool(Tool.PAINT)
	_set_status("Left click: paint (or water)   Right click: erase   Middle drag / WASD: pan   Wheel: zoom")


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiTheme.get_theme()
	layer.add_child(root)

	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	root.add_child(bar)
	var v := VBoxContainer.new()
	bar.add_child(v)
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	v.add_child(row1)
	for t in [Tool.PAINT, Tool.ERASE, Tool.FLAG, Tool.SPAWN, Tool.WATER]:
		var b := Button.new()
		b.text = ["Paint", "Erase", "Flag", "Spawn", "Water"][t]
		b.toggle_mode = true
		var tt: Tool = t
		b.pressed.connect(func() -> void: _select_tool(tt))
		row1.add_child(b)
		_tool_buttons.append(b)
	var mirror_box := CheckBox.new()
	mirror_box.text = "Mirror"
	mirror_box.button_pressed = mirror
	mirror_box.toggled.connect(func(on: bool) -> void: mirror = on)
	row1.add_child(mirror_box)
	_theme = OptionButton.new()
	for id: String in MapThemes.THEMES:
		_theme.add_item("Look: " + String(MapThemes.THEMES[id]["name"]))
	_theme.item_selected.connect(func(i: int) -> void:
		level.theme = MapThemes.THEMES.keys()[i]
		_view.queue_redraw())
	row1.add_child(_theme)
	row1.add_child(VSeparator.new())
	row1.add_child(UiTheme.button("Blank", func() -> void: _replace(LevelData.blank(level.width, level.height))))
	row1.add_child(UiTheme.button("Generate", func() -> void: _replace(LevelGenerator.generate(randi() % 1000000))))
	row1.add_child(UiTheme.button("Check", _check))
	row1.add_child(UiTheme.button("Playtest", _playtest))
	row1.add_child(UiTheme.button("Back", app.show_menu))

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	v.add_child(row2)
	_name = LineEdit.new()
	_name.placeholder_text = "level name"
	_name.custom_minimum_size = Vector2(220, 0)
	_name.text = app.editor_level_name
	row2.add_child(_name)
	row2.add_child(UiTheme.button("Save", _save))
	_load = OptionButton.new()
	_load.custom_minimum_size = Vector2(220, 0)
	row2.add_child(_load)
	row2.add_child(UiTheme.button("Load", _load_selected))
	if not OS.has_feature("template"):  # running from the project folder: presets are writable
		row2.add_child(UiTheme.button("Save preset", _save_preset))
	_status = UiTheme.label("", 15, UiTheme.MUTED)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.clip_text = true
	row2.add_child(_status)
	_refresh_load_list()


func _refresh_load_list() -> void:
	_load.clear()
	for id: String in MapPresets.ids():
		_load.add_item("Preset: %s (%s)" % [MapPresets.title(id), id])
	for n in LevelStore.list():
		_load.add_item(n)
	_sync_theme()


func _sync_theme() -> void:
	if _theme != null:
		_theme.select(maxi(MapThemes.THEMES.keys().find(level.theme), 0))


func _set_status(text: String, bad := false) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", Color("ff9b7a") if bad else UiTheme.MUTED)


func _select_tool(t: Tool) -> void:
	tool = t
	for i in _tool_buttons.size():
		_tool_buttons[i].button_pressed = i == t


func _replace(new_level: LevelData) -> void:
	level = new_level
	app.editor_level = level
	_view.build(level, false)
	_marks.queue_redraw()
	_sync_theme()


func _check() -> void:
	level.enforce_border()
	var problem := LevelStore.validate(level)
	if problem == "":
		_set_status("Looks good: every spawn can reach the enemy flag and get back.")
	else:
		_set_status(problem, true)
	_view.queue_redraw()


func _save() -> void:
	var n := LevelStore.sanitize(_name.text)
	if n == "":
		_set_status("Give the level a name first.", true)
		return
	level.enforce_border()
	var problem := LevelStore.validate(level)
	if LevelStore.save(n, level) != OK:
		_set_status("Couldn't save.", true)
		return
	app.editor_level_name = n
	_refresh_load_list()
	_set_status("Saved %s.%s" % [n, "" if problem == "" else " Not playable yet: " + problem], problem != "")


func _load_selected() -> void:
	if _load.selected < 0:
		return
	var presets := MapPresets.ids()
	if _load.selected < presets.size():
		_preset_id = presets[_load.selected]
		_replace(MapPresets.load_preset(_preset_id))
		_name.text = _preset_id
		_set_status("Loaded preset %s. Edit it, then Save preset to update res://maps/%s.json." % [level.title, _preset_id])
		return
	_preset_id = ""
	var n := _load.get_item_text(_load.selected)
	var l := LevelStore.load_level(n)
	if l == null:
		_set_status("Couldn't load %s." % n, true)
		return
	_name.text = n
	app.editor_level_name = n
	_replace(l)
	_set_status("Loaded %s." % n)


## Write the map back over its preset file (res://maps/<id>.json).
func _save_preset() -> void:
	var id := _preset_id if _preset_id != "" else level.theme
	if not MapPresets.PRESETS.has(id):
		_set_status("Load a preset first (or pick a preset's look) to save over it.", true)
		return
	level.enforce_border()
	var problem := LevelStore.validate(level)
	if problem != "":
		_set_status("Not saved: " + problem, true)
		return
	level.theme = id
	level.title = MapPresets.title(id)
	if MapPresets.save_preset(id, level) != OK:
		_set_status("Couldn't write res://maps/%s.json." % id, true)
		return
	_set_status("Saved preset %s to res://maps/%s.json." % [level.title, id])


func _playtest() -> void:
	level.enforce_border()
	var problem := LevelStore.validate(level)
	if problem != "":
		_set_status(problem, true)
		return
	var cfg := MatchConfig.new()
	cfg.map_kind = MatchConfig.MapKind.CUSTOM
	cfg.seed_value = randi()
	app.start_offline(cfg, level.copy(), true)


# --- Input ----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				_stroke = 0
				if mb.pressed:
					_use_tool(_cell_at_mouse(), true)
			MOUSE_BUTTON_RIGHT:
				_stroke = -1 if mb.pressed else 0
				if mb.pressed:
					_paint(_cell_at_mouse(), false)
			MOUSE_BUTTON_MIDDLE:
				_panning = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				_zoom(1.1)
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom(1.0 / 1.1)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			_camera.position -= mm.relative / _camera.zoom
		elif _stroke != 0:
			_paint(_cell_at_mouse(), _stroke > 0)
		_marks.queue_redraw()
	elif event is InputEventMagnifyGesture:
		_zoom((event as InputEventMagnifyGesture).factor)
	elif event is InputEventPanGesture:
		_camera.position += (event as InputEventPanGesture).delta * 12.0 / _camera.zoom


func _process(delta: float) -> void:
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var pan := Input.get_vector("move_left", "move_right", "jump", "ui_down")
	if Input.is_key_pressed(KEY_S):
		pan.y = 1.0
	_camera.position += pan * 900.0 * delta / _camera.zoom.x


func _zoom(f: float) -> void:
	_camera.zoom = (_camera.zoom * f).clamp(Vector2(0.2, 0.2), Vector2(2.5, 2.5))


func _cell_at_mouse() -> Vector2i:
	return Vector2i((_view.get_global_mouse_position() / LevelData.TILE).floor())


func _use_tool(c: Vector2i, _pressed: bool) -> void:
	match tool:
		Tool.PAINT:
			_stroke = 1
			_paint(c, true)
		Tool.ERASE:
			_stroke = -1
			_paint(c, false)
		Tool.FLAG:
			_place_flag(c)
		Tool.SPAWN:
			_toggle_spawn(c)
		Tool.WATER:
			_stroke = 1
			_paint(c, true)


func _mirror_cell(c: Vector2i) -> Vector2i:
	return Vector2i(level.width - 1 - c.x, c.y)


func _paint(c: Vector2i, solid: bool) -> void:
	if not level.in_bounds(c.x, c.y):
		return
	var cells := [c]
	if mirror:
		cells.append(_mirror_cell(c))
	for cell: Vector2i in cells:
		var border := cell.x == 0 or cell.y == 0 or cell.x == level.width - 1 or cell.y == level.height - 1
		if not border:
			var t := LevelData.EMPTY
			if solid:
				t = LevelData.WATER if tool == Tool.WATER else LevelData.SOLID
			level.set_tile(cell.x, cell.y, t)
	_view.queue_redraw()
	_view.refresh_water()


func _place_flag(c: Vector2i) -> void:
	if not level.in_bounds(c.x, c.y):
		return
	var team := level.side_of(level.cell_center(c).x)
	if level.flag_cells.size() < 2:
		level.flag_cells = [Vector2i(4, level.height - 4), Vector2i(level.width - 5, level.height - 4)]
	level.flag_cells[team] = c
	if mirror:
		level.flag_cells[1 - team] = _mirror_cell(c)
	_marks.queue_redraw()


func _toggle_spawn(c: Vector2i) -> void:
	if not level.in_bounds(c.x, c.y):
		return
	while level.spawn_cells.size() < 2:
		var empty: Array[Vector2i] = []
		level.spawn_cells.append(empty)
	var team := level.side_of(level.cell_center(c).x)
	var cells: Array = level.spawn_cells[team]
	if cells.has(c):
		cells.erase(c)
	else:
		if cells.size() >= 3:
			cells.pop_front()
		cells.append(c)
	if mirror:
		var other: Array[Vector2i] = []
		for s: Vector2i in cells:
			other.append(_mirror_cell(s))
		level.spawn_cells[1 - team] = other
	_marks.queue_redraw()
