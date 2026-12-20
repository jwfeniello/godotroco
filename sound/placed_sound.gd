class_name PlacedSound
extends AudioStreamPlayer
## soundpoint and soundline: an effect at a place or along a path, heard by two listening points.
## docs/AUDIO_SPEC.md 4.4. Also used for rolling platforms.

const EAR := 50.0                        ## Listening points: this far left and right of the camera.

var node: StageNode
var sound := ""
var on := false
var near := 0.0                          ## Full volume up to here, silent from `far` on.
var far := 0.0
var volumes := Vector2.ZERO              ## Left and right, 0 to 1.
var strength := 1.0                      ## Extra factor, for rolling platforms.

var _entry := {}
var _files: SoundFiles
var _sync: AudioStreamSynchronized
var _path := PackedVector2Array()        ## In the world; one point for a soundpoint.
var _box := Rect2()
var _pitches := Vector2.ONE
var _left := 0.0                         ## Ticks until it ends by itself.


static func make(for_node: StageNode, for_sound: String, files: SoundFiles) -> PlacedSound:
	var out := PlacedSound.new()
	out.node = for_node
	out.sound = for_sound
	out._files = files
	out._entry = files.find(for_sound)
	var p := for_node.props
	out.near = minf(p.get("min_range", 150.0), p.get("max_range", 300.0))
	out.far = maxf(p.get("min_range", 150.0), p.get("max_range", 300.0))
	out._pitches = Vector2(p.get("st_pitch", 1.0), p.get("end_pitch", 1.0))
	out.pitch_scale = out._pitches.x
	out._place()
	return out


func _place() -> void:
	_path.clear()
	var local: Array = node.props.get("path", [])
	for i in range(0, local.size(), 2):
		_path.append(node.world * Vector2(local[i], local[i + 1]))
	if _path.is_empty():
		_path.append(node.world.origin)
	_box = Rect2(_path[0], Vector2.ZERO)
	for q in _path:
		_box = _box.expand(q)
	_box = _box.grow(far + EAR)


func is_active() -> bool:
	return _left > 0.0


func switch(to: bool) -> void:
	on = to
	if not on and _left != 0.0:
		_end()


## Sets up the sound, silent and paused: starting a stream takes over a millisecond, resuming nothing.
func prepare() -> void:
	if _sync or not _entry.has("sides"):
		return
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = 2
	var halves := _files.sides(_entry)
	for i in 2:
		_sync.set_sync_stream(i, halves[i])
		_sync.set_sync_stream_volume(i, -80.0)
	stream = _sync
	if _entry.has("loop"):
		play()
		stream_paused = true


func _end() -> void:
	_left = 0.0
	if _entry.has("loop"):
		stream_paused = true
	else:
		stop()


## `view`: the camera's place and turn. `room`: false if too many effects play already.
func step(view: Transform2D, room: bool) -> void:
	if not on:
		return
	if node.moves:
		_place()
	volumes = Vector2.ZERO
	if _box.has_point(view.origin):
		var side := view.x.normalized() * EAR
		volumes = Vector2(_volume_at(view.origin - side), _volume_at(view.origin + side)) * strength
	if volumes == Vector2.ZERO:
		if _left != 0.0:
			_end()
		return
	if _left == 0.0:
		if not room or not _entry.has("sides"):
			return
		_start()
	elif _left > 0.0:
		_left -= 1.0
		if _left <= 0.0:
			_left = -1.0                 # Over. It can start again after it was out of reach.
	for i in 2:
		_sync.set_sync_stream_volume(i, maxf(-80.0, linear_to_db(volumes[i] * _entry.side_gains[i])))
	if _pitches.x != _pitches.y:
		pitch_scale = lerpf(_pitches.x, _pitches.y, _share_along(view.origin))


func _start() -> void:
	prepare()
	if _entry.has("loop"):
		_left = INF
		stream_paused = false
	else:
		_left = _entry.seconds * 60.0 + 1.0
		play()


func _volume_at(ear: Vector2) -> float:
	var best := ear.distance_to(_path[0])
	for i in _path.size() - 1:
		best = minf(best, Geometry2D.get_closest_point_to_segment(ear, _path[i], _path[i + 1]).distance_to(ear))
	return clampf((far - best) / maxf(far - near, 0.001), 0.0, 1.0)


## How far along the path its nearest point to `at` is, 0 to 1.
func _share_along(at: Vector2) -> float:
	var best := INF
	var share := 0.0
	var length := 0.0
	for i in _path.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(at, _path[i], _path[i + 1])
		if q.distance_to(at) < best:
			best = q.distance_to(at)
			share = length + q.distance_to(_path[i])
		length += _path[i].distance_to(_path[i + 1])
	return share / maxf(length, 0.001)
