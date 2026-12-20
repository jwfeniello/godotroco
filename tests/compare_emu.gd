extends SceneTree
## Replays recordings made by tools/emu/record.mjs through ReferenceSim, from the same
## starting shapes, terrain and input, and reports how far it drifts from the real game.
##   godot --headless --path . --script res://tests/compare_emu.gd -- <level> <run.json>...
## Set TRACE=<frame> to print every third frame from there on.
## Hop heights are random in the original. HOPS=0.46,0.55 gives our hops those heights, in order.

class FixedHops extends ReferenceSim:
	var heights := PackedFloat64Array()
	var dice := {}                 ## What -> the number to use.
	var rolled := {}               ## What was rolled without knowing the real number, in this step.

	func step(dt: float) -> void:
		rolled.clear()
		super(dt)

	func roll(what: String, low: float, high: float) -> float:
		if dice.has(what):
			return dice[what]
		if what != "hop" or heights.is_empty():
			rolled[what] = true
			return super(what, low, high)
		var h := heights[0]
		heights.remove_at(0)
		return h


static var TILT_DELAY := int(OS.get_environment("TILT")) if OS.has_environment("TILT") else 0
const LATENCY := 1   ## Frames from a button change to its effect, measured.


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var level := LevelData.read(args[0] + ".json")
	for file in args.slice(1):
		compare(level, file)
	quit()


static func points_of(body: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, body.points.size(), 2):
		out.append(Vector2(body.points[i], body.points[i + 1]))
	return out


static func middle(points: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for q in points:
		sum += q
	return sum / points.size()


## A simulation holding the same bodies, in the same shape and motion, as the recording.
## `found`: a hidden Mui Mui whose area the blob starts in was found before the recording.
static func start_from(level: LevelData, frames: Array, found := false) -> ReferenceSim:
	var sim := FixedHops.new(BlobParams.new())
	if OS.has_environment("HOPS"):
		sim.heights = OS.get_environment("HOPS").split_floats(",")
	level.fill_reference(sim)
	StageObjects.new(level, sim)
	take_bodies(sim, frames[0], frames[1])
	sim.objects.meal_phase = int(OS.get_environment("MEAL")) if OS.has_environment("MEAL") else 0
	sim.idle_enabled = false      # Idling is random, and so is where the flying biters roam.
	for node in sim.objects.nodes:
		if node is StageEnemies.Biter:
			sim.objects.updated.erase(node)
		# The recordings start after the intro, and with the hidden Mui Mui nearby already found.
		if node.type == "frontanim" and not sim.objects.finished:
			node.fire("out_start")
		# A blob that was put there (PLACED) sets the scene off itself: nobody had found it before.
		var there := node.type == "mui_area" and not OS.has_environment("PLACED") and sim.blobs.any(func(b: ReferenceBlob) -> bool:
			return node.box("stay_box").has_point(b.core) if found else node.world.origin.distance_to(b.core) < 30.0)
		if node.type == "tutorialmuimui" or there:
			sim.objects.updated.erase(node)
			sim.objects.affecting.erase(node)
		if there:                  # Nor may it be found again.
			for other in sim.objects.nodes:
				if other is StageTypes.AreaTrigger and other.world.origin.distance_to(node.world.origin) < 40.0:
					sim.objects.updated.erase(other)
	for node in sim.objects.nodes:
		if node is StageCharacters.HopZone and OS.has_environment("ZONES"):
			node.active = true         # For recordings of openings: switched on before they began.
			for input: String in node.inputs:
				sim.objects.state[node.inputs[input]] = 0
		elif node is StageCharacters.HopZone:
			node.update()              # It was switched off above.
	# WARM=<steps>: the objects run first while the blobs are pinned, as in recordings made with `at`.
	var pinned := sim.blobs.map(func(b: ReferenceBlob) -> Array: return [b.pos.duplicate(), b.prev.duplicate(), b.core])
	# The blob had stood there before the recording began, so what is springy is dented. It has no clock, unlike
	# platforms, whose state is not known: those stay as they are at load. 200 steps: it has come to rest by then.
	var stands := sim.blobs.all(func(b: ReferenceBlob) -> bool: return (b.velocity() / 60.0).length() < 0.15)
	if not OS.has_environment("WARM") and stands and not OS.has_environment("HANGS"):
		var everything := sim.objects.updated
		var clock := sim.objects.ticks
		sim.objects.updated = everything.filter(func(node: StageNode) -> bool: return node is StagePlatforms.Elastic)
		for i in 200:
			look(sim)
			sim.step(0.0)
			_put_back(sim, pinned)
		sim.objects.updated = everything
		sim.objects.ticks = clock
	for i in int(OS.get_environment("WARM")):
		look(sim)
		sim.step(0.0)
		_put_back(sim, pinned)
	return sim


static func _put_back(sim: ReferenceSim, pinned: Array) -> void:
	for k in mini(pinned.size(), sim.blobs.size()):
		var b: ReferenceBlob = sim.blobs[k]
		b.pos = pinned[k][0].duplicate()
		b.prev = pinned[k][1].duplicate()
		b.core = pinned[k][2]
		b.sync()


## Objects rest while off screen, so the tests need a camera: about what the game shows around a blob.
static func look(sim: ReferenceSim) -> void:
	var middle_of := Vector2.ZERO
	for b in sim.blobs:
		middle_of += b.centroid / sim.blobs.size()
	if sim.blobs:
		sim.objects.view = screen_around(sim, middle_of)


## The upright rectangle around the screen, which rolls with the world (OBJECTS_SPEC 1.7).
static func screen_around(sim: ReferenceSim, at: Vector2) -> Rect2:
	var roll := sim.tilt + sim.world_turn
	var half := Vector2(120.0 * absf(cos(roll)) + 68.0 * absf(sin(roll)), 120.0 * absf(sin(roll)) + 68.0 * absf(cos(roll)))
	return Rect2(at - half, half * 2.0)


## Replaces the simulation's bodies by the recorded ones of `now`; `before` is the frame before it.
static func take_bodies(sim: ReferenceSim, before: Dictionary, now: Dictionary) -> void:
	for body: Dictionary in now.bodies:
		var b: ReferenceBlob = sim.spawn(Vector2.ZERO, int(body.size))
		b.pos = points_of(body)
		b.prev = points_of({"points": body.prev})
		b.contacts = 2
		b.contact_sum = Vector2(0, -1)
		b.age = 1000
		b.slot = int(body.slot)
		b.turns_to_origin = false
		for slot in b.slot + 1:              # Lower slots must have been used before.
			sim._slot_kinds[slot] = false
		b.sync()
		for old: Dictionary in before.bodies:
			if old.slot == body.slot:
				var past := ReferenceBlob.new(sim.params, int(old.size))
				past.pos = points_of(old)
				past.prev = points_of({"points": old.prev})
				past.age = 1000
				past.core = middle(past.pos)
				sim.objects.stiffen(past)
				past.advance(sim.gravity_now())
				b.cling_wait = 99         # It is not new in the real game.
				b.core = middle(past.pos)
		sim.objects.stiffen(b)


static func sizes(list: Array) -> Array:
	var out := list.map(func(v: Variant) -> int: return int(v))
	out.sort()
	return out


## Returns rms, worst and the first frame more than 1 u off (-1: none).
func compare(level: LevelData, file: String, label := "") -> Dictionary:
	# "run.json@120" starts from frame 120, to skip a state that cannot be reproduced.
	var skip := int(file.get_slice("@", 1)) if file.contains("@") else 0
	var run: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file.get_slice("@", 0)))
	var earlier: Array = run.frames.slice(0, skip)
	var frames: Array = run.frames.slice(skip)
	var sim := start_from(level, frames, true)
	var input := ReferenceInput.new(sim.params)
	var trace := int(OS.get_environment("TRACE")) if OS.has_environment("TRACE") else -1
	var tilts := PackedFloat32Array()
	for frame: Dictionary in earlier + frames.slice(0, 1):
		input.update(0.0, frame.keys.contains("L"), frame.keys.contains("R"))
	for frame: Dictionary in earlier.slice(-20):     # How long the button has been held.
		sim.split_button(frame.keys.contains("O"))
	sim.tilt = input.tilt
	sim._gravity = sim.up() * -ReferenceSim.GRAVITY
	sim.idle_enabled = false     # Idling is random, so it cannot match.
	var sum := 0.0
	var worst := 0.0
	var first_off := -1
	var first_size := -1
	for i in range(2, frames.size()):
		var keys: String = frames[maxi(0, i - LATENCY)].keys
		var strength := input.update(0.0, keys.contains("L"), keys.contains("R"))
		tilts.append(input.tilt)
		sim.tilt = tilts[maxi(0, tilts.size() - 1 - TILT_DELAY)]
		if strength >= 0.0:
			sim.jump(strength)
		sim.split_button(keys.contains("O"))
		look(sim)
		sim.step(0.0)
		var real: Array = frames[i].bodies
		if real.size() != sim.blobs.size() and first_size < 0:
			first_size = i
		# Each real body against the nearest of ours.
		var error := 0.0
		for body: Dictionary in real:
			var at := middle(points_of(body))
			var best := INF
			for b in sim.blobs:
				best = minf(best, at.distance_to(b.centroid))
			error += best / real.size()
		sum += error * error
		worst = maxf(worst, error)
		if error > 1.0 and first_off < 0:
			first_off = i
		if trace >= 0 and i >= trace and (i - trace) % 3 == 0:
			print("    %3d %-3s real %s   ours %s   off %.2f" % [i, frames[i].keys,
				real.map(func(v: Dictionary) -> Vector2: return middle(points_of(v)).snapped(Vector2(0.01, 0.01))),
				sim.blobs.map(func(v: SoftBlob) -> Vector2: return v.centroid.snapped(Vector2(0.01, 0.01))), error])
	var errors := {rms = sqrt(sum / (frames.size() - 2)), worst = worst, first_off = first_off, first_size = first_size, frames = frames.size()}
	print("%-18s %-34s rms %6.2f  worst %6.2f  within 1 u %s%s" % [label if label else file.get_file().get_basename(), run.script, sqrt(sum / (frames.size() - 2)), worst,
		"throughout" if first_off < 0 else "until frame %d" % first_off,
		"" if first_size < 0 else "  (body count differs from frame %d)" % first_size])
	return errors
