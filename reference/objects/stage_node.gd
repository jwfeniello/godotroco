class_name StageNode
extends RefCounted
## One level object. Types with behaviour extend this; plain ones only carry a transform.

var stage: StageObjects
var index := 0
var id := ""
var type := ""
var instance := ""            ## Instance name, such as "|grp_a|move_1".
var parent: StageNode
var pos := Vector2.ZERO
var rot := 0.0
var scale := Vector2.ONE
var props := {}
var inputs := {}
var outputs := {}
var world := Transform2D.IDENTITY
var tracks := {}
var moves := false            ## It, or something above it, can move.
var active := true
var run_box := Rect2()        ## Runs only while this overlaps the screen (section 1.7).
var gated := false


func setup(_data: Dictionary) -> void:
	pass


## Once per step, before blobs are tested against surfaces.
func update() -> void:
	pass


## Once per step and blob: forces and other effects on it.
func affect(_b: ReferenceBlob) -> void:
	pass


## Logic nodes that act inside the signal itself return true.
func signalled(_input: String, _strength: float) -> bool:
	return false


func place() -> void:
	world = file_place()


## Where the level file puts it. Types that move themselves override place(), but start here.
func file_place() -> Transform2D:
	var local := Transform2D(rot, Vector2.ZERO)
	local.x *= scale.x
	local.y *= scale.y
	local.origin = pos
	return parent.world * local if parent else local


## Reads and clears an input event.
func took(input: String) -> bool:
	var slot: int = inputs.get(input, -1)
	if slot < 0 or stage.state[slot] == 0:
		return false
	stage.state[slot] = 0
	return true


func fire(output: String, strength := 0.0) -> void:
	if outputs.has(output):
		stage.fire(outputs[output], strength)


func box(key: String) -> Rect2:
	var r: Array = props[key]
	return world * Rect2(r[0], r[1], r[2] - r[0], r[3] - r[1])


## Track value at `time` seconds, or null. Section 1.4.
static func sample(track: Dictionary, time: float, angle := false) -> Variant:
	var length: float = track.last - track.first
	var data: Array = track.data
	var f: float = 30.0 * time - track.first
	var flags: int = track.flags
	if length <= 0.0 or data.size() < 2:
		return data[0] if data.size() else null
	if f < 0.0 and not flags & 0x10:
		f = 0.0
	elif f > length and not flags & 0x01:
		f = length
	elif f < 0.0 or f > length:
		var back := flags & (0x40 if f < 0.0 else 0x04)
		f = pingpong(f, length) if back else fposmod(f, length)
	var at := minf(f / track.step, data.size() - 1.0)
	var i := int(at)
	var part := at - i
	if not flags & 0x100 or i + 1 >= data.size() or part == 0.0:
		return data[i]
	var a: Variant = data[i]
	var b: Variant = data[i + 1]
	if a is Array:
		return [lerpf(a[0], b[0], part), lerpf(a[1], b[1], part)]
	return lerp_angle(a, b, part) if angle else lerpf(a, b, part)


func pose(time: float) -> void:
	for key: String in tracks:
		match key:
			"pos":
				var v: Array = sample(tracks.pos, time)
				pos = Vector2(v[0], v[1])
			"rotZ":
				rot = sample(tracks.rotZ, time, true)
			"scale":
				var v: Array = sample(tracks.scale, time)
				scale = Vector2(v[0], v[1])
