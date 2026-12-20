class_name BlobParams
extends Resource
## Every physics tunable in one place. Units: pixels, seconds, unit-blob masses.
## Defaults are original values chosen for this project, not measurements of any
## other game. Put measured or preferred values in a saved .tres instead.

@export_group("Body")
@export var unit_radius := 24.0          ## Radius of a one-unit blob.
@export var point_spacing := 13.0        ## Target distance between ring masses.
@export var min_points := 12
@export var max_points := 48
@export var max_units := 20

@export_group("Springs")
@export var edge_stiffness := 6000.0     ## Perimeter spring constant k (mass/s^2).
@export var area_stiffness := 60.0       ## Pressure: resistance to area change.
@export var shape_rate := 14.0           ## Pull towards the round rest shape (1/s).
@export var damping := 0.25              ## Decay of all motion (1/s).
@export var wobble_damping := 5.0        ## Decay of internal motion only (1/s).
@export var settle_speed := 15.0         ## Grounded blobs slower than this come to rest.
@export var settle_damping := 4.0        ## How quickly they do (1/s).
@export var area_recovery := 5.0         ## How fast area settles after split/merge (1/s).

@export_group("World")
@export var gravity := 900.0
@export var friction := 0.8
@export var blob_friction := 0.1
@export var max_speed := 1100.0
@export var substeps := 4

@export_group("Tilt")
@export_range(0, 80) var max_tilt_degrees := 32.0
@export var tilt_rate_degrees := 95.0    ## While L or R is held (deg/s).
@export var return_rate_degrees := 130.0 ## After release (deg/s).

@export_group("Jump")
@export var jump_speed := 520.0          ## Launch speed at full charge.
@export_range(0, 1) var min_jump_fraction := 0.55
@export var jump_charge_time := 0.45
@export_range(0, 0.6) var charge_squash := 0.28
@export var jump_release_grace := 0.12  ## Tilt holds still this long after a jump.
@export var coyote_time := 0.1
@export_range(-1, 1) var ground_normal_min := 0.35 ## dot(normal, up) that counts as ground.

@export_group("Split and merge")
@export var split_speed := 90.0
@export var merge_cooldown := 0.5        ## Newly split blobs cannot merge for this long.
@export var gather_acceleration := 420.0 ## Pull towards the nearest blob while merging.


## The same behaviour at another size: every length is multiplied by `s`.
func scaled(s: float) -> BlobParams:
	var p: BlobParams = duplicate()
	for key: String in ["unit_radius", "point_spacing", "gravity", "max_speed", "jump_speed",
			"split_speed", "gather_acceleration", "settle_speed"]:
		p.set(key, get(key) * s)
	p.area_stiffness = area_stiffness / (s * s)
	return p


func unit_area() -> float:
	return PI * unit_radius * unit_radius


func radius_for(units: int) -> float:
	return unit_radius * sqrt(float(units))


func points_for(units: int) -> int:
	return clampi(roundi(TAU * radius_for(units) / point_spacing), min_points, max_points)
