extends SceneTree
## Writes starter files for drawing sprites:
##   assets_src/palettes/flagline.gpl        palette (import into Pixelorama)
##   assets_src/guides/player_frame_guide.png 32x32: hitbox, feet line, center
##   assets_src/guides/flag_frame_guide.png   24x40: pole position and base line
## With --test-strips it also writes placeholder player strips into
## assets/sprites/player/ to check the sprite pipeline (delete them after).
##
## Usage: godot --headless -s tools/make_art_guides.gd [-- --test-strips]

# Reserved team greys: recoloured to the team colour by shaders/team_recolor.gdshader.
const TEAM_KEYS := [Color8(90, 90, 90), Color8(138, 138, 138), Color8(180, 180, 180), Color8(220, 220, 220)]

const PALETTE := [
	["team shadow (recoloured)", "5a5a5a"], ["team mid (recoloured)", "8a8a8a"],
	["team light (recoloured)", "b4b4b4"], ["team highlight (recoloured)", "dcdcdc"],
	["ink", "0b0e17"], ["night", "14182a"], ["deep", "1e2338"], ["tile", "262b40"],
	["slate", "323a56"], ["steel dark", "3a4160"], ["steel", "4b5478"], ["steel light", "6b7499"],
	["edge", "8b93b8"], ["mist", "aab1cf"], ["cloud", "d0d5ea"], ["white", "f4f6ff"],
	["visor glow", "7df9ff"], ["teal", "2ec4b6"], ["green", "7bd389"], ["moss", "3e7c59"],
	["yellow", "ffd166"], ["gold", "c9a227"], ["red", "ef476f"], ["wine", "8c2f4a"],
	["violet", "9b5de5"], ["plum", "4b2e6b"], ["sand", "d8c3a5"], ["brown", "8d6a5a"],
	["dark brown", "4a3a3a"], ["skin light", "f2c9a0"], ["skin mid", "c68b5e"], ["skin dark", "7a4b35"],
]


func _init() -> void:
	var root := ProjectSettings.globalize_path("res://")
	DirAccess.make_dir_recursive_absolute(root + "assets_src/palettes")
	DirAccess.make_dir_recursive_absolute(root + "assets_src/guides")

	var gpl := "GIMP Palette\nName: Flagline\nColumns: 8\n#\n"
	for entry: Array in PALETTE:
		var c := Color(entry[1])
		gpl += "%3d %3d %3d\t%s\n" % [c.r8, c.g8, c.b8, entry[0]]
	var f := FileAccess.open(root + "assets_src/palettes/flagline.gpl", FileAccess.WRITE)
	f.store_string(gpl)
	f.close()

	# Player guide: hitbox outline (16x28, feet on the bottom row), center line.
	var g := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		g.set_pixel(15, y, Color(1, 1, 1, 0.15))
		g.set_pixel(16, y, Color(1, 1, 1, 0.15))
	for x in range(8, 24):
		g.set_pixel(x, 4, Color(1, 0.2, 0.2, 0.7))
		g.set_pixel(x, 31, Color(1, 0.2, 0.2, 0.7))
	for y in range(4, 32):
		g.set_pixel(8, y, Color(1, 0.2, 0.2, 0.7))
		g.set_pixel(23, y, Color(1, 0.2, 0.2, 0.7))
	g.save_png(root + "assets_src/guides/player_frame_guide.png")

	# Flag guide: pole at x=1, base on the bottom row.
	var fg := Image.create(24, 40, false, Image.FORMAT_RGBA8)
	for y in 40:
		fg.set_pixel(1, y, Color(1, 0.2, 0.2, 0.6))
	for x in 24:
		fg.set_pixel(x, 39, Color(1, 0.2, 0.2, 0.6))
	fg.save_png(root + "assets_src/guides/flag_frame_guide.png")

	if "--test-strips" in OS.get_cmdline_user_args():
		DirAccess.make_dir_recursive_absolute(root + "assets/sprites/player")
		_test_strip(root + "assets/sprites/player/player_idle.png", 4, 0)
		_test_strip(root + "assets/sprites/player/player_run.png", 8, 2)
		_test_strip(root + "assets/sprites/player/player_tagged.png", 6, 0)
	print("Art guides written to assets_src/")
	quit()


## A placeholder body in the team greys that bobs, so animation is visible.
func _test_strip(path: String, frames: int, bob: int) -> void:
	var img := Image.create(32 * frames, 32, false, Image.FORMAT_RGBA8)
	for i in frames:
		var dy := (i % 2) * bob
		for y in range(4 + dy, 32):
			for x in range(8, 24):
				var key: Color = TEAM_KEYS[2]
				if x < 10:
					key = TEAM_KEYS[0]
				elif x < 12:
					key = TEAM_KEYS[1]
				elif x > 20:
					key = TEAM_KEYS[3]
				img.set_pixel(i * 32 + x, y, key)
		for x in range(14, 23):
			img.set_pixel(i * 32 + x, 9 + dy, Color("0b0e17"))
			img.set_pixel(i * 32 + x, 10 + dy, Color("0b0e17"))
	img.save_png(path)
