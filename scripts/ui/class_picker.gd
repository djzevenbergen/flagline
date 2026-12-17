class_name ClassPicker
extends Control
## Ultra mode class chooser. Works with mouse, touch and gamepad.
## - Match start: pick a class, then Ready (or wait for the timer).
## - Mid-match (C key / pause menu): clicking a class chooses it and closes.
##   It takes effect on your next respawn, or at once in testing mode.
## Each card shows that class's level this match.

signal chosen(class_id: int, ready: bool)
signal closed

var mid_match := false
var _cards := {}     # class id -> {"button", "level", "bar"}
var _selected := 0
var _title: Label
var _timer: Label
var _ready_button: Button
var _cancel_button: Button
var _locked := false


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.08, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)
	_title = UiTheme.label("Choose your character", 32, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_title)
	_timer = UiTheme.label("", 16, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_timer)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	box.add_child(grid)
	for id: int in Loadouts.CHOICES:
		var info := Loadouts.info(id)
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(260, 166)
		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.offset_left = 12
		v.offset_right = -12
		v.offset_top = 8
		v.add_theme_constant_override("separation", 2)
		var head := HBoxContainer.new()
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pic := StoryScreen._portrait(id)
		if pic != null:
			pic.custom_minimum_size = Vector2(32, 32)
			head.add_child(pic)
		head.add_child(_passthrough(UiTheme.label(info["name"], 22, UiTheme.ACCENT)))
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(_passthrough(spacer))
		var lv := UiTheme.label("Lv 1", 15, UiTheme.TEXT)
		head.add_child(_passthrough(lv))
		v.add_child(head)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 4)
		bar.show_percentage = false
		bar.max_value = 1.0
		v.add_child(_passthrough(bar))
		var ability := Loadouts.ability_name(id)
		v.add_child(_passthrough(UiTheme.label(("[Click / %s] %s" % [InputSetup.pad_label("ability"), ability]) if ability != "" else "Passive", 13, UiTheme.MUTED)))
		v.add_child(_passthrough(UiTheme.label(info["desc"], 13, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT, true)))
		v.add_child(_passthrough(UiTheme.label("Per level: " + Loadouts.level_perk(id), 11, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)))
		b.add_child(v)
		var cid := id
		b.pressed.connect(func() -> void: _on_card(cid))
		grid.add_child(b)
		_cards[id] = {"button": b, "level": lv, "bar": bar}

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	_ready_button = UiTheme.button("Ready", func() -> void: select(_selected, true))
	_ready_button.custom_minimum_size = Vector2(240, 48)
	row.add_child(_ready_button)
	_cancel_button = UiTheme.button("Cancel", close)
	_cancel_button.custom_minimum_size = Vector2(160, 48)
	_cancel_button.visible = false
	row.add_child(_cancel_button)
	box.add_child(row)


static func _passthrough(c: Control) -> Control:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _ready() -> void:
	var start := Settings.last_class if Settings.last_class in Loadouts.CHOICES else Loadouts.CHOICES[0]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--class="):  # testing: pick a class and ready up
			start = int(a.get_slice("=", 1))
			select(start, true)
			return
	select(start, false)
	(_cards[start]["button"] as Button).grab_focus()


## During the match: `instant` = testing mode (applies at once).
func open_mid_match(current: int, pending: int, instant: bool) -> void:
	mid_match = true
	_locked = false
	_title.text = "Change character"
	_timer.text = "Applies now (testing mode)" if instant else "Applies when you respawn. Levels carry over."
	_ready_button.visible = false
	_cancel_button.visible = true
	var show := pending if pending >= 0 else current
	for id: int in _cards:
		(_cards[id]["button"] as Button).button_pressed = id == show
	_selected = show
	visible = true
	(_cards[show]["button"] as Button).grab_focus()


func close() -> void:
	visible = false
	closed.emit()


## Show this player's level and progress on each card.
func show_levels(class_xp: Dictionary) -> void:
	for id: int in _cards:
		var xp := float(class_xp.get(id, 0.0))
		var lv := Loadouts.level_for(xp)
		(_cards[id]["level"] as Label).text = "Lv %d" % lv if lv < Loadouts.MAX_LEVEL else "Lv MAX"
		(_cards[id]["bar"] as ProgressBar).value = Loadouts.level_progress(xp)


func _on_card(id: int) -> void:
	if mid_match:
		_selected = id
		chosen.emit(id, true)
		close()
	else:
		select(id, false)


func select(class_id: int, ready: bool) -> void:
	if _locked:
		return
	_selected = class_id
	for id: int in _cards:
		(_cards[id]["button"] as Button).button_pressed = id == class_id
	if ready:
		_locked = true
		_ready_button.text = "Ready! Waiting for others..."
		_ready_button.disabled = true
	chosen.emit(class_id, ready)


func set_time_left(seconds: float) -> void:
	if not mid_match:
		_timer.text = "Match starts in %d" % ceili(seconds)
