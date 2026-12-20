class_name SceneryFile
extends RefCounted
## A level's scenery or a character's face, read at run time from local_assets/scenery
## (made by tools/import_scenery.py from your own disc image). Also evaluates its animation.

const ROOT := "res://local_assets/scenery/"
const HIDDEN := Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)

static var _images := {}                 ## Texture name -> ImageTexture, shared by all files.

var data := {}
var textures: Array[ImageTexture] = []
var meshes: Array[RID] = []              ## One per surface, made when first drawn.
var _poses := {}                         ## Vector3i(bundle, clip, tick) -> node transforms.


static func exists(path: String) -> bool:
	return FileAccess.file_exists(ProjectSettings.globalize_path(ROOT + path))


## `path` is "150765568.lvl" or "characters/yellow.chr". Null if it was not imported.
static func read(path: String) -> SceneryFile:
	var raw := FileAccess.get_file_as_bytes(ProjectSettings.globalize_path(ROOT + path))
	if raw.size() < 8:
		return null
	var out := SceneryFile.new()
	out.data = bytes_to_var(raw.slice(4).decompress(raw.decode_u32(0), FileAccess.COMPRESSION_DEFLATE))
	for entry: Array in out.data.textures:
		out.textures.append(_texture(entry[0], entry[1], entry[2]))
	out.meshes.resize(out.data.surfaces.size())
	return out


static func _texture(id: String, w: int, h: int) -> ImageTexture:
	if not _images.has(id):
		var raw := FileAccess.get_file_as_bytes(ProjectSettings.globalize_path(ROOT + "textures/" + id))
		var image := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, raw.decompress(w * h * 4, FileAccess.COMPRESSION_DEFLATE))
		image.generate_mipmaps()
		_images[id] = ImageTexture.create_from_image(image)
	return _images[id]


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for mesh in meshes:
			if mesh.is_valid():
				RenderingServer.free_rid(mesh)


func texture_rid(index: int) -> RID:
	return textures[index].get_rid() if index >= 0 else RID()


func mesh(surface: int) -> RID:
	if not meshes[surface].is_valid():
		var s: Array = data.surfaces[surface]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = s[1]
		arrays[Mesh.ARRAY_TEX_UV] = _uv(s)
		arrays[Mesh.ARRAY_INDEX] = s[3]
		if s.size() > 4 and s[4] != null:
			arrays[Mesh.ARRAY_COLOR] = s[4]
		meshes[surface] = RenderingServer.mesh_create()
		RenderingServer.mesh_add_surface_from_arrays(meshes[surface], RenderingServer.PRIMITIVE_TRIANGLES, arrays,
				[], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	return meshes[surface]


## The console keeps a picture in a buffer whose sides are powers of two, and coordinates refer to that buffer.
func _uv(surface: Array) -> PackedVector2Array:
	var image: int = data.materials[surface[0]][1]
	if image < 0:
		return surface[2]
	var size := Vector2(data.textures[image][1], data.textures[image][2])
	var by := Vector2(nearest_po2(int(size.x)), nearest_po2(int(size.y))) / size
	return Transform2D(0.0, by, 0.0, Vector2.ZERO) * (surface[2] as PackedVector2Array) if by != Vector2.ONE else surface[2]


## Vertex colours replace the material's colour.
func surface_tint(surface: int) -> Color:
	var s: Array = data.surfaces[surface]
	return Color.WHITE if s.size() > 4 and s[4] != null else data.materials[s[0]][0]


# Curves: [flags, lead frames, length, frames per sample, samples, z samples]; 30 frames per second.

## Position in a curve's samples at `seconds`.
static func place(curve: Array, seconds: float) -> float:
	var flags: int = curve[0]
	var length: float = curve[2]
	var f: float = seconds * 30.0 + curve[1]
	if length <= 0.0:
		return 0.0
	if f < 0.0:
		f = _repeat(f, length, flags & 0x40) if flags & 0x10 else 0.0
	elif f > length:
		f = _repeat(f, length, flags & 4) if flags & 1 else length
	f /= curve[3]
	return f if flags & 0x100 else floorf(f)


static func _repeat(f: float, length: float, back_and_forth: int) -> float:
	return pingpong(f, length) if back_and_forth else fposmod(f, length)


static func vector(curve: Array, seconds: float) -> Vector2:
	var v: PackedVector2Array = curve[4]
	if v.size() == 1:
		return v[0]
	var at := place(curve, seconds)
	var i := mini(int(at), v.size() - 1)
	return v[i] if i == v.size() - 1 else v[i].lerp(v[i + 1], at - i)


static func number(curve: Array, seconds: float) -> float:
	var v: PackedFloat32Array = curve[4]
	if v.size() == 1:
		return v[0]
	var at := place(curve, seconds)
	var i := mini(int(at), v.size() - 1)
	return v[i] if i == v.size() - 1 else lerpf(v[i], v[i + 1], at - i)


static func angle(curve: Array, seconds: float) -> float:
	var v: PackedFloat32Array = curve[4]
	if v.size() == 1:
		return v[0]
	var at := place(curve, seconds)
	var i := mini(int(at), v.size() - 1)
	return v[i] if i == v.size() - 1 else lerp_angle(v[i], v[i + 1], at - i)


static func color(curve: Array, seconds: float) -> Color:
	var v: PackedColorArray = curve[4]
	var at := place(curve, seconds)
	var i := mini(int(at), v.size() - 1)
	return v[i] if i == v.size() - 1 else v[i].lerp(v[i + 1], at - i)


## On/off values and image numbers are never interpolated.
static func step_index(curve: Array, seconds: float) -> int:
	return mini(int(place(curve, seconds)), curve[4].size() - 1)


# Bundles: small node trees with named clips.

func clip_index(bundle: int, clip: Variant) -> int:
	var clips: Array = data.bundles[bundle].clips
	for i in clips.size():
		if clips[i][0] == clip:
			return i
	return -1


## Length of a clip in ticks.
func clip_ticks(bundle: int, clip: int) -> int:
	return int(data.bundles[bundle].clips[clip][1] * 2.0) if clip >= 0 else 0


## Transforms of every node at a tick of a clip, relative to the bundle. Hidden nodes get HIDDEN.
## Each pose is worked out once and kept, since many objects share one.
func pose(bundle: int, clip: int, tick: int) -> Array[Transform2D]:
	var key := Vector3i(bundle, clip, tick)
	var found = _poses.get(key)
	if found == null:
		found = bundle_pose(data.bundles[bundle], clip, tick / 60.0)
		_poses[key] = found
	return found


static func bundle_pose(b: Dictionary, clip: int, seconds: float) -> Array[Transform2D]:
	var out: Array[Transform2D] = []
	var pos: PackedVector2Array = b.pos.duplicate()
	var rot: PackedFloat32Array = b.rot.duplicate()
	var scale: PackedVector2Array = b.scale.duplicate()
	var shown: PackedByteArray = b.shown.duplicate()
	var parents: PackedInt32Array = b.parents
	if clip >= 0:
		for track: Array in b.clips[clip][2]:
			var node: int = track[0]
			match track[1]:
				0: pos[node] = vector(track[2], seconds)
				1: rot[node] = angle(track[2], seconds)
				2: scale[node] = vector(track[2], seconds)
				3: shown[node] = track[2][4][step_index(track[2], seconds)]
	for i in parents.size():
		var at := Transform2D(rot[i], scale[i], 0.0, pos[i]) if shown[i] else HIDDEN
		out.append(at if parents[i] < 0 else out[parents[i]] * at)
	return out
