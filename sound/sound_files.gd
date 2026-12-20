class_name SoundFiles
extends RefCounted
## Music and effects from local_assets/audio (made by tools/import_audio.py from your own disc
## image). What a stage needs is loaded on a worker thread; asking for it earlier loads it at once.

const ROOT := "res://local_assets/audio/"
const COMMON := "petton_prototype"
const RATE := 44100

static var _indexes := {}                ## Bank -> its effects.
static var _streams := {}                ## Path -> its AudioStreams, for the present stage.

var banks := PackedStringArray()         ## Searched in this order.
var _task := -1
var _loaded := {}                        ## Filled in by the worker.


static func exists(path: String) -> bool:
	return FileAccess.file_exists(ProjectSettings.globalize_path(ROOT + path))


## A .json file, or null if it was not imported.
static func read_json(path: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path(ROOT + path))) if exists(path) else null


## The index.json entry of an effect, or an empty one.
func find(sound: String) -> Dictionary:
	for bank in banks:
		if not _indexes.has(bank):
			var index: Variant = read_json("sounds/%s/index.json" % bank)
			_indexes[bank] = index if index else {}
			for entry: Dictionary in _indexes[bank].values():
				entry.folder = "sounds/%s/" % bank
		if _indexes[bank].has(sound):
			return _indexes[bank][sound]
	return {}


## Variations of an effect.
func takes(entry: Dictionary) -> Array:
	return _get_streams(_plain_job(entry))


## The left and the right half of an effect whose two sides are mixed separately.
func sides(entry: Dictionary) -> Array:
	return _get_streams(_sides_job(entry))


func song_part(file: String, loop: float) -> AudioStream:
	return _get_streams(["songs/" + file, [file], loop])[0]


# A job is [key, files, loop start in seconds or -1, entry of a .pcm file].

func _plain_job(entry: Dictionary) -> Array:
	var file: String = entry.get("pcm", entry.get("ogg", ""))
	return [entry.folder + file, [file], entry.get("loop", -1.0), entry]


func _sides_job(entry: Dictionary) -> Array:
	return [entry.folder + entry.sides[0], entry.sides, entry.get("loop", -1.0)]


func _get_streams(job: Array) -> Array:
	if not _streams.has(job[0]):
		poll()
	if not _streams.has(job[0]):
		_streams[job[0]] = _read(job)
	return _streams[job[0]]


## Loads effects (entries, then entries used on both sides) and song files ([file, loop start]).
## Drops everything else.
func prepare(plain: Array, two_sided: Array, songs: Array) -> void:
	var jobs := []
	for song: Array in songs:
		jobs.append(["songs/" + song[0], [song[0]], song[1]])
	for entry: Dictionary in plain:
		if entry.has("pcm") or entry.has("ogg"):
			jobs.append(_plain_job(entry))
	for entry: Dictionary in two_sided:
		if entry.has("sides"):
			jobs.append(_sides_job(entry))
	var kept := {}
	var missing := []
	for job: Array in jobs:
		if _streams.has(job[0]):
			kept[job[0]] = _streams[job[0]]
		else:
			missing.append(job)
	_streams = kept
	if missing.is_empty():
		return
	_task = WorkerThreadPool.add_task(func() -> void:
		for job: Array in missing:
			_loaded[job[0]] = _read(job))


## Takes over what the worker has loaded, once it is done. True if nothing is left to wait for.
func poll(wait := false) -> bool:
	if _task < 0:
		return true
	if not wait and not WorkerThreadPool.is_task_completed(_task):
		return false
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_streams.merge(_loaded)
	_loaded = {}
	return true


static func _read(job: Array) -> Array:
	var folder: String = job[0].get_base_dir() + "/"
	var out := []
	for file: String in job[1]:
		var path := ProjectSettings.globalize_path(ROOT + folder + file)
		if file.ends_with(".pcm"):
			var bytes := FileAccess.get_file_as_bytes(path)
			var frame := 4 if job[3].stereo else 2
			var cuts: Array = job[3].cuts
			for i in cuts.size() - 1:
				var wave := AudioStreamWAV.new()
				wave.format = AudioStreamWAV.FORMAT_16_BITS
				wave.stereo = job[3].stereo
				wave.mix_rate = RATE
				wave.data = bytes.slice(int(cuts[i]) * frame, int(cuts[i + 1]) * frame)
				if job[2] >= 0.0:
					wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
					wave.loop_begin = roundi(job[2] * RATE)
					wave.loop_end = int(cuts[i + 1] - cuts[i])
				out.append(wave)
		else:
			var stream := AudioStreamOggVorbis.load_from_file(path)
			if stream and job[2] >= 0.0:
				stream.loop = true
				stream.loop_offset = job[2]
			out.append(stream)
	return out
