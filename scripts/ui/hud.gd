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
		_banner = "%s wins!   %s" % [MatchWorld.TEAM_NAMES[winner], next]
		if w.config.is_story():
			_banner = "")
	_minimap = _render_minimap(w.level)


## Bottom-right: your class, its ability and the cooldown.
func _draw_ability(c: Control, font: Font, size: Vector2) -> void:
	var p := world.local_player
	if p == null or world.config.game_mode != MatchConfig.GameMode.ULTRA or world.pick_left > 0.0:
		return
	# Class change status, bottom middle (clear of touch buttons).
	var note := ""
	if world.config.is_story():
		pass  # story: your character is fixed
	elif p.pending_class >= 0:
		note = "Next life: %s" % Loadouts.class_name_of(p.pending_class)
	elif not p.alive:
		note = "Change character now: C / pause menu"
	if note != "":
		c.draw_string(font, Vector2(0, size.y - 44), note, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, Color(1, 1, 1, 0.8))
	if TouchControls.active():
		return  # the touch ability stick shows the cooldown
	var lv := p.ability_level()
	var cd := Loadouts.cooldown_at(p.class_id, lv)
	var ability := Loadouts.ability_name(p.class_id)
	var rect := Rect2(size.x - 250, size.y - 100, 230, 72)
	c.draw_rect(rect, Color(0.07, 0.08, 0.13, 0.8))
	c.draw_rect(rect, Color(1, 1, 1, 0.15), false, 1.0)
	c.draw_string(font, rect.position + Vector2(12, 22), Loadouts.class_name_of(p.class_id), HORIZONTAL_ALIGNMENT_LEFT, -1, 16,
		MatchWorld.TEAM_COLORS[p.team])
	# Level and XP toward the next one.
	var lv_text := "Lv %d" % lv if lv < Loadouts.MAX_LEVEL else "Lv MAX"
	c.draw_string(font, rect.position + Vector2(0, 22), lv_text, HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 12, 14, Color(1, 0.85, 0.4))
	c.draw_rect(Rect2(rect.position + Vector2(12, 62), Vector2(206, 3)), Color(1, 1, 1, 0.1))
	c.draw_rect(Rect2(rect.position + Vector2(12, 62), Vector2(206 * Loadouts.level_progress(p.xp()), 3)), Color(1, 0.85, 0.4, 0.8))
	if ability == "":
		c.draw_string(font, rect.position + Vector2(12, 46), "Passive", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.6))
		return
	var ready := p.ability_ready()
	var label := (("[" + InputSetup.pad_label("ability") + "] %s") if InputSetup.using_pad else "[Click] %s") % ability if ready else "%s  %.1fs" % [ability, p.ability_cd]
	var mx := p.max_charges()
	if mx > 1:
		var have := mx if p.ability_charges < 0 else p.ability_charges
		label += "   x%d" % have
		if p.ability_cd > 0.0 and ready:
			label += "  (+1 in %.1fs)" % p.ability_cd
	c.draw_string(font, rect.position + Vector2(12, 42), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
		Color(1, 1, 1, 0.95 if ready else 0.5))
	var frac := 1.0 - clampf(p.ability_cd / maxf(cd, 0.01), 0.0, 1.0) if p.ability_cd > 0.0 else 1.0
	c.draw_rect(Rect2(rect.position + Vector2(12, 50), Vector2(206, 5)), Color(1, 1, 1, 0.12))
	c.draw_rect(Rect2(rect.position + Vector2(12, 50), Vector2(206 * frac, 5)),
		Color(0.5, 1, 0.6) if ready else Color(1, 1, 1, 0.5))


func _render_minimap(level: LevelData) -> ImageTexture:
	var img := Image.create(level.width, level.height, false, Image.FORMAT_RGBA8)
	for y in level.height:
		for x in level.width:
			var col := Color(0, 0, 0, 0.35)
			if level.is_solid(x, y):
				col = Color(0.55, 0.6, 0.75, 0.55)
			elif level.is_water(x, y):
				col = Color(MapThemes.color(level.theme, "water"), 0.7)
			img.set_pixel(x, y, col)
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
	var map_name := world.level.title if world.level.title != "" else "seed %d" % world.level.seed_value
	var sub := "first to %d  |  %s" % [world.config.score_to_win, map_name]
	if world.config.is_story():
		sub = "Stage %d: %s  |  %s  |  first to %d" % [world.config.story_stage + 1,
			Story.stage(world.config.story_stage)["name"], map_name, world.config.score_to_win]
		# Run timer for the leaderboard.
		c.draw_string(font, Vector2(20, 34), Leaderboard.format_time(world.match_time), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
	c.draw_string(font, Vector2(mid - 160, 54), sub,
		HORIZONTAL_ALIGNMENT_CENTER, 320, 11, Color(1, 1, 1, 0.45))

	# Minimap (a match setting, fixed for the whole match)
	if world.config.show_minimap:
		_draw_minimap(c, mid)
	_draw_ability(c, font, size)
	_draw_feed(c, font, size)


func _draw_minimap(c: Control, mid: float) -> void:
	var level := world.level
	var scale := MINIMAP_WIDTH / level.pixel_size().x
	var map_rect := Rect2(mid - MINIMAP_WIDTH * 0.5, 64, MINIMAP_WIDTH, level.pixel_size().y * scale)
	c.draw_texture_rect(_minimap, map_rect, false)
	c.draw_line(Vector2(mid, map_rect.position.y), Vector2(mid, map_rect.end.y), Color(1, 1, 1, 0.4), 1.0)
	for f in world.flags:
		var fp := map_rect.position + f.position * scale
		c.draw_rect(Rect2(fp - Vector2(3, 6), Vector2(6, 6)), MatchWorld.TEAM_COLORS[f.team])
	var viewer := world.local_player.team if world.local_player != null else -1
	for p in world.players:
		if not p.alive or world.concealed_from(p, viewer):
			continue
		var pp := map_rect.position + p.global_position * scale
		c.draw_circle(pp, 3.5 if p == world.local_player else 2.5, MatchWorld.TEAM_COLORS[p.team])
		if p == world.local_player:
			c.draw_arc(pp, 5.0, 0, TAU, 12, Color.WHITE, 1.0)


func _draw_feed(c: Control, font: Font, size: Vector2) -> void:
	var y := 30.0
	for i in range(_feed.size() - 1, maxi(_feed.size() - 5, 0) - 1, -1):
		var item: Array = _feed[i]
		c.draw_string(font, Vector2(size.x - 420, y), item[0], HORIZONTAL_ALIGNMENT_RIGHT, 400, 14,
			Color(1, 1, 1, clampf(item[1], 0.0, 1.0) * 0.85))
		y += 20.0

	# Controls hint
	var hint := "A/D move   Space jump (hold for height, against walls to wall-jump)   K dash   hold L lock-on   Esc menu"
	if world.config.game_mode == MatchConfig.GameMode.ULTRA:
		hint = hint.replace("hold L lock-on", "hold L lock-on   click ability (mouse aims)   C character")
	if world.config.is_story():
		hint = hint.replace("   C character", "")
	elif not networked:
		hint += "   R new map"
	if InputSetup.using_pad:
		var L := InputSetup.pad_label
		hint = "Stick move   %s jump (hold for height, against walls to wall-jump)   %s dash   hold %s lock-on   Start menu" \
			% [L.call("jump"), L.call("dash"), L.call("lock_target")]
		if world.config.game_mode == MatchConfig.GameMode.ULTRA:
			hint = hint.replace("lock-on", "lock-on   %s ability (right stick aims)" % L.call("ability"))
			if not world.config.is_story():
				hint += "   %s character" % L.call("change_class")
		if not networked and not world.config.is_story():
			hint += "   %s new map" % L.call("regenerate")
	if not TouchControls.active():
		c.draw_string(font, Vector2(20, size.y - 20), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.4))

	if networked:
		var voice := "Voice off (Settings)"
		if Settings.voice_mode != Settings.VoiceMode.OFF:
			var how := "hold V to talk" if Settings.voice_mode == Settings.VoiceMode.PUSH_TO_TALK else "open mic"
			if InputSetup.using_pad:
				how = how.replace("hold V", "hold " + InputSetup.pad_label("push_to_talk"))
			var chan := Settings.channel_name()
			if Settings.voice_channel == Settings.VoiceChannel.ALL:
				chan = "Team + nearby enemies" if world.config.proximity_voice else "Team + enemies"
			else:
				chan = "Team only"
			voice = "Voice: %s (%s to switch)   %s" % [chan, InputSetup.pad_label("voice_channel") if InputSetup.using_pad else "B", how]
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
