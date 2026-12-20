class_name StageWater
extends RefCounted
## Pools and ropes. docs/OBJECTS_SPEC.md 13.3 and 13.4.


## A pool whose surface stays level on screen while the world tilts.
class Water extends StageNode:
	const SWIM_TILT := 0.349066        ## 20 degrees.
	var half := 50.0
	var depth := 100.0
	var surface := PackedVector2Array()
	var heights := PackedFloat32Array()
	var speeds := PackedFloat32Array()
	var impulses := PackedFloat32Array()
	var lean := 0.0                    ## Follows the tilt, 10% per step.
	var tilt_was := 0.0
	var tilt_before := 0.0
	var masks: Array[Rect2] = []

	func setup(_data: Dictionary) -> void:
		half = 50.0 * scale.x
		depth = 100.0 * scale.y
		var n := maxi(5, ceili(20.0 * scale.x))
		for i in n:
			var inner := i > 0 and i < n - 1
			heights.append(randf_range(-3, 3) if inner else 0.0)
			speeds.append(randf_range(-3, 3) if inner else 0.0)
			impulses.append(0.0)
		for key: String in ["mask1", "mask2"]:
			if props.has(key):
				masks.append(box(key))
		_shape()
		stage.updated.append(self)
		stage.waters.append(self)

	func _shape() -> void:
		var n := heights.size()
		surface.resize(n)
		for i in n:
			var a := lerpf(-half, half, i / (n - 1.0))
			var e: float = (0.0 if i == 0 or i == n - 1 else heights[i] * props.wave_high) - props.offset_y     # The ends stay at the surface.
			surface[i] = Vector2(world.origin.x + props.offset_x + a - e * sin(lean), world.origin.y - a * tan(lean) - e * cos(lean))

	func update() -> void:
		if not stage.view.grow(300.0).intersects(Rect2(world.origin.x - half, world.origin.y - 60, half * 2, depth + 60)):
			return
		var n := heights.size()
		for i in n:
			var now := clampf(impulses[i], -10.0, 10.0)
			impulses[i] -= now
			heights[i] += now
			if absf(heights[i]) > 5.0: heights[i] *= 0.99
			if absf(speeds[i]) > 5.0: speeds[i] *= 0.99
		var old := heights.duplicate()
		var at := func(k: int) -> float:
			if k >= 0 and k < n: return old[k]
			return 0.0
		for i in n:
			speeds[i] += 0.1 * (at.call(i - 1) + at.call(i + 1)) + 0.05 * (at.call(i - 2) + at.call(i + 2)) - old[i]
			heights[i] = clampf(heights[i] + 0.05 * speeds[i], -30.0, 30.0)
		var tilt := stage.sim.tilt
		var rise := tan(lean) * half
		lean += (tilt - lean) * 0.1
		rise = tan(lean) * half - rise                # Of the right end; the left one sinks as much.
		# Tilting makes it slosh: the 20 points from each end are pushed against the way that end moves.
		# While the tilt changes, and one step longer. Measured in 4-8 from the real surface.
		if (tilt != tilt_was or tilt_was != tilt_before) and absf(rise) > 0.1:
			var way := signf(rise)
			for j in mini(20, n):
				impulses[n - 1 - j] += -way * 0.075 * (20 - j)
				speeds[n - 1 - j] *= 0.7 + 0.015 * j
				impulses[j] += way * 0.075 * (20 - j)
				speeds[j] *= 0.7 + 0.015 * j
		tilt_before = tilt_was
		tilt_was = tilt
		_shape()

	## Decides what the next step's gravity and damping are. `before` is the previous centre.
	func test(b: ReferenceBlob, before: Vector2) -> void:
		var c := b.core
		if absf(c.x - world.origin.x) > half + b.rest_radius + 80.0 or c.y > world.origin.y + depth + 80.0 or c.y < world.origin.y - half - 120.0:
			return
		for mask in masks:
			if mask.has_point(c):
				return
		var n := surface.size()
		var left := surface[0] + Vector2(0, 5)
		var right := surface[n - 1] + Vector2(0, 5)
		var x := world.origin.x + float(props.offset_x)
		var bottom := world.origin.y + depth
		# Deep test first: inside the straight line between the lowered ends, waves ignored. It gives the pull.
		var inside := Geometry2D.is_point_in_polygon(c, PackedVector2Array([left, right, Vector2(x + half, bottom), Vector2(x - half, bottom)]))
		var factor := 1.0
		var found := false
		var u := stage.sim.up()
		var moved := c.distance_to(before)
		# Then each piece: finding the body below sets the pull again, dropping earlier factors; every factor
		# multiplies what is there. It never takes a body out of the water. PHYSICS_SPEC 5.5.1.
		for i in n - 1:
			var p := surface[i]
			var e := surface[i + 1]
			# Only pieces whose box meets the body's upright box, points before and after the step.
			if not b.zone_box.intersects(Rect2(p, Vector2.ZERO).expand(e), true):
				continue
			var hit: Variant = Geometry2D.segment_intersects_segment(before, c, p, e)
			if hit != null:
				if (e - p).cross(c - before) > 0.0:      # Moving to the lower side.
					inside = true
					found = true
					factor = 1.0
				if moved < 5.0:
					factor *= moved / 3.0
				if moved > 0.7:
					_splash(i, hit, moved, b.units)
				continue
			hit = Geometry2D.segment_intersects_segment(c - u * 78.4, c + u * 78.4, p, e)
			if hit != null:
				if (e - p).cross(c - p) > 0.0:
					inside = true
					found = true
					factor = 1.0
				var q := c.distance_to(hit)
				if q < 5.0:
					factor *= q / 3.0
		b.water_factor = factor
		if inside:
			b.water = self
		if found:
			b.swim_ticks = 61

	func _splash(i: int, at: Vector2, speed: float, units: int) -> void:
		# Measured in 4-8 against the real surface: while it sloshes no splash shows, though the trace of the code
		# has no such test (OBJECTS_SPEC 13.4, not settled). Without this the surface is 4 to 6 u off in frames 94-100.
		if impulses[i] != 0.0 or impulses[i + 1] != 0.0:
			return
		var size := units / 5.0 if units >= 6 else 1.0
		var share := clampf(at.distance_to(surface[i]) / maxf(surface[i].distance_to(surface[i + 1]), 0.001), 0.0, 1.0)
		impulses[i] -= 7.0 * speed * size * (1.0 - share)
		impulses[i + 1] -= 7.0 * speed * size * share
		if units >= 10:
			if i > 0: impulses[i - 1] = impulses[i] * 0.5
			if i + 2 < impulses.size(): impulses[i + 2] = impulses[i + 1] * 0.5
		impulses[0] = 0.0
		impulses[-1] = 0.0


## A rope to grab, slide down and swing from. Let go by jumping.
class Rope extends StageNode:
	var now := PackedVector2Array()
	var last := PackedVector2Array()
	var pushes := PackedVector2Array()
	var length := 20.0
	var rider: ReferenceBlob
	var segment := 0
	var along := 0.0
	var number := ""
	var closed := false            ## It cannot be grabbed now.
	var held_for := 0              ## Steps since the hold began.
	var top := 0.0                 ## Where the first point hangs below the node.
	var weight := 10.0             ## Gravity on it while a blob hangs there.

	func setup(data: Dictionary) -> void:
		var full: String = data.path
		number = "rope" + full.substr(full.rstrip("0123456789").length())
		length = 20.0 * scale.y
		for i in 6:
			now.append(world * Vector2(0, top + 20 * i))
		last = now.duplicate()
		pushes.resize(6)
		stage.updated.append(self)
		stage.affecting.append(self)
		stage.ropes.append(self)

	func update() -> void:
		if rider and not stage.sim.blobs.has(rider):
			rider = null
		if rider == null and not stage.view.grow(200.0).has_point(now[3]):
			return
		var g := stage.sim.gravity_now() * (weight if rider else 1.0)
		for i in 6:
			now[i] += pushes[i]
			var v := now[i] - last[i]
			last[i] = now[i]
			now[i] += v * 0.9 + g
		pushes.fill(Vector2.ZERO)
		now[0] = world * Vector2(0, top)
		now[1] = world * Vector2(0, top + 20.0)
		for i in 4:
			var a := now[i + 1] - now[i]
			var b := now[i + 2] - now[i + 1]
			var bend := clampf(a.angle_to(b), -PI / 4.0, PI / 4.0)
			now[i + 2] = now[i + 1] + a.normalized().rotated(bend) * length

	## The grab takes three steps: the mouth drawn at the end of one step is tested in the next (try_grab);
	## in the one after that the blob belongs to the rope, and a step later the hold begins.
	func affect(b: ReferenceBlob) -> void:
		if b.rope == self:
			_hang(b)
		elif b.rope_next == self:
			b.rope_next = null
			if rider == null and not closed and b.rope == null and b.carried_by == null and b.held_by == null:
				rider = b
				b.rope = self
				b.end_mode()
				along = 0.0
				held_for = 0
				fire("out_catch")

	## The mouth is tested where it was drawn last.
	func try_grab(b: ReferenceBlob) -> void:
		if closed or rider or b.rope or b.rope_next or b.stray or b.carried_by or b.held_by or b.staying or b.busy \
				or b.tickled > 0 or stage.sim.merging or b.wind_locks.has(number):
			return
		for i in 5:
			if Geometry2D.get_closest_point_to_segment(b.mouth, now[i], now[i + 1]).distance_to(b.mouth) <= 10.0:
				b.rope_next = self
				segment = i                # Measured: the last segment within reach counts.

	func _pull(b: ReferenceBlob, low: Vector2, k: Vector2) -> Vector2:
		return ((low - k) * b.units / 20.0).limit_length(1.0)

	## Measured: the original keeps working on one of the two position buffers, the one that was not in use in the
	## step of the grab. So in that step and in every second one after it, this reads and moves the previous positions.
	func _hang(b: ReferenceBlob) -> void:
		var stale := held_for % 2 == 0
		held_for += 1
		var ring := b.prev if stale else b.pos
		var e := (b.core - ring[0]).normalized()
		var hold := ring[0] + e * 6.0
		while segment < 5:
			var d := (now[segment + 1] - now[segment]).normalized()
			if (hold - now[segment + 1]).dot(d) < 0.0:
				break
			segment += 1
			along = 0.0
		if segment < 5:
			var p := now[segment]
			var d := now[segment + 1] - p
			var g := -stage.sim.up()
			# Where the line through the hold point at right angles to gravity meets the rope.
			if absf(d.dot(g)) > 0.001:
				along = maxf(along, clampf((hold - p).dot(g) / d.dot(g), 0.0, 1.0))
			b.pos[0] = p + d * along - d.normalized() * 6.0
			b.gravity_scale = 3.0 if type == "rope" else 1.0
		else:
			along = 1.0
			b.pos[0] = now[5] - e * 6.0
			b.loses_speed = false
			b.stretch = 3.0
		b.prev[0] = b.pos[0]
		var n := b.pos.size()
		var turn := (b.dirs[0] * -1.0).angle_to(e)
		for i: int in [1, n - 1]:
			var to := b.pos[0] + ((b.dirs[i] - b.dirs[0]) * b.rest_radius).rotated(turn)
			if b.units >= 2:
				b.pos[i] = to
				b.prev[i] = to
			elif stale:
				b.prev[i] += (to - b.prev[i]) * 0.1
			else:
				b.pos[i] += (to - b.pos[i]) * 0.1
		var low := b.prev[n >> 1] if stale else b.pos[n >> 1]
		var held := mini(segment, 4)
		if type == "rope":
			pushes[held + 1] += _pull(b, low, b.pos[0]) * along
		for i in held + 1:
			pushes[i] += _pull(b, low, now[i])

	func let_go(b: ReferenceBlob) -> void:
		for i in b.pos.size():
			b.prev[i] = b.pos[i] - (b.pos[i] - b.prev[i]) * 2.5
		b.rope = null
		b.wind_locks[number] = 30
		rider = null
