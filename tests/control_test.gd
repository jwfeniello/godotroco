extends SceneTree
## Starts every stage as the player does and checks that the buttons work soon afterwards.
##   godot --headless --path . --script res://tests/control_test.gd

func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var bad := 0
	for stage: String in (OS.get_cmdline_user_args() if OS.get_cmdline_user_args() else stages.keys()):
		var game := StageGame.new()
		game.with_opening = false
		game.read_input = false
		root.add_child(game)
		await process_frame            # Its sound player gets ready first.
		game.set_physics_process(false)
		game.open(stages[stage])
		var free_at := -1
		var tilted := 0.0
		for i in 900:
			game.keys.right = i > 20 and i % 200 < 150
			game.keys.left = i % 200 > 185
			game._physics_process(1.0 / 60.0)
			if not game.objects.controls.locked and free_at < 0:
				free_at = i
			elif game.objects.controls.locked:
				free_at = -1
			tilted = maxf(tilted, absf(game.sim.tilt))
		var ok := free_at >= 0 and free_at < 700 and tilted > 0.4
		bad += int(not ok)
		print("%-5s %s  in control from frame %d on, tilt reached %.0f degrees, units %d" % ["ok" if ok else "FAIL", stage, free_at, rad_to_deg(tilted), game.sim.total_units()])
		game.free()
	print("%d failed" % bad)
	quit(mini(bad, 1))
