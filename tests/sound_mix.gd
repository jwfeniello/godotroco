extends SceneTree
## Plays a stage in real time without a window or sound card and records what would be heard.
##   godot --headless --audio-driver Dummy --path . --script res://tests/sound_mix.gd -- 1-1 yellow 60 out.wav
## Units are added, split and gathered on a fixed plan. Beside the .wav goes a .json with the song's
## place and the parts' levels at every tick, to check the recording against.

const STAGES: Dictionary = preload("res://game/main.gd").STAGES

var sim: ReferenceSim
var sound: StageSound
var level: LevelData
var capture := AudioEffectCapture.new()
var recorded := PackedVector2Array()
var log_ := []
var ticks := 0
var length := 60.0
var out := ""
var solo := false            ## Only the song, without effects.


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	length = float(args[2])
	out = args[3]
	solo = args.size() > 4 and args[4] == "song"
	capture.buffer_length = 2.0
	AudioServer.add_bus_effect(0, capture)
	level = LevelData.read(STAGES[args[0]] + ".json")
	sim = ReferenceSim.new(BlobParams.new())
	level.fill_reference(sim)
	var objects := StageObjects.new(level, sim)
	sim.spawn(level.start, 1)
	sound = StageSound.new()
	root.add_child(sound)
	print("opened: ", sound.open(STAGES[args[0]], args[1]), "  mix rate ", AudioServer.get_mix_rate())
	sound.connect_to(sim, objects)


func _physics_process(_delta: float) -> bool:
	if sound == null:
		return false
	ticks += 1
	var seconds := ticks / 60.0
	# 8 s alone, then grow to 7 and 20 units, split into all of them, and gather again.
	for at: int in [8, 9, 10, 11, 12, 13]:
		if ticks == at * 60: sim.spawn(level.start, 1)
	if ticks == 20 * 60: sim.spawn(level.start, 7)
	if ticks == 26 * 60: sim.spawn(level.start, 6)
	sim.split_button(ticks == 32 * 60 or (seconds > 45.0 and seconds < 55.0))
	if solo:
		sound.effects.stop_all()
		for point in sound.placed:
			point.switch(false)
	sim.step(0.0)
	var view := Transform2D(0.0, sim.largest().centroid if sim.blobs.size() else Vector2.ZERO)
	sound.step(view)
	log_.append([sound.song.time, sound.song.get_playback_position(), recorded.size() + capture.get_frames_available(), sound.singers, sim.total_units(),
			sound.song.level.values(), sound.effects.voices.filter(func(v: EffectVoices.Voice) -> bool: return v.active()).map(func(v: EffectVoices.Voice) -> String: return v.sound)])
	recorded.append_array(capture.get_buffer(capture.get_frames_available()))
	if seconds < length:
		return false
	_save()
	return true


func _save() -> void:
	var data := PackedByteArray()
	data.resize(recorded.size() * 4)
	var peak := 0.0
	for i in recorded.size():
		peak = maxf(peak, maxf(absf(recorded[i].x), absf(recorded[i].y)))
		data.encode_s16(i * 4, int(clampf(recorded[i].x, -1.0, 1.0) * 32767.0))
		data.encode_s16(i * 4 + 2, int(clampf(recorded[i].y, -1.0, 1.0) * 32767.0))
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.stereo = true
	wave.mix_rate = int(AudioServer.get_mix_rate())
	wave.data = data
	wave.save_to_wav(out)
	FileAccess.open(out.get_basename() + ".json", FileAccess.WRITE).store_string(JSON.stringify({"parts": sound.song._parts, "ticks": log_, "lost": capture.get_discarded_frames()}))
	print("%.1f s, peak %.2f, lost frames %d, %s" % [recorded.size() / AudioServer.get_mix_rate(), peak, capture.get_discarded_frames(), out])
