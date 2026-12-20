class_name ReferenceBlob
extends SoftBlob
## Body state for ReferenceSim. Lengths are world units; velocity is pos - prev per step.

const UNIT := 5.1766
const STIFFNESS := 6.88      ## 16 * 0.43

var age := 1
var last_centroid := Vector2.ZERO   ## Centre at the end of the step before.
## The centre as it was just before the last contact corrections (measured: this is the one
## that contact rays start from). Wind-up and placement use it too.
var core := Vector2.ZERO
## Where each point was when its box for the first, rough contact test was made: after the blob's move, and again
## after each contact. A stream or gust moves the point without renewing it, so short edges can be missed.
## PHYSICS_SPEC 5.2, "The stored point box".
var boxed_at := PackedVector2Array()

func box_meets(i: int, start: Vector2, lo: Vector2, hi: Vector2) -> bool:
	var q := boxed_at[i]
	return maxf(q.x, start.x) >= lo.x and minf(q.x, start.x) <= hi.x and maxf(q.y, start.y) >= lo.y and minf(q.y, start.y) <= hi.y

var pushes := PackedVector2Array()   ## Terrain push on each point in the last step.

# Standing up, hopping and idling (section 4.7).
enum Mode { NONE, GATHER, STAND, WANDER, FIDGET, SWIM }
enum Phase { SETTLE, PLANTED, AFTER_HOP }
var mode := Mode.NONE
var phase := Phase.SETTLE
var phase_ticks := 0
var planted := {}                    ## Point index -> held position.
var still_ticks := 0
var mode_ticks := 0                  ## Ticks left of an idle activity.
var activities := 0
var wander := 0
var wander_turn := 0.0
var contact_sum := Vector2.ZERO
var slot := 0                  ## Its number among the 30 bodies the original has room for.
var turns_to_origin := false  ## Only in its first step. See ReferenceSim._add.
var unturned := PackedVector2Array()  ## Its ring before that turn, during the step.
var is_ball := false
var recoil := 0.0            ## Balls only: a correction also moves the previous position by this much of it.
## The face clip, which also moves the body. See play() and lean().
var clip := "oh"
var clip_tick := 0.0
var clip_rate := 1.0
var clip_left := 0
var clip_next := "stay"
var clip_mode := Mode.NONE    ## The mode the clip was chosen for.
var mirrored := false
var gulps_now := false        ## It was a fruit: the gulp is one step further.
var ate := false              ## A fruit in the last step: the gulp starts in this one.
var leaned := PackedVector2Array()
var zone_box := Rect2()       ## Around the points before and after the last move, for zone tests.
# What characters do to it (OBJECTS_SPEC 15).
var ghost := false            ## Touches nothing.
var grip := 0.0               ## Spring strength while it is held, if not 0.
var tickled := 0              ## Ticks left of helpless laughing.
var thrown_up := 0            ## Steps since the laughing face last threw it.
var clingers: Array[StageNode] = []
var wet := false              ## In a watery stream or fountain.
var led := false              ## Hops along by itself towards `lead`: -1 left, 1 right.
var led_by_zone := false
var lead := 0.0
var staying := 0              ## In an area: 1 never starts to idle, 2 stays planted.
var rope_next: StageWater.Rope ## It belongs to this rope from the next step on.
var mouth := Vector2.ZERO     ## Where its mouth was drawn last.
var waiting := false          ## For a song to begin.
var eager := false            ## Hops higher, on its way to a place in a song.
var talks := false            ## Hops to the one it wants to talk to.
var toward := Vector2.ZERO
var pause := 0                ## Steps it stands between these hops.
var joy := false              ## Does one high hop as soon as it stands.
var expression := ""          ## Face clip to show instead of the usual one.
var kind := ""                ## Its character, if it is not the player's.
var gazing := false           ## Looks at something: never planted.
var stays := false            ## In the fidgeting state because of an area or a song.
var rope_near := Vector2.INF  ## Nearest point of a rope within 50 u: it turns its top that way.
var curious := false          ## Looks at something; no rolling assist.
var color := ""               ## Another character's colour, if it was repainted.
var crossed_normal := Vector2.ZERO
var solid_push := Vector2.ZERO ## Push from solids in the last step.
var contacts := 0            ## Contacts that count as ground.
var touches := 0             ## All contacts; only the first half of them get friction.
var gripped := false         ## Touched something with positive friction.
var stray := false           ## Knocked loose: cannot be used, and vanishes after a while.

# Bouncy surfaces touched in the last step (OBJECTS_SPEC 4.2).
var bounce_count := 0
var bounce_pull := Vector2.ZERO
var bounce_along := Vector2.ZERO
var bounce_by: Surface

# Effects of level objects.
var in_gust := false
var gust_ticks := 0
var carried_by: StageNode
var held_by: StageNode       ## An enemy that is biting it.
var carried_to := 0
var wind_locks := {}
var extra_support := false
var was_busy := false
var busy := false            ## Eating a berry or searching a bush.
var water: StageWater.Water  ## The pool it is in, decided at the last contacts.
var water_factor := 1.0      ## Weakens gravity or lift near the surface.
var swim_ticks := 0          ## Counts down from 61 once the surface is no longer found.
var swim_lock := 0           ## After jumping out: no second one and no push for a while.
var rope: StageWater.Rope
var loses_speed := true
var stretch := 2.5
var clinging := false
var cling_wait := 0
var sticks := {}             ## See Clinging.
var in_stiff_area := false
var gravity_scale := 1.0
var split_into := 0
var rolled := 0              ## Ticks of steady rolling.
var not_rolled := 0
var assist := 1.0
var was_ordinary := true
var shed := 0                ## Units to drop when the wind-up ends; 0 splits fully.
var windup := -1             ## Ticks since a split was asked for.
var growth := 0
var growth_wait := 0
var pair_i := PackedInt32Array()
var pair_j := PackedInt32Array()
var pair_rest := PackedFloat32Array()
var min_rest := INF


func _init(p: BlobParams, unit_count: int) -> void:
	super(p, unit_count)
	var n := 8 if units == 1 else (16 if units <= 13 else 32)
	rest_radius = UNIT * sqrt(float(units))
	rest_area = 0.5 * n * rest_radius * rest_radius * sin(TAU / n)
	inv_point_mass = float(n) / units
	pos.resize(n); prev.resize(n); vel.resize(n); dirs.resize(n); pushes.resize(n); leaned.resize(n)
	for i in n:
		dirs[i] = Vector2.from_angle(TAU * i / n - PI / 2.0)   # Clockwise from the top.
	for i in n:
		for j in range(i + 1, n):
			pair_i.append(i)
			pair_j.append(j)
			pair_rest.append(maxf(0.1, rest_radius * dirs[i].distance_to(dirs[j])))
			min_rest = minf(min_rest, pair_rest[-1])


func place(center: Vector2, step_velocity: Vector2, scale := 1.0) -> void:
	for i in pos.size():
		pos[i] = center + dirs[i] * rest_radius * scale
		prev[i] = pos[i] - step_velocity
	sync()
	core = center


## Updates what drawing and the camera read (velocity there is per second).
func sync() -> void:
	var sin_sum := 0.0
	var cos_sum := 0.0
	refresh()
	for i in pos.size():
		vel[i] = (pos[i] - prev[i]) * 60.0
		sin_sum += dirs[i].cross(pos[i] - centroid)
		cos_sum += dirs[i].dot(pos[i] - centroid)
	angle = atan2(sin_sum, cos_sum)
	mouth = pos[0] + (centroid - pos[0]).normalized() * 6.0


## Resting on something within 45 degrees of `up`.
func is_supported(up: Vector2) -> bool:
	return contacts > 0 and contact_sum.normalized().dot(up) >= 0.71


func was_knocked(up: Vector2) -> bool:
	return contact_sum.length() > 3.0 and contact_sum.normalized().dot(up) < 0.71


## The eating state keeps its phase from one meal to the next; a new body starts afresh. OBJECTS_SPEC 10.4.
var eating := false
var eaten_planted := false

func end_mode() -> void:
	mode = Mode.NONE
	gazing = false
	stays = false
	still_ticks = 0
	planted.clear()


func is_grounded(up := Vector2.UP) -> bool:
	return contacts > 0 and contact_sum.normalized().dot(up) * ReferenceSim.JUMP_LIMIT > 0.001


## One step of free motion: everything before contacts.
func advance(gravity: Vector2) -> void:
	gravity *= gravity_scale * water_factor
	var keep := ReferenceSim.KEEP if loses_speed else 1.0
	if water:
		gravity = water.stage.sim.up() * 0.0196 * float(water.props.buoyance) * water_factor
		keep = water.props.resistance
	for i in pos.size():
		var v := pos[i] - prev[i]
		prev[i] = pos[i]
		pos[i] += v * keep + gravity
	springs()


func springs() -> void:
	var p := pos
	var gain := STIFFNESS / p.size()
	# The assist may not push the shortest spring past the cap.
	var m := maxf(1.0, minf(assist, 0.75 * min_rest / gain))
	for k in pair_i.size():
		var i := pair_i[k]
		var j := pair_j[k]
		var d := p[i] - p[j]
		var length := d.length()
		if length < 0.000001:
			continue
		var rest := pair_rest[k]
		var delta := d * (minf(0.75, m * gain / rest) * 0.5 * (rest / length - 1.0))
		p[i] += delta
		p[j] -= delta
	pos = p


## Adds `by` to every point: an instant step that is also a gain in speed.
func shove(by: Vector2) -> void:
	for i in pos.size():
		pos[i] += by


## Measured: this moves the previous positions, so the step already taken is not shortened.
func limit_speed(most: float) -> void:
	for i in pos.size():
		prev[i] = pos[i] - (pos[i] - prev[i]).limit_length(most)


func clear_contacts() -> void:
	contacts = 0
	touches = 0
	gripped = false
	contact_sum = Vector2.ZERO
	pushes.fill(Vector2.ZERO)
	bounce_count = 0
	bounce_pull = Vector2.ZERO
	bounce_along = Vector2.ZERO
	bounce_by = null


func shift(i: int, by: Vector2) -> void:
	pos[i] += by
	prev[i] += by


## Section 1.4: shape limits that add no velocity.
func limit_shape() -> void:
	var n := pos.size()
	var c := Vector2.ZERO
	for q in pos:
		c += q
	c /= n
	for i in n:
		var j := (i + 1) % n
		var e := pos[j] - pos[i]
		var t := clampf((c - pos[i]).dot(e) / maxf(e.length_squared(), 0.000001), 0.0, 1.0)
		var off := pos[i] + e * t - c
		# Measured: an edge with the centre beside it, but on its outer side, is left alone.
		if t > 0.0 and t < 1.0 and e.cross(off) > 0.0:
			continue
		var h := off.length()
		if h > 0.0 and h < 0.6 * rest_radius:
			var push := off * (0.6 * rest_radius / h - 1.0)
			shift(i, push * (1.0 - t))
			shift(j, push * t)
	for i in n:
		var out := pos[i] - core
		if out.length() > stretch * rest_radius:
			shift(i, out.normalized() * stretch * rest_radius - out)


## Puts pairs of points back that ended up in the wrong order across the body. PHYSICS_SPEC 1.4.1.
func unfold() -> void:
	var n := pos.size()
	var axis := pos[n >> 1] - pos[0]
	for i in range(1, n >> 1):
		var j := n - i
		if axis.cross(pos[i] - pos[j]) <= 0.0:
			continue
		var p := pos[i]
		pos[i] = pos[j]
		pos[j] = p
		p = prev[i]
		prev[i] = prev[j]
		prev[j] = p
		p = pushes[i]
		pushes[i] = pushes[j]
		pushes[j] = p
		var held = sticks.get(i)
		sticks.erase(i)
		if sticks.has(j):
			sticks[i] = sticks[j]
			sticks.erase(j)
		if held != null:
			sticks[j] = held


## Starts a face clip. After `ticks` (0: never) another one follows.
## A clip started in a step is drawn from the next one on: this step still shows the old clip at its tick.
var drawn_clip := ""
var drawn_tick := 0.0

func play(name_: String, ticks := 0, after := "stay") -> void:
	if drawn_clip == "":
		drawn_clip = clip
		drawn_tick = clip_tick
	clip = name_
	clip_tick = 0.0
	clip_rate = [0.5, 1.0].pick_random() if name_ == "kyoro" else 1.0
	clip_left = ticks
	clip_next = after


func tick_clip() -> void:
	clip_tick += clip_rate
	if clip_left > 0:
		clip_left -= 1
		if clip_left == 0:
			play(clip_next)


## The amounts the present clip tick has already moved the points by, without moving them (for set-ups).
func lean_in_place() -> void:
	var by := FaceMotion.at(clip, int(clip_tick))
	if mirrored:
		by.x = -by.x
	by = by.rotated((pos[0] - core).angle() + PI / 2.0)
	var n := pos.size()
	for i in n:
		leaned[i] = by * maxf(0.0, 1.0 - 3.2 * mini(i, n - i) / n)


## The clip's movement, applied to the points around the top. It adds no speed. PHYSICS_SPEC 1.10.
func lean() -> void:
	var shown := drawn_clip if drawn_clip != "" else clip
	var tick := drawn_tick if drawn_clip != "" else clip_tick
	drawn_clip = ""
	if tick <= 0.0:
		return
	var by := FaceMotion.at(shown, int(tick))
	if by == Vector2.ZERO:
		leaned.fill(Vector2.ZERO)
		return
	if mirrored:
		by.x = -by.x
	by = by.rotated((pos[0] - core).angle() + PI / 2.0)
	var n := pos.size()
	for i in n:
		var weight := 1.0 - 3.2 * mini(i, n - i) / n
		if weight > 0.0:
			var move := by * weight - leaned[i]
			pos[i] += move
			prev[i] += move
			leaned[i] = by * weight
