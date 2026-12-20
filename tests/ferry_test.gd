extends "res://tests/compare_emu.gd"
## The ride on the ferry in 1-3 against a recorded one: a blob dropped on it after the song.
##   godot --headless --path . --script res://tests/ferry_test.gd -- <recording>

func _initialize() -> void:
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0])).frames
	for f: Dictionary in frames:                       # Only the one on the ferry.
		f.bodies = f.bodies.filter(func(b: Dictionary) -> bool: return int(b.slot) == 0)
	var level := LevelData.read(preload("res://game/main.gd").STAGES["1-3"] + ".json")
	var sim := start_from(level, frames)
	var ferry: StageCharacters.Ferry
	for node in sim.objects.nodes:
		if node is StageCharacters.Ferry and node.home.distance_to(sim.blobs[0].core) < 100.0:
			ferry = node
	ferry.ready = true
	ferry.acting = 2000                                # The song is long over.
	for s in ferry.parts:
		s.solid = true
		s.rate = 0.9
	var worst := 0.0
	var sum := 0.0
	for i in range(2, frames.size() - 1):
		look(sim)
		sim.step(0.0)
		var real := middle(points_of(frames[i].bodies[0]))
		var off := real.distance_to(middle(sim.blobs[0].pos))
		worst = maxf(worst, off)
		sum += off
		if i % 60 == 0:
			print("f%d real %s ours %s" % [i, (real - ferry.home).snapped(Vector2(.1, .1)), (middle(sim.blobs[0].pos) - ferry.home).snapped(Vector2(.1, .1))])
	print("average %.2f u, worst %.2f u over %d steps" % [sum / (frames.size() - 3), worst, frames.size() - 3])
	quit()
