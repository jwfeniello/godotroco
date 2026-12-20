extends SceneTree
## Ropes, sticky surfaces and water against the DERIVED figures in docs/OBJECTS_SPEC.md 13.3 to 13.5.

var failed := 0


func check(ok: bool, what: String, detail: String) -> void:
	print("%s  %s  %s" % ["PASS" if ok else "FAIL", what, detail])
	failed += int(not ok)


func near(value: float, want: float, part: float) -> bool:
	return absf(value - want) <= absf(want) * part


## A stage that holds one object and, optionally, some ground.
func stage_with(type: String, props: Dictionary) -> StageObjects:
	var level := LevelData.new()
	level.bounds = Rect2(-9000, -9000, 18000, 18000)
	level.objects = [{"id": "1", "name": type, "path": "|%s_1" % type, "parent": -1, "pos": [0.0, 0.0], "rot": 0.0, "scale": [1.0, 1.0], "props": props, "in": {}, "out": {}}]
	var sim := ReferenceSim.new()
	sim.idle_enabled = false
	return StageObjects.new(level, sim)


func _initialize() -> void:
	# The times in OBJECTS_SPEC were calculated without the two-buffer rule. These follow from it; for sizes 1 and 2 the
	# rule was checked step by step against the running game.
	for row: Array in [[1, 69, 101.0, 54], [2, 103, 103.0, 64], [5, 107, 109.0, 73], [10, 109, 115.0, 81], [20, 61, 129.0, 115]]:
		var stage := stage_with("rope", {})
		var sim := stage.sim
		var rope := stage.ropes[0]
		var radius := ReferenceBlob.UNIT * sqrt(float(row[0]))
		var b: ReferenceBlob = sim.spawn(Vector2(0, 20 + radius), row[0])
		var slide := -1
		for i in 900:
			sim.step(0.0)
			if slide < 0 and rope.segment >= 5: slide = i
		check(b.rope == rope, "rope is grabbed, size %d" % row[0], "")
		check(absi(slide - row[1]) <= 8, "   slide time", "%d steps, want %d" % [slide, row[1]])
		check(near(b.centroid.y, row[2], 0.05), "   rest depth", "%.0f u, want %.0f" % [b.centroid.y, row[2]])
		sim.tilt = deg_to_rad(20)
		for i in 400: sim.step(0.0)
		sim.tilt = 0.0
		var turns := []
		var last := b.centroid.x
		var way := 0.0
		for i in 500:
			sim.step(0.0)
			var now := signf(b.centroid.x - last)
			# Ignore small wobbles near a turning point.
			if way != 0.0 and now != 0.0 and now != way and (turns.is_empty() or i - turns[-1] > 30): turns.append(i)
			if now != 0.0: way = now
			last = b.centroid.x
		if turns.size() > 2: check(near(turns[2] - turns[1], row[3], 0.15), "   half a swing", "%d steps, want %d" % [turns[2] - turns[1], row[3]])
		sim.jump(1.0)
		sim.step(0.0)
		check(b.rope == null, "   jumping lets go", "")

	for row: Array in [[1, 0.84, 0.88], [2, 1.26, 1.43], [5, 1.05, 1.25], [10, 0.99, 1.20], [14, 1.28, 1.36], [20, 1.39, 1.42]]:
		for wall: bool in [false, true]:
			var sim := ReferenceSim.new()
			sim.idle_enabled = false
			var r := ReferenceBlob.UNIT * sqrt(float(row[0]))
			# Many short pieces, as in real stages. Solid is to the right of travel.
			for i in range(-200, 200):
				if wall: sim.add_segment(Vector2(0, i * 8 + 8), Vector2(0, i * 8), -10000.0, 1)
				else: sim.add_segment(Vector2(i * 8 + 8, 0), Vector2(i * 8, 0), -10000.0, 1)
			var b: ReferenceBlob = sim.spawn(Vector2(r * 0.9, -900) if wall else Vector2(0, r * 0.9), row[0], Vector2(-120, 0) if wall else Vector2(0, -120))
			b.cling_wait = 50
			for i in 90: sim.step(0.0)
			var hangs := b.clinging and absf(b.centroid.y) < r * 2.0
			if not wall:
				var x0 := b.centroid.x
				for i in 60: sim.step(0.0)
				check(hangs and absf(b.centroid.x - x0) < 1.0, "hangs still under a ceiling, size %d" % row[0], "")
				sim.tilt = deg_to_rad(30)
				for i in 80: sim.step(0.0)
			var from := b.centroid
			for i in 200: sim.step(0.0)
			var speed := from.distance_to(b.centroid) / 200.0
			check(near(speed, row[2] if wall else row[1], 0.15), "   crawls %s" % ("down a wall" if wall else "under a ceiling"), "%.2f u/step, want %.2f" % [speed, row[2] if wall else row[1]])

	var stage := stage_with("water", {"offset_x": 0.0, "offset_y": 0.0, "wave_high": 0.0, "buoyance": 4.0, "resistance": 0.9, "jump_out_power": 3.8})
	stage.nodes[0].scale = Vector2(4, 4)
	for units: int in [1, 8]:
		stage.sim.blobs.clear()
		var b := stage.sim.spawn(Vector2(0, -60), units)
		for i in 900: stage.sim.step(0.0)
		check(absf(b.centroid.y) < 3.0 and b.mode == ReferenceBlob.Mode.SWIM, "floats with its centre on the surface, size %d" % units, "%.1f u from it" % b.centroid.y)
	print("%d failed" % failed)
	quit(mini(failed, 1))
