extends "res://tests/compare_windows.gd"
## Follows a recording step by step and shows where a character acts differently in the two games:
## per stretch of frames, the mean difference of one step, and the state of the nearest character.
##   godot --headless --path . --script res://tests/compare_characters.gd -- <folder> <run> [more than=0.05]

func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var args := OS.get_cmdline_user_args()
	var least := float(args[2]) if args.size() > 2 else 0.05
	var level := LevelData.read(stages[args[1].get_slice("_", 0)] + ".json")
	var run: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join(args[1] + ".json")))
	var frames: Array = run.frames
	var lead := 0
	while frames[lead].bodies.is_empty() or frames[lead + 1].bodies.is_empty():
		lead += 1
	var sim := start_from(level, frames.slice(lead))
	var input := ReferenceInput.new(sim.params)
	for frame: Dictionary in frames.slice(0, lead + 1):
		input.update(0.0, frame.keys.contains("L"), frame.keys.contains("R"))
	sim.tilt = input.tilt
	sim._gravity = sim.up() * -ReferenceSim.GRAVITY
	sim.idle_enabled = false
	place_characters(sim, args[0], args[1])
	var near := nearest_character(sim)
	if near == null:             # A recording of something else, such as a scene.
		near = sim.objects.nodes[0]
	print("%s: %s at %s (%s) props %s" % [args[1], near.type, near.world.origin.snapped(Vector2(.1, .1)), near.get("at"), str(near.props).left(200)])
	var bad := 0
	for i in range(lead + 2, frames.size() - 1):      # The recorder cannot tell which buffer is current in the last frame.
		advance_with(sim, input, frames, i)
		if frames[i].bodies.is_empty() or frames[i - 1].bodies.is_empty():
			print("f%d no bodies in the recording" % i)
			continue
		var text := ""
		for body: Dictionary in frames[i].bodies:
			var p := points_of(body)
			var mine: ReferenceBlob = null
			for b in sim.blobs:
				if mine == null or b.centroid.distance_to(middle(p)) < mine.centroid.distance_to(middle(p)):
					mine = b
			var v := middle(p) - middle(points_of({points = body.prev}))
			if mine == null or mine.pos.size() != p.size():
				text += "  n%d at %s: none of ours" % [int(body.size), (middle(p) - near.world.origin).snapped(Vector2(.1, .1))]
				continue
			var worst := 0.0
			for q in p.size():
				worst = maxf(worst, p[q].distance_to(mine.pos[q]))
			var d := middle(p) - middle(mine.pos)
			if worst > least or mine.units != int(body.size):
				text += "  n%d/%d at %s v %s: off %s worst %.2f%s%s" % [int(body.size), mine.units, (middle(p) - near.world.origin).snapped(Vector2(.1, .1)),
						v.snapped(Vector2(.01, .01)), d.snapped(Vector2(.01, .01)), worst, " touching" if mine.contacts > 0 else "", " held" if mine.held_by else ""]
		if frames[i].bodies.size() != sim.blobs.size():
			text += "  bodies %d/%d" % [frames[i].bodies.size(), sim.blobs.size()]
		if text:
			bad += 1
			print("f%d %s [%s %s t%s]%s" % [i, frames[i].keys, near.type, near.get("state"), near.get("ticks"), text])
		resync(sim, frames[i - 1], frames[i])
	print("%d of %d steps differ by more than %.2f" % [bad, frames.size() - lead - 2, least])
	quit()
