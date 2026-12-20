extends SceneTree
## Pictures of how a stage begins and idles, without any input. In a window only.
##   godot --path . --script res://tests/start_shots.gd -- <stage> <frame>...

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var main := preload("res://game/main.gd")
	var game := StageGame.new()
	game.read_input = false
	game.character = main.character_for(args[0])
	root.add_child(game)
	game.open(main.STAGES[args[0]])
	game.set_physics_process(false)
	var wanted := Array(args.slice(1)).map(func(t: String) -> int: return int(t))
	for i in int(wanted.max()) + 1:
		game._physics_process(1.0 / 60.0)
		if i in wanted:
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("shots/start_%s_%04d.png" % [args[0], i])
	quit()
