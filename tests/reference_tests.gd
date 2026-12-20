extends SceneTree
## Checks ReferenceSim against the DERIVED figures in docs/PHYSICS_SPEC.md.
## Those came from a separate re-simulation, not from this code.

var failed := 0


func check(ok: bool, what: String, detail := "") -> void:
	print("%s  %s  %s" % ["PASS" if ok else "FAIL", what, detail])
	failed += int(not ok)


func near(value: float, want: float, tolerance: float) -> bool:
	return absf(value - want) <= absf(want) * tolerance


func flat() -> ReferenceSim:
	var sim := ReferenceSim.new()
	sim.idle_enabled = false
	sim.add_segment(Vector2(-9000, 0), Vector2(9000, 0), -10000.0)
	return sim


func run(sim: ReferenceSim, steps: int) -> void:
	for i in steps:
		sim.step(0.0)


func _initialize() -> void:
	for row: Array in [[1, 11.0, 8.1, 0.68], [5, 24.5, 17.8, 0.78], [10, 34.7, 25.2, 0.83], [20, 49.7, 36.1, 0.86]]:
		var sim := flat()
		var b := sim.spawn(Vector2(0, -30), row[0])
		run(sim, 600)
		var size := b.bounds.size
		check(near(size.x, row[1], 0.05) and near(size.y, row[2], 0.05), "rest shape, size %d" % row[0], "%.1f x %.1f, want %.1f x %.1f" % [size.x, size.y, row[1], row[2]])
		sim.tilt = deg_to_rad(30)
		run(sim, 100)
		var x := b.centroid.x
		run(sim, 50)
		var speed := (b.centroid.x - x) / 50.0
		check(near(speed, row[3], 0.12), "roll speed, size %d" % row[0], "%.2f, want %.2f" % [speed, row[3]])

	for row: Array in [[0.1, 14.0, 15], [1.0, 58.0, 29]]:
		for units: int in [1, 10]:
			var sim := flat()
			var b := sim.spawn(Vector2(0, -20), units)
			run(sim, 400)
			var y := b.centroid.y
			sim.jump((4.0 * row[0] * row[0] + 3.0) / 7.0)
			var best := 0.0
			var peak := 0
			for i in 60:
				sim.step(0.0)
				if y - b.centroid.y > best:
					best = y - b.centroid.y
					peak = i + 1
			check(near(best, row[1], 0.08) and absi(peak - row[2]) <= 3, "jump, charge %.1f, size %d" % [row[0], units], "rise %.1f in %d, want %.0f in %d" % [best, peak, row[1], row[2]])

	var input := ReferenceInput.new(BlobParams.new())
	for i in 30:
		input.update(0.0, false, true)
	check(is_equal_approx(rad_to_deg(input.tilt), 30.0), "30 ticks to full tilt")
	for i in 60:
		input.update(0.0, false, false)
	check(is_equal_approx(rad_to_deg(input.tilt), 30.0), "tilt holds for 60 ticks")
	var ticks := 0
	while input.tilt > 0.0 and ticks < 200:
		input.update(0.0, false, false)
		ticks += 1
	check(absi(ticks - 68) <= 2, "tilt return time", "%d ticks, want 68" % ticks)

	var sim := flat()
	sim.spawn(Vector2(0, -20), 6)
	run(sim, 200)
	sim.split_all()
	run(sim, 60)
	check(sim.blobs.size() == 6 and sim.total_units() == 6, "split", "%d blobs" % sim.blobs.size())
	run(sim, 200)
	sim.merging = true
	run(sim, 900)
	check(sim.blobs.size() == 1 and sim.total_units() == 6, "gather and merge", "%d blobs, %d units" % [sim.blobs.size(), sim.total_units()])

	var tried := 0
	var settled := [0, 0]
	var lost := [0, 0]
	for file in LevelData.list():
		var level := LevelData.read(file)
		if level == null or not level.has_start or level.segments.size() < 1200:
			continue
		tried += 1
		if tried > 49 or tried % 4:
			continue
		var reference := ReferenceSim.new()
		level.fill_reference(reference)
		var mine := BlobSim.new(BlobParams.new().scaled(ReferenceBlob.UNIT / 24.0))
		mine.terrain.cell = 8.0
		mine.terrain.margin = 5.0
		level.fill_index(mine.terrain)
		var sims := [reference, mine]
		for k in 2:
			var s: BlobSim = sims[k]
			var b := s.spawn(level.start, 1)
			for i in 600:
				s.step(1.0 / 60.0)
			settled[k] += int(b.velocity().length() < 5.0 and b.is_grounded())
			lost[k] += int(not level.bounds.has_point(b.centroid))
	if tried:
		print("INFO  12 real levels, 10 s at the start point: settled reference %d, ours %d; fell out reference %d, ours %d" % [settled[0], settled[1], lost[0], lost[1]])
	print("%d failed" % failed)
	quit(mini(failed, 1))
