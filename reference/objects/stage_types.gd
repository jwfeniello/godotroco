class_name StageTypes
extends RefCounted
## Builds level objects by type name, and holds zones, logic nodes, triggers, pickups and
## stage flow. Section numbers refer to docs/OBJECTS_SPEC.md.


static func create(data: Dictionary) -> StageNode:
	var type: String = data.name
	match type:
		"moving", "moveplus", "movenull", "movingbg":
			return StagePlatforms.Mover.new() if data.has("tracks") or data.has("mesh") else StageNode.new()
		"rolling", "rollhana": return StagePlatforms.Rolling.new()
		"hana": return StagePlatforms.Flower.new()
		"hanage": return StagePlatforms.Grass.new()
		"trampoline", "oneway": return StagePlatforms.Trampoline.new()
		"softbody", "softstage", "jumpbody": return StagePlatforms.Jelly.new()
		"seesaw": return StagePlatforms.Seesaw.new()
		"bane": return StagePlatforms.SpringPlatform.new()
		"vertrider": return StagePlatforms.VertRider.new()
		"kenban": return StagePlatforms.Key.new()
		"drum": return StagePlatforms.Drum.new()
		"bumper": return StagePlatforms.Bumper.new()
		"toppu", "pitching_toppu": return Gust.new()
		"kaze": return Wind.new()
		"kawa": return Stream.new()
		"loco_katasa": return Stiffness.new()
		"gravity_box": return GravityBox.new()
		"delay": return Delay.new()
		"dummy": return Relay.new()
		"switch", "switch1kai": return Switch.new()
		"sequencer": return Sequencer.new()
		"countdown": return Countdown.new()
		"counter": return Ticker.new()
		"forcefilter": return ForceFilter.new()
		"transition": return Transition.new()
		"area_trigger", "poly_trigger": return AreaTrigger.new()
		"split_immediate": return SplitArea.new()
		"muimui": return MuiMui.new()
		"petton_create": return BlobMaker.new()
		"sigemi": return Bush.new()
		"shukuhou": return Blossom.new()
		"animplus": return GoalHouse.new()
		"goalscore": return Score.new()
		"stay_area", "mui_area": return StayArea.new()
		"hint": return Hint.new()
		"pick_area": return Hand.new()
		"group_range_change": return GroupRange.new()
		"sousa": return PlayerControl.new()
		"fixed_camera", "anim_camera": return FixedCamera.new()
		"frontanim", "frontplus": return FrontAnim.new()
		"world_rotate": return WorldTurn.new()
		"stagecleared": return Cleared.new()
		"uneune", "uneplus": return StagePlatforms.WavingGround.new()
		"tutorialmuimui": return StageOpening.Guide.new()
		"water": return StageWater.Water.new()
		"rope": return StageWater.Rope.new()
		"cball": return Ball.new()
		"mojya": return StageEnemies.Biter.new()
		"chuppa": return StageCharacters.Launcher.new()
		"kojya": return StageCharacters.Clinger.new()
		"kerakera": return StageCharacters.Laugher.new()
		"unfuku": return StageCharacters.Painter.new()
		"musukusu": return StageCharacters.Lurker.new()
		"gamumut": return StageCharacters.Blower.new()
		"capricho": return StageCharacters.Trap.new()
		"domingo": return StageCharacters.Runaway.new()
		"moon", "sun", "konyokki", "muimuisleep": return StageCharacters.SongEvent.new()
		"kabenyokki", "nenyokki", "kunamama": return StageCharacters.Singer.new()
		"kunakuna": return StageCharacters.Ferry.new()
		"kocchi": return StageCharacters.HopZone.new()
		"putoragenyo": return StageCharacters.Tongue.new()
		"ikarinyokki": return StageCharacters.Column.new()
		"ojya", "ojyajya": return StageEnemies.BigBiter.new()
		"bottyoro": return StageEnemies.Shooter.new()
		"goalevent": return Goal.new()
		"stageopen", "stageready", "waitbutton": return StageOpening.Ready.new()
		"start": return StageOpening.Start.new()
		"cball_detect_area": return StageOpening.DetectArea.new()
		"vartracktrue_b": return StageOpening.TalkWatch.new()
		"vartrue_b": return StageOpening.FinishedBefore.new()
	if type.begins_with("hakarisw_"):
		return AreaTrigger.new()
	if type.begins_with("mi_"):
		return FruitPlant.new()
	if type.begins_with("toge"):
		return Spike.new()
	if type.begins_with("kinomi_"):
		return Berry.new()
	if type.begins_with("coin_") or type.begins_with("kcoin_") or type.begins_with("mcoin_") or type == "event_item":
		return Coin.new()
	return StageNode.new()


## Area effects that can be switched.
class Zone extends StageNode:
	## The upright box around a line with a width, but without round ends.
	static func tube_box(a: Vector2, d: Vector2, width: float) -> Rect2:
		var u := (d - a).normalized().abs()
		return Rect2(a, Vector2.ZERO).expand(d).grow_individual(width * u.y, width * u.x, width * u.y, width * u.x)

	func setup(_data: Dictionary) -> void:
		active = props.get("startoff", 0) == 0
		stage.updated.append(self)
		(stage.zones if self is Gust or self is Stream or self is GravityBox else stage.affecting).append(self)

	func update() -> void:
		if took("in_on"): active = true
		if took("in_off"): active = false


## toppu: gusts. Section 7.1.
class Gust extends Zone:
	func affect(b: ReferenceBlob) -> void:
		var r: Array = props.rotrect
		var a := world * Vector2(r[0], r[1])
		var d := world * Vector2(r[2], r[3]) - a
		var c := b.core            # Its centre after this step's move, before any contact or zone.
		var t := (c - a).dot(d) / maxf(d.length_squared(), 0.0001)
		var half: float = r[4] * world.x.length() + (0.0 if props.get("detect_center", 0) else b.rest_radius)
		if t < 0.0 or t > 1.0 or absf((c - a).cross(d.normalized())) > half:
			return
		if not tube_box(a, a + d, r[4] * world.x.length()).intersects(b.zone_box, true):
			return
		b.in_gust = true
		b.wet = b.wet or props.get("fountain", 0) != 0
		var strength: float = props.get("strength", 0.0)
		var accel: float = props.get("accel", 1.0)
		if type == "pitching_toppu":
			strength = props.get("strength%02dv" % b.units, strength)
			accel = props.get("accel%02dv" % b.units, accel)
		var force := strength * (1.0 - 0.75 * (b.units - 1) / 19.0) * b.gust_ticks / (60.0 * maxf(accel, 0.0001))
		b.shove(Vector2.UP.rotated(props.direction) * force)
		if props.get("limit_speed", 0.0) > 0.0:
			b.limit_speed(props.limit_speed)
		if props.get("split", 0) and b.units > 1 and b.windup < 0:
			b.windup = 0


## kaze: wind that carries blobs along a path. Section 7.2.
class Wind extends Zone:
	var path := PackedVector2Array()
	var number := ""

	func setup(data: Dictionary) -> void:
		super(data)
		for i in range(0, props.path.size(), 2):
			path.append(world * Vector2(props.path[i], props.path[i + 1]))
		var full: String = data.path
		number = full.substr(full.rstrip("0123456789").length())

	func affect(b: ReferenceBlob) -> void:
		if b.carried_by != self:
			if b.carried_by != null or b.wind_locks.get(number, 0) > 0:
				return
			# Tested where the last contacts began. The last tube catches nothing. Near the path's ends
			# the plain box around a tube decides, which has no round ends. PHYSICS_SPEC 5.5.1.
			var reach: float = props.width + b.rest_radius
			for i in path.size() - 2:
				if tube_box(path[i], path[i + 1], props.width).intersects(b.zone_box) and Geometry2D.get_closest_point_to_segment(b.core, path[i], path[i + 1]).distance_to(b.core) <= reach:
					b.carried_by = self
					b.carried_to = i + 1
					if props.no_split == 0 and b.units > 1 and b.windup < 0:
						b.windup = 0
					break
			if b.carried_by != self:
				return
		var to := path[b.carried_to] - b.core
		b.limit_speed(4.0)
		b.shove(to.normalized() * float(props.strength) * (1.0 - 0.75 * (b.units - 1) / 19.0))
		# Measured: a passed point still pulls once more; the next one takes over a step later.
		if to.dot(path[b.carried_to] - path[b.carried_to - 1]) <= 0.0:
			b.carried_to += 1
			if b.carried_to >= path.size():
				release(b)

	func release(b: ReferenceBlob) -> void:
		b.carried_by = null
		b.wind_locks[number] = 120

	func update() -> void:
		super()
		if not active:
			for b: ReferenceBlob in stage.sim.blobs:
				if b.carried_by == self:
					release(b)


## kawa: streams and conveyors. Section 7.3.
class Stream extends Zone:
	var path := PackedVector2Array()
	var order := []

	func setup(data: Dictionary) -> void:
		super(data)
		for i in range(0, props.path.size(), 2):
			path.append(world * Vector2(props.path[i], props.path[i + 1]))
		# Of two pieces within reach, the one that comes first in the order of contacts counts.
		var turns := {}
		for i in path.size() - 1:
			var around := tube_box(path[i], path[i + 1], props.width)
			turns[(stage.sim.order.place(around.position, around.end) << 16) - i] = i
		var keys := turns.keys()
		keys.sort()
		for key: int in keys:
			order.append(turns[key])

	func affect(b: ReferenceBlob) -> void:
		var around := b.zone_box
		for i: int in order:
			if not tube_box(path[i], path[i + 1], props.width).intersects(around, true):
				continue
			if Geometry2D.get_closest_point_to_segment(b.core, path[i], path[i + 1]).distance_to(b.core) > props.width + b.rest_radius:
				continue
			var d := (path[i + 1] - path[i]).normalized()
			var rightward := d if d.x >= 0.0 else -d
			for k in b.pos.size():
				if absf(d.x) < 0.0001 or rightward.cross(b.pos[k] - path[i]) > 0.0:
					b.pos[k] += d
					b.prev[k] = b.pos[k] - (b.pos[k] - b.prev[k]).limit_length(props.speed)
			b.extra_support = true
			b.wet = b.wet or props.get("water", 0) != 0
			return


## stay_area, mui_area: blobs inside do not start to idle, or stay planted. Section 16.1.
class StayArea extends Zone:
	func affect(b: ReferenceBlob) -> void:
		if not b.stray and box("stay_box").has_point(b.core):
			b.staying = 1 if props.get("stand", 0) == 0 else (3 if type == "mui_area" else 2)


## hint: makes blobs curious. Section 16.5.
class Hint extends Zone:
	func affect(b: ReferenceBlob) -> void:
		if not b.stray and props.has("hint_box") and box("hint_box").has_point(b.core):
			b.curious = true


## pick_area: a hand that holds a blob by one point. Section 16.3.
class Hand extends Zone:
	var guest: ReferenceBlob
	var point := 0

	func update() -> void:
		super()
		if guest and (not active or not stage.sim.blobs.has(guest)):
			guest.held_by = null
			guest = null
		if guest:
			guest.pos[point] = box("pick_box").get_center()

	func affect(b: ReferenceBlob) -> void:
		if guest or b.stray or b.held_by or b.carried_by or b.busy or b.rope:
			return
		var area := box("pick_box")
		var best := INF
		for i in b.pos.size():
			if area.has_point(b.pos[i]) and b.pos[i].distance_to(area.get_center()) < best:
				best = b.pos[i].distance_to(area.get_center())
				point = i
		if best < INF:
			guest = b
			b.held_by = self
			b.end_mode()


## group_range_change: how far blobs may spread before some count as left behind. Section 16.2.
class GroupRange extends StageNode:
	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_start"):
			stage.join_goal = props.get("group_in_range", 250.0)
		if took("in_stop"):
			stage.join_goal = 250.0
		if props.get("immediate", 0) and stage.join_goal == props.get("group_in_range", 250.0):
			stage.join_within = stage.join_goal


## frontanim: an animation in front of the stage: "START" at the beginning and the letters after losing. Its signals
## hand control to the player and end the stage.
class FrontAnim extends StageNode:
	var clips := []                    ## [name, ticks]: beginning, then perhaps a waiting loop and an end.
	var at := -1
	var left := 0

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)
		if stage.models:
			for node: Dictionary in stage.models.data.nodes:
				if node.id == id and node.has("bundles"):
					var bundle: int = node.bundles[0][0]
					for clip: Array in stage.models.data.bundles[bundle].clips:
						clips.append([clip[0], stage.models.clip_ticks(bundle, stage.models.clip_index(bundle, clip[0]))])
		if clips.is_empty():
			clips = [["", 60]]

	func _play(which: int) -> void:
		at = which
		left = maxi(1, clips[at][1])
		stage.thing_changed.emit(self, "front", at)

	func update() -> void:
		if took("in_start"):
			_play(0)
			fire("out_start")
		if took("in_finish") and at >= 0 and at < clips.size() - 1:
			_play(clips.size() - 1)
		if left > 0:
			left -= 1
			if left == 0:
				if at == clips.size() - 1:
					fire("out_finish")
					stage.thing_changed.emit(self, "front", -1)
				else:
					_play(1)                 # The waiting loop goes on until in_finish.


## sousa: switches the player's control. Section 16.6.
class PlayerControl extends StageNode:
	var off_for := 0

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_stop"):
			stage.controls.locked = true
			off_for = 1
		if took("in_start"):
			stage.controls.locked = false
			stage.sim.begun = true         # The first one starts the stage itself.
			off_for = 0
		if off_for > 0:
			off_for += 1
			if off_for > 2400 and not stage.finished and stage.intro != StageObjects.Intro.FRIEND:      # Never lock a player out for good.
				stage.controls.locked = false
				off_for = 0


## fixed_camera, anim_camera: while one is on it pulls the tilt, and so gravity, to its own roll, which is
## 0 in all stages. Section 16.8.
class FixedCamera extends StageNode:
	var weight := 0.0                  ## Before easing.
	var pace := 0.0                    ## Change per step.
	var ride := 0                      ## Steps its own movement takes.
	var riding := -1

	func setup(data: Dictionary) -> void:
		stage.updated.append(self)
		if not tracks.is_empty():
			ride = int((tracks[data.lead].last - tracks[data.lead].first) * 2.0)
		for input: String in inputs:                # Flags set in the level file start nothing here.
			stage.state[inputs[input]] = 0

	func update() -> void:
		if took("in_start"):
			stage.fixed_camera = self
			weight = 0.0 if props.duration_start > 0.0 else 1.0
			pace = 1.0 / maxf(1.0, props.duration_start * 2.0)
			riding = 0
		if riding >= 0:
			riding += 1
			if riding > ride:
				riding = -1
				fire("out_finish")
		if took("in_stop") and stage.fixed_camera == self:
			pace = -1.0 / maxf(1.0, props.duration_stop * 2.0)

	func pull(tilt: float) -> float:
		weight = clampf(weight + pace, 0.0, 1.0)
		if weight == 0.0 and pace < 0.0:
			stage.fixed_camera = null
		return tilt * (1.0 - (1.0 - cos(PI * weight)) / 2.0)


## loco_katasa. PHYSICS_SPEC 5.5: both the boxes and the round-ended line must match.
class Stiffness extends Zone:
	var from := Vector2.ZERO
	var to := Vector2.ZERO
	var half := 0.0
	var area := Rect2()

	func setup(data: Dictionary) -> void:
		super(data)
		stage.affecting.erase(self)
		stage.stiff_areas.append(self)
		var r: Array = props.rotrect
		from = world * Vector2(r[0], r[1])
		to = world * Vector2(r[2], r[3])
		half = r[4] * world.x.length()
		var side := (to - from).normalized().orthogonal() * half
		area = Rect2(from + side, Vector2.ZERO).expand(from - side).expand(to + side).expand(to - side)

	func holds(b: ReferenceBlob) -> bool:
		return active and area.intersects(b.bounds) \
				and Geometry2D.get_closest_point_to_segment(b.core, from, to).distance_to(b.core) <= half + b.rest_radius


class GravityBox extends Zone:
	func affect(b: ReferenceBlob) -> void:
		if box("bounding_box").intersects(b.zone_box):      # PHYSICS_SPEC 5.5.1: only the boxes count.
			b.gravity_scale = props.gravity_power / 5.0


## Logic nodes. Section 8.2. Stored times are in 1/30 s.
class Delay extends StageNode:
	var left := 0.0

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if left > 0.0:
			left -= 0.5
			if left <= 0.0:
				fire("out_finish")
		if took("in_start") and left <= 0.0:
			left = props.delay


class Relay extends StageNode:
	func signalled(_input: String, strength: float) -> bool:
		fire("out_signal", strength)
		return true


class Switch extends StageNode:
	var spent := false

	func setup(_data: Dictionary) -> void:
		active = props.get("startoff", 0) == 0

	func signalled(input: String, strength: float) -> bool:
		match input:
			"in_on": active = true
			"in_off": active = false
			"in_signal":
				if active and not spent:
					spent = type == "switch1kai"
					fire("out_signal", strength)
		return true


class Sequencer extends StageNode:
	const NAMES := ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
	var at := 0

	func signalled(_input: String, strength: float) -> bool:
		fire("out_" + NAMES[at % NAMES.size()], strength)
		at = (at + 1) % maxi(1, int(props.count))
		return true


class Countdown extends StageNode:
	var count := 0

	func signalled(input: String, strength: float) -> bool:
		count += 1 if input == "in_down" else -1
		if count == int(props.count):
			count = 0
			fire("out_finish", strength)
		return true


class Ticker extends StageNode:
	var left := 0.0
	var on := false

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_start"): on = true
		if took("in_stop"): on = false
		if on:
			left -= 0.5
			if left <= 0.0:
				left = maxf(props.get("delay", 30.0), 0.5)
				fire("out_tick")


class ForceFilter extends StageNode:
	func signalled(_input: String, strength: float) -> bool:
		if strength > props.force:
			fire("out_signal", strength)
		return true


class Transition extends StageNode:
	var since := 100
	var on := false
	var held := 0.0

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		since = 0 if took("in_trigger") else since + 1
		var want := since <= 2
		held = held + 0.5 if want != on else 0.0
		if want != on and held > props.delay:
			on = want
			held = 0.0
			fire("out_on" if on else "out_off")


## area_trigger, poly_trigger and the weighing platform. Section 9.1.
class AreaTrigger extends StageNode:
	var polygon := PackedVector2Array()
	var condition := "out_empty"
	var held := 0.0
	var told := true

	func setup(data: Dictionary) -> void:
		if type == "poly_trigger" and data.has("mesh"):
			polygon = LevelData.longest_loop(data.mesh)
		stage.updated.append(self)

	func update() -> void:
		if took("in_clear"):
			active = false
		if not active:
			return
		var area := box("bounding_box")
		var back := world.affine_inverse() if polygon.size() else Transform2D.IDENTITY
		var count := stage.units_inside(func(at: Vector2) -> bool:
			return area.has_point(at) and (polygon.is_empty() or Geometry2D.is_point_in_polygon(back * at, polygon)))
		var needed: int = stage.sim.total_units() if props.get("all", 0) else maxi(1, int(props.get("kazu", 1)))
		var now := "out_empty" if count == 0 else "out_finish" if count >= needed else "out_tarinai"
		if now != condition:
			condition = now
			held = 0.0
			told = false
		if not told:
			held += 0.5
			if held > props.get("delay_" + now.trim_prefix("out_"), 0.0):
				told = true
				fire(now)


## split_immediate. Section 9.2.
class SplitArea extends Zone:
	func affect(b: ReferenceBlob) -> void:
		if b.units >= 2 and b.age >= 17 and not b.stray and box("bounding_box").has_point(b.core):
			b.split_into = int(props.split_num) if props.split_num > 0 else b.units


## mi_*: plants with fruit. Section 10.2.
class FruitPlant extends StageNode:
	const SPOTS := [[Vector2(-0.2, -4.5)], [Vector2(0, -25.7)], [Vector2(-11.4, -16.9), Vector2(-6.9, -35.7), Vector2(12.6, -11.0), Vector2(7.8, -26.2), Vector2(0.6, -41.9)]]
	const GROW := [1.97, 3.97, 6.3]
	const EDIBLE := [1.2, 3.1, 4.2]
	enum { HIDDEN, SPROUTING, SPROUT, GROWING, READY }
	var growth := HIDDEN
	var clock := 0.0
	var eaten := {}
	var by_nearness := false
	var wants_fruit := false
	var kind := 0

	func setup(_data: Dictionary) -> void:
		kind = clampi(int(props.miType), 0, 2)
		growth = [HIDDEN, SPROUT, READY][clampi(int(props.currentState), 0, 2)]
		by_nearness = _starts_on("in_futaba") and _starts_on("in_mi")
		stage.total_fruit += SPOTS[kind].size()
		stage.updated.append(self)

	func _starts_on(input: String) -> bool:
		return inputs.has(input) and stage.state[inputs[input]] != 0

	func can_eat(i: int) -> bool:
		return not eaten.has(i) and (growth == READY or (growth == GROWING and clock >= EDIBLE[kind]))

	func update() -> void:
		clock += 1.0 / 60.0
		var go := false
		if by_nearness and growth in [HIDDEN, SPROUT]:
			var spot := world * Vector2(0, -10)
			for b: ReferenceBlob in stage.sim.blobs:
				var d := (b.centroid - spot).abs()
				go = go or maxf(d.x, d.y) <= b.rest_radius + 10.0
		elif not by_nearness:
			if took("in_mi"):
				go = true
				wants_fruit = true
			elif took("in_futaba"):
				go = growth == HIDDEN
				by_nearness = true
		match growth:
			HIDDEN:
				if go:
					_to(SPROUTING)
					fire("out_start")
			SPROUTING:
				if clock >= 2.0:
					_to(GROWING if wants_fruit else SPROUT)
			SPROUT:
				if go:
					_to(GROWING)
			GROWING:
				if clock >= GROW[kind]:
					_to(READY)
		if growth < GROWING or eaten.size() == SPOTS[kind].size() or world.x.length() < 0.83:
			return
		# Measured: two meals of one recording were always a multiple of 3 steps apart, and up to 2 steps late.
		if (stage.ticks + stage.meal_phase) % 3 != 0:
			return
		for i in SPOTS[kind].size():
			if not can_eat(i):
				continue
			var at: Vector2 = world * SPOTS[kind][i]
			for b: ReferenceBlob in stage.sim.blobs:
				if not b.stray and StageObjects.reaches(b, at, 4.0):
					eaten[i] = true
					stage.thing_changed.emit(self, "eaten", i)
					stage.sim.grow(b)
					stage.sim.mood = mini(100, stage.sim.mood + 10)
					stage.fruit_taken.emit()
					fire("out_taken")
					if eaten.size() == SPOTS[kind].size():
						fire("out_alltaken")
					break

	func _to(next: int) -> void:
		growth = next
		clock = 0.0
		stage.thing_changed.emit(self, "plant", next)


## Coins, hidden coins and items. Section 10.3.
class Coin extends StageNode:
	var taken := false
	var radius := 9.85
	var hidden := false
	var clock := -1.0
	var length := 0.0
	var phase := 0.0

	func setup(_data: Dictionary) -> void:
		if type.ends_with("_ten") or type.ends_with("item"):
			radius = 8.5
		hidden = type.begins_with("kcoin") or type == "event_item"
		phase = fposmod(index * 2.399, TAU)
		for t: Dictionary in tracks.values():
			length = maxf(length, (t.last - t.first) / 30.0)
		if hidden:
			stage.updated.append(self)
		stage.coins.append(self)

	func shown() -> bool:
		return not taken and not hidden

	func spot() -> Vector2:
		if type == "coin_simple" or props.get("moveType", 0) > 1:
			return world.origin
		return world.origin - Vector2(0, 1.5 * sin(phase + stage.ticks * 0.1))

	func update() -> void:
		if not hidden:
			return
		if clock < 0.0:
			if took("in_start"):
				clock = 0.0
			return
		clock += 1.0 / 60.0
		if not tracks.is_empty():
			pose(clock)
			place()
		hidden = clock < length
		if not hidden:
			stage.thing_changed.emit(self, "shown", 1)

	func take() -> void:
		taken = true
		stage.thing_changed.emit(self, "taken", 1)
		fire("out_taken")
		if props.has("item_id"):
			stage.item_taken.emit(int(props.item_id))
		else:
			stage.coin_taken.emit(int(props.get("numCoins", 1)))


## Something that keeps a blob busy for a while: a berry to eat or a bush to search.
class Busywork extends StageNode:
	var worker: ReferenceBlob
	var ticks := 0
	var spent := false

	func begin(b: ReferenceBlob) -> void:
		if self is Bush:
			b.play("shigemi", 120)
		else:
			b.ate = true               # The gulp starts in the next step.
		worker = b
		ticks = 0
		b.busy = true

	## True once, when `length` steps have passed. `interrupted` ends it early.
	func work(length: int) -> bool:
		ticks += 1
		return ticks >= length

	func interrupted() -> bool:
		return not stage.sim.blobs.has(worker) or worker.was_knocked(stage.sim.up()) or worker.windup >= 0 \
				or stage.sim.released_jump and worker.mode == ReferenceBlob.Mode.NONE      # It jumped. Measured in 2-7.

	func end() -> void:
		if stage.sim.blobs.has(worker):
			worker.busy = false
		worker = null


## kinomi_*: solid berries that get eaten. Section 10.4.
class Berry extends Busywork:
	var surface := Surface.new()

	func setup(_data: Dictionary) -> void:
		surface.load_outline(type if Outlines.ALL.has(type) else "kinomi_a")
		surface.rate = 0.9
		surface.node = self
		surface.on_contact = func(b: ReferenceBlob, _i: int, _f: Vector2, _v: Vector2, _s: int) -> void:
			if not spent and not b.stray and not b.busy:
				spent = true
				begin(b)
		surface.follow(world, true)
		stage.surfaces.append(surface)
		stage.updated.append(self)

	func update() -> void:
		if worker == null:
			return
		if surface.solid:
			surface.solid = false
			stage.thing_changed.emit(self, "gone", 1)
			stage.thing_changed.emit(self, "munch", worker.id)
		if work(100) or interrupted():
			end()
			fire("out_taken")


## sigemi: a bush that a blob searches. Section 13.6.
class Bush extends Busywork:
	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if spent:
			return
		if worker == null:
			for b: ReferenceBlob in stage.sim.blobs:
				if not b.stray and not b.busy and StageObjects.reaches(b, world.origin, 2.0):
					begin(b)
					stage.thing_changed.emit(self, "search", b.id)
					return
		elif interrupted():
			end()
		elif work(130):
			spent = true
			end()
			fire("out_found")


## world_rotate: turns gravity and the camera. Section 11.4.
class WorldTurn extends StageNode:
	var from := 0.0
	var ticks := -1

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_rotate"):
			from = stage.sim.world_turn
			ticks = 0
		if ticks < 0:
			return
		ticks += 1
		var u := minf(1.0, ticks / maxf(2.0 * float(props.duration), 1.0))
		# Positive angles in the data turn gravity to the left.
		stage.sim.world_turn = from - deg_to_rad(props.rotate) * 0.5 * (1.0 - cos(PI * u))
		if u >= 1.0:
			ticks = -1


## stagecleared: wins the stage without a goal. Section 11.4.
class Cleared extends StageNode:
	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_clear") and not stage.finished:
			stage.finished = true
			var count := 0
			for b: ReferenceBlob in stage.sim.blobs:
				count += 0 if b.stray else b.units
			stage.goal_reached.emit(maxi(1, count))


## muimui: found when its template signals. Section 10.5.
class MuiMui extends StageNode:
	## Its farewell animation, "muimui_jump_exit". The player has no control until it is over.
	## ASSUMPTION: that it starts at once. In the real game control was still off after 100 steps.
	const FAREWELL := 156
	var found := false
	var left := 0

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if not found and took("in_finish"):
			found = true
			left = FAREWELL
			fire("out_get")
		if left > 0:
			left -= 1
			if left == 0:
				fire("out_finish")


class BlobMaker extends StageNode:
	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_start") and stage.sim.total_units() < stage.sim.params.max_units:
			stage.sim.spawn(world.origin, 1)
			stage.thing_changed.emit(self, "created", 1)


## toge: spikes. Section 12.1.
class Spike extends StageNode:
	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		for b: ReferenceBlob in stage.sim.blobs.duplicate():
			if b.windup < 0 and StageObjects.reaches(b, world.origin, 8.0):
				fire("out_hit")
				stage.sim.hurt(b, world.origin)


## goalevent. Section 11.2. The times after the win come from the level's own signals; together with the wait they
## put the house, the flowers and the score where the running game has them.
class Goal extends StageNode:
	const WAIT := 120                  ## Every blob, old or new, first waits this long.
	const FINISH := 148                ## From the win to out_finish_event.
	const DANCE := 190                 ## Then they hop about, once every 71 steps. Measured.
	var waited := 0
	var locked := 0
	var won := -1                      ## Steps since the win.

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_event_off"): active = false
		if took("in_event_on"): active = true
		locked = maxi(0, locked - 1)
		if won >= 0:
			_after_the_win()
			return
		if stage.finished or not active or locked > 0:
			return
		if waited > 0 and stage.wants_out():
			waited = 0
			locked = 120
			_let_go()
			return
		if waited > 0 or stage.units_inside(box("event_box").has_point) > 0:
			waited += 1
			if _all_there() or waited >= 600:
				_win()

	func _blobs() -> Array:
		return stage.sim.blobs.filter(func(b: ReferenceBlob) -> bool: return not b.stray and not b.is_ball)

	func _let_go() -> void:
		for b: ReferenceBlob in _blobs():
			b.waiting = false
			b.led = false

	## They come to the goal, fall apart into single units, and wait.
	func _all_there() -> bool:
		var area := box("event_box")
		var there := true
		for b: ReferenceBlob in _blobs():
			var waits := mini(waited, b.age) <= WAIT
			var inside := area.has_point(b.core)
			b.waiting = waits
			b.led = not waits and not inside
			b.lead = signf(area.get_center().x - b.core.x)
			if not waits and inside and b.units > 1 and b.windup < 0 and b.held_by == null and b.growth == 0:
				b.windup = 0
			there = there and inside and not waits and b.units == 1
		return there

	func _win() -> void:
		won = 0
		stage.finished = true
		_let_go()
		fire("out_start")
		var count := 0
		for b: ReferenceBlob in _blobs():
			count += b.units
		stage.goal_reached.emit(maxi(1, count))

	func _after_the_win() -> void:
		won += 1
		if won == FINISH:
			fire("out_finish_event")
		if won >= DANCE:
			for b: ReferenceBlob in _blobs():
				b.led = true
				if (won - DANCE) % 71 == 0:
					b.lead = randf_range(-1.0, 1.0)


## shukuhou: a flower at the goal that opens with confetti.
class Blossom extends StageNode:
	var left := 0

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_start"):
			left = maxi(1, roundi(float(props.get("delay", 0.0)) * 60.0))
		if left > 0:
			left -= 1
			if left == 0:
				fire("out_start")
				stage.thing_changed.emit(self, "bloom", 1)


## animplus: in every stage it is the house that grows at the goal. Its end leads to the score.
class GoalHouse extends StageNode:
	const GROWS := 142                 ## Only used without a model.
	var left := 0

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_startb"):
			left = GROWS
			if stage.models:
				for node: Dictionary in stage.models.data.nodes:
					if node.id == id and node.has("bundles"):
						left = stage.models.clip_ticks(node.bundles[0][0], stage.models.clip_index(node.bundles[0][0], "grow"))
			stage.thing_changed.emit(self, "house", 1)
		if left > 0:
			left -= 1
			if left == 0:
				fire("out_finishb")


class Score extends StageNode:
	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_start"):
			stage.thing_changed.emit(self, "score", 1)
