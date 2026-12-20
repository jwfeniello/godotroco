class_name ReferenceInput
extends TiltInput
## Tilt and jump timing as described in the physics reference, sections 2 and 3.1.
## One update is one tick.

var _hold := 0
var _ease := 1.0
var _frozen := 0


func update(_dt: float, left: bool, right: bool) -> float:
	if left and right:
		charging = true
		charge = minf(1.0, charge + 0.1)
		return -1.0
	var strength := -1.0
	if charging:
		strength = (4.0 * charge * charge + 3.0) / 7.0
		charging = false
		charge = 0.0
		_frozen = 3
	if _frozen > 0:
		_frozen -= 1
		return strength
	var degrees := rad_to_deg(tilt)
	if left or right:
		degrees = clampf(degrees + (1.0 if right else -1.0), -30.0, 30.0)
		_hold = 60
		_ease = 1.0
	elif _hold > 0:
		_hold -= 1
	else:
		_ease += 0.1
		degrees = move_toward(degrees, 0.0, 0.1 * _ease)
	tilt = deg_to_rad(degrees)
	return strength
