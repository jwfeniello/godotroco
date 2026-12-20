class_name Ball
extends StageNode
## cball: a loose elastic ball. OBJECTS_SPEC 6.5. It moves with the objects and collides like a blob.

class Body extends ReferenceBlob:
	var spring_rate := 10.0

	func _init(p: BlobParams, ring: PackedVector2Array, rate: float) -> void:
		super(p, 1)                    # Elastic surfaces give way to it as to a blob of size 1.
		spring_rate = rate
		stray = true                   # It eats nothing and counts for nothing.
		is_ball = true
		var n := ring.size()
		pos = ring.duplicate()
		prev = ring.duplicate()
		vel.resize(n); dirs.resize(n); pushes.resize(n)
		pair_i.clear(); pair_j.clear(); pair_rest.clear()
		var c := Vector2.ZERO
		for q in ring:
			c += q / n
		rest_radius = ring[0].distance_to(c)
		for i in n:
			dirs[i] = (ring[i] - c) / rest_radius
			for j in range(i + 1, n):
				pair_i.append(i)
				pair_j.append(j)
				pair_rest.append(ring[i].distance_to(ring[j]))
		sync()
		core = centroid

	func springs() -> void:
		for k in pair_i.size():
			var i := pair_i[k]
			var j := pair_j[k]
			var d := pos[i] - pos[j]
			var length := d.length()
			if length < 0.000001:
				continue
			var delta := d * (minf(0.75, spring_rate / maxf(pair_rest[k], 0.1)) * 0.5 * (pair_rest[k] / length - 1.0))
			pos[i] += delta
			pos[j] -= delta


var body: Body
var kick := Vector2.ZERO               ## From a bumper touched in the last step.
var awake := true                      ## Off screen it stands still and nothing touches it.
var _mesh := PackedVector2Array()      ## Every vertex of its picture, and which ring point it is, or -1.
var _ring_of := PackedInt32Array()

func setup(_data: Dictionary) -> void:
	var mesh: Dictionary = props.get("collisionmesh", {})
	if mesh.is_empty() or mesh.groups.is_empty():
		return
	for i in range(0, mesh.vertices.size(), 2):
		_mesh.append(world * Vector2(mesh.vertices[i], mesh.vertices[i + 1]))
	var next := {}
	var segments: Array = mesh.groups[0].segments
	for i in range(0, segments.size(), 2):
		next[int(segments[i])] = int(segments[i + 1])
	@warning_ignore("integer_division")
	var n := mini(segments.size() / 2, 32) & ~1
	var ring := PackedVector2Array()
	_ring_of.resize(_mesh.size())
	_ring_of.fill(-1)
	var at := 0
	for i in n:
		ring.append(_mesh[at])
		_ring_of[at] = i
		at = next.get(at, 0)
	body = Body.new(stage.sim.params, ring, props.spring_rate)
	body.recoil = props.impulse_rate
	stage.balls.append(self)


func move(jump: float) -> void:
	awake = stage.view.intersects(body.bounds)
	if not awake:
		return
	var by := kick
	kick = Vector2.ZERO
	var up := stage.sim.level_up()
	if jump >= 0.0:
		if body.bounce_count > body.contacts:
			if body.bounce_along.cross(body.bounce_pull) < 0.0:
				var dv := body.bounce_pull * 2.73 * float(props.jump_rate) / body.bounce_count
				by += dv.normalized() * clampf(dv.length(), body.bounce_by.slowest(), body.bounce_by.fastest())
		elif body.is_grounded(up):
			var facing := body.contact_sum.normalized().dot(up)
			by += up * minf(ReferenceSim.JUMP_LIMIT, props.jump_rate * jump * ReferenceSim.JUMP_LIMIT * facing) * ReferenceSim.JUMP_SCALE
	for i in body.pos.size():
		body.pos[i] += by
	body.advance(stage.sim.gravity_now())


## Where its picture's vertices are. Inner ones follow the ring's turn and squash.
var now: PackedVector2Array:
	get:
		var out := PackedVector2Array()
		var x := Vector2.ZERO
		var y := Vector2.ZERO
		for i in body.pos.size():
			x += (body.pos[i] - body.centroid) * body.dirs[i].x
			y += (body.pos[i] - body.centroid) * body.dirs[i].y
		var scale_by := 2.0 / (body.pos.size() * body.rest_radius)
		var start := Vector2.ZERO
		for i in _ring_of.size():
			if _ring_of[i] >= 0:
				start += _mesh[i] / body.pos.size()
		for i in _mesh.size():
			var off := _mesh[i] - start
			out.append(body.pos[_ring_of[i]] if _ring_of[i] >= 0 else body.centroid + (x * off.x + y * off.y) * scale_by)
		return out
