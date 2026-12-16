extends Node
## Player settings, saved to user://settings.cfg (works on every platform,
## including the browser, where user:// is backed by IndexedDB).

enum VoiceMode { PUSH_TO_TALK, OPEN_MIC, OFF }
enum VoiceChannel { TEAM, ALL }

const PATH := "user://settings.cfg"

var player_name := "Player"
var master_volume := 0.8
var voice_volume := 1.0
var voice_mode := VoiceMode.PUSH_TO_TALK
var voice_channel := VoiceChannel.TEAM
var last_address := "127.0.0.1"


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		player_name = String(cfg.get_value("player", "name", player_name))
		master_volume = float(cfg.get_value("audio", "master", master_volume))
		voice_volume = float(cfg.get_value("audio", "voice", voice_volume))
		voice_mode = int(cfg.get_value("voice", "mode", voice_mode)) as VoiceMode
		voice_channel = int(cfg.get_value("voice", "channel", voice_channel)) as VoiceChannel
		last_address = String(cfg.get_value("net", "last_address", last_address))
	else:
		player_name = "Player%d" % (randi() % 900 + 100)
		save()
	apply()


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", player_name)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "voice", voice_volume)
	cfg.set_value("voice", "mode", voice_mode)
	cfg.set_value("voice", "channel", voice_channel)
	cfg.set_value("net", "last_address", last_address)
	cfg.save(PATH)


func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(master_volume))


func channel_name() -> String:
	return "Team" if voice_channel == VoiceChannel.TEAM else "All"
