class_name ControllerScreen
extends Control
## Settings > Controller: pick a layout or rebind each button.
## Select an action, then press the button you want for it. If another
## action already used that button, the two swap.

var app: App
var _layout: OptionButton
var _buttons := {}  # action -> Button
var _hint: Label


func _init(a: App) -> void:
	app = a
	var box := UiTheme.screen(self, "Controller", 620)

	_layout = UiTheme.option(InputSetup.PAD_LAYOUTS.keys() + ["Custom"], 0)
	_layout.item_selected.connect(_on_layout)
	box.add_child(UiTheme.row([UiTheme.label("Layout", 18, UiTheme.MUTED), UiTheme.expand(_layout)]))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	for action: String in InputSetup.REMAPPABLE:
		grid.add_child(UiTheme.label(InputSetup.ACTION_NAMES[action], 18, UiTheme.MUTED))
		var b := UiTheme.button("", _rebind.bind(action))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(b)
		_buttons[action] = b

	box.add_child(UiTheme.label("Always: left stick or d-pad to move, right stick to aim, Start to pause.",
		14, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	_hint = UiTheme.label("", 14, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
	box.add_child(_hint)
	box.add_child(UiTheme.button("Back", func() -> void:
		if not InputSetup.capturing():
			_save()
			app.show_settings()))
	_refresh()


func _on_layout(i: int) -> void:
	var names: Array = InputSetup.PAD_LAYOUTS.keys()
	if i < names.size():
		InputSetup.set_pad_bindings(InputSetup.PAD_LAYOUTS[names[i]])
		_save()
	_refresh()


func _rebind(action: String) -> void:
	if InputSetup.capturing():
		return
	var b: Button = _buttons[action]
	b.text = "Press a button..."
	_hint.text = "Press the button for %s. Start or Esc cancels." % InputSetup.ACTION_NAMES[action]
	InputSetup.capture_next(func(code: String) -> void:
		if code != "":
			InputSetup.bind(action, code)
			_save()
		_refresh()
		if is_instance_valid(b):
			b.grab_focus())


func _refresh() -> void:
	for action: String in _buttons:
		(_buttons[action] as Button).text = InputSetup.pad_label(action)
	var name := InputSetup.layout_name()
	var names: Array = InputSetup.PAD_LAYOUTS.keys()
	_layout.select(names.find(name) if name != "" else names.size())
	_hint.text = "Select an action, then press the button you want for it. Taken buttons swap."


func _save() -> void:
	Settings.pad_bindings = InputSetup.pad_bindings.duplicate()
	Settings.save()
