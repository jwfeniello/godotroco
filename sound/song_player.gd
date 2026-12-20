class_name SongPlayer
extends AudioStreamPlayer
## A stage's song: the streamed backing, instrument layers and sung parts, as files of equal length
## that run in one AudioStreamSynchronized and so cannot drift apart. docs/AUDIO_SPEC.md 2 and 3.

const CENTER := 0.70710678
const PART := 0.5                        ## Measured on sung notes in recordings. ASSUMPTION: the instrument layers too.
const BODIES := {0: 1, 1: 2, 2: 5, 3: 10}            ## Sung part -> singing bodies it needs.
const UNITS := {10: 1, 11: 6, 12: 16, 13: 20}        ## Instrument layer -> units it needs.

var time := 0.0                          ## Place in the files, in seconds.
var fade := 1.0                          ## Of the whole song.
var level := {}                          ## Part -> 0 to 128.
var on := {}                             ## Part -> it is to be heard.
var begun := false

var _parts := []                         ## [channel or -1 for the backing, file, gain]
var _cues := {}                          ## Part -> times at which it may come in.
var _cue := {}                           ## Part -> cues passed so far.
var _mouths := {}                        ## Part -> [times, levels]
var _length := 0.0
var _loop := 0.0
var _volumes := [1.0, 1.0]               ## Of the stream and of the parts.
var _place := 0.0                        ## As the sound card last gave it.
var _latency := 0.0                      ## From mixing to hearing.
var _fade_to := 1.0
var _fade_step := 0.0
var _sync: AudioStreamSynchronized


## Reads a song. Its files still have to be loaded; see files().
func open(song: String, stream_volume: float, part_volume: float) -> bool:
	var data: Variant = SoundFiles.read_json("songs/%s.json" % song)
	if data == null:
		return false
	_parts = data.parts
	_length = data.seconds
	_loop = data.loop
	_volumes = [stream_volume, part_volume]
	for key: String in data.cues:
		_cues[int(key)] = PackedFloat32Array(data.cues[key])
	for key: String in data.mouths:
		_mouths[int(key)] = [PackedFloat32Array(data.mouths[key][0]), PackedInt32Array(data.mouths[key][1])]
	return true


## [file, loop start] of everything that has to be loaded before begin().
func files() -> Array:
	return _parts.map(func(part: Array) -> Array: return [part[1], _loop])


## Sets the files up, paused: that takes some milliseconds, and resuming takes none.
func prepare(from: SoundFiles) -> void:
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = _parts.size()
	for i in _parts.size():
		_sync.set_sync_stream(i, from.song_part(_parts[i][1], _loop))
		_sync.set_sync_stream_volume(i, -80.0)
	stream = _sync
	play()
	stream_paused = true


## Starts everything together, after prepare(). Parts without enough bodies or units are silent from the start.
func begin(bodies: int, units: int) -> void:
	for i in _parts.size():
		var part := int(_parts[i][0])
		on[part] = part < 0 or _enough(part, bodies, units)
		level[part] = 128 if on[part] else 0
		_cue[part] = 0
		_set_volume(i)
	begun = true
	stream_paused = false
	_place = get_playback_position()
	_latency = clampf(AudioServer.get_output_latency(), 0.0, 0.1)


## `seconds` for a full fade from 1 to 0. A song that has faded out is stopped.
func fade_to(value: float, seconds: float) -> void:
	_fade_to = value
	_fade_step = 1.0 / maxf(1.0, seconds * 60.0)


func step(bodies: int, units: int) -> void:
	if not begun:
		return
	_advance()
	fade = move_toward(fade, _fade_to, _fade_step)
	if fade <= 0.0 and _fade_to <= 0.0:
		begun = false
		stop()
		return
	for i in _parts.size():
		var part := int(_parts[i][0])
		if part >= 0:
			_step_part(part, _enough(part, bodies, units))
		_set_volume(i)


## Leaves in 32 ticks. Comes back in 12, but only from the part's next note or bar line.
func _step_part(part: int, wanted: bool) -> void:
	var passed: int = _cues[part].bsearch(time, false) if _cues.has(part) else 0
	if not wanted:
		on[part] = false
	elif not on[part] and passed != _cue[part]:
		on[part] = true
	_cue[part] = passed
	level[part] = mini(128, level[part] + 11) if on[part] else maxi(0, level[part] - 4)


static func _enough(part: int, bodies: int, units: int) -> bool:
	return bodies >= BODIES[part] if BODIES.has(part) else units >= UNITS.get(part, 1)


## Follows the sound card's clock, smoothly: its place moves in steps of one mixed block.
## (AudioServer.get_time_since_last_mix() would be finer, but waits for a block being mixed.)
func _advance() -> void:
	time += 1.0 / 60.0
	var place := get_playback_position()
	if playing and place != _place:
		_place = place
		var off := wrapf(place - time, -0.5 * (_length - _loop), 0.5 * (_length - _loop))
		time += off if absf(off) > 0.1 else off * 0.05
	if time >= _length:
		time -= _length - _loop
		for part: int in _cues:
			_cue[part] = _cues[part].bsearch(_loop, false)


## What a file is played at. The stream's volume is squared, the parts' is not (section 2.4).
func gain(i: int) -> float:
	var part := int(_parts[i][0])
	if part < 0:
		return pow(_volumes[0] * fade, 2) * CENTER * _parts[i][2]
	return PART * _volumes[1] * fade * level[part] / 128.0 * _parts[i][2]


func _set_volume(i: int) -> void:
	var volume := maxf(-80.0, linear_to_db(gain(i)))
	if _sync.get_sync_stream_volume(i) != volume:
		_sync.set_sync_stream_volume(i, volume)


## Mouth level of a sung part now: 0 to 15, or -1 while it does not sing.
func mouth(part: int) -> int:
	if not begun or not _mouths.has(part):
		return -1
	var i: int = _mouths[part][0].bsearch(time - _latency, false) - 1
	return _mouths[part][1][i] if i >= 0 else -1
