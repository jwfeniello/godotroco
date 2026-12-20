extends SceneTree
## Puts a blob into every stage's goal area and checks that the stage is won.
##   godot --headless --path . --script res://tests/goal_test.gd

func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var failed := []
	var none := []
	for stage: String in stages:
		var level := LevelData.read(stages[stage] + ".json")
		var goals := 0
		var won := 0
		for at in 6:
			var sim := ReferenceSim.new(BlobParams.new())
			level.fill_reference(sim)
			var objects := StageObjects.new(level, sim)
			var found := objects.nodes.filter(func(n: StageNode) -> bool: return n is StageTypes.Goal)
			if at >= found.size(): break
			goals += 1
			var box: Rect2 = found[at].box("event_box")
			var state := {"won": false}
			objects.goal_reached.connect(func(_u: int) -> void: state.won = true)
			sim.spawn(Vector2(box.get_center().x, box.end.y - 12.0), 2)
			for i in 640: sim.step(0.0)
			won += int(state.won)
			if not state.won: print("  %s goal %d at %s active %s: not won; blobs %s" % [stage, at, box, found[at].active, sim.blobs.map(func(b: SoftBlob) -> Vector2: return b.centroid.round())])
		if goals == 0: none.append(stage)
		elif won == 0: failed.append(stage)
	print("no goal object: ", none, "   never won: ", failed)
	quit(mini(failed.size(), 1))
