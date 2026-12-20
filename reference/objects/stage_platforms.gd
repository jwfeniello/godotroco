class_name StagePlatforms
extends RefCounted
## Solid objects that move or give way. Section numbers refer to docs/OBJECTS_SPEC.md.


## moving, moveplus, movenull: keyframed, never affected by blobs. Section 3.
class Mover extends StageNode:
	var time := 0.0
	var duration := 0.0
	var speed := 0.0            ## -1, 0 or 1.
	var wait := 0.0
	var ramp := 0.0
	var ramp_length := 0.0
	var surface: Surface
	var loops := false
	var loops_back := false
	var begun := false

	func setup(data: Dictionary) -> void:
		if not tracks.is_empty():
			var lead: Dictionary = tracks[data.lead]
			duration = (lead.last - lead.first) / 30.0
			loops = int(lead.flags) & 0x01 != 0
			loops_back = int(lead.flags) & 0x10 != 0
		ramp_length = props.get("delay", 0.0) / 30.0
		wait = props.get("startdelay", 0.0) / 30.0
		if data.has("mesh"):
			surface = Surface.new()
			surface.node = self
			surface.load_mesh(data.mesh)
			surface.rate = props.get("velocity_rate", 0.0)
			surface.solid = props.get("collisionstartoff", 0) == 0
			surface.follow(world, true)
			stage.surfaces.append(surface)
		stage.updated.append(self)

	func update() -> void:
		pose(time)
		if speed != 0.0 and duration > 0.0:
			_advance()
		if surface:
			if took("in_collisionoff"): surface.solid = false
			if took("in_collisionon"): surface.solid = true
			if took("in_stickyon"): surface.set_sticky(true)
			if took("in_stickyoff"): surface.set_sticky(false)
		if took("in_restart"):
			time = 0.0
			_go(1.0)
		if took("in_start"): _go(1.0)
		if took("in_backward"): _go(-1.0)
		if took("in_reverse"): _go(-speed if speed != 0.0 else -1.0)
		if took("in_stop"): speed = 0.0

	func _go(way: float) -> void:
		if speed != way:
			ramp = 0.0
			if type == "moveplus":
				if way > 0.0 and time <= 0.0: fire("out_hajimari")
				if way < 0.0 and time >= duration: fire("out_modorihajimari")
		speed = way

	func _advance() -> void:
		if wait > 0.0:
			wait -= 1.0 / 60.0
			if wait <= 0.0:
				fire("out_start")
			return
		if not begun:
			begun = true
			fire("out_loop")
		var rate := 1.0
		if ramp < ramp_length:
			ramp += 1.0 / 60.0
			rate = sin(PI / 2.0 * minf(1.0, ramp / ramp_length))
		var was := floorf(time / duration)
		time += speed * rate / 60.0
		if speed > 0.0:
			if loops:
				if floorf(time / duration) > was:
					fire("out_finish")
					fire("out_loop")
			elif time >= duration:
				speed = 0.0
				fire("out_finish")
				fire("out_toutyaku")
		elif loops_back:
			if floorf(time / duration) < was:
				fire("out_start")
				fire("out_loop")
		elif time <= 0.0:
			time = 0.0
			speed = 0.0
			fire("out_start")
			fire("out_hajimaritoutyaku")


## rolling, rollhana: turned only by the blobs on it. Section 5.
class Rolling extends StageNode:
	var surface := Surface.new()
	var rest := 0.0
	var turn := 0.0        ## Counter-clockwise on screen, as in the reference.
	var spin := 0.0
	var torque := 0.0
	var touched := false
	var reach := 1.0

	func setup(data: Dictionary) -> void:
		rest = rot
		if not data.has("mesh"):
			return
		surface.node = self
		surface.load_mesh(data.mesh)
		surface.rate = props.velocity_rate
		surface.follow(world, true)
		surface.on_contact = _contact
		for q in surface.local:
			reach = maxf(reach, q.length())
		stage.surfaces.append(surface)
		stage.updated.append(self)

	func _contact(b: ReferenceBlob, i: int, fix: Vector2, velocity: Vector2, _s: int) -> void:
		var r := b.pos[i] - world.origin
		touched = true
		if r.length() < 0.001 or velocity.length() < 0.000001 or fix.length() < 0.000001:
			return
		var into := -fix.normalized()
		# Clockwise on screen; with y down that is (-r.y, r.x).
		var around := Vector2(-r.y, r.x).normalized()
		var gain := 0.002 / maxf(0.002, 1.0 + 0.1 * float(props.axis_resistance))
		torque += gain * r.length() / reach * velocity.normalized().dot(into) * around.dot(into)

	func update() -> void:
		if not touched:
			spin *= 0.95
		else:
			spin = torque + 0.6 * spin if type == "rolling" else 0.1 * torque + 0.9 * spin
			spin = clampf(spin, -0.0872665, 0.0872665)
		if (spin > 0.0 and props.stop_r) or (spin < 0.0 and props.stop_l):
			spin = 0.0
		var before := turn
		turn -= spin
		if props.limited_r and not props.stop_r: turn = maxf(turn, -deg_to_rad(props.limitangle_r))
		if props.limited_l and not props.stop_l: turn = minf(turn, deg_to_rad(props.limitangle_l))
		if turn != before and props.recover_rate > 0.0 and not props.stop_r and not props.stop_l:
			spin += 0.02 * turn * props.recover_rate
		torque = 0.0
		touched = false
		rot = rest - turn


## Point-and-spring platforms. Section 4.1.
class Elastic extends StageNode:
	var surface := Surface.new()
	var shape := PackedVector2Array()      ## Local rest points.
	var now := PackedVector2Array()
	var last := PackedVector2Array()
	var homes := PackedVector2Array()
	var pinned := PackedInt32Array()
	var spring_a := PackedInt32Array()
	var spring_b := PackedInt32Array()     ## -1: to the point's own home.
	var spring_k := PackedFloat32Array()
	var spring_l := PackedFloat32Array()
	var keep := 0.975
	var falls := 0                         ## Number of leading points that gravity acts on.
	var cap := 1.5
	var passes := 1
	var awake := 0
	var homes_from := -1                   ## Home points that move and are pinned at odd moments (trampoline).

	func share_of(units: int) -> float:
		return minf(1.0, 0.2 * sqrt(units))

	func begin() -> void:
		homes = world * shape
		now = homes.duplicate()
		last = homes.duplicate()
		surface.node = self
		surface.share = share_of
		surface.set_points(now.duplicate(), true)
		stage.surfaces.append(surface)
		stage.updated.append(self)

	## Rest length comes from the world positions at load.
	func spring(a: int, b: int, k: float) -> void:
		spring_a.append(a)
		spring_b.append(b)
		spring_k.append(clampf(k, 0.00001, 1.0))
		spring_l.append(homes[a].distance_to(homes[b]) if b >= 0 else 0.0)

	func update() -> void:
		if moves:
			homes = world * shape
			awake = 1
		if not surface.pushes.is_empty():
			awake = 600
			for s: int in surface.pushes:
				var push: Array = surface.pushes[s]
				var size: float = (push[0] + push[1]).length()
				var limit := minf(1.0, cap / size) if size > 0.0 else 1.0
				now[surface.seg_a[s]] += push[0] * limit
				now[surface.seg_b[s]] += push[1] * limit
			surface.pushes.clear()
		# Only what is near a blob, or sagging in view, needs to be simulated.
		var sagging := falls > 0 and stage.view.grow(200.0).has_point(world.origin)
		if not sagging and (awake <= 0 or not stage.near_blob(surface.bounds)):
			if moves:
				now = homes.duplicate()
				last = now.duplicate()
			if moves or surface.moved:
				surface.set_points(now.duplicate())
			return
		awake -= 1
		for p in passes:
			_relax(p)
		surface.set_points(now.duplicate())
		surface.own_start = last.duplicate()
		if awake > 0 and not moves and falls == 0 and _settled():
			awake = 0

	func _settled() -> bool:
		for i in now.size():
			if now[i].distance_squared_to(last[i]) > 0.000004:
				return false
		return true

	func _relax(pass_number := 0) -> void:
		var g := stage.sim.gravity_now()
		for i in now.size():
			var v := now[i] - last[i]
			last[i] = now[i]
			now[i] += v * keep
			if i < falls:
				now[i] += g
		for s in spring_a.size():
			var a := spring_a[s]
			var b := spring_b[s]
			var d := now[a] - (now[b] if b >= 0 else homes[a])
			var length := d.length()
			if length < 0.000001:
				continue
			var delta := d * (spring_k[s] * 0.5 * (spring_l[s] / length - 1.0))
			now[a] += delta
			if b >= 0:
				now[b] -= delta
		for i in pinned:
			now[i] = homes[i]
		# After the first pass they are written into the previous positions, after the second into the current ones.
		if homes_from >= 0:
			for i in range(homes_from, now.size()):
				if pass_number == 0:
					last[i] = homes[i]
				else:
					now[i] = homes[i]

	func home_of(i: int) -> Vector2:
		return homes[i]


## hana. Section 4.4.
class Flower extends Elastic:
	func setup(_data: Dictionary) -> void:
		for i in 7:
			shape.append(Vector2(-30 + 10 * i, -100))
		for y: int in [80, 60, 40, 20, 0]:
			shape.append(Vector2(0, -y))
		shape.append_array([Vector2(30, -20), Vector2(30, 0), Vector2(-30, 0), Vector2(-30, -20)])
		keep = 0.999
		falls = 11
		cap = 1.0
		pinned = [11, 12, 13, 14, 15]
		for i in 6:
			surface.add_segment(i, i + 1)
		surface.both_sides = true
		surface.rate = 0.5
		begin()
		for i in shape.size():
			for j in range(i + 1, shape.size()):
				spring(i, j, 3.8 * float(props.strength) / shape[i].distance_to(shape[j]))


## hanage: a blade of grass. Section 4.5.
class Grass extends Elastic:
	func setup(_data: Dictionary) -> void:
		for x: float in [1.0, 0.9167, 0.8, 0.65, 0.4667, 0.25, 0.0]:
			shape.append(Vector2(x, 0))
		shape.append_array([Vector2(0, -1), Vector2(0, 1), Vector2(1.0667, 0)])
		keep = 0.999
		falls = 6
		cap = 1.5
		pinned = [6, 7, 8, 9]
		for i in 6:
			surface.add_segment(i, i + 1)
		surface.both_sides = true
		surface.rate = 0.5
		var unit := shape.duplicate()
		shape[0] = shape[1] + Vector2(2.1 / maxf(world.x.length(), 0.01), 0)
		begin()
		for i in shape.size():
			for j in range(i + 1, shape.size()):
				var l := unit[i].distance_to(unit[j]) * 10.0
				spring(i, j, 0.03 * l / 10.667 if j == 9 else 0.5 * float(props.strength) / maxf(l, 0.001))


## trampoline, oneway. Section 4.3.
class Trampoline extends Elastic:
	func share_of(units: int) -> float:
		return minf(1.0, float(props.force_rate) * (0.18 if units == 1 else 0.1 * sqrt(units)))

	func setup(_data: Dictionary) -> void:
		for k in 2:                    # The surface, then its 17 home points. OBJECTS_SPEC 4.3.
			for i in 17:
				shape.append(Vector2(-40 + 5 * i, 0))
		passes = 2
		homes_from = 17
		for i in 16:
			surface.add_segment(i, i + 1)
		surface.rate = 0.2 if type == "trampoline" else 0.0
		surface.bounce = {"jump_rate": props.jump_rate, "min": props.jump_min, "max": props.jump_max, "home": home_of}
		begin()
		for i in 17:
			for j in range(i + 1, 17):
				spring(i, j, minf(0.5, 0.5 * float(props.strength) / absf(shape[i].x - shape[j].x)))
			spring(i, 17 + i, clampf(pow(0.5 + 0.5 * cos(TAU * i / 16.0), 16), 0.001, 1.0))


## softbody, softstage, jumpbody. Section 4.6.
class Jelly extends Elastic:
	func share_of(units: int) -> float:
		if type == "jumpbody":
			return minf(1.0, float(props.force_rate) * (0.18 if units == 1 else 0.1 * sqrt(units)))
		return super(units)

	func setup(_data: Dictionary) -> void:
		var mesh: Dictionary = props.get("collisionmesh", {})
		if mesh.is_empty():
			return
		surface.load_mesh(mesh)
		shape = surface.local.duplicate()
		surface.local = PackedVector2Array()     # The points move on their own.
		keep = clampf(props.resistance, 0.0, 1.0)
		surface.rate = props.velocity_rate
		surface.both_sides = props.coli_double != 0
		surface.one_way_centre = true
		if type == "jumpbody":
			surface.bounce = {"jump_rate": props.jump_rate, "min": props.jump_min, "max": props.jump_max, "home": home_of}
		begin()
		for i in shape.size():
			spring(i, -1, props.recover_spring)
		for s in surface.seg_a.size():
			var length := homes[surface.seg_a[s]].distance_to(homes[surface.seg_b[s]])
			spring(surface.seg_a[s], surface.seg_b[s], float(props.edge_spring) / maxf(length, 0.001))
		for extra: Array in mesh.springs:
			if extra[2] > 0.0:
				spring(int(extra[0]), int(extra[1]), extra[2])


## seesaw. Section 4.7.
class Seesaw extends Elastic:
	func setup(_data: Dictionary) -> void:
		shape = [Vector2(50, -2), Vector2(-50, -2), Vector2(50, 2), Vector2(-50, 2), Vector2(3.2, 0), Vector2(-3.2, 0)]
		keep = 0.97
		cap = 0.5
		pinned = [4, 5]
		surface.add_segment(1, 0)
		surface.both_sides = true
		begin()
		for pair: Array in [[0, 1], [0, 2], [0, 3], [1, 2], [1, 3], [2, 3], [4, 0], [4, 1], [4, 2], [4, 3], [5, 0], [5, 1], [5, 2], [5, 3]]:
			spring(pair[0], pair[1], 1.0)


## bane. Section 13.2.
class SpringPlatform extends Elastic:
	func setup(_data: Dictionary) -> void:
		var d: Dictionary = props.spring
		for i in range(0, d.points.size(), 2):
			shape.append(Vector2(d.points[i], d.points[i + 1]))
		keep = props.airresistance
		falls = shape.size()
		cap = 1.0
		for i: float in d.pinned:
			pinned.append(int(i))
		for group: Dictionary in d.groups:
			for i in range(0, group.segments.size(), 2):
				surface.add_segment(int(d.map[int(group.segments[i])]), int(d.map[int(group.segments[i + 1])]), group.friction)
		surface.both_sides = true
		surface.rate = 0.5
		begin()
		for s: Array in d.springs:
			spring(int(s[1]), int(s[2]), float(props.strength) * s[0])



## vertrider: children ride on a vertex of an elastic parent. Section 13.1.
class VertRider extends StageNode:
	var base := Transform2D.IDENTITY
	var ready := false
	var near := [0, 1, 2]

	func late_setup() -> void:
		if not parent is Elastic or parent.now.is_empty():
			return
		# ASSUMPTION: on spring platforms the vertices named are inner ones with no known
		# simulated point, so the nearest points are used.
		var order := range(parent.now.size())
		order.sort_custom(func(a: int, b: int) -> bool:
			return parent.now[a].distance_squared_to(world.origin) < parent.now[b].distance_squared_to(world.origin))
		near = [order[1], order[0], order[mini(2, order.size() - 1)]]
		base = _frame().affine_inverse() * world
		ready = true
		for node in stage.nodes:
			var up := node
			while up and up != self:
				up = up.parent
			if up == self and not node.moves:
				node.moves = true
				stage.moving.append(node)

	func _frame() -> Transform2D:
		var p: Elastic = parent
		var v: Array = props.verts
		if p is SpringPlatform:
			v = near
		var x := (p.now[int(v[2])] - p.now[int(v[0])]).normalized()
		return Transform2D(x, Vector2(-x.y, x.x), p.now[int(v[1])])

	func place() -> void:
		if ready:
			world = _frame() * base
		else:
			super()


## uneune, uneplus: ground with a travelling wave. Section 13.7.
class WavingGround extends StageNode:
	var surface := Surface.new()
	var rest := PackedVector2Array()
	var theta := 0.0
	var swell := 1.0               ## uneplus only: strength of the wave, and how fast it runs.
	var pace := 0.0
	var change := -1
	var rising := true

	func setup(_data: Dictionary) -> void:
		if not props.has("collisionmesh"):
			return
		surface.node = self
		surface.load_mesh(props.collisionmesh)
		surface.rate = 0.1
		rest = surface.local.duplicate()
		surface.local = PackedVector2Array()
		surface.set_points(world * rest, true)
		pace = 4.0 * PI / maxf(props.cycle_time, 0.001)
		swell = props.get("depth_init_rate", 1.0) if type == "uneplus" else 1.0
		stage.surfaces.append(surface)
		stage.updated.append(self)
		stage.elastics.append(self)

	func update() -> void:
		if type == "uneplus":
			_change()
		theta += pace
		var lift: float = {2: 1.0, 1: 0.0}.get(int(props.const_type), -1.0)
		var now := rest.duplicate()
		for point: Array in props.wave:
			now[int(point[0])].y -= swell * point[1] * (sin(theta + point[2]) + lift)
		surface.set_points(world * now)

	## What the drawing needs, under the same name as for elastic platforms.
	var now: PackedVector2Array:
		get: return surface.points

	func _change() -> void:
		if took("in_start"):
			rising = true
			change = 0
		if took("in_reverse"):
			rising = false
			change = 0
		if change < 0:
			return
		change += 1
		var part := func(frames: float) -> float:
			var u := 0.5 * (1.0 - cos(PI * minf(1.0, change / maxf(2.0 * frames, 1.0))))
			return u if rising else 1.0 - u
		swell = lerpf(props.depth_init_rate, props.depth_end_rate, part.call(props.depth_delay))
		pace = 4.0 * PI * lerpf(1.0 / props.cycle_time, 1.0 / props.ctime_end, part.call(props.ctime_delay))


## Platforms that give way as a whole: shared contact rule of section 6.1.
class Floating extends StageNode:
	var surface := Surface.new()
	var push := Vector2.ZERO
	var rest := Vector2.ZERO
	var weight := 1.0

	func setup(data: Dictionary) -> void:
		if not data.has("mesh"):
			return
		rest = pos
		moves = true
		surface.node = self
		surface.load_mesh(data.mesh)
		surface.rate = props.get("velocity_rate", 0.9)
		surface.keep = 0.97
		surface.share = _share
		surface.on_contact = _contact
		surface.follow(world, true)
		stage.surfaces.append(surface)
		stage.updated.append(self)

	func _share(units: int) -> float:
		return minf(1.0, 0.15 * pow(units, 0.25))

	func _contact(b: ReferenceBlob, _i: int, fix: Vector2, _v: Vector2, _s: int) -> void:
		push -= fix * _share(b.units) * weight
		surface.pushes.clear()


## kenban: piano keys. Section 6.2.
class Key extends Floating:
	var down := 0.0        ## Offset along the key's own upward axis; never above 0.
	var down_before := 0.0
	var pressed := false

	func update() -> void:
		weight = 0.8
		var local := world.affine_inverse().basis_xform(push.limit_length(3.0))
		push = Vector2.ZERO
		down = minf(0.0, down - local.y)
		var next := down + 0.9 * (down - down_before)
		down_before = down
		down = minf(0.0, next - next * 0.015)
		pos = rest + Vector2(0, -down).rotated(rot)
		if not pressed and down < -props.depth:
			pressed = true
			fire("out_push")
		elif pressed and down > -props.depth / 4.0:
			pressed = false
			fire("out_release")


## drum. Section 6.3.
class Drum extends Floating:
	var offset := Vector2.ZERO
	var offset_before := Vector2.ZERO

	func update() -> void:
		weight = 0.15
		offset += push.limit_length(2.0)
		push = Vector2.ZERO
		var next := offset + (offset - offset_before) * 0.975
		offset_before = offset
		var d := next - Vector2(0, -0.1)
		offset = next + d * (0.05 * (0.1 / maxf(d.length(), 0.0001) - 1.0))
		pos = rest + offset


## bumper. Section 6.4.
class Bumper extends StageNode:
	var surface := Surface.new()
	var timer := 0
	var size := Vector2.ONE
	var hit: ReferenceBlob

	func setup(data: Dictionary) -> void:
		if not data.has("mesh"):
			return
		size = scale
		moves = true
		surface.node = self
		surface.load_mesh(data.mesh)
		surface.rate = 0.9                 # Its growing edge drags along. Measured in 3-1.
		surface.follow(world, true)
		surface.on_contact = _contact
		stage.surfaces.append(surface)
		stage.updated.append(self)

	func _contact(b: ReferenceBlob, _i: int, _fix: Vector2, _v: Vector2, _s: int) -> void:
		if timer <= 10:
			hit = b

	func update() -> void:
		if hit:
			if hit.is_ball:
				for ball in stage.balls:
					if ball.body == hit:
						ball.kick = (hit.core - world.origin).normalized() * 7.5 * float(props.strength)
			elif stage.sim.blobs.has(hit):
				hit.shove((hit.core - world.origin).normalized() * 7.5 * float(props.strength))
			hit = null
			timer = 15
			scale = size * 1.3
		elif timer > 0:
			timer -= 1
			var p := 1.0 - timer / 15.0
			var grow := 0.5 - 0.5 * sin(PI / 2.0 * (1.0 - 2.0 * p)) if p < 0.5 else 0.5 + 0.5 * sin(PI * (p - 0.5))
			scale = size * (lerpf(props.get("max_scale", 0.3), 1.0, grow) if timer > 0 else 1.0)
		surface.counts_as_ground = timer > 10
