extends Node
## Voice chat: microphone capture, encoding and playback.
##
## Capture: AudioStreamMicrophone on a muted "Mic" bus with an
## AudioEffectCapture. Frames are mixed to mono, resampled to 16 kHz, cut into
## 20 ms frames, mu-law encoded and sent through Net (the server decides who
## hears them). Playback: one AudioStreamGenerator per speaker on a "Voice" bus.
##
## Hold V to talk (or open mic in Settings). B switches Team / All.

const RATE := 16000
const FRAME := 320                 # 20 ms at 16 kHz
const OPEN_MIC_THRESHOLD := 0.02   # RMS below this counts as silence
const TALKING_HOLD_MS := 250

var transmitting := false
var test_tone := false             # testing: send a sine wave instead of the mic
var frames_sent := 0
var frames_received := {}          # peer -> count
var _capture: AudioEffectCapture
var _mic_player: AudioStreamPlayer
var _voice_bus := -1
var _pending := PackedFloat32Array()
var _resample_pos := 0.0
var _outputs := {}                 # peer -> AudioStreamGeneratorPlayback
var _last_heard := {}              # peer -> msec
var _tone_phase := 0.0
var _tone_clock := 0.0


func _ready() -> void:
	var mic_bus := AudioServer.bus_count
	AudioServer.add_bus(mic_bus)
	AudioServer.set_bus_name(mic_bus, "Mic")
	AudioServer.set_bus_mute(mic_bus, true)  # never play our own mic back
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 0.5
	AudioServer.add_bus_effect(mic_bus, _capture)
	_voice_bus = AudioServer.bus_count
	AudioServer.add_bus(_voice_bus)
	AudioServer.set_bus_name(_voice_bus, "Voice")
	apply_volume()


func apply_volume() -> void:
	AudioServer.set_bus_volume_db(_voice_bus, linear_to_db(Settings.voice_volume))


## Starts the microphone (this is when the OS asks for permission).
func start_mic() -> void:
	if _mic_player != null or Settings.voice_mode == Settings.VoiceMode.OFF or DisplayServer.get_name() == "headless":
		return
	_mic_player = AudioStreamPlayer.new()
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = "Mic"
	add_child(_mic_player)
	_mic_player.play()


func stop_mic() -> void:
	if _mic_player != null:
		_mic_player.queue_free()
		_mic_player = null
	_capture.clear_buffer()
	_pending.clear()
	transmitting = false
	for peer: int in _outputs.keys():
		clear_peer(peer)


func clear_peer(peer: int) -> void:
	_outputs.erase(peer)
	var node := get_node_or_null("Out%d" % peer)
	if node != null:
		node.queue_free()


func is_talking(peer: int) -> bool:
	return Time.get_ticks_msec() - int(_last_heard.get(peer, -100000)) < TALKING_HOLD_MS


func _process(delta: float) -> void:
	var typing := get_viewport().gui_get_focus_owner() is LineEdit
	if Input.is_action_just_pressed("voice_channel") and not typing:
		Settings.voice_channel = Settings.VoiceChannel.ALL if Settings.voice_channel == Settings.VoiceChannel.TEAM \
			else Settings.VoiceChannel.TEAM
		Settings.make_permanent("voice_channel")
		Settings.save()
	if not Net.online:
		transmitting = false
		return
	if test_tone:
		_send_test_tone(delta)
		return
	if _mic_player == null:
		return
	var available := _capture.get_frames_available()
	if available == 0:
		return
	var buf := _capture.get_buffer(available)
	var want := Settings.voice_mode == Settings.VoiceMode.OPEN_MIC \
		or (Settings.voice_mode == Settings.VoiceMode.PUSH_TO_TALK and Input.is_action_pressed("push_to_talk") and not typing)
	if not want:
		transmitting = false
		_pending.clear()
		return
	_resample_into_pending(buf)
	var sent_any := false
	while _pending.size() >= FRAME:
		var frame := _pending.slice(0, FRAME)
		_pending = _pending.slice(FRAME)
		if Settings.voice_mode == Settings.VoiceMode.OPEN_MIC and _rms(frame) < OPEN_MIC_THRESHOLD:
			continue
		Net.send_voice(Settings.voice_channel, Mulaw.encode(frame))
		frames_sent += 1
		sent_any = true
	transmitting = sent_any or (transmitting and Settings.voice_mode == Settings.VoiceMode.PUSH_TO_TALK)


## Stereo at the mix rate -> mono at 16 kHz, averaging each output sample's
## input span (a crude low-pass to limit aliasing).
func _resample_into_pending(buf: PackedVector2Array) -> void:
	var ratio := AudioServer.get_mix_rate() / RATE
	var n := buf.size()
	while _resample_pos < n:
		var start := int(_resample_pos)
		var end := mini(int(_resample_pos + ratio), n)
		var acc := 0.0
		var count := 0
		for i in range(start, maxi(end, start + 1)):
			if i < n:
				acc += (buf[i].x + buf[i].y) * 0.5
				count += 1
		_pending.append(acc / maxi(count, 1))
		_resample_pos += ratio
	_resample_pos -= n


func _send_test_tone(delta: float) -> void:
	_tone_clock += delta
	while _tone_clock >= float(FRAME) / RATE:
		_tone_clock -= float(FRAME) / RATE
		var frame := PackedFloat32Array()
		frame.resize(FRAME)
		for i in FRAME:
			frame[i] = sin(_tone_phase) * 0.3
			_tone_phase += TAU * 440.0 / RATE
		Net.send_voice(Settings.voice_channel, Mulaw.encode(frame))
		frames_sent += 1
	transmitting = true


static func _rms(frame: PackedFloat32Array) -> float:
	var acc := 0.0
	for v in frame:
		acc += v * v
	return sqrt(acc / maxi(frame.size(), 1))


## Play a frame from another player.
func play(peer: int, data: PackedByteArray) -> void:
	frames_received[peer] = int(frames_received.get(peer, 0)) + 1
	_last_heard[peer] = Time.get_ticks_msec()
	if not _outputs.has(peer):
		var player := AudioStreamPlayer.new()
		player.name = "Out%d" % peer
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = RATE
		gen.buffer_length = 0.3
		player.stream = gen
		player.bus = "Voice"
		add_child(player)
		player.play()
		_outputs[peer] = player.get_stream_playback()  # null without an audio device
	var pb: AudioStreamGeneratorPlayback = _outputs[peer]
	if pb == null:
		return
	var frames := PackedVector2Array()
	frames.resize(data.size())
	for i in data.size():
		var v := Mulaw.decode_sample(data[i])
		frames[i] = Vector2(v, v)
	if pb.can_push_buffer(frames.size()):
		pb.push_buffer(frames)
