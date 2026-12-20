class_name StemMixer
extends AudioStreamPlayer
## Plays loops of equal length in lockstep and fades each one by game state.
## Give it real recordings through `stems`; otherwise it synthesises a short loop.

enum Layer { BASS, DRUMS, CHORDS, MELODY, SPARKLE }

@export var stems: Array[AudioStream] = []   ## In Layer order.
@export var fade_rate := 3.5                 ## 1/s

var gains := PackedFloat32Array([0, 0, 0, 0, 0])
var targets := PackedFloat32Array([0, 0, 0, 0, 0])
var _sync: AudioStreamSynchronized
var _task := -1
var _made: Array[AudioStream] = []


func _ready() -> void:
	if stems.is_empty():
		_task = WorkerThreadPool.add_task(func() -> void: _made = StemSynth.make_all())
	else:
		_start(stems)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _start(list: Array[AudioStream]) -> void:
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = mini(list.size(), gains.size())
	for i in _sync.stream_count:
		_sync.set_sync_stream(i, list[i])
		_sync.set_sync_stream_volume(i, -60.0)
	stream = _sync
	play()


## More separate blobs bring in more voices. Speed adds drums, air adds sparkle.
static func mix_for(blob_count: int, speed: float, airborne: float, units: int) -> PackedFloat32Array:
	return PackedFloat32Array([
		0.0 if units == 0 else 0.9,
		clampf(speed / 220.0, 0.0, 1.0) * 0.8,
		clampf(units / 6.0, 0.15, 0.7),
		clampf((blob_count - 1) / 4.0, 0.0, 0.8),
		clampf(airborne, 0.0, 1.0) * 0.6,
	])


func follow(sim: BlobSim) -> void:
	var speed := 0.0
	var airborne := 0.0
	var units := maxi(1, sim.total_units())
	for b in sim.blobs:
		speed += b.velocity().length() * b.units / units
		airborne += float(b.air_time > 0.2) * b.units / units
	targets = mix_for(sim.blobs.size(), speed, airborne, sim.total_units())


func _process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_start(_made)
	if _sync == null:
		return
	var blend := 1.0 - exp(-fade_rate * delta)
	for i in _sync.stream_count:
		gains[i] = lerpf(gains[i], targets[i], blend)
		_sync.set_sync_stream_volume(i, maxf(-60.0, linear_to_db(gains[i])))
