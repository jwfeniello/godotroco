class_name StageSound
extends Node
## Everything heard in a stage: song, ambience, effects and the level's sound nodes.
## Follows docs/AUDIO_SPEC.md. Needs local_assets/audio; without it open() returns false and
## nothing sounds.
##
##   open(block, character), connect_to(sim, objects), then step() once per tick after the
##   simulation. mouth_level() says how far a body's mouth is open.

const PREFIX := {"yellow": "yel", "red": "red", "pink": "pin", "green": "grn", "blue": "blu", "black": "blk"}
const FADE_OUT := 1.5                    ## Seconds the song takes to fade when the stage is over.
const REST_TICKS := 11                   ## The song starts when the first body has rested this long,
const REST_LIMIT := 600                  ## when the player first does something, or at the latest then.
const SHARE_TICKS := 31                  ## Sung parts are handed out again this often.
## Face clip -> what the body says. The pairs are ASSUMPTIONS from the names.
const TALK := {"talkfine": ["TalkFine"], "talknorm": ["TalkNorm"], "laugh": ["Laugh_01"], "hanauta": ["Happy_01", "Happy_02"],
	"sigh": ["Lonely_01"], "sleeploop": ["Sleep_01"], "kusukusu": ["Laugh_01"], "kyoro": ["Kyoro"]}
## ASSUMPTION: the spec does not know when enemies use their sounds. By node type and event.
const ENEMIES := {"mojya": {"bite": "em_moja_eat", "hit": "em_moja_damage", "gone": "em_moja_death"},
	"bottyoro": {"defeated": "em_vo_boch_death01"}}
const COMMON := ["Sys_Coin1", "Sys_Coin10", "Sys_Coin50", "Sys_Item_Get", "Sys_Fruit_1", "Sys_Fruit_2", "Sys_Fruit_3",
	"Water_In_1", "Floor_Beta_1", "Floor_Beta_2", "Floor_Beta_3", "earthquake01", "Drum_1", "bumber01", "seesaw",
	"St_Amb_LP", "Slide_Ice_LP", "em_moja_eat", "em_moja_damage", "em_moja_death", "em_moja_discover", "em_moja_search",
	"em_vo_boch_death01", "em_boch_togeout01"]
const VOICES := ["jump01", "jump02", "jump03", "trampoline01", "trampoline02", "Jumpball_1", "split01", "split02", "split03",
	"SelfSplit", "join", "join2", "GrpCall", "EatFruit", "EatNuts", "Toge", "MojaBite", "ItemGet", "Water", "Watertouch",
	"FindBush", "FindMuimui", "FindGoal", "RopeBite_ON", "RopeBite_OFF", "TalkFine", "TalkNorm", "Laugh_01", "Happy_01", "Happy_02", "Lonely_01", "Sleep_01", "Kyoro"]


## What a body was doing at the last step.
class Seen:
	var tick := 0
	var stray := false
	var sheds := false                   ## It is about to split by itself.
	var gathers := false
	var clip := ""
	var wet := false
	var wet_ticks := 0
	var roped := false
	var clings := false
	var crawled := Vector2.ZERO


## A soundeffect, oneshot_se, oneshot_voice or amb_change node.
class Trigger:
	var node: StageNode
	var sound := ""
	var wait := -1                       ## Ticks until it plays, or -1.
	var left := 0.0                      ## Ticks until it ends.
	var voice: EffectVoices.Voice


var available := false                   ## False: nothing was imported for this stage.
var song := SongPlayer.new()
var effects := EffectVoices.new()
var placed: Array[PlacedSound] = []
var ticks := 0
var singers := 0                         ## Bodies that can sing.

var _files := SoundFiles.new()
var _stage := {}
var _jingles := {}
var _prefix := "yel_"
var _sim: ReferenceSim
var _objects: StageObjects
var _triggers := {}                      ## Node -> Trigger.
var _busy: Array[Trigger] = []           ## Triggers that wait or play.
var _points := {}                        ## Node -> PlacedSound.
var _rollers: Array[PlacedSound] = []
var _fired := {}                         ## [node, input] pairs of this step, each once.
var _keys: Array[StageNode] = []
var _hit_wait := {}                      ## Drum, seesaw or bumper -> ticks until it can sound again.
var _pressed := {}
var _guest := ""
var plays_theme := false                 ## The character's own song instead of the stage's.
var _later := []                         ## [tick, sound] of effects that come after a while.
var _biters := {}                        ## Biter -> its state at the last step.
var _finds := {}                         ## Goal or muimui -> what a body says once it is found.
var _view := Transform2D.IDENTITY
var _bodies := {}                        ## Body id -> Seen.
var _shares := {}                        ## Body id -> sung part.
var _share_wait := 0
var _rested := 0                         ## Ticks the first body has rested; -1 once the song began.
var _landed := false
var _ambience: EffectVoices.Voice
var _rumble: EffectVoices.Voice
var _ice: EffectVoices.Voice
var _jingle := AudioStreamPlayer.new()


func _ready() -> void:
	effects.files = _files
	add_child(effects)
	add_child(song)
	add_child(_jingle)


## Finds a stage's sounds and starts loading them. False if they were not imported.
## `theme`: the character's own song instead of the stage's. `guest`: another character that is there at first.
func open(block: String, character: String, theme := false, guest := "") -> bool:
	stop()
	var data: Variant = SoundFiles.read_json("stages/%s.json" % block)
	if data == null:
		return false
	_stage = data
	_prefix = PREFIX.get(character, "yel") + "_"
	_files.banks = PackedStringArray(data.banks)
	_files.banks.append(_prefix + "locoroco")
	_guest = PREFIX.get(guest, "") + "_" if guest else ""
	if _guest:
		_files.banks.append(_guest + "locoroco")
	_files.banks.append(SoundFiles.COMMON)
	plays_theme = theme and song.open(_prefix + "thema", 0.9, 1.0)      # The stream's volume is measured.
	available = plays_theme or song.open((_prefix if data.voices else "") + data.song, data.stream_volume, data.part_volume)
	return available


## Listens to the simulation and looks up the level's sound nodes.
func connect_to(sim: ReferenceSim, objects: StageObjects) -> void:
	if not available:
		return
	_sim = sim
	_objects = objects
	sim.jumped.connect(_on_jumped)
	sim.split.connect(_on_split)
	sim.merged.connect(_on_merged)
	objects.coin_taken.connect(func(value: int) -> void: effects.play("Sys_Coin%d" % (50 if value >= 50 else 10 if value >= 10 else 1)))
	objects.item_taken.connect(_on_item_taken)
	objects.fruit_taken.connect(func() -> void: _say("EatFruit"))
	objects.goal_reached.connect(func(_units: int) -> void: _finish("clear_jingle"))
	objects.stage_failed.connect(_finish.bind("gameover"))
	objects.thing_changed.connect(_on_thing_changed)
	objects.input_fired.connect(func(node: StageNode, input: String) -> void:
		if _triggers.has(node) or _points.has(node):
			_fired[[node, input]] = true)

	var plain := {}
	var two_sided := {}
	for id: String in _stage.nodes:
		var node: StageNode = objects.by_id.get(id)
		if node == null:
			continue
		var sound: String = _stage.nodes[id]
		match node.type:
			"soundpoint", "soundline", "rolling", "rollhana":
				var point := PlacedSound.make(node, sound, _files)
				add_child(point)
				placed.append(point)
				two_sided[sound] = _files.find(sound)
				if node.type.begins_with("sound"):
					_points[node] = point
					point.on = node.inputs.has("in_on") and objects.state[node.inputs.in_on] != 0
				else:
					point.on = true
					_rollers.append(point)
			"kenban":
				_keys.append(node)
				plain[sound] = _files.find(sound)
			"soundeffect", "oneshot_se", "oneshot_voice", "amb_change":
				var trigger := Trigger.new()
				trigger.node = node
				trigger.sound = _prefix + sound if node.type == "oneshot_voice" else sound
				_triggers[node] = trigger
				plain[trigger.sound] = _files.find(trigger.sound)
				if node.inputs.has("in_start") and objects.state[node.inputs.in_start] != 0:
					_fired[[node, "in_start"]] = true
	for node in objects.nodes:
		if node is StagePlatforms.Drum or node is StagePlatforms.Bumper or node is StagePlatforms.Seesaw:
			_hit_wait[node] = 0
		elif node is StageEnemies.Biter:
			_biters[node] = node.doing
		elif node is StageTypes.MuiMui:
			_finds[node] = "FindMuimui"
		elif node is StageTypes.Goal:
			_finds[node] = "FindGoal"
	for sound: String in COMMON:
		plain[sound] = _files.find(sound)
	for sound: String in VOICES:
		plain[_prefix + sound] = _files.find(_prefix + sound)
		if _guest:
			plain[_guest + sound] = _files.find(_guest + sound)
	sim.cheered.connect(func(b: ReferenceBlob) -> void: _say("ItemGet", b.id))
	_jingles = SoundFiles.read_json("songs/jingles.json")
	_files.prepare(plain.values(), two_sided.values(), song.files() + _jingles.values().map(
			func(jingle: Dictionary) -> Array: return [jingle.ogg, jingle.loop]))


## Once per tick, after the simulation. `view`: the camera's place and turn (camera.transform).
## `faces`: body id -> BlobView; what they show decides what the bodies say.
func step(view: Transform2D, faces := {}) -> void:
	if not available or _sim == null:
		return
	ticks += 1
	_view = view
	if ticks == 1:
		_set_up()
	effects.step()
	_watch_bodies(faces)
	_share_parts()
	if _rested >= 0:
		_wait_for_start()
	song.step(singers, _sim.total_units())
	_run_triggers()
	_watch_platforms()
	_watch_creatures()
	for due: Array in _later.duplicate():
		if ticks >= due[0]:
			_later.erase(due)
			effects.play(due[1])
	var playing := 0
	for voice in effects.voices:
		playing += int(voice.active())
	for point in placed:
		playing += int(point.is_active())
	effects.placed = 0
	for point in placed:
		var was := point.is_active()
		point.step(view, playing < EffectVoices.MOST)
		playing += int(point.is_active()) - int(was)
		effects.placed += int(point.is_active())


## Starting a stream takes milliseconds, so all of them are made ready at the first step.
func _set_up() -> void:
	_files.poll(true)
	song.prepare(_files)
	_ambience = effects.play("St_Amb_LP")
	for point in placed:
		point.prepare()


## Mouth level of the three singing Mui Mui, or -1. They follow channel 5 of the song.
func chorus_level() -> int:
	return song.mouth(5)


## Mouth level of a body now: 0 to 15 while its part of the song is sung, or -1.
func mouth_level(body_id: int) -> int:
	return song.mouth(_shares[body_id]) if _shares.has(body_id) else -1


## Ends all sound at once and forgets the stage.
func stop() -> void:
	_files.poll(true)
	if is_inside_tree():
		effects.stop_all()
	song.stop()
	song.begun = false
	_jingle.stop()
	for point in placed:
		point.queue_free()
	placed.clear()
	available = false


func _exit_tree() -> void:
	_files.poll(true)


# --- Song -----------------------------------------------------------------------------------------

## The song starts when the first body has come to rest (PHYSICS_SPEC 4.7). In the game the player
## cannot move before that. ASSUMPTION: here the first tilt or jump after landing starts it too.
func _wait_for_start() -> void:
	var rests := false
	for b: ReferenceBlob in _sim.blobs:
		if not b.stray and b.is_supported(_sim.up()):
			_landed = true
			rests = rests or (b.velocity() / 60.0).length_squared() < 0.1
	_rested = _rested + 1 if rests else 0
	var used: bool = _landed and (_objects.controls.tilting or _objects.controls.jumped)
	if _rested >= REST_TICKS or used or ticks >= REST_LIMIT:
		_rested = -1
		song.begin(singers, _sim.total_units())


## The oldest singing body gets part 0, the next three part 1, the next five part 2, the rest part 3.
func _share_parts() -> void:
	var able: Array[ReferenceBlob] = []
	for b: ReferenceBlob in _sim.blobs:
		if not b.stray and b.held_by == null:
			able.append(b)
	_share_wait -= 1
	if able.size() == singers and _share_wait > 0:
		return
	_share_wait = SHARE_TICKS
	singers = able.size()
	_shares.clear()
	for i in able.size():
		_shares[able[i].id] = 0 if i < 1 else 1 if i < 4 else 2 if i < 9 else 3


func _finish(jingle: String) -> void:
	_rested = -1
	song.fade_to(0.0, FADE_OUT)
	_jingle.stream = _files.song_part(_jingles[jingle].ogg, _jingles[jingle].loop)
	_jingle.volume_linear = SongPlayer.CENTER * _jingles[jingle].gain
	_jingle.play()


# --- Bodies ---------------------------------------------------------------------------------------

## Plays one of the character's own sounds. With a body, it replaces what that body was saying.
func _say(sound: String, body := 0) -> void:
	var of_guest := _guest != "" and _sim.blobs.any(func(b: ReferenceBlob) -> bool: return b.id == body and b.kind != "")
	effects.play((_guest if of_guest else _prefix) + sound, 1.0, true, body)


func _on_jumped(b: ReferenceBlob, _strength: float) -> void:
	if b.bounce_by and b.bounce_count > b.contacts:
		_say("Jumpball_1" if b.bounce_by.node.type == "jumpbody" else "trampoline0%d" % effects.random.randi_range(1, 2))
	else:
		_say("jump01" if b.units < 5 else "jump02" if b.units < 10 else "jump03")


func _on_split(children: Array[SoftBlob]) -> void:
	if _gone(func(seen: Seen) -> bool: return seen.sheds):
		_say("SelfSplit")
	else:
		_say("split01" if children.size() < 5 else "split02" if children.size() < 10 else "split03")


func _on_merged(_b: SoftBlob) -> void:
	_say("join2" if _gone(func(seen: Seen) -> bool: return seen.stray) else "join")


## True if a body that passed `test` at the last step no longer exists.
func _gone(test: Callable) -> bool:
	for id: int in _bodies:
		if test.call(_bodies[id]) and not _sim.blobs.any(func(b: SoftBlob) -> bool: return b.id == id):
			return true
	return false


func _on_item_taken(_id: int) -> void:
	effects.play("Sys_Item_Get")
	_say("ItemGet")


func _watch_bodies(faces: Dictionary) -> void:
	var hurt := false
	var slide := 0.0
	for b: ReferenceBlob in _sim.blobs:
		var seen: Seen = _bodies.get(b.id)
		if seen == null:
			seen = Seen.new()
			_bodies[b.id] = seen
			hurt = hurt or b.stray
		seen.tick = ticks
		seen.stray = b.stray
		seen.sheds = b.shed > 0
		var gathers := b.mode == ReferenceBlob.Mode.GATHER
		if gathers and not seen.gathers:
			_say("GrpCall", b.id)
		seen.gathers = gathers
		if faces.has(b.id) and faces[b.id].clip != seen.clip:
			seen.clip = faces[b.id].clip
			if TALK.has(seen.clip):
				_say(TALK[seen.clip][effects.random.randi() % TALK[seen.clip].size()], b.id)
		_watch_water(b, seen)
		_watch_holds(b, seen)
		if b.contacts > 0 and not b.gripped and not seen.wet:
			var speed := b.velocity().length() / 60.0
			if speed > 1.0 and speed > slide and _is_slippery(b):
				slide = speed
	if hurt:
		_say("Toge")
	if _bodies.size() > _sim.blobs.size():
		for id: int in _bodies.keys():
			if _bodies[id].tick != ticks:
				_bodies.erase(id)
	_hold_loops(slide)


func _watch_water(b: ReferenceBlob, seen: Seen) -> void:
	var wet := b.water != null
	if wet != seen.wet:
		var force := 7.0 * b.velocity().length() / 60.0 * (b.units / 5.0 if b.units >= 6 else 1.0)
		if force >= 9.0:
			effects.play("Water_In_1")
		if wet:
			_say("Watertouch", b.id)
	seen.wet_ticks = seen.wet_ticks + 1 if wet else 0
	if seen.wet_ticks % 300 == 60:                       # ASSUMPTION: how often they call while swimming.
		_say("Water", b.id)
	seen.wet = wet


func _watch_holds(b: ReferenceBlob, seen: Seen) -> void:
	if (b.rope != null) != seen.roped:
		seen.roped = not seen.roped
		_say("RopeBite_ON" if seen.roped else "RopeBite_OFF", b.id)
	if b.clinging != seen.clings:
		seen.clings = b.clinging
		seen.crawled = b.centroid
		effects.play("Floor_Beta_1" if seen.clings else "Floor_Beta_3")
	elif seen.clings and b.centroid.distance_to(seen.crawled) > b.rest_radius:   # ASSUMPTION: once per radius.
		seen.crawled = b.centroid
		effects.play("Floor_Beta_2")


## The ground under a sliding body has friction below 0.
func _is_slippery(b: ReferenceBlob) -> bool:
	var hit := _sim.cast(b.core, b.core - b.contact_sum.normalized() * b.rest_radius * 2.5)
	if hit.is_empty():
		return false
	var friction: float = _sim._mu[hit[1]] if hit[0] == null else hit[0].friction[hit[1]]
	return friction < 0.0 and friction > -9999.0


## Sounds that last as long as something goes on: gathering, and sliding on ice.
func _hold_loops(slide: float) -> void:
	if _sim.merging and _rumble == null:
		_rumble = effects.play("earthquake01")
	elif not _sim.merging and _rumble:
		effects.fade_out(_rumble, 30)
		_rumble = null
	if slide > 0.0:
		if _ice == null:
			_ice = effects.play("Slide_Ice_LP", 0.0)
		if _ice:
			_ice.volume = minf(1.0, slide * slide / 16.0)
			_ice.apply()
	elif _ice:
		effects.fade_out(_ice, 6)
		_ice = null


# --- Objects --------------------------------------------------------------------------------------

func _on_thing_changed(node: StageNode, what: String, value: int) -> void:
	match what:
		"plant":
			if value == StageTypes.FruitPlant.SPROUTING:
				effects.play("Sys_Fruit_2")
			elif value == StageTypes.FruitPlant.GROWING:
				effects.play("Sys_Fruit_1")
				# Each fruit sounds as it appears: the last one when all can be eaten, the others just before.
				for i: int in StageTypes.FruitPlant.SPOTS[node.kind].size():
					_later.append([ticks + int(60.0 * (StageTypes.FruitPlant.EDIBLE[node.kind] - 0.2 * i)), "Sys_Fruit_3"])
		"munch": _say("EatNuts", value)
		"search": _say("FindBush", value)
		"shoot": _later.append([ticks + 47, "em_boch_togeout01"])
	if ENEMIES.has(node.type) and ENEMIES[node.type].has(what):
		_play_at(ENEMIES[node.type][what], node)
		if what == "bite":
			_say("MojaBite")


## ASSUMPTION: enemies fade with distance like most sound nodes do.
func _play_at(sound: String, node: StageNode) -> void:
	var volume := clampf(2.0 - node.world.origin.distance_to(_view.origin) / 150.0, 0.0, 1.0)
	if volume > 0.0:
		effects.play(sound, volume)


func _watch_creatures() -> void:
	for biter: StageEnemies.Biter in _biters:
		if biter.doing != _biters[biter]:
			_biters[biter] = biter.doing
			if biter.doing == StageEnemies.Biter.State.CHASE:
				_play_at("em_moja_discover", biter)
			elif biter.doing == StageEnemies.Biter.State.LOOK:
				_play_at("em_moja_search", biter)
	for node: StageNode in _finds.keys():
		if node.waited > 0 if node is StageTypes.Goal else node.found:
			_say(_finds[node])
			_finds.erase(node)


func _watch_platforms() -> void:
	for node: StagePlatforms.Key in _keys:
		if node.pressed != _pressed.has(node):
			if node.pressed:
				_pressed[node] = true
				effects.play(_stage.nodes[node.id])
			else:
				_pressed.erase(node)
	for node: StageNode in _hit_wait:
		if _hit_wait[node] > 0:
			_hit_wait[node] -= 1
		elif node is StagePlatforms.Bumper:
			if node.timer == 15:
				_hit_wait[node] = 5
				effects.play("bumber01")
		elif node is StagePlatforms.Drum:
			# ASSUMPTION: how hard a drum or seesaw has to be hit, and how soon it sounds again.
			if node.offset.distance_to(node.offset_before) > 0.3:
				_hit_wait[node] = 15
				effects.play("Drum_1")
		elif node.awake > 0 and node.now[0].distance_to(node.last[0]) > 1.0:
			_hit_wait[node] = 45
			effects.play("seesaw")
	for point in _rollers:
		# ASSUMPTION: rolling platforms are heard while they turn, louder when faster.
		point.strength = clampf((absf(point.node.spin) - 0.002) / 0.02, 0.0, 1.0)


# --- Sound nodes ----------------------------------------------------------------------------------

func _run_triggers() -> void:
	var fired := _fired
	_fired = {}
	for pair: Array in fired:
		if _points.has(pair[0]):
			if pair[1] == "in_on" and not _points[pair[0]].on or pair[1] == "in_off":
				_points[pair[0]].switch(pair[1] == "in_on")
		else:
			_signal(_triggers[pair[0]], pair[1])
	for i in range(_busy.size() - 1, -1, -1):
		var trigger := _busy[i]
		if trigger.wait >= 0:
			trigger.wait -= 1
			if trigger.wait < 0:
				_start(trigger)
		else:
			trigger.left -= 1.0
			if trigger.left <= 0.0 or (trigger.voice and not (trigger.voice.active() and trigger.voice.sound == trigger.sound)):
				_busy.remove_at(i)
				_objects.fire_from(trigger.node.id, "out_finish")


func _signal(trigger: Trigger, input: String) -> void:
	match trigger.node.type:
		"oneshot_se", "oneshot_voice":
			effects.play(trigger.sound, 1.0, trigger.node.type == "oneshot_voice")
		"amb_change":
			if _ambience:
				effects.fade_out(_ambience, trigger.node.props.fadetime * 2.0)
			_ambience = effects.play(trigger.sound)
		"soundeffect":
			if input == "in_start" and trigger not in _busy:
				trigger.wait = int(trigger.node.props.delay * 2.0)
				_busy.append(trigger)
			elif input == "in_stop" and trigger in _busy:
				_busy.erase(trigger)
				if trigger.wait < 0 and trigger.voice and trigger.voice.sound == trigger.sound:
					effects.fade_out(trigger.voice, trigger.node.props.fadetime * 2.0)


func _start(trigger: Trigger) -> void:
	trigger.voice = effects.play(trigger.sound)
	trigger.left = trigger.voice.left if trigger.voice else EffectVoices.seconds_of(_files.find(trigger.sound)) * 60.0
	_objects.fire_from(trigger.node.id, "out_start")
