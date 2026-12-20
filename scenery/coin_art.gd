class_name CoinArt
extends RefCounted
## Draws the winged pickups from the art in local_assets/scenery/art. The spec does not give
## their layout: these sizes were measured on screenshots of the running game.

const PINK := Color8(239, 9, 124)
const DISC := Rect2(-3.4, -3.4, 6.8, 6.8)
const BUG := Rect2(-5, -5, 10, 5)
const EYES := Rect2(-2.55, -4.45, 5.1, 2.5)
const FLAP_TICKS := 4            ## ASSUMPTION
const FLY_TICKS := 45            ## ASSUMPTION: how long a freed bug takes to fade.

var _art := {}


func _init() -> void:
	for name: String in ["coin_body", "coin_eye", "coin_picori", "coin_item", "coin_simple2"]:
		var path := ProjectSettings.globalize_path(SceneryFile.ROOT + "art/%s.png" % name)
		if FileAccess.file_exists(path):
			var image := Image.load_from_file(path)
			image.generate_mipmaps()
			_art[name] = ImageTexture.create_from_image(image)


static func is_coin(type: String) -> bool:
	return type.contains("coin_") or type == "event_item"


## `phase` is a random start of the bobbing; `taken` is the number of ticks since it was taken, or -1.
func draw(item: RID, type: String, tick: int, phase: float, world: Transform2D, taken := -1) -> void:
	RenderingServer.canvas_item_clear(item)
	if _art.is_empty() or taken >= FLY_TICKS:
		return
	var at := world.origin + Vector2(0, 1.5 * sin(phase + 0.1 * tick))
	var tint := Color.WHITE
	if taken >= 0:
		# The pink fruit goes to the blob; the bug it hung from flies off and fades.
		at += Vector2.from_angle(phase) * taken * 0.4
		tint.a = 1.0 - float(taken) / FLY_TICKS
	RenderingServer.canvas_item_set_transform(item, Transform2D(phase if taken >= 0 else 0.0, at))
	var flap := (tick + int(phase * 10.0)) / FLAP_TICKS % 2
	if type.ends_with("item"):
		_part(item, "coin_item", Rect2(-6, -6, 12, 12), Rect2(0, 0, 32, 32), tint)
		return
	if type == "coin_simple" and taken < 0:
		_part(item, "coin_simple2", Rect2(-4.9, -6.1, 9.8, 9.8), Rect2(flap * 32, 0, 32, 32), tint)
		return
	_part(item, "coin_body", BUG, Rect2(0, flap * 32, 64, 32), tint)
	if taken < 0:
		_part(item, "coin_picori", DISC, Rect2(0, 0, 64, 64), PINK)
	_part(item, "coin_eye", EYES, Rect2(0, 21.5, 41, 20), tint)


func _part(item: RID, art: String, to: Rect2, from: Rect2, tint: Color) -> void:
	if _art.has(art):
		RenderingServer.canvas_item_add_texture_rect_region(item, to, _art[art].get_rid(), from, tint)
