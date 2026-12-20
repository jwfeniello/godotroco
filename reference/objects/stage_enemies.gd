class_name StageEnemies
extends RefCounted
## Creatures that act on blobs. docs/OBJECTS_SPEC.md 12.3 and 12.4.


## mojya: a flying biter.
class Biter extends StageNode:
	enum State { ROAM, LOOK, CHASE, TRACE, HOME, BITE, STRUCK, GONE, SLEEP, WAKE, DAZED, RISE }
	const SIGHT := 350.0
	const RADIUS := 3.9
	var hit_range := 4.0
	var hit_speed := 2.0
	var chase_pace := 1.0
	var trace_pace := 0.75
	var roam_pace := 0.5
	var home_pace := 0.5
	var roam_steps := 200
	var view_angle := PI / 4.0
	var radius := RADIUS
	var lifts := true                  ## It lifts what it bites.
	const TEAR := 106                  ## Step of the bite at which a unit comes off.
	const BITE_END := 270
	## How far the bite lifts it, at these steps.
	const LIFT_STEPS := [0, 30, 44, 66, 88, 110]
	const LIFT := [0.0, 0.0, 3.0, 10.0, 19.0, 22.0]

	var doing := State.ROAM
	var start := Vector2.ZERO
	var at := Vector2.ZERO             ## Centre, sway included.
	var before := Vector2.ZERO
	var spot := Vector2.ZERO           ## The point that moves; `at` sways around it.
	var aim := Vector2.ZERO
	var facing := Vector2.LEFT
	var roamed := 0
	var ticks := 0                     ## In the present state.
	var sway_tick := 0
	var sway_period := 100
	var sway := 7.0
	var last_seen := Vector2.ZERO
	var prey: ReferenceBlob
	var prey_point := 0
	var torn := false
	var speed := Vector2.ZERO

	func setup(_data: Dictionary) -> void:
		start = file_place().origin
		at = start
		before = start
		place()
		spot = start
		moves = true
		sway_period = randi_range(80, 119)
		sway = randi_range(5, 9)
		aim = _random_spot()
		stage.updated.append(self)

	func _area(key: String) -> Rect2:
		var r: Array = props.get(key, [-50.0, -50.0, 50.0, 50.0])
		return Rect2(start.x + r[0], start.y + r[1], r[2] - r[0], r[3] - r[1])

	func _random_spot() -> Vector2:
		var r := _area("bounding_box")
		return r.position + r.size * Vector2(randf(), randf())

	func _to(next: State) -> void:
		doing = next
		ticks = 0
		if next in [State.ROAM, State.HOME]:
			aim = _random_spot()
		if next == State.ROAM:
			roamed = 0

	func update() -> void:
		if doing == State.GONE:
			return
		ticks += 1
		before = at
		if doing != State.STRUCK and _struck():
			return
		match doing:
			State.ROAM: _roam()
			State.LOOK:
				if _sees(): _to(State.CHASE)
				elif ticks >= 160: _to(State.ROAM)
			State.CHASE: _chase()
			State.TRACE: _trace()
			State.HOME:
				if _fly(aim, home_pace): _to(State.ROAM)
			State.BITE: _bite()
			State.STRUCK: _tumble()
			_: _other()
		if doing in [State.ROAM, State.CHASE, State.HOME]:
			sway_tick += 1
			if sway_tick >= sway_period:
				sway_tick = 0
				sway_period = randi_range(80, 119)
				sway = randi_range(5, 9)
			at = spot + Vector2(0, -sway * sin(TAU * sway_tick / sway_period))
		elif doing == State.TRACE:
			at = spot

	## It lives in world space, whatever its parent does.
	func place() -> void:
		world = Transform2D(0.0, scale, 0.0, at)

	func _fly(to: Vector2, pace: float) -> bool:
		if to.distance_to(spot) > 0.01:
			facing = (to - spot).normalized()
		spot = spot.move_toward(to, pace)
		return spot == to

	func _sees() -> bool:
		prey = null
		var best := SIGHT
		for b: ReferenceBlob in stage.sim.blobs:
			var d := b.centroid - at
			if d.length() < best and absf(facing.angle_to(d)) <= view_angle and stage.sim.cast(at, b.centroid).is_empty():
				best = d.length()
				prey = b
		return prey != null

	func _roam() -> void:
		roamed += 1
		if _sees():
			_to(State.CHASE)
		elif _fly(aim, roam_pace):
			if roamed >= roam_steps:
				_tire()
				facing = [Vector2.LEFT, Vector2.RIGHT].pick_random()
			else:
				aim = _random_spot()

	func _tire() -> void:
		_to(State.LOOK)

	## For the big ones.
	func _other() -> void:
		pass

	func _chase() -> void:
		var usable := stage.sim.blobs.has(prey) and not prey.stray and prey.held_by == null and prey.carried_by == null and prey.windup < 0
		if not usable or not _area("chase_box").has_point(spot):
			_to(State.HOME)
			return
		var next := spot.move_toward(prey.centroid, chase_pace)
		if not stage.sim.cast(spot, next).is_empty():
			_to(State.HOME)
			return
		facing = (prey.centroid - spot).normalized()
		if at.distance_to(prey.centroid) <= prey.rest_radius:
			_to(State.BITE)
			torn = false
			prey.held_by = self
			prey.end_mode()
			prey_point = 0
			for i in prey.pos.size():
				if prey.pos[i].distance_squared_to(at) < prey.pos[prey_point].distance_squared_to(at):
					prey_point = i
			spot = at
			stage.thing_changed.emit(self, "bite", 1)
			return
		if not stage.sim.cast(at, prey.centroid).is_empty() or at.distance_to(prey.centroid) > SIGHT:
			_to(State.TRACE)
			return
		last_seen = prey.centroid
		spot = next

	func _trace() -> void:
		_fly(last_seen, trace_pace)
		if _sees(): _to(State.CHASE)
		elif not _area("chase_box").has_point(spot): _to(State.HOME)
		elif spot.distance_to(last_seen) <= 10.0: _to(State.LOOK)

	func _bite() -> void:
		var lift: float = LIFT[-1]
		for i in LIFT.size() - 1:
			if ticks >= LIFT_STEPS[i] and ticks < LIFT_STEPS[i + 1]:
				lift = remap(ticks, LIFT_STEPS[i], LIFT_STEPS[i + 1], LIFT[i], LIFT[i + 1])
		at = spot + stage.sim.level_up() * (lift if lifts else 0.0)
		if not torn:
			if not stage.sim.blobs.has(prey):
				_to(State.ROAM)
				stage.thing_changed.emit(self, "fed", 1)
				return
			prey.pos[prey_point] = at + Vector2(0, 0.35)
			prey.prev[prey_point] = prey.pos[prey_point]
			if ticks >= TEAR and stage.sim.blobs.size() < ReferenceSim.MAX_BODIES:
				torn = true
				prey.held_by = null
				stage.sim.take_units(prey, mouthful(prey))
				prey = null
		if ticks >= BITE_END:
			spot = at
			_to(State.ROAM)
			stage.thing_changed.emit(self, "fed", 1)

	func mouthful(_b: ReferenceBlob) -> int:
		return 1

	func _struck() -> bool:
		var own := at - before
		for b: ReferenceBlob in stage.sim.blobs:
			if b == prey and doing == State.BITE:
				continue
			var gap := at - b.centroid
			if gap.length() > b.rest_radius + hit_range:
				continue
			var v := b.centroid - b.last_centroid
			if (v - own).length() > hit_speed and v.dot(gap) > 0.0:
				b.prev = b.pos.duplicate()
				if b.stray:
					continue
				speed = (at - b.last_centroid).normalized() * v.length()
				if doing == State.BITE and prey and stage.sim.blobs.has(prey):
					prey.held_by = null
				if doing == State.BITE and torn and stage.sim.total_units() < stage.sim.params.max_units:
					stage.sim.spawn(at, 1)     # A torn unit that was not swallowed yet is freed.
				prey = null
				_to(State.STRUCK)
				fire("out_died")
				stage.thing_changed.emit(self, "hit", 1)
				return true
			b.shove(-gap.normalized() * minf(1.0, 0.3 * v.length()))
		return false

	func _tumble() -> void:
		speed = speed * 0.975 + stage.sim.gravity_now()
		var from := at - speed.normalized() * radius
		var hit := stage.sim.cast(from, at + speed)
		if not hit.is_empty():
			var t := Clinging.direction_of(stage.sim, hit)
			speed = t * t.dot(speed) * 2.0 - speed
			if ticks >= 30 and t.x > 0.0:     # Floors run left to right.
				_vanish()
				return
		at += speed
		if ticks > 72 and ticks <= 172 and radius == RADIUS:
			at += Vector2(0, 0.19)             # A drop that belongs to its animation.
		if ticks >= 301:
			_vanish()

	func _vanish() -> void:
		_to(State.GONE)
		stage.thing_changed.emit(self, "gone", 1)


## ojya and ojyajya: big biters that take several hits. Section 15.2.
class BigBiter extends Biter:
	const NEEDED := [1.0, 1.3, 1.7, 2.0]
	const DAZE := [300, 240, 180, 120]
	var level := 0
	var lives := 3
	var rest := 0

	func setup(data: Dictionary) -> void:
		super(data)
		lives = 5 if type == "ojyajya" else 3
		radius = 13.0
		hit_range = 8.0
		home_pace = 1.0
		view_angle = PI / 2.0
		lifts = false
		_set_level(clampi(int(props.get("level", 0)), 0, 3))

	func _set_level(to: int) -> void:
		level = to
		hit_speed = NEEDED[level]
		chase_pace = level + 1.0
		trace_pace = 0.75 * (level + 1)
		roam_pace = 0.5 * (level + 1)
		roam_steps = 200 + 100 * level

	func mouthful(b: ReferenceBlob) -> int:
		return maxi(1, b.units >> 2)

	func _tire() -> void:
		_to(State.SLEEP)
		rest = [randi_range(300, 599), randi_range(250, 499), randi_range(200, 399), randi_range(100, 299)][level] + 60

	func _other() -> void:
		match doing:
			State.SLEEP: if ticks >= rest: _to(State.WAKE)
			State.WAKE: if ticks >= 30: _to(State.LOOK)
			State.DAZED: if ticks >= DAZE[level]: _to(State.RISE)
			State.RISE: if ticks >= 128: _to(State.ROAM)

	func _struck() -> bool:
		if doing == State.RISE:
			return false
		var own := at - before
		for b: ReferenceBlob in stage.sim.blobs:
			if b.stray or b == prey and doing == State.BITE:
				continue
			var gap := at - b.centroid
			if gap.length() > b.rest_radius + hit_range:
				continue
			var v := b.centroid - b.last_centroid
			var dazed := doing == State.DAZED
			var weight := 1.0 if b.units >= 4 else (0.5 + (b.units - 1) / 6.0 if dazed else b.units / 4.0)
			if (v * weight - own).length() > hit_speed and (dazed or v.dot(gap) > 0.0):
				b.prev = b.pos.duplicate()
				if dazed:
					b.shove(-gap.normalized() * minf(1.0, 0.3 * v.length()))
					lives -= 1
					_set_level(maxi(0, level - 1))
					if lives <= 0:
						fire("out_died")
						_vanish()
					else:
						_to(State.RISE)
				else:
					if doing == State.BITE and prey and stage.sim.blobs.has(prey):
						prey.held_by = null
					prey = null
					speed = v * 2.0
					_to(State.STRUCK)
				stage.thing_changed.emit(self, "hit", 1)
				return true
			b.shove(-gap.normalized() * minf(1.0, 0.3 * v.length()))
		return false

	## Knocked away, but not hurt by it.
	func _tumble() -> void:
		speed = speed * 0.94 + stage.sim.gravity_now()
		var hit := stage.sim.cast(at - speed.normalized() * radius, at + speed)
		var floor_hit := false
		if not hit.is_empty():
			var t := Clinging.direction_of(stage.sim, hit)
			speed = t * t.dot(speed) * 2.0 - speed
			floor_hit = t.x > 0.0
		at += speed
		spot = at
		if ticks >= 30 and floor_hit or ticks >= 301:
			_to(State.DAZED)


## bottyoro: hovers and lobs spikes to the left and right in turn.
class Shooter extends StageNode:
	const PATH := [Vector2(0, 0), Vector2(-6.2, -6.4), Vector2(-7.7, -2.4), Vector2(-7.0, 0.3), Vector2(-1.1, -5.7), Vector2(-0.7, -3.1), Vector2(-0.5, -0.2),
			Vector2(5.5, -5.7), Vector2(8.8, -4.1), Vector2(9.5, 0.8), Vector2(5.7, -3.5), Vector2(2.5, -4.6), Vector2(0.8, -1.3), Vector2(0, 0)]
	var surface := Surface.new()
	var start := Vector2.ZERO
	var hover := 0
	var ticks := 0                 ## Of the 200-step shooting animation; 0 while hovering.
	var pause := 0
	var leftwards := true
	var dying := 0
	var shot_at := Vector2.ZERO
	var shot_speed := Vector2.ZERO
	var shot_ticks := -1           ## -1: no shot in the air.
	var pushed := Vector2.ZERO
	var toucher: ReferenceBlob

	func setup(_data: Dictionary) -> void:
		start = pos
		moves = true
		surface.node = self
		surface.load_outline("bottyoro")
		surface.rate = 0.9
		surface.on_contact = func(b: ReferenceBlob, _i: int, _f: Vector2, _v: Vector2, _s: int) -> void:
			if not b.stray and dying == 0 and toucher == null:
				toucher = b
				take_blow()
		surface.follow(world, true)
		stage.surfaces.append(surface)
		stage.updated.append(self)
		stage.shooters.append(self)

	func update() -> void:
		_fly_shot()
		if not active:
			return
		if toucher and dying == 0:
			dying = 1
			fire("out_died")
			stage.thing_changed.emit(self, "defeated", 1)
		if dying > 0:
			dying += 1
			pos = start + _hover_at() + pushed + Vector2(remap(minf(dying, 142.0), 0, 142, 0, 12), -remap(minf(dying, 112.0), 0, 112, 0, 24))
			if dying > 142:
				active = false
				surface.solid = false
				stage.thing_changed.emit(self, "gone", 1)
			return
		if not stage.view.intersects(box("bounding_box")):
			return
		if pause > 0 and ticks == 0:
			pause -= 1
			hover = (hover + 1) % 200
		else:
			if ticks == 0:
				stage.thing_changed.emit(self, "shoot", 1)
			ticks += 1
			if ticks == 47:
				shot_at = world.origin
				shot_speed = Vector2(-0.5 if leftwards else 0.5, -1.5)
				shot_ticks = 0
				leftwards = not leftwards
				pause = 90
				fire("out_fired")
			if ticks >= 200:
				ticks = 0
		pos = start + _hover_at()

	## At the first contact the blob stops dead and the shooter takes its speed. Points pushed later in the
	## same step keep that push. Measured in 4-2.
	func take_blow() -> void:
		var v := toucher.centroid - toucher.last_centroid
		pushed = (world.origin - toucher.centroid).normalized() * v.length()
		toucher.prev = toucher.pos.duplicate()

	func _hover_at() -> Vector2:
		var f := hover / 16.0
		return PATH[int(f)].lerp(PATH[mini(int(f) + 1, PATH.size() - 1)], f - int(f))

	func _fly_shot() -> void:
		if shot_ticks < 0:
			return
		shot_ticks += 1
		shot_speed.y += 0.05
		var to := shot_at + shot_speed
		if shot_ticks > 120 or not stage.sim.cast(shot_at, to).is_empty():
			shot_ticks = -1
			return
		shot_at = to
		for b: ReferenceBlob in stage.sim.blobs.duplicate():
			if not b.stray and StageObjects.reaches(b, shot_at, 4.0):
				fire("out_hit")
				stage.sim.hurt(b, b.core)     # No push: the pieces only lose hold of each other.
				shot_ticks = -1
				return
