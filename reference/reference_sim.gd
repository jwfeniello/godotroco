class_name ReferenceSim
extends BlobSim
## A second solver that follows docs/PHYSICS_SPEC.md (facts only; see docs/CLEANROOM.md),
## for comparison with BlobSim. World units, 60 steps per second, one step per tick.
## Places where the reference has no answer are marked ASSUMPTION.

const KEEP := 0.975
const GRAVITY := 0.098
const JUMP_LIMIT := 1.6289
const JUMP_SCALE := 2.7278
const DEFAULT_FRICTION := 0.6005
const BLOB_FRICTION := 0.6031
## Idle expressions by mood: low, middling, high. SCENERY_SPEC 4.5.
const FIDGETS := [["kyoro", "kyoro", "kyoro", "talknorm", "talkfine", "sigh"],
	["kyoro", "kyoro", "kyoro", "talknorm", "sleepstart", "kusukusu"],
	["kyoro", "kyoro", "kyoro", "talkfine", "laugh", "hanauta", "kusukusu"]]
const MAX_BODIES := 30
const STRAY_LIFE := 301
const SPLIT_DELAY := 0       ## Measured: a tap acts one step later than tilt and jump do.
const WINDUP_STEPS := 29     ## Measured.
const CELL := 24.0

var objects: StageObjects     ## Optional: everything in a stage that is not fixed ground.
var default_friction := DEFAULT_FRICTION
var world_turn := 0.0         ## Scripted roll of the world, in radians.
var _a := PackedVector2Array()
var _t := PackedVector2Array()
var _len := PackedFloat32Array()
var _mu := PackedFloat32Array()
var _sticky := PackedInt32Array()
var _cells := {}
var _lo := PackedVector2Array()
var _hi := PackedVector2Array()
var order := ContactOrder.new()
var _rank := PackedInt32Array()          ## Segment -> its turn in contacts. Empty: to be worked out.
var _by_rank := PackedInt32Array()
var _gravity := Vector2(0, GRAVITY)
var _jump := -1.0
var _button_ticks := 0
var _button := false
var released_jump := false     ## In this step.
var tapped := false            ## The split button was tapped in this step.
var _split_in := -1          ## Steps until a tapped split begins.
var idle_enabled := true  ## Blobs left alone stand up, wander and fidget.
var begun := true         ## False before a stage has started.
signal cheered(b: ReferenceBlob)
var mood := 0             ## 0 to 100; good events raise it.
var _rng := RandomNumberGenerator.new()
var _slot_kinds := {}         ## Slot -> whether its last body was a stray one.
var _leaving := {}            ## Slots given up in this step.


func is_wall_between(from: Vector2, to: Vector2) -> bool:
	return _blocked(from, to)


## An enemy eats one unit; the rest carries on as a smaller body.
func swallow_unit(b: ReferenceBlob) -> void:
	take_units(b, 1)


## Removes some units. The rest carries on as a new body, which is returned if there is any.
func take_units(b: ReferenceBlob, count: int) -> ReferenceBlob:
	_release(b)
	_remove(b)
	var rest: ReferenceBlob = null
	if b.units > count:
		rest = ReferenceBlob.new(params, b.units - count)
		rest.place(b.core, b.velocity() / 60.0, 0.6)
		_add(rest)
	mood = maxi(0, mood - 10)
	return rest


## Away from gravity, tilt and any scripted turn of the world included.
func up() -> Vector2:
	return Vector2.UP.rotated(-tilt - world_turn)


## Up without the player's tilt: the direction of a jump.
func level_up() -> Vector2:
	return Vector2.UP.rotated(-world_turn)


func gravity_now() -> Vector2:
	return _gravity


func clear_terrain() -> void:
	_a.clear(); _t.clear(); _len.clear(); _mu.clear(); _sticky.clear(); _cells.clear()
	_lo.clear(); _hi.clear(); _rank.clear()


## Solid is to the right of travel from `a` to `b`, as seen on screen.
func add_segment(a: Vector2, b: Vector2, friction: float, sticky := 0) -> void:
	var length := a.distance_to(b)
	if length < 0.000001:
		return
	var id := _a.size()
	_a.append(a)
	_t.append((b - a) / length)
	_len.append(length)
	_mu.append(default_friction if friction < -9999.0 else friction)
	_sticky.append(sticky)
	_lo.append(a.min(b))
	_hi.append(a.max(b))
	_rank.clear()
	var lo := (a.min(b) / CELL).floor()
	var hi := (a.max(b) / CELL).floor()
	for y in range(int(lo.y), int(hi.y) + 1):
		for x in range(int(lo.x), int(hi.x) + 1):
			var key := TerrainIndex.cell_key(x, y)
			if not _cells.has(key):
				_cells[key] = PackedInt32Array()
			_cells[key].append(id)


func _near(box: Rect2) -> PackedInt32Array:
	var seen := {}
	var lo := (box.position / CELL).floor()
	var hi := (box.end / CELL).floor()
	for y in range(int(lo.y), int(hi.y) + 1):
		for x in range(int(lo.x), int(hi.x) + 1):
			var found = _cells.get(TerrainIndex.cell_key(x, y))
			if found != null:
				for id: int in found:
					seen[id] = true
	return PackedInt32Array(seen.keys())


func _rank_segments() -> void:
	var keys := PackedInt64Array()
	for id in _a.size():
		keys.append((order.place(_lo[id], _hi[id]) << 32) + _a.size() - id)     # Newest first in a node.
	keys.sort()
	_rank.resize(_a.size())
	_by_rank.resize(_a.size())
	for turn in keys.size():
		var id := _a.size() - (keys[turn] & 0xffffffff)
		_by_rank[turn] = id
		_rank[id] = turn


## Bodies live in 30 numbered slots, and a new one takes the lowest free slot. One that replaces
## others in the same step is made before they go. Section 4.3.1.
func _add(b: SoftBlob) -> SoftBlob:
	var body: ReferenceBlob = b
	var taken := _leaving.duplicate()
	for o: ReferenceBlob in blobs:
		taken[o.slot] = true
	body.slot = 0
	while taken.has(body.slot):
		body.slot += 1
	# A slot never used by this kind of body makes it turn towards the world's origin once.
	body.turns_to_origin = _slot_kinds.get(body.slot) != body.stray
	_slot_kinds[body.slot] = body.stray
	return super(b)


## Takes a body out of the stage for good, as scenes do.
func dismiss(b: ReferenceBlob) -> void:
	if blobs.has(b):
		_remove(b)


func _remove(b: SoftBlob) -> void:
	blobs.erase(b)
	_leaving[(b as ReferenceBlob).slot] = true


func spawn(center: Vector2, units := 1, velocity := Vector2.ZERO) -> SoftBlob:
	var b := ReferenceBlob.new(params, clampi(units, 1, params.max_units))
	b.place(center, velocity / 60.0)
	return _add(b)


## Queued: it is applied inside the step, against the previous step's contacts.
func jump(strength: float) -> int:
	_jump = strength
	var count := 0
	for b in blobs:
		count += int(b.is_grounded(level_up()))
	return count


## The single split / gather button, once per tick. A tap under 12 ticks splits;
## holding for 12 or more gathers for as long as it is held.
func split_button(down: bool) -> void:
	tapped = false
	if down:
		_button_ticks += 1
	elif _button and _button_ticks < 12:
		_split_in = SPLIT_DELAY
		tapped = true
	if not down:
		_button_ticks = 0
	_button = down
	merging = _button_ticks >= 12


func split_all() -> void:
	for b: ReferenceBlob in blobs:
		if b.units > 1 and b.windup < 0 and not b.stray and b.carried_by == null and b.held_by == null:
			b.windup = 0


func grow(b: SoftBlob, extra := 1) -> SoftBlob:
	var pending := 0
	for o: ReferenceBlob in blobs:
		pending += o.growth
	if total_units() + pending + extra <= params.max_units:
		(b as ReferenceBlob).growth += extra
		(b as ReferenceBlob).growth_wait = 89     # Measured in 1-2, 2-2 and 2-3: 89 steps after the gulp.
		# Measured in five stages: with a fruit the gulp moves the body in this very step, with a berry in the next.
		(b as ReferenceBlob).ate = true
		(b as ReferenceBlob).gulps_now = true
	return b


func step(_dt: float) -> void:
	_leaving.clear()
	for b: ReferenceBlob in blobs:
		b.age += 1
		b.last_centroid = b.centroid
		b.tick_clip()
		b.advance(_gravity)
		if b.tickled > 0:
			_wobble(b)
		b.refresh()                # Enemies and zones look at where it is now.
	var gravity_used := _gravity
	_gravity = up() * -GRAVITY
	for b: ReferenceBlob in blobs.duplicate():
		if b.windup >= 0:
			_wind_up(b)
		elif b.growth > 0:
			b.growth_wait -= 1
			if b.growth_wait <= 0:
				_grow_now(b, gravity_used)
	var jump_now := _jump
	released_jump = _jump >= 0.0
	if _jump >= 0.0:
		for b: ReferenceBlob in blobs:
			_jump_one(b)
		_jump = -1.0
	if _split_in >= 0:
		_split_in -= 1
		if _split_in < 0:
			split_all()
	if objects:
		objects.update()
		for ball in objects.balls:
			ball.move(jump_now)
	for b: ReferenceBlob in blobs:
		if b.turns_to_origin:
			b.turns_to_origin = false
			b.refresh()
			b.unturned = b.pos.duplicate()
			_turn_top(b, -b.core, 0.1, b.core)
		elif b.rope_near != Vector2.INF and b.rope == null:
			_turn_top(b, b.rope_near - b.core, 0.1, b.core)
		b.unfold()
		_affect(b)
		if b.tickled > 0:
			_tickle(b)
		_rolling_assist(b)
		_behave(b)
		_express(b)
	var old_centers := {}
	for b: ReferenceBlob in blobs:
		old_centers[b.id] = b.core
		b.refresh()
		b.core = b.centroid
		b.zone_box = b.bounds
		for q in b.prev:
			b.zone_box = b.zone_box.expand(q)
		b.air_time = 0.0 if b.contacts > 0 else b.air_time + 1.0 / 60.0
		b.clear_contacts()
	if objects and objects.balls:
		_collide_balls(old_centers)
	var touching := _collide_bodies(old_centers)
	for b: ReferenceBlob in blobs:
		b.unturned = PackedVector2Array()
		b.boxed_at = b.pos.duplicate()
	for b: ReferenceBlob in blobs:
		if b.ghost:
			b.sync()
			continue
		if objects:
			b.in_gust = false
			b.wet = false
			if objects.ropes:
				objects.find_rope(b)
			objects.push_in_zones(b)
			b.gust_ticks = b.gust_ticks + 1 if b.in_gust else 0
			objects.collide(b, old_centers[b.id])
		_collide_terrain(b, old_centers[b.id])
		b.solid_push = b.contact_sum
		b.water = null
		b.water_factor = 1.0
		if objects:
			for pool in objects.waters:
				pool.test(b, old_centers[b.id])
		if b.water:
			b.extra_support = true
		if b.extra_support:
			b.contacts += 1
			b.contact_sum += level_up()
		b.limit_shape()
		if objects == null or objects.view.intersects(b.bounds):
			b.lean()
		b.sync()
	_finish_step(touching)


func _jump_one(b: ReferenceBlob) -> void:
	if b.stray or b.tickled > 0:
		return
	if b.held_by is StageTypes.Hand:
		return
	if b.held_by is StageCharacters.Character:
		b.held_by.jump_released(b)
		return
	if b.clinging:
		Clinging.let_go(b)
	if b.rope:
		b.rope.let_go(b)
		jumped.emit(b, _jump)
		return
	if b.bounce_count > b.contacts:
		# A bouncy surface replaces the jump; the charge does not matter (section 4.2).
		# The open side is to the left of travel on screen, hence the sign.
		if b.bounce_along.cross(b.bounce_pull) < 0.0:
			var dv := b.bounce_pull * 2.73 / b.bounce_count
			b.shove(dv.normalized() * clampf(dv.length(), b.bounce_by.slowest(), b.bounce_by.fastest()))
			b.end_mode()
			jumped.emit(b, _jump)
	elif b.is_grounded(level_up()):
		var facing := b.contact_sum.normalized().dot(level_up())
		var power := _jump * (0.3 if b.water else 1.0) * (0.6 if b.clingers else 1.0)
		b.shove(level_up() * minf(JUMP_LIMIT, power * JUMP_LIMIT * facing) * JUMP_SCALE)
		b.end_mode()
		jumped.emit(b, _jump)


## Helpless laughing: it bounces about on its own. OBJECTS_SPEC 15.4.
func _tickle(b: ReferenceBlob) -> void:
	b.tickled -= 1
	if b.contacts > 0 and b.thrown_up > 1:
		var side := up().orthogonal() * (1.0 if _rng.randf() < 0.5 else -1.0)
		b.shove(b.contact_sum.normalized() * 2.05 + side)


## In the air a tickled blob is squashed anew in every step: its points keep their directions from the last
## centre, but stand at R, R + a, R, R - a and so on. Speeds stay. Measured in the running game.
func _wobble(b: ReferenceBlob) -> void:
	b.thrown_up += 1
	if b.contacts > 0 or b.thrown_up < 2:
		return
	var a := roll("wobble", -2.0, 2.0)
	for i in b.pos.size():
		var to := b.last_centroid + (b.pos[i] - b.last_centroid).normalized() * (b.rest_radius + a * cos(i * PI / 2.0))
		b.prev[i] += to - b.pos[i]
		b.pos[i] = to


## Gusts, winds, streams and areas.
func _affect(b: ReferenceBlob) -> void:
	if b.led_by_zone:
		b.led = false
		b.led_by_zone = false
	b.staying = 0
	b.curious = false
	b.extra_support = false
	b.gravity_scale = 1.0          # A rope or, later in the step, a gravity box may change it.
	b.loses_speed = true
	b.stretch = 2.5
	for key: String in b.wind_locks.keys():
		b.wind_locks[key] -= 1
		if b.wind_locks[key] <= 0:
			b.wind_locks.erase(key)
	if objects:
		objects.affect(b)
	_swim(b)
	Clinging.step(self, b)


## PHYSICS_SPEC 5.5 and OBJECTS_SPEC 13.4.
func _swim(b: ReferenceBlob) -> void:
	b.swim_ticks = maxi(0, b.swim_ticks - 1)
	b.swim_lock = maxi(0, b.swim_lock - 1)
	if b.swim_ticks == 0:
		if b.mode == ReferenceBlob.Mode.SWIM:
			b.end_mode()
		return
	if b.mode != ReferenceBlob.Mode.SWIM:
		b.end_mode()
		b.mode = ReferenceBlob.Mode.SWIM
		return                     # The step of the switch does nothing else. PHYSICS_SPEC 1.10, measured in 4-8.
	_right_itself(b, up(), 0.1)
	if merging and blobs.size() > 1:
		var to := Vector2.ZERO
		for o in blobs:
			to += o.centroid * o.units / total_units()
		b.shove((to - b.core).limit_length(1.0) * 0.05)
	if absf(tilt) < StageWater.Water.SWIM_TILT - 0.0001 or b.swim_lock > 0:
		return
	# Sideways on screen, towards where gravity pulls: turned with the world.
	var side := up().orthogonal()
	b.shove((side if side.dot(_gravity) > 0.0 else -side) * 0.05)
	if b.water and b.swim_ticks >= 60 and b.solid_push.length() > 0.0 and b.water.props.jump_out_power > 0.0:
		b.shove(level_up() * float(b.water.props.jump_out_power))
		b.swim_lock = 120


## A sticky contact, or any solid, that the line from `from` to `to` meets first.
## Returns [null or surface, segment, place along it, sticky number], or nothing.
func cast(from: Vector2, to: Vector2) -> Array:
	var best := INF
	var out := []
	for id in _near(Rect2(from, Vector2.ZERO).expand(to)):
		var hit: Variant = Geometry2D.segment_intersects_segment(from, to, _a[id], _a[id] + _t[id] * _len[id])
		if hit != null and from.distance_squared_to(hit) < best:
			best = from.distance_squared_to(hit)
			out = [null, id, _t[id].dot(hit - _a[id]), _sticky[id]]
	if objects:
		for s in objects.surfaces:
			if not s.touches(Rect2(from, Vector2.ZERO).expand(to)):
				continue
			for k in s.seg_a.size():
				var p := s.points[s.seg_a[k]]
				var hit: Variant = Geometry2D.segment_intersects_segment(from, to, p, s.points[s.seg_b[k]])
				if hit != null and from.distance_squared_to(hit) < best:
					best = from.distance_squared_to(hit)
					out = [s, k, p.distance_to(hit), s.sticky[k]]
	return out


func point_on(id: int, along: float) -> Vector2:
	return _a[id] + _t[id] * along


func direction_on(id: int) -> Vector2:
	return _t[id]


func _finish_step(touching: Array) -> void:
	# New pieces appear at the end of a step, so the next one already moves them.
	for b: ReferenceBlob in blobs.duplicate():
		if b.windup >= WINDUP_STEPS:
			b.windup = -1
			if b.shed > 0:
				_shed(b)
			else:
				split_blob(b, b.units)
		elif b.split_into > 1:
			split_blob(b, b.split_into)
		b.split_into = 0
		if b.stray and b.age > STRAY_LIFE:
			_remove(b)
	for pair: Array in touching:
		var a: ReferenceBlob = pair[0]
		var b: ReferenceBlob = pair[1]
		var loose := a.stray != b.stray
		if (loose or (merging and not a.stray)) and a.carried_by == null and b.carried_by == null and a.held_by == null and b.held_by == null and blobs.has(a) and blobs.has(b):
			merge_blobs(a, b)
	if objects:
		objects.after_step()


## A spike or bite: some units come loose and everything is thrown back (section 12.1).
func hurt(b: ReferenceBlob, from: Vector2) -> void:
	# A hit from the body's own centre, as by a shot, loosens units without throwing them.
	var away := (b.core - from).normalized()
	if b.stray:
		b.shove(away * JUMP_SCALE)
		return
	var lost := maxi(1, b.units >> 2)
	if blobs.size() + lost > MAX_BODIES:
		return
	_release(b)
	_remove(b)
	if b.units > lost:
		var rest := ReferenceBlob.new(params, b.units - lost)
		rest.place(b.core, away * JUMP_SCALE, 0.5)
		_add(rest)
	var spots := _free_spots(b, lost, [0.8, 0.4, 0.2], false)
	for i in lost:
		var loose := ReferenceBlob.new(params, 1)
		loose.stray = true
		loose.place(spots[i], away * JUMP_SCALE * 2.0, 0.5)
		_add(loose)
	mood = maxi(0, mood - 10)


## Section 1.8. A blob that has rolled for a while gets firmer and is nudged along.
## Stiffness areas take over while inside, and freeze the counters.
func _rolling_assist(b: ReferenceBlob) -> void:
	if b.grip > 0.0:
		b.assist = b.grip
		return
	var ordinary := b.mode == ReferenceBlob.Mode.NONE and not b.curious and b.rope == null      # Measured on ropes.
	if ordinary and not b.was_ordinary:
		b.rolled = 0
		b.not_rolled = 0
	elif not ordinary and b.was_ordinary and not b.in_stiff_area:
		b.assist = 1.0
	b.was_ordinary = ordinary
	b.in_stiff_area = false
	if not ordinary:
		return
	if objects:
		objects.stiffen(b)
	if b.in_stiff_area:
		return
	var n := b.pos.size()
	var mean := b.velocity() / 60.0
	var tangent := (b.pos[0] - b.core).normalized().orthogonal() * -1.0
	var spin := (b.pos[0] - b.prev[0] - mean).dot(tangent)
	if b.gripped and mean.length_squared() > 0.3 and absf(spin) > 0.25:
		b.rolled += 1
		b.not_rolled = 0
	else:
		b.not_rolled += 1
		if b.not_rolled >= 17:
			b.rolled = 0
			b.assist = 1.0
	if b.rolled >= 151:
		b.assist = 1.0 + 18.0 * (clampf(absf(spin), 0.25, 0.75) - 0.25)
		for k in 4:
			var i := k * (n >> 2)
			b.pos[i] += (b.pos[i] - b.core).normalized().orthogonal() * -signf(spin) * 0.02 * b.assist


## Standing up, gather hops and idling: section 4.7.
func _behave(b: ReferenceBlob) -> void:
	var u := up()
	var eats := b.busy and b.was_busy          # From the step after the bite.
	b.was_busy = b.busy
	if b.windup >= 0 or b.stray or b.carried_by != null or b.held_by is StageCharacters.Character or b.held_by is StageTypes.Hand or b.tickled > 0:
		b.end_mode()
		return
	if b.mode == ReferenceBlob.Mode.SWIM:
		return
	if b.clinging or b.rope:
		b.end_mode()
		return
	if b.mode != ReferenceBlob.Mode.NONE and b.was_knocked(u) and b.staying < 2:
		b.end_mode()
	if merging or b.led:
		if b.mode != ReferenceBlob.Mode.GATHER and (b.led or b.is_supported(u)):      # A hop zone works at once.
			var feet := b.planted.duplicate()
			var stood := b.stays and b.phase == ReferenceBlob.Phase.PLANTED
			b.end_mode()
			b.mode = ReferenceBlob.Mode.GATHER
			if stood:                      # After the wait for a song it hops from where it stands.
				b.planted = feet
				b.phase_ticks = 0
	elif b.mode == ReferenceBlob.Mode.GATHER:
		b.end_mode()
	if b.staying == 1 and b.mode in [ReferenceBlob.Mode.STAND, ReferenceBlob.Mode.WANDER, ReferenceBlob.Mode.FIDGET]:
		b.end_mode()
	# With a berry or at a bush it stands up and plants its feet too, 61 steps after the bite. Measured in 1-7.
	elif (b.staying >= 2 or b.waiting or eats) and b.mode != ReferenceBlob.Mode.GATHER and not b.stays:
		# OBJECTS_SPEC 16.1 and 15.12. It straightens up with a start, unless it only waits for a song.
		var was_idle := b.mode != ReferenceBlob.Mode.NONE
		if b.staying >= 2 and not was_idle and b.is_supported(u) and absf((b.pos[0] - b.core).angle_to(u)) > deg_to_rad(11.5):
			for i in b.pos.size():
				if i * 4 < b.pos.size() or i * 4 > 3 * b.pos.size():
					b.pos[i] += u * 4.0
		b.end_mode()
		b.mode = ReferenceBlob.Mode.FIDGET
		b.stays = true
		b.gazing = b.staying == 3
		b.phase = ReferenceBlob.Phase.SETTLE
		b.phase_ticks = 0 if was_idle or b.waiting or b.busy else 60
		b.eating = eats
		if eats and b.eaten_planted:
			# Planted at the end of an earlier meal: it plants again at once, with no righting.
			b.phase = ReferenceBlob.Phase.PLANTED
			b.phase_ticks = 0
			_plant(b, u, true)
	elif b.stays and b.staying < 2 and not b.waiting and not b.busy:
		if b.eating:
			b.eaten_planted = b.phase == ReferenceBlob.Phase.PLANTED
			b.eating = false
		b.end_mode()
	if b.stays:
		b.mode_ticks = 600
	if b.mode == ReferenceBlob.Mode.NONE and not begun and blobs.size() == 1:
		# Before the stage begins it always stands, and sooner (PHYSICS_SPEC 4.7).
		b.still_ticks = b.still_ticks + 1 if (b.velocity() / 60.0).length_squared() < 0.1 else 0
		if b.still_ticks >= 11 and b.is_supported(u):
			b.mode = ReferenceBlob.Mode.STAND
			b.mode_ticks = 600
			b.phase = ReferenceBlob.Phase.SETTLE
			b.phase_ticks = 40
		return
	if b.mode == ReferenceBlob.Mode.NONE:
		b.still_ticks = b.still_ticks + 1 if (b.velocity() / 60.0).length_squared() < 0.01 else 0
		if idle_enabled and b.staying == 0 and b.still_ticks >= 61 and b.is_supported(u):
			_choose_idle(b)
		return
	if b.mode != ReferenceBlob.Mode.GATHER:
		b.mode_ticks -= 1
	_cycle(b, u)


## Chooses the face clip for what a body does. SCENERY_SPEC 4.5.
func _express(b: ReferenceBlob) -> void:
	if b.expression:
		if b.clip != b.expression:
			b.play(b.expression)
		return
	if b.windup >= 0:
		if b.clip != "waaa":
			b.play("waaa", 30)
		return
	if b.ate:
		b.ate = false
		b.play("eat", 90)
		if b.gulps_now:
			b.gulps_now = false
			b.clip_tick = 1.0
			b.drawn_clip = ""           # Measured: a fruit gulp already moves the body in this step (988 against 987 without).
	if b.mode == ReferenceBlob.Mode.SWIM:
		var fast := absf(tilt) >= StageWater.Water.SWIM_TILT - 0.0001     # 20 degrees itself counts. Measured in 4-8.
		b.mirrored = fast and tilt < 0.0
		if b.clip_mode == ReferenceBlob.Mode.SWIM and b.clip != ("swim" if fast else "swimcenter"):     # From the step after the switch.
			b.play("swim" if fast else "swimcenter")
	elif b.mode != b.clip_mode and not b.busy:
		b.mirrored = b.mode == ReferenceBlob.Mode.WANDER and b.wander < 0
		match b.mode:
			ReferenceBlob.Mode.GATHER: b.play("call")
			ReferenceBlob.Mode.STAND: b.play("stay")
			ReferenceBlob.Mode.WANDER: b.play("right")
			ReferenceBlob.Mode.FIDGET when b.waiting or b.gazing:
				b.play("hakken")           # "Found it!" Measured: no other clip leaves the body alone like this.
			ReferenceBlob.Mode.FIDGET:
				var pick: String = FIDGETS[0 if mood <= 30 else (1 if mood <= 89 else 2)].pick_random()
				if pick == "sleepstart":
					b.play(pick, 120, "sleeploop")
				else:
					b.play(pick)
			_: b.play("oh")
	b.clip_mode = b.mode


func _choose_idle(b: ReferenceBlob) -> void:
	b.activities += 1
	# A lone larger blob sheds some units after two other activities.
	if blobs.size() == 1 and b.units >= 2 and b.activities > 2 and mood <= 30 and _rng.randi_range(0, 3) == 0:
		b.activities = 0
		b.shed = _rng.randi_range(1, maxi(1, b.units >> 1))
		b.windup = 0
		return
	if objects and blobs.size() > 1 and b.activities > 2 and mood <= 30 and _rng.randi_range(0, 3) == 0 and objects.start_chat(b):
		b.activities = 0
		return
	b.mode = [ReferenceBlob.Mode.STAND, ReferenceBlob.Mode.WANDER, ReferenceBlob.Mode.FIDGET][_rng.randi_range(0, 2)]
	b.mode_ticks = _rng.randi_range(120, 300) if b.mode == ReferenceBlob.Mode.FIDGET else _rng.randi_range(300, 599)
	b.phase = ReferenceBlob.Phase.SETTLE
	b.phase_ticks = 0
	b.wander_turn = 0.0
	b.wander = _rng.randi_range(1, 4) * (-1 if _group_side(b) < 0.0 else 1)


## Where the group is, seen along the ground: negative is left, 0 for a lone blob.
func _group_side(b: ReferenceBlob) -> float:
	if blobs.size() < 2:
		return 0.0
	var middle := Vector2.ZERO
	for o in blobs:
		middle += o.centroid * o.units / total_units()
	var to := middle - b.centroid
	return -up().orthogonal().dot(to.normalized()) if to.length() > 0.01 else 0.0


func _cycle(b: ReferenceBlob, u: Vector2) -> void:
	var idle := b.mode != ReferenceBlob.Mode.GATHER
	var pause := 30 if b.mode == ReferenceBlob.Mode.STAND else b.pause if b.talks else 0
	b.phase_ticks += 1
	if b.mode == ReferenceBlob.Mode.FIDGET and not b.busy:
		_right_itself(b, u, 0.1)
		if b.gazing:
			return
	# A lower point that touched something in the step before is pinned where it is now, from the next step on.
	# Measured in 1-7: so one that has just lifted off belongs too.
	match b.phase:
		ReferenceBlob.Phase.SETTLE:
			_right_itself(b, u, 0.05)
			if b.phase_ticks > 60 and _plant(b, u):
				b.phase = ReferenceBlob.Phase.PLANTED
				b.phase_ticks = 0
		ReferenceBlob.Phase.PLANTED:
			var held := _has_support(b, u)
			if idle and b.mode_ticks <= 0:
				b.planted.clear()
				_choose_idle(b)
				return
			if not held:
				b.planted.clear()
				if b.phase_ticks <= pause:
					b.phase = ReferenceBlob.Phase.SETTLE    # ASSUMPTION: try to plant again.
					b.phase_ticks = 61
					return
			if not b.planted.is_empty():
				_plant(b, u, true)         # Others join when they touch. Measured.
			for i: int in b.planted:
				b.pos[i] = b.planted[i]
				b.prev[i] = b.planted[i]
			if b.joy:
				b.joy = false
				b.waiting = false
				_kick(b, u, 0.0, 0.9)
				b.end_mode()
				b.play("talkfine", 60)
				cheered.emit(b)
				return
			if b.phase_ticks > pause and b.mode != ReferenceBlob.Mode.FIDGET:
				if held:
					_hop(b, u)
				b.planted.clear()
				b.phase = ReferenceBlob.Phase.AFTER_HOP
				b.phase_ticks = 0
		ReferenceBlob.Phase.AFTER_HOP:
			_right_itself(b, u, 0.1)
			if b.phase_ticks > 70 and _plant(b, u):
				b.phase = ReferenceBlob.Phase.PLANTED
				b.phase_ticks = 0


## Turns point 0, where the hair is, towards up.
func _right_itself(b: ReferenceBlob, u: Vector2, strength: float) -> void:
	_turn_top(b, u, strength, b.core)


func _turn_top(b: ReferenceBlob, to: Vector2, strength: float, around: Vector2) -> void:
	var off := (b.pos[0] - around).angle_to(to)
	var s := sin(absf(off))
	if absf(off) > PI / 2.0:
		s = 2.0 - s
	for i in b.pos.size():
		var tangent := (b.pos[i] - around).normalized().orthogonal() * -signf(off)
		b.pos[i] += tangent * strength * s


## `late`: it joins those already planted, where it was before its contact, and at once.
func _plant(b: ReferenceBlob, u: Vector2, late := false) -> bool:
	var n := b.pos.size()
	@warning_ignore("integer_division")
	for i in range(n / 3 + 1, 2 * n / 3 + 1):
		if not b.planted.has(i) and b.pushes[i] != Vector2.ZERO and b.pushes[i].normalized().dot(u) >= 0.71:
			b.planted[i] = b.prev[i] - b.pushes[i] if late else b.pos[i]
	return not b.planted.is_empty()


func _has_support(b: ReferenceBlob, u: Vector2) -> bool:
	for i: int in b.planted:
		if b.pushes[i] == Vector2.ZERO:
			continue
		# Measured on flowers: objects carry a hopping blob as well as fixed ground does.
		var above: Vector2 = b.planted[i] + u
		var below: Vector2 = b.planted[i] - u * 5.0
		if _blocked(above, below) or objects and objects.blocks(above, below):
			return true
	return false


## Everything that is random in the original too. Tests override this to use the numbers it rolled.
func roll(_what: String, low: float, high: float) -> float:
	return _rng.randf_range(low, high)


func roll_whole(low: int, high: int) -> int:
	return _rng.randi_range(low, high)


func _hop(b: ReferenceBlob, u: Vector2) -> void:
	var n := b.pos.size()
	var side := -u.orthogonal()
	var h := 0.0
	var r := roll("hop", 0.417, 0.583) if not b.eager else roll("hop", 0.35, 0.83)     # The second: seen in songs.
	match b.mode:
		ReferenceBlob.Mode.GATHER:
			h = float(int(5.0 * (b.lead if b.led else _group_side(b))))
		ReferenceBlob.Mode.STAND:
			h = _rng.randi_range(-5, 4) + (-1 if _group_side(b) < 0.0 else 1)
			r = roll("hop", 0.5, 0.85)
		ReferenceBlob.Mode.WANDER:
			if _rng.randf() < b.wander_turn:
				b.wander = _rng.randi_range(1, 4) * -signi(b.wander)
				b.wander_turn = 0.0
			else:
				b.wander_turn += 0.2
			h = b.wander
	if b.talks:                            # OBJECTS_SPEC 16.9.
		var far := side.dot(b.toward - b.core)
		h = signf(far) * minf(absf(far) / (2.0 * n), roll("leap", 0.7, 1.3)) / 0.4 if absf(far) >= 10.0 else -signf(far) / n / 0.4
		r = 0.5
		b.pause = roll_whole(15, 29)
	_kick(b, u, h, r)


func _kick(b: ReferenceBlob, u: Vector2, h: float, r: float) -> void:
	var n := b.pos.size()
	var side := -u.orthogonal()
	for i in n:
		b.pos[i] += side * 0.4 * h + u * 2.0 * r
		if i < n >> 2 or i > (3 * n) >> 2:
			b.pos[i] += u * 4.0 * r


func _wind_up(b: ReferenceBlob) -> void:
	b.windup += 1
	if b.windup > WINDUP_STEPS:
		return
	var f := 0.01 * b.windup + 0.1 * sin(0.5 * b.windup)
	for i in b.pos.size():
		b.shift(i, (b.core - b.pos[i]) * f)


func split_blob(b: SoftBlob, parts: int) -> Array[SoftBlob]:
	parts = clampi(parts, 1, b.units)
	var sizes := PackedInt32Array()
	for i in parts:
		@warning_ignore("integer_division")
		sizes.append(b.units / parts + (1 if i < b.units % parts else 0))
	return _break_up(b, sizes)


func _break_up(b: SoftBlob, sizes: PackedInt32Array) -> Array[SoftBlob]:
	var children: Array[SoftBlob] = []
	var parts := sizes.size()
	if parts < 2 or blobs.size() - 1 + parts > MAX_BODIES:
		return children
	var n := b.dirs.size()
	var base := Vector2.ZERO
	for i in n:
		base += (b.pos[i] - b.prev[i]) / n
	# Measured: the parent takes one more free step before its speed is handed on.
	base = base * KEEP + _gravity
	var spots := _free_spots(b, parts, [0.0, 0.2, 0.4], true)
	_remove(b)
	for i in parts:
		var child := ReferenceBlob.new(params, sizes[i])
		child.place(spots[i], base, 0.4)
		child.play("waaa", 30)
		children.append(_add(child))
	split.emit(children)
	return children


## Splits into one blob of most of the units, and `shed` single ones.
func _shed(b: ReferenceBlob) -> void:
	var count := b.shed
	b.shed = 0
	var sizes := PackedInt32Array([b.units - count])
	for i in count:
		sizes.append(1)
	for piece: ReferenceBlob in _break_up(b, sizes):
		piece.turns_to_origin = false


## A body that is about to go lets go of what it holds.
func _release(b: SoftBlob) -> void:
	var body: ReferenceBlob = b
	if body.rope:
		body.rope.rider = null
		body.rope = null


func merge_blobs(a: SoftBlob, b: SoftBlob) -> SoftBlob:
	# Measured: both take one more free step first, and of two equals the newer one leads.
	(a as ReferenceBlob).advance(_gravity)
	(b as ReferenceBlob).advance(_gravity)
	var big := a if a.units > b.units else b
	var small := b if big == a else a
	var out := ReferenceBlob.new(params, a.units + b.units)
	var n := out.pos.size()
	var from_big := clampi(roundi(float(n) * big.units / out.units), 4, n - 4)
	var far := Vector2i.ZERO
	var best := -1.0
	for i in big.pos.size():
		for j in small.pos.size():
			var d := big.pos[i].distance_squared_to(small.pos[j])
			if d > best:
				best = d
				far = Vector2i(i, j)
	# Measured: each parent gives the half of its outline around its farthest point, in even steps.
	for k in n:
		var parent := big if k < from_big else small
		var mid := far.x if k < from_big else far.y
		var count := from_big if k < from_big else n - from_big
		var index := k if k < from_big else k - from_big
		var size := parent.pos.size()
		var along := mid + size * 0.5 * (float(index) / count - 0.5)
		var whole := floori(along)
		out.pos[k] = parent.pos[posmod(whole, size)].lerp(parent.pos[posmod(whole + 1, size)], along - whole)
	out.prev = out.pos.duplicate()   # Merged bodies start at rest.
	out.stray = (a as ReferenceBlob).stray and (b as ReferenceBlob).stray
	out.growth = (a as ReferenceBlob).growth + (b as ReferenceBlob).growth
	out.growth_wait = maxi((a as ReferenceBlob).growth_wait, (b as ReferenceBlob).growth_wait)
	out.sync()
	out.core = out.centroid
	_release(a)
	_release(b)
	_remove(a)
	_remove(b)
	_add(out)
	merged.emit(out)
	return out


## The old ring's directions at 0.4 of the new radius around the stored centre; every point keeps its velocity.
## The new body makes its own first move in the same step. PHYSICS_SPEC 4.6.1.
func _grow_now(b: ReferenceBlob, gravity: Vector2) -> void:
	var out := ReferenceBlob.new(params, b.units + b.growth)
	out.kind = b.kind
	var old := b.pos.size()
	for i in out.pos.size():
		var along := float(i) * old / out.pos.size()
		var k := int(along)
		var p := b.pos[k].lerp(b.pos[(k + 1) % old], along - k)
		var q := b.prev[k].lerp(b.prev[(k + 1) % old], along - k)
		out.pos[i] = b.core + (p - b.core).normalized() * out.rest_radius * 0.4
		out.prev[i] = out.pos[i] - (p - q)
	out.sync()
	out.core = b.core
	_remove(b)
	_add(out)
	out.age = 1
	out.advance(gravity)


## Places for new bodies around `b`, clockwise from the top (measured), skipping walls.
## Pieces of a split alternate between 0.6 and 0.8 of the radius, less each entry of `laps`.
func _free_spots(b: ReferenceBlob, count: int, laps: Array, alternate: bool) -> PackedVector2Array:
	var spots := PackedVector2Array()
	for lap: float in laps:
		for k in b.dirs.size():
			if spots.size() >= count:
				return spots
			var reach := (0.6 if k % 2 == 0 else 0.8) - lap if alternate else lap
			var at := b.core + b.dirs[k] * b.rest_radius * reach
			if not _blocked(b.core, at):
				spots.append(at)
	while spots.size() < count:
		spots.append(b.core)
	return spots


## True if the line from `from` to `to` enters a solid.
func _blocked(from: Vector2, to: Vector2) -> bool:
	for id in _near(Rect2(from, Vector2.ZERO).expand(to)):
		if _enters(id, from, to):
			return true
	return false


func _enters(id: int, from: Vector2, to: Vector2) -> bool:
	return crosses(_a[id], _t[id], _len[id], from, to)


## The line from `from` to `to` passes through a segment from its open side.
static func crosses(a: Vector2, t: Vector2, length: float, from: Vector2, to: Vector2) -> bool:
	var d0 := t.cross(from - a)   # Negative on the open side.
	var d1 := t.cross(to - a)
	if d0 > 0.0 or d1 <= 0.0:
		return false
	var along := t.dot(from.lerp(to, d0 / (d0 - d1)) - a)
	return along >= 0.0 and along <= length


func _collide_terrain(b: ReferenceBlob, start: Vector2) -> void:
	var box := b.zone_box.expand(start)
	for q in b.pos:
		box = box.expand(q)
	if _rank.size() != _a.size():
		_rank_segments()
	var turns := PackedInt32Array()
	for id in _near(box.grow(6.0)):        # It may grow while points are pushed about.
		turns.append(_rank[id])
	turns.sort()
	var n := b.pos.size()
	var crossed := -1
	for turn in turns:
		var id := _by_rank[turn]
		var lo := _lo[id]
		var hi := _hi[id]
		if box.end.x <= lo.x or hi.x < box.position.x or box.end.y <= lo.y or hi.y < box.position.y:
			continue
		# The centre may not pass through a surface: it stays where it would have crossed, and
		# ends up 1 u in front. The next step's contact rays start there.
		if _enters(id, start, b.core):
			var t := _t[id]
			var d0 := t.cross(start - _a[id])
			b.core = start.lerp(b.core, d0 / (d0 - t.cross(b.core - _a[id])))
			box = box.expand(b.core)
			crossed = id
		for i in n:
			if _touch(b, i, id, start):
				box = box.expand(b.pos[i])
	if crossed >= 0:
		b.core += Vector2(_t[crossed].y, -_t[crossed].x)


func _touch(b: ReferenceBlob, i: int, id: int, start: Vector2) -> bool:
	var n := b.pos.size()
	var t := _t[id]
	var q := b.pos[i]
	if b.boxed_at.size() == n and not b.box_meets(i, start, _lo[id], _hi[id]):
		return false
	if t.cross(q - _a[id]) <= 0.0 or not _enters(id, start, q):
		return false
	var slide := (q - b.prev[i]).dot(t)
	var fixed := _a[id] + t * t.dot(q - _a[id])
	b.pos[i] = fixed
	if b.boxed_at.size() == n:
		b.boxed_at[i] = fixed
	b.contact_sum += fixed - q
	b.pushes[i] += fixed - q
	b.prev[i] += (fixed - q) * b.recoil
	if _sticky[id] > 0 and not b.is_ball:
		Clinging.touch(b, i, null, id, t.dot(fixed - _a[id]), _sticky[id])
	b.contacts += 1
	b.touches += 1
	b.gripped = b.gripped or _mu[id] > 0.0
	if b.touches <= n >> 1:
		b.prev[i] += t * clampf(_mu[id] * slide, -0.75, 0.75)
	return true


## Returns the pairs that touched firmly enough to merge.
func _collide_bodies(old_centers: Dictionary) -> Array:
	var fused := []
	for i in blobs.size():
		for j in range(i + 1, blobs.size()):
			var a: ReferenceBlob = blobs[i]
			var b: ReferenceBlob = blobs[j]
			if a.ghost or b.ghost or not a.bounds.grow(1.0).intersects(b.bounds.grow(1.0)):
				continue
			var total := 0.0
			var apart := b.centroid - a.centroid
			var gap := apart.length()
			var reach := maxf(a.rest_radius, b.rest_radius)
			if gap < reach:
				var dir := apart / gap if gap > 0.0001 else Vector2.RIGHT
				var push := dir * minf(reach - gap, 0.85)
				for k in a.pos.size():
					a.pos[k] -= push
				for k in b.pos.size():
					b.pos[k] += push
				for k in a.unturned.size():
					a.unturned[k] -= push
				for k in b.unturned.size():
					b.unturned[k] += push
				total += push.length_squared() * 2.0
			# Each is tested against the other's outline as it was before either moved.
			var outline := a.pos.duplicate()
			# Measured: a newborn's own turn does not show in its outline yet.
			total += _points_on_edges(a, b.unturned if b.unturned else b.pos, old_centers[a.id])
			total += _points_on_edges(b, outline, old_centers[b.id])
			if total > 0.025 and a.age >= 17 and b.age >= 17:
				fused.append([a, b])
	return fused


## Balls against each other and against blobs, then against everything solid. OBJECTS_SPEC 6.5.
func _collide_balls(old_centers: Dictionary) -> void:
	var bodies: Array[ReferenceBlob] = []
	var olds: Array[Vector2] = []
	for ball in objects.balls:
		if ball.awake:
			bodies.append(ball.body)
			olds.append(ball.body.core)
			ball.body.refresh()
			ball.body.core = ball.body.centroid
			ball.body.zone_box = ball.body.bounds
			for q in ball.body.prev:
				ball.body.zone_box = ball.body.zone_box.expand(q)
			ball.body.clear_contacts()
	for i in bodies.size():
		for j in i:
			_collide_with_ball(bodies[i], olds[i], bodies[j], olds[j])
	for b: ReferenceBlob in blobs:
		for i in bodies.size():
			_collide_with_ball(bodies[i], olds[i], b, old_centers[b.id])
	for i in bodies.size():
		objects.collide(bodies[i], olds[i])
		_collide_terrain(bodies[i], olds[i])
		bodies[i].sync()


func _collide_with_ball(ball: ReferenceBlob, ball_from: Vector2, b: ReferenceBlob, from: Vector2) -> void:
	if not ball.bounds.grow(1.0).intersects(b.bounds.grow(1.0)):
		return
	var apart := b.centroid - ball.centroid
	var reach := maxf(ball.rest_radius, b.rest_radius)
	if apart.length() < reach:
		var push := apart.normalized() * minf(reach - apart.length(), 0.85)
		for k in ball.pos.size():
			ball.pos[k] -= push
		for k in b.pos.size():
			b.pos[k] += push
	var outline := ball.pos.duplicate()
	_points_on_edges(ball, b.pos, ball_from, true, b.is_ball)
	_points_on_edges(b, outline, from, true, true)


## `both_ways`: edges through which the line leaves count too. `ground`: it is something to jump off.
func _points_on_edges(a: ReferenceBlob, edges: PackedVector2Array, from: Vector2, both_ways := false, ground := false) -> float:
	var total := 0.0
	var n := edges.size()
	for i in a.pos.size():
		var q := a.pos[i]
		for k in n:
			var e0 := edges[k]
			var e := edges[(k + 1) % n] - e0
			var ray := q - from
			var den := ray.cross(e)
			if absf(den) < 0.000001 or (den > 0.0 and not both_ways):
				continue
			var s := (e0 - from).cross(e) / den
			var u := (e0 - from).cross(ray) / den
			if s < 0.0 or s > 1.0 or u < 0.0 or u > 1.0:
				continue
			var t := e.normalized()
			var slide := (q - a.prev[i]).dot(t)
			var fix := (from + ray * s - q) * 0.5
			q += fix
			a.pos[i] = q
			a.prev[i] += t * BLOB_FRICTION * slide + fix * a.recoil
			if ground:
				a.contact_sum += fix
				a.contacts += 1
			total += fix.length_squared()
	return total
