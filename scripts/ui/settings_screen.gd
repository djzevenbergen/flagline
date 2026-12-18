class_name SettingsScreen
extends Control
## Name, volume and voice settings.

var app: App


func _init(a: App) -> void:
	app = a
	var box := UiTheme.screen(self, "Settings")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 10)
	box.add_child(grid)

	var name_edit := LineEdit.new()
	name_edit.text = Settings.player_name
	name_edit.max_length = 16
	name_edit.text_changed.connect(func(t: String) -> void:
		Settings.make_permanent("player_name")
		Settings.player_name = t.strip_edges() if t.strip_edges() != "" else Settings.DEFAULT_NAME)
	_add(grid, "Name", name_edit)

	_add(grid, "Volume", _slider(Settings.master_volume, func(v: float) -> void:
		Settings.master_volume = v
		Settings.apply()))
	_add(grid, "Voice volume", _slider(Settings.voice_volume, func(v: float) -> void:
		Settings.voice_volume = v
		Voice.apply_volume()))

	var server_edit := LineEdit.new()
	server_edit.text = Settings.online_server
	server_edit.placeholder_text = "https://... (for online rooms)"
	server_edit.text_changed.connect(func(t: String) -> void: Settings.online_server = t.strip_edges())
	_add(grid, "Game server", server_edit)

	var mode := UiTheme.option(["Push to talk (V)", "Open mic", "Off"], Settings.voice_mode)
	mode.item_selected.connect(func(i: int) -> void:
		Settings.make_permanent("voice_mode")
		Settings.voice_mode = i as Settings.VoiceMode)
	_add(grid, "Voice", mode)

	var channel := UiTheme.option(["My team", "Whole server"], Settings.voice_channel)
	channel.item_selected.connect(func(i: int) -> void:
		Settings.make_permanent("voice_channel")
		Settings.voice_channel = i as Settings.VoiceChannel)
	_add(grid, "Talk to", channel)

	box.add_child(UiTheme.label("Proximity voice is a match setting, chosen in the lobby.", 14, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	box.add_child(UiTheme.button("Controller buttons", func() -> void:
		Settings.save()
		app.show_controller()))
	box.add_child(UiTheme.button("Done", func() -> void:
		Settings.save()
		app.show_menu()))


static func _add(grid: GridContainer, text: String, control: Control) -> void:
	grid.add_child(UiTheme.label(text, 18, UiTheme.MUTED))
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)


static func _slider(value: float, on_change: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(240, 28)
	s.value_changed.connect(on_change)
	return s
