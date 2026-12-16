extends SceneTree
## Debug: print a level as ASCII. Usage:
##   godot --headless -s tools/dump_level.gd -- --seed=N [--x0=..] [--x1=..]
## '#' solid, '.' standable, 'F' flag, 'S' spawn.

func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var d := LevelGenerator.generate(int(args.get("seed", "1")))
	var nav := NavGraph.new(d)
	var x0 := int(args.get("x0", "0"))
	var x1 := int(args.get("x1", str(d.width - 1)))
	for y in d.height:
		var row := "%2d " % y
		for x in range(x0, x1 + 1):
			var c := Vector2i(x, y)
			if c in d.flag_cells: row += "F"
			elif c in d.spawn_cells[0] or c in d.spawn_cells[1]: row += "S"
			elif d.is_solid(x, y): row += "#"
			elif nav.standable(x, y): row += "."
			else: row += " "
		print(row)
	if args.has("from") and args.has("to"):
		var f: PackedStringArray = String(args["from"]).split(","); var t: PackedStringArray = String(args["to"]).split(",")
		print(nav.astar.get_point_path(int(f[1]) * d.width + int(f[0]), int(t[1]) * d.width + int(t[0])))
	quit()
