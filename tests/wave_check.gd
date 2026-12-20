extends "res://tests/compare_windows.gd"
## Checks our water surface against the real one read from memory (tools/emu/waves.mjs WAVE_FRAMES=...).
##   WARM=90 PLACED=1 godot --headless --path . --script res://tests/wave_check.gd -- <folder> <run> <series.json> [shift]
## Measured: 4-8_water1, frames 58 to 100, worst height difference 0.07 to 0.39 u.
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var level := LevelData.read(preload("res://game/main.gd").STAGES[a[1].get_slice("_", 0)] + ".json")
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(a[0].path_join(a[1] + ".json"))).frames
	var series: Array = JSON.parse_string(FileAccess.get_file_as_string(a[2]))
	var sim := start_from(level, frames)
	var input := ReferenceInput.new(sim.params)
	input.update(0.0, frames[0].keys.contains("L"), frames[0].keys.contains("R"))
	sim.tilt = input.tilt
	sim._gravity = sim.up() * -ReferenceSim.GRAVITY
	place_characters(sim, a[0], a[1])
	var water: StageWater.Water = sim.objects.waters[0]
	var start := int(OS.get_environment("START_INDEX")) if OS.has_environment("START_INDEX") else 1
	var first: Dictionary = series[start].pools[0].hits[0]      # The run starts at frame 1; frame 0 gives the previous positions.
	water.heights = PackedFloat32Array(first.h)
	water.speeds = PackedFloat32Array(first.w)
	water.impulses = PackedFloat32Array(first.b)
	water.lean = -float(first.phi)
	water.tilt_was = float(first.target) * signf(sim.tilt)
	water.tilt_before = 0.0
	var shift := int(a[3]) if a.size() > 3 else 0
	for i in range(2, 175):
		advance_with(sim, input, frames, i)
		resync(sim, frames[i - 1], frames[i])
		for s: Dictionary in series:
			if int(s.frame) + shift == i:
				var real: Array = s.pools[0].hits[0].h
				var worst := 0.0
				var where := 0
				for k in real.size():
					if absf(real[k] - water.heights[k]) > worst:
						worst = absf(real[k] - water.heights[k])
						where = k
				print("   worst at ", where, " real ", snappedf(real[where], 0.001), " ours ", snappedf(water.heights[where], 0.001), " b real ", snappedf(s.pools[0].hits[0].b[where], 0.001), " ours ", snappedf(water.impulses[where], 0.001), " w real ", snappedf(s.pools[0].hits[0].w[where], 0.001), " ours ", snappedf(water.speeds[where], 0.001))
				print("   b0 real ", snappedf(s.pools[0].hits[0].b[0], 0.001), " ours ", snappedf(water.impulses[0], 0.001), " tilt ours ", snappedf(sim.tilt, 0.0001), " target real ", snappedf(s.pools[0].hits[0].target, 0.0001))
				print("W%d phi real %.4f ours %.4f  worst h %.3f  h0..3 real %s ours %s" % [i, s.pools[0].hits[0].phi, -water.lean, worst, str(real.slice(0, 4).map(func(v: float) -> float: return snappedf(v, 0.01))), str(Array(water.heights).slice(0, 4).map(func(v: float) -> float: return snappedf(v, 0.01)))])
	quit()
