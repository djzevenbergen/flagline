class_name MapThemes
extends RefCounted
## The look of a map: colours plus optional textures you can redraw.
##
## Textures live in assets/tiles/<theme>/ (theme "" uses assets/tiles/default/):
##   tile.png        24x24  inside of solid tiles (tiled)
##   top.png         24x6   top edge of solid tiles (grass, trim, plates...)
##   water.png       24x24  water surface pattern (drawn semi-transparent)
##   background.png  any size, tiles across the whole map behind everything
## Any missing texture falls back to the colours below. Placeholders are made by
## tools/make_map_art.gd (it never overwrites files you've drawn).

const DIR := "res://assets/tiles"

const THEMES := {
	"": {"name": "Default", "bg": "0e1120", "tile": "262b40", "edge": "8b93b8", "water": "3a7bd5"},
	"blink": {"name": "Prism Rift", "bg": "120d22", "tile": "2a2140", "edge": "b48cff", "water": "6a5acd"},
	"warden": {"name": "Bastion", "bg": "15120c", "tile": "3a3226", "edge": "e0b45a", "water": "4a7fa8"},
	"smoke": {"name": "Fogmarsh", "bg": "0d1512", "tile": "24342c", "edge": "8fc79a", "water": "4f8f7a"},
	"phantom": {"name": "Signal Grid", "bg": "081418", "tile": "14303a", "edge": "7df9ff", "water": "2ec4b6"},
	"climber": {"name": "Sheer Cliffs", "bg": "16100e", "tile": "3b2c26", "edge": "d8c3a5", "water": "5a86a8"},
	"grappler": {"name": "Foundry", "bg": "160c10", "tile": "33242a", "edge": "ef476f", "water": "4f6fa8"},
	"leaper": {"name": "Treetops", "bg": "0c1410", "tile": "2c3a22", "edge": "ffd166", "water": "3fa7c9"},
}

static var _tex_cache := {}


static func get_theme(id: String) -> Dictionary:
	return THEMES.get(id, THEMES[""])


static func color(id: String, key: String) -> Color:
	return Color(String(get_theme(id)[key]))


static func folder(id: String) -> String:
	return "%s/%s" % [DIR, id if id != "" else "default"]


## A theme texture (tile, top, water, background), or null if not drawn yet.
static func texture(id: String, part: String) -> Texture2D:
	var key := id + "/" + part
	if not _tex_cache.has(key):
		var path := "%s/%s.png" % [folder(id), part]
		_tex_cache[key] = load(path) if ResourceLoader.exists(path) else null
	return _tex_cache[key]
