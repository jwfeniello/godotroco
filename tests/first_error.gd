extends "res://tests/compare_windows.gd"
## For every window that misses: the first step in which a point is off by more than LEAST, and what our blob
## touches then. Groups show which rule to look at.
##   godot --headless --path . --script res://tests/first_error.gd -- <folder> [from=14] [only]

const LEAST := 0.01

func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var a := OS.get_cmdline_user_args()
	var from := int(a[1]) if a.size() > 1 else 14
	for file in DirAccess.get_files_at(a[0]):
		if not file.ends_with(".json") or file == "known.json" or (a.size() > 2 and not file.contains(a[2])):
			continue
		var level := LevelData.read(stages[file.get_basename().get_slice("_", 0)] + ".json")
		var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(a[0].path_join(file))).frames
		look_at(level, frames, from, a[0], file.get_basename())
	quit()


func look_at(level: LevelData, frames: Array, from: int, folder: String, run: String) -> void:
	if frames[0].bodies.is_empty() or frames[1].bodies.is_empty():
		return
	var sim := start_from(level, frames)
	var input := ReferenceInput.new(sim.params)
	input.update(0.0, frames[0].keys.contains("L"), frames[0].keys.contains("R"))
	sim.tilt = input.tilt
	sim._gravity = sim.up() * -ReferenceSim.GRAVITY
	place_characters(sim, folder, run)
	var idling := idle_frames(frames)
	var worst := 0.0
	var first := ""
	var at := from
	for i in range(2, frames.size() - 1):
		if frames[i].bodies.is_empty() or sim.blobs.is_empty():
			return
		var start := i <= from or (i - from) % WINDOW == 0
		if start and i > from:
			if worst > GOOD and at + WINDOW <= idling.get(at, 99999) and not near_biter(level, frames, at):
				print("%s@%d worst %.2f  %s" % [run, at, worst, first])
			worst = 0.0
			first = ""
			at = i
		if start:
			resync(sim, frames[i - 2], frames[i - 1])
		var was := sim.blobs.map(func(b: ReferenceBlob) -> int: return b.contacts)
		advance_with(sim, input, frames, i)
		var off := 0.0
		for body: Dictionary in frames[i].bodies:
			var p := points_of(body)
			var mine: ReferenceBlob = null
			for b in sim.blobs:
				if b.pos.size() == p.size() and (mine == null or b.centroid.distance_to(middle(p)) < mine.centroid.distance_to(middle(p))):
					mine = b
			if mine == null:
				off = 99.0
				continue
			for q in p.size():
				off = maxf(off, p[q].distance_to(mine.pos[q]))
		if off > LEAST and first == "":
			var near := []
			if not sim.blobs.is_empty():
				var b: ReferenceBlob = sim.blobs[0]
				for s in sim.objects.surfaces:
					if not s.solid:
						continue
					for k in s.seg_a.size():
						if Geometry2D.get_closest_point_to_segment(b.core, s.points[s.seg_a[k]], s.points[s.seg_b[k]]).distance_to(b.core) < b.rest_radius + 3.0:
							near.append("%s%d%s" % [s.node.type, s.node.index, "~" if s.moved else ""])
							break
				var points := []
				if not sim.blobs.is_empty() and points_of(frames[i].bodies[0]).size() == sim.blobs[0].pos.size():
					var p := points_of(frames[i].bodies[0])
					var q := points_of({points = frames[i].bodies[0].prev})
					for k in p.size():
						if p[k].distance_to(sim.blobs[0].pos[k]) > 0.004 or q[k].distance_to(sim.blobs[0].prev[k]) > 0.004:
							points.append("%d:%s|%s push %s" % [k, (p[k] - sim.blobs[0].pos[k]).snapped(Vector2(.01, .01)), (q[k] - sim.blobs[0].prev[k]).snapped(Vector2(.01, .01)), sim.blobs[0].pushes[k].snapped(Vector2(.01, .01))])
				near.append("  POINTS %d: %s" % [points.size(), " ".join(points.slice(0, 3))])
				first = "first %.3f at f%d (%d steps in) n%d touch %d (before %s) mode %d%s%s%s near %s" % [off, i, i - at, b.units, b.contacts, was, b.mode,
						" water" if b.water else "", " gust" if b.in_gust else "", " cling" if b.clinging else "", near]
		worst = maxf(worst, off)
