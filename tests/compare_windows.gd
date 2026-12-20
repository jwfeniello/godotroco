extends "res://tests/compare_emu.gd"
## Like compare_stages, but the blobs are put back onto the recorded ones every WINDOW frames, while
## objects and counters run on. Long runs mostly show how small differences grow; this shows where
## a rule is wrong. Prints each stage and its bad windows.
##   godot --headless --path . --script res://tests/compare_windows.gd -- <folder> [from=14] [only]

const WINDOW := 30
var _later := {}
const GOOD := 0.25             ## Units, at the worst frame of a window.

func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var args := OS.get_cmdline_user_args()
	var from := int(args[1]) if args.size() > 1 else 14
	var all: Array[float] = []
	var idle := 0
	var bitten := 0
	for file in DirAccess.get_files_at(args[0]):
		if not file.ends_with(".json") or file == "known.json" or (args.size() > 2 and not file.contains(args[2])):
			continue
		var level := LevelData.read(stages[file.get_basename().get_slice("_", 0)] + ".json")
		var run: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0].path_join(file)))
		var worsts := windows(level, run.frames, from, args[0], file.get_basename())
		var bad := []
		var good := 0
		var idling := idle_frames(run.frames)
		for at: int in worsts:
			# The real blob starts its random idling after a second of rest; nothing can match that.
			if at + WINDOW > idling.get(at, 99999):
				idle += 1
				continue
			if near_biter(level, run.frames, at):
				bitten += 1
				continue
			all.append(worsts[at])
			if worsts[at] <= GOOD:
				good += 1
			else:
				bad.append("%d:%.2f" % [at, worsts[at]])
		print("%-12s %2d of %2d windows good   bad: %s" % [file.get_basename(), good, good + bad.size(), " ".join(bad)])
	all.sort()
	var fine := all.filter(func(e: float) -> bool: return e <= GOOD).size()
	if all:
		print("%d of %d windows within %.2f u; median of the worst errors %.3f u, 90%% below %.2f u" % [
			fine, all.size(), GOOD, all[all.size() / 2], all[int(all.size() * 0.9)]])
	print("%d more windows left out: the real blob had rested for a second and may be idling" % idle)
	print("%d more windows left out: within reach of a flying biter, which roams at random" % bitten)
	quit()


static func near_biter(level: LevelData, frames: Array, at: int) -> bool:
	for o: Dictionary in level.objects:
		if o.name != "mojya" or o.pos == null or o.parent > 0:
			continue
		var r: Array = o.props.get("chase_box", [0, 0, 0, 0])
		var reach := Rect2(o.pos[0] + r[0], o.pos[1] + r[1], r[2] - r[0], r[3] - r[1]).grow(30.0)
		for i in range(at, mini(at + WINDOW, frames.size()), 5):
			for body: Dictionary in frames[i].bodies:
				if reach.has_point(middle(points_of(body))):
					return true
	return false


## Window start -> first frame from there on at which some real body may be idling: it has lain still
## for 61 steps (PHYSICS_SPEC 4.7), and no jump has woken it since.
static func idle_frames(frames: Array) -> Dictionary:
	var still := {}
	var from := []                 # Per frame: may any body be idling?
	var before := {}
	var held := false
	for frame: Dictionary in frames:
		var both: bool = frame.keys.contains("LR")
		var jumped := held and not both
		held = both
		var any := false
		for body: Dictionary in frame.bodies:
			var at := middle(points_of(body))
			var last: Variant = before.get(body.slot)
			if jumped:
				still[body.slot] = 0
			elif last != null and at.distance_to(last) < 0.1:
				still[body.slot] = still.get(body.slot, 0) + 1
			elif still.get(body.slot, 0) < 60 or (last != null and at.distance_to(last) > 1.5):
				still[body.slot] = 0
			before[body.slot] = at
			any = any or still.get(body.slot, 0) >= 60
		from.append(any)
	var out := {}
	var next := 99999
	for i in range(frames.size() - 1, -1, -1):
		if from[i]:
			next = i
		out[i] = next
	return out


## Window start -> largest distance between a real body and ours in it.
func windows(level: LevelData, frames: Array, from: int, folder := "", run := "") -> Dictionary:
	var out := {}
	while from + 3 < frames.size() and (frames[from].bodies.is_empty() or frames[from + 1].bodies.is_empty()):
		from += 1                  # The recorder missed a body here.
	# Up to `from` our blob follows the real one step by step, so that objects feel the same pushes.
	var lead := 0
	while lead + 3 < from and (frames[lead].bodies.is_empty() or frames[lead + 1].bodies.is_empty()):
		lead += 1
	var sim := start_from(level, frames.slice(lead))
	place_characters(sim, folder, run)
	put_back_ropes(sim, frames, lead + 1)
	var input := ReferenceInput.new(sim.params)
	for frame: Dictionary in frames.slice(0, lead + 1):
		input.update(0.0, frame.keys.contains("L"), frame.keys.contains("R"))
	sim.tilt = input.tilt
	sim._gravity = sim.up() * -ReferenceSim.GRAVITY
	var lead_error := 0.0
	for i in range(lead + 2, from + 2):
		advance_with(sim, input, frames, i)
		if i <= from and frames[i].bodies.size() == sim.blobs.size():
			for body: Dictionary in frames[i].bodies:
				var near := INF
				for b in sim.blobs:
					near = minf(near, middle(points_of(body)).distance_to(b.centroid))
				lead_error += minf(near, 5.0)
		if not frames[i].bodies.is_empty() and not frames[i - 1].bodies.is_empty() and not frozen(frames, i) and not frozen(frames, i - 1):
			resync(sim, frames[i - 1], frames[i])
	if OS.has_environment("LEAD_ERROR"):
		print("LEAD %s %.5f" % [run, lead_error])
	sim.idle_enabled = false
	var start := from
	for i in range(from + 2, frames.size()):
		advance_with(sim, input, frames, i)
		for body: Dictionary in [] if frozen(frames, i) else frames[i].bodies:
			if outgrown(frames, i, body):
				continue
			var at := middle(points_of(body))
			var best := INF
			for b in sim.blobs:
				best = minf(best, at.distance_to(b.centroid))
			out[start] = maxf(out.get(start, 0.0), minf(best, 999.0))
		if i - start >= WINDOW and not frames[i].bodies.is_empty() and not frames[i - 1].bodies.is_empty() and not frozen(frames, i) and not frozen(frames, i - 1):
			start = i
			resync(sim, frames[i - 1], frames[i])
			put_back_water(sim, i)
	return out


## A body that has just been replaced by its grown self stays in memory for one more frame, undrawn and without
## contacts (PHYSICS_SPEC 4.6.1). Only that frame is left out, only for the old body, and only for growth.
func outgrown(frames: Array, i: int, body: Dictionary) -> bool:
	if OS.has_environment("COUNT_OUTGROWN") or i < 1 or i + 1 >= frames.size() or not body.has("slot"):
		return false
	var has_slot := func(list: Array, slot: int) -> bool: return list.any(func(b: Dictionary) -> bool: return b.has("slot") and int(b.slot) == slot)
	if frames[i + 1].bodies.is_empty() or has_slot.call(frames[i + 1].bodies, int(body.slot)):
		return false
	return frames[i].bodies.any(func(b: Dictionary) -> bool:
		return int(b.slot) != int(body.slot) and b.size > body.size and not has_slot.call(frames[i - 1].bodies, int(b.slot)))


## The recorder sometimes read the two position buffers while the game swapped them: the frame repeats the one
## before, with position and previous position exchanged. Such a frame says nothing about this step.
static func frozen(frames: Array, i: int) -> bool:
	if OS.has_environment("COUNT_FROZEN") or i < 1 or frames[i].bodies.is_empty() or frames[i].bodies.size() != frames[i - 1].bodies.size():
		return false
	for k in frames[i].bodies.size():
		if frames[i].bodies[k].points != frames[i - 1].bodies[k].points or frames[i].bodies[k].points == frames[i].bodies[k].get("prev"):
			return false
	return true


var _wave_series: Array = []
var _rope_reads: Array = []

## A rope's swing when a recording starts is not known (OBJECTS_SPEC 13.3: it swings whenever it is on screen), so it
## is set from tools/emu/ropes.mjs at the first frame, like the waves. Only there: our rope differs from the real one
## by 1 to 3 u later on, and setting it in the middle of a run breaks the pairing with our own blob.
## The read whose blob matches the recorded blob is taken; its current buffer is the one whose top point sits in place.
func put_back_ropes(sim: ReferenceSim, frames: Array, i: int) -> void:
	if _rope_reads.is_empty() or OS.has_environment("COUNT_ROPES_AS_BEFORE") or frames[i].bodies.is_empty():
		return
	var at := middle(points_of(frames[i].bodies[0]))
	var best: Dictionary = {}
	var fit := 0.05
	for entry: Dictionary in _rope_reads:
		for blob: Dictionary in entry.blobs:
			var d := Vector2(blob.x, blob.y).distance_to(at)
			if d < fit:
				fit = d
				best = entry
	if best.is_empty():
		return
	for pool: Dictionary in best.pools:
		if pool.hits.size() != 1:
			continue
		for node in sim.objects.nodes:
			if node is StageWater.Rope and node.world.origin.distance_to(Vector2(pool.x, pool.y)) < 0.5:
				var a: Array = pool.hits[0].now
				var b: Array = pool.hits[0].last
				if Vector2(b[0][0], b[0][1]).distance_to(node.world * Vector2(0, node.top)) < Vector2(a[0][0], a[0][1]).distance_to(node.world * Vector2(0, node.top)):
					var t := a
					a = b
					b = t
				for k in 6:
					node.now[k] = Vector2(a[k][0], a[k][1])
					node.last[k] = Vector2(b[k][0], b[k][1])

## Like the blobs, the water is put back as the real game had it at a window start, where it was read from memory
## (tools/emu/waves.mjs). Reads can be one frame off from run to run, so the reading whose angle fits ours is taken.
func put_back_water(sim: ReferenceSim, i: int) -> void:
	if _wave_series.is_empty() or OS.has_environment("COUNT_WATER_AS_BEFORE"):
		return
	for water: StageWater.Water in sim.objects.waters:
		var best: Dictionary = {}
		var fit := 0.002
		for entry: Dictionary in _wave_series:
			if absi(int(entry.frame) - i) > 2:
				continue
			for pool: Dictionary in entry.pools:
				if absf(water.world.origin.x - pool.x) < 0.5 and pool.hits.size() == 1 and absf(float(pool.hits[0].phi) - water.lean) < fit:
					fit = absf(float(pool.hits[0].phi) - water.lean)
					best = pool.hits[0]
		if best:
			water.heights = PackedFloat32Array(best.h)
			water.speeds = PackedFloat32Array(best.w)
			water.impulses = PackedFloat32Array(best.b)
			water._shape()


## One step with the buttons of the recording.
func advance_with(sim: ReferenceSim, input: ReferenceInput, frames: Array, i: int) -> void:
	var keys: String = frames[i - LATENCY].keys
	if sim.objects.controls.locked:        # A scene has taken over.
		keys = ""
	var strength := input.update(0.0, keys.contains("L"), keys.contains("R"))
	input.tilt = sim.objects.controlled(keys.contains("L"), keys.contains("R"), input.tilt)
	sim.tilt = input.tilt
	if strength >= 0.0 and not sim.objects.controls.locked:
		sim.jump(strength)
	sim.split_button(keys.contains("O"))
	look(sim)
	know_the_dice(sim, frames, i)
	sim.step(0.0)
	if _later.has(i):
		for key: String in _later[i][1]:
			if key.begins_with("blob."):
				sim.blobs[0].set(key.substr(5), _later[i][1][key])
			else:
				_later[i][0].set(key, _later[i][1][key])


## Random numbers the real game rolled in this step, worked out from the recording.
func know_the_dice(sim: ReferenceSim, frames: Array, i: int) -> void:
	if frames[i].bodies.size() != 1 or frames[i - 1].bodies.size() != 1 or frames[i].bodies[0].size != frames[i - 1].bodies[0].size:
		return
	var b := points_of(frames[i].bodies[0])
	# A hop adds 2 r to all points and 4 r more to the top ones.
	sim.dice.erase("hop")
	if frames[i - 1].bodies[0].has("prev"):
		var now := middle(b) - middle(points_of({points = frames[i].bodies[0].prev}))
		var was := middle(points_of(frames[i - 1].bodies[0])) - middle(points_of({points = frames[i - 1].bodies[0].prev}))
		var r := -(now - was * 0.975).rotated(-sim.tilt).y / (3.5 if b.size() == 8 else 3.75)
		if r > 0.3 and r < 0.95:
			sim.dice.hop = r
	sim.dice.wobble = b[0].distance_to(middle(points_of(frames[i - 1].bodies[0]))) - ReferenceBlob.UNIT * sqrt(float(frames[i].bodies[0].size))


## Characters walk about before a recording starts. "known.json" in its folder may tell where the nearest one
## stood: {"<run>": {"x": ..., "left": ..., and other variables of the character}}. "@12": {...} sets variables
## after the step to frame 12.
func place_characters(sim: ReferenceSim, folder: String, run: String) -> void:
	var text := FileAccess.get_file_as_string(folder.path_join("known.json")) if FileAccess.file_exists(folder.path_join("known.json")) else "{}"
	var known: Dictionary = JSON.parse_string(text).get(run, {})
	if known.has("meal"):                # Which of three steps the game looks for fruit in, seen from its gulps.
		sim.objects.meal_phase = int(known.meal)
		known.erase("meal")
	_wave_series = []
	_rope_reads = []
	if known.has("rope_reads"):
		_rope_reads = JSON.parse_string(FileAccess.get_file_as_string(known.rope_reads))
		known.erase("rope_reads")
	if known.has("wave_windows"):
		_wave_series = JSON.parse_string(FileAccess.get_file_as_string(known.wave_windows))
		known.erase("wave_windows")
	if known.has("waves"):               # Read from the real game's memory (tools/emu/waves.mjs), at frame 1 where we start.
		var read: Variant = JSON.parse_string(FileAccess.get_file_as_string(known.waves))
		var pools: Array = read[1].pools if read[0].has("frame") else read
		for pool: Dictionary in pools:
			for water: StageWater.Water in sim.objects.waters:
				if absf(water.world.origin.x - pool.x) < 0.5 and pool.hits.size() == 1 and pool.hits[0].n == water.heights.size():
					water.heights = PackedFloat32Array(pool.hits[0].h)
					water.speeds = PackedFloat32Array(pool.hits[0].w)
					water.impulses = PackedFloat32Array(pool.hits[0].b)
					water.lean = float(pool.hits[0].phi)
					water.tilt_was = float(pool.hits[0].target) * signf(sim.tilt)
					water.tilt_before = 0.0
					water._shape()
		known.erase("waves")
	if known.has("swim"):                # It was swimming when the recording began: clip and tick, from the lead-in.
		var b: ReferenceBlob = sim.blobs[0]
		b.mode = ReferenceBlob.Mode.SWIM
		b.clip_mode = ReferenceBlob.Mode.SWIM
		b.swim_ticks = 61
		b.play(known.swim[0])
		b.clip_tick = float(known.swim[1])
		b.mirrored = sim.tilt < 0.0 and known.swim[0] == "swim"
		b.lean_in_place()
		known.erase("swim")
	if known.is_empty():
		return
	var node := nearest_character(sim)
	_later = {}
	if known.has("hangs"):               # The blob had grabbed this rope before the recording began.
		var b: ReferenceBlob = sim.blobs[0]
		node.rider = b
		b.rope = node
		for i in 5:
			if node.now[i].y <= b.pos[0].y + 6.0:
				node.segment = i
		node.segment = int(known.get("segment", node.segment))
		node.held_for = int(known.hangs)
		sim.objects.ticks += int(known.get("odd", 0))
		b.assist = 1.0
		b.in_stiff_area = false
		return
	for key: String in known:
		if key.begins_with("@"):
			_later[int(key.substr(1))] = [node, known[key]]
		elif key == "blob":
			for name: String in known.blob:
				sim.blobs[0].set(name, known.blob[name])
		elif key == "x":
			node.at.x = known.x
			node.snap_to_ground()
		else:
			node.set(key, known[key])


static func nearest_character(sim: ReferenceSim) -> StageNode:
	var near: StageNode
	for node in sim.objects.nodes:
		if (node is StageCharacters.Character or node is StageWater.Rope) and (near == null
				or node.world.origin.distance_to(sim.blobs[0].core) < near.world.origin.distance_to(sim.blobs[0].core)):
			near = node
	return near


func resync(sim: ReferenceSim, before: Dictionary, now: Dictionary) -> void:
	var ours := sim.blobs.duplicate()
	ours.sort_custom(func(a: ReferenceBlob, b: ReferenceBlob) -> bool: return a.slot < b.slot)
	var same: bool = ours.size() == now.bodies.size()
	for k in (ours.size() if same else 0):
		same = same and ours[k].units == int(now.bodies[k].size)
	if not same:                   # Something happened in the real game only, or the other way round.
		for b in ours:
			sim._remove(b)
		take_bodies(sim, before, now)
		return
	for k in ours.size():
		var b: ReferenceBlob = ours[k]
		var shift := middle(points_of(now.bodies[k])) - middle(b.pos)
		b.pos = points_of(now.bodies[k])
		b.prev = points_of({"points": now.bodies[k].prev})
		b.core += shift
		b.slot = int(now.bodies[k].slot)
		b.sync()
