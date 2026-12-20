extends SceneTree
## Loads the real state of every recorded frame, advances one step, and compares each point
## with the next recorded frame. Finds the exact frame and point where a rule is wrong.
##   godot --headless --path . --script res://tests/onestep.gd -- <level> <run.json>...

const C := preload("res://tests/compare_emu.gd")


static func ring(list: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, list.size(), 2):
		out.append(Vector2(list[i], list[i + 1]))
	return out


## The centre just before contacts in the step that led to this frame.
static func core_before(sim: ReferenceSim, earlier: Array, body: Dictionary, gravity: Vector2) -> Vector2:
	for old: Dictionary in earlier:
		if old.slot == body.slot and old.size == body.size:
			var b := ReferenceBlob.new(sim.params, int(old.size))
			b.pos = ring(old.points)
			b.prev = ring(old.prev)
			b.sync()
			b.core = b.centroid
			b.age = 1000
			sim.objects.stiffen(b)
			b.advance(gravity)
			return C.middle(b.pos)
	return C.middle(ring(body.last))


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var level := LevelData.read(args[0] + ".json")
	var from := int(OS.get_environment("FROM")) if OS.has_environment("FROM") else -1
	for file in args.slice(1):
		var run: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
		var frames: Array = run.frames
		var sim := ReferenceSim.new(BlobParams.new())
		level.fill_reference(sim)
		StageObjects.new(level, sim)
		sim.objects.coins.clear()
		for node in sim.objects.nodes:          # Off once the intro is over, as in the recordings.
			if node is StageCharacters.HopZone:
				node.active = false
		var input := ReferenceInput.new(sim.params)
		var bad := []
		var total := 0
		var alive := {}
		sim.idle_enabled = false
		for i in range(1, frames.size() - 1):
			var keys: String = frames[i].keys
			var strength := input.update(0.0, keys.contains("L"), keys.contains("R"))
			sim.blobs.clear()
			var slots := []
			for body: Dictionary in frames[i].bodies:
				alive[body.slot] = alive[body.slot] + 1 if alive.has(body.slot) else (1000 if i == 1 else 1)
				var b: ReferenceBlob = sim.spawn(Vector2.ZERO, int(body.size))
				b.pos = ring(body.points)
				b.prev = ring(body.prev)
				b.sync()
				b.core = core_before(sim, frames[i - 1].bodies, body, sim.gravity_now())
				b.age = alive[body.slot] + 1
				b.contacts = 2
				b.contact_sum = Vector2(0, -1)
				sim.objects.stiffen(b)
				slots.append(body)
			if strength >= 0.0:
				sim.jump(strength)
			sim.tilt = input.tilt
			sim.step(0.0)
			if frames[i].bodies.size() != frames[i + 1].bodies.size():
				continue
			for k in slots.size():
				if k >= sim.blobs.size():
					break
				for body: Dictionary in frames[i + 1].bodies:
					if body.slot != slots[k].slot or body.size != slots[k].size:
						continue
					var want := ring(body.points)
					var worst := 0.0
					var line := ""
					for j in want.size():
						var e := sim.blobs[k].pos[j] - want[j]
						worst = maxf(worst, e.length())
						line += " (%.2f,%.2f)" % [e.x, e.y]
					total += 1
					if worst > 0.02:
						bad.append(i)
					if from >= 0 and i >= from and i < from + 12:
						print("   step %d->%d slot %d size %d  worst %.3f %s" % [i, i + 1, body.slot, body.size, worst, line if worst > 0.02 else ""])
		print("%-14s %d of %d steps reproduced to 0.02 u; first misses: %s" % [file.get_file().get_basename(), total - bad.size(), total, bad.slice(0, 12)])
	quit()
