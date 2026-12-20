class_name LocalSkin
extends RefCounted
## Optional art for side-by-side comparison, read at run time from local_assets/
## (made by tools/import_local_assets.py from your own disc image). Nothing here is
## bundled: if the folder is missing, load_all() is empty and the built-in art is used.

const ROOT := "res://local_assets/textures/"
const CHARACTERS := ["74ed207c907a", "308f344b5102", "f2af1adec012", "8ba23da8da44", "ac939e1794a8", "c46bd1ec69f8"]
const BACKDROP := "71d18850eb7e"
const BERRY := "5eb3a6d79de4"
## Where the round body sits inside a character picture.
const BODY_CENTER := Vector2(79.5, 59.0)
const BODY_RADIUS := Vector2(29.7, 27.0)
const REACH := 1.75   ## Draw this far past the body, so that hair is included.

static var backdrop: Texture2D
static var berry: Texture2D
static var ground_color := Color.TRANSPARENT
static var sky_color := Color("bde1ec")

var texture: ImageTexture
var body_color := Color.WHITE


static func _image(id: String) -> Image:
	var path := ProjectSettings.globalize_path(ROOT + id + ".png")
	return Image.load_from_file(path) if FileAccess.file_exists(path) else null


static func load_all() -> Array[LocalSkin]:
	var out: Array[LocalSkin] = []
	for id: String in CHARACTERS:
		var image := _image(id)
		if image:
			var s := LocalSkin.new()
			s.texture = ImageTexture.create_from_image(image)
			s.body_color = image.get_pixel(80, 82)
			out.append(s)
	var back := _image(BACKDROP)
	if back:
		ground_color = back.get_pixel(back.get_width() >> 1, back.get_height() - 3)
		sky_color = back.get_pixel(back.get_width() >> 1, back.get_height() / 3)
		backdrop = ImageTexture.create_from_image(back)
	var fruit := _image(BERRY)
	if fruit:
		berry = ImageTexture.create_from_image(fruit.get_region(fruit.get_used_rect()))
	return out


## Maps the picture onto the body's current shape, so that it deforms with it.
func draw_on(b: SoftBlob, canvas: RID) -> void:
	# Curve between the masses: small blobs have few of them.
	var ring := PackedVector2Array()
	var dirs := PackedVector2Array()
	var masses := b.pos.size()
	for i in masses:
		for t: float in [0.0, 0.25, 0.5, 0.75]:
			ring.append(b.pos[i].cubic_interpolate(b.pos[(i + 1) % masses], b.pos[i - 1], b.pos[(i + 2) % masses], t))
			dirs.append(b.dirs[i].slerp(b.dirs[(i + 1) % masses], t))
	var n := ring.size()
	var size := texture.get_size()
	var verts := PackedVector2Array([b.centroid])
	var uvs := PackedVector2Array([BODY_CENTER / size])
	var colors := PackedColorArray([Color.WHITE])
	var tris := PackedInt32Array()
	for i in n:
		for reach: float in [1.0, REACH]:
			verts.append(b.centroid + (ring[i] - b.centroid) * reach)
			uvs.append((BODY_CENTER + dirs[i] * BODY_RADIUS * reach) / size)
			colors.append(Color.WHITE)
		var a := 1 + i * 2
		var c := 1 + (i + 1) % n * 2
		tris.append_array([0, a, c, a, a + 1, c, c, a + 1, c + 1])
	RenderingServer.canvas_item_add_triangle_array(canvas, tris, verts, colors, uvs,
			PackedInt32Array(), PackedFloat32Array(), texture.get_rid())
