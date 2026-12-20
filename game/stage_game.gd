class_name StageGame
extends Node2D
## Plays a level from local_assets with the reference solver, its objects, the original
## scenery and the original camera. Without local assets, main.gd opens the built-in demo.

signal left(to_next: bool)

const CHARACTERS := ["yellow", "red", "pink", "green", "blue", "black"]
## Hints by the ending of the help object's name.
const HELP := {
	"start": "Find all the others\nand bring them to the goal!",
	"katamuku": "Tilt the world\nwith Q and W",
	"jump": "Hold both Q and W,\nthen let go to jump!",
	"bunretsu": "Too big? Tap X\nto split up",
	"bunretu": "Too big? Tap X\nto split up",
	"gattai": "Hold X to\nget back together",
	"muimui": "You found a friend!",
	"goal": "Wait here together.\nThis is the goal!",
	"nakama": "A new friend!\nPress any button",
}
const CAMERA_TYPES := ["camera_offset", "fixed_camera", "anim_camera", "group_range_change"]

var read_input := true
var keys := {"left": false, "right": false, "button": false}   ## Used when read_input is off.
var character := "yellow"
var friend_of := ""              ## The character that meets the new one, if the stage introduces it.
var finished_before := false     ## The stage: then there are no lessons and no meeting.
var with_opening := true         ## Off: the player has control from the first step.
var block := ""

var sim: ReferenceSim
var objects: StageObjects
var scenery: SceneryView
var camera: GameCamera
var controls: ReferenceInput
var hud: StageHud
var bars := Node2D.new()
var sound: StageSound
var bodies := {}                 ## Body id -> BlobView.
var coins := 0
var items := 0
var fruit := 0
var ticks := 0
var ended := 0                   ## Ticks since the goal or the loss; 0 while playing.
var won := false
const SCORE_LATEST := 600        ## Steps from the win, if the stage's own signals did not bring the score before.
var score_for := 0               ## Steps since the score came up.
var fronts := {}                 ## Overlay id -> its own camera's place and the width it shows.
var result := []                 ## Units, seconds and score at the win.
var confetti := []               ## [place, speed, turn, color, steps left]
var _shown := {}                 ## Object id -> last state handed to the scenery.
var _leaving := {}               ## Overlay id -> steps until it is gone.
var singers := ""                ## Id of the three singing Mui Mui.
var _singers_up := false
var _singers_shown := false
var _singers_close := false      ## They are there because the camera is close.
var _singers_open := false       ## Their mouths.
var _open_for := 0
var theme := false               ## The character's own song plays instead of the stage's.


func open(level_block: String) -> bool:
	block = level_block
	var level := LevelData.read(block + ".json")
	if level == null or not level.has_start:
		return false
	sim = ReferenceSim.new(BlobParams.new())
	level.fill_reference(sim)
	objects = StageObjects.new(level, sim)
	controls = ReferenceInput.new(sim.params)
	scenery = SceneryView.new()
	scenery.playing = false
	add_child(scenery)
	scenery.open(block)
	objects.models = scenery.file
	for node in objects.nodes:
		if node is StageTypes.FrontAnim or node is StageOpening.Guide or node.type == "muising":
			scenery.set_shown(node.id, false)
			if node.type == "muising":
				singers = node.id
	RenderingServer.set_default_clear_color(scenery.clear_color)
	camera = GameCamera.new()
	add_child(camera)
	camera.set_up(scenery)
	if camera.is_inside_tree():
		camera.make_current()
	camera.started = false
	objects.controls.pressed = false
	hud = StageHud.new()
	add_child(hud)
	bars.z_index = 999
	bars.draw.connect(_draw_bars)
	add_child(bars)
	sim.spawn(level.start, 1)
	if with_opening:
		objects.begin(StageObjects.Intro.FRIEND if friend_of else StageObjects.Intro.NORMAL, finished_before)
		(sim.blobs[0] as ReferenceBlob).kind = friend_of

	objects.coin_taken.connect(func(value: int) -> void: coins += value)
	objects.item_taken.connect(func(_id: int) -> void: items += 1)
	objects.fruit_taken.connect(func() -> void: fruit += 1)
	objects.goal_reached.connect(_on_goal)
	objects.stage_failed.connect(func() -> void: ended = 1)
	objects.input_fired.connect(_on_input_fired)
	objects.thing_changed.connect(_on_thing_changed)
	camera.area_changed.connect(func(id: String, inside: bool) -> void:
		objects.fire_from(id, "out_camerain" if inside else "out_cameraout"))
	sim.merged.connect(_on_merged)
	sim.split.connect(_on_split)
	sound = StageSound.new()
	add_child(sound)
	if sound.open(block, character, theme, friend_of):
		sound.connect_to(sim, objects)
	_sync_bodies()
	return true


func _physics_process(_delta: float) -> void:
	if sim == null:
		return
	if sim.begun:
		ticks += 1
	if ended > 0:
		ended += 1
		if won and ended == SCORE_LATEST:
			_show_score()
		if score_for > 0:
			score_for += 1
		if score_for > 600 or not won and ended > 420:
			left.emit(won)
			set_physics_process(false)
			return
	var playing: bool = ended == 0 and not objects.controls.locked
	objects.controls.any = _held([KEY_Q, KEY_LEFT, KEY_SPACE], JOY_BUTTON_LEFT_SHOULDER, "left") \
			or _held([KEY_W, KEY_RIGHT], JOY_BUTTON_RIGHT_SHOULDER, "right") or _held([KEY_X, KEY_S], JOY_BUTTON_B, "button")
	var go_left: bool = playing and (_held([KEY_Q, KEY_LEFT], JOY_BUTTON_LEFT_SHOULDER, "left"))
	var go_right: bool = playing and (_held([KEY_W, KEY_RIGHT], JOY_BUTTON_RIGHT_SHOULDER, "right"))
	if playing and read_input and Input.is_physical_key_pressed(KEY_SPACE):
		go_left = true
		go_right = true
	var button: bool = playing and _held([KEY_X, KEY_S], JOY_BUTTON_B, "button")

	var strength := controls.update(0.0, go_left, go_right)
	controls.tilt = objects.controlled(go_left, go_right, controls.tilt)
	sim.tilt = controls.tilt
	if strength >= 0.0:
		sim.jump(strength)
	sim.split_button(button)
	if go_left or go_right or button:
		objects.controls.pressed = true
	camera.started = sim.begun
	objects.controls.both = go_left and go_right
	objects.controls.tilting = go_left != go_right
	objects.controls.jumped = strength >= 0.0
	var loose := sim.blobs.filter(func(b: ReferenceBlob) -> bool: return not b.stray)
	camera.follow(loose, controls.tilt + sim.world_turn, controls.charge, go_left or go_right or button, sim.merging)
	objects.view = scenery.visible_area()
	sim.step(0.0)
	scenery.dark = sim.blobs.any(func(b: ReferenceBlob) -> bool: return b.windup >= 0)
	_sync_objects()
	scenery.advance()
	_sync_bodies()
	sound.step(camera.transform, bodies)
	hud.show_state(sim.total_units(), coins, character, controls.charge)
	hud.show_scene(sim.begun, not sim.begun or objects.controls.locked and ended == 0, camera.idle)
	_show_singers()
	bars.transform = Transform2D(camera.rotation, Vector2.ONE * get_viewport_rect().size.x / camera.zoom.x / 480.0, 0.0, camera.position)
	bars.visible = hud.bars > 0.0
	bars.queue_redraw()


## Over the stage, behind the guide and the singers, in the original's 480 x 272 screen.
func _draw_bars() -> void:
	for y: float in [-136.0, 116.0]:
		bars.draw_rect(Rect2(-260.0, y - (20.0 if y < 0.0 else 0.0), 520.0, 40.0), Color(0, 0, 0, hud.bars))


func _held(physical: Array, pad: JoyButton, name_: String) -> bool:
	if not read_input:
		return keys[name_]
	for key: Key in physical:
		if Input.is_physical_key_pressed(key):
			return true
	return Input.is_joy_button_pressed(0, pad)


## Moves the drawn objects to where the simulation has them.
func _sync_objects() -> void:
	var area := objects.view.grow(120.0)
	for node in objects.driven:
		if area.has_point(node.world.origin) or _shown.has(node.id):
			if _shown.get(node.id) != node.world:
				_shown[node.id] = node.world
				scenery.set_override(node.id, node.world)
			if node is StageCharacters.Character and node.clip:
				scenery.show_clip(node.id, node.clip, node.clip_tick, node.turned_part, node.turned_by)
	for id: String in _leaving.keys():
		_leaving[id] -= 1
		if _leaving[id] == 0:
			_hide_front(id)
			_leaving.erase(id)
	for id: String in fronts:
		var wide := get_viewport_rect().size.x / camera.zoom.x / float(fronts[id][1])
		var place := Vector2(0.0, 0.0) if absf(fronts[id][0].y) > 1e6 else fronts[id][0] as Vector2
		scenery.set_override(id, Transform2D(camera.rotation, Vector2.ONE * wide, 0.0, camera.position) * Transform2D(0.0, -place))
	queue_redraw()
	for pool in objects.waters:
		scenery.set_points(pool.id, pool.surface.duplicate())
	for ball in objects.balls:
		if ball.awake:
			scenery.set_points(ball.id, ball.now)
	for rope in objects.ropes:
		if area.has_point(rope.now[3]):
			scenery.set_points(rope.id, rope.now)
	for node in objects.elastics:
		if node.surface.moved and area.intersects(node.surface.bounds):
			scenery.set_points(node.id, node.now)


func _hide_front(id: String) -> void:
	fronts.erase(id)
	scenery.set_shown(id, false)


## The three singing Mui Mui at the lower left: at the beginning until the first button, and whenever the camera
## moves close because nobody plays. OBJECTS_SPEC 17.1.
func _show_singers() -> void:
	if singers == "" or theme or friend_of:
		return
	_open_for += 1
	if _open_for == 30:
		_singers_up = true
	if _singers_up and not _singers_close and objects.controls.any and (objects.someone_stands() or sim.begun or _open_for >= 260):
		_singers_up = false
	var close := sim.begun and ended == 0 and camera.wanted_zoom > 1.75 and not camera.is_fixed()
	if close != _singers_close:
		_singers_close = close
		_singers_up = close
	if ended > 0:
		_singers_up = false
	if _singers_shown:
		var level := sound.chorus_level()
		if level >= 0 and (level >= 2) != _singers_open:
			_singers_open = level >= 2
			for i in [1, 2, 3]:
				scenery.hide_part(singers, "c_mouseopen%d" % i, _singers_open)
				scenery.hide_part(singers, "c_mouseclose%d" % i, not _singers_open)
	if _singers_up != _singers_shown:
		_singers_shown = _singers_up
		if _singers_up:
			fronts[singers] = [scenery.own_camera(singers), 68.92]
			_singers_open = false
			for i in [1, 2, 3]:
				scenery.hide_part(singers, "c_mouseopen%d" % i)
				scenery.hide_part(singers, "c_mouseclose%d" % i, true)
			scenery.set_front(singers)
			scenery.set_shown(singers, true)
			_leaving.erase(singers)
			scenery.play(singers, "sing_popup", "sing_do")
		else:
			scenery.play(singers, "sing_popdown")
			_leaving[singers] = 22


## Confetti over an opening flower. ASSUMPTION: its paths; the colours and shapes are read off screenshots.
func _burst(at: Vector2) -> void:
	await get_tree().create_timer(1.0).timeout
	for i in 70:
		confetti.append([at, Vector2(randf_range(-1.6, 1.6), randf_range(-3.4, -0.6)), randf() * TAU,
				Color.from_hsv(randf(), randf_range(0.6, 1.0), randf_range(0.45, 0.95)), randi_range(200, 320), i % 2])


## Shots in the air: no picture of them was found, so they are small spiked balls.
func _draw() -> void:
	if objects == null:
		return
	for piece: Array in confetti:
		piece[0] += piece[1]
		piece[1] = piece[1] * 0.97 + Vector2(0, 0.025)
		piece[2] += 0.08
		piece[4] -= 1
		if piece[5]:
			draw_set_transform(piece[0], piece[2])
			draw_rect(Rect2(-1.1, -1.1, 2.2, 2.2), piece[3])
			draw_set_transform(Vector2.ZERO)
		else:
			for k in 4:
				var out := Vector2.from_angle(PI * k / 4.0 + piece[2]) * 1.6
				draw_line(piece[0] - out, piece[0] + out, piece[3], 0.5)
	confetti = confetti.filter(func(piece: Array) -> bool: return piece[4] > 0)
	for shooter in objects.shooters:
		if shooter.shot_ticks >= 0:
			for k in 8:
				var out := Vector2.from_angle(TAU * k / 8.0 + shooter.shot_ticks * 0.1)
				draw_line(shooter.shot_at, shooter.shot_at + out * 4.5, Color.BLACK, 1.4)
			draw_circle(shooter.shot_at, 2.8, Color.BLACK)


func _sync_bodies() -> void:
	var alive := {}
	for b: ReferenceBlob in sim.blobs:
		alive[b.id] = true
		if not bodies.has(b.id):
			var view := BlobView.new()
			view.character = b.kind if b.kind else character
			view.blob = b
			view.slot = b.id % 30
			add_child(view)
			bodies[b.id] = view
		var body: BlobView = bodies[b.id]
		body.mood = sim.mood
		body.hums = not sound.available
		body.singing = sound.mouth_level(b.id)
		body.gaze = _gaze_of(b)
		body.step()
	for id: int in bodies.keys():
		if not alive.has(id):
			bodies[id].queue_free()
			bodies.erase(id)


## Where a body looks: the nearest other one while standing, the group while gathering.
func _gaze_of(b: ReferenceBlob) -> Vector2:
	if sim.blobs.size() < 2 or b.mode not in [ReferenceBlob.Mode.STAND, ReferenceBlob.Mode.GATHER]:
		return Vector2.INF
	var best := Vector2.INF
	var middle := Vector2.ZERO
	for o in sim.blobs:
		middle += o.centroid / sim.blobs.size()
		if o != b and (best == Vector2.INF or o.centroid.distance_squared_to(b.centroid) < best.distance_squared_to(b.centroid)):
			best = o.centroid
	return middle if b.mode == ReferenceBlob.Mode.GATHER else best


func _on_split(_children: Array[SoftBlob]) -> void:
	_sync_bodies()


func _on_merged(_b: SoftBlob) -> void:
	_sync_bodies()


func _on_goal(units: int) -> void:
	won = true
	ended = 1
	var seconds := ticks / 59.94
	result = [units, seconds, 300 * (units + fruit) + 500 * items + 10 * coins + maxi(0, 600 - int(seconds))]
	hud.hide_counter()


func _show_score() -> void:
	if score_for == 0:
		score_for = 1
		hud.show_result(result[0], objects.total_fruit + 1, coins, items, result[1], result[2])


## Signals to things that only exist as pictures or cameras.
func _on_input_fired(node: StageNode, input: String) -> void:
	if node.type in CAMERA_TYPES:
		camera.signal_in(node.id, input)
		return
	match input:
		"in_toumei": scenery.set_cover(node.id, true)
		"in_hyouji": scenery.set_cover(node.id, false)
		"in_start": if node.type == "movingbg": scenery.set_running(node.id, true)
		"in_restart": if node.type == "movingbg": scenery.set_running(node.id, true, 1, true)
		"in_backward": if node.type == "movingbg": scenery.set_running(node.id, true, -1)
		"in_stop": if node.type == "movingbg": scenery.set_running(node.id, false)


func _on_thing_changed(node: StageNode, what: String, value: int) -> void:
	match what:
		"taken": scenery.take_coin(node.id)
		"plant": scenery.set_plant(node.id, [0, 1, 1, 2, 2][value], value in [1, 3])
		"eaten": scenery.set_fruit(node.id, value, false)
		"gone": scenery.set_shown(node.id, false)
		"help":
			var topic := node.instance.get_slice("tutorialmuimui_", 1).rstrip("0123456789")
			hud.show_help(HELP.get(topic, "") if value else "")
			if value:
				fronts[node.id] = [scenery.own_camera(node.id), 67.83]
				scenery.set_front(node.id)
				scenery.hide_part(node.id, "c_text")           # The words are this project's own.
				scenery.set_shown(node.id, true)
			scenery.play(node.id, "start" if value else "end", "idle" if value else "")
			_leaving[node.id] = -1 if value else 20
		"bite": scenery.play(node.id, "eat", "eat")
		"hit": scenery.play(node.id, "defeated", "rakka")
		"fed": scenery.play(node.id, "kyoro", "kyoro")
		"shoot": scenery.play(node.id, "fire", "idle")
		"defeated": scenery.play(node.id, "yarare", "yarare")
		"shown": scenery.set_shown(node.id, true)
		"front":
			if value < 0:
				_hide_front(node.id)
			elif "blackout" in node.instance:
				hud.darken(value < 2, node.clips[value][1])
			elif node.clips[value][0]:
				# ASSUMPTION: the letters after losing are framed by the plain 240 u view.
				fronts[node.id] = [scenery.own_camera(node.id), 133.98 if node.clips.size() == 1 else 240.0]
				scenery.set_front(node.id)
				if node.clips.size() == 1:
					scenery.hide_part(node.id, "C_text")      # Its lettering is the Japanese one.
					hud.show_start()
				scenery.set_shown(node.id, true)
				scenery.play(node.id, node.clips[value][0])
		"house": scenery.play(node.id, "grow", "idle")
		"score": if won: _show_score()
		"bloom":
			scenery.play(node.id, "grow", "idle")
			_burst.call_deferred(node.world.origin + Vector2(0, -60))
