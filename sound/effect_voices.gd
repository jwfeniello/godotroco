class_name EffectVoices
extends Node
## Plays effects that have no place in the world. docs/AUDIO_SPEC.md 4.1.

const MOST := 24                         ## Effects at once, placed ones included.
const MOST_BLOBS := 5                    ## Of these, voices and sounds of blobs.


class Voice:
	var player: AudioStreamPlayer
	var sound := ""
	var body := 0                        ## The body whose present voice this is, or 0.
	var of_blob := false
	var left := 0.0                      ## Ticks until it ends by itself; INF for endless ones.
	var gain := 1.0
	var volume := 1.0
	var fade := 1.0
	var fade_step := 0.0

	func active() -> bool:
		return left > 0.0

	func apply() -> void:
		player.volume_linear = gain * volume * fade


var files: SoundFiles
var placed := 0                          ## Placed sounds now playing; set by StageSound.
var voices: Array[Voice] = []
var random := RandomNumberGenerator.new()    ## Its own, so that sound changes nothing else.
var _last_take := {}


func _ready() -> void:
	for i in MOST:
		var voice := Voice.new()
		voice.player = AudioStreamPlayer.new()
		add_child(voice.player)
		voices.append(voice)


## Starts an effect. Null if it is unknown, has nothing to play, or there is no room.
func play(sound: String, volume := 1.0, of_blob := false, body := 0) -> Voice:
	var entry := files.find(sound)
	for other: String in entry.get("stops", []):
		silence(other)
	if not entry.has("pcm") and not entry.has("ogg"):
		return null
	var free: Voice = null
	var busy := placed
	var blobs := 0
	for voice in voices:
		if voice.active() and body != 0 and voice.body == body:
			end(voice)
		if not voice.active():
			free = voice
			continue
		busy += 1
		blobs += int(voice.of_blob)
	if free == null or busy >= MOST or (of_blob and blobs >= MOST_BLOBS):
		return null
	var takes := files.takes(entry)
	# Not the same take twice in a row.
	var take := random.randi() % takes.size()
	if takes.size() > 1 and take == _last_take.get(sound, -1):
		take = (take + 1) % takes.size()
	_last_take[sound] = take
	free.sound = sound
	free.body = body
	free.of_blob = of_blob
	free.gain = entry.gain
	free.volume = volume
	free.fade = 1.0
	free.fade_step = 0.0
	free.left = INF if entry.has("loop") else seconds_of(entry, take) * 60.0 + 1.0
	free.player.stream = takes[take]
	free.apply()
	free.player.play()
	return free


static func seconds_of(entry: Dictionary, take := 0) -> float:
	if entry.has("cuts"):
		return (entry.cuts[take + 1] - entry.cuts[take]) / SoundFiles.RATE
	return entry.get("seconds", 0.0)


func fade_out(voice: Voice, ticks: float) -> void:
	if ticks < 1.0:
		end(voice)
	else:
		voice.fade_step = 1.0 / ticks


func end(voice: Voice) -> void:
	voice.left = 0.0
	voice.player.stop()


## Ends every copy of an effect.
func silence(sound: String) -> void:
	for voice in voices:
		if voice.active() and voice.sound == sound:
			end(voice)


func step() -> void:
	for voice in voices:
		if voice.left <= 0.0:
			continue
		voice.left -= 1.0
		if voice.fade_step > 0.0:
			voice.fade = maxf(0.0, voice.fade - voice.fade_step)
			voice.apply()
			if voice.fade <= 0.0:
				end(voice)


func stop_all() -> void:
	for voice in voices:
		end(voice)
