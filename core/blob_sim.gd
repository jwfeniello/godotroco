class_name BlobSim
extends RefCounted
## The whole simulation, without any dependency on the scene tree.

signal merged(blob: SoftBlob)
signal split(children: Array[SoftBlob])
signal jumped(blob: SoftBlob, strength: float)
signal landed(blob: SoftBlob, speed: float)

var params: BlobParams
var terrain := TerrainIndex.new()
var blobs: Array[SoftBlob] = []
var tilt := 0.0          ## Radians. Positive rolls blobs to the right.
var merging := false     ## While true, blobs gather and fuse on contact.
var charge := 0.0        ## 0..1 jump charge, shown as squash.
var _next_id := 1


func _init(p: BlobParams = null) -> void:
	params = p if p else BlobParams.new()


func up() -> Vector2:
	return Vector2.UP.rotated(-tilt)


func total_units() -> int:
	var total := 0
	for b in blobs:
		total += b.units
	return total


func largest() -> SoftBlob:
	var best: SoftBlob = null
	for b in blobs:
		if best == null or b.units > best.units:
			best = b
	return best


func _add(b: SoftBlob) -> SoftBlob:
	b.id = _next_id
	_next_id += 1
	blobs.append(b)
	return b


func spawn(center: Vector2, units := 1, velocity := Vector2.ZERO) -> SoftBlob:
	var b := SoftBlob.new(params, clampi(units, 1, params.max_units))
	b.place_circle(center, velocity)
	return _add(b)


func step(dt: float) -> void:
	var u := up()
	var g := u * -params.gravity
	var h := dt / params.substeps
	var falling := {}
	for b in blobs:
		falling[b.id] = [b.air_time, b.velocity().dot(-u)]
		b.air_time += dt
		b.merge_wait = maxf(0.0, b.merge_wait - dt)
		b.area_scale = lerpf(1.0, b.area_scale, exp(-params.area_recovery * dt))
		b.squash = charge * params.charge_squash if b.is_grounded() else 0.0
		b.external_accel = _gather_accel(b) if merging else Vector2.ZERO
	for s in params.substeps:
		for b in blobs:
			b.integrate(h, g)
			b.solve(h, u)
		_collide_blobs(u)
		for b in blobs:
			terrain.collide(b, params.friction, u, params.ground_normal_min)
			b.finish(h)
	for b in blobs:
		b.damp_wobble(dt)
		if b.air_time == 0.0 and falling[b.id][0] > 0.15:
			landed.emit(b, maxf(0.0, falling[b.id][1]))
	if merging:
		_merge_touching()


func jump(strength: float) -> int:
	var count := 0
	var launch := params.jump_speed * lerpf(params.min_jump_fraction, 1.0, clampf(strength, 0.0, 1.0))
	for b in blobs:
		if not b.is_grounded():
			continue
		# Replace, rather than add to, upward speed so that jumps are repeatable.
		b.add_velocity(up() * maxf(0.0, launch - maxf(0.0, b.velocity().dot(up()))))
		b.air_time = params.coyote_time + 0.001
		count += 1
		jumped.emit(b, strength)
	return count


func split_all() -> void:
	for b: SoftBlob in blobs.duplicate():
		split_blob(b, b.units)


## Splits into `parts` blobs whose units sum to the original's. Momentum is kept.
func split_blob(b: SoftBlob, parts: int) -> Array[SoftBlob]:
	var children: Array[SoftBlob] = []
	parts = clampi(parts, 1, b.units)
	if parts < 2:
		return children
	blobs.erase(b)
	var shapes: Array[PackedVector2Array] = [b.pos]
	var base := b.velocity()
	var drift := Vector2.ZERO
	var kicks := PackedVector2Array()
	for i in parts:
		@warning_ignore("integer_division")
		var size := b.units / parts + (1 if i < b.units % parts else 0)
		var child := SoftBlob.new(params, size)
		# Golden-angle spiral: even packing for any count.
		var dir := Vector2.from_angle(b.angle + i * 2.39996323)
		var reach := SoftBlob.radial_extent(b.centroid, dir, shapes) * 0.68 * sqrt((i + 0.5) / parts)
		child.place_circle(b.centroid + dir * reach, base, 0.6, b.angle)
		child.merge_wait = params.merge_cooldown
		child.air_time = b.air_time
		kicks.append(dir * params.split_speed)
		drift += kicks[i] * size
		children.append(_add(child))
	for i in parts:
		children[i].add_velocity(kicks[i] - drift / b.units)
	split.emit(children)
	return children


func merge_blobs(a: SoftBlob, b: SoftBlob) -> SoftBlob:
	var units := a.units + b.units
	var big := a if a.units >= b.units else b
	var out := SoftBlob.new(params, units)
	var center := (a.centroid * a.units + b.centroid * b.units) / units
	out.place_union(center, [a.pos, b.pos], (a.momentum() + b.momentum()) / units, big.angle)
	out.air_time = minf(a.air_time, b.air_time)
	blobs.erase(a)
	blobs.erase(b)
	_add(out)
	merged.emit(out)
	return out


## Adds units to a blob, e.g. after a pickup. Returns the replacement blob.
func grow(b: SoftBlob, extra := 1) -> SoftBlob:
	if total_units() + extra > params.max_units:
		return b
	var out := SoftBlob.new(params, b.units + extra)
	out.place_union(b.centroid, [b.pos], b.velocity(), b.angle)
	out.air_time = b.air_time
	out.merge_wait = b.merge_wait
	blobs.erase(b)
	return _add(out)


func _gather_accel(b: SoftBlob) -> Vector2:
	var nearest: SoftBlob = null
	var best := INF
	for o in blobs:
		var d := o.centroid.distance_squared_to(b.centroid)
		if o != b and d < best:
			best = d
			nearest = o
	if nearest == null:
		return Vector2.ZERO
	# Gather along the ground only, so that merging can never lift a blob.
	var side := up().orthogonal()
	return side * signf((nearest.centroid - b.centroid).dot(side)) * params.gather_acceleration


func _merge_touching() -> void:
	var i := 0
	while i < blobs.size():
		var a := blobs[i]
		var fused := false
		for j in range(i + 1, blobs.size()):
			var b := blobs[j]
			if a.merge_wait > 0.0 or b.merge_wait > 0.0 or a.units + b.units > params.max_units:
				continue
			if _touching(a, b):
				merge_blobs(a, b)
				fused = true
				break
		if not fused:
			i += 1


func _touching(a: SoftBlob, b: SoftBlob) -> bool:
	if not a.bounds.grow(3.0).intersects(b.bounds):
		return false
	var dir := (b.centroid - a.centroid).normalized()
	var reach := SoftBlob.radial_extent(a.centroid, dir, [a.pos])
	reach += SoftBlob.radial_extent(b.centroid, -dir, [b.pos])
	return a.centroid.distance_to(b.centroid) < reach + 4.0


func _collide_blobs(u: Vector2) -> void:
	for i in blobs.size():
		for j in range(i + 1, blobs.size()):
			if blobs[i].bounds.grow(4.0).intersects(blobs[j].bounds.grow(4.0)):
				_push_points(blobs[i], blobs[j], u)
				_push_points(blobs[j], blobs[i], u)


## Moves points of `a` that are inside `b` to b's nearest edge, sharing by mass.
func _push_points(a: SoftBlob, b: SoftBlob, u: Vector2) -> void:
	var box := b.bounds.grow(4.0)
	var bp := b.pos
	var n := bp.size()
	for i in a.pos.size():
		var q := a.pos[i]
		if not box.has_point(q):
			continue
		var inside := false
		var best := INF
		var edge := 0
		var edge_t := 0.0
		var from := bp[n - 1]
		for k in n:
			var to := bp[k]
			if (from.y > q.y) != (to.y > q.y) and q.x < (to.x - from.x) * (q.y - from.y) / (to.y - from.y) + from.x:
				inside = not inside
			var e := to - from
			var t := clampf((q - from).dot(e) / maxf(e.length_squared(), 0.0001), 0.0, 1.0)
			var d2 := (q - from - e * t).length_squared()
			if d2 < best:
				best = d2
				edge = k
				edge_t = t
			from = to
		if not inside:
			continue
		var i0 := edge - 1 if edge > 0 else n - 1
		var s := 1.0 - edge_t
		var fix := bp[i0] * s + bp[edge] * edge_t - q
		var wb := b.inv_point_mass
		var share := a.inv_point_mass + wb * (s * s + edge_t * edge_t)
		a.pos[i] = q + fix * (a.inv_point_mass / share)
		bp[i0] -= fix * (wb * s / share)
		bp[edge] -= fix * (wb * edge_t / share)
		# A blob resting on a grounded blob can jump as well.
		if best > 0.0001:
			var normal := fix.normalized()
			if normal.dot(u) > params.ground_normal_min and b.air_time == 0.0:
				a.touch(normal, u, params.ground_normal_min)
			elif normal.dot(u) < -params.ground_normal_min and a.air_time == 0.0:
				b.touch(-normal, u, params.ground_normal_min)
	b.pos = bp
