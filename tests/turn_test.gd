extends "res://tests/compare_windows.gd"
## The turning world of 5-8: our blob against a recorded one, step by step, with the turn starting at a given frame.
##   godot --headless --path . --script res://tests/turn_test.gd -- <folder> <run> <605 or 606> <first frame> [last frame]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var level := LevelData.read(preload("res://game/main.gd").STAGES["5-8"] + ".json")
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join(args[1] + ".json"))).frames
	for frame: Dictionary in frames:
		frame.bodies = frame.bodies.filter(func(b: Dictionary) -> bool: return absf(b.points[0]) > 60.0)
	for start in range(int(args[3]), int(args[4]) + 1 if args.size() > 4 else int(args[3]) + 1):
		var sim := start_from(level, frames)
		if args[2] == "606":
			sim.world_turn = deg_to_rad(-90.0)
		sim._gravity = sim.up() * -ReferenceSim.GRAVITY
		var total := 0.0
		var good := 0
		var worst_of := []
		for i in range(2, frames.size() - 1):
			if i == start:
				sim.objects.state[sim.objects.nodes[int(args[2])].inputs.in_rotate] = 1
			look(sim)
			sim.step(0.0)
			var p := points_of(frames[i].bodies[0])
			var mine: ReferenceBlob = sim.blobs[0]
			var worst := 0.0
			for q in p.size():
				worst = maxf(worst, p[q].distance_to(mine.pos[q]))
			total += worst
			good += int(worst < 0.05)
			if worst >= 0.05 and args.size() <= 4:
				print("f%d at %s turn %.1f worst %.2f touching %d  off %s" % [i, middle(p).round(), rad_to_deg(sim.world_turn), worst, mine.contacts, (middle(p) - middle(mine.pos)).snapped(Vector2(.001, .001))])
			if args.size() <= 4 and OS.has_environment("GRAVITY") and mine.contacts == 0:
				# In the air the whole difference is gravity.
				var g := sim.up() * -ReferenceSim.GRAVITY + middle(p) - middle(mine.pos)
				print("g%d turn %.1f  real gravity %s length %.3f, turned %.1f" % [i, rad_to_deg(sim.world_turn), g.snapped(Vector2(.001, .001)), g.length(), rad_to_deg(Vector2.DOWN.angle_to(g))])
			resync(sim, frames[i - 1], frames[i])
		print("start %d: %d of %d steps good, sum %.2f" % [start, good, frames.size() - 3, total])
	quit()
