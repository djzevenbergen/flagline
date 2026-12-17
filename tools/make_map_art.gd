extends SceneTree
## Writes PLACEHOLDER map textures for every theme into assets/tiles/<theme>/:
##   tile.png (24x24), top.png (24x6), water.png (24x24), background.png (128x128)
## Each theme gets its own pattern so maps look different; redraw them in
## Pixelorama any time. Folders that already have a tile.png are skipped
## unless you pass --force, so your drawings are never overwritten.
##
## Usage: godot --headless -s tools/make_map_art.gd [-- --force]

# theme folder -> [background, tile, edge, water] (same as MapThemes.THEMES)
const THEMES := {
	"default": ["0e1120", "262b40", "8b93b8", "3a7bd5"],
	"blink": ["120d22", "2a2140", "b48cff", "6a5acd"],
	"warden": ["15120c", "3a3226", "e0b45a", "4a7fa8"],
	"smoke": ["0d1512", "24342c", "8fc79a", "4f8f7a"],
	"phantom": ["081418", "14303a", "7df9ff", "2ec4b6"],
	"climber": ["16100e", "3b2c26", "d8c3a5", "5a86a8"],
	"grappler": ["160c10", "33242a", "ef476f", "4f6fa8"],
	"leaper": ["0c1410", "2c3a22", "ffd166", "3fa7c9"],
}

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	var force := "--force" in OS.get_cmdline_user_args()
	var root := ProjectSettings.globalize_path("res://assets/tiles/")
	for theme: String in THEMES:
		var dir := root + theme + "/"
		if FileAccess.file_exists(dir + "tile.png") and not force:
			print("skip %s (already has art; use --force to overwrite)" % theme)
			continue
		DirAccess.make_dir_recursive_absolute(dir)
		_rng.seed = hash(theme)
		var c: Array = THEMES[theme]
		var bg := Color(c[0])
		var tile := Color(c[1])
		var edge := Color(c[2])
		var water := Color(c[3])
		_tile(theme, tile, edge).save_png(dir + "tile.png")
		_top(theme, tile, edge).save_png(dir + "top.png")
		_water(water).save_png(dir + "water.png")
		_background(theme, bg, edge).save_png(dir + "background.png")
		print("wrote %s" % dir)
	quit()


func _img(w: int, h: int, fill: Color) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(fill)
	return img


func _noise(img: Image, amount: float) -> void:
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.0:
				img.set_pixel(x, y, c.lightened(_rng.randf_range(0.0, amount)) if _rng.randf() < 0.5 else c.darkened(_rng.randf_range(0.0, amount)))


## Inside of solid tiles: a different pattern per theme. Must tile seamlessly.
func _tile(theme: String, base: Color, edge: Color) -> Image:
	var img := _img(24, 24, base)
	var dark := base.darkened(0.25)
	var light := base.lightened(0.12)
	match theme:
		"warden":  # bricks
			for y in 24:
				for x in 24:
					var row := y / 6
					var off := 6 if row % 2 == 1 else 0
					if y % 6 == 5 or (x + off) % 12 == 11:
						img.set_pixel(x, y, dark)
		"blink":  # crystal facets
			for y in 24:
				for x in 24:
					if (x + y) % 12 == 0 or (x - y + 24) % 12 == 0:
						img.set_pixel(x, y, light.lerp(edge, 0.25))
		"smoke":  # moss blotches
			for i in 7:
				var cx := _rng.randi_range(0, 23)
				var cy := _rng.randi_range(0, 23)
				for y in range(-2, 3):
					for x in range(-2, 3):
						if Vector2(x, y).length() < 2.3:
							img.set_pixel((cx + x + 24) % 24, (cy + y + 24) % 24, base.lerp(edge, 0.22))
		"phantom":  # circuit traces
			for x in 24:
				img.set_pixel(x, 6, light)
				img.set_pixel(x, 17, light)
			for y in range(6, 18):
				img.set_pixel(8, y, light)
			for p in [Vector2i(8, 6), Vector2i(8, 17), Vector2i(19, 17)]:
				img.set_pixel(p.x, p.y, edge.darkened(0.3))
		"climber":  # rock strata with cracks
			for y in 24:
				if y % 8 == 7:
					for x in 24:
						img.set_pixel(x, y, dark)
			for k in 5:
				img.set_pixel(5 + k, 2 + k, dark)
				img.set_pixel(18 - k / 2, 10 + k, dark)
		"grappler":  # riveted plates
			for i in 24:
				img.set_pixel(i, 0, light)
				img.set_pixel(0, i, light)
				img.set_pixel(i, 23, dark)
				img.set_pixel(23, i, dark)
			for p in [Vector2i(3, 3), Vector2i(20, 3), Vector2i(3, 20), Vector2i(20, 20)]:
				img.set_pixel(p.x, p.y, edge.darkened(0.2))
		"leaper":  # vertical planks with grain
			for y in 24:
				for x in 24:
					if x % 8 == 7:
						img.set_pixel(x, y, dark)
					elif (y + x * 3) % 11 == 0:
						img.set_pixel(x, y, light)
		_:  # default: subtle panels
			for i in 24:
				img.set_pixel(i, 11, light)
				img.set_pixel(11, i, light)
	_noise(img, 0.04)
	return img


## Top edge of solid tiles.
func _top(theme: String, base: Color, edge: Color) -> Image:
	var img := _img(24, 6, Color(0, 0, 0, 0))
	for x in 24:
		for y in 3:
			img.set_pixel(x, y, edge.darkened(0.1 * y))
	match theme:
		"smoke", "leaper":  # grass tufts hanging down
			for x in 24:
				var h := 3 + (_rng.randi() % 3)
				for y in range(3, h):
					img.set_pixel(x, y, edge.darkened(0.35))
		"warden", "grappler":  # trim with studs
			for x in range(2, 24, 6):
				img.set_pixel(x, 1, edge.lightened(0.4))
				img.set_pixel(x, 3, base.darkened(0.3))
		"phantom":  # glowing line
			for x in 24:
				img.set_pixel(x, 0, edge.lightened(0.4))
		"blink":  # crystal points
			for x in range(0, 24, 4):
				img.set_pixel(x + 1, 3, edge)
				img.set_pixel(x + 2, 3, edge.darkened(0.2))
	return img


## Water surface pattern (drawn semi-transparent over the players).
func _water(col: Color) -> Image:
	var img := _img(24, 24, col)
	for y in 24:
		for x in 24:
			if (x + int(sin(y * 0.5) * 3.0)) % 12 == 0:
				img.set_pixel(x, y, col.lightened(0.25))
	_noise(img, 0.05)
	return img


## Background: very low contrast so it never competes with the level.
func _background(theme: String, bg: Color, edge: Color) -> Image:
	var img := _img(128, 128, bg)
	var faint := bg.lerp(edge, 0.08)
	match theme:
		"blink", "phantom":  # stars / signal dots
			for i in 40:
				img.set_pixel(_rng.randi_range(0, 127), _rng.randi_range(0, 127), bg.lerp(edge, 0.25))
		"smoke":  # fog bands
			for y in 128:
				var k := 0.5 + 0.5 * sin(y * TAU / 64.0)
				for x in 128:
					img.set_pixel(x, y, bg.lerp(edge, 0.05 * k))
		"warden", "grappler":  # big faint blocks
			for y in 128:
				for x in 128:
					if x % 32 == 0 or y % 32 == 0:
						img.set_pixel(x, y, faint)
		"climber", "leaper":  # distant ridges
			for x in 128:
				var h := 80 + int(sin(x * TAU / 128.0 * 2.0) * 10.0 + sin(x * TAU / 128.0 * 5.0) * 4.0)
				for y in range(h, 128):
					img.set_pixel(x, y, faint)
		_:
			for y in range(0, 128, 32):
				for x in 128:
					img.set_pixel(x, y, faint)
	return img
