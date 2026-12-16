class_name UiTheme
extends RefCounted
## One shared theme for all menus, plus small builders for common widgets.

const BG := Color("0e1120")
const PANEL := Color("181c2e")
const ACCENT := Color("3fb8ff")
const TEXT := Color("e6e9f5")
const MUTED := Color("8b93b8")

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 18
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_stylebox("normal", "Button", _box(Color("262b40"), Color("3a4160")))
	t.set_stylebox("hover", "Button", _box(Color("30364f"), ACCENT))
	t.set_stylebox("pressed", "Button", _box(Color("1f3a52"), ACCENT))
	t.set_stylebox("focus", "Button", _box(Color(0, 0, 0, 0), ACCENT))
	t.set_stylebox("disabled", "Button", _box(Color("1a1e2e"), Color("262b40")))
	for state in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		t.set_stylebox(state, "CheckBox", StyleBoxEmpty.new())
	t.set_stylebox("normal", "LineEdit", _box(Color("12162a"), Color("3a4160")))
	t.set_stylebox("focus", "LineEdit", _box(Color("12162a"), ACCENT))
	t.set_stylebox("panel", "PanelContainer", _box(PANEL, Color("2a3050"), 18))
	_theme = t
	return t


static func _box(bg: Color, border: Color, margin := 10) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(2)
	b.set_corner_radius_all(6)
	b.content_margin_left = margin + 4
	b.content_margin_right = margin + 4
	b.content_margin_top = margin * 0.6
	b.content_margin_bottom = margin * 0.6
	return b


## Full-screen dark background + centered panel; returns the panel's VBox.
static func screen(root: Control, title: String, width := 560) -> VBoxContainer:
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = get_theme()
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 0)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	if title != "":
		box.add_child(label(title, 34, TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	return box


static func label(text: String, size := 18, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(on_press)
	return b


static func row(children: Array) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	for c: Control in children:
		h.add_child(c)
	return h


static func option(items: Array, selected: int) -> OptionButton:
	var o := OptionButton.new()
	for it: String in items:
		o.add_item(it)
	o.select(selected)
	return o


static func expand(c: Control) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c
