class_name StageOpening
extends RefCounted
## Before a stage begins: the wait until the first blob stands, and the scene that introduces a new character.
## The level files wire the whole course; these are its parts. OBJECTS_SPEC 16.4, 16.6 and 16.9.


## start: sets off the scene with the new friend, if there is one to meet.
class Start extends StageNode:
	var ticks := 0

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		ticks += 1
		if ticks == 1 and stage.intro == StageObjects.Intro.FRIEND:
			fire("out_demo")


## stageready: the first blob has landed and stands. stageopen fires at once, waitbutton with the first button.
class Ready extends StageNode:
	var done := false

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_stop"):
			done = true
		if done:
			return
		match type:
			"waitbutton":
				done = stage.controls.pressed
			"stageready":
				done = stage.intro == StageObjects.Intro.NONE or stage.someone_stands()
			_:
				done = true
		if done:
			fire("out_start")


## vartrue_b: was this stage finished before? Only 1-1 asks, for its lessons.
class FinishedBefore extends StageNode:
	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_check"):
			fire("out_true" if stage.finished_before else "out_false")


## cball_detect_area: notes the balls and blobs that enter it. Section 9.3.
class DetectArea extends StageNode:
	var noted := []
	var told := {}
	var occupied := false

	func setup(_data: Dictionary) -> void:
		active = props.get("startoff", 0) == 0
		stage.updated.append(self)

	func update() -> void:
		if took("in_on"): active = true
		if took("in_off"): active = false
		if took("in_delete"):
			for body: ReferenceBlob in noted:
				stage.sim.dismiss(body)
			_forget()
		if took("in_reset"):
			_forget()
		if took("in_kaiwa"):
			_start_talk()
		if not active:
			return
		var area := box("detect_box").abs()
		var any := false
		for ball in stage.balls:
			if area.has_point(ball.body.centroid):
				any = true
				_note(ball.body, "out_detect_cball")
		for b: ReferenceBlob in stage.sim.blobs:
			if area.has_point(b.centroid):
				any = true
				_note(b, "out_detect_blob")
		if occupied and not any:
			fire("out_empty")
		occupied = any

	func _note(body: ReferenceBlob, output: String) -> void:
		if noted.size() < 64 and not noted.has(body):
			noted.append(body)
			if not told.has(output):
				told[output] = true
				fire(output)

	func _forget() -> void:
		noted.clear()
		told.clear()

	## The blob that fell through talks to the nearest other one within 100 u.
	func _start_talk() -> void:
		var here := noted.filter(func(b: ReferenceBlob) -> bool: return stage.sim.blobs.has(b))
		if here.is_empty():
			return
		var a: ReferenceBlob = here[0]
		var other: ReferenceBlob = null
		for b: ReferenceBlob in stage.sim.blobs:
			if b != a and b.core.distance_to(a.core) < (100.0 if other == null else other.core.distance_to(a.core)):
				other = b
		if other:
			stage.talk = Talk.new(stage, a, other)


## vartracktrue_b: tells when the talk is over.
class TalkWatch extends StageNode:
	var watching := false
	var was := -1

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_stop"):
			watching = false
		if took("in_start"):
			watching = true
			was = -1
		if not watching:
			return
		var now := int(stage.talk != null)
		if was < 0:
			fire("out_starttrue" if now else "out_startfalse")
			if not now:                    # The original would wait for ever. Go on instead.
				fire("out_false")
		elif now != was:
			fire("out_true" if now else "out_false")
		was = now


## Two blobs talk: one hops to the other, then they speak in turn, three times each (measured). In the opening
## scene both then hop for joy. Elsewhere it is something idle blobs do (PHYSICS_SPEC 4.7), and anything else ends it.
class Talk extends RefCounted:
	var stage: StageObjects
	var pair: Array[ReferenceBlob] = []    ## The speaker comes first.
	var turns := {}
	var close := false
	var left := 0
	var over := false
	var scene := true

	func _init(in_stage: StageObjects, a: ReferenceBlob, b: ReferenceBlob, in_scene := true) -> void:
		stage = in_stage
		scene = in_scene
		pair = [a, b]
		turns = {a: 0, b: 0}
		a.end_mode()
		a.phase = ReferenceBlob.Phase.SETTLE
		a.phase_ticks = 0
		a.talks = true
		a.led = true
		a.pause = stage.sim.roll_whole(15, 29)
		a.expression = "stay"

	func step() -> void:
		for b in pair:
			if not stage.sim.blobs.has(b) or not scene and (stage.sim.merging or b.windup >= 0 or stage.sim.released_jump \
					or b.was_knocked(stage.sim.up()) or b.staying > 0 or b.held_by != null or b.rope != null):
				_end(false)
				return
		var speaker := pair[0]
		var other := pair[1]
		other.waiting = true
		if not close:
			speaker.toward = other.core
			var upright := absf((speaker.pos[0] - speaker.core).angle_to(stage.sim.up())) < deg_to_rad(11.5)
			if speaker.core.distance_to(other.core) < speaker.rest_radius + other.rest_radius + 5.0 and upright \
					and speaker.phase == ReferenceBlob.Phase.PLANTED:
				close = true
				speaker.talks = false
				speaker.led = false
				speaker.waiting = true
				_speak()
			return
		left -= 1
		if left <= 0:
			pair.reverse()
			if turns[pair[0]] >= 3:
				_end(scene)
			else:
				_speak()

	## As long as the voice: the six characters' samples take 28 to 77 steps. Measured: the next one starts 4 later.
	func _speak() -> void:
		turns[pair[0]] += 1
		left = stage.sim.roll_whole(32, 70)
		pair[0].expression = "talknorm"
		pair[1].expression = "stay"

	func _end(happy: bool) -> void:
		for b in pair:
			b.talks = false
			b.led = false
			b.expression = ""
			b.waiting = happy
			b.joy = happy
		over = true


## tutorialmuimui: a guide that waits for the player to do something. Section 16.4.
class Guide extends StageNode:
	enum Until { BUTTON, TILT, JUMP, SPLIT, MERGE }
	enum { AWAY, SOON, HERE, DONE }
	var state := AWAY
	var ticks := 0
	var cleared := false
	var bodies := 0
	var locks := false

	func setup(_data: Dictionary) -> void:
		stage.updated.append(self)

	func update() -> void:
		if took("in_clear"):
			cleared = true
		if took("in_start") and state == AWAY:
			if stage.finished_before or cleared:
				fire("out_finish")
			else:
				state = SOON
				ticks = 0
		if took("in_finish") and state in [SOON, HERE]:
			_leave()
		ticks += 1
		match state:
			SOON:
				if int(props.condition) != Until.BUTTON and _does_it():
					ticks = 0
				if ticks >= props.delay * 2.0:
					state = HERE
					ticks = 0
					bodies = stage.sim.blobs.size()
					locks = int(props.condition) == Until.BUTTON and not stage.controls.locked
					if locks:
						stage.controls.locked = true
					fire("out_start")
					stage.thing_changed.emit(self, "help", 1)
			HERE:
				if ticks > 146 and _does_it():
					_leave()
			DONE:
				if ticks == 20:
					if locks:
						stage.controls.locked = false
					fire("out_finish")
					state = AWAY

	func _leave() -> void:
		state = DONE
		ticks = 0
		stage.thing_changed.emit(self, "help", 0)

	func _does_it() -> bool:
		match int(props.condition):
			Until.BUTTON: return stage.controls.any
			Until.TILT: return stage.controls.tilting
			Until.JUMP: return stage.controls.both
			Until.SPLIT: return stage.sim.blobs.all(func(b: ReferenceBlob) -> bool: return b.units < 2)
			Until.MERGE: return stage.sim.blobs.size() < 2 or state == HERE and stage.sim.blobs.size() < bodies
		return true
