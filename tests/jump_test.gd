extends "res://tests/compare_windows.gd"
## Every release of both buttons in a folder of recordings: did the real blob jump, did ours, and what did ours
## touch in the steps before?
##   godot --headless --path . --script res://tests/jump_test.gd -- <folder>...

func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var same := 0
	var all := 0
	for folder in OS.get_cmdline_user_args():
		for file in DirAccess.get_files_at(folder):
			if not file.ends_with(".json") or file == "known.json":
				continue
			var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(file))).frames
			var level := LevelData.read(stages[file.get_basename().get_slice("_", 0)] + ".json")
			var sim := start_from(level, frames)
			var input := ReferenceInput.new(sim.params)
			for frame: Dictionary in frames.slice(0, 1):
				input.update(0.0, frame.keys.contains("L"), frame.keys.contains("R"))
			sim.tilt = input.tilt
			sim._gravity = sim.up() * -ReferenceSim.GRAVITY
			place_characters(sim, folder, file.get_basename())
			var past := []
			var last_touch := 0
			var last_sum := Vector2.ZERO
			var kicks := []                  # Steps in which the real blob got a push ours did not.
			for i in range(2, frames.size() - 1):
				if frames[i].bodies.is_empty() or sim.blobs.is_empty():
					break
				var mine: ReferenceBlob = sim.blobs[0]
				past.append("%d/%s%s" % [mine.contacts, str(mine.contact_sum.snapped(Vector2(.01, .01))), "b%d" % mine.bounce_count if mine.bounce_count else ""])
				var before_contacts := mine.contacts
				if mine.contacts > 0:
					last_touch = i
					last_sum = mine.contact_sum
				advance_with(sim, input, frames, i)
				if sim.blobs.is_empty():
					break
				mine = sim.blobs[0]
				if frames[i - 1].keys.contains("LR") == false and i >= 2 and frames[i - 2].keys.contains("LR"):
					var real := points_of(frames[i].bodies[0])
					var v := middle(real) - middle(points_of({points = frames[i].bodies[0].prev}))
					var u := middle(mine.pos) - middle(mine.prev)
					var was := middle(points_of(frames[i - 1].bodies[0])) - middle(points_of({points = frames[i - 1].bodies[0].prev}))
					var jumped_real := (v - was).dot(sim.up()) > 0.9
					var jumped_ours := (u - was).dot(sim.up()) > 0.9
					all += 1
					if OS.has_environment("AIR") and before_contacts == 0:
						print("A %s f%d n%d %s  last touch %d steps ago %s  v before %s real %s  kicks %s" % [file.get_basename(), i, mine.units, "JUMPS" if jumped_real else "no", i - last_touch, last_sum.snapped(Vector2(.01, .01)),
								was.snapped(Vector2(.01, .01)), v.snapped(Vector2(.01, .01)), kicks])
					same += int(jumped_real == jumped_ours)
					if jumped_real != jumped_ours:
						print("J %s f%d n%d  real %s  ours %s   v before %s real %s ours %s   contacts %s" % [file.get_basename(), i, mine.units, "jumps" if jumped_real else "-", "jumps" if jumped_ours else "-",
								was.snapped(Vector2(.01, .01)), v.snapped(Vector2(.01, .01)), u.snapped(Vector2(.01, .01)), past.slice(-6)])
				var gap := middle(points_of(frames[i].bodies[0])) - middle(mine.pos)
				if gap.dot(sim.up()) > 0.9:
					kicks.append("%d:%s" % [i, gap.snapped(Vector2(.1, .1))])
				resync(sim, frames[i - 1], frames[i])
	print("%d of %d releases have the same outcome" % [same, all])
	quit()
