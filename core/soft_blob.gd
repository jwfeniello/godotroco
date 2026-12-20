class_name SoftBlob
extends RefCounted
## One deformable body: a ring of equal masses joined by perimeter springs, held
## open by area pressure and pulled towards a round rest shape. Springs are solved
## implicitly (XPBD), so a spring constant keeps its meaning but cannot blow up.

var params: BlobParams
var id := 0
var units := 1
var pos := PackedVector2Array()
var prev := PackedVector2Array()
var vel := PackedVector2Array()
var dirs := PackedVector2Array()   ## Unit circle; the rest shape is dirs * rest_radius.
var rest_area := 0.0
var rest_radius := 0.0             ## Circumradius of the rest polygon.
var rest_edge := 0.0
var area_scale := 1.0              ## Temporary factor on rest area; eases to 1.
var inv_point_mass := 1.0
var centroid := Vector2.ZERO
var angle := 0.0
var bounds := Rect2()
var squash := 0.0
var external_accel := Vector2.ZERO
var merge_wait := 0.0
var air_time := 1.0                ## Time since ground contact; 0 while grounded.
var ground_normal := Vector2.UP
var contact_normal := Vector2.ZERO


func _init(p: BlobParams, unit_count: int) -> void:
	params = p
	units = unit_count
	var n := p.points_for(units)
	rest_area = p.unit_area() * units
	rest_radius = sqrt(2.0 * rest_area / (n * sin(TAU / n)))
	rest_edge = 2.0 * rest_radius * sin(PI / n)
	inv_point_mass = float(n) / units
	pos.resize(n); prev.resize(n); vel.resize(n); dirs.resize(n)
	for i in n:
		dirs[i] = Vector2.from_angle(TAU * i / n)


func place_circle(center: Vector2, velocity: Vector2, scale := 1.0, spin_angle := 0.0) -> void:
	for i in pos.size():
		pos[i] = center + dirs[i].rotated(spin_angle) * rest_radius * scale
	vel.fill(velocity)
	area_scale = scale * scale
	refresh()


## Fills this ring with the outline of `shapes` as seen from `center`.
func place_union(center: Vector2, shapes: Array[PackedVector2Array], velocity: Vector2, spin_angle: float) -> void:
	for i in pos.size():
		var dir := dirs[i].rotated(spin_angle)
		pos[i] = center + dir * maxf(radial_extent(center, dir, shapes), rest_radius * 0.3)
	vel.fill(velocity)
	area_scale = clampf(area() / rest_area, 0.4, 1.4)
	refresh()


static func radial_extent(center: Vector2, dir: Vector2, shapes: Array[PackedVector2Array]) -> float:
	var best := 0.0
	for shape in shapes:
		var n := shape.size()
		for i in n:
			var a := shape[i] - center
			var e := shape[(i + 1) % n] - shape[i]
			var den := dir.cross(e)
			if absf(den) < 0.000001:
				continue
			var s := a.cross(dir) / den
			if s >= 0.0 and s <= 1.0:
				best = maxf(best, a.cross(e) / den)
	return best


func area() -> float:
	var total := 0.0
	var n := pos.size()
	for i in n:
		total += (pos[i] - centroid).cross(pos[(i + 1) % n] - centroid)
	return total * 0.5


func velocity() -> Vector2:
	var sum := Vector2.ZERO
	for v in vel:
		sum += v
	return sum / vel.size()


func momentum() -> Vector2:
	return velocity() * units


func add_velocity(dv: Vector2) -> void:
	for i in vel.size():
		vel[i] += dv


func is_grounded(_up := Vector2.UP) -> bool:
	return air_time <= params.coyote_time


func touch(normal: Vector2, up: Vector2, ground_min: float) -> void:
	contact_normal = normal
	if normal.dot(up) > ground_min:
		air_time = 0.0
		ground_normal = normal


func refresh() -> void:
	var sum := Vector2.ZERO
	var lo := pos[0]
	var hi := pos[0]
	for q in pos:
		sum += q
		lo = lo.min(q)
		hi = hi.max(q)
	centroid = sum / pos.size()
	bounds = Rect2(lo, hi - lo)


func integrate(h: float, accel: Vector2) -> void:
	var dv := (accel + external_accel) * h
	var keep := exp(-params.damping * h)
	prev = pos.duplicate()
	for i in pos.size():
		pos[i] += (vel[i] + dv) * keep * h


func solve(h: float, up: Vector2) -> void:
	var n := pos.size()
	var p := pos
	# Perimeter springs.
	var w := inv_point_mass
	var edge_alpha := 1.0 / (params.edge_stiffness * h * h)
	var edge_gain := 1.0 / (2.0 * w + edge_alpha) * w
	var rest := rest_edge * sqrt(area_scale)
	for i in n:
		var j := i + 1 if i + 1 < n else 0
		var d := p[j] - p[i]
		var length := d.length()
		if length > 0.0001:
			var corr := d * ((length - rest) / length * edge_gain)
			p[i] += corr
			p[j] -= corr
	# Area pressure. The gradient for each point is half the chord of its neighbours.
	var sum := Vector2.ZERO
	for q in p:
		sum += q
	var c := sum / n
	var twice_area := 0.0
	var grad2 := 0.0
	for i in n:
		var a := p[i - 1]
		var b := p[i + 1 if i + 1 < n else 0]
		twice_area += (p[i] - c).cross(b - c)
		grad2 += (b - a).length_squared() * 0.25
	var area_error := twice_area * 0.5 - rest_area * area_scale
	var lambda := -area_error / (w * grad2 + 1.0 / (params.area_stiffness * h * h))
	var old := p.duplicate()
	for i in n:
		var chord := old[i + 1 if i + 1 < n else 0] - old[i - 1]
		p[i] += Vector2(chord.y, -chord.x) * (0.5 * lambda * w)
	# Round rest shape: best-fit rotation, then a partial pull to each goal.
	var sin_sum := 0.0
	var cos_sum := 0.0
	for i in n:
		var r := p[i] - c
		sin_sum += dirs[i].cross(r)
		cos_sum += dirs[i].dot(r)
	angle = atan2(sin_sum, cos_sum)
	var axis := Vector2.from_angle(angle) * rest_radius * sqrt(area_scale)
	var perp := axis.orthogonal() * -1.0
	var pull := 1.0 - exp(-params.shape_rate * h)
	var tall := 1.0 - squash
	for i in n:
		var goal := axis * dirs[i].x + perp * dirs[i].y
		if squash > 0.0:
			var along := goal.dot(up)
			goal = (goal - up * along) / tall + up * along * tall
		p[i] += (c + goal - p[i]) * pull
	pos = p


## Damps wobble without touching travel or spin, and settles blobs that barely move.
func damp_wobble(dt: float) -> void:
	var mean := velocity()
	var spin := 0.0
	var inertia := 0.0
	for i in pos.size():
		var r := pos[i] - centroid
		spin += r.cross(vel[i] - mean)
		inertia += r.length_squared()
	spin /= maxf(inertia, 0.0001)
	var blend := 1.0 - exp(-params.wobble_damping * dt)
	# Rolling resistance. Without it the ring rocks on its flat edges for seconds.
	var slow := air_time == 0.0 and mean.length() < params.settle_speed
	var keep := exp(-params.settle_damping * dt) if slow else 1.0
	for i in pos.size():
		var r := pos[i] - centroid
		var rigid := mean + Vector2(-r.y, r.x) * spin
		vel[i] = (vel[i] + (rigid - vel[i]) * blend) * keep


func finish(h: float) -> void:
	var inv := 1.0 / h
	var limit := params.max_speed
	for i in pos.size():
		var v := (pos[i] - prev[i]) * inv
		if v.length_squared() > limit * limit:
			v = v.normalized() * limit
		vel[i] = v
	refresh()
