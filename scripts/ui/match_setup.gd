class_name MatchSetup
extends GridContainer
## Match settings form, used by the offline setup screen and the lobby.

signal changed(config: Dictionary)

var online := false
var _cfg := MatchConfig.new()
var _team_size: OptionButton
var _score: SpinBox
var _map: OptionButton
var _seed: SpinBox
var _seed_label: Label
var _proximity: CheckBox
var _levels := PackedStringArray()
var _updating := false


func _init(is_online: bool) -> void:
	online = is_online
	columns = 2
	add_theme_constant_override("h_separation", 16)
	add_theme_constant_override("v_separation", 10)

	_team_size = UiTheme.option(["1 v 1", "2 v 2", "3 v 3"], 2)
	_team_size.item_selected.connect(func(_i: int) -> void: _emit())
	_add("Teams", _team_size)

	_score = SpinBox.new()
	_score.min_value = 1
	_score.max_value = 10
	_score.value = 3
	_score.value_changed.connect(func(_v: float) -> void: _emit())
	_add("First to", _score)

	_map = OptionButton.new()
	_map.item_selected.connect(func(_i: int) -> void: _emit())
	_add("Map", _map)

	_seed = SpinBox.new()
	_seed.max_value = 999999
	_seed.value_changed.connect(func(_v: float) -> void: _emit())
	_seed_label = _add("Seed", _seed)

	_proximity = CheckBox.new()
	_proximity.text = "Only hear players on your screen"
	_proximity.toggled.connect(func(_b: bool) -> void: _emit())
	if online:
		_add("Proximity voice", _proximity)
	_reload_levels("")


func _add(text: String, control: Control) -> Label:
	var l := UiTheme.label(text, 18, UiTheme.MUTED)
	add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(control)
	return l


func _reload_levels(extra: String) -> void:
	_levels = LevelStore.list()
	if extra != "" and not _levels.has(extra):
		_levels.append(extra)  # a level the leader has but we don't
	_map.clear()
	_map.add_item("Random generated")
	_map.add_item("Generated from seed")
	for n in _levels:
		_map.add_item("Custom: " + n)


func set_config(d: Dictionary, editable: bool) -> void:
	_updating = true
	_cfg = MatchConfig.from_dict(d)
	_reload_levels(_cfg.custom_level_name)
	_team_size.select(_cfg.team_size - 1)
	_score.value = _cfg.score_to_win
	_seed.value = _cfg.seed_value
	_proximity.button_pressed = _cfg.proximity_voice
	match _cfg.map_kind:
		MatchConfig.MapKind.RANDOM:
			_map.select(0)
		MatchConfig.MapKind.SEED:
			_map.select(1)
		_:
			var i := _levels.find(_cfg.custom_level_name)
			_map.select(2 + i if i >= 0 else 0)
	for c in [_team_size, _map, _proximity]:
		(c as BaseButton).disabled = not editable
	_score.editable = editable
	_seed.editable = editable
	_update_seed_visibility()
	_updating = false


func get_config() -> MatchConfig:
	var c := MatchConfig.new()
	c.team_size = _team_size.selected + 1
	c.score_to_win = int(_score.value)
	c.seed_value = int(_seed.value)
	c.proximity_voice = _proximity.button_pressed
	if _map.selected <= 0:
		c.map_kind = MatchConfig.MapKind.RANDOM
	elif _map.selected == 1:
		c.map_kind = MatchConfig.MapKind.SEED
	else:
		c.map_kind = MatchConfig.MapKind.CUSTOM
		c.custom_level_name = _levels[_map.selected - 2]
	return c


func _update_seed_visibility() -> void:
	var show := _map.selected == 1
	_seed.visible = show
	_seed_label.visible = show


func _emit() -> void:
	_update_seed_visibility()
	if not _updating:
		changed.emit(get_config().to_dict())
