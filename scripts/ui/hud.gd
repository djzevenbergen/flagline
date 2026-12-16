class_name Hud
extends CanvasLayer
## Score, minimap, event feed, controls hint and end-of-match banner.

const MINIMAP_WIDTH := 360.0
const FEED_TIME := 4.0

var world: MatchWorld
var networked := false
var _canvas: Control
var _feed: Array = []  # [text, seconds_left]
var _banner := ""
var _minimap: ImageTexture


func _ready() -> void:
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_canvas)
	_canvas.draw.connect(_on_draw)


func bind(w: MatchWorld, is_networked := false) -> void:
	world = w
	networked = is_networked
	_feed.clear()
	_banner = ""
	w.message.connect(func(text: String) -> void: _feed.append([text, FEED_TIME]))
	w.match_over.connect(func(winner: int) -> void:
		var next := "Back to the lobby in a few seconds" if networked else "New map in a few seconds"
		_banner = "%s wins!   %s" % [MatchWorld.TEAM_NAMES[winner], next])
	_minimap = _render_minimap(w.level)


func _render_minimap(level: LevelData) -> ImageTexture:
	var img := Image.create(level.width, level.height, false, Image.FORMAT_RGBA8)
	for y in level.height:
		for x in level.width:
			img.set_pixel(x, y, Color(0.55, 0.6, 0.75, 0.55) if level.is_solid(x, y) else Color(0, 0, 0, 0.35))
	return ImageTexture.create_from_image(img)


func _process(delta: float) -> void:
	for item: Array in _feed:
		item[1] -= delta
	_feed = _feed.filter(func(item: Array) -> bool: return item[1] > 0.0)
	_canvas.queue_redraw()


func _on_draw() -> void:
	if world == null:
		return
	var c := _canvas
	var size := c.size
	var font := ThemeDB.fallback_font
	var c0: Color = MatchWorld.TEAM_COLORS[0]
	var c1: Color = MatchWorld.TEAM_COLORS[1]

	# Score
	var mid := size.x * 0.5
	c.draw_string(font, Vector2(mid - 220, 34), "BLUE", HORIZONTAL_ALIGNMENT_RIGHT, 160, 18, c0)
	c.draw_string(font, Vector2(mid - 50, 36), "%d" % world.scores[0], HORIZONTAL_ALIGNMENT_RIGHT, 36, 28, Color.WHITE)
	c.draw_string(font, Vector2(mid - 8, 34), ":", HORIZONTAL_ALIGNMENT_CENTER, 16, 24, Color(1, 1, 1, 0.5))
	c.draw_string(font, Vector2(mid + 14, 36), "%d" % world.scores[1], HORIZONTAL_ALIGNMENT_LEFT, 36, 28, Color.WHITE)
	c.draw_string(font, Vector2(mid + 60, 34), "ORANGE", HORIZONTAL_ALIGNMENT_LEFT, 160, 18, c1)
	c.draw_string(font, Vector2(mid - 100, 54), "first to %d  |  seed %d" % [world.config.score_to_win, world.level.seed_value],
		HORIZONTAL_ALIGNMENT_CENTER, 200, 11, Color(1, 1, 1, 0.45))

	# Minimap
	var level := world.level
	var scale := MINIMAP_WIDTH / level.pixel_size().x
	var map_rect := Rect2(mid - MINIMAP_WIDTH * 0.5, 64, MINIMAP_WIDTH, level.pixel_size().y * scale)
	c.draw_texture_rect(_minimap, map_rect, false)
	c.draw_line(Vector2(mid, map_rect.position.y), Vector2(mid, map_rect.end.y), Color(1, 1, 1, 0.4), 1.0)
	for f in world.flags:
		var fp := map_rect.position + f.position * scale
		c.draw_rect(Rect2(fp - Vector2(3, 6), Vector2(6, 6)), MatchWorld.TEAM_COLORS[f.team])
	for p in world.players:
		if not p.alive:
			continue
		var pp := map_rect.position + p.global_position * scale
		c.draw_circle(pp, 3.5 if p == world.local_player else 2.5, MatchWorld.TEAM_COLORS[p.team])
		if p == world.local_player:
			c.draw_arc(pp, 5.0, 0, TAU, 12, Color.WHITE, 1.0)

	# Event feed
	var y := 30.0
	for i in range(_feed.size() - 1, maxi(_feed.size() - 5, 0) - 1, -1):
		var item: Array = _feed[i]
		c.draw_string(font, Vector2(size.x - 420, y), item[0], HORIZONTAL_ALIGNMENT_RIGHT, 400, 14,
			Color(1, 1, 1, clampf(item[1], 0.0, 1.0) * 0.85))
		y += 20.0

	# Controls hint
	var hint := "A/D move   Space jump (hold for height, against walls to wall-jump)   K dash   hold L lock-on   Esc menu"
	if not networked:
		hint += "   R new map"
	c.draw_string(font, Vector2(20, size.y - 20), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.4))

	if networked:
		var voice := "Voice off (Settings)"
		if Settings.voice_mode != Settings.VoiceMode.OFF:
			var how := "hold V to talk" if Settings.voice_mode == Settings.VoiceMode.PUSH_TO_TALK else "open mic"
			voice = "Voice: %s (B to switch)   %s" % [Settings.channel_name(), how]
			if world.config.proximity_voice:
				voice += "   proximity on: only players on screen hear you"
		var vcol := Color(0.5, 1, 0.6, 0.9) if Voice.transmitting else Color(1, 1, 1, 0.45)
		c.draw_string(font, Vector2(20, size.y - 40), ("[TALKING]  " if Voice.transmitting else "") + voice,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, vcol)

	if networked and world.local_player == null:
		c.draw_string(font, Vector2(0, size.y - 70), "Spectating. You'll play next round.", HORIZONTAL_ALIGNMENT_CENTER, size.x, 18, Color(1, 1, 1, 0.7))

	if world.local_player != null and not world.local_player.alive:
		c.draw_string(font, Vector2(0, size.y * 0.5 - 60), "Tagged! Respawning...", HORIZONTAL_ALIGNMENT_CENTER, size.x, 22, Color(1, 1, 1, 0.8))

	if _banner != "":
		c.draw_rect(Rect2(0, size.y * 0.5 - 40, size.x, 70), Color(0, 0, 0, 0.6))
		c.draw_string(font, Vector2(0, size.y * 0.5 + 6), _banner, HORIZONTAL_ALIGNMENT_CENTER, size.x, 30, Color.WHITE)
