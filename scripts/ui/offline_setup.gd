class_name OfflineSetup
extends Control
## Pick match settings for a game against bots.

var app: App
var _setup: MatchSetup
var _status: Label


func _init(a: App) -> void:
	app = a
	var box := UiTheme.screen(self, "Play vs bots")
	_setup = MatchSetup.new(false)
	_setup.set_config(app.offline_config.to_dict(), true)
	box.add_child(_setup)
	_status = UiTheme.label("", 15, Color("ff9b7a"), HORIZONTAL_ALIGNMENT_LEFT, true)
	box.add_child(_status)
	box.add_child(UiTheme.row([
		UiTheme.expand(UiTheme.button("Back", app.show_menu)),
		UiTheme.expand(UiTheme.button("Start", _start)),
	]))


func _start() -> void:
	var cfg := _setup.get_config()
	var level: LevelData = null
	if cfg.map_kind == MatchConfig.MapKind.CUSTOM:
		level = LevelStore.load_level(cfg.custom_level_name)
		var problem := "Couldn't load that level." if level == null else LevelStore.validate(level)
		if problem != "":
			_status.text = problem
			return
	app.offline_config = cfg
	app.start_offline(cfg, level, false)
