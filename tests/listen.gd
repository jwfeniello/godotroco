extends SceneTree
## Plays a stage without input, for recording its sound:
##   godot --path . --write-movie out.avi --fixed-fps 60 --resolution 96x54 --script res://tests/listen.gd -- <stage> <character> <seconds> [theme]
## tools/emu/compare_sound.py then compares it with a recording of the real game.

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var game := StageGame.new()
	game.read_input = false
	game.character = args[1]
	game.finished_before = true
	game.theme = args.size() > 3
	root.add_child(game)
	game.open(preload("res://game/main.gd").STAGES[args[0]])
	for i in int(float(args[2]) * 60.0):
		await process_frame
	quit()
