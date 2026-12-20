extends SceneTree
## Plays every stage with several input patterns and follows every blob's centre, each step, for
## visits to the inside of solid ground (closed outlines only; open chains are not covered).
## A visit is bad if the centre goes deeper than DEEP, stays longer than LONG steps, or comes out on
## another side: far along the outline from where it went in, but not far through the air.
##   godot --headless --path . --script res://tests/escape_test.gd

const STEPS := 1500
const DEEP := 2.0
const LONG := 30
const THROUGH := 12.0          ## Along the outline; a size-1 blob is about 11 wide.


func _initialize() -> void:
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var bad := 0
	var visits := 0
	var deepest := 0.0
	for stage: String in stages:
		var level := LevelData.read(stages[stage] + ".json")
		var solids: Array[PackedVector2Array] = []
		for i in level.chains.size():
			if level.closed[i] and LevelData.signed_area(level.chains[i]) > 0.0:
				solids.append(level.chains[i])
		for pattern in 3:
			if OS.get_cmdline_user_args() and not stage in OS.get_cmdline_user_args():
				continue
			var sim := ReferenceSim.new(BlobParams.new())
			level.fill_reference(sim)
			StageObjects.new(level, sim)
			sim.spawn(level.start, 1)
			var input := ReferenceInput.new(sim.params)
			var inside := {}
			var wrong := false
			for i in STEPS:
				var right: bool = [i > 40, i % 240 < 170, i % 300 > 130][pattern]
				var left: bool = not right or i % 100 > 86
				var strength := input.update(0.0, left, right)
				sim.tilt = input.tilt
				if strength >= 0.0: sim.jump(strength)
				sim.split_button(i % 400 > 300)
				sim.step(0.0)
				var now := {}
				for b in sim.blobs:
					if b.ghost:
						continue           # Some characters draw blobs through walls (OBJECTS_SPEC 15.5).
					for k in solids.size():
						# The engine's check is fast but wrong now and then, so every hit is counted again.
						if Geometry2D.is_point_in_polygon(b.centroid, solids[k]) and _encloses(solids[k], b.centroid):
							var key := [b.id, k]
							var near := _nearest(solids[k], b.centroid)
							now[key] = true
							if not inside.has(key):
								inside[key] = {from = i, entry = near.x, exit = near.x, depth = 0.0, in_at = b.centroid, out_at = b.centroid}
							inside[key].exit = near.x
							inside[key].out_at = b.centroid
							inside[key].depth = maxf(inside[key].depth, near.y)
				for key: Array in inside.keys():
					if now.has(key) and i < STEPS - 1:
						continue
					var v: Dictionary = inside[key]
					var around := _length(solids[key[1]])
					var apart := absf(v.exit - v.entry)
					apart = minf(apart, around - apart)
					visits += 1
					deepest = maxf(deepest, v.depth)
					if v.depth > DEEP or i - v.from > LONG or (apart > THROUGH and apart > 1.5 * v.in_at.distance_to(v.out_at)):
						wrong = true
						print("  %s pattern %d blob %d: steps %d to %d, %.1f deep, left %.1f from where it entered"
								% [stage, pattern, key[0], v.from, i, v.depth, apart])
					inside.erase(key)
			bad += int(wrong)
	print("%d short visits of a centre to solid ground, deepest %.2f" % [visits, deepest])
	print("%d runs of %d went into or through solid ground" % [bad, stages.size() * 3])
	quit(mini(bad, 1))


static func _encloses(outline: PackedVector2Array, p: Vector2) -> bool:
	var odd := false
	var a := outline[outline.size() - 1]
	for b in outline:
		if (a.y > p.y) != (b.y > p.y) and p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y):
			odd = not odd
		a = b
	return odd


## x: how far along the outline its nearest point is. y: the distance to it.
static func _nearest(outline: PackedVector2Array, p: Vector2) -> Vector2:
	var best := Vector2(0.0, INF)
	var along := 0.0
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		if q.distance_to(p) < best.y:
			best = Vector2(along + a.distance_to(q), q.distance_to(p))
		along += a.distance_to(b)
	return best


static func _length(outline: PackedVector2Array) -> float:
	var sum := 0.0
	for i in outline.size():
		sum += outline[i].distance_to(outline[(i + 1) % outline.size()])
	return sum
