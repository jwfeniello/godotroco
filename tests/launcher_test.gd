extends "res://tests/compare_windows.gd"
## The launcher in the last room of 5-8: our blob against a recorded one, step by step. The launcher is
## started so many steps before the recording.
##   godot --headless --path . --script res://tests/launcher_test.gd -- <folder> <run> <steps> [free]
## With "free" our blob runs by itself after the first step.

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var level := LevelData.read(preload("res://game/main.gd").STAGES["5-8"] + ".json")
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join(args[1] + ".json"))).frames
	for frame: Dictionary in frames:
		frame.bodies = frame.bodies.filter(func(b: Dictionary) -> bool: return absf(b.points[0]) > 300.0)
	var sim := start_from(level, frames)
	sim.world_turn = deg_to_rad(90.0)
	sim._gravity = sim.up() * -ReferenceSim.GRAVITY
	var launcher: StageNode = sim.objects.nodes[420]
	var held := [sim.blobs[0].pos.duplicate(), sim.blobs[0].prev.duplicate()]
	sim.objects.nodes[419]._go(1.0)
	for i in int(args[2]):
		look(sim)
		sim.step(0.0)
		sim.blobs[0].pos = held[0].duplicate()
		sim.blobs[0].prev = held[1].duplicate()
		sim.blobs[0].sync()
	var free := args.size() > 3
	var total := 0.0
	for i in range(2, frames.size() - 1):
		if frames[i].bodies.is_empty():
			break
		look(sim)
		sim.step(0.0)
		if sim.blobs.is_empty():
			break
		var p := points_of(frames[i].bodies[0])
		var mine: ReferenceBlob = sim.blobs[0]
		var worst := 0.0
		for q in p.size():
			worst = maxf(worst, p[q].distance_to(mine.pos[q]))
		total += worst
		var v := middle(p) - middle(points_of({points = frames[i].bodies[0].prev}))
		var u := middle(mine.pos) - middle(mine.prev)
		if worst > 0.05 or free:
			var lo := INF
			for q: Vector2 in launcher.now:
				lo = minf(lo, q.x)
			print("f%d real %s v %s  ours %s v %s  worst %.2f  touching %d  launcher %.1f rest %.1f" % [i, middle(p).snapped(Vector2(.1, .1)), v.snapped(Vector2(.01, .01)),
					middle(mine.pos).snapped(Vector2(.1, .1)), u.snapped(Vector2(.01, .01)), worst, mine.contacts, lo, launcher.world.origin.x - 25.0])
		if not free:
			resync(sim, frames[i - 1], frames[i])
	print("sum %.2f" % total)
	quit()
