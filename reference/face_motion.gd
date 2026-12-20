class_name FaceMotion
## How far each face clip moves the top of a body, tick by tick. PHYSICS_SPEC 1.10. The game applies
## this to the ring itself, so it is part of the simulation. Read from the imported face file.

const CHARACTER := "characters/yellow.chr"     ## All six have the same movement.

static var _tables := {}
static var _file: SceneryFile
static var _looked := false


## In face axes: x to the right, y towards the centre. Zero without the imported files.
static func at(clip: String, tick: int) -> Vector2:
	if not _tables.has(clip):
		_tables[clip] = _read(clip)
	var table: PackedVector2Array = _tables[clip]
	return table[tick % table.size()] if table else Vector2.ZERO


static func _read(clip: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not _looked:
		_looked = true
		_file = SceneryFile.read(CHARACTER)
	if _file == null or clip == "sleeploop":     # The game never moves the ring in this one.
		return out
	var top: int = _file.data.bundles[0].names.find("P_pe_all")
	var index := _file.clip_index(0, clip)
	for tick in _file.clip_ticks(0, index):
		out.append(_file.pose(0, index, tick)[top].origin)
	return out
