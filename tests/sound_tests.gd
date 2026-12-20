extends SceneTree
## Checks music and effects without a sound card: what is scheduled, at what volume and when.
##   godot --headless --path . --script res://tests/sound_tests.gd

const STAGES: Dictionary = preload("res://game/main.gd").STAGES

var failed := 0


func _initialize() -> void:
	await process_frame
	_test_missing()
	if SoundFiles.exists("stages/%s.json" % STAGES["1-1"]):
		_test_song_files()
		_test_parts()
		_test_mouths()
		_test_distance()
		_test_limits()
		_test_nodes()
		await _test_stages()
	else:
		print("local_assets/audio is missing: only the silent case was tested")
	print("FAILED: %d" % failed if failed else "all passed")
	quit(mini(failed, 1))


func check(what: String, ok: bool, detail: Variant = "") -> void:
	if not ok:
		failed += 1
	print("%s  %s  %s" % ["ok  " if ok else "FAIL", what, detail])


## Nothing imported for the stage: silent, and no errors.
func _test_missing() -> void:
	var sim := ReferenceSim.new(BlobParams.new())
	var sound := StageSound.new()
	root.add_child(sound)
	check("a stage without sound does not open", not sound.open("000000000", "yellow"))
	sound.connect_to(sim, null)
	for i in 10:
		sound.step(Transform2D.IDENTITY)
	check("and has no mouth levels", sound.mouth_level(1) == -1)
	sound.free()


func _song(name_: String) -> SongPlayer:
	var song := SongPlayer.new()
	root.add_child(song)
	song.open(name_, 0.85, 1.0)
	return song


## Decodes a file with the engine's own decoder, at the file's own rate.
func _decode(stream: AudioStream, from: float, frames: int) -> PackedVector2Array:
	var playback := stream.instantiate_playback()
	playback.start(from)
	var out := PackedVector2Array()
	while out.size() < frames:
		out.append_array(playback.mix_audio(AudioServer.get_mix_rate() / SoundFiles.RATE, mini(4096, frames - out.size())))
	return out


## All files of a song are equally long, and each runs on seamlessly over the loop point.
func _test_song_files() -> void:
	var files := SoundFiles.new()
	for name_: String in ["yel_flower", "red_jungle", "bigtree", "pin_snow"]:
		var song := _song(name_)
		var same := true
		var worst := 0.0
		for part: Array in song._parts:
			var stream := files.song_part(part[1], song._loop)
			same = same and absf(stream.get_length() - song._length) < 1.0 / SoundFiles.RATE
			# From half a second before the end over the jump, against the same stretch after the loop start.
			var half: int = SoundFiles.RATE >> 1
			var over := _decode(stream, (roundi(song._length * SoundFiles.RATE) - half + 0.5) / SoundFiles.RATE, half * 2)
			var begin := _decode(stream, song._loop, half)
			var loud := 0.0
			var off := 0.0
			for i in half:
				loud += begin[i].length_squared()
				off += begin[i].distance_squared_to(over[half + i])
			worst = maxf(worst, sqrt(off / maxf(loud, 0.0001)))
		check("%s: %d files of equal length" % [name_, song._parts.size()], same, song._length)
		check("%s: the loop is exact" % name_, worst < 0.05, "relative error %.4f" % worst)
		song.free()


## Section 3.2: thresholds, waiting for a cue, and the length of both fades.
func _test_parts() -> void:
	var files := SoundFiles.new()
	var song := _song("yel_flower")
	song.prepare(files)
	song.begin(1, 1)
	song.stream_paused = true                 # The test's own clock is used.
	check("one body, one unit: part 0 and layer 10 at full, the rest silent",
			song.level == {0: 128, 1: 0, 2: 0, 3: 0, 10: 128, 11: 0, 12: 0, 13: 0}.merged({-1: 128}), song.level)
	song.step(2, 6)
	var waited := 0
	while not song.on[11] and waited < 2000:
		song.step(2, 6)
		waited += 1
	var i: int = song._cues[11].bsearch(song.time, false) - 1
	check("layer 11 waits for its next cue", song.time - song._cues[11][i] < 0.017, "cue %.3f, came in at %.3f" % [song._cues[11][i], song.time])
	var ticks := 1
	while song.level[11] < 128:
		song.step(2, 6)
		ticks += 1
	check("and fades in within 12 ticks", ticks == 12, ticks)
	ticks = 0
	while song.level[11] > 0:
		song.step(1, 5)
		ticks += 1
	check("leaves in 32 ticks", ticks == 32, ticks)
	song.step(10, 20)
	for k in 1200:
		song.step(10, 20)
	check("ten bodies and 20 units: everything is heard", song.level.values().all(func(v: int) -> bool: return v == 128), song.level)
	check("the stream's volume is squared", absf(song.gain(0) / song._parts[0][2] - 0.85 * 0.85 * 0.7071) < 0.0001, song.gain(0))
	song.fade_to(0.0, 1.5)
	ticks = 0
	while song.begun:
		song.step(10, 20)
		ticks += 1
	check("the song fades out in 1.5 s", absi(ticks - 90) <= 1, ticks)
	var before := song._length - 0.02
	song.begun = true
	song.fade = 1.0
	song._fade_to = 1.0
	song.time = before
	song.step(1, 1)
	song.step(1, 1)
	check("time goes back to the loop start", absf(song.time - (before + 2.0 / 60.0 - song._length + song._loop)) < 0.0001, song.time)
	song.free()


func _test_mouths() -> void:
	var song := _song("yel_flower")
	song.begun = true
	var seen := {}
	for k in int(song._length * 60.0):
		song.time = k / 60.0
		seen[song.mouth(0)] = true
	check("the mouth moves through levels 0 to 15", seen.size() > 8 and seen.keys().max() <= 15, seen.size())
	song.free()
	var band := _song("bigtree")
	band.begun = true
	band.time = 20.0
	check("band songs move no mouths", band.mouth(0) == -1)
	band.free()


## Section 4.4: full up to the smaller range, silent from the larger, two ears 50 u to each side.
func _test_distance() -> void:
	var node := StageNode.new()
	node.props = {"min_range": 300.0, "max_range": 150.0}
	node.place()
	var files := SoundFiles.new()
	files.banks = [SoundFiles.COMMON]
	var point := PlacedSound.make(node, "Water_Foun_S_LP", files)
	root.add_child(point)
	point.switch(true)
	point.step(Transform2D.IDENTITY, true)
	check("at the source both sides are full", point.volumes == Vector2.ONE and point.is_active())
	point.step(Transform2D(0.0, Vector2(-225, 0)), true)
	check("to the right of the camera the right side is louder", absf(point.volumes.x - 25.0 / 150.0) < 0.01 and absf(point.volumes.y - 125.0 / 150.0) < 0.01, point.volumes)
	point.step(Transform2D(PI, Vector2(-225, 0)), true)
	check("and the left side with the camera upside down", point.volumes.x > point.volumes.y, point.volumes)
	point.step(Transform2D(0.0, Vector2(400, 0)), true)
	check("out of range it stops", not point.is_active())
	point.free()


## Section 4.1: five blob sounds and 24 sounds at most.
func _test_limits() -> void:
	var effects := EffectVoices.new()
	effects.files = SoundFiles.new()
	effects.files.banks = ["yel_locoroco", SoundFiles.COMMON]
	root.add_child(effects)
	var blobs := 0
	for i in 8:
		blobs += int(effects.play("yel_split03", 1.0, true) != null)
	check("at most 5 blob sounds", blobs == 5, blobs)
	var all := 0
	for i in 30:
		all += int(effects.play("earthquake01") != null)
	check("at most 24 sounds", all == 19, all)
	effects.stop_all()
	var first := effects.play("yel_TalkNorm", 1.0, true, 7)
	effects.play("yel_GrpCall", 1.0, true, 7)
	check("a body's new voice replaces its old one", effects.voices.filter(func(v: EffectVoices.Voice) -> bool: return v.active()).size() == 1, first.sound)
	effects.free()


## A stage with one body: sound nodes, parts per body, start of the song, and the end.
func _test_nodes() -> void:
	var level := LevelData.read(STAGES["1-1"] + ".json")
	var sim := ReferenceSim.new(BlobParams.new())
	level.fill_reference(sim)
	sim.idle_enabled = false
	var objects := StageObjects.new(level, sim)
	var first := sim.spawn(level.start, 1)
	var sound := StageSound.new()
	root.add_child(sound)
	sound.open(STAGES["1-1"], "red")
	sound.connect_to(sim, objects)
	var began := 0
	var fast := 0.0
	while not sound.song.begun and began < 700:
		fast = sim.blobs[0].velocity().length() / 60.0
		sim.step(0.0)
		sound.step(Transform2D.IDENTITY)
		began += 1
	check("the song starts once the first body rests", began < 600 and fast < 0.35, "tick %d" % began)
	check("the oldest body sings part 0", sound._shares == {first.id: 0})
	for i in 10:
		sim.spawn(level.start + Vector2(0, -20 * i), 1)
	sim.step(0.0)
	sound.step(Transform2D.IDENTITY)
	var shares := sound._shares.values()
	check("eleven bodies share the parts 1, 3, 5, 2", [shares.count(0), shares.count(1), shares.count(2), shares.count(3)] == [1, 3, 5, 2], shares)

	for trigger: StageSound.Trigger in sound._triggers.values():
		if trigger.node.type == "soundeffect" and trigger.node.props.delay >= 5.0 and sound._files.find(trigger.sound).has("cuts"):
			sound.effects.stop_all()
			objects.fire([trigger.node.inputs.in_start])
			var waited := 0
			while (trigger.voice == null or not trigger.voice.active()) and waited < 1000:
				sound.step(Transform2D.IDENTITY)
				objects.fire([trigger.node.inputs.in_start])        # Ignored while it waits.
				waited += 1
			check("a soundeffect waits its delay", absi(waited - 1 - int(trigger.node.props.delay * 2.0)) <= 1, "%s: %d ticks for %.1f frames" % [trigger.sound, waited, trigger.node.props.delay])
			break
	objects.goal_reached.emit(1)
	for i in 100:
		sound.step(Transform2D.IDENTITY)
	check("at the goal the song ends and the jingle plays", not sound.song.begun and sound._jingle.stream != null and sound.mouth_level(first.id) == -1)
	sound.free()


## Opens and plays every stage for a while; looks for errors, sound starts and cost.
func _test_stages() -> void:
	var opening := 0.0
	var ready := 0.0
	var slowest := 0.0
	var total := 0.0
	var steps := 0
	var silent := []
	var slow := []
	var characters := StageSound.PREFIX.keys()
	for stage: String in STAGES:
		var level := LevelData.read(STAGES[stage] + ".json")
		var sim := ReferenceSim.new(BlobParams.new())
		level.fill_reference(sim)
		var objects := StageObjects.new(level, sim)
		sim.spawn(level.start, 3)
		var sound := StageSound.new()
		root.add_child(sound)
		var began := Time.get_ticks_usec()
		var opened := sound.open(STAGES[stage], characters[steps % 6])
		sound.connect_to(sim, objects)
		opening = maxf(opening, (Time.get_ticks_usec() - began) / 1000.0)
		sound.step(Transform2D.IDENTITY)
		ready = maxf(ready, (Time.get_ticks_usec() - began) / 1000.0)
		for i in 240:
			sim.tilt = 0.4 if i > 130 else 0.0
			if i % 60 == 59:
				sim.jump(1.0)
			sim.split_button(i == 150 or i > 200)
			sim.step(0.0)
			began = Time.get_ticks_usec()
			sound.step(Transform2D(-sim.tilt, sim.blobs[0].centroid if sim.blobs.size() else Vector2.ZERO))
			var took := (Time.get_ticks_usec() - began) / 1000.0
			total += took
			slowest = maxf(slowest, took)
			if took > 2.0:
				slow.append("%s tick %d: %.1f ms %s" % [stage, i, took, sound.effects.voices.filter(func(v: EffectVoices.Voice) -> bool: return v.active() and v.player.get_playback_position() == 0.0).map(func(v: EffectVoices.Voice) -> String: return v.sound)])
			steps += 1
		if not opened or sound.song._sync == null or sound._ambience == null:
			silent.append(stage)
		sound.free()
		await process_frame
	check("all 40 stages have a song and ambience", silent.is_empty(), silent)
	await create_timer(0.5).timeout
	check("opening a stage", ready < 500.0, "at most %.1f ms, and %.0f ms with the first step" % [opening, ready])
	check("a step costs little", total / steps < 0.5, "%.3f ms on average, %.2f ms at most" % [total / steps, slowest])
	print("slow steps: ", slow)
