extends SceneTree
## Starts from a recording in which the real blob was idling, forces each idle activity, and
## shows how far ours moves under tilt compared with the real one.
##   godot --headless --path . --script res://tests/idle_test.gd -- 150765568 <run.json>[@from]

const C := preload("res://tests/compare_emu.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var level := LevelData.read(args[0] + ".json")
	var skip := int(args[1].get_slice("@", 1)) if args[1].contains("@") else 0
	var all: Array = JSON.parse_string(FileAccess.get_file_as_string(args[1].get_slice("@", 0))).frames
	var frames := all.slice(skip)
	var real := func(i: int) -> Vector2: return C.middle(C.points_of(frames[i].bodies[0]))
	var n := frames.size() - 1
	print("real   ", range(0, n, 25).map(func(i: int) -> int: return roundi(real.call(i).x - real.call(0).x)))
	for mode: int in [ReferenceBlob.Mode.NONE, ReferenceBlob.Mode.STAND, ReferenceBlob.Mode.FIDGET, ReferenceBlob.Mode.WANDER]:
		var sim := C.start_from(level, frames)
		sim.idle_enabled = false
		var b: ReferenceBlob = sim.blobs[0]
		b.mode = mode
		b.mode_ticks = 100000
		b.wander = 2
		var input := ReferenceInput.new(sim.params)
		var xs := [0]
		for i in range(2, n):
			var keys: String = frames[i - 1].keys
			input.update(0.0, keys.contains("L"), keys.contains("R"))
			sim.tilt = input.tilt
			sim.step(0.0)
			if i % 25 == 0: xs.append(roundi(b.centroid.x - real.call(0).x))
		print(["none   ", "gather ", "stand  ", "wander ", "fidget "][mode], xs, "  mode at end ", b.mode)
	quit()
