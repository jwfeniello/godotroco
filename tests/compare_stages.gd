extends "res://tests/compare_emu.gd"
## Compares recordings from many stages with the same input here. Files are named <stage>.json or
## <stage>_<what>.json. Every run starts from the real state at `from` and is never corrected.
##   godot --headless --path . --script res://tests/compare_stages.gd -- <folder> [from=14] [only]

func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var args := OS.get_cmdline_user_args()
	var from := int(args[1]) if args.size() > 1 else 14
	var all := []
	for file in DirAccess.get_files_at(args[0]):
		if not file.ends_with(".json") or (args.size() > 2 and not file.contains(args[2])):
			continue
		var level := LevelData.read(stages[file.get_basename().get_slice("_", 0)] + ".json")
		all.append(compare(level, args[0].path_join(file) + "@%d" % from, file.get_basename()))
	var close := all.filter(func(e: Dictionary) -> bool: return e.first_off < 0)
	print("%d of %d runs stay within 1 u throughout" % [close.size(), all.size()])
	quit()
