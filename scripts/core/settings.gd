extends Node
## Player settings, saved to user://settings.cfg (works on every platform,
## including the browser, where user:// is backed by IndexedDB).

enum VoiceMode { PUSH_TO_TALK, OPEN_MIC, OFF }
enum VoiceChannel { TEAM, ALL }

const PATH := "user://settings.cfg"

const DEFAULT_NAME := "Jimbo"

var player_name := DEFAULT_NAME
## Set by --name: that name is used for this run only, the saved one is kept.
var name_is_temporary := false
var _saved_name := DEFAULT_NAME
var master_volume := 0.8
var voice_volume := 1.0
var voice_mode := VoiceMode.PUSH_TO_TALK
var voice_channel := VoiceChannel.TEAM
var last_address := "127.0.0.1"
var last_class := 1  # Ultra mode: preselected class (Loadouts.Id)
var pad_bindings := {}  # controller layout, action -> button code (see InputSetup)


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		player_name = String(cfg.get_value("player", "name", player_name))
		master_volume = float(cfg.get_value("audio", "master", master_volume))
		voice_volume = float(cfg.get_value("audio", "voice", voice_volume))
		voice_mode = int(cfg.get_value("voice", "mode", voice_mode)) as VoiceMode
		voice_channel = int(cfg.get_value("voice", "channel", voice_channel)) as VoiceChannel
		last_address = String(cfg.get_value("net", "last_address", last_address))
		last_class = int(cfg.get_value("player", "last_class", last_class))
		var pb = cfg.get_value("controller", "bindings", {})
		pad_bindings = pb if pb is Dictionary else {}
	else:
		player_name = DEFAULT_NAME
		save()
	_saved_name = player_name
	apply()


func save() -> void:
	var cfg := ConfigFile.new()
	if not name_is_temporary:
		_saved_name = player_name
	cfg.set_value("player", "name", _saved_name)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "voice", voice_volume)
	cfg.set_value("voice", "mode", voice_mode)
	cfg.set_value("voice", "channel", voice_channel)
	cfg.set_value("net", "last_address", last_address)
	cfg.set_value("player", "last_class", last_class)
	cfg.set_value("controller", "bindings", pad_bindings)
	cfg.save(PATH)


func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(master_volume))


func channel_name() -> String:
	return "Team" if voice_channel == VoiceChannel.TEAM else "All"
