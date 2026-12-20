extends SceneTree
## godot --headless --path . --script res://tests/run_tests.gd

const DT := 1.0 / 60.0
var failed := 0


func check(ok: bool, what: String, detail := "") -> void:
	print("%s  %s  %s" % ["PASS" if ok else "FAIL", what, detail])
	failed += int(not ok)


func flat_sim() -> BlobSim:
	var sim := BlobSim.new()
	sim.terrain.add_loop([Vector2(-3000, 0), Vector2(3000, 0), Vector2(3000, 400), Vector2(-3000, 400)])
	return sim


func run(sim: BlobSim, seconds: float) -> void:
	for i in roundi(seconds / DT):
		sim.step(DT)


func area_error(b: SoftBlob) -> float:
	return absf(b.area() / b.rest_area - 1.0)


func sum_momentum(sim: BlobSim) -> Vector2:
	var m := Vector2.ZERO
	for b in sim.blobs:
		m += b.momentum()
	return m


func _initialize() -> void:
	for units: int in [1, 6, 20]:
		var sim := flat_sim()
		var b := sim.spawn(Vector2(0, -200), units)
		run(sim, 5.0)
		check(b.velocity().length() < 4.0 and b.is_grounded(), "rests on ground, units=%d" % units, "speed %.3f" % b.velocity().length())
		check(area_error(b) < 0.06, "keeps area, units=%d" % units, "error %.1f%%" % (area_error(b) * 100))
		check(b.bounds.end.y < 1.0, "does not sink, units=%d" % units, "bottom %.3f" % b.bounds.end.y)

	for dir: float in [-1.0, 1.0]:
		var sim := flat_sim()
		var b := sim.spawn(Vector2(0, -45), 3)
		sim.tilt = dir * deg_to_rad(25)
		var turned := 0.0
		for i in 120:
			var last := b.angle
			sim.step(DT)
			turned += angle_difference(last, b.angle)
		var rolled := turned * b.rest_radius
		check(b.centroid.x * dir > 200.0 and absf(rolled / b.centroid.x - 1.0) < 0.1, "tilt %+d rolls without slipping" % int(dir), "moved %.0f px, rolled %.0f px" % [b.centroid.x, rolled])

	var heights := {}
	for units: int in [1, 12]:
		for strength: float in [0.0, 1.0]:
			var sim := flat_sim()
			var b := sim.spawn(Vector2(0, -80), units)
			run(sim, 2.0)
			var floor_y := b.centroid.y
			var top := floor_y
			check(sim.jump(strength) == 1, "grounded blob jumps")
			check(sim.jump(strength) == 0, "cannot jump again in the air")
			for i in 80:
				sim.step(DT)
				top = minf(top, b.centroid.y)
			heights[[units, strength]] = floor_y - top
	check(heights[[1, 1.0]] > heights[[1, 0.0]] * 2.0, "charge raises jump", str(heights))
	check(absf(heights[[12, 1.0]] / heights[[1, 1.0]] - 1.0) < 0.2, "jump height does not depend on size")

	var space := BlobSim.new()
	space.params.gravity = 0.0
	space.params.damping = 0.0
	space.spawn(Vector2.ZERO, 9, Vector2(70, -30))
	run(space, 0.2)
	var before := sum_momentum(space)
	space.split_all()
	check(space.blobs.size() == 9 and space.total_units() == 9, "split makes unit blobs")
	check(sum_momentum(space).distance_to(before) < 0.5, "split keeps momentum", "%s -> %s" % [before, sum_momentum(space)])
	run(space, 0.3)
	check(sum_momentum(space).distance_to(before) < 5.0, "contacts keep momentum", str(sum_momentum(space)))
	run(space, 1.5)
	var worst := 0.0
	for b in space.blobs:
		worst = maxf(worst, area_error(b))
	check(worst < 0.03, "children regain full area", "worst %.1f%%" % (worst * 100))

	var sim := flat_sim()
	sim.spawn(Vector2(0, -70), 8)
	run(sim, 1.0)
	sim.split_all()
	run(sim, 1.5)
	sim.merging = true
	run(sim, 6.0)
	check(sim.blobs.size() == 1 and sim.total_units() == 8, "holding merge fuses everything", "blobs %d units %d" % [sim.blobs.size(), sim.total_units()])
	run(sim, 1.0)
	check(area_error(sim.blobs[0]) < 0.06, "merged area is the sum", "error %.1f%%" % (area_error(sim.blobs[0]) * 100))

	# Fast impacts on a thin slab and a sharp peak.
	var slab := BlobSim.new()
	slab.terrain.add_loop([Vector2(-900, 0), Vector2(-60, 0), Vector2(0, -90), Vector2(60, 0), Vector2(900, 0), Vector2(900, 60), Vector2(-900, 60)])
	for i in 12:
		slab.spawn(Vector2(-500 + i * 90, -300), 1 + i % 3, Vector2(0, 1100))
	run(slab, 2.0)
	var lost := 0
	for b in slab.blobs:
		lost += int(b.centroid.y > 0.0 or not b.centroid.is_finite())
	check(lost == 0, "nothing tunnels at maximum speed", "%d lost" % lost)

	var input := TiltInput.new(BlobParams.new())
	for i in 60:
		input.update(DT, false, true)
	check(is_equal_approx(input.tilt, deg_to_rad(input.params.max_tilt_degrees)), "right button reaches maximum tilt")
	var fired := 0
	for i in 20:
		fired += int(input.update(DT, true, true) >= 0.0)
	check(fired == 0, "jump waits for release")
	check(input.update(DT, true, false) > 0.5, "releasing one button jumps")
	check(input.update(DT, true, false) < 0.0, "one jump per press")
	for i in 60:
		input.update(DT, true, false)
	check(input.tilt < 0.0, "a button held through a jump tilts again")

	var stems := StemSynth.make_all()
	var same := true
	for s: AudioStreamWAV in stems:
		same = same and s.loop_end == stems[0].loop_end
	check(stems.size() == 5 and same, "stems have identical length", "%.2f s" % stems[0].get_length())

	for count: int in [1, 20]:
		var load_sim := flat_sim()
		for i in count:
			@warning_ignore("integer_division")
			load_sim.spawn(Vector2((i % 7) * 50, -40 - (i / 7) * 60), 20 / count)
		run(load_sim, 1.0)
		var peak := 0
		var t0 := Time.get_ticks_usec()
		for i in 120:
			var t1 := Time.get_ticks_usec()
			load_sim.step(DT)
			peak = maxi(peak, Time.get_ticks_usec() - t1)
		print("TIME  %d blob(s), 20 units: %.2f ms mean, %.2f ms peak per 16.67 ms tick" % [count, (Time.get_ticks_usec() - t0) / 120000.0, peak / 1000.0])
	print("%d failed" % failed)
	quit(mini(failed, 1))
