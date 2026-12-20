extends "res://tests/compare_windows.gd"
## For every fruit our blob eats while it follows a recording: how many steps later the real gulp runs.
##   godot --headless --path . --script res://tests/gulp_test.gd -- <folder>...

func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	for folder in OS.get_cmdline_user_args():
		for file in DirAccess.get_files_at(folder):
			if not file.ends_with(".json") or file == "known.json":
				continue
			var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(file))).frames
			if frames[0].bodies.size() != 1:
				continue
			var level := LevelData.read(stages[file.get_basename().get_slice("_", 0)] + ".json")
			var sim := start_from(level, frames)
			var input := ReferenceInput.new(sim.params)
			input.update(0.0, frames[0].keys.contains("L"), frames[0].keys.contains("R"))
			sim.tilt = input.tilt
			sim._gravity = sim.up() * -ReferenceSim.GRAVITY
			place_characters(sim, folder, file.get_basename())
			var eaten := []
			sim.objects.thing_changed.connect(func(node: StageNode, what: String, _v: int) -> void:
				if what == "eaten": eaten.append([sim.objects.ticks, node]))
			var moves := []            # Per step: the real clip movement of point 0, in the body's own frame.
			var at_step := []
			for i in range(2, frames.size() - 1):
				var had := eaten.size()
				advance_with(sim, input, frames, i)
				if sim.blobs.size() != 1 or frames[i].bodies.size() != 1 or points_of(frames[i].bodies[0]).size() != sim.blobs[0].pos.size():
					moves.append(null)
					if sim.blobs.is_empty() or frames[i].bodies.is_empty():
						break
					resync(sim, frames[i - 1], frames[i])
					continue
				var b: ReferenceBlob = sim.blobs[0]
				var by: Vector2 = FaceMotion.at(b.clip, int(b.clip_tick)) - FaceMotion.at(b.clip, int(b.clip_tick) - 1) if b.clip_tick >= 1.0 else Vector2.ZERO
				if b.clip_tick == 1.0:
					by = FaceMotion.at(b.clip, 1)
				var turn := (b.pos[0] - b.core).angle() + PI / 2.0
				moves.append(by + (points_of(frames[i].bodies[0])[0] - b.pos[0]).rotated(-turn))
				if eaten.size() > had:
					at_step.append([moves.size() - 1, i, eaten[-1][1]])
				resync(sim, frames[i - 1], frames[i])
			for one: Array in at_step:
				var best := 99
				var least := INF
				var still := 0.0
				for s in range(-3, 12):
					var sum := 0.0
					var count := 0
					for k in 30:
						var j: int = one[0] + k
						if j >= moves.size() or moves[j] == null:
							break
						var t: int = k + 1 - s
						var want: Vector2 = (FaceMotion.at("eat", t) - (FaceMotion.at("eat", t - 1) if t > 1 else Vector2.ZERO)) if t >= 1 else Vector2.ZERO
						sum += minf(1.0, (moves[j] - want).length())
						count += 1
					sum /= maxi(1, count)
					if sum < least:
						least = sum
						best = s
				var node: StageNode = one[2]
				var text := ""
				for j in range(one[1] + best - 2, one[1] + best + 2):
					if j < 2 or j >= frames.size():
						continue
					var line := []
					for spot: Vector2 in StageTypes.FruitPlant.SPOTS[node.kind]:
						var at: Vector2 = node.world * spot
						var ring := points_of(frames[j].bodies[0])
						var was := points_of(frames[j - 1].bodies[0])
						var spoke := INF
						var edge := INF
						for k in ring.size():
							spoke = minf(spoke, Geometry2D.get_closest_point_to_segment(at, middle(was), ring[k]).distance_to(at))
							edge = minf(edge, Geometry2D.get_closest_point_to_segment(at, ring[k], ring[(k + 1) % ring.size()]).distance_to(at))
						line.append("%.2f/%.2f%s" % [spoke, edge, "i" if Geometry2D.is_point_in_polygon(at, ring) else ""])
					text += "  f%d %s" % [j, " ".join(line.slice(0, 5))]
				print("D %s%d scale %.2f rot %.2f |%s" % [node.type, node.index, node.world.x.length(), node.world.get_rotation(), text])
				print("G %s f%d %s%d n%d  gulp %+d steps (misfit %.3f)" % [file.get_basename(), one[1], one[2].type, one[2].index, frames[one[1]].bodies[0].size, best, least])
	quit()
