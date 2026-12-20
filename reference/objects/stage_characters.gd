class_name StageCharacters
extends RefCounted
## Characters that catch, throw or bite blobs. docs/OBJECTS_SPEC.md section 15.
## Outlines are written as in the spec, with y up, and flipped when they are built.


## Shared parts: solid outlines, what touched them, and holding a blob.
class Character extends StageNode:
	var home := Vector2.ZERO
	var at := Vector2.ZERO
	var left := false                  ## Mirrored: it does not face the way its model was drawn.
	var ticks := 0                     ## In the present state.
	var touched := {}                  ## Blob -> sum of its contact corrections in the last step.
	var parts: Array[Surface] = []
	var shapes: Array[PackedVector2Array] = []

	func setup(_data: Dictionary) -> void:
		home = file_place().origin
		at = home
		place()
		moves = true
		_find_model()
		build()
		stage.updated.append(self)
		stage.affecting.append(self)
		if not stage.driven.has(self):
			stage.driven.append(self)

	func build() -> void:
		pass

	# --- The model: what it plays, and where its parts are ---

	var looks_left := false            ## The model as drawn faces left, and so do the outlines in the spec.

	func faces_left() -> bool:
		return left != looks_left

	func face(leftwards: bool) -> void:
		left = leftwards != looks_left

	var bundle := -1
	var part_names := []
	var clip := ""
	var clip_tick := 0
	var clip_next := ""
	var bones := {}                    ## Outline -> the model part that carries it.
	var rests := {}                    ## Outline -> that part when the outline is as written.
	var turned_part := ""              ## A part that is turned on top of the clip, and by how much.
	var turned_by := 0.0

	func _find_model() -> void:
		if stage.models == null:
			return
		for node: Dictionary in stage.models.data.nodes:
			if node.id == id and node.has("bundles"):
				bundle = node.bundles[0][0]
				part_names = Array(stage.models.data.bundles[bundle].names)
				clip = node.bundles[0][1] if node.bundles[0][1] else ""
				clip_next = clip
				return

	## Plays a clip from its start, then another one, or the same over and over.
	func play_clip(name: String, next := "") -> void:
		clip = name
		clip_tick = 0
		clip_next = next if next else name

	## Goes on with a clip if it is playing already.
	func keep_clip(name: String) -> void:
		if clip != name:
			play_clip(name)

	func clip_length() -> int:
		return stage.models.clip_ticks(bundle, stage.models.clip_index(bundle, clip)) if bundle >= 0 else 0

	func step_clip() -> void:
		if bundle < 0:
			return
		clip_tick += 1
		if clip_tick >= clip_length():
			play_clip(clip_next)

	## A part of the model relative to `at`, not mirrored.
	func bone(part_name: String, in_clip := "", tick := -1) -> Transform2D:
		if bundle < 0:
			return Transform2D.IDENTITY
		var poses := stage.models.pose(bundle, stage.models.clip_index(bundle, in_clip if in_clip else clip), tick if tick >= 0 else clip_tick)
		return poses[part_names.find(part_name)]

	## A closed solid outline, or with `open` a one-sided line from left to right. With `carrier` it moves with that
	## part of the model; the numbers then describe it at the first tick of the clip it starts with.
	func part(flat: Array, open := false, carrier := "", edges := []) -> Surface:
		var shape := PackedVector2Array()
		for i in range(0, flat.size(), 2):
			shape.append(Vector2(flat[i], -flat[i + 1]))
		var s := Surface.new()
		s.node = self
		s.solid = true
		if edges.is_empty():
			for i in shape.size() - (1 if open else 0):
				s.add_segment(i, (i + 1) % shape.size())
		for i in range(0, edges.size(), 2):
			s.add_segment(edges[i], edges[i + 1])
		s.on_contact = func(b: ReferenceBlob, _i: int, fix: Vector2, _v: Vector2, _s: int) -> void:
			if not touched.has(b):
				touch_speed[b] = b.core - b.last_centroid     # Before the contact slowed it.
				first_touch(b, s, fix)
			touched[b] = touched.get(b, Vector2.ZERO) + fix
			touch_part[b] = s
		if carrier and bundle >= 0:
			bones[s] = carrier
			rests[s] = bone(carrier, clip, 0)
			shape = rests[s].affine_inverse() * shape
		parts.append(s)
		shapes.append(shape)
		stage.surfaces.append(s)
		put(s, Transform2D(0.0, at), true)
		return s

	## An exact outline from OBJECTS_SPEC 18. `rate` is its factor of the surface velocity in friction.
	func solid(key: String, rate := 0.0, carrier := "") -> Surface:
		var s := part(Outlines.ALL[key].corners, false, carrier, Outlines.ALL[key].edges)
		s.rate = rate
		return s

	## The first point of a blob that hits it in this step, before the others are looked at.
	func first_touch(_b: ReferenceBlob, _s: Surface, _fix: Vector2) -> void:
		pass

	var touch_part := {}
	var touch_speed := {}

	## Moves a part. Mirrored or not, its outline keeps running clockwise.
	func put(s: Surface, to: Transform2D, jump := false) -> void:
		var shape := shapes[parts.find(s)]
		if bones.has(s):
			var now := bone(bones[s])
			shape = (now if absf(now.determinant()) > 0.000001 else rests[s]) * shape      # Some clips hide the part.
			if turned_part:
				var pivot := bone(turned_part).origin
				shape = Transform2D(0.0, pivot) * Transform2D(turned_by, Vector2.ZERO) * Transform2D(0.0, -pivot) * shape
		var out := PackedVector2Array()
		for q in shape:
			out.append(to * (Vector2(-q.x, q.y) if left else q))
		# Solid is to the right of every edge, so a mirrored outline runs the other way.
		var area := 0.0
		for i in s.seg_a.size():
			area += (out[s.seg_a[i]] - out[0]).cross(out[s.seg_b[i]] - out[0])
		if area < 0.0 and out.size() > 2:
			var other := s.seg_a
			s.seg_a = s.seg_b
			s.seg_b = other
		s.set_points(out, jump or s.points.size() != out.size())

	func box(key: String) -> Rect2:
		var r: Array = props[key]
		return file_place() * Rect2(r[0], r[1], r[2] - r[0], r[3] - r[1])

	func is_free(b: ReferenceBlob) -> bool:
		return not b.stray and not b.is_ball and b.held_by == null and b.carried_by == null and b.rope == null \
				and not b.busy and b.windup < 0 and stage.sim.blobs.has(b)

	func hold(b: ReferenceBlob) -> void:
		b.held_by = self
		b.end_mode()

	func release(b: ReferenceBlob) -> void:
		if b == null:
			return
		b.held_by = null
		b.ghost = false
		b.grip = 0.0

	## The player let go of a jump while this holds the blob.
	func jump_released(_b: ReferenceBlob) -> void:
		pass

	func to_state(next: int) -> void:
		state = next
		ticks = 0

	var state := 0

	## Takes and clears last step's contacts.
	func contacts() -> Dictionary:
		var out := touched
		touched = {}
		return out

	func place() -> void:
		world = Transform2D(0.0, Vector2(-scale.x if left else scale.x, scale.y), 0.0, at)

	## The ground within 5 u above or below.
	func snap_to_ground() -> void:
		var hit: Array = stage.sim.cast(at + Vector2(0, -5), at + Vector2(0, 5))
		if not hit.is_empty() and hit[0] == null:
			at.y = stage.sim.point_on(hit[1], hit[2]).y

	## Sets a blob down as a rigid ring.
	static func pin(b: ReferenceBlob, center: Vector2, turn: float) -> void:
		for i in b.pos.size():
			b.pos[i] = center + b.dirs[i].rotated(turn) * b.rest_radius
			b.prev[i] = b.pos[i]
		b.core = center


## chuppa: catches a blob, swings it and shoots it. Section 15.1.
class Launcher extends Character:
	enum { IDLE, HOP, TURN, SUCK, SWING, SHOT }
	const PIVOT := Vector2(-1.4, -9.8)
	const BEND := 0.403                ## How far the sucking clips bend the body forward.
	const MOST := 2.269
	var lean := 0.0                    ## Up and over backwards.
	var angle := 0.0                   ## Of the mouth while it swings.
	var lift := 0.0
	var guest: ReferenceBlob
	var point := 0
	var legs := 0                      ## Of the swing: up, down, up, down.
	var walk := 180
	var walking := true
	var upright := 0.0

	func build() -> void:
		turned_part = "nc_body"
		solid("body", 0.0, "c_chubody")
		solid("foot")
		solid("push_box")
		upright = bone("c_chubody", clip, 0).get_rotation()

	## How far the present clip bends the body.
	func _bend() -> float:
		return bone("c_chubody").get_rotation() - upright if bundle >= 0 else (BEND if state in [SUCK, SWING] else 0.0)

	## The mouth's angle: 0 is straight ahead.
	func _mouth_angle() -> float:
		return angle if state >= SWING else lean + BEND - _bend()

	func _mouth() -> Vector2:
		var m := PIVOT + Vector2(35.6, -13.36).rotated(-_mouth_angle())
		return at + Vector2(-m.x if left else m.x, m.y)

	func _way() -> Vector2:
		var d := Vector2.from_angle(-deg_to_rad(4.0) - _mouth_angle())
		return Vector2(-d.x if left else d.x, d.y)

	## Only the body catches. The knock follows the very first point that hits it.
	func first_touch(b: ReferenceBlob, s: Surface, fix: Vector2) -> void:
		if state != IDLE or s != parts[0] or not is_free(b):
			return
		guest = b
		hold(b)
		b.grip = 20.0
		b.shove(fix.normalized() * 7.0)
		point = 0
		for i in b.pos.size():
			if b.pos[i].distance_squared_to(_mouth()) < b.pos[point].distance_squared_to(_mouth()):
				point = i
		to_state(HOP)
		play_clip("idle")
		lean = move_toward(lean, 0.0, 0.02)

	func update() -> void:
		ticks += 1
		step_clip()
		contacts()
		lift = 0.0
		if guest and not stage.sim.blobs.has(guest):
			guest = null
			to_state(IDLE)
		match state:
			IDLE:
				if clip not in ["walk", "idle", "song"]:
					play_clip("idle")
				_stroll()
			HOP:
				lift = 0.7 * (clampf(ticks - 5, 0.0, 7.0) - clampf(ticks - 12, 0.0, 7.0))
				if ticks >= 20:
					to_state(TURN)
					lean = move_toward(lean, 0.0, 0.02)
					play_clip("suikomi_start", "suikomi_loop")
			TURN:
				face(guest.core.x < at.x)
				_follow_guest()
				if ticks >= 44:
					to_state(SUCK)
			SUCK:
				_follow_guest()
				var pace := guest.pos.size() / 8.0
				guest.pos[point] += (_mouth() - guest.pos[point]).normalized() * pace
				for q in guest.pos:
					if q.distance_to(_mouth()) < 1.73:
						fire("out_hit")
						guest.ghost = true
						legs = 0
						angle = lean
						to_state(SWING)
						play_clip("suikomi_end", "kubifuri")
						break
				if state == SUCK and ticks >= 420:
					_let_go()
			SWING:
				angle += 0.02 if legs % 2 == 0 else -0.02
				if legs % 2 == 0 and angle >= MOST or legs % 2 == 1 and angle <= 0.0:
					legs += 1                # It passes the limit by a part of a step.
				_carry()
				if legs >= 4:
					_shoot()
			SHOT:
				var b := guest
				var way := _way()
				_let_go()
				b.shove(way * float(props.get("power", 11.0)))
				lean = maxf(0.0, angle - BEND)
		turned_by = -(angle - BEND + _bend()) if state >= SWING else -lean
		var place_at := at + Vector2(0, -lift)
		put(parts[0], Transform2D(0.0, place_at))
		put(parts[1], Transform2D(0.0, place_at))
		put(parts[2], Transform2D(0.0, place_at + Vector2(13.0 * maxf(0.0, lean) * (1.0 if left else -1.0), 0)))
		touch_part.clear()

	func affect(b: ReferenceBlob) -> void:
		if b == guest and state >= SUCK:
			b.gravity_scale = 0.0

	func jump_released(_b: ReferenceBlob) -> void:
		if state == SWING:
			_shoot()

	func _shoot() -> void:
		fire("out_shot")
		to_state(SHOT)

	func _carry() -> void:
		var way := _way()
		pin(guest, _mouth() + way * guest.rest_radius, (-way).angle() - guest.dirs[point].angle())

	func _let_go() -> void:
		release(guest)
		guest = null
		to_state(IDLE)
		walk = 180

	## The lean follows how steeply the caught point lies above the mouth.
	func _follow_guest() -> void:
		var d := guest.pos[point] - _mouth()
		var aim := asin(clampf(-d.y / maxf(d.length(), 0.0001), 0.0, 1.0))
		lean = move_toward(lean, aim, 0.02)

	func _stroll() -> void:
		# The body stays parallel to gravity.
		lean = move_toward(lean, stage.sim.tilt * (-1.0 if left else 1.0), 0.02)
		if stage.view.grow(60.0).has_point(at):
			if walking:
				var area: Array = props.get("bounding_box", [-20.0, 0.0, 20.0, 0.0])
				at.x += -0.1 if left else 0.1
				if at.x < home.x + area[0] or at.x > home.x + area[2]:
					at.x = clampf(at.x, home.x + area[0], home.x + area[2])
					left = not left
			walk -= 1
			if walk <= 0:
				walking = not walking
				walk = randi_range(180, 299) if walking else (120 if randf() < 0.49 else 300)
				play_clip("walk" if walking else ("idle" if walk == 120 else "song"))
			snap_to_ground()


## kojya: clings to blobs and drags them down. Section 15.3.
class Clinger extends Character:
	enum { FLOAT, CLING, GONE }
	var host: ReferenceBlob
	var point := 0
	var aim := Vector2.ZERO
	var gone_after := 0

	func update() -> void:
		ticks += 1
		step_clip()
		match state:
			FLOAT:
				if at.distance_to(home + aim) < 0.3:
					aim = Vector2.from_angle(randf() * TAU) * randf() * 2.0
				at = at.move_toward(home + aim, 0.2)
				for b: ReferenceBlob in stage.sim.blobs:
					if is_free(b) and StageObjects.reaches(b, at, 2.0):
						host = b
						point = 0
						for i in b.pos.size():
							if b.pos[i].distance_squared_to(at) < b.pos[point].distance_squared_to(at):
								point = i
						b.clingers.append(self)
						to_state(CLING)
						break
			CLING:
				if not stage.sim.blobs.has(host):
					home = at
					host = null
					to_state(FLOAT)
				elif host.water != null or host.wet:
					host.clingers.erase(self)
					gone_after = randi_range(60, 119)
					to_state(GONE)
				else:
					var place_on := host.clingers.find(self)
					at = host.pos[point] if place_on < 4 else host.core
					var down := stage.sim.gravity_now().normalized()
					if place_on < 4 and (at - host.core).dot(down) > 0.0:
						host.pos[point] += down * 0.55
			GONE:
				if ticks == gone_after:
					stage.thing_changed.emit(self, "gone", 1)


## kerakera: a laughing face that throws blobs up. Section 15.4.
class Laugher extends Character:
	func build() -> void:
		part([-13.0, 11.9, 13.0, 11.9], true)

	func update() -> void:
		step_clip()
		ticks += 1
		if clip == "ride" and ticks >= 60:
			play_clip("idle")
		touched.clear()
		var y := at.y - 12.0
		for b: ReferenceBlob in stage.sim.blobs:
			if not is_free(b) or b.core.y >= y:
				continue
			for q in b.pos:
				if q.y > y:
					var x := lerpf(b.core.x, q.x, (y - b.core.y) / (q.y - b.core.y))
					if absf(x - at.x) <= 13.0:
						b.shove(Vector2(stage.sim.roll("throw", -1.5, 1.5), -stage.sim.roll("throw", 4.0, 5.0)))
						b.thrown_up = 0
						ticks = 0
						keep_clip("ride")
						if b.tickled <= 0:
							stage.thing_changed.emit(self, "laugh", b.id)
						b.tickled = 301
						break


## unfuku: swallows blobs and spits them out in another colour. Section 15.5.
class Painter extends Character:
	enum { WAIT, OPEN, SUCK, CHEW, SPIT, PAUSE }
	const COLORS := ["yellow", "red", "pink", "green", "blue", "black"]   ## ASSUMPTION: their order.
	var guests: Array[ReferenceBlob] = []
	var inside: Array[ReferenceBlob] = []
	var shots: Array[int] = []
	var color := ""

	func build() -> void:
		solid("unfuku", 0.9)


	func update() -> void:
		ticks += 1
		step_clip()
		keep_clip(["idle", "hit", "suikomi", "eat", "pe", "idle"][state])
		var hits := contacts()
		var goal := at + Vector2(0, -10)
		match state:
			WAIT:                              # Measured: the push comes a step after the touch.
				for b: ReferenceBlob in hits:
					if is_free(b):
						b.shove(hits[b].normalized() * 3.0)
						to_state(OPEN)
						break
			OPEN:
				if ticks > 30:
					guests.clear()
					inside.clear()
					for b: ReferenceBlob in stage.sim.blobs:
						if is_free(b) and b.growth == 0 and b.core.distance_to(goal) <= 150.0 and guests.size() < 20:
							guests.append(b)
							hold(b)
							b.ghost = true
					to_state(SUCK)
			SUCK:
				for b in guests:
					if inside.has(b):
						continue
					# The ring is put on a circle that shrinks with the distance, then drawn in by 1 u.
					var from := b.last_centroid
					var far := from.distance_to(goal)
					if far <= 2.0:
						inside.append(b)
						for i in b.pos.size():
							b.pos[i] = goal
						b.prev = b.pos.duplicate()
						continue
					var size := clampf((far - 2.0) / 20.0, 0.0, 1.0) * b.rest_radius
					var step := (goal - from) / far
					for i in b.pos.size():
						b.pos[i] = from + (b.pos[i] - from).normalized() * size + step
				if inside.size() == guests.size() or ticks >= 300:
					for b in guests:
						if not inside.has(b):
							release(b)
					_gulp()
			CHEW:
				if ticks >= 240:
					to_state(SPIT)
			SPIT:
				if ticks % 30 == 0:
					if shots.is_empty():
						to_state(PAUSE)
					else:
						_spit(shots.pop_back())
			PAUSE:
				if ticks >= 60:
					to_state(WAIT)

	func affect(b: ReferenceBlob) -> void:
		if b.held_by == self:
			b.gravity_scale = 0.0

	## The swallowed blobs are gone until they are spat out, the last one first.
	func _gulp() -> void:
		shots.clear()
		for b in inside:
			stage.sim._remove(b)
			stage.away += b.units
			if props.get("locosplit", 0):
				for i in b.units:
					shots.append(1)
			else:
				shots.append(b.units)
		var kind := int(props.get("locotype", -1))
		color = COLORS[kind] if kind >= 0 else COLORS.pick_random()
		to_state(CHEW if shots.size() else WAIT)

	func _spit(units: int) -> void:
		stage.away -= units
		var side := {0: 1.0, 1: -1.0}.get(int(props.get("shotdir", 0)), 1.0 if randf() < 0.51 else -1.0) as float
		var turn := deg_to_rad(45.0 + 45.0 * float(props.get("shotrange", 0.3)) * randf_range(-1.0, 1.0))
		var speed := randf_range(props.get("powermin", 3.0), props.get("powermax", 5.0))
		var b: ReferenceBlob = stage.sim.spawn(at + Vector2(0, -20), units)
		b.place(at + Vector2(0, -20), Vector2(side * cos(turn), -sin(turn)) * speed, 0.1)
		b.color = color


## musukusu: hides in the ground and bites. Section 15.6.
class Lurker extends Character:
	enum { CHOOSE, WAIT, LOOK, BITE, DEAD }
	var spots: Array[Vector2] = []
	var holding := 0                   ## 1 while a torn-off unit can still be rescued.

	func build() -> void:
		var line: Array = props.get("pop_line", [-40.0, 0.0, 40.0, 0.0])
		for i in range(0, line.size() - 1, 2):
			spots.append(home + Vector2(line[i], line[i + 1]))
		at = spots[0]
		clip = "catchidle" if bundle >= 0 else ""      # The numbers describe it fully up.
		solid("musukusu_side_fully_up", 0.9, "c_body1")
		solid("musukusu_top_fully_up", 0.9, "c_body1")
		_hide()

	## Under the ground.
	func _hide() -> void:
		play_clip("up")
		clip_tick = 0

	func update() -> void:
		ticks += 1
		if state == LOOK or state == BITE:
			step_clip()
		var hits := contacts()
		match state:
			CHOOSE:
				if ticks >= 60:
					ticks = -randi_range(0, 119)
					state = WAIT
			WAIT:
				for b: ReferenceBlob in stage.sim.blobs:
					if is_free(b) and b.core.distance_to(at) <= 15.0 + b.rest_radius:
						_bite(b)
						break
				if state == WAIT and ticks >= 120:
					to_state(LOOK)
					play_clip("up", "search")
			LOOK:
				if ticks >= 102:
					keep_clip("down")
				for b: ReferenceBlob in hits:
					b.shove(hits[b].normalized() * 4.0)
					if not is_free(b):
						continue
					if touch_part.get(b) == parts[1]:
						if touch_speed[b].length() > 1.0:
							_die()
					else:
						_bite(b)
					break
				if state == LOOK and ticks >= 108:
					_again()
			BITE:
				if ticks >= 372:                   # ASSUMPTION: when it goes down again.
					keep_clip("catchdown")
					clip_tick = mini(clip_tick, 10)
				for b: ReferenceBlob in hits:
					b.shove(hits[b].normalized() * 4.0)
					if holding and ticks >= 102 and ticks < 372 and touch_speed[b].length() > 1.0:
						stage.away -= 1
						stage.sim.spawn(at + Vector2(0, -25), 1)
						holding = 0
						_die()
						return
				if ticks == 462 and holding:
					stage.away -= 1
					holding = 0
				if ticks >= 590:
					_again()
		for s in parts:
			if s.solid:
				put(s, Transform2D(0.0, at))
		touch_part.clear()

	func _again() -> void:
		_hide()
		at = spots.pick_random()
		to_state(CHOOSE)

	func _bite(b: ReferenceBlob) -> void:
		stage.sim.take_units(b, 1)
		stage.away += 1
		holding = 1
		to_state(BITE)
		play_clip("catchup", "catchidle")
		stage.thing_changed.emit(self, "bite", 1)

	func _die() -> void:
		for s in parts:
			s.solid = false
		fire("out_died")
		stage.thing_changed.emit(self, "gone", 1)
		to_state(DEAD)


## gamumut: blows blobs away. Section 15.7.
class Blower extends Character:
	enum { STAND, WALK, AIM, BLOW, DYING, GONE }
	var lasts := 200

	func _init() -> void:
		looks_left = true

	func build() -> void:
		solid("gamumut_head", 0.9)
		solid("gamumut_legs", 0.9)
		solid("gamumut_weak_strip", 0.9)       # The weak strip.
		parts[2].share = func(units: int) -> float: return minf(1.0, 0.2 * sqrt(units))

	func _sees(b: ReferenceBlob) -> bool:
		var ahead := Vector2.LEFT if faces_left() else Vector2.RIGHT
		var d := b.core - (at + Vector2(0, -8) - ahead * 4.0)
		return not b.stray and d.length() <= 80.0 and absf(ahead.angle_to(d)) <= deg_to_rad(27.0)

	func update() -> void:
		ticks += 1
		step_clip()
		if state < GONE:
			keep_clip(["idle", "walk", "idle", "wa", "yarare"][state])
		if state == DYING and ticks >= 27:
			clip_tick = 27                     # It lies there until it vanishes.
		var hits := contacts()
		parts[2].pushes.clear()
		if state < DYING and state != BLOW:
			for b: ReferenceBlob in hits:
				if touch_part.get(b) == parts[2] and is_free(b):
					b.shove(hits[b].normalized() * 4.0)
					fire("out_died")
					for s in parts:
						s.solid = false
					to_state(DYING)
					break
		match state:
			STAND, WALK:
				if state == WALK:
					var area: Array = props.get("bounding_box", [-40.0, 0.0, 40.0, 0.0])
					at.x += -0.1 if faces_left() else 0.1
					if at.x < home.x + area[0] or at.x > home.x + area[2] or randi_range(0, 999) == 0:
						at.x = clampf(at.x, home.x + area[0], home.x + area[2])
						left = not left
				if stage.sim.blobs.any(_sees):
					to_state(AIM)
				elif ticks >= lasts:
					to_state(WALK if state == STAND else STAND)
					lasts = randi_range(180, 359)
			AIM:
				if ticks >= 45:
					to_state(BLOW)
			BLOW:
				if ticks == 8:
					for b: ReferenceBlob in stage.sim.blobs:
						if _sees(b):
							b.shove(Vector2(-5.0 if faces_left() else 5.0, -1.0))
							if b.units > 1 and b.windup < 0 and b.held_by == null:
								b.windup = 0
				if ticks >= 34:
					to_state(STAND)
			DYING:
				if ticks >= 88:
					stage.thing_changed.emit(self, "gone", 1)
					to_state(GONE)
		for s in parts:
			if s.solid:
				put(s, Transform2D(0.0, at))
		touch_part.clear()


## capricho: a trap plant with a bait fruit. Section 15.8.
class Trap extends Character:
	enum { BAIT, CAUGHT, BITE, SHUT, AWAY }
	var guest: ReferenceBlob
	var pulls := 0
	var back := 0
	var sway := 60                     ## Runs from 60 down to 1 all the time.

	## Sideways place of one of the stalk's four joints, 8 u apart.
	func _joint(k: int) -> Vector2:
		var wide := 5.0 if state == CAUGHT or state == BITE else 1.0
		return Vector2(wide * sin(TAU * (1.0 - (sway % 30) / 30.0) + k * PI / 2.0), -8.0 * k)

	func build() -> void:
		solid("capricho_right_hand_jaw_part", 0.9).solid = false
		solid("capricho_left_hand_jaw_part", 0.9).solid = false

	func update() -> void:
		ticks += 1
		step_clip()
		sway = sway - 1 if sway > 1 else 60
		if state == BITE:
			keep_clip("eat")
		elif state != SHUT or ticks >= 203:
			keep_clip("idle")
		contacts()
		if guest and not stage.sim.blobs.has(guest):
			guest = null
			to_state(AWAY)
			back = 300
		match state:
			BAIT:
				var bait := at + Vector2(_joint(3).x, -29.0)
				for b: ReferenceBlob in stage.sim.blobs:
					if is_free(b) and StageObjects.reaches(b, bait, 5.0):
						guest = b
						pulls = 0
						hold(b)
						b.ghost = true
						to_state(CAUGHT)
						break
			CAUGHT:
				_swing()
				if pulls >= 3:
					release(guest)
					guest = null
					back = 300
					to_state(AWAY)
				elif ticks >= 180:
					to_state(BITE)
			BITE:
				_swing()
				if ticks >= 49:
					var rest := stage.sim.take_units(guest, maxi(1, guest.units >> 2))
					guest = null
					if rest:
						rest.shove(Vector2(0, -8.0))
					to_state(SHUT)
			SHUT:
				if ticks == 160:
					for jaw in parts:
						jaw.solid = false
				if ticks >= 323:
					to_state(BAIT)
			AWAY:
				if ticks >= back:
					to_state(BAIT)
		if state == BITE or state == SHUT and ticks < 160:
			for jaw in parts:
				jaw.solid = state == SHUT           # The rising jaws do not push what they hold.
			for jaw in parts:
				put(jaw, Transform2D(0.0, at))

	## Its top point hangs 6 u above the last joint, in line with the stalk's end.
	func _swing() -> void:
		var up := (_joint(3) - _joint(2)).normalized()
		pin(guest, at + _joint(3) + up * (6.0 - guest.rest_radius), Vector2.UP.angle_to(up))

	func affect(b: ReferenceBlob) -> void:
		if b == guest:
			b.gravity_scale = 0.0

	func jump_released(_b: ReferenceBlob) -> void:
		if state == CAUGHT:
			pulls += 1


## domingo: runs away with an item. Section 15.9.
class Runaway extends Character:
	enum { STAND, WALK, JUMP, RUN, LOOK, HIT, GONE }
	const CLIPS := ["idle", "walk", "find", "run", "idle", "fry"]
	var lasts := 120
	var speed := Vector2.ZERO
	var by_touch := false              ## What startled it.

	func _init() -> void:
		looks_left = true

	func build() -> void:
		solid("domingo", 0.0, "c_body")

	func first_touch(b: ReferenceBlob, _s: Surface, fix: Vector2) -> void:
		if state >= HIT or b.stray or b.is_ball:
			return
		var v: Vector2 = touch_speed[b]
		b.shove(fix.normalized() * 2.0)
		if v.length() >= 1.5:
			speed = Vector2(clampf(v.x, -4.0, 4.0), -absf(v.y) - 2.0)
			_go(HIT)
		elif state in [STAND, WALK, LOOK]:
			by_touch = true
			_go(JUMP)

	func _go(next: int) -> void:
		to_state(next)
		if next < GONE:
			play_clip(CLIPS[next])

	func _sees_one() -> bool:
		for b: ReferenceBlob in stage.sim.blobs:
			var d := b.core - (at + Vector2(0, -10))
			if not b.stray and d.length() <= 60.0 and absf((Vector2.LEFT if faces_left() else Vector2.RIGHT).angle_to(d)) <= PI / 4.0:
				return true
		return false

	func _move(pace: float) -> void:
		var area: Array = props.get("movearea", [-40.0, 0.0, 40.0, 0.0])
		at.x += -pace if faces_left() else pace
		if at.x < home.x + area[0] or at.x > home.x + area[2]:
			at.x = clampf(at.x, home.x + area[0], home.x + area[2])
			left = not left

	func update() -> void:
		ticks += 1
		step_clip()
		contacts()
		match state:
			STAND, WALK:
				if state == WALK:
					_move(0.2)
				if _sees_one():
					by_touch = false
					_go(JUMP)
				elif ticks >= lasts:
					_go(WALK if state == STAND else STAND)
					lasts = 120 if state == STAND else randi_range(300, 599)
				snap_to_ground()
			JUMP:                          # On the spot: the clip lifts the body.
				if ticks >= 60:
					if not by_touch or _sees_one():
						left = not left
					_go(RUN)
			RUN:
				_move(0.4)
				snap_to_ground()
				if ticks >= 600:
					_go(LOOK)
			LOOK:
				if ticks % 14 == 0:
					left = not left
				if _sees_one():
					by_touch = false
					_go(JUMP)
				elif ticks >= 60:
					_go(STAND)
					lasts = 120
				snap_to_ground()
			HIT:
				parts[0].solid = false
				speed = speed * 0.975 + stage.sim.gravity_now()
				if ticks == 5:
					stage.item_taken.emit(int(props.get("item_id", 1)))      # ASSUMPTION: picked up at once.
				if not stage.sim.cast(at, at + speed).is_empty() or ticks > 600:
					to_state(GONE)
					stage.thing_changed.emit(self, "gone", 1)
				at += speed
		if state < HIT:
			put(parts[0], Transform2D(0.0, at))
		touch_part.clear()


## What moon, sun, the singing nyokki and others share: blobs gather, sing, and the character acts.
## Section 15.12.
class SongEvent extends Character:
	enum { READY, GATHER, SING }
	const SINGS := {"moon": 3, "sun": 3, "kunamama": 5, "kabenyokki": 2, "kunakuna": 5}      ## How often the song clip plays; others once.
	const NEED := {"moon": 15, "sun": 15, "konyokki": 5, "muimuisleep": 5}       ## Others: 10.
	const ITEM := {"moon": 664, "sun": 718, "kunamama": 641, "konyokki": 678, "muimuisleep": 684}
	const CLEAR := {"moon": 684, "sun": 738, "kunamama": 756, "konyokki": 768, "kabenyokki": 640, "nenyokki": 874, "muimuisleep": 684}
	var need := 10
	var locked := 0
	var acting := -1000                ## Ticks since the song began. It waits for the end of the sleeping clip first.
	var places := PackedVector2Array()
	var seats := {}                    ## Blob -> its place.
	var touching := {}                 ## Who touched its solid parts in the last step.
	var slides := {}                   ## Blob -> how fast it slides to its place.
	const SONG := 850                  ## Steps. Measured: 835 to 870, the length of the song's recording.
	const SWAY := 48.0                 ## Steps from side to side and back.

	func build() -> void:
		need = NEED.get(type, 10)
		var g: Array = props.get("gather_pos", [home.x, -home.y])
		for row in 3:
			for i: int in [8, 7, 6][row]:
				places.append(Vector2(g[0] + (i - ([8, 7, 6][row] - 1) * 0.5) * 10.0, -g[1] - row * 7.0))

	func update() -> void:
		touching = contacts()
		ticks += 1
		step_clip()
		locked = maxi(0, locked - 1)
		if took("in_event_off"): active = false
		if took("in_event_on"): active = true
		match state:
			READY:
				if active and acting == -1000 and locked == 0 and props.has("event_box") and stage.view.has_point(places[4]):
					for b: ReferenceBlob in stage.sim.blobs:
						if is_free(b) and box("event_box").has_point(b.core):
							fire("out_start_event")
							to_state(GATHER)
							break
			GATHER:
				_gather()
			SING:
				if ticks >= SONG:
					_end()
		if acting > -1000:
			acting += 1
			if acting >= 0:
				_show()
				act()

	## Waking up, the song a few times, the result, and then the last clip.
	func _show() -> void:
		if bundle < 0:
			return
		var t := 0
		for step: Array in [["wakeup", 1], ["oksong", SINGS.get(type, 1)], ["okresult", 1]]:
			t += stage.models.clip_ticks(bundle, stage.models.clip_index(bundle, step[0])) * step[1]
			if acting < t:
				keep_clip(step[0])
				return
		keep_clip("clear")
		clip_tick = mini(clip_tick, clip_length() - 2)

	func _gather() -> void:
		if stage.wants_out():
			_end()
			return
		var normal := stage.sim.blobs.filter(func(b: ReferenceBlob) -> bool: return not b.stray)
		for b: ReferenceBlob in normal:
			b.waiting = ticks <= 120 or stage.sim.total_units() < need
		if ticks > 120 and stage.sim.total_units() >= need:
			var area := box("event_box")
			for b: ReferenceBlob in normal:
				if seats.has(b):
					continue
				# It must have landed, on the ground or on the others.
				var landed := b.is_supported(stage.sim.up()) or b.velocity().length() < 30.0
				var place := _free_place(b) if b.units == 1 and landed else -1
				if place >= 0:
					seats[b] = places[place]
					slides[b] = Vector2.ZERO
					b.end_mode()
					b.led = false
					b.eager = false
				else:
					# Hops towards the places. A step after the first hop a larger blob bursts in the air.
					if not b.eager and b.units == 1 and b.age < 3:
						b.phase = ReferenceBlob.Phase.AFTER_HOP      # The pieces go on with its cycle.
						b.phase_ticks = 0
					b.led = true
					b.eager = true
					b.lead = 0.5 * signf(places[4].x - 5.0 - b.core.x)
					if b.units > 1 and area.has_point(b.core) and b.mode == ReferenceBlob.Mode.GATHER \
							and b.phase == ReferenceBlob.Phase.AFTER_HOP and b.windup < 0 and b.growth == 0:
						b.windup = ReferenceSim.WINDUP_STEPS - 1
		if normal.all(func(b: ReferenceBlob) -> bool: return seats.has(b)) or ticks >= 600:
			var here := normal.filter(func(b: ReferenceBlob) -> bool: return stage.view.has_point(b.core)).size()
			if here >= need:
				for b: ReferenceBlob in normal:
					b.led = false
					b.eager = false
				fire("out_start")
				acting = 0 if type in ["moon", "kunamama"] or bundle < 0 else -(clip_length() - clip_tick) % 1000
				to_state(SING)
			else:
				_end()

	func _lowest(b: ReferenceBlob) -> Vector2:
		var lowest := b.pos[0]
		for q in b.pos:
			if q.y > lowest.y:
				lowest = q
		return lowest

	## The nearest free place within 3 u of the blob's lowest point, or -1.
	func _free_place(b: ReferenceBlob) -> int:
		var lowest := _lowest(b)
		var best := -1
		# ASSUMPTION: in the upper rows a blob that sank between two others reaches further up, and after a while the
		# reach grows, so that one lying on top finds a place too.
		var more := maxf(0.0, (ticks - 280) / 20.0)
		var near := 100.0
		for i in places.size():
			var d := lowest.distance_to(places[i])
			if d < near and d <= (3.0 if i < 8 else 6.0) + more and not seats.values().has(places[i]):
				near = d
				best = i
		return best

	func _end() -> void:
		for b: ReferenceBlob in stage.sim.blobs:
			b.led = false
			b.eager = false
			b.waiting = false
		seats.clear()
		slides.clear()
		locked = 120
		fire("out_finish_event")
		to_state(READY)

	## A blob at its place is drawn to it as by a soft spring, and sways while it sings. Measured: it ends exactly
	## there, so the ground does not hold it back. ASSUMPTION: the whole body is moved, without gaining speed.
	func affect(b: ReferenceBlob) -> void:
		if not seats.has(b):
			return
		b.staying = 1                          # It does not start to idle.
		var swing := sin(TAU * ticks / SWAY) if state == SING else 0.0
		var way := Vector2((seats[b] as Vector2).x + swing - b.core.x, 0.0)
		if seats[b].y < places[0].y:           # In the upper rows it is lifted too, if it sank between the others.
			way.y = minf(0.0, seats[b].y - _lowest(b).y)
		slides[b] = (slides[b] + way * 0.02) * 0.85
		for i in b.pos.size():
			b.pos[i] += slides[b]
			b.prev[i] += slides[b]
		stage.sim._turn_top(b, stage.sim.up().rotated(0.35 * swing), 0.1, b.core)

	func act() -> void:
		if acting == ITEM.get(type, -1):
			fire("out_item")
			if type == "muimuisleep":
				fire("out_get")
		if acting == CLEAR.get(type, -1):
			fire("out_clear")


## Singers with a solid body, some of which clear the way afterwards. Section 15.13.
class Singer extends SongEvent:

	func build() -> void:
		super()
		match type:
			"kabenyokki": solid("kabenyokki", 1.0)
			"nenyokki": solid("nenyokki_asleep", 1.0, "c_axis")
			_: solid("kunamama")

	func act() -> void:
		super()
		if type == "kabenyokki" and acting > 640 and acting <= 720:
			put(parts[0], Transform2D(0.0, at + Vector2(0, 1.59 * (acting - 640))))     # Its picture is moved by the clip.
		elif type == "nenyokki" and acting <= 880:
			put(parts[0], Transform2D(0.0, at))


## kunakuna: five balls that become a ferry. Section 15.14.
class Ferry extends SongEvent:
	const DROPS := [0.0, 3.5, 7.0, 3.5, 0.0]
	var path := PackedVector2Array()
	var ready := false
	var ridden := 0
	var empty := 0
	var next := 0                      ## Point it heads for.
	var fading := -1

	func build() -> void:
		super()
		for i in 5:
			solid("kunakuna_each_ball_of_the_ferry", 1.0).solid = false
		for i in range(0, props.path.size(), 2):
			path.append(home + Vector2(props.path[i], props.path[i + 1]))

	func act() -> void:
		# ASSUMPTION: cheering and flying into place take 300 ticks together.
		if acting == 620 + 300:
			ready = true
			fire("out_clear")
			for s in parts:
				s.solid = true
		if not ready or fading > 60:
			return
		var rider := false
		for b: ReferenceBlob in stage.sim.blobs:
			# Measured: it has to touch the ferry; a bounce starts the count again.
			if not b.stray and touching.has(b) and absf(b.core.x - at.x) <= 25.0 + b.rest_radius and b.core.y < at.y + 7.0:
				rider = true
		ridden = ridden + 1 if rider else 0
		empty = 0 if rider else empty + 1
		if fading >= 0:
			fading += 1
			if fading > 60:
				for s in parts:
					s.solid = false
				stage.thing_changed.emit(self, "gone", 1)
				return
		elif ridden > 60 or ridden > 0 and next > 0:
			if at.distance_to(path[mini(next, path.size() - 1)]) < 0.01:
				next += 1
			if next >= path.size():
				fading = 0
			else:
				at = at.move_toward(path[next], 0.7)
		elif empty > 60 and at != path[0]:
			if next > 0 and at.distance_to(path[next - 1]) < 0.01:
				next -= 1
			at = at.move_toward(path[maxi(0, next - 1)], 0.7)
			if at == path[0]:
				next = 0
		for i in 5:
			put(parts[i], Transform2D(0.0, at + Vector2((i - 2) * 13.3, DROPS[i])))


## kocchi: blobs inside hop along by themselves. Section 15.15.
class HopZone extends StageTypes.Zone:
	func affect(b: ReferenceBlob) -> void:
		var r: Array = props.rotrect
		var a := world * Vector2(r[0], r[1])
		var d := world * Vector2(r[2], r[3]) - a
		var t := (b.core - a).dot(d) / maxf(d.length_squared(), 0.0001)
		if b.stray or t < 0.0 or t > 1.0 or absf((b.core - a).cross(d.normalized())) > r[4] * world.x.length() + b.rest_radius:
			return
		b.led = true
		b.led_by_zone = true
		b.lead = Vector2.UP.rotated(props.direction).dot(-stage.sim.up().orthogonal())


## putoragenyo: a tongue that can be grabbed like a rope, for a while. Section 15.10.
class Tongue extends StageWater.Rope:
	var full := 0.0
	var pulled := 0
	var chewing := 0
	var tugs := 0                      ## Jump releases so far: the fifth lets go.
	var loose := 0                     ## Steps without a blob.

	func setup(data: Dictionary) -> void:
		top = 10.0
		super(data)
		full = length

	func update() -> void:
		if chewing > 0:
			chewing += 1
			if chewing == 125:
				stage.away -= 1
			if chewing > 180:
				chewing = 0
		# Measured: in the two steps after a release that does not free the blob the counter only pauses.
		loose = 0 if rider else loose + 1
		if rider:
			pulled += 1
		elif loose > 2:
			pulled = maxi(0, pulled - 4)
		if pulled == 0:
			tugs = 0
		closed = chewing > 0
		if rider:
			length = full * (cos(PI / 2.0 * minf(1.0, (pulled - 60) / 60.0)) if pulled > 60 else 1.0)
		else:
			length = full * cos(PI / 2.0 * minf(1.0, pulled / 120.0))
		if pulled >= 120 and rider:
			var b := rider
			rider = null
			b.rope = null
			stage.sim.take_units(b, 1)
			stage.away += 1
			chewing = 1
			pulled = 0
			stage.thing_changed.emit(self, "bite", 1)
		# Every second step it swings itself further and is pulled ten times as hard.
		var wild := rider != null and stage.ticks % 2 == 0
		if wild:
			for i in range(2, 6):
				last[i] -= now[i] - last[i]
		weight = 10.0 if wild else 1.0
		super()

	func _pull(b: ReferenceBlob, low: Vector2, k: Vector2) -> Vector2:
		return ((low - k) * b.units / 2.0).limit_length(10.0)

	## Measured: a tongue that hangs straight starts to swing from a deflection of about 0.02 u towards the blob.
	## ASSUMPTION: where that comes from.
	func _hang(b: ReferenceBlob) -> void:
		if held_for == 0:
			for i in range(2, 6):
				now[i].x += 0.02 * (i - 1) * signf(b.core.x - now[i].x)
		super(b)

	func let_go(b: ReferenceBlob) -> void:
		tugs += 1
		b.rope = null
		rider = null
		if tugs >= 5:
			b.wind_locks[number] = 30


## ikarinyokki: a column that throws up what stands on it. Section 15.11.
class Column extends Character:
	enum { WAIT, CROUCH, UP, BACK }
	const CLIPS := ["idle", "hajikidasi", "hajiku", "hajikimodori"]
	var threw := false
	var last_on: ReferenceBlob

	## The top is hollow. The line that sets it off lies 2.3 u above the middle and is not solid.
	func build() -> void:
		solid("ikarinyokki_column", 1.0, "c_body")

	func _line() -> float:
		return at.y - 50.1 + (bone("c_body").origin.y - 51.0 if bundle >= 0 else 0.0)

	var was_on := false
	var line_was := INF

	func update() -> void:
		if state != WAIT or stage.view.grow(60.0).has_point(at):
			step_clip()
		ticks += 1
		contacts()
		# Boxes, not touching: the ring now and at the start of the step, with the last centre.
		var on := was_on
		var line := _line()
		var strip := Rect2(at.x - 16.4, line, 32.8, 0.0).expand(Vector2(at.x, line if line_was == INF else line_was))
		line_was = line
		was_on = false
		for b: ReferenceBlob in stage.sim.blobs:
			if b.stray or b.is_ball or b.held_by:
				continue
			var area := b.bounds.expand(b.last_centroid)
			for q in b.prev:
				area = area.expand(q)
			if area.intersects(strip, true):
				was_on = true
				last_on = b
		match state:
			WAIT:
				if on:
					_go(CROUCH)
			CROUCH:
				if ticks >= 320:
					threw = on
					_go(UP if on else BACK)
			UP:
				if ticks == 2 and last_on and stage.sim.blobs.has(last_on):
					last_on.prev = last_on.pos.duplicate()
					last_on.shove(Vector2(0, -13.0))
				if ticks >= 40:
					_go(BACK)
			BACK:
				if ticks >= (140 if threw else 80):
					_go(WAIT)
		put(parts[0], Transform2D(0.0, at))
		touch_part.clear()

	func _go(next: int) -> void:
		to_state(next)
		play_clip("modoru" if next == BACK and not threw else CLIPS[next])
