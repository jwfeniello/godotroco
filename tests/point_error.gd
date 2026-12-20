extends "res://tests/compare_windows.gd"
## Our blob follows a recording step by step; prints each point's error (now and before) for some frames.
##   godot --headless --path . --script res://tests/point_error.gd -- <folder> <run> <from> <to>

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var level := LevelData.read(preload("res://game/main.gd").STAGES[a[1].get_slice("_", 0)] + ".json")
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(a[0].path_join(a[1] + ".json"))).frames
	var sim := start_from(level, frames)
	var input := ReferenceInput.new(sim.params)
	input.update(0.0, frames[0].keys.contains("L"), frames[0].keys.contains("R"))
	sim.tilt = input.tilt
	sim._gravity = sim.up() * -ReferenceSim.GRAVITY
	place_characters(sim, a[0], a[1])
	for i in range(2, mini(int(a[3]) + 1, frames.size() - 1)):
		advance_with(sim, input, frames, i)
		if sim.blobs.is_empty() or frames[i].bodies.is_empty():
			break
		if i >= int(a[2]):
			var b: ReferenceBlob = sim.blobs[0]
			var p := points_of(frames[i].bodies[0])
			var q := points_of({points = frames[i].bodies[0].prev})
			var up := sim.up()
			print("E%d %s tilt %.1f clip %s %.1f  %s" % [i, frames[i].keys, rad_to_deg(sim.tilt), b.clip, b.clip_tick, range(p.size()).filter(func(k: int) -> bool: return p[k].distance_to(b.pos[k]) > 0.004 or q[k].distance_to(b.prev[k]) > 0.004).map(func(k: int) -> String:
				return "%d:%s|%s" % [k, (p[k] - b.pos[k]).snapped(Vector2(.001, .001)), (q[k] - b.prev[k]).snapped(Vector2(.001, .001))])])
			print("   ring from centre ", range(p.size()).map(func(k: int) -> Vector2: return (p[k] - middle(p)).snapped(Vector2(.1, .1))))
		resync(sim, frames[i - 1], frames[i])
	quit()
