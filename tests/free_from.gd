extends "res://tests/compare_windows.gd"
## Follows a recording up to one step, then lets our blob run free and prints both, with the surfaces near it.
##   godot --headless --path . --script res://tests/free_from.gd -- <folder> <run> <free from> <until>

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
	for i in range(2, mini(int(a[3]), frames.size() - 1)):
		advance_with(sim, input, frames, i)
		if sim.blobs.is_empty() or frames[i].bodies.is_empty():
			break
		var b: ReferenceBlob = sim.blobs[0]
		if i >= int(a[2]) - 1:
			var p := points_of(frames[i].bodies[0])
			var near := {}
			for s in sim.objects.surfaces:
				for k in s.seg_a.size():
					var u := s.points[s.seg_a[k]]
					var w := s.points[s.seg_b[k]]
					var d := Geometry2D.get_closest_point_to_segment(b.core, u, w).distance_to(b.core)
					if s.solid and d < near.get(s, 14.0):
						near[s] = d
			print("F%d real %s v %s  ours %s v %s core off %s touches %d  %s" % [i, middle(p).snapped(Vector2(.1, .1)), (middle(p) - middle(points_of({points = frames[i].bodies[0].prev}))).snapped(Vector2(.01, .01)),
					middle(b.pos).snapped(Vector2(.1, .1)), (middle(b.pos) - middle(b.prev)).snapped(Vector2(.01, .01)), (b.core - b.centroid).snapped(Vector2(.1, .1)), b.touches,
					near.keys().map(func(s: Surface) -> String: return "%s%d at %.1f%s%s" % [s.node.type, s.node.index, near[s], " both" if s.both_sides else "", " soft" if s.share.is_valid() else ""])])
		if i >= int(a[2]) and OS.has_environment("POINTS"):
			var q := points_of(frames[i].bodies[0])
			var qp := points_of({points = frames[i].bodies[0].prev})
			print("P%d " % i, range(q.size()).filter(func(k: int) -> bool: return q[k].distance_to(b.pos[k]) > 0.0015 or qp[k].distance_to(b.prev[k]) > 0.0015).map(func(k: int) -> String:
				return "%d: now %s before %s push %s" % [k, (q[k] - b.pos[k]).snapped(Vector2(.001, .001)), (qp[k] - b.prev[k]).snapped(Vector2(.001, .001)), b.pushes[k].snapped(Vector2(.001, .001))]))
		if i < int(a[2]):
			resync(sim, frames[i - 1], frames[i])
	quit()
