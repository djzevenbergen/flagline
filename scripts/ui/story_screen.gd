class_name StoryScreen
extends Control
## Story mode menu: pick a character, a difficulty and an unlocked stage.

static var character := Loadouts.CHOICES[0]
static var tier := Story.Tier.EASY
static var stage := 0
static var minimap := true  # chosen here, fixed during the stage

var app: App
var _char_buttons := {}
var _tier_buttons: Array[Button] = []
var _grid: GridContainer
var _detail: Label
var _progress: Label
var _play: Button
var _board: Label


func _init(a: App) -> void:
	app = a
	var box := UiTheme.screen(self, "Story", 940)

	var chars := HBoxContainer.new()
	chars.alignment = BoxContainer.ALIGNMENT_CENTER
	chars.add_theme_constant_override("separation", 8)
	box.add_child(chars)
	for id: int in Loadouts.CHOICES:
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(118, 112)
		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		var pic := _portrait(id)
		if pic != null:
			v.add_child(pic)
		var name_label := UiTheme.label(Loadouts.class_name_of(id), 15, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(name_label)
		b.add_child(v)
		var cid := id
		b.pressed.connect(func() -> void:
			character = cid
			stage = mini(Story.cleared(character, tier), Story.STAGE_COUNT - 1)
			_refresh())
		chars.add_child(b)
		_char_buttons[id] = b

	var tiers := HBoxContainer.new()
	tiers.alignment = BoxContainer.ALIGNMENT_CENTER
	tiers.add_theme_constant_override("separation", 8)
	box.add_child(tiers)
	for t in Story.TIER_NAMES.size():
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(160, 40)
		var tt := t
		b.pressed.connect(func() -> void:
			tier = tt as Story.Tier
			stage = mini(Story.cleared(character, tier), Story.STAGE_COUNT - 1)
			_refresh())
		tiers.add_child(b)
		_tier_buttons.append(b)

	_progress = UiTheme.label("", 15, UiTheme.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_progress)

	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	box.add_child(_grid)
	for i in Story.STAGE_COUNT:
		var b := Button.new()
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(176, 40)
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 13)
		var si := i
		b.pressed.connect(func() -> void:
			stage = si
			_refresh())
		_grid.add_child(b)

	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 16)
	box.add_child(info)
	_detail = UiTheme.label("", 15, UiTheme.TEXT, HORIZONTAL_ALIGNMENT_LEFT, true)
	_detail.custom_minimum_size = Vector2(0, 96)
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(_detail)
	_board = UiTheme.label("", 13, UiTheme.MUTED)
	_board.custom_minimum_size = Vector2(300, 96)
	info.add_child(_board)

	var map_toggle := CheckBox.new()
	map_toggle.text = "Minimap"
	map_toggle.button_pressed = minimap
	map_toggle.tooltip_text = "Set before the stage starts; it can't be changed during the stage."
	map_toggle.toggled.connect(func(on: bool) -> void:
		minimap = on
		_refresh())
	_play = UiTheme.button("Play stage", func() -> void: app.start_story(character, tier, stage))
	box.add_child(UiTheme.row([
		UiTheme.expand(UiTheme.button("Back", app.show_menu)),
		map_toggle,
		UiTheme.expand(_play),
	]))
	_refresh()


## The character's first idle frame, team-coloured, at 3x.
static func _portrait(id: int) -> Control:
	var sf := PlayerArt.frames(id)
	if sf == null:
		return null
	var r := TextureRect.new()
	r.texture = sf.get_frame_texture("idle", 0)
	r.material = PlayerArt.team_material(0)
	r.custom_minimum_size = Vector2(64, 64)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _refresh() -> void:
	for id: int in _char_buttons:
		(_char_buttons[id] as Button).button_pressed = id == character
	for t in _tier_buttons.size():
		_tier_buttons[t].button_pressed = t == tier
		_tier_buttons[t].text = "%s  %d/%d" % [Story.TIER_NAMES[t], Story.cleared(character, t), Story.STAGE_COUNT]
	var done := Story.cleared(character, tier)
	_progress.text = "%s's story, %s: %d of %d stages cleared" % [
		Loadouts.class_name_of(character), Story.TIER_NAMES[tier], done, Story.STAGE_COUNT]
	for i in Story.STAGE_COUNT:
		var b := _grid.get_child(i) as Button
		var open := Story.unlocked(character, tier, i)
		var mark := "✓ " if i < done else ("" if open else "🔒 ")
		b.text = "%s%d. %s" % [mark, i + 1, Story.stage(i)["name"]]
		b.disabled = not open
		b.button_pressed = i == stage
	var playable := Story.unlocked(character, tier, stage)
	_play.disabled = not playable
	var boss := Loadouts.class_name_of(Story.boss(character, stage))
	_detail.text = "Stage %d: %s\n%s\nMap: %s (%s's home)\nOpponents level %d.  Your %s starts at Lv %d." % [
		stage + 1, Story.stage(stage)["name"], Story.describe(character, stage),
		MapPresets.title(Story.map_for(character, stage)), boss,
		Story.enemy_level(stage, tier), Loadouts.ability_name(character) if Loadouts.ability_name(character) != "" else "ability",
		Story.player_level(stage)]
	# Local leaderboard for this stage (character + difficulty).
	var entries := Leaderboard.top(Leaderboard.story_board(character, tier, stage), 5)
	var lines := ["Best times (this device)"]
	if entries.is_empty():
		lines.append("  no clears yet")
	for i in entries.size():
		var e: Dictionary = entries[i]
		lines.append("%d. %s  %s%s" % [i + 1, Leaderboard.format_time(float(e["time"])), String(e["name"]).left(14),
			"" if bool(e.get("minimap", true)) else "  (no map)"])
	_board.text = "\n".join(lines)
