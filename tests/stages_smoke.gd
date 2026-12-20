extends SceneTree
## Loads every main stage with all its objects, rolls right with some jumps for 20 s, and
## reports errors, timing and how far the blob got.
##   godot --headless --path . --script res://tests/stages_smoke.gd

const STAGES := {
	"1-1": "150765568", "1-2": "197165056", "1-3": "039944192", "1-4": "125698048", "1-5": "045219840", "1-6": "053805056", "1-7": "069337088", "1-8": "095092736",
	"2-1": "151781376", "2-2": "058490880", "2-3": "067862528", "2-4": "127008768", "2-5": "175046656", "2-6": "118652928", "2-7": "055541760", "2-8": "096665600",
	"3-1": "060489728", "3-2": "047710208", "3-3": "176521216", "3-4": "130088960", "3-5": "050593792", "3-6": "072384512", "3-7": "041385984", "3-8": "090570752",
	"4-1": "173703168", "4-2": "195690496", "4-3": "121077760", "4-4": "070680576", "4-5": "127991808", "4-6": "052363264", "4-7": "062488576", "4-8": "093159424",
	"5-1": "153944064", "5-2": "194281472", "5-3": "042729472", "5-4": "131104768", "5-5": "117112832", "5-6": "046202880", "5-7": "066191360", "5-8": "200212480"}


func _initialize() -> void:
	var worst := 0.0
	for stage: String in STAGES:
		var t0 := Time.get_ticks_msec()
		var level := LevelData.read(STAGES[stage] + ".json")
		var sim := ReferenceSim.new(BlobParams.new())
		level.fill_reference(sim)
		var objects := StageObjects.new(level, sim)
		var counts := {"coins": 0, "fruit": 0}
		objects.coin_taken.connect(func(v: int) -> void: counts.coins += v)
		objects.fruit_taken.connect(func() -> void: counts.fruit += 1)
		sim.spawn(level.start, 1)
		var loaded := Time.get_ticks_msec() - t0
		var input := ReferenceInput.new(sim.params)
		var peak := 0
		var sum := 0
		var far := 0.0
		for i in 1200:
			var jump := i % 90 > 78
			var strength := input.update(0.0, jump, i > 60)
			sim.tilt = input.tilt
			if strength >= 0.0:
				sim.jump(strength)
			var t1 := Time.get_ticks_usec()
			preload("res://tests/compare_emu.gd").look(sim)      # Objects off screen rest, as in the game.
			sim.step(0.0)
			var took := Time.get_ticks_usec() - t1
			sum += took
			peak = maxi(peak, took)
			var lead := sim.largest()
			if lead:
				far = maxf(far, lead.centroid.distance_to(level.start))
		worst = maxf(worst, sum / 1200000.0)
		print("%s  load %4d ms  step %.2f ms mean %.1f peak  objects %4d surfaces %3d  went %5.0f u  coins %3d fruit %d  units %d%s" % [stage, loaded, sum / 1200000.0, peak / 1000.0,
			objects.updated.size(), objects.surfaces.size(), far, counts.coins, counts.fruit, sim.total_units(), "  LOST" if sim.blobs.is_empty() else ""])
	print("slowest mean step %.2f ms" % worst)
	quit()
