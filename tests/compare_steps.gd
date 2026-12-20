extends "res://tests/compare_windows.gd"
## args: folder file from to : one-step differences
func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var args := OS.get_cmdline_user_args(); var level := LevelData.read(stages[args[1].get_slice("_", 0)] + ".json"); var run: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join(args[1] + ".json"))); var frames: Array = run.frames
	var from := int(OS.get_environment("FROM")) if OS.has_environment("FROM") else 14
	while frames[from].bodies.is_empty() or frames[from + 1].bodies.is_empty(): from += 1
	var sim := start_from(level, frames.slice(from)); var input := ReferenceInput.new(sim.params); sim.idle_enabled = false
	for frame: Dictionary in frames.slice(0, from + 1): input.update(0.0, frame.keys.contains("L"), frame.keys.contains("R"))
	sim.tilt = input.tilt; sim._gravity = sim.up() * -ReferenceSim.GRAVITY
	for i in range(from + 2, int(args[3]) + 1):
		var keys: String = frames[i - LATENCY].keys; var strength := input.update(0.0, keys.contains("L"), keys.contains("R")); sim.tilt = input.tilt
		if strength >= 0.0: sim.jump(strength)
		sim.split_button(keys.contains("O")); look(sim); sim.step(0.0)
		if frames[i].bodies.is_empty() or frames[i - 1].bodies.is_empty(): continue
		if i >= int(args[2]):
			for k in mini(sim.blobs.size(), frames[i].bodies.size()):
				var b: ReferenceBlob = sim.blobs[k]; var p := points_of(frames[i].bodies[k])
				if p.size() != b.pos.size(): print("%d sizes differ" % i); continue
				var pv := points_of({"points": frames[i].bodies[k].prev}); var line := ""; var worst := 0.0
				for q in p.size(): worst = maxf(worst, p[q].distance_to(b.pos[q]))
				for q in p.size(): line += " (%.2f,%.2f)%s" % [p[q].x - b.pos[q].x, p[q].y - b.pos[q].y, "c" if b.pushes[q] != Vector2.ZERO else ""]
				if worst > 0.015: print("%d %s b%d at %s v %s gust %d |%s" % [i, frames[i].keys, k, middle(p).snapped(Vector2(.1, .1)), (middle(p) - middle(pv)).snapped(Vector2(.01, .01)), b.gust_ticks, line])
		resync(sim, frames[i - 1], frames[i])
	quit()
