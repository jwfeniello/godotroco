class_name TiltInput
extends RefCounted
## Turns two held buttons into a tilt angle and a charged jump.
## One button tilts. Both charge, and releasing either one jumps.

var params: BlobParams
var tilt := 0.0
var charge := 0.0
var charging := false
var _lock_time := 0.0


func _init(p: BlobParams) -> void:
	params = p


## Returns jump strength 0..1 on the frame a jump is released, otherwise -1.
func update(dt: float, left: bool, right: bool) -> float:
	var strength := -1.0
	if left and right:
		if not charging:
			charging = true
			charge = 0.0
		charge = minf(1.0, charge + dt / params.jump_charge_time)
		return strength   # Tilt holds still while charging.
	if charging:
		strength = charge
		charging = false
		charge = 0.0
		# Fingers rarely lift together, so briefly ignore the button still held.
		_lock_time = params.jump_release_grace
	_lock_time = maxf(0.0, _lock_time - dt)
	if _lock_time > 0.0 and (left or right):
		return strength
	var want := float(right) - float(left)
	var rate := params.tilt_rate_degrees if want != 0.0 else params.return_rate_degrees
	tilt = move_toward(tilt, want * deg_to_rad(params.max_tilt_degrees), deg_to_rad(rate) * dt)
	return strength
