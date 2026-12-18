extends Node
## Player settings, saved to user://settings.cfg (works on every platform,
## including the browser, where user:// is backed by IndexedDB).

enum VoiceMode { PUSH_TO_TALK, OPEN_MIC, OFF }
enum VoiceChannel { TEAM, ALL }

const PATH := "user://settings.cfg"

const DEFAULT_NAME := "Jimbo"

var player_name := DEFAULT_NAME
var master_volume := 0.8
var voice_volume := 1.0
var voice_mode := VoiceMode.PUSH_TO_TALK
var voice_channel := VoiceChannel.TEAM
var last_address := "127.0.0.1"
## Room service for "Create online room" / room codes, e.g. https://example.com.
## Builds for release can set DEFAULT_SERVER so players don't have to.
const DEFAULT_SERVER := ""
var online_server := DEFAULT_SERVER
var last_class := 1  # Ultra mode: preselected class (Loadouts.Id)
var pad_bindings := {}  # controller layout, action -> button code (see InputSetup)

## Settings changed by command-line flags (--name, --no-mic, ...) apply to
## that run only: save() keeps writing the value from before. Keys are
## property names; values are the saved value.
var _temporary := {}


## Use `value` for this run without saving it.
func set_temporary(key: String, value: Variant) -> void:
	if not _temporary.has(key):
		_temporary[key] = get(key)
	set(key, value)


## The player chose this setting themselves: save it from now on.
func make_permanent(key: String) -> void:
	_temporary.erase(key)


func _saved(key: String) -> Variant:
	return _temporary[key] if _temporary.has(key) else get(key)


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		player_name = String(cfg.get_value("player", "name", player_name))
		master_volume = float(cfg.get_value("audio", "master", master_volume))
		voice_volume = float(cfg.get_value("audio", "voice", voice_volume))
		voice_mode = int(cfg.get_value("voice", "mode", voice_mode)) as VoiceMode
		voice_channel = int(cfg.get_value("voice", "channel", voice_channel)) as VoiceChannel
		last_address = String(cfg.get_value("net", "last_address", last_address))
		online_server = String(cfg.get_value("net", "server", online_server))
		last_class = int(cfg.get_value("player", "last_class", last_class))
		var pb = cfg.get_value("controller", "bindings", {})
		pad_bindings = pb if pb is Dictionary else {}
	else:
		player_name = DEFAULT_NAME
		save()
	apply()


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", _saved("player_name"))
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "voice", voice_volume)
	cfg.set_value("voice", "mode", _saved("voice_mode"))
	cfg.set_value("voice", "channel", _saved("voice_channel"))
	cfg.set_value("net", "last_address", last_address)
	cfg.set_value("net", "server", online_server)
	cfg.set_value("player", "last_class", last_class)
	cfg.set_value("controller", "bindings", pad_bindings)
	cfg.save(PATH)


func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(master_volume))


func channel_name() -> String:
	return "Team" if voice_channel == VoiceChannel.TEAM else "All"
