extends SceneTree
## Runs a song event from a recording's first frame and prints where the singers end up in both games.
##   godot --headless --path . --script res://tests/song_test.gd -- <folder> <run>

const C := preload("res://tests/compare_emu.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var level := LevelData.read(stages[args[1].get_slice("_", 0)] + ".json")
	var run: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join(args[1] + ".json")))
	var frames: Array = run.frames
	var sim: ReferenceSim = C.start_from(level, frames)
	var event: StageCharacters.SongEvent
	for node in sim.objects.nodes:
		if node is StageCharacters.SongEvent and node.type == args[1].get_slice("_", 1):
			event = node
	var fired := []
	sim.objects.input_fired.connect(func(n: StageNode, what: String) -> void:
		if n.type in ["sousa", "switch1kai", "switch", "fixed_camera"]: fired.append("%d %s.%s" % [sim.objects.ticks, n.type, what]))
	var states := []
	for i in range(2, frames.size()):
		C.look(sim)
		sim.step(0.0)
		if states.is_empty() or states[-1][1] != event.state:
			states.append([i, event.state, event.seats.size()])
		if OS.has_environment("MODES") and i % 12 == 0 and i < int(OS.get_environment("MODES")):
			print("m%d " % i, sim.blobs.map(func(b: ReferenceBlob) -> String: return "%s m%d p%d t%d pl%d %s%s" % [(b.centroid - event.home).round(), b.mode, b.phase, b.phase_ticks, b.planted.size(), "L" if b.led else "", "S%s" % (event.seats[b] - event.home).round() if event.seats.has(b) else ""]))
		if i % 120 == 0 or i == 240:
			var ours := sim.blobs.map(func(b: ReferenceBlob) -> Vector2: return (b.centroid - event.home).round())
			var real := (frames[i].bodies as Array).map(func(b: Dictionary) -> Vector2: return (C.middle(C.points_of(b)) - event.home).round())
			ours.sort()
			real.sort()
			print("f%d real %s\n     ours %s" % [i, real, ours])
	print("states ", states, "  ", fired.slice(0, 12))
	quit()
