class_name MainMenu
extends Control
## Title screen: name, play vs bots, host, join, editor, settings.

var app: App
var _status: Label
var _address: LineEdit


func _init(a: App, status := "") -> void:
	app = a
	var box := UiTheme.screen(self, "")
	var title := UiTheme.label("FLAGLINE", 64, UiTheme.ACCENT, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(title)
	box.add_child(UiTheme.label("capture the flag, side-scrolling", 16, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	var name_edit := LineEdit.new()
	name_edit.text = Settings.player_name
	name_edit.max_length = 16
	name_edit.text_changed.connect(func(t: String) -> void:
		Settings.make_permanent("player_name")
		Settings.player_name = t.strip_edges() if t.strip_edges() != "" else Settings.DEFAULT_NAME
		Settings.save())
	box.add_child(UiTheme.row([UiTheme.label("Name"), UiTheme.expand(name_edit)]))

	box.add_child(UiTheme.button("Story", app.show_story))
	box.add_child(UiTheme.button("Play vs bots", app.show_offline_setup))
	if OS.has_feature("web"):
		box.add_child(UiTheme.label("Browsers can join games but not host them.", 14, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))
	else:
		box.add_child(UiTheme.row([
			UiTheme.expand(UiTheme.button("Create online room", app.create_room)),
			UiTheme.expand(UiTheme.button("Host on this network", app.host_game)),
		]))

	_address = LineEdit.new()
	_address.text = Settings.last_address
	_address.placeholder_text = "room code, room link, or address"
	_address.text_submitted.connect(func(_t: String) -> void: _join())
	box.add_child(UiTheme.row([UiTheme.expand(_address), UiTheme.button("Join", _join)]))

	box.add_child(UiTheme.button("Level editor", app.show_editor))
	box.add_child(UiTheme.button("Settings", app.show_settings))
	if not OS.has_feature("web") and not OS.has_feature("mobile"):
		box.add_child(UiTheme.button("Quit", func() -> void: get_tree().quit()))

	var ok := status.ends_with("...")
	_status = UiTheme.label(status, 15, UiTheme.MUTED if ok else Color("ff9b7a"), HORIZONTAL_ALIGNMENT_CENTER, true)
	box.add_child(_status)


func _join() -> void:
	Settings.last_address = _address.text.strip_edges()
	Settings.save()
	app.join_game(Settings.last_address)
