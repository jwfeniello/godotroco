# Level object behaviour reference

Companion to PHYSICS_SPEC.md. Same labels, units and terms: lengths in u, *step* = one rendered frame, *tick* = one display refresh, y up, x right, angles counter-clockwise in radians unless stated. Facts only; no code from the original program.

**Labels**: CONFIRMED (T) traced in the program's logic, (D) read from shipped data, (T+D) both. LIKELY = one link not traced. UNKNOWN = not established, do not guess.

**Counts** ("used by x of 85") refer to the 85 level blocks that contain a `start` node. About 20 of those are near-copies of one room layout, so a count of 17 to 23 often means one special room.

Contents: 1 object tree, events and keyframes; 2 survey; 3 movers; then one section per object group.

---

## 1. Shared machinery

### 1.1 Node record
CONFIRMED (T+D). 52 bytes, little-endian. Pointers are encoded as in PHYSICS_SPEC 6.1.

| Offset | Content |
|---|---|
| +0 | pointer to the **type name** ("moving", "hana", ...). This selects the behaviour. |
| +4 | pointer to the instance path, e.g. `|grp_a|move_1`. Unique per node; useful for debugging. |
| +24 | property count |
| +28 | pointer to properties (16 bytes each, PHYSICS_SPEC 6.6) |
| +40 / +44 | child count / pointer to child pointer array |
| +48 | pointer to the animation record, or 0 (section 1.4) |

- Properties of one type always appear in the same order, and every property is present on every node (no hidden defaults). CONFIRMED (T+D)
- Type names match exactly, except the prefixes `mi_`, `toge`, `kinomi_`, `hakarisw_`, `locodata_` and `var`, which match anything starting with them. CONFIRMED (T)
- A type name the game does not know is skipped, but its children are still built, as if they had no parent (they lose the skipped node's and its ancestors' transform). CONFIRMED (T)
- Objects are updated once per step, **but only while near the screen (section 1.7)**. Solid objects take their new pose before blobs are tested against them in the same step: LIKELY. Order among objects: UNKNOWN.

### 1.2 Property types
CONFIRMED (T+D) unless noted.

| Type | Value |
|---|---|
| 1, 7 | 32-bit integer (1 is used as a yes/no) |
| 9 | float |
| 16 | three floats (x, y, z). z is drawing depth only. |
| 45 | float, radians |
| 32 | box: six floats x0, y0, z0, x1, y1, z1 (two corners, local space) |
| 36 | rotated rectangle (section 1.6) |
| 23 | **input event**: one integer, an index into the event table (section 1.3) |
| 24 | **output event**: a list of integers ended by a negative number, each an index into the event table. A null pointer or an immediate negative number means "not connected". |
| 26 | collision mesh record (PHYSICS_SPEC 6.3) |
| 28, 43 | drawing mesh, material: not needed for behaviour |
| 14, 18 | sound name / sound data reference |
| 20 | reference to another node tree used as a template |
| 37, 38 | lists of named extra inputs / outputs |
| 15 | path (poly-line), section 1.6 |
| 46 | variable name |

### 1.3 Events
CONFIRMED (T+D).
- The scene record (PHYSICS_SPEC 6.2, root +8) has at +48 a pointer to the **event table**: +0 number of slots, +4 pointer to slots of 20 bytes.

| Slot offset | Content |
|---|---|
| +0 | pointer to the input name, e.g. "in_start" |
| +4 | pointer to a path string for the receiving node |
| +10 | signed 16-bit **initial state** (0 or 1) |
| +16 | pointer to the receiving node |

- At load every slot's state is set to its initial state. So `in_start` with initial state 1 means "starts by itself".
- Firing an output sets the state of every listed slot to 1. The receiving object looks at its own slots when it next updates, acts, and (nearly always) sets the state back to 0. An event therefore stays pending until consumed; firing it several times before it is read counts once.
- There are no parameters and no queue. A link is simply "output X of object A sets input Y of object B".
- Collision groups have an output list too: the pointer at group offset +28 (PHYSICS_SPEC 6.3) is a list in the same format. It fires once for every contacting blob point per step, on fixed terrain and on object meshes. Common targets are `transition.in_trigger`, `switch.in_signal`, `forcefilter.in_signal` and sounds.

### 1.4 Keyframe format
CONFIRMED (T+D); all 10,982 tracks in the 171 level blocks fit this layout with no exceptions. The same records drive drawing animation, so this covers scenery too.

Animation record (node +48): float at +4 is a frame offset added to the time (0 in every case), +16 points to the **track list**: an integer count, then count pairs of (property index, pointer to track). The property index counts the node's properties from 0. A null track pointer means "not animated".

Track record:

| Offset | Content |
|---|---|
| +4 | float: first frame, F0 |
| +8 | float: last frame, F1 |
| +12 | float: length = F1 - F0 |
| +16 | float: frames per sample (1.0 in every track) |
| +20 | flags |
| +24 | number of samples (= length + 1) |
| +28 | pointer to samples |
| +32 on | decoding constants |

- Animation runs at **30 frames per second**, whatever the display does. Frame position: f = 30 T - F0, with T in seconds.
- Samples are unsigned 16-bit integers q, decoded as min + range x q / 65535:
  - float and angle properties: one value per sample, min at +32, range at +36;
  - three-float properties: three values per sample (x, y, z interleaved), mins at +32, +36, +40, ranges at +44, +48, +52;
  - integer/flag properties (type 1): one **bit** per sample, most significant bit first within each 32-bit word.
- Between samples, values are interpolated linearly. Angles take the shorter way round. Flags do not interpolate.

Flags (hex):

| Bit | Meaning |
|---|---|
| 1 | repeat after the end (otherwise hold the last sample) |
| 2 | with 1: each repeat adds the difference between last and first sample (never used in the data) |
| 4 | with 1: play back and forth |
| 10, 20, 40 | the same three choices for times before F0 (otherwise hold the first sample) |
| 100 | interpolate between samples (set in every track) |

- Values in use: 100 (play once), 101 and 111 (loop), 155 (back and forth, 17 tracks).
- An animated property replaces the stored value completely: at time T the track value **is** the pos, rotZ or scale.

### 1.5 Transforms
CONFIRMED (T)
- Local matrix: scale, then rotate by rotZ, then translate by pos. World = parent's world applied to local. Children of a mover follow it fully, including its scale.

### 1.6 Rectangles and paths
See the objects that use them (toppu for rotated rectangles, kaze and kawa for paths).

### 1.7 Objects only run near the screen
CONFIRMED (T+D). **This affects the timing of everything that moves by itself.**
- Each step the game takes the four corners of the screen (480 x 272) in world coordinates and forms the upright rectangle around them (so it is larger while the camera is rolled). **An object is stepped only if its own box overlaps that rectangle.** Otherwise it is frozen: its clock, springs, waves and animation stand still and go on later from the same point.
- The object's box is its property `bounding_box` (for area_trigger and poly_trigger `shori_box`), put into the world with the pose at load and enclosed by an upright rectangle. It is worked out once, not moved along. A box of (0, 0, 0, 0) counts as a single point.
- A parent's box is enlarged by the boxes of all its descendants, so a parent runs whenever one of its children is on screen. The reverse does not hold.
- In the data the box usually covers the whole path: true for 1,361 of 1,433 self-animated `moving` nodes and 834 of 860 `movenull` nodes.
- This holds for movers, all elastic platforms, freely turning platforms, drum, kenban, bumper, weighing platforms, rope, water, uneune, triggers, gravity areas, plants and pickups (which then also do not follow a moving parent), and bottyoro.
- It does **not** hold for blobs, for the thinking and flying of mojya and the other characters, for shots in the air, or for events: an input event that reaches a frozen object is noted at once and takes effect when the object next runs.
- Contacts and forces are worked out from the blob's side with the object's last pose, so frozen solids stay solid. Exception: cball (6.5) is not solid while frozen, and its box moves with it.

## 2. Survey

Object types by how many of the 85 levels use them (nodes in brackets). Bold = affects play and covered here; section in the last column.

| Levels | Types | Section |
|---|---|---|
| 85 to 80 | **start**, **delay** (1,189), movingbg (7,732, picture), **moving** (1,469), **reference** (1,375), **switch** (581), **area_trigger** (1,193), **coin_one** (16,116), **poly_trigger** (522), **muimui** (230), kakushi (797), camera and sound nodes | 3, 8, 9, 10 |
| 79 to 70 | **mi_one_normal** (530), **mi_S_normal** (468), **coin_ten** (1,151), **kaze** (298), **loco_katasa** (242), **toge** (1,958), **transition** (377), **toppu** (453), **countdown** (139), **mi_one_kakushi** (149), stay_area (351) | 7 to 10, 12 |
| 69 to 50 | **rolling** (313), sigemi (110), **dummy** (344), **movenull** (724), **mi_one_futaba** (118), **kcoin_ten**, **softbody** (124), **mojya** (235), **switch1kai** (124), **forcefilter** (105), **sequencer** (101), **trampoline** (447), **vertrider** (143), **coin_simple** (5,143) | 3 to 5, 8, 10, 12, 13 |
| 49 to 30 | bottyoro (71), **hanage** (516), **goalevent, goalhole, petton_count, gameshowscore** (41 each, plus the goal templates), shukuhou (205), **kinomi_a, _b** (224), **kcoin_one** (327), **kawa** (128), **mi_S_kakushi** (81), **mi_S_futaba** (43), **split_immediate** (146), chuppa (38) | 4, 7, 9 to 11 |
| 29 to 14 | moon (27), **oneway** (28), **jumpbody** (210), **kenban** (445), **drum** (43), hakarisw_a (25), **hana** (161), **kinomi_c** (90), **seesaw** (83), **mi_five_futaba** (20), **water** (28), **bumper** (299) | 4, 6, 10, 13 |
| below 14 | **rollhana** (59), **rope** (29), **bane** (30), **petton_create** (12), **softstage** (176), uneune (36), cball (32), **moveplus** (7), **pitching_toppu** (15), counter (7), gravity_box (3), characters | 3 to 8, 13 |


## 3. Movers: moving, movingbg, movenull, moveplus

| Type | Used by | Nodes | Role |
|---|---|---|---|
| moving | 84 | 1,469 | animated solid mesh |
| movingbg | 85 | 7,732 | animated drawing only; ignore for play |
| movenull | 67 | 724 | animated empty parent; its children ride on it |
| moveplus | 3 | 7 | a `moving` with extra start/arrival outputs |

`reverse`, `animmoving`, `animmovenull` and `animmovingbg` are known to the program but unused in these levels. CONFIRMED (T+D)

### 3.1 Properties

| Property | Type | Values seen | Meaning |
|---|---|---|---|
| pos, rotZ, scale | | | placement, replaced by tracks when animated |
| visibility | flag | 1 | drawing only |
| velocity_rate | float | 0.9 (97%), 0 to 0.9 | surface-velocity factor, section 3.3 |
| in_start, in_backward, in_stop, in_reverse, in_restart | input | in_start is initially 1 on 893 of 1,469 | section 3.2 |
| delay | float, 1/30 s | 0 (96%), 0.5 to 45 | speed ramp time |
| startdelay | float, 1/30 s | 0 (98%), 0.5 to 80 | wait before the first movement |
| out_start, out_loop, out_finish | output | | section 3.2 |
| collision | mesh | | solid surface (one-sided, local coordinates) |
| in_collisionoff, in_collisionon | input | 0 | remove / restore the solid surface |
| collisionstartoff | flag | 0 everywhere | start without collision |
| in_stickyon, in_stickyoff | input | 0 | set / clear the sticky flag on all its segments |

### 3.2 Playback
CONFIRMED (T)
- State: time T (seconds, starts at 0), running (yes/no), direction (forward/backward), ramp timer r, start-delay timer.
- D = (F1 - F0) / 30 of the **first non-empty track** is the mover's duration. If there is no animation, D = 0.
- Each step, in this order: pose = tracks evaluated at T; then T advances; then input events are read. So inputs take effect on the following step.
- T changes by +/- dt, with dt = ticks / 60 s (backward is minus). It stands still while stopped or while the start-delay timer is above 0.
- The pose depends only on T. **Movers are kinematic: a blob never slows, pushes or loads them.**
- Movers also freeze while the game is in its paused/demo state.

Inputs:

| Input | Effect |
|---|---|
| in_start | run forward from the current T. If already running forward, nothing changes |
| in_backward | run backward from the current T |
| in_stop | stop at the current T |
| in_restart | T = 0, then run forward |
| in_reverse | flip direction, and run if stopped |

Ends of the range:
- Forward, T reaches D: if the first track has flag 1 (repeat), it keeps running and `out_finish` and `out_loop` fire each time T passes a multiple of D. Otherwise `out_finish` fires once and the mover stops. T is left slightly above D (the track holds its last sample), so a later in_backward starts from there.
- Backward, T reaches 0: the same, using flag 10 and the output `out_start` in place of `out_finish`.
- `out_loop` also fires once when the mover first begins to run (after the start delay), and `out_start` fires when a non-zero start delay ends.
- For back-and-forth tracks (flag 4), D is still one pass, so the outputs fire at both ends.

Speed ramp (only when `delay` > 0; d = delay / 30 s). CONFIRMED (T)
- Starting from rest: speed rises as sin((pi/2) x elapsed / d) over d seconds.
- Changing direction while running takes 2d: for the first d the old motion continues, with speed falling as 1 - sin((pi/2) x elapsed / d); then the new direction speeds up with the sine rule above.
- in_stop while running with d > 0: the mover drops to zero speed at once, then speeds up over d seconds by the same sine rule and halts. This looks like a slip in the original; only 36 movers have a non-zero `delay`.

### 3.3 Solid surface of a mover
CONFIRMED (T), unless noted.
- World vertices come from the current and the previous pose. The normal one-sided rule (PHYSICS_SPEC 5) is applied against the new position; if the surface moves toward the body, points and the centroid are also tested against the area swept between the two poses, so fast movers do not pass through.
- Correction: full projection onto the new line, like fixed terrain. It becomes velocity, so a rising platform throws a blob upward with its own speed.
- Friction uses the relative velocity v - v_s, where
  **v_s = velocity_rate x (displacement of segment start + displacement of segment end) / ticks**.
  The two displacements are **added, not averaged**. With the usual 0.9, v_s is 1.8 times the surface's real velocity. Together with air damping this keeps a blob riding along. Reproduce it as written.
- Friction then follows PHYSICS_SPEC 5.3 with the group's own coefficient or the stage default.
- A mover that did not move this step has v_s = 0.
- For elastic objects the displacement is measured differently: see 4.1.2.
- Mirrored scale (for example x = -1) reverses which side of the line is open, because the side is worked out from the transformed vertices. CONFIRMED (T) for the rule.

### 3.4 moveplus
CONFIRMED (T+D). Same as `moving`, plus six outputs that fire when:

| Output | Fires when |
|---|---|
| out_hajimari | it starts forward from rest at T <= 0 |
| out_modorihajimari | it starts backward from rest at T >= D |
| out_toutyaku | it arrives at D and stops |
| out_toutyakusiteiru | every step while it is at D and facing forward |
| out_hajimaritoutyaku | it arrives back at 0 and stops |
| out_hajimaritoutyakusiteiru | every step while it is at 0 and facing backward |

## 4. Elastic platforms

### 4.1 Common rules
CONFIRMED (T+D)
- These objects are small point-and-spring systems like the blob (PHYSICS_SPEC 1.3 and 1.5), placed in world coordinates at load:
  - Step: P_next = P + d_o (P - P_prev) + gravity (only where stated), then one pass over the springs in listed order, then pinned points are put back on their (possibly moving) home positions.
  - Spring between i and j with strength k (0 to 1) and rest length L: delta = D (k/2)(L/|D| - 1), added to i and subtracted from j, exactly as for the blob. Coincident points are skipped. k is forced into 0.00001 to 1.
- Their line segments collide with blobs like moving segments (section 3.3), with two differences. First, **points are tested only against the new line** (the static test of PHYSICS_SPEC 5.2), not against the strip the edge has swept; only the centre protection uses the strip. What follows from that for a fast surface is in 4.1.1. Second, the correction is **shared** between the two sides. For a blob of size n and a correction vector c on one of its points:
  - the blob point moves by (1 - s) c, where s is the object's share;
  - the segment's two ends are pushed by -s c, split by closeness: the end at distance a from the contact (the other end being at distance b) takes b / (a + b).
  - The full c still counts as ground contact (PHYSICS_SPEC 3.2), except on bouncy surfaces (4.2).
- The pushes from all contacts of one segment are summed. At the start of the object's next step, if the length of (push on end 1 + push on end 2) exceeds a cap, both are scaled down to it; then they are added to the points' current positions. Because only the current position moves, the push also becomes velocity.
- Friction: normal rule with the group's coefficient, or the stage default where the object has no mesh record.

| Object | Share s | Push cap (u per segment per step) | Surface-velocity factor (replaces velocity_rate in 3.3) | Solid from |
|---|---|---|---|---|
| hana, hanage | min(1, 0.2 sqrt(n)) | hana 1.0, hanage 1.5 | 0.5 | both sides |
| trampoline | min(1, force_rate x b) | 1.5 | 0.2 | open side only |
| oneway | min(1, force_rate x b) | 1.5 | surface velocity ignored | open side only |
| jumpbody | min(1, force_rate x b) | 1.5 | velocity_rate | open side, or both if coli_double |
| softbody, softstage | min(1, 0.2 sqrt(n)) | 1.5 | velocity_rate | open side, or both if coli_double |

  with b = 0.18 for n = 1 and 0.1 sqrt(n) for n >= 2.

### 4.1.1 A soft surface that advances by more than 1 u per step
CONFIRMED (T) for every single rule; the course is DERIVED from a rebuild with these rules and agrees with the recordings of the launcher in 5-8 (11.4). There is **no special launch rule, no timer and no blob state** behind it, and no jump.

**The rules that work together**
1. *Point test.* A point is tested along the line from C0 to the point, C0 = the stored centre of the step before. If C0 itself is already on the solid side of the edge's new line, **no point of the blob can hit that edge**.
2. *Centre protection, with the swept strip.* Let C be the new centre. It is protected when C0 was on the open side of the edge's old line (the stored open side, also for coli_double: 4.1.2), C is on the solid side of the new line, and C or C0 lies in the four-cornered area between the old and the new edge, or the line C0 to C crosses a diagonal of it. (If the old and the new edge cross each other, the two triangles are used instead.) Then C is put on the crossing of C0-C with the new edge or, **if they do not cross, on the middle of the new edge**. At the end of the pass 1 u along the open-side normal is added.
3. *Anti-stretch limit* (PHYSICS_SPEC 1.4): a point farther than 2.5 R(n) from C is pulled back to that distance, **current and previous position alike**.

**The course**
1. *Ordinary contact* at first, as in 4.1 and 4.2, as long as the stored centre stays on the open side.
2. The surface reaches the stored centre: the blob is squashed against it, or has just come off and is overtaken. From then on the protection holds C 1 u in front of the surface in every step. If the surface advances by **more than 1 u along its normal** in the next step, C0 is behind the new line again, so rule 1 switches off all point contacts, and rule 2 catches the centre anew.
3. In this condition nothing stops the ring. It falls on with gravity, and its stored speed grows as in free fall. The only thing that acts on it is rule 3: the points run into the circle of radius 2.5 R(n) around the centre that rides on the surface (12.94 u for n = 1). That is the correction you saw on both positions alike, and why no speed is absorbed. All points gather on the far side of that circle, so the blob becomes a flat arc, about 12 u **behind** the surface line. There can be steps without any correction, while the points are still on their way to the circle.
   - There are no contact records (K, B and Pull are 0), so a released jump does nothing.
4. *The throw* comes in the first step in which the surface advances by **1 u or less**. C0 is then on the open side again, every point crosses the line, and all are corrected at once by (1 - s) x their depth, in the current position only. So it becomes velocity:
   v_after = v - (1 - s)(2.5 R(n) - 1 + v + a), with v = the stored speed toward the surface, a = its advance in this step, s = the share of 4.1 (n = 1: 0.18 on bouncy surfaces).
   For n = 1, a = 1: -10.4 at v = 1, -10.3 at v = 2, -10.1 at v = 3 u/step. **That this is close to (22 + 10) / 3 = 10.67 is a coincidence**; jump_min and jump_max play no part.
5. After the throw the blob flies free.

**When it happens**
- Only while the surface moves toward the blob by more than 1 u per step at the point of contact (its own wobble included), and only if it gets hold of the centre. A blob on a resting or slow surface, or one that touches far off the centre and rolls off before, is not affected.
- Size (DERIVED): n = 1 in most central hits, n = 2 and 3 in about half of the runs (thrown at 9 to 15 u/step), n = 5 and 10 never: the anti-collapse limit keeps their centre at least 0.6 R(n) away from the edge.
- Ordinary movers (3.3) do not do it, because there the points are tested against the swept strip too.
- In the 40 stages the launcher of 5-8 is **the only jumpbody, trampoline or oneway on a mover**. Softbodies on movers follow the same rule (with s = 0.2 sqrt(n)); faster than 1 u per step at some time are only: the soft nyokki of 1-2 (up to 4.1), 2-1, 3-2, 5-1 and 5-2 (up to 3.3), and in 3-2 also soft_hasami (up to 1.3, ticks 6 to 17) and soft_punyu (up to 3.7, ticks 158 to 177).

**Holding L+R** has no contact rule of its own, on bouncy surfaces or elsewhere. The charge is read only at the release (PHYSICS_SPEC 3) and by the camera, which dips a little. A blob does not go flat by it.

For an engine: nothing has to be added for the launcher if the three rules are built as written, the point test of soft objects without the swept strip.

### 4.1.2 Old edge, new edge and two-sided edges of elastic objects
CONFIRMED (T), unless marked.

**Three positions of an edge in one step**
1. *Old edge* E_old = where the object's last step left the points, **before** the blobs' pushes are added.
2. E_push = E_old + the pushes collected in the last collision stage (after the cap of 4.1).
3. *New edge* E_new = after integration, springs and pinning.

- The **centre protection** uses E_old and E_new, so its strip contains the push.
- The **surface speed in the friction rule** uses E_new - E_push: displacement of the start plus displacement of the end, times the factor. **The push is left out** (confirms your measurement on object 260).
- trampoline and oneway make two passes per step. For the trampoline's surface speed only the movement of the second pass counts; the oneway ignores it anyway. E_old is still the position before the push.
- If neither end of an edge of a softbody, softstage or jumpbody moves between E_push and E_new, its displacement is not set to 0: the last value stays.

**Point test with coli_double** (softbody, softstage, jumpbody)
- **No side is chosen.** The stored open side is simply not asked for. A point P is hit when its box with C0 overlaps the edge's box, C0 and P lie on opposite sides of the line of E_new (or one lies on it), and both ends of the edge lie strictly on opposite sides of the line C0-P.
- So C0 alone decides from which side the edge holds: each hit point is projected onto the line of E_new, back to the side of C0. The test is made anew for every point, but with the same C0, so all points of one edge go to the same side. C0 is not changed by the protection of the same step.

**Centre protection with coli_double**
- **It stays one-sided.** It uses the stored orientation only, once, exactly as for a one-sided edge (4.1.1, rule 2): C0 on the open side of E_old, C on the solid side of E_new. The other orientation is never tried. **A centre that comes from the solid side is not held at all.** C stays where it is, also beyond the edge, and is the C0 of the next step.
- The 1 u is always added along the **stored** open-side normal.
- *Several edges:* they are handled one after the other, and each sees the C set by the one before. Each success overwrites the remembered normal, so the **last** one counts. The 1 u is added **once**, at the end of the pass, and the normal is then cleared. A later pass (fixed terrain) works with the shifted C and can add its own 1 u.

**Flowers are different** (hana and the weak strip of gamumut; LIKELY also hanage): their protection is truly two-sided. The side is that of C0 relative to E_old. C is protected if it lies on the other side of E_new, and the 1 u goes toward the side of C0.

**Which edges are looked at**
1. The blob's search box (PHYSICS_SPEC 5.2.1: ring points now, ring points at the start of the step, C0; it grows when a point or C is moved) must overlap the edge's box. That box covers E_old and E_new.
2. For the protection, the box around C0 and C must also overlap the edge's box.
3. For a point, the box around C0 and the point must also overlap it.
For each edge the protection comes first, then the points 0 to N - 1.

**Your case in 2-7** (object 260). LIKELY course; it needs that the blob meets an edge whose stored open side is up, that is, the upper skin of the body from inside:
1. Step 149: C0 is below, so six points are pushed down. The centre crosses upward and is **not** held back, since it comes from the solid side.
2. Step 150: the pushes lift the edge past that centre. C0 is now below E_new, so no point is hit. But C0 was above E_old, and C is below E_new: now the protection acts, and puts C on the edge plus 1 u **upward**.
3. Step 151: C0 is above the edge, the points are below, so all that cross are pushed up.
- Your game differs at step 149, where it holds the centre from below. This is not visible in the points before 151.
- *Check:* at the end of step 150 the original's stored centre should be 1 u above the edge. The outline of 260 is closed with its open side outward. If the edge was one of the **lower** skin, its open side is down, the protection at 149 is right, and this explanation does not hold.

### 4.2 Bouncy launch (trampoline, oneway, jumpbody)
CONFIRMED (T+D). **These surfaces do not throw a blob by themselves beyond their springs. The launch happens only on the step when a jump is released.**
- Each contact with a bouncy surface adds, for both ends e of the segment, to a pull vector: Pull -= w (P_e + pending push on e - home_e), with w = 0.15 x jump_rate / n^(1/4). home_e is the end's rest position. It also adds one to a bouncy-contact count B and (home_2 - home_1) to a direction sum H. Pull, B and H are cleared each step with the other contact records.
- On the jump-release step, if B is greater than the number of ordinary ground contacts, and Pull points to the open side (cross product H x Pull > 0), the normal jump is replaced by:
  dv = Pull x 2.73 x m / B, with its length then limited to the range v_min to v_max.
  m is the product of the two jump multipliers (1.0, or 0.3 in water; PHYSICS_SPEC 3.3).
- dv is added to the current position of every point, like a normal jump. **The charge q has no effect here**, and the direction is along the pull (roughly the surface normal), not world up.
- If B is larger but Pull points the wrong way, there is no jump at all.
- Limits: sort jump_min and jump_max so that a <= b, then **v_min = (a + 10) / 3 and v_max = (b + 10) / 3** u/step.

| Stored value | 10 | 13 | 20 | 21 | 25 | 31 | 40 | 41 |
|---|---|---|---|---|---|---|---|---|
| Launch speed (u/step) | 6.67 | 7.67 | 10.0 | 10.33 | 11.67 | 13.67 | 16.67 | 17.0 |
| Free rise of a point launched straight up (u, DERIVED) | 113 | 139 | 204 | 214 | 253 | 314 | 410 | 421 |

- The same calculation gives 60 u for a full normal jump, against 58 for the whole body in PHYSICS_SPEC 3.3, so expect real rises a few percent lower.
- In nearly every placement both values are equal, so the launch speed is simply fixed, whatever the blob's size.

### 4.3 trampoline (54 of 85 levels, 447 nodes) and oneway (27, 28 nodes)
CONFIRMED (T+D)
- No mesh in the file. Shape: 17 points at local x = -40, -35, ... 40, y = 0, transformed by pos, rotZ and scale (scale x 0.894 to 3.0). 16 segments run from low x to high x, so the open side is local +y.
- d_o = 0.975, no gravity. **Two** integrate-and-spring passes per step.
- Springs, in order i = 0 to 16: first (i, j) for all j > i with k = min(0.5, 0.5 x strength / |x_i - x_j|) using the unscaled local spacing; then point i to its own home point with rest length 0 and k = (0.5 + 0.5 cos(2 pi i / 16))^16, limited to 0.001 to 1. So the ends are fixed firmly and the middle hardly at all. Rest lengths use the transformed (world) spacing.
- Home points are fixed, and follow the parent if there is one (20 trampolines ride on movers).
- *Rechecked against the code* (CONFIRMED (T)): 17 surface points 0 to 16 and 17 home points 17 to 33, all starting at the same transformed places. Spring order, both k formulas, the limit 0.00001 to 1, rest lengths from the world positions (so 0 for the home springs), d_o = 0.975, the share and the push cap of 4.1, and the jump limits all agree with this section.
- **One thing was missing: where the home points are pinned.** Let A be the buffer that holds the current positions at the start of the step and B the other one.
  - *Pass 1:* B becomes current, B = A + d_o (A - B), springs on B. Then the home points are written into **A**, which is now the *previous* buffer. So the home points in B are **not** on their places during pass 1's springs: they keep their integrated position.
  - *Pass 2:* A becomes current again, A = B + d_o (B - A); for the home points that is B_home + d_o (B_home - home). Springs on A, then the home points are written into A, the current buffer.
  - So the home points end each step on their places, but during the step they wobble around them. Each surface spring sees that in its pass-1 and pass-2 spring passes. After a hard push the surface differs by 0.02 to 0.06 u within 3 to 6 steps from a model that pins after every pass (DERIVED, my simulation). That is LIKELY your 0.03 u in 2-5. Build it in exactly this order.
- The pushes of 4.1 are added to the current positions (A) before pass 1.
- Trampolines made with a certain constructor setting take their home points from local (x, 0.1) instead of (x, 0), so 0.1 u x scale above the surface, and the surface settles there. I could not settle when that setting is used; LIKELY only for trampolines with a parent. All five in 2-5 hang on the stage root, so it does not concern them.
- jump_rate: 1.0 (trampoline), 0.5 (oneway). strength and force_rate: 1.0. jump_min / jump_max: 13 to 41, mostly 21 or 31 (trampoline); 10 / 40 (oneway).
- A oneway lets a blob pass freely from below and holds it from above. That follows from the ordinary one-sided rule; nothing blocks upward motion.

### 4.4 hana (22 levels, 161 nodes)
CONFIRMED (T+D). A flexible flower on a stem.
- 16 points in local coordinates: seven across the top, 0 to 6 at (-30, 100), (-20, 100) ... (30, 100); stem 7 to 11 at (0, 80), (0, 60), (0, 40), (0, 20), (0, 0); base corners 12 to 15 at (30, 20), (30, 0), (-30, 0), (-30, 20). Transformed by pos, rotZ and scale (0.58 to 1.4).
- Points 11 to 15 are pinned. Solid surface: the six segments along the top, 0-1 to 5-6. The stem is not solid.
- Springs between all pairs i < j: k = min(1, 3.8 x strength / L) with L measured in the unscaled shape above; rest lengths in world units. strength is always 1.0.
- d_o = 0.999. Normal (tilting) gravity acts on points 0 to 10. One pass per step.

### 4.5 hanage (47 levels, 516 nodes)
CONFIRMED (T+D). A flexible blade of grass; blobs push through it.
- A straight rod along local +x with length equal to scale x (3.3 to 107 u). Points 0 to 5 at fractions 1.0, 0.9167, 0.8, 0.65, 0.4667, 0.25; 6 is the root at 0. Helpers: 7 at (0, +1), 8 at (0, -1) in local units (scale y = 1), 9 at fraction 1.0667. Points 6 to 9 are pinned.
- Before the springs are made, point 0 is moved to 2.1 u beyond point 1.
- Solid: segments 0-1 to 5-6, from both sides.
- Springs for all pairs i < j, with L10 = distance in the unit shape x 10: k = min(1, 0.5 x strength / L10), but for j = 9: k = 0.03 x L10 / 10.667. strength is 0.1 to 0.5.
- d_o = 0.999, normal gravity on points 0 to 5.

### 4.6 softbody (58 levels, 124), softstage (6, 176), jumpbody (26, 210)
CONFIRMED (T+D). Jelly shapes built from a mesh.
- Property "collisionmesh" (type 48) points to a record: +14 drawing vertex count (16-bit), +16 drawing vertices, **+20 pointer to a collision mesh record** (PHYSICS_SPEC 6.3), **+28 pointer to extra springs** (+0 count, +4 pointer to 8-byte entries: two signed 16-bit vertex indices, then a float strength). All 510 records in the data fit.
- Every mesh vertex is a moving point with its own pinned home at the vertex's transformed position. No gravity. One pass per step.
- d_o = the `resistance` property, limited to 0 to 1 (a value of 5.0 means 1, 0.0 means no velocity is kept).
- Springs in order:
  1. each point to its home: rest length 0, k = recover_spring;
  2. each mesh segment: rest length = its length, k = min(1, edge_spring / length);
  3. the extra springs: rest length = starting distance, k = stored value (0 to 1; many are 0 and do nothing).
- joint_range is 0 everywhere and I found no use of it.
- softstage behaves like softbody. It only simulates parts near blobs, in cells of 120 x 68 u; this affects cost, not the rules.

| Property | softbody | softstage | jumpbody |
|---|---|---|---|
| recover_spring | 0 to 0.5 | 0.04 to 0.15 | 0.02 to 0.07 |
| edge_spring | 10 to 500 | 10 or 300 | 10 |
| resistance | 0 to 5 | 0.975 | 0.5 or 0.975 |
| velocity_rate | 0.9 to 0.95 | 0.9 | 0.9 |
| coli_double | 28% set | 4% set | 94% set |

- jumpbody adds the bouncy launch of 4.2: jump_rate 1.0, force_rate 1.0, jump_min / jump_max 19 to 25 (nearly always 20). Segments in a group whose value at group offset +16 is non-zero are ordinary solid surface instead (full correction, no bounce). In softbody and softstage that value has no effect that I found.
- jump_type (1 everywhere) only selects the sound.

### 4.7 seesaw (20 levels, 83 nodes)
CONFIRMED (T+D). A stiff plank on a narrow spring pivot.
- Six local points: plank corners 0 (50, 2), 1 (-50, 2), 2 (50, -2), 3 (-50, -2); pivots 4 (3.2, 0) and 5 (-3.2, 0). Transformed by pos, rotZ (always 0) and scale (0.809 or 1.0). The pivots are pinned.
- 14 springs, all k = 1, rest lengths from the world positions, in this order: 0-1, 0-2, 0-3, 1-2, 1-3, 2-3, 4-0, 4-1, 4-2, 4-3, 5-0, 5-1, 5-2, 5-3. One pass per step, d_o = 0.97, no gravity. The two pivots being 6.4 u apart (before scale) is what pulls the plank back to level.
- Solid: only the top edge, from point 1 to point 0, from both sides. Share s = min(1, 0.2 sqrt(n)), push cap **0.5** u per step. Surface velocity in the friction rule is 0. Default friction.
- The `object` property is only its picture.

---

## 5. rolling (69 levels, 313 nodes) and rollhana (9, 59): freely turning platforms
CONFIRMED (T+D)
- A solid mesh that can turn about its own `pos`. Nothing drives it except blobs touching it. Children (pictures, pickups, trigger areas, toge) turn with it.
- State: turn phi (added to rotZ, starts at 0) and spin w in rad/step. **Positive w turns clockwise** (phi falls).
- Sensitivity g = 0.002 / max(0.002, 1 + 0.1 x axis_resistance). Examples: -7 gives 0.0067; 0 gives 0.002; 10 gives 0.001; -9 gives 0.02; -10 and below give 1.0.

Torque: for every contacting blob point in a step, with contact point Q on the surface, r = Q - pivot, r_max = greatest distance of any mesh vertex from the local origin (unscaled), m = unit normal pointing **into** the solid, v_hat = direction of the point's velocity (P - P_prev, before correction, not relative to the surface), p_hat = (r_y, -r_x)/|r|:

  tau += g x (|r| / r_max) x (v_hat . m) x (p_hat . m)

Only the direction of the velocity counts, not speed and not blob size (bigger blobs simply have more contact points).

Each step:
1. If nothing touched it since the last step: w = 0.95 w. Otherwise rolling uses w = tau + 0.6 w, and rollhana uses w = 0.1 tau + 0.9 w; then w is limited to +/-0.0872665 rad (5 degrees) per step.
2. w is set to 0 if it is blocked: clockwise by stop_r, counter-clockwise by stop_l.
3. phi = phi - w, then limited: if limited_r is set, phi >= -limitangle_r; if limited_l is set, phi <= limitangle_l (stored in degrees).
4. If the pose changed this step and recover_rate > 0: w = w + 0.02 x phi x recover_rate. This spring acts on the *next* step and pulls phi back to 0. Values of 0 or below mean no return.
5. tau = 0.

- If stop_r or stop_l is set, recover_rate is ignored and that side's limit is off.
- Surface velocity for blobs: section 3.3, with the object's velocity_rate.
- Contacts are ordinary full corrections; the platform's reaction is only the torque above.

| Property | rolling | rollhana |
|---|---|---|
| velocity_rate | 0.9 (93%), 0.3 to 1.0 | 0.9 |
| recover_rate | -0.5 to 1.0, mostly 0.3, 0.1, 0.5, 0 | 0 |
| axis_resistance | -50 to 10 | -3000 to -7 |
| stop_r / stop_l | 7 / 4 nodes | never |
| limited_r / limited_l | 99 / 98 nodes | 1 / 1 |
| limitangle_r / _l | degrees, 0 to 135 | 180 / 0 on the one limited node |

## 6. Other solid platforms

### 6.1 Shared "floating" contact rule (kenban, drum)
CONFIRMED (T)
- For a blob of size n: s = min(1, 0.15 n^(1/4)). A blob point moves by 0.97 (1 - s) c for correction c, and the full c counts as ground contact. The object receives a push of -s m c, summed over all contacts (m below).

### 6.2 kenban (26 levels, 445 nodes): piano keys
CONFIRMED (T+D)
- A mesh that slides along its own local y axis: offset y (u, starts at 0) moves it by y (-sin rotZ, cos rotZ) from pos. y is never above 0.
- m = 0.8. The summed push is limited to length 3.0 u per step, then converted to the key's local axes **including scale** (so with scale y = 0.5 the effect is doubled); its y component is added to y.
- Step: add push; if y > 0, y = 0; then y_next = y + 0.9 (y - y_prev); then a spring back toward 0 with k = 0.03: y_next moves by 0.015 x (its distance from 0) toward 0.
- velocity_rate 0.9.
- depth (0.001 to 10) does not limit travel. When y falls below -depth, the sound plays and out_push fires once; it re-arms, firing out_release, when y rises above -depth / 4. Both outputs are unconnected in every level.

### 6.3 drum (25 levels, 43 nodes)
CONFIRMED (T+D)
- A mesh held at its position by a spring, free to shift in x and y without turning. Offset X starts at 0.
- m = 0.15. Summed push limited to 2.0 u per step, added to X in world axes.
- Step: X_next = X + 0.975 (X - X_prev), then one spring pass with k = 0.1 to a fixed point 0.1 u above home with rest length 0.1. In practice: each step X closes about 5% of its distance to home, with light damping.
- velocity_rate is **10.0** on every drum, so in the friction rule the surface seems to move 20 times faster than it does. This is what makes blobs jitter and slide on it.

### 6.4 bumper (14 levels, 299 nodes)
CONFIRMED (T+D)
- Solid mesh. When a blob point touches it and the bumper's timer is 10 or less, the blob is thrown on its next step: every point's current position gains 7.5 x strength u (so also that much velocity in u/step), directed from the bumper's `pos` to the blob's centroid. Existing velocity is kept. The contact also corrects the point fully, but does not count as ground.
- strength 0.3 to 1.6 (71% are 0.3, giving 2.25 u/step).
- On being hit the timer is set to 15 ticks and counts down. While it is above 10 the bumper acts as plain ground.
- Timeline, with s = the step in whose collision handling a blob point touches it (timer 10 or less):

| Step | Timer | Size of the solid outline (x normal) | With max_scale 0.3 |
|---|---|---|---|
| s | 0 to 10 | as it was (1 when at rest) | |
| **s + 1** | 15 | **1.3** | 1.3 |
| s + 1 + k, k = 1 to 14 | 15 - k | m + (1 - m) (1 - cos(pi k / 15)) / 2, m = max_scale | 0.308, 0.330, 0.367, 0.416, 0.475, 0.542, 0.613, 0.687, 0.758, 0.825, 0.884, 0.933, 0.970, 0.992 |
| s + 16 | 0 | 1 | 1 |

- **The enlarged outline meets the blob in step s + 1, the same step in which the blob is thrown**, not one step later: the bumper takes its new size before the blobs are moved, then the blob moves by its throw, and the collision handling of that same step already uses 1.3 (as a moving surface going from 1 to 1.3, factor 0.9). The timer is then 15, so this second contact is plain ground.
- The earliest contact that throws again is in the collision handling of step s + 6 (timer 10, size 0.475 for max_scale 0.3). It starts the sequence anew, with 1.3 in the next step.
- max_scale is 0.2 to 1.3, mostly 0.3.
- A blob is thrown at most once per step, by one bumper.

### 6.5 cball (6 levels, 32 nodes): loose elastic ball
CONFIRMED (T+D) unless marked. It is a second kind of body beside the blob: it goes through the same collision code, but with its own step and a few changed rules. Terms as in PHYSICS_SPEC (P, P_prev, C, d, n, p).

**Shape**
- `collisionmesh` (type 47) points to a record whose +20 points to an ordinary collision mesh record. Only its **first group** is used. Ring point 0 is mesh vertex 0; each next point is the end vertex of the segment that starts at the current one.
- N = number of segments in that group, at most 32, made even by dropping one. The ring runs clockwise, like a blob's.
- Points are placed once, through pos, rotZ and scale (and parents, none in the data). At load P_prev = P (at rest). After that the node's transform plays no part: the ball is free.
- Centroid C = plain average of the points. Radius R for the centre push = distance of point 0 from C at load.

| Level block | Balls | N | R (u) | spring_rate |
|---|---|---|---|---|
| 041385984 | 2 | 8 | 7.61 (scale 1.2), 11.41 (scale 1.8) | 10 |
| 058490880 | 4 | 8 | 11.21 | 10 |
| 060489728 | 5 | 8 | 6.13; centre at (-0.7, -4.2) from pos | 10 |
| 062488576 | 2 and 7 | 8 and 4 | 6.34 and 3.87 | 10 |
| 173703168 (4-1) | 5 large round | 16 | **34.85** | **20** |
| 173703168 (4-1) | 3, not round (points 25.6 to 32.0 from C) | 28 | 32.03 | 10 |
| 190742528 | 4 | 16 | 34.85 (2), 27.88 (scale 0.8), 18.12 (scale 0.52) | 10 |

| Property | Values | Use |
|---|---|---|
| spring_rate | 10 (27 nodes), 20 (5) | spring strength |
| impulse_rate | -3 (31), -2 (1) | bounce on contact |
| jump_rate | 0.3 (31), 0.2 (1) | jump strength |
| item_index | 0 | special minigame only |
| sound | name | played when a contact is strong |

**Step** (one per rendered frame)
1. If a bumper was touched in the last step: its throw (6.4), same as for a blob.
2. Jump, if a jump is released in this step: see below. Both 1 and 2 add to the **current** positions **before** the integration, so the first step moves the ball by 1.975 times the added amount. (A blob integrates first.)
3. P_next = P + 0.975 (P - P_prev) + g. g is the normal tilting gravity, 0.098 u/step^2, the same as for blobs whatever the ball's size. It is **this** step's vector; a blob uses the one from the step before.
4. One pass over the springs: all pairs i < j, ascending i, then j, as for the blob. Rest length L = distance at load. Strength **k = min(0.75, spring_rate / max(L, 0.1))**. For the large 4-1 ball that gives 0.75 for neighbours (L = 13.6) and 0.287 across the diameter, so it is much stiffer than a blob.
- **No anti-collapse, no anti-stretch, no fold repair, no rolling assist, no speed cap.** Damping is fixed at 0.975.

**Contact with terrain, movers and elastic surfaces**
- Same tests as a blob: ring points only, line **from the ball's previous centroid to the point's current position**, full projection onto the segment, swept test for moving segments, and the protection of the centroid (PHYSICS_SPEC 5.2, 5.4).
- Same friction: group value or stage default, limit 0.75, only the first N/2 contacts per step, surface velocity subtracted.
- **Different correction:** with c = the correction of a point, P gains c and **P_prev gains impulse_rate x c**. So the point's velocity gains (1 - impulse_rate) c = **4 c** (3 c for -2), not c. This is its bounce.
- Toward elastic surfaces it counts as a blob of **n = 1** (share 0.2 on hana and softbody, b = 0.18 on trampolines, and so on). The part of c that the surface leaves to it goes through the same rule.
- It does not stick to sticky surfaces.

**Contact with blobs and with other balls**
- The blob-against-blob rule of PHYSICS_SPEC 4.5, not a shared elastic surface. In order, with A = the ball (of two balls the one created later) and B = the other body:
  1. *Centre push:* with D = distance of the centroids, if D < R_A or D < R_B, each body moves away from the other by min(max(R_A, R_B) - D, 0.85) u. Current positions only.
  2. For each edge of B, each point of A: if the line from A's previous centroid to the point crosses the edge, at Q: friction, then correction by c = (Q - P) / 2.
  3. The same for each edge of A and each point of B.
- Friction here: P_prev moves along the edge by 0.6031 x (the point's **own** velocity along the edge). No limit, no N/2 rule, and the other body's motion is **not** subtracted.
- Correction: a blob's point gains c in P only. A ball's point gains c in P and impulse_rate x c in P_prev, as above.
- Between two blobs only an edge through which the line **enters** the other body counts. When a ball is involved, an edge through which it leaves counts as well.
- **No share or weight by size and no push cap.** Both sides get half the crossing distance, whatever n is. A big blob moves a ball more only because more of its points touch.
- **A ball is ground for a blob:** c (the halved value) is added to the blob's ground contact sum, so it can jump off a ball. It is not friction contact for the rolling assist.
- For the ball, a blob is **not** ground; another ball is.
- **Balls collide with each other**, once per pair and step.

**Jumping.** Every ball that had ground contact in the last step (terrain, movers, elastic surfaces, other balls) jumps together with the blobs:
- dv = up x min(J_a, jump_rate x p x J_a (n_hat . up)) x J_b. At full charge on flat ground: 1.333 u/step (0.889 for jump_rate 0.2).
- On a bouncy surface (4.2): dv = Pull x 2.73 x jump_rate / B, then limited to v_min to v_max as usual. Where both limits are equal it is thrown as fast as a blob.

**What has no effect on a ball:** toppu, kaze, kawa, water, gravity areas, stiffness areas, spikes, shots, pickups, plants, bushes, ropes, counting areas, goal. Sight lines and shots pass through it. It does not defeat bottyoro or mojya. Berries: not traced.

**Order within a step**
1. Input and tilt, then the objects on screen, balls among them (their order among each other follows the spatial grid; treat it as arbitrary).
2. Enemies and blobs: integrate, springs, jump, events.
3. Collision, for all bodies; balls stand before blobs in the list (LIKELY: they are created first):
   1. centroids, boxes, contact records cleared;
   2. body against body: ball pairs first, then for each blob its pairs;
   3. body by body: each against areas, water lines, movers and elastic surfaces, then fixed terrain.

**When it runs**
- Section 1.7 applies, but its box is the box around its **current** ring (positions before and after the step), not `bounding_box` (it has none).
- Off screen it is frozen **and not solid**: it takes part in no collision at all, with terrain, blobs or balls. When it comes back on screen it goes on with the velocity it had.
- **It is never removed, reset or lost.** There is no test for distance or for leaving the level: a ball that falls out of sight stops just outside the screen and goes on falling when the screen reaches it.

**Signals.** The node has no inputs and no outputs.
- Its contacts with terrain and movers fire the contact outputs of those surfaces (1.3), counted as touches by a stray.
- A `cball_detect_area` (9.3) reports it. Only that area's in_delete can destroy a ball, and in no level with balls is in_delete wired.
- The sound plays once when its ground contact sum exceeds 1.0 u, and again only after the sum has dropped to 1.0 or less.

**Check values** (DERIVED with my own simulation of these rules on flat ground, friction 0.6; not measured in the game), large 4-1 ball: dropped with its lowest point 100 u up, it touches after 54 steps, then rises again by only about 10 u and settles with C 33.8 u above the floor. It rolls at about 0.63 u/step at 15 degrees of tilt and 1.22 at 30.

## 7. Wind, streams and pipes

### 7.1 toppu (76 levels, 453 nodes): gust zone
CONFIRMED (T+D)
- Zone: `rotrect` is five floats: centre line from (x0, y0) to (x1, y1) in local coordinates, then half-width h. World zone = that line transformed by the node (and parent, live), half-width taken at load from the transformed shape.
- A blob is in the zone when its centroid projects onto the line between the two ends and lies within h + R(n) of it (only h if detect_center is set).
- Push direction: (-sin d, cos d) with d = `direction`. **This is a world angle**; it is not rotated by rotZ or by a moving parent. (In two special game modes it is rotated by the node instead. Which modes: UNKNOWN.)
- Each step in the zone, every point's current position gains F along that direction, in u (so F is an acceleration in u/step^2):

  F = strength x (1 - 0.75 (n - 1) / 19) x t / (60 x accel)

  with t = number of ticks the blob has been in any gust zone without a break. t is 0 on the first step. **There is no upper limit**: the push keeps growing until the blob leaves. So `accel` is the time in seconds to reach the nominal strength.
- If limit_speed > 0, each point's speed (after the push) is then limited: if |P - P_prev| is larger, **P_prev is moved** to lie limit_speed behind P on the same line. **P stays where it is**, so the step already taken and this step's push are kept in full; only the velocity carried on is limited.
- Bigger blobs are pushed less: at n = 20 the push is 25% of the n = 1 value.
- If split is set (1 node), being in the zone starts the blob's split wind-up.
- fountain changes effects and animation. It also counts as **wet** for a clinging kojya (15.3). CONFIRMED (T)
- in_on / in_off switch the zone; startoff starts it off (9%).
- If several zones overlap, each adds its own push, all using the same t.

| Property | Values |
|---|---|
| strength | 0.02 to 10; mostly 0.6, 0.2, 0.8, 0.3, 0.4 |
| accel | 0.002 to 3.0; mostly 0.1, 1.0, 0.3, 0.5 |
| limit_speed | 0 (96%), else 1 to 9 |

**pitching_toppu** (3 levels, 15 nodes): identical, but strength and accel are given separately for each blob size (strength01v to strength20v, accel01v to accel20v). The 1 - 0.75 (n - 1)/19 factor still applies on top. CONFIRMED (T+D)

### 7.2 kaze (78 levels, 298 nodes): wind that carries blobs along a path
CONFIRMED (T+D)
- `path` (type 15): the property's +8 field is the number of points, its value points to that many (x, y) float pairs. Transform by the node at load.
- Each pair of neighbouring points is a tube of radius `width`. A blob not already being carried enters when its centroid comes within width + R(n) of any tube (round ends). It starts at the tube it touched, not at the path's beginning.
- While carried, each step, toward the current tube's far end T with u = direction from centroid to T:
  1. any point whose speed exceeds 4.0 u/step is limited to 4.0 by moving P_prev (as in 7.1, P stays);
  2. every point's current position gains a u, with a = strength x (1 - 0.75 (n - 1)/19).
  Gravity, damping and all collisions continue as normal.
- When the centroid has passed T (u points against the tube's direction) it moves on to the next tube. After the last one the blob is released, and cannot enter that same wind again for 120 ticks.
- **If no_split is 0 (74%), entering starts the split**: the blob breaks into single units, and merging is off while carried.
- in_on / in_off switch it. Switching off releases everyone. startoff: 22%. `reverse` is 0 everywhere.
- strength 0.1 to 1.5 (86% are 0.6); width 0.1 to 30 (mostly 20).
- "Same wind" is recognised by the number at the end of the node's name, so two winds with equal numbers share the 120-tick lock.

### 7.3 kawa (36 levels, 128 nodes): stream or conveyor
CONFIRMED (T+D)
- Same path format. A blob is affected while its centroid is within width + R(n) of a path segment. Only the first matching segment each step counts.
- Every blob point on the **lower** side of that segment's line (below it when the segment is read from its left end to its right end; all points if it is vertical) gains 1.0 u along the segment's direction (first point to last), then its speed is limited to `speed` u/step by moving P_prev (as in 7.1). P keeps the whole 1.0 u, also when the point is already at the limit.
- The push does not renew the points' collision boxes, so a pushed point can miss a short segment in that step: PHYSICS_SPEC 5.2, "The stored point box". The same holds for toppu and pitching_toppu. CONFIRMED (T)
- The blob counts as resting on something, with world up as the contact direction, so it can jump.
- speed 0.1 to 6.0 (mostly 2.0 and 1.0); width 0 in 93%. `water` (16%) changes effects and counts as **wet** for a clinging kojya (15.3). CONFIRMED (T)

### 7.4 transition (77 levels, 377 nodes): on/off memory for contacts
Not a place. See section 8.2.

## 8. Templates and logic nodes

### 8.1 reference (83 levels, 1,375 nodes): template instances
CONFIRMED (T+D). **Needed: goals, button switches, spike traps and some jump pads exist only inside templates.**
- The value of `object` (type 20) points to a complete **scene record** of its own, laid out like the level's (PHYSICS_SPEC 6.2): +8 root node, +12 pointer to an animation list, +48 its own event table.
- Build the template's nodes as children of the reference node (its pos, rotZ, scale apply). Each instance gets a private copy of the event table with the initial states.
- Signals cross the border by name. The template has a `junction` node:
  - The reference's `in_signals` (type 37: value points to a pointer to a slot list) are slots named `ein_X`. When one fires, the template junction's `out_signals` entry named `eout_X` fires its slot list inside the template.
  - Inside, firing one of the junction's own `ein_Y` slots fires the reference's `out_signals` entry `eout_Y` in the outer table.
  - `out_signals` (type 38): value points to an array of pointers ended by 0; each points to a pair (pointer to the name, pointer to a slot list).
- Animation list (scene +12): +0 count, +4 pointer to pointers to records. Record: +4 first frame, +8 last frame, +12 rate (1.0), +16 number of track lists, +20 pointer to the track lists stored one after another. Nodes take one list each in depth-first order, parent before children. Duration = (last - first)/30 s; sample the tracks at T + first/30. CONFIRMED (T+D), checked on the fruit plants.

Templates that matter (names of their root node):

| Template | Uses | What it is |
|---|---|---|
| goalsmall, goal | 39 of 85 levels | the goal (section 11) |
| muimui_wavehand (and language variants) | 227 | detects a blob near a hidden Mui Mui: area trigger (box -19.3, -19.9 to 19.3, 23.9; kazu 1), once only; fires eout_start, which is wired to `muimui.in_finish` |
| switch (and variants) | 131 | push button: an animated `moving` with a collision mesh 12.2 x 11.4 u whose contact event fires `switch.in_signal`; that presses it (in_start), disarms it and fires eout_switch. `ein_fukkatsu` releases it and re-arms it 10/30 s later; `ein_off` removes its collision |
| togecchi (and variants) | 124 | pop-up spike: a `toge` on an animated `movenull`. ein_finish pops it up, ein_empty sends it back; when it hits a blob it reverses. It is normally wired to an `area_trigger` child |
| pancake_s / _m / _l | 45 | a `jumpbody` (for the small one: recover_spring 0.063, resistance 0.975, jump 20) |
| gameover | 83 | plays when all blobs are lost (section 11) |
| kakushi, startmuising, start001, start002 | | sound and intro only |

### 8.2 Logic nodes
CONFIRMED (T+D). All times are stored in 1/30 s. Logic stops while the game is paused.

| Node (nodes) | Behaviour |
|---|---|
| delay (1,189) | in_start: wait `delay`, then fire out_finish once. Ignored while already counting. A delay of 0 never fires (one node) |
| dummy (344) | in_signal fires out_signal at once |
| switch (581) | passes in_signal to out_signal only while enabled. in_on enables, in_off disables. Starts enabled unless startoff |
| switch1kai (124) | the same, but after passing one signal it is dead for good. ("1kai" = once) |
| sequencer (101) | each in_start fires the next of out_one, out_two ..., wrapping after `count` |
| countdown (139) | in_down adds 1 to a counter, in_up subtracts 1. When it equals `count`, fires out_finish and returns to 0 |
| counter (7) | fires out_tick every `delay` while started; in_stop pauses |
| forcefilter (105) | in_signal comes from a collision group's contact list. Passes it on only if the length of that contact's correction vector is above `force` (1.0 u; 2.0 on one). In effect: a hard enough hit |
| transition (377) | turns repeated contact signals into on/off. State becomes "on" when in_trigger arrives and "off" when none has arrived for more than 2 steps. A change is reported only after it has lasted `delay`: out_on or out_off fires once per change |
| varset_b, varclear_b, varset_i, vartracktrue_b, vartrue_b | named variables, see 16.6. Not needed to complete a stage |
| sousa | turns player control on (in_start) and off (in_stop); the first in_start of a stage starts the stage. Details in 16.6 |
| stageready, stageopen, waitbutton, muising | intro sequence only |

- Firing dummy, switch, sequencer, countdown and forcefilter takes effect immediately, inside the same step. delay, transition and counter act at their own update.

---

## 9. Trigger areas

### 9.1 area_trigger (82 levels, 1,193) and poly_trigger (81, 522)
CONFIRMED (T+D)
- Counts **units** (the sum of n, not bodies) over all blobs whose **centroid** is inside. Stray units do not count. locotype -1 (97%) counts every blob; 0 to 5 counts only bodies of that internal kind. What the kinds stand for: UNKNOWN.
- area_trigger: the area is `bounding_box` transformed to the world, then its axis-aligned enclosing box. poly_trigger: the point is taken into local space and must be inside `bounding_box` and inside the closed outline `polygon` (a collision-mesh record used as a shape only; **never solid**).
- needed = `kazu`, or the total number of units in the stage if `all` is set.

| Condition | Output | After |
|---|---|---|
| count > 0 and count >= needed | out_finish | delay_finish |
| 0 < count < needed | out_tarinai ("not enough") | delay_tarinai |
| count = 0 | out_empty | delay_empty |

- Each fires once when its condition has held for longer than its delay (1/30 s units), and re-arms when the condition stops. The area starts in the "empty" state, so out_empty does not fire at load.
- kazu 0 behaves as 1. Firing in_clear switches the trigger off for good.
- `shori_box` takes the place of bounding_box in the on-screen rule (1.7): the trigger only works while that box overlaps the screen area. It has no other effect.

### 9.2 split_immediate (33 levels, 146)
CONFIRMED (T+D)
- While on, every step: each body with n >= 2 that may split, is at least 17 ticks old and has its centroid in `bounding_box` (world axis-aligned) is split at once, without the wind-up. split_num = number of pieces, 0 = all the way to single units. Units are shared as evenly as possible (PHYSICS_SPEC 4.3).
- in_on / in_off switch it; on at start unless startoff.

### 9.3 Others
- **loco_katasa** (78 levels, 242): stiffness area, PHYSICS_SPEC 5.5 (use the two tests given there). `rotrect` is a centre line plus half-width h as in 7.1. Only the first matching area counts. Value = `katasa` (1 to 100; common 20, 30, 100, 12). in_on / in_off / startoff as above. CONFIRMED (T+D)
- **stay_area, mui_area**: see 16.1. **pick_area**: see 16.3.
- **cball_detect_area** (8 levels, 15): while on (default) and on screen, notes every body whose centroid is inside `detect_box` (moved with the node, then enclosed by an upright box), at most 64. The first time it sees a ball, out_detect_cball fires; the first time it sees a blob, out_detect_blob. Each body counts once until in_reset or in_delete. out_empty fires when the last body leaves the box. in_delete destroys all noted bodies and clears the list; in_on / in_off switch it. out_detect_cball is used by 8 areas in blocks 173703168 and 190742528 (opens doors and covers); in 5 stages one area belongs to an opening scene (16.6); the rest belongs to other modes. CONFIRMED (T+D)
- **group_range_change**: camera target and which blobs count as left behind, see 16.2.
- **cam_area_trigger, cam_poly_trigger, camera_offset, fixed_camera, anim_camera**: camera only. cam_area_trigger tests the centre of the camera view, not a blob, and its outputs out_camerain / out_cameraout mostly start and stop camera_offset. CONFIRMED (T+D)

---

## 10. Pickups

### 10.1 Touch rule
CONFIRMED (T). A pickup is a circle (centre X, radius r_p). A non-stray blob takes it when, for any ring point P, the distance from X to the straight line segment between the body's previous centroid and P is at most r_p. (So the whole body area counts, not only its outline.)

| Pickup | r_p (u) |
|---|---|
| fruit | 4.0 |
| coin_one, coin_simple, coin_fifty, kcoin_one | 9.85 |
| coin_ten, coin_item, event_item | 8.5 |

### 10.2 Fruit plants (mi_*)
CONFIRMED (T+D)

The name has two parts:
- **S, one, five** (miType 0, 1, 2) is the plant: small with 1 fruit, tall with 1 fruit, tall with 5 fruits. **Every fruit gives exactly 1 unit**, whatever the plant.
- **normal, futaba, kakushi** (currentState 2, 1, 0) is the starting state: fruit ready, sprout, invisible.

| Plant | Fruit positions in plant axes (u) | Growing time: sprout to ready | Nodes: normal / futaba / kakushi |
|---|---|---|---|
| S | (-0.2, 4.5) | 1.97 s; can be eaten from about 1.2 s | 468 / 43 / 81 |
| one | (0, 25.7) | 3.97 s; from about 3.1 s | 530 / 118 / 149 |
| five | (-11.4, 16.9), (-6.9, 35.7), (12.6, 11.0), (7.8, 26.2), (0.6, 41.9) | 6.3 s; from about 3.8 to 4.6 s, one after another | 9 / 20 / 1 |

States and changes:
- hidden -> sprout growing (2.0 s) -> sprout -> fruit growing (table) -> ready.
- `delay` (1/30 s, nearly always 0) is waited once, before the first growing animation; out_start fires then.
- If both in_futaba and in_mi have initial state 1 (most plants), the plant reacts to **nearness**: hidden becomes a sprout, and a sprout grows fruit, when any blob's centroid is within R(n) + 10 u in x and in y (a square test) of the point 10 local units above the plant's base.
- Otherwise it waits for events: in_futaba brings up the sprout only; in_mi brings up the sprout and then fruit. A sprout brought up by in_futaba alone then switches to the nearness rule.
- A plant that starts as "normal" has its fruit ready at load.
- A fruit can be eaten only once its world scale is above 1.0 (it grows to 1.2), so scaling a plant below about 0.83 in world terms makes it inedible.

Eating: the blob gains 1 pending unit per fruit at once; after 90 ticks it grows (PHYSICS_SPEC 4.6). **Units beyond a stage total of 20 are lost**, but the fruit still counts for the score. out_taken fires for each fruit, out_alltaken after the last. Plants never regrow.

### 10.3 Coins
CONFIRMED (T+D)

| Type | Levels / nodes | Worth |
|---|---|---|
| coin_one | 82 / 16,116 | 1 |
| coin_simple | 51 / 5,143 | 1 |
| coin_ten | 78 / 1,151 | 10 |
| coin_fifty | 7 / 9 | 50 |
| kcoin_one, _ten, _fifty | 60 / 403 | 1, 10, 50; hidden |
| coin_item, kcoin_item, mcoin_item, event_item | | a collectable item (`item_id` 1 to 5) |

- numCoins holds the value (1, 10, 50). out_taken fires when taken.
- moveType: 0 and 1 bob: y = y0 + 1.5 sin(a), a rising 0.1 rad per tick from a random start. 2 wanders at up to 0.6 u per step, turning at random every 40 to 59 ticks and heading home when more than 40 u away; it also starts at a random point within 40 u. 3 would run from blobs; unused. coin_simple ignores moveType.
- **kcoin_***: invisible and untouchable until in_start. Then it plays its own keyframe tracks once (21 to 80 frames), also untouchable, and afterwards behaves as a normal coin with its final position as home. CONFIRMED (T) that the touch circle is off before; LIKELY that it comes on at the end of the animation.
- coin_one nodes often sit under movenull, rolling or moving parents and follow them.

### 10.4 kinomi_a / _b / _c (41 levels, 314): berries
CONFIRMED (T+D)
- A small **solid** object, turned by its rotZ (scale always 1). Outline corners around pos, in order:
  - a: (-4.2, 0.2), (-2.7, 2.7), (1.2, 3.2), (4.0, 1.2), (3.6, -1.7), (0.4, -3.0), (-2.9, -2.3)
  - b: (-4.3, 0.1), (-3.4, 1.8), (0.1, 1.1), (2.2, 2.6), (4.1, 2.0), (4.2, -0.6), (1.2, -2.6), (-2.7, -2.1)
  - c: (-2.9, 1.6), (-0.2, 3.2), (2.9, 1.6), (2.7, -1.6), (-0.1, -2.8), (-2.9, -1.6)
- The first non-stray blob whose outline touches it starts eating at once. The berry stops being solid in that moment, moves half of the remaining way to the mouth each step, and shrinks evenly to nothing in 60 steps.
- **Eating takes 100 steps.** Then out_taken fires and the score rises by 15. If something interrupts the blob earlier (a hard knock, PHYSICS_SPEC; a state of higher rank; the end of the body), out_taken and the points come at that moment. The berry is used up either way.
- Gives **no units**. out_taken often reveals kcoins.
- A blob eats or searches (13.6) only one thing at a time; while busy it can bump other berries without eating them.
- A normal blob that comes within 50 u of a berry or bush becomes *curious* (16.5) and, once nearly still for 30 ticks, hops toward it.

**The eating body, step by step.** CONFIRMED (T). Step s = the step whose behaviour part starts eating (the clip at tick 0); the touch was in the collision stage of the step before.
- *The bite itself* changes nothing in the body: no stop, no pull toward the berry, no change of velocity or previous positions. The berry stops being solid in step s.
- *Leaving ordinary behaviour in step s:* m (PHYSICS_SPEC 1.8) becomes 1, unless the body is inside a stiffness area or clings to a sticky surface. So from s + 1 the springs use m = 1, and the tangential rolling nudge of 1.8 stops. A body that was rolling with the assist therefore changes shape and spin at once.
- *From s + 1 on* the eating state runs the cycle of PHYSICS_SPEC 4.7, but **without the hop**: phase A, then phase B for good.
  - **Phase A:** righting push 0.05 per tick (the formula of 4.7, about the stored centre, current positions only, independent of n and of speed). A counter rises by 1 per tick. When it is above W, planting is tried each tick (4.7: lower-third points pushed out within 45 degrees of up in the last collision stage).
  - W = 60 once the stage is ready (`stageready`, 17.4), 20 before.
  - **Phase B, planted:** no righting push. Each tick, if the support test holds, the planted points get **current and previous positions both set** to their planted places. If it fails, the points are released and planting is tried again.
  - The eating state has no hop, so once planted it stays in phase B until eating ends.
- **The phase and the counter belong to the body's eating state and are kept between two eatings.** They are not reset when eating starts again:
  - a body that has never eaten a berry starts in phase A with the counter at 0, so it plants after W ticks (your 60 steps in 1-7);
  - a body that has eaten a berry before is normally still in phase B. Then the **start of eating re-plants at once**, in step s, with the contact records of the step before. In s + 1 the planted points (only lower-third points: 6 to 10 for N = 16) are held, so their previous positions jump to the planted places, and there is no righting push. That fits what you measured in 4-1 (points 6 to 9 and a rotation of about 0.04 u).
  - If no point qualifies at that moment, it stays in phase B with no point planted; the support test then fails, the points are released, and planting is tried again.
  - A new body (growth, merge, split, damage) has a fresh eating state.
- Searching a bush (13.6) LIKELY works the same way; not traced.

### 10.5 muimui (81 levels, 230)
CONFIRMED (T+D)
- Up to three per stage (muimui_no 1 to 3). Shows an idle animation until in_finish arrives from its muimui_wavehand template (8.1). Then: out_get fires and it is marked as found; its leaving animation plays; then out_finish.
- If that Mui Mui was already found in the save data, the node is not created and out_got fires at load instead, which usually leaves a kcoin_item in its place.
- in_start starts it (set initially everywhere).

### 10.6 petton_create (7 levels, 12)
CONFIRMED (T+D). On in_start (at load for 7 nodes) creates one blob of n = 1 at `pos`, unless the stage already holds 20 units. loco_color 0 to 5 picks a colour; anything else means the current character.

---

## 11. Stage flow

### 11.1 Start and losing
- `start`: PHYSICS_SPEC 6.6. When START comes and the player gets control: 17.4. CONFIRMED (T+D)
- **There is no time limit and no checkpoint.** The clock counts ticks while the stage is in play (it stops at 3,600 s). CONFIRMED (T)
- A body whose centroid is farther from the origin than half the level width or height is deleted with all its units. No respawn. CONFIRMED (T)
- If no non-stray body is left while playing, the stage is failed and the gameover template runs. CONFIRMED (T)
- **Blobs left behind disappear.** CONFIRMED (T), not yet seen in the running game. The game sorts the bodies into groups by distance (SCENERY_SPEC, camera target): a body joins a group within 250 u of its centre and leaves it beyond 350 u; the first group in the list is the *main group*. **Any other group that has existed for 600 ticks (10 s) without a break is deleted with all its units.**
  - The time counts from the moment the group splits off, and is lost when its bodies come back within reach of the main group.
  - It stops once the goal has been reached, and while the game is paused.
  - If the main group itself is gone, the next group becomes the main group and is safe.
  - `group_range_change` (16.2) widens the two distances, in most of its placements so that spread-out blobs are not lost.

### 11.2 Goal
CONFIRMED (T+D). From the goal template; positions are relative to the reference node.
1. `goalevent` has event_box (-80, 2) to (80, 150). The goal is triggered when the centroid of a non-stray blob that is not busy (being carried, eating and so on) is inside it **and** the middle of the box's lower edge is on screen.
2. From then on all blobs are drawn in. Each pauses about 120 ticks, moves into the box, splits into single units and takes a place (LIKELY in these details). The next stage comes when all are placed, or after 600 ticks at the latest.
3. **Until then the player can cancel it**: a jump release, holding gather, a split tap, or five quick presses of the same tilt button (15.12, item 3) stop the sequence, and it cannot restart for 120 ticks. Plain tilting does not (corrected).
4. Then the stage is won: out_start fires, control is switched off, the clock stops, and **every non-stray unit alive anywhere in the level is counted**, not only those at the goal (minimum 1).
5. 148 ticks later out_finish_event fires. This runs the celebration (`shukuhou` = jumping Mui Mui, picture only) and, 140/30 s later, `goalhole.in_on`.
6. `goalhole` at (-10.8, 27.7): once on, blobs touching a 10 u circle around it (rule 10.1) shrink to nothing in 20 ticks and are removed.
7. Score display, then `stageend.in_start` leaves the stage.

In 41 levels a separate counting room is built into the level: goalevent there is wired by hand, and `petton_count` re-creates the counted units one at a time, one every 10 ticks, at its pos, then fires out_finish.

For a simple reimplementation, steps 1 and 4 are what decides a win.

### 11.3 Score
CONFIRMED (T)
- score = bonus + 300 x (units counted at the goal + fruit eaten) + 500 x items + 10 x coins + whole part of (600 - time in seconds), the last only if under 600 s. Time = ticks / 59.94.
- bonus collects extras along the way: 15 per berry; amounts of 30, 100, 500 and 700 for certain characters (which: UNKNOWN, except as given in section 12).
- "All blobs" is awarded when units counted >= number of fruits in the level + 1; "all coins" when every coin is taken; likewise items.

### 11.4 The stage without a goal: 5-8 (block 200212480)
CONFIRMED (T+D) for the wiring and the numbers; not compared with the running game. Positions are world coordinates (u); times are the stored values / 30 in seconds.

**World rotation.** This is the only stage with `world_rotate` nodes (2). They add a base roll W to the camera. **Gravity direction = tilt + W** everywhere gravity is used, and the player still tilts the usual amount around it. W starts at 0. in_rotate changes it by `rotate` degrees over `duration`, following (1 - cos(pi u)) / 2. Sign as for tilt: a positive angle turns gravity toward -x.
1. *First turn.* Button softbody at (196.7, 786.0), behind two soft doors that fold away when touched; the button works only from 1.0 s after that. Touching it takes control away for 5.33 s. After 1.7 s W goes 0 to +90 degrees in 1.5 s: gravity now points to -x.
2. *Second turn.* The same at (-587.7, -2023.2): control off for 5.0 s; after 2.0 s W changes by -180 degrees in 2.0 s: W = -90, gravity points to +x for the rest of the stage.

**Last room** (around (708, 222); "up" is -x here)
1. Two soft buttons, at (621.9, 96.0) and (622.2, 369.3). Each counts once, when a blob touches its front face. 0.67 s after the second one is touched, a jumpbody launcher starts from (906.4, 233.4) and slides to (730.4, 233.4) in 3.0 s (ease as in its track).
2. The launcher throws the blobs toward -x at two soft doors at (529.6, 270.2) and (530.0, 196.2). **The throw is not a jump**: it is the effect of 4.1.1. Speed of the slide in u per tick:

| Tick | 0 | 10 | 20 | 30 | 40 | 60 | 80 | 90 | 110 | 130 | 135 | 139 | 140 | 150 | 160 | 170 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Speed | 0.03 | 0.34 | 0.60 | 0.84 | 1.03 | 1.31 | 1.45 | 1.47 | 1.39 | 1.16 | 1.10 | 1.03 | 0.99 | 0.79 | 0.55 | 0.28 |

   So it is above 1 u per tick from tick 40 to 139. A blob that lands on it in this time is caught, and thrown when the slide slows below 1 u per tick: at about tick 140, shifted by a few ticks by the wobble of the jelly (your 135 to 146; a rebuild gives 137 to 145 when the blob stays caught to the end, at 9.5 to 9.7 u/step, about 10% less than you measured). If the jelly swings back strongly, the throw can come earlier: 95 to 133 in other runs of the rebuild, at 6.5 to 9.1 u/step, and a few central landings were not caught at all. A blob that lands after the slide, or rolls off before, is not thrown.
   Any touch of either door's marked face makes both turn aside and shrink to 0.2 size in 0.5 s. When that is finished, the last button is armed.
3. Last button: softbody at (501.4, 233.4). It reacts to a **new** touch while armed; a blob already resting on it must leave it for more than 2 steps and touch again.
4. 1.0 s after that touch a wind starts. 3.0 s later `stagecleared.in_clear` arrives: **the stage is won**. This does the same as step 4 of 11.2 (control off, clock stops, every non-stray unit alive is counted, at least 1). At the same moment the picture fades out, and at the end of the fade `stageend.in_start` leaves the stage. There is no goal hole and no 148-step celebration.

So an engine needs: world_rotate, the contact outputs of softbody groups (1.3), transition, switch1kai, countdown and delay (8.2), jumpbody (4.6), and "stagecleared.in_clear = stage won".

---

## 12. Hazards and enemies

### 12.1 toge (78 levels, 1,958 nodes): spikes
CONFIRMED (T+D)
- A circle of radius **8.0 u** around the node's world position, with the pickup touch rule (10.1) but for **all** blobs, strays included. The node's scale does not change the radius. Not solid.
- On touch the blob is hit: out_hit fires, and in the blob's next step:
  - units lost = max(1, floor(n / 4)); each becomes a stray unit (n = 1), placed around the old body at 0.8 of the way from its centroid to its ring points (halving each lap, skipping places inside scenery);
  - the rest becomes a new body at half size that springs back out;
  - directions: away from the spike's centre, measured from the body's previous centroid. The remaining body gains 2.7278 u/step, the strays 5.4556.
  - with n = 1 the whole blob becomes a stray. If it was the last one, the stage is lost.
  - if there are not enough free body slots (30), the hit waits until there are.
- A stray that touches a spike loses nothing; it is only pushed away at 2.7278 u/step.
- I found no invulnerable period after a hit. LIKELY none.
- The old body's velocity is discarded: the new bodies start from rest plus the push. CONFIRMED (T) for the remainder, LIKELY for the strays.

### 12.2 Stray units
CONFIRMED (T)
- **A stray disappears for good 301 ticks (about 5 s) after it was created.** Until then, touching a normal blob merges it back (both at least 17 ticks old, no button needed).
- Strays cannot jump, do not trigger areas or pickups, do not count at the goal, and do not keep the stage alive.

### 12.3 mojya (57 levels, 235 nodes): flying biter
CONFIRMED (T+D) unless marked

**Body.** A ball of radius **3.9 u** (13 x the 0.3 scale built into its model; corrected, an earlier version said 13). Not solid for blobs or terrain. All distances below are from its centre. All speeds are u per step; all its velocities are set afresh each step, so it has no inertia except when struck.

**Tuning** (shipped text file; the difficulty levels are equal):

| Name | Value | Use |
|---|---|---|
| SightLength / SightAngle | 350 u / 0.25 of a turn | sight |
| SearchSpeed, ChaseSpeed, TraceSpeed, ReturnSpeed | 0.5, 1.0, 0.75, 0.5 | roam, chase, go to last seen point, return |
| SearchTime | 200 steps | roaming before a look round |
| CycleMin/Max, AmpliMin/Max | 80/120 steps, 5/10 u | vertical sway |
| HitRange, HitVelocity | 4.0 u, 2.0 u/step | being struck |
| ReachRange | 10 u | arrival at the last seen point |
| SleepTime | 300/600 | **not used by this enemy: it never sleeps** |

**Seeing a blob** (strays count too). All three must hold: centroid nearer than 350 u; direction to it within +/-1/8 turn of the way the enemy faces; straight line between the centres not crossed by terrain, movers or a water line.

**Sway.** In roam, chase and return the enemy keeps a path point that moves as described below; its real position is that point plus (0, amplitude x sin(2 pi t / period)) in world axes. Period: random whole number from 80 to 119 steps; amplitude: random whole number from 5 to 9. Both are redrawn after each full period.

**States**
1. *Roam* (start state). Picks a random point in `bounding_box` (centre = the node's start), flies straight there at 0.5, then picks the next. Faces where it flies. On arrival after at least 200 steps of roaming it stops and looks round for 160 steps, facing left or right along world x, then roams again. If it sees a blob: chase. Walls do not stop it while roaming.
2. *Chase*. Flies straight at the blob's centroid at 1.0.
   - outside `chase_box` (centre = start): return;
   - next movement would cross terrain, a mover or a water line: return;
   - the blob no longer exists, is a stray, is already held by something, or is busy: return (so a stray that is seen only distracts it);
   - blob no longer seen: go to the point where it was last seen;
   - centre distance <= R(n): bite.
3. *Last seen point*, at 0.75. Sees any blob: chase. Outside chase_box: return. Within 10 u of the point: look round, then roam.
4. *Return*. Blind. Flies to a random point in bounding_box at 0.5, then roams.

**Bite** (270 steps in all; blind meanwhile)
- The ring point nearest the enemy is fixed to its mouth (its centre, 0.35 u lower) every step. The blob cannot split or merge. The rest of the body hangs from that point.
- The enemy does not fly, but its animation lifts it along world +y (it does not follow the tilt): 0 u until step 30, 3 at 44, 10 at 66, 19 at 88, 22 from 110 on.
- **At step 106** one unit is torn off. The rest is a free blob from then on (new body, n - 1, half-size ring springing back, at the old centroid). A blob of n = 1 is taken whole. If no body slots are free (30 bodies), the tearing waits.
- The torn unit shrinks to the mouth in 15 steps (ring points scaled about the mouth by sin(pi/2 x k/15), k from 15 down to 0), and is **deleted for good at step 270**. Then the enemy roams.
- Striking the enemy with another blob before that frees everything; a torn unit not yet deleted survives as a blob of n = 1. LIKELY for the last part.

**Being struck**
- Test each step, against every body, in all states except struck: centre distance <= R(n) + 4, **and** |v_blob - v_enemy| > 2.0, **and** v_blob points toward the enemy (dot product with blob-to-enemy > 0). v_blob = centroid displacement in this step.
- The blob stops dead (all its velocity removed). A stray does this too, but does not harm the enemy.
- In range without fulfilling the rest: every ring point is pushed away from the enemy by min(1, 0.3 x |v_blob|) u.
- One hit kills. **out_died fires at the moment of the hit**, together with 100 points.
- The enemy is thrown: start velocity = the blob's speed, direction from the blob's *previous* centroid to the enemy. Then each step v = 0.975 v + gravity (the tilting gravity of PHYSICS_SPEC).
- Collision: each step, test the line from (position - 3.9 u along v) to (position + v) against terrain, movers and water lines. On a hit the velocity is mirrored at the surface without loss and used mirrored in that same step. From the 30th step on, a hit on a floor (solid side below, any slope up to vertical; ceilings do not count) ends it: the enemy disappears with a puff. At 301 steps it disappears anyway.
- Its fall animation adds a drop of its own on top: between steps 72 and 172 after the hit it sinks by a further 19 u, swaying up to 9 u to each side.
- It harms nobody while falling. LIKELY.

### 12.4 bottyoro (48 levels, 71 nodes): spike shooter
CONFIRMED (T+D) unless marked

**Body.** Solid mesh of 6 corners: (-8.9, -5.5), (-7.8, 4.9), (0, 8.6), (7.8, 4.9), (8.9, -5.5), (0, -9.2), around its position; scale is always 1. It hovers: its position = start + a looping path of 200 steps that stays within about x -8 to 10, y -1 to 6. Enough for play (u, at steps 0, 16, 32, 48, 64, 80, 96, 112, 128, 144, 160, 176, 192): (0, 0), (-6.2, 6.4), (-7.7, 2.4), (-7.0, -0.3), (-1.1, 5.7), (-0.7, 3.1), (-0.5, 0.2), (5.5, 5.7), (8.8, 4.1), (9.5, -0.8), (5.7, 3.5), (2.5, 4.6), (0.8, 1.3). It stands still while shooting and goes on from the same place afterwards. It never turns, aims or pursues.

**Shooting cycle** (all times in steps). It runs only while its `bounding_box` (about 105 to 150 u square) touches the screen area (section 1.7), whether or not a blob is near.
1. The shooting animation lasts 200 steps. The shot leaves at step 47. out_fired fires.
2. Then it hovers for 90 steps (the 1.5 s pause starts at the shot but only runs while hovering), then starts again. **One shot every 290 steps.** The first animation starts the first time it comes on screen, so its first shot comes 47 steps later.

**The shot**
- Starts at the shooter's position with velocity **(-0.5, +1.5) or (+0.5, +1.5) u/step, alternating**; the first goes left (LIKELY, depends on memory being cleared).
- Each step: v_y -= 0.05, then position += v. World axes, **not** the tilted gravity, no air damping. So it rises 22 u and then falls.
- Circle of radius **4.0 u**, touch rule 10.1. Unlike spikes it ignores strays.
- It bursts when the line from its last to its new position crosses terrain, a mover or a water line, or when it hits a blob. Otherwise it vanishes after 120 steps.
- Burst: four harmless splinters, 15 steps long (start velocities (-2, 2.5), (2, 2.5), (-1, 3.5), (1, 3.5), gravity 0.3 per step).
- A blob hit loses units as for toge (max(1, floor(n / 4)) become strays). out_hit fires. Unlike toge, the shot sets **no push direction**, so the pieces LIKELY get no extra push.

**Defeating it.** **Any touch of its body by a non-stray blob defeats it**, at any speed and from any side. One touch is enough.
- The touching blob stops dead (velocity removed). **This happens once, at the first contact that defeats it**: right after that contact's friction and correction, the previous positions of all points are set to the current ones. Every later contact, in the same step or while the defeat animation plays, is an ordinary one, so a second point of that step ends with exactly its own push as velocity. Edge order: 18.1. CONFIRMED (T)
- The body is pushed away once by the blob's speed (direction: blob centroid to body).
- out_died fires and 100 points are added at once. It stops shooting; a shot in the air carries on.
- It stays solid for 142 more steps while it plays its defeat animation, then is gone. During that time it drifts up and to the right: about (0, 13) at step 70, (6, 24) at 112, (12, 19) at 142.

### 12.5 Others
- **togecchi**: section 8.1. Pop-up spike: an area_trigger (box usually -11.3, -4.5 to 11.3, 4.5) raises it.
- All other characters: section 15.

---

## 13. Remaining objects

### 13.1 vertrider (54 levels, 143 nodes)
CONFIRMED (T+D)
- An empty parent that rides on the moving mesh of its parent (softbody, softstage, jumpbody, uneune or bane). `verts` (type 44) points to a record whose +12 points to three signed 16-bit vertex indices a, b, c.
- Its moving frame: origin at vertex b; x axis along (c - a), y axis 90 degrees to it. The children keep the pose they had relative to that frame at load.
- Not solid itself. Fruit, coins, spikes and movers hang from it.

### 13.2 bane (7 levels, 30 nodes): spring platform
CONFIRMED (T+D)
- Follows the elastic rules of 4.1: share s = min(1, 0.2 sqrt(n)), push cap 1.0, surface-velocity factor 0.5, solid from both sides, normal tilting gravity on its points, d_o = `airresistance` (0.975), one pass per step.
- `spring` (type 42) points to a record: +44 point count, +48 points (16 bytes: x, y, two more values); +52 spring count, +56 springs (16 bytes: +4 strength float, +12 and +14 unsigned 16-bit point indices; the first and third floats are not used); +36 number of pinned points, +40 pointer to their signed 16-bit indices; +20 collision mesh record whose vertex number i means the point given by the first unsigned 16-bit value of entry i in the 16-byte table at +28.
- Spring k = node `strength` (0.13 to 1.0) x stored strength, limited to 0 to 1; rest lengths are the starting world distances.
- **No launch of its own**: it works purely by its springs.

### 13.3 rope (8 levels, 29 nodes)
CONFIRMED (T); test values DERIVED by running these rules.

**The rope.** Six points Q0 to Q5 at local (0, 0), (0, -20) ... (0, -100), transformed by the node (and its parent, live). Not solid. Let L be the distance between neighbours in world units (20 x scale y). Each step:
1. Add the pushes from a hanging blob (below) to the points' current positions.
2. Integrate: Q_next = Q + 0.9 (Q - Q_prev) + G, with G = the normal tilting gravity vector, **times 10 while a blob hangs on it**.
3. Put Q0 and Q1 back on their home places. So the rope really swings from Q1, 20 units down.
4. For i = 0 to 3 in order: let a = Q(i+1) - Q(i) and b = Q(i+2) - Q(i+1). Limit the bend between a and b to **45 degrees**, then set Q(i+2) = Q(i+1) + L x (the limited direction of b). Lengths are therefore exact. Only current positions change, so this also feeds back into velocity.

**Grabbing.** A non-stray blob that is not busy grabs when its mouth is within 10 u of a rope segment, no other blob is on that rope, and it has not let go of a rope with the same number (digits at the end of the node name) in the last 30 ticks. out_catch fires.
- *The mouth* is the middle of the **drawn** mouth picture, as it was last drawn. At rest that is point 0 + 6.0 u toward the centroid (the face is hung on point 0 and turned with it); the face clip moves it by up to about 1 u in ordinary movement, a gaze up or down by up to 1 u more. A blob without a drawn mouth (off screen) uses its centroid.
- *Delay: 3 steps* from the positions to the first hold. CONFIRMED (T):
  1. the picture drawn at the end of step s gives the mouth;
  2. the test is made in the collision stage of step s + 1;
  3. in step s + 2 the blob goes over to the hanging state (out_catch fires), but does nothing else yet;
  4. in step s + 3 the hold acts for the first time. This is your "step of the grab".
- The 2 more steps you measured LIKELY come from the clip and the gaze moving the mouth. Not settled.
- Nothing is grabbed while gather is held, in the step of a jump release, inside an active stay_area or mui_area (16.1), while eating, tickled or held by something else.

**Which positions the hold works on.** A body keeps two sets of positions that change roles in every step: the new "current" set overwrites the old "previous" one. The hold keeps **the same set from the start to the end**: the one that is the *previous* set in the first step of the hold. So in that step and in every second step after it, "P0", "B", the direction e and, for n = 1, the 10% move of points 1 and N-1 below refer to the previous positions; in the steps between, to the current ones. Where both sets are written (P0, and points 1 and N-1 for n >= 2) it makes no difference. CONFIRMED (T, and by your measurement to 0.00).

**Stiffness.** Stiffness areas have no effect while hanging, because they act only in ordinary behaviour. m is 1 when the blob grabbed outside an area, also if it then swings into one (you measured 1). A blob that grabs while it is inside an area should, by the logic, keep the area's m: not measured.

**Hanging.** Each step, after integration and springs, before collision. The blob remembers its rope segment (the one touched at the grab) and a place s on it, 0 to 1, starting at 0.
1. P0 = ring point 0. e = unit vector from P0 to the centroid. Hold point M = P0 + 6 e.
2. If M is at or below the lower end of the segment, go on to the next segment with s = 0. Past the end of the last segment the blob is *at the tip*.
3. Not at the tip: draw the line through M at right angles to gravity. Its crossing with the segment gives a new s; keep the larger of old and new s (it never climbs back). X = that place. P0 is moved to X - 6 x (unit direction down the rope). For the next step the blob's gravity is **3 times** normal, damping as usual (0.975).
4. At the tip: s = 1 and P0 is moved to Q5 - 6 e. Gravity is normal, and **the blob loses no speed at all** (velocity kept = 1.0). Its stretch limit becomes 3.0 R.
5. P0 gets no velocity. Ring points 1 and N-1 are placed as in the rest outline hung from P0 and turned to point along e. For n >= 2 they also lose their velocity; for n = 1 they move only 10% of the way and keep theirs.
6. *Pull on the rope:* for a point K on it, pull(K) = (B - K) x n / 20, shortened to length 1.0 if longer, with B = ring point N/2 (the bottom one). The lower end of the held segment is pushed by s x pull(P0); the upper end of that segment and every rope point above it by pull(of itself).

So a blob slides down to the tip in roughly a second and then swings there. There is no mass other than the factor n / 20 in the pull. Springs and collisions work as normal while hanging.

**Letting go** happens on a jump release: every point's velocity becomes 2.5 times as large (the previous positions are moved, so there is no jerk). No ordinary jump is added unless the blob also touches ground.

| n (rope 100 u) | Slide from 20 u down to the tip (steps) | Centroid at rest, below the hook (u) | Half a swing (steps) | With tilt reversed at each turning point: widest swing (u) / top speed (u/step) |
|---|---|---|---|---|
| 1 | 46 | 101 | 54 | 56 / 2.3 |
| 2 | 52 | 103 | 64 | 63 / 2.6 |
| 5 | 53 | 109 | 73 | 76 / 4.7 |
| 10 | 53 | 115 | 81 | 88 / 4.6 |
| 20 | 36 | 129 | 93 | 102 / 4.4 |

**Reading a rope from a running game (data layout).** CONFIRMED (T) unless marked. The same object serves the rope and the tongue of putoragenyo (15.10); they differ only in the kind field.

*Finding it.*
- (a) **Through a hanging body:** body **+1644** points to the rope segment the body holds; it is set at the grab and kept while hanging. That segment record holds at **+132** a pointer to the rope object. The segment's number is (segment address - (rope + 336)) / 144.
- (b) **By position, at any time:** the rope object keeps the home places of Q0 and Q1 as (x, y, 0.0, 1.0) at **+304** and **+320**, in world coordinates. For a rope whose parent does not move, these are fixed from load: Q0's home is the node's world position, and Q1's is 20 x scale y below it. Search for (x, y, 0.0, 1.0, x, y - 20 sy, 0.0, 1.0). LIKELY the same layout when the parent moves, but then the values are worked out anew each step.

*The rope object.*

| Offset | Type | Content |
|---|---|---|
| +160, +164 | 2 pointers | the two position buffers, 6 points each |
| +168 | int | which buffer holds the **current** positions (0 or 1); the other holds the previous ones. It flips at every step of the rope |
| +172 | int | number of points (6) |
| +188 | float | velocity kept per step (0.9) |
| +304 | 4 floats | home of Q0 (x, y, 0, 1) |
| +320 | 4 floats | home of Q1 (x, y, 0, 1) |
| +336 + 144 k | 144 bytes | segment k (k = 0 to 4), from Q k to Q k+1 |
| +1700 | byte | set to 1 while a blob holds a segment, cleared at the end of each rope step |
| +1712 | int | kind: 0 or 1 rope, 2 the tongue of putoragenyo |

*One position buffer:* 6 points of 8 bytes each, (x, y) as floats, Q0 first. Read the current set as the buffer named by +168, the previous set as the other one.

*One segment record* (the fields that matter):

| Offset | Type | Content |
|---|---|---|
| +64 | int | the rope's number (digits at the end of the node name), used by the regrab rule |
| +68, +72 | 2 pointers | to its upper and lower point, in the **current** buffer; set anew after every step of the rope |
| +76, +80 | 2 floats | lower point minus upper point |
| +84, +88 | 2 floats | the same as a unit vector |
| +92 | float | length |
| +132 | pointer | the rope object |

*Not in the rope:* the place s along the segment, and the hold point. They belong to the body's hanging state, which I did not trace to a fixed offset. The body's +1644 shows which segment it is on.

*Start of the swing.* At load both buffers hold the rest shape exactly, so the rope starts without speed. It swings only from tilting gravity (and from blobs), and like every object it is stepped only while its box (the points' box widened by 50 u) touches the screen area (1.7). So a rope that has already been on screen carries a swing from those steps. Read the two buffers at the start of a recording to start from the real state.

### 13.4 water (16 levels, 28 nodes)
CONFIRMED (T+D). Completes PHYSICS_SPEC 5.5. In 25 of 28 placements the rectangle below overlaps the basin cut into the terrain on both sides, which checks the extents.

**Shape.** Only pos and scale are used; rotZ and a parent's motion do not matter for play (one node has a parent, at rest).
- Width 100 x scale x, centred on pos x (plus offset_x). Surface at pos y (plus offset_y). Bottom at 100 x scale y below that. Both offsets are 0 in every placement.
- The two bottom corners never move.
- The surface is a line of N = max(5, ceil(20 x scale x)) points, about 5 u apart, from the left edge to the right edge. Point i has across position a_i from -50 to +50 times scale x, and height e_i = offset_y + wave_high x h_i (wave_high is 1 everywhere). **For the two end points the line uses e = offset_y and ignores their h**, but their h and w are simulated like all others (below). (Corrected.)
- **The surface stays level on screen.** It turns about pos by phi, while its left and right ends keep their world x: point = pos + (a_i - e_i sin phi, a_i tan phi + e_i cos phi). phi follows minus the tilt: each step phi moves 10% of the way to it. With positive tilt (gravity pulling left), the left end is the higher one.

**When a body is in the water.** Worked out afresh in every step's collision handling, from the centroid C; it then governs the next step's gravity and damping. Two tests, the second can overrule the first:
1. *Deep test.* C is inside the four-cornered area made of the two surface ends, each lowered by 5 u (before the turn by phi), and the two fixed bottom corners.
2. *Surface test,* against each surface segment that overlaps the body's box:
   - If the straight line from the previous centroid to C crosses the segment: going down puts the body in the water; going up does not. In both cases, if the centroid moved less than 5 u this step, the gravity for the next step is multiplied by (distance moved / 3).
   - Otherwise take the line through C along the camera's up direction, up to 78 u each way, and its crossing X with the segment. If there is one: the body is in the water when C is below the segment. Let q = distance from C to X. **If q < 5, the gravity for the next step is multiplied by q / 3, whichever side C is on.** Below the surface that is the water's upward pull; above it, ordinary gravity.
- So there is no separate "leave" rule: when neither test holds, the next step uses normal gravity and damping again.
- The factor runs from 0 at the surface to 1.67 at just under 5 u, then jumps to 1. A floating body therefore settles with its **centroid on the surface line**.
- In the water: pull 0.0196 x buoyance toward camera up (0.0784 u/step^2), velocity kept per step = `resistance` (0.9), ground contact direction = world up (so it can always jump), jump strength x 0.3.
- mask1 / mask2 are boxes (full node transform) in which both tests are skipped. Every mask in the data lies at least 8.5 u x scale above the surface, so they change nothing.

**Swimming.** PHYSICS_SPEC 5.5 has the numbers. It begins when the surface test finds the body in the water and ends once the surface test has failed for 61 ticks in a row, even if the body is still deep down.
- *Jump out* needs all of: tilt above 20 degrees; the surface test found the body in the water; the push-outs from fixed terrain and moving surfaces in the last step do not add up to zero. Every point gains jump_out_power (3.8; 0 in one placement) u/step straight up.
- For the next 120 ticks there is neither a second jump out **nor the sideways swimming push**.

**Waves.** Each surface point has a height h, a speed w and a pending impulse b. At load h and w are random between -3 and 3, b = 0. Each step:
1. b is moved into h, at most 10 u per step. While |h| > 5, h is multiplied by 0.99; the same for w.
2. Using the heights after part 1: w gains 0.1 x (both neighbours' h) + 0.05 x (both second neighbours' h) - own h; then h gains 0.05 w. h is limited to +/-30.
- All N points take part, the end points too. A neighbour beyond the end of the line counts as h = 0. (Corrected; confirms your measurement.)
- The tilting rule below comes in the same update, after parts 1 and 2: first phi moves 10% of the way to minus the tilt of this step, then the line is rebuilt, then the tilting rule is tested.
- *Splash:* when a body's centroid crosses a segment, up or down, at more than 0.7 u/step, the two ends get b = -7 x speed (x n/5 for n >= 6), shared by closeness to the crossing. For n >= 10 the next point outward on each side also gets half of its neighbour's share. A fast body therefore pushes the surface down by up to 30 u for a moment.
- *Tilting:* in a step where the tilt value differs from the one of the step before, each end is tested by itself. If that end's point of the line moved **vertically** by more than 0.1 u since the last rebuild, the 20 points from that end (j = 0 at the end) get b changed by 0.075 x (20 - j), against the direction the end moved, and their w is multiplied by 0.7 + 0.015 j.
  - b is changed by adding to it. Part 1 of the same update has already moved b into h and left it at 0 (unless |b| was above 10). So in practice **b is set** to this value, as you measured.
  - Where the two 20-point ranges overlap (N < 40) both are applied, so the b values **add** and w is multiplied twice.
  - The tilt value the water compares is the game's tilt variable of that step. You measured one more step than the tilt you watched. That fits if this variable reaches its last value one step after the tilt you watched (LIKELY).
- *Splash and sloshing.* **Measured:** while the surface sloshes, a body crossing it makes no splash (4-8: two crossings at 1.10 and 0.98 u/step show pure slosh values in b, and the surface stays within 0.15 u of a model without those splashes). Use this. The cause is not found in the code. What is checked, CONFIRMED (T):
  - The splash depends only on the crossing found by the surface test and on the centroid speed (> 0.7 u/step). It subtracts from b of the segment's two end points with no test of b, and nothing overwrites b after it in the same step.
  - The slosh adds to b; it does not set it.
  - The surface segments do not read the line directly. Their end points are switched to the newly built line only when a body runs the deep-water test of that step (passes 1 to 4, PHYSICS_SPEC 5.2.1). Until then they still describe the line of the step before.
  - Not settled: whether the water's update comes before or after the collision stage within a step. It is run by a stage task whose place I did not find.
  - LIKELY explanation: in a sloshing step the line moves fast, and the crossing test sees a line of another moment than the one you read, so it finds no crossing. Then only the second branch of the surface test applies, which makes no splash.
- Starting heights are random, so exact surface heights cannot be reproduced, only their size (about 3 u).

**Reading the surface from a running game (data layout).** CONFIRMED (T)

*Why the generator does not help.*
- The random numbers come from one Mersenne Twister (MT19937), shared by the whole game.
- It is seeded once at boot with the standard MT19937 seeding, from a value the game gets from the system at start-up (LIKELY the clock; it comes from outside the program). As each draw returns the tempered value before that word is renewed, and 624 draws are thrown away after seeding, the stream is the same as standard MT19937.
- A draw becomes r = (the 32-bit value as an unsigned number, converted to single precision) x 2^-32.
- The stream is also used every frame elsewhere (12 draws per frame for the sound placement, plus characters), so its position at stage load depends on everything since boot.
- **Read the water object itself instead.**
- For completeness, the order at load: water nodes are made in node order, as all objects are. Each draws 2 N values, per point i = 0 to N - 1 first h = 6 r - 3, then w = 6 r - 3. b starts at 0.

*Finding the water object.*
- (a) **Through a body in the water:** at the end of a step in which the surface test found a body in the water, the body record holds at **+1664** a pointer to the surface segment that was hit. That segment record holds at **+144** a pointer to the water object. The body field is cleared at the start of the next collision stage, and it stays 0 when only the deep test applies.
- (b) **By its position, at any time:** the water object keeps a copy of the node's pos (three floats x, y, z, as in the file) at **+256**, followed by 1.0 at **+268**. Search memory for those three floats. The copy that belongs to the object also has, at +308, a count between 5 and 100 that equals max(5, ceil(20 x scale x)), and at +288 a pointer.

*The water object.*

| Offset | Type | Content |
|---|---|---|
| +256 | 3 floats, then 1.0 | pos of the node (copy) |
| +276, +280 | 2 pointers | two buffers of drawing vertices (3 floats each, 2 N per buffer); not needed |
| +288 | pointer | **the wave records**, N records of 12 bytes |
| +308 | int | **N**, the number of surface points |
| +312 | int | which of the two vertex buffers is current (0 or 1) |
| +488 | float | target of phi: minus the tilt at the last update, in the tilt's units |
| +492 | float | **phi**, the present turn of the surface; moves 10% of the way to +488 each step |
| +496 | float | buoyance |

*One wave record* (12 bytes, point i at +288 + 12 i):

| Offset | Type | Content |
|---|---|---|
| +0 | float | b, the pending impulse |
| +4 | float | h, the height |
| +8 | float | w, the speed |

- All values are the ones after the water's update of that step.
- The splashes of the following collision stage are added to b; the order is as in the step list above.

### 13.5 Sticky surfaces
CONFIRMED (T+D); crawl speeds DERIVED. Used in 10 of 85 levels: 362 fixed segments plus 295 on movers and one softstage. **They are nearly all ceilings and walls** (only 3 fixed segments are floors). Friction there is the stage default.

A group is sticky when its value at +12 is above 0. That number (1, 2, 3 or 10) also names the surface: segments with different numbers count as different surfaces below. in_stickyon gives number 0 to a group that had none.

**Attaching.** A body has an on/off "clinging" state and a timer.
- The timer counts ticks while the body is not clinging (from creation, or from the last letting go). Once it is at least 11, any contact of a ring point with a sticky segment in collision handling switches clinging on. Jumping from ordinary ground does not reset the timer, so a blob can jump up and stick at once.
- While clinging, every ring point in contact with a sticky segment stores that segment, its surface number and its place along it (distance from the segment's start). A new contact of the same point overwrites the old entry. Entries stay until removed by the rules below, even if the point is no longer touching.

**Each step** (after integration, springs and jump; before collision handling), if clinging:
1. If a jump is being released in this step: clinging off, all entries removed, timer 0. Stop.
2. For each of the first two surface numbers found, going through the points in ring order from point 0: take the first point with an entry, then spread to both neighbours in turn (the lower index first) as long as they have entries with the same number. Stop at **3, 5 or 7 points** (N = 8, 16, 32). Entries of the same number beyond that run are removed.
3. *Crawl,* only if there is one surface number:
   - t = normalised sum of the unit directions (start to end) of the segments of the kept points; c = t . (unit gravity direction, tilt included). If |c| <= 0.2, no crawl. (On a level ceiling that means a tilt above 11.5 degrees.)
   - Moving direction is +t for c > 0, -t for c < 0. The *front point* is the end of the kept run on that side: the lowest-index end for +t, the highest-index end for -t. The *next point* Q is its ring neighbour just outside the run on that side.
   - Aim point = front point + (its own segment's direction, signed) x A, with A = 3 (1 + n/20) u, times 0.55 when N = 32.
   - Cast a ray from Q toward the aim point, of length 5 (1 + n/10) u, against fixed terrain, movers and water surface lines. If the first hit is a sticky segment, Q is moved to the hit with no velocity, and, if the run was at its 3/5/7 limit, the entry of the point at the *other* end of the run is removed.
4. Every kept point that still has an entry is put back exactly on its stored place (on the segment's present position), with no velocity.

So at most one ring point steps forward per step, and the body is dragged along by its springs. Normal collision handling follows; the moved point then gets its own entry from its contact.

**Letting go.** Only a jump release does it. On ceilings and walls the blob simply drops, because it has no supporting contact. On sticky floors each stored contact adds 0.098 u of support against gravity, so the jump works as usual. A blob whose last entry disappears stays in the clinging state and will attach to the next sticky surface without the 11-tick wait.

Speeds from running these rules with the body model (u/step, DERIVED, not measured):

| n | Level ceiling, tilt 15 / 20 / 30 | Vertical wall, going down, tilt 0 |
|---|---|---|
| 1 | 0.84 / 0.84 / 0.84 | 0.88 |
| 2 | 1.14 / 1.13 / 1.26 | 1.43 |
| 5 | 0.94 / 0.99 / 1.05 | 1.25 |
| 10 | 0.85 / 0.95 / 0.99 | 1.20 |
| 14 | 1.09 / 1.18 / 1.28 | 1.36 |
| 20 | 1.17 / 1.25 / 1.39 | 1.42 |

At tilt 0 or 10 a body hangs still under a level ceiling.

### 13.6 Scenery with a small role
CONFIRMED (T+D)
- **kakushi** (81 levels, 797): a front cover that fades out (in_toumei) and in (in_hyouji) over toumeitime / 30 s. Never solid. Its child poly_trigger or area_trigger is wired to it.
- **sigemi** (68, 110): a bush that a blob searches. Never solid; its drawn box plays no part in the touch.
  - Touch test: rule 10.1 with a circle of **2.0 u** around the node's pos (which lies at the foot of the bush). Non-stray blobs only, and only if the blob is not already eating or searching.
  - The blob then searches for **130 steps**; after that **out_found fires, once only** (usually reveals kcoins). While searched, the bush shakes.
  - If the blob is interrupted before that (hard knock, other state, end of the body), nothing fires and the bush can be searched again from the start.
- **hakarisw_a** (24, 25): weighing platform. out_finish when at least `kazu` units (8 to 18) are in its box (-30.8, -0.7 to 30.8, 84.7), out_tarinai when fewer, out_empty when none; same meaning as 9.1. How far the platform sinks: UNKNOWN. LIKELY for the count rule.
- **fukidashi**: speech bubble with a number; picture only.

### 13.7 uneune (6 levels, 36 nodes) and uneplus (3 nodes): waving ground
CONFIRMED (T+D)
- Solid ground whose outline moves in a travelling wave. `collisionmesh` (type 47) points to a record whose +20 points to an ordinary collision mesh record (PHYSICS_SPEC 6.3). Contact as with movers; the surface velocity used in friction is **0.1 x the sum** of both segment ends' displacements (fixed factor).
- Only the mesh points (local x0, y0) inside `une_box` move. They keep their local x; only local y changes. Afterwards the node's world transform is applied.

  theta grows by **4 pi / cycle_time per step** (from 0; so one period is cycle_time / 2 steps), then
  **y = y0 + A (sin(theta + P) + c)**, with c = 1 for const_type 2 (the ground only rises, 0 to 2A), c = 0 for const_type 1 (both ways), c = -1 otherwise.

- A and P are fixed per point at load:
  - A = half the local depth. Depth runs from depth_min to depth_max.
  - P = 2 pi x0 / L, where L is the local wavelength, from cycle_min to cycle_max. With positive L the wave runs toward local -x, with negative L toward +x, at 2 |L| / cycle_time u per step.
  - If depth_min = depth_max the depth is constant; likewise the wavelength.
  - Otherwise support values are drawn every `depth_rand` u along x: value = min + (max - min) r, with r random in 0 to 1. The first is at x_min of the moving points, and there are ceil((x_max - x_min) / depth_rand) + 1 of them. Between them A is interpolated linearly. For the wavelength the same is done with `cycle_rand`, but it is 2 pi / L that is interpolated. With a spacing of 0 every point draws its own value.
  - `lock_range` (if > 0) flattens the ends: if x0 - lock_range < x_min, A is multiplied by (x0 - x_min) / lock_range; if x0 + lock_range > x_max, A is multiplied by (x_max - x0) / lock_range.
- Points with local y0 >= 0 and points with y0 < 0 (the underside) are handled separately, one after the other, each with its own x_min and x_max (both also include the x of the first moving point in the mesh's order). The random generator is restarted with the same seed for both.
- Random numbers: standard MT19937 (32-bit seed = `rand_seed`, initialised with factor 1812433253), r = output x 2^-32. Order of drawing: all depth values first, then all wavelength values, by rising x (or in mesh order when the spacing is 0). Nothing is drawn for constant quantities. With this the shapes can be reproduced exactly.
- `uneplus`: the same, with A multiplied by a factor f that starts at depth_init_rate. in_start moves f to depth_end_rate in 2 x depth_delay steps, and the speed of theta to 4 pi / ctime_end in 2 x ctime_delay steps. in_reverse moves both back to depth_init_rate and 4 pi / cycle_time in the same times. Both follow (1 - cos(pi u)) / 2, u from 0 to 1.

### 13.8 Not traced
UNKNOWN: muimui_crane, pump, gravity_null, random_create (none of them occurs in the 40 stages).

---

## 14. Corrections and additions to PHYSICS_SPEC.md

| Section | Change | Label |
|---|---|---|
| 4.3 | Split, why 0.975 v + gravity: the split is carried out after the parent has already been moved in that step. The pieces take the mean of (position - previous position) **after** that move, which is last step's mean velocity times 0.975 plus one step of gravity | CONFIRMED (T) |
| 4.3 | Spin: pieces are created without any spin. The small spin measured from the second piece on LIKELY comes from blob-against-blob friction in the collision pass right after creation, where the overlapping pieces are handled one after the other | none at creation: CONFIRMED (T); cause: LIKELY |
| 5 (gravity) | Gravity direction = tilt + W, where W is the base roll of stage 5-8 (11.4 here); W = 0 in all other stages | CONFIRMED (T+D) |
| 5.5 | Water: the rule "gravity x (distance moved / 3) if the centroid moved less than 5 u" applies to **both** crossing directions, so also to normal gravity after leaving the water (13.4 here) | CONFIRMED (T) |
| 3.2 | A cball counts as ground for jumping, unlike another blob (6.5 here) | CONFIRMED (T) |
| 4.5 | Point against edge, between two blobs: only edges through which the line from the point's own previous centroid **enters** the other body count. If one body is a cball, edges through which it leaves count too | CONFIRMED (T) |
| 7 | Sucking character (chuppa): the 7.0 u/step is the knock at the first touch. The shot itself has the speed given by the node's `power`, 11.0 in most places (15.1 here). Direction of the knock: along the contact normal | CONFIRMED (T+D) |
| 2 | A fixed_camera or anim_camera that is on pulls the tilt, and so gravity, to its own rotation in every step (16.8 here). The "hold 60 ticks, then return" rule holds only without one | CONFIRMED (T+D, and by measurement) |
| 1.8 | Hanging on a rope: areas do not change m (13.3 here) | CONFIRMED (T) |
| 5.2 | Moving edges (movers, characters): a point is also hit in the strip the edge has swept in this step, and is then moved to the edge's new line, possibly inward. Exact rule in 15.1 here | CONFIRMED (T) |
| 5.2 | Soft surfaces: points are tested against the new line only, the centre against the swept strip; together with the 1 u offset and the 2.5 R limit this throws a blob when the surface slows below 1 u per step (4.1.1 here) | CONFIRMED (T), course DERIVED |
| 4.7 | Quarrel: the two blobs take turns speaking; it ends when one of them begins its third turn, or goes on with the stored chance (1% in the opening scenes, about 50% otherwise). Course in 16.9 here | CONFIRMED (T) |
| 4.2, 5 | Blob groups out of reach of the main group for 600 ticks are deleted (11.1 here) | CONFIRMED (T) |
| whole spec | Objects are only stepped while their box is on screen (1.7 here) | CONFIRMED (T+D) |
| 4.6 | Hazard push direction (away from the hazard's centre) is now CONFIRMED (T). The strays' push is double the remainder's, as stated | CONFIRMED (T) |
| 4.4, 4.6 | Missing rule: strays vanish after 301 ticks | CONFIRMED (T) |
| 3.3 | On trampolines, oneways and jumpbodies the jump is replaced by a launch that ignores the charge (4.2) | CONFIRMED (T+D) |
| 6.3 | Group +28 is the contact output list. +16 marks non-bouncy groups on jumpbody meshes. +20 is 0 and +24 is -100000 in object meshes | CONFIRMED (T+D) |
| 6.6 | Mirrored objects need no special case: their stored outlines are already reversed, so after the transform solid is on the right as usual (checked on all 58 mirrored meshes) | CONFIRMED (T+D) |
| 6.6 | For animated nodes the tracks **replace** pos, rotZ and scale, also at time 0 | CONFIRMED (T) |
| 6.6 | `edit_collision` nodes are ignored by the game | CONFIRMED (T) |
| 6.6 | The collision layout of jelly objects (type 48) is in 4.6 here | CONFIRMED (T+D) |

---

## 15. Characters
Labels apply to each section as a whole unless marked. "Stages" = how many of the 40 stages contain the type. All characters below **think every step, on screen or not**; where drawing and movement stop off screen, it is said. Sizes and times come from the shipped text files and the model data. *World up* means (0, 1), except in stage 5-8 (11.4).

### 15.1 chuppa (9 stages): catches a blob, swings it and shoots it
CONFIRMED (T+D)

**Shape.** Standing position = pos, snapped every step to the ground within 5 u above or below. Two solid parts, relative to the standing point, for a chuppa facing right (mirror x when it faces left):
- *body*, closed outline at body angle 0: (15.6, 34.9), (18.3, 27.3), (15.1, 15.3), (8.2, 9.6), (-1.3, 8.1), (-11.4, 12.7), (-14.2, 20.4), (-11.9, 27.7), (-4.6, 34.0), (6.3, 37.5). It turns about (-1.4, 9.8) by the body angle (below; positive = up and over, backwards). **Only touching this part starts a catch.** (Corrected: the outline given earlier was that of angle 0.12 rad.)
- *foot*: box (-8.5, -3.2) to (4.9, 20.2), and a second box (-4.4, -0.4) to (4.4, 17.8). Plain solid, no turning. The second box is shifted backwards by 13 u x the lean b (below) while b is positive. (Corrected: it is not fixed to the place of loading.)
- All solid parts move with the standing point, **also up and down in the hop of phase 1**.

**Touch.** When a normal blob that nothing else holds touches the body part while no other blob is being handled:
- every point gains **7.0 u/step** along the unit vector of K, the sum of this blob's contact corrections **made so far in this step**. It is applied at the very first point that hits the body part, inside the collision stage, before the other points are tested. This part is tested before movers and terrain, so K is in practice the correction of **that one point** (plus contacts with the foot edges, a cball or a stray handled just before).
  - *Sign.* The correction leads from the point to its projection on the edge's **new** line. It points out of the body when the point lies beyond that line, and **into the body when the point is still on the outer side of it**. The second case is possible because a moving edge is tested with the strip it swept in this step: when (sum of the displacements of the edge's two ends) . (point - previous centroid) is 0 or negative, the point counts as hit if the point itself or the previous centroid lies in the four-cornered area between the old and the new edge, or if the line between them crosses a diagonal of that area. A point in the strip that the edge has just left (an edge sliding sideways or turning away) is therefore hit and pulled inward. In the other case (product positive) the normal crossing test with the new edge applies, and the correction always points outward. CONFIRMED (T); that this explains your 3 inward cases of 11 is LIKELY.
  - Existing velocity stays. The knock happens once, at the start of the catch; it is fixed and has nothing to do with `power`.
- the blob now belongs to the chuppa: it cannot jump, idle or be taken by others, and its spring multiplier m is 20 (PHYSICS_SPEC 1.8) until release.

**Sequence** (ticks)

| Phase | Length | What happens |
|---|---|---|
| 1 hop | 20 | the chuppa hops on the spot: nothing for 5 ticks, then 0.7 u up per tick for 7 ticks (4.9 u), then 0.7 u down for 7 ticks. The blob flies on freely |
| 2 turn | 44 | in every step it faces the side on which the blob's centroid is, and its lean follows the blob (below) |
| 3 suck | until caught, at most 420 | one ring point (the one that was nearest to the mouth at the touch) moves toward the mouth by 1 u per step (N = 8), 2 u (N = 16) or 4 u (N = 32); added to the current position, so it also builds up velocity. **The blob has no gravity meanwhile.** Nothing is drawn through walls on purpose: normal collisions go on |
| caught | | when the nearest ring point is within 1.73 u of the mouth. **out_hit fires now.** If 420 ticks pass first, the blob is released where it is, with its velocity, and nothing fires |
| 4 swing | at most 454 steps | the blob is fixed to the mouth as a rigid ring at its rest shape, with no velocity; it cannot split or merge. The angle a starts at its value when caught and goes up to 2.269 rad (130 degrees), down to 0, up and down again at 0.02 rad per step |
| 5 shot | 1 | when a is back at 0 for the second time, **or at once when the player releases a jump**. out_shot fires; on the next step every point gains `power` u/step along the mouth direction, and the blob is free |

- **Shot speed = `power`, the same for every size**: 11.0 in 34 of 38 nodes, else 12, 13, 14 or 19.
- **Direction.** Body angle b = a - 0.403 rad, counted from facing forward toward up and over. Facing right, the mouth points at 4 degrees above horizontal for a = 0 and turns with it: direction angle above horizontal = 4 degrees + a, so 4 to 134 degrees. Facing left: mirrored. Without player input the shot goes forward at 4 degrees.
- **Lean b in phases 2 and 3**, worked out in every step: target = arcsin(dy / d) if dy is positive, otherwise 0, with d = distance from the mouth to the caught ring point (the one nearest to the mouth at the touch) and dy = how far that point is above the mouth. b moves toward the target by at most **0.02 rad per step**. So b stays between 0 and 1.571. The horizontal side plays no part in it.
  - At the start of phase 1 and of phase 2 b makes one such step toward 0. During the hop it is kept.
  - It keeps following all through phase 3; only the facing is fixed from then on.
  - *Body angle* (turning of the solid body) = b - e. In phase 1 and before, e = 0. During phase 2 e runs through -0.13 (tick 4), -0.21 (10 to 12), -0.15 (18), 0.03 (24), 0.20 (28), 0.35 (34), 0.40 (40 to 44), and is 0.403 in phase 3. At the catch a starts with the value of b, and the body angle is a - 0.403: there is no jump.
- Mouth position relative to the standing point, facing right, for a (phase 4) or b (phase 3): (34.2, 23.3) at 0, (23.4, 38.7) at 0.5, (6.5, 47.1) at 1, (-12.3, 46.3) at 1.5, (-34.6, 28.4) at 2.269; it turns about the point (-1.4, 9.8) (in phase 3 with up to 1 u of animation sway). At the start of phase 2 (e = 0) it is at (26.1, 36.2) for b = 0.
- Large blobs are treated like small ones, except for the suction in phase 3. Only one blob at a time; others just bump against the solid parts.
- **No cooldown**: after the release the next touch counts at once.

**Otherwise** it walks at 0.1 u per step between the sides of `bounding_box` for 180 to 299 ticks, then stands for 120 ticks (49%) or sings for 300 ticks (51%), and so on. At a side it hops for 15 ticks and turns round. A jump release makes it pause for 40 ticks. Its body leans with the tilt: the lean goes to the tilt angle by at most 0.02 rad per step, so that its axis stays parallel to gravity.
At the start of the level it faces **right**. No stored property changes that.
Off screen it does not move unless it is handling a blob. out_hit and out_shot drive the camera in the one place they are used.

### 15.2 ojya (3 hits) and ojyajya (5 hits): big biters
CONFIRMED (T+D). Nodes: ojya 7, ojyajya 1. Same behaviour as mojya (12.3) with these differences. Ball of radius 13 u.

Values by the node's `level` (0 to 3; ojya 0, 1 or 2, ojyajya 3):

| level | 0 | 1 | 2 | 3 |
|---|---|---|---|---|
| speed needed for a hit (u/step) | 1.0 | 1.3 | 1.7 | 2.0 |
| chase speed | 1.0 | 2.0 | 3.0 | 4.0 |
| speed to the last seen point | 0.75 | 1.5 | 2.25 | 3.0 |
| roaming speed | 0.5 | 1.0 | 1.5 | 2.0 |
| roaming before sleep (steps) | 200 | 300 | 400 | 500 |
| sleep (steps, random) | 300 to 599 | 250 to 499 | 200 to 399 | 100 to 299 |
| dazed after a knock (steps) | 300 | 240 | 180 | 120 |

- Same at all levels: sight 350 u, +/- a quarter turn (so a half-turn cone); hit range 8 u; return speed 1.0; sway as mojya.
- **It sleeps.** Roaming, then asleep (blind, stands still) for the random time + 60, waking 30, looking round 160, roaming again.
- **Bite:** takes **max(1, floor(n / 4)) units** instead of 1, at step 106, deleted at step 270. It does not lift the blob.
- **Two-stage fight.**
  1. *Knock:* rule as for mojya with the values above, but the blob's velocity is first multiplied by n / 4 if n < 4. The blob stops dead; the enemy flies off with **twice** the blob's velocity (per step v = 0.94 v + gravity), and bounces like a mojya. This costs it nothing yet.
  2. From the 30th step on, at the first floor contact (or after 301 steps) it lies *dazed* for the time in the table.
  3. *Hit:* while it is dazed, any normal blob within range with relative speed above the needed one hits it; the approach direction does not matter. For n < 4 the blob's velocity is multiplied by 0.5 + (n - 1) / 6. The blob stops and is pushed off by min(1, 0.3 x its speed) u/step.
  4. Each hit takes one of its 3 (ojyajya 5) lives and lowers `level` by 1 (not below 0), so it gets slower. It stands up for 128 steps and roams again. **At the last life out_died fires** and it is gone.
  - If the dazed time runs out without a hit, it stands up with all its lives.

### 15.3 kojya (9 stages counted with the two above): clings to blobs
CONFIRMED (T+D). No solid shape, no damage.
- *Floating:* drifts inside a circle of 2.0 u around its place, at up to 0.2 u per step.
- *Clinging:* a normal blob that nothing else holds touches its circle of **2.0 u** (rule 10.1). It then sits on the nearest ring point and moves with it.
  - Each step, if it sits lower than the centroid, that point's current position gains **0.55 u along the (tilted) gravity direction**.
  - **The blob's jump strength is multiplied by 0.6** (once, however many cling).
  - From the fifth kojya on one blob, new ones sit inside the body and do not pull; they count for the jump only.
- *Shaken off* when the blob is wet: touching the surface of water or inside it, in a `kawa` with `water` set or a `toppu` with `fountain` set. It is thrown off and is gone for good after 60 to 119 ticks; 30 points.
- When the blob splits, merges, grows or is hurt (its body is replaced), the kojya lets go, floats at that spot and can cling again at once.

### 15.4 kerakera (5 stages): laughing face that throws blobs up
CONFIRMED (T+D). No damage, no inputs or outputs.
- *Trigger line:* straight, 26 u long, centred 12.0 u above pos, level (rotZ is 0 everywhere). A normal blob triggers it whenever the line from its previous centroid to one of its ring points crosses it from above. This is tested **every step**, so it repeats as long as it is crossed.
- On each trigger all points gain a random velocity: **up 4.0 to 5.0, sideways -1.5 to +1.5 u/step** (evenly distributed, added to the existing velocity).
- 0.1 u below the line lies an ordinary solid, one-sided segment of the same length.
- The blob becomes **tickled for 301 ticks** (about 5 s). During that time it cannot be controlled (no jump); tilt gravity still acts. In every step in which it had ground contact in the step before, all points gain 2.05 u/step along the contact normal (0.75 x J_b) and 1.0 u/step sideways to gravity, left or right at random. **Every new trigger starts the 301 ticks again.** CONFIRMED (T) (corrected; earlier: LIKELY no restart).
  - *In the air* (no contact in the step before: |K|^2 at most 0.0001) it is squashed anew in every step, from the second step after a throw on. With C the stored centroid of the step before, point i is put at distance R(n) + a cos(i x 90 degrees) from C, keeping its direction; a is one random number per step, evenly distributed in **-2.0 to +2.0 u**, the same for every size and N. The previous position moves by the same amount, so no velocity is added. CONFIRMED (T, and by measurement).
- The face laughs for 60 ticks after a trigger (picture only).

### 15.5 unfuku (10 stages): swallows blobs and spits them out in another colour
CONFIRMED (T+D). Units are kept.

**Solid shape** (around pos): (8.6, -1.0), (-9.2, -1.0), (-5.1, 17.8), (-3.9, 19.1), (3.3, 19.1), (4.6, 17.8).

| State | Ticks | What happens |
|---|---|---|
| waiting | | A normal, free blob touches the solid shape: it gains 3.0 u/step along its contact normal, and the next state starts |
| opening | 30 | |
| sucking | at most 300 | At the start **every** normal free blob whose centroid is within **150 u** of the point (0, 10) above pos is caught (up to 20; blobs that are just growing are left out). From the next step on the pull below acts. Caught blobs have no gravity, **pass through all walls**, and cannot split, merge or jump. Within 2.0 u of the point a blob counts as swallowed. When all are swallowed the next state starts at once. After 300 ticks, blobs that have not arrived are released where they are |
| chewing | 240 | in every step all points of the swallowed blobs, current and previous, are put 20 u above pos, so they are a single point; invisible |
| spitting | 30 per shot | one shot every 30 ticks, the last one caught first |
| pause | 60 | then waiting again. A new touch is needed |

**The pull, per step** (corrected; CONFIRMED (T), and a rebuild of these rules gives your speeds within 0.2 u/step, the peak within 0.05: 1.05, 1.53, 2.03, 2.38, 2.51, 2.43, 2.17, 1.86, 1.6, 1.4, 1.2, 1.0):
1. The blob's own step runs as always: integration with d = 0.975, but gravity 0, then the spring pass **with the normal rest lengths and stiffnesses** (nothing shrinks in the springs).
2. Let C = the stored centroid, that is, the one of the **step before** (it does not contain the move of item 1), G = the point (0, 10) above pos, D = |G - C|.
3. If D is 2.0 or less: all points, current and previous, are put on G. The blob is swallowed.
4. Otherwise every point is first put **on a circle around C**: current position = C + (unit direction from C to the point) x f x R(n), with **f = (D - 2) / 20, limited to 0 to 1**. So the size shrinks with the distance from 22 u on, not with time.
5. Then every current position moves **1.0 u** along the unit vector from C to G. Constant, independent of distance and size.
6. The previous positions are not touched, so items 4 and 5 both become velocity.
7. No collisions, no anti-collapse and no anti-stretch limit in this step; the centroid is worked out anew at the end.
- There is no extra damping. The behaviour you measured comes from item 4: the points that have run ahead are pulled back to the circle around the old centroid, which takes away about half of the speed, and the shrinking circle (with the normal springs pushing against it) adds some.
- While D is above 22 u the blob is forced into an exact circle of radius R(n) in every step.

- If nothing arrives it goes back to waiting.
- **Shot:** each blob is replaced by a new one of the same size (or, with `locosplit`, by its n single units, one per shot) at the holding point (0, 20) above pos, starting at 10% of its scale. All points get one velocity:
  - speed: random from powermin to powermax (u/step);
  - direction: 45 degrees above horizontal, plus a random angle of up to +/-45 x shotrange degrees. To the right for shotdir 0, left for 1, either side at random for 2 (51% right).
- **Colour** (blob kind): `locotype` 0 to 5; -1 = a random one different from the old.

| Property | Values |
|---|---|
| locotype | -1 (12 nodes), 2 (4), 3 (3) |
| shotdir | 0 (13), 1 (5), 2 (1) |
| shotrange | 0 to 0.6, mostly 0.3 |
| powermin / powermax | 2 to 15 / 4 to 15, mostly 3 / 5 |
| locosplit | set in 4 of 19 |

### 15.6 musukusu (6 stages): hides in the ground and bites
CONFIRMED (T+D)
- `pop_line`: points (x, y) relative to pos, usually (-40, 0) and (40, 0). It comes up at one of these points, chosen at random each time (the points themselves, not places between).
- **Solid parts when fully up**, relative to the point: side box (-6.3, -0.4) to (6.3, 11.5); top plate (-4.3, 15.0) to (4.3, 17.1). While it is down both are 26 u lower, under the ground.

| State | Ticks | What happens |
|---|---|---|
| 1 chooses a place | 60 | dust at the new point |
| 2 lies in wait | 120 to 239 | **a normal blob whose centroid comes within 15 u + R(n) of the point is bitten at once** |
| 3 looks out | 108 | rises within 12 ticks, stays up 78, goes back to 1. Touching the side: bitten. Touching the top: killed, if the blob is faster than 1.0 u/step, otherwise nothing |

- Any touch of either part in state 3 (and in the bite) also throws the blob off with 4.0 u/step along its contact normal.
- **Bite:** 1 unit is torn off at once and kept; the rest is a free new body of n - 1. Then:
  - 72 ticks: rises holding the unit 25 u above the point; 300 ticks: holds it, waving; 90 ticks: swallows it. **Then the unit is deleted.** 128 ticks more and it starts again at 1.
  - *Rescue:* from 30 ticks into the 300 on, if another blob touches either part faster than 1.0 u/step, it dies and the unit is free again, as a normal blob of n = 1.
- **Death:** one hit. 100 points, the solid parts disappear, out_died (connected nowhere).

### 15.7 gamumut (3 stages): blows blobs away
CONFIRMED (T+D). Takes no units.
- It starts facing **left**; no stored property changes that.
- *Solid parts* around its position, **for facing left** (mirrored when facing right; corrected, it was the wrong way round): head (11.4, 13.3), (-12.2, 13.3), (-11.2, 17.0), (-7.0, 21.2), (8.6, 20.6), (10.7, 17.0); legs (5.9, 14.8), (1.8, 0.5), (-2.0, 0.5), (-7.1, 13.2), (3.0, 21.1). On top of the head lies the *weak strip* from (-7.0, 21.3) to (8.6, 20.6), 0.4 u thick, elastic like a hana (share 0.2 sqrt(n)).
- Stands 180 to 359 ticks, walks 180 to 359 ticks at 0.1 u per step (turns at the sides of `bounding_box`, and at random with chance 1 in 1000 per step).
- **Attack:** when a blob's centroid is within 80 u of its mouth and within +/-27 degrees of the way it faces (walls do not matter): it stops for 45 ticks, then blows for 34 ticks. At the 8th of these, every blob that is still in that area gains **5.0 u/step away (world x) and 1.0 up**, and **starts its split wind-up** (PHYSICS_SPEC 4.3). Mouth = 8.0 u above its position, 4.0 u behind its centre.
- **Defeat:** a normal free blob touches the weak strip, at any speed, unless it is just blowing. The blob gains 4.0 u/step along its contact normal. out_died fires at once, the solid parts go, and it vanishes after 28 + 60 ticks (100 points).

### 15.8 capricho (3 stages): trap plant with a bait fruit
CONFIRMED (T+D). No inputs or outputs.
- *Stalk.* Everything hangs on a stalk with four joints at heights 0, 8, 16 and 24 u above pos. Joint k (0 to 3) is displaced sideways by X_k = A sin(phi + k x 90 degrees); joint 0 always by 0. A = 1.0 u while waiting, **5.0 u** while a blob is caught and during the bite.
  - A counter c runs all the time from 60 down to 1, 1 per tick, and starts again at 60. Waiting: phi = 360 degrees x c / 30. Caught and bite: phi = 360 degrees x (1 - (c mod 30) / 30). So X_3 = -A cos(360 degrees x c / 30) in both cases: **the bait follows the same path before a catch, in phase, with 1/5 of the width**, and its amplitude jumps from 1 to 5 u at the catch. A catch can begin at any phase.
- *Bait:* a circle of 5.0 u, centre (X_3, 29) above pos. A normal free blob that touches it (rule 10.1) is caught.
- *Caught, 180 ticks:* from the next step on the blob is a rigid ring at its rest shape. Let u = unit vector from joint 2 to joint 3, that is (X_3 - X_2, 8) / length. Then in every step **ring point 0 = joint 3 + 6.0 u x u**, and the ring is turned so that the direction from its centre to point 0 is u; the centre is R(n) below point 0 along -u. Current and previous positions are both set, so there is no velocity. **The same for every size.** CONFIRMED (T), and equal to your 15 measured values to 0.01 u. It cannot split or merge. **The third jump release in this time frees it**; it drops from rest.
- *Bite, 49 ticks:* otherwise the jaws rise out of the ground and shut. The blob goes on swaying in the same way for all 49 ticks. Then **max(1, floor(n / 4)) units are deleted** and the rest, a new body, gains **8.0 u/step straight up**. Jumping no longer helps.
- *Solid:* only the jaws. Open, they lie under the ground. Shut, they form a body from x -12 to 12, 51 u high (corners (-12.1, -0.8), (-8.5, 42.9), (-1.5, 51.2), (1.5, 51.2), (8.5, 42.9), (12.1, -0.8)). They rise during the 49 ticks and stay shut until about 160 ticks after the bite.
- The bait is back 323 ticks after a bite, 300 after an escape.

### 15.9 domingo (5 stages): runs away carrying an item
CONFIRMED (T+D). Harmless.
- It starts facing **left**; no stored property changes that.
- *Solid* relative to pos, for facing left (mirrored when facing right): (5.5, 3.1), (1.2, 1.1), (-3.3, 3.0), (-3.3, 19.8), (-1.6, 21.2), (3.4, 21.2), (5.6, 19.8). (Corrected: it was given 11.5 u too low. It is attached to the drawn body, not to pos.) A touching blob gains 2.0 u/step along its contact sum (as in 15.1, at the first touching point).
- Stands 120 ticks, walks 300 to 599 at 0.2 u per step between the sides of `movearea`. Sees blobs within 60 u and +/-45 degrees of the way it faces, from 10 u above its position; then, or when touched, it is *startled*.
- **Startled: a jump on the spot, 60 ticks.** It is an animation of the body: pos stays, there is no sideways motion and no physics, and **the solid part goes up and down with it**. Height above normal:

| Tick | 1 | 2 | 3 | 4 | 5 | 6 | 8 | 10 | 14 | 20 | 30 | 40 | 50 | 52 | 54 | 55 | 56 | 57 | 58 | 59 | 60 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Height (u) | 1.4 | 2.9 | 4.4 | 5.9 | 7.3 | 8.6 | 10.2 | 11.0 | 12.3 | 13.5 | 14.3 | 14.6 | 15.2 | 14.9 | 13.4 | 12.0 | 10.6 | 8.4 | 6.2 | 3.1 | 0 |

  So for about 45 ticks there is a gap of 11 to 16 u under it, and it comes down with up to 3.1 u per tick. It starts in the step after it has seen or felt the blob.
- *On landing* it turns round if it still sees a blob, or if it was not touched; it keeps its direction if it was touched by a blob it does not see. Then it runs for 600 ticks at 0.4 u per step, turning at the sides of `movearea`. Then it stands for 60 ticks, turning round every 14 ticks to look; seeing or feeling a blob startles it again.
- Outside the jump and the flight its pos is snapped to the ground.
- **A touch by a blob moving at 1.5 u/step or more knocks it off:** it flies away with the blob's velocity (x limited to +/-4, y made positive, + 2.0) and normal tilting gravity, and is gone when it meets terrain. After 5 ticks it drops its item, with the same velocity but x reversed. The item can then be picked up (radius as event_item, 10.1). It is a collectable for the mui-mui house, without effect on the stage. out_taken is connected nowhere.

### 15.10 putoragenyo (3 stages): tongue that can be grabbed
CONFIRMED (T+D) for the rules; the rope motion is that of 13.3
- The node carries a rope as in 13.3 (type "tongue"), with the same grabbing, sliding and swinging, but **with the differences below**. Home places: Q0 at (0, -10 sy), Q1 at (0, -30 sy), tip at (0, -110 sy) relative to pos, with sy = scale y (1.0, in one node 0.8); neighbours 20 sy apart. It hangs straight down at rest. Nothing else of it touches blobs.
- **Differences from the rope of 13.3**, all only while a blob hangs on it. CONFIRMED (T); a rebuild swings by itself by 6 to 21 u within the first 60 ticks, with no tilt (DERIVED):

| | Rope | Tongue |
|---|---|---|
| Gravity on the rope points | x 10 in every step | x 10 in every **second** step, x 1 in the others |
| In those same steps, before integration | nothing | the velocity of the points Q2 to Q5 is **doubled** (the previous positions are moved away) |
| Pull of the blob on a point K | (B - K) x n / 20, at most 1.0 | **(B - K) x n / 2, at most 10.0** |
| Share for the lower end of the held segment | s | 0 (no pull) |
| Gravity on the blob while it slides | x 3 | x 1 |
| Letting go | one jump release, velocity x 2.5 | see below, no velocity gain |

  The "second step" is counted from the loading of the level (even counter values), not from the grab. The doubling is what makes the tongue swing by itself: with the damping of 0.9 a deflection grows by 0.9 x 1.8 = 1.62 every two steps until the lengths, the bend limit and the blob hold it.
- A counter runs while a blob hangs on it, 1 per tick, and runs back by 4 per tick while nobody does. While it runs back, all lengths are multiplied by cos((pi/2) x counter / 120).
- From 60 to 120 the tongue is drawn in: all its lengths are multiplied by cos((pi/2)(t - 60) / 60), which pulls the blob up to the mouth.
- **At 120 ticks it bites: 1 unit is torn off**, swallowed within the next 124 ticks and **deleted at tick 244**. The rest (n - 1) falls free at the mouth as a new body at half size. While it chews, the tongue cannot be grabbed.
- **Letting go takes five jump releases** (corrected; CONFIRMED (T), please check in the game). After each of the first four the blob is free only for a moment: it has no lock against grabbing the same tongue, its mouth is still on it, and so it hangs again after 2 steps. (The counter loses about 4 to 8 ticks by that.) The fifth release lets go for good, with the 30-tick lock of 13.3. The blob keeps its velocity. Done before 120 ticks it costs no units.

### 15.11 ikarinyokki (3 stages): column that throws up what stands on it
CONFIRMED (T+D). Off screen the waiting animation stands still, nothing else is affected.
- *Solid:* a column. Outline at rest relative to pos: (-26.5, -116.2), (-26.5, 39.8), (-24.7, 46.5), (-17.9, 49.5), **(0.0, 47.8)**, (18.2, 49.7), (25.8, 47.3), (27.9, 40.2), (28.2, -116.6). So its top is **hollow**: a blob in the middle rests on 47.8, as you measured. (Corrected: 50.1 is the height of the trigger line, which is not solid.)
- *Trigger line:* level, from x -16.4 to 16.4, 50.1 u above pos at rest. It moves up and down with the column.
- **Trigger test: boxes, not touching.** In the collision stage of every step, a normal blob counts as "on top" as soon as the upright box of the search (PHYSICS_SPEC 5.2.1) overlaps the line's box: the box around its ring points now, its ring points at the start of the step **and its centroid of the step before**. The line's box covers its old and new height. Side and direction do not matter. So a blob that stands on the middle always triggers, and so does one that passes by the line inside these x values without touching the solid.
  - Your held blobs: 4.7 and 2.6 u above the line their own points do not reach it. LIKELY the last centroid or the positions at the start of the step did, in the step in which they were moved to the holding place from below.

| Step | Ticks | Height h of the whole solid and of the line, relative to rest |
|---|---|---|
| waiting | | bobs: h = 0.36 (1 - cos(360 degrees x t / 60)), so 0 to 0.72 |
| a blob is on top (test above): pause | 1 | as it was |
| crouching | 320 | 0 until tick 180, then table 1, ends at -36.6 (top 11.2) |
| if a blob was on top in the last collision stage: **up** | 40 | table 2 |
| back | 140 | from 79.4 down to 0, table 3 |
| if nobody was on top: back | 80 | from -36.6 up to 0, table 3 |

Heights are straight lines between the values given (samples every 2 ticks in the game). CONFIRMED (D).

*Table 1, crouching:*

| Tick | 180 | 182 | 184 to 186 | 188 | 190 | 194 | 198 | 202 | 206 | 210 | 214 | 218 | 222 | 226 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| h | 0 | -1.0 | 0 | -1.2 | -2.4 | -3.6 | -6.6 | -9.0 | -11.4 | -14.4 | -16.8 | -21.0 | -24.0 | -25.8 |

| Tick | 228 | 230 | 232 | 234 to 236 | 238 | 240 | 242 | 244 to 250 | 252 | 252 to 320 |
|---|---|---|---|---|---|---|---|---|---|---|
| h | -28.2 | -29.4 | -30.0 | -32.4 | -33.0 | -34.8 | -35.4 | -36.0 | -36.6 | trembles between -36.0 and -36.6 |

*Table 2, up:*

| Tick | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 16 | 20 | 24 | 28 | 34 | 40 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| h | -36.6 | -32.5 | -28.4 | -18.2 | -8.0 | 5.3 | 18.7 | 32.0 | 45.4 | 55.8 | 66.2 | 70.6 | 75.0 | 76.5 | 77.8 | 78.9 | 79.8 | 80.2 | 79.4 |

*Table 3, the two ways back:*

| Tick | 10 | 20 | 30 | 40 | 50 | 60 | 70 | 80 | 90 | 100 | 110 | 120 | 130 | 140 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| from above | 75.1 | 69.5 | 62.9 | 55.8 | 48.3 | 40.6 | 32.9 | 25.6 | 18.7 | 12.6 | 7.4 | 3.4 | 0.9 | 0 |
| from below | -34.3 | -28.3 | -20.4 | -11.9 | -4.5 | 0.1 | 0.9 | 0 | | | | | | |

- **Launch:** on tick 2 of "up" the blob on top gets the velocity (0, **13.0**) u/step exactly: its old velocity is dropped, and the 13.0 is also added to its position. Same for every size. Only one blob is launched this way (the last one found on top); others are just pushed by the solid column.
- The time from the first "on top" to the launch is therefore 323 ticks. Leaving the line's box before the end avoids it.

### 15.12 Song events: what moon, sun, kunamama, kunakuna, the singing nyokki and muimuisleep have in common
CONFIRMED (T+D) unless marked. The goal (11.2) uses the same machinery with a required number of 0.

1. *Start.* The centroid of a normal blob that is free enters `event_box`, and `gather_pos` is on screen. **out_start_event fires.** Not possible within 120 ticks after the last event of this kind ended.
2. *Gathering, at most 600 ticks.* Every blob in the level takes part. Each one first waits for 120 ticks (below). Then, **only if the level holds at least the required number of units**, it hops toward the box by itself, splits into single units once it is inside, and each unit takes a free place: rows of 8, 7 and 6 places, 10 u apart, 7 u between the rows, the middle of the first row at gather_pos. A unit is placed when its lowest point is within 3 u of a place.
3. *Cancelling.* **Tilting does not cancel**, neither held nor newly pressed (corrected). The event ends at once when, in any step of it: a jump is released; or gather is held (button down for 12 ticks or more); or the button is tapped (the split tap); or the same tilt button has been pressed **five times within 60 ticks**, without the other one held. This also holds for the goal (11.2). All blobs are free where they are.
   - *The waiting, 120 ticks:* gravity (with the tilt), friction and collisions act as always; **nothing holds the blob still**. It only goes over to the cycle of PHYSICS_SPEC 4.7 without the hop: phase A, righting push 0.05, for W = 60 ticks; then planting is tried in every step, and once it succeeds (a lower point pushed out of a surface within 45 degrees of the tilted up) the planted points are held exactly in place until the end of the wait. Over the whole time a second righting push of 0.1 is added in every step. So it creeps and sways for the first 60 ticks, and afterwards the body still sways on its planted feet. CONFIRMED (T)
   - The wait is longer than 120 ticks if the "found it" voice is still playing. If the level holds too few units it lasts until the event ends.
4. *Check*, as soon as every body is placed, otherwise after 600 ticks: the number of normal bodies on screen must be at least the required number.
   - Too few: the event ends like a cancelled one.
   - Enough: **out_start fires.** (In every placement this also switches the player's control off.)
5. The blobs sing for 300 ticks or until the end of the jingle, if one is playing (at most 1,800 ticks).
6. **out_finish_event fires whenever the event ends: after success, after failure and after cancelling.** The stages guard it with a `switch` that out_start turns on.
7. Independently of 5, the character goes through its own animation from out_start on. During it out_item, at its end out_clear. It does this only once; the event cannot be started again.
- No units are lost. They stay split.

| Type | Units needed | Ticks from out_start to out_item | to out_clear | (*) |
|---|---|---|---|---|
| moon | 15 | 664 | 684 | 0 |
| sun | 15 | 718 | 738 | 0 to 230 |
| kunamama | 10 | 641 | 756 | 0 |
| konyokki | 5 | 678 | 768 | 0 to 300 |
| kabenyokki | 10 | (none) | 640 | 0 to 220 |
| nenyokki | 10 | (none) | 874 | 0 to 220 |
| muimuisleep | 5 | 684 (with out_get) | 684 | 0 to 196 |
| kunakuna | 10 | (none) | see 15.14 | |

(*) add this: the rest of the idle animation that is running at that moment.

- in_event_off takes the event_box of kabenyokki (and of goalevent) out of use, in_event_on puts it back. Both act only while the node is on screen (1.7). A tutorialmuimui uses them (16.4).

### 15.13 Their bodies
CONFIRMED (T+D)
- **moon, sun, konyokki, muimuisleep**: not solid. Nothing else touches blobs.
- **kunamama** (8 stages): solid box 30 x 26 u around pos. Otherwise nothing.
- **kabenyokki** (8 stages): **a wall that opens the way.** Solid outline: (-27.5, -1.9), (-27.5, 83.3), (-24.2, 87.1), (22.1, 87.1), (25.9, 83.3), (27.7, -1.9); exact values in 18.3. At out_clear it starts to sink straight down, 1.59 u per tick for 80 ticks (127 u), and stays there.
- **nenyokki** (2 stages): **a lying body that blocks the way.** Solid outline while asleep: x -116 to 18, y -4 to 45 (corners in order: (18.3, -4.2), (-26.0, 0.2), (-114.8, -0.7), (-115.3, 8.9), (-114.9, 21.8), (-116.1, 34.2), (-113.9, 42.3), (-103.8, 43.6), (-26.6, 44.7), (-13.5, 42.4), (-0.2, 35.3), (11.8, 21.6), (17.0, 4.8)). 680 ticks after out_start (plus (*)) it gets up: from tick 85 to 146 of this 194-tick movement it turns clockwise by 90 degrees about the point (-27, 0), then sinks by 121 u until tick 194. out_clear fires then.
- **muimuisleep** (13 stages): the third mui-mui of a stage (muimui_no 3 everywhere). On success it is marked as found. **If it was already found in the save data, out_got fires on the first step on screen instead**; the same song event is still possible and then gives out_clear, out_item and out_get after exactly 684 ticks.

### 15.14 kunakuna (4 stages): five floating balls that become a ferry
CONFIRMED (T+D) unless marked
- Before the song event the five float at random places inside `init_box`. LIKELY without importance for play.
- After the event (10 units): 150 to 200 ticks of cheering and a short animation, then each flies at 0.7 u per step to its place in a row centred on pos. When all are there **out_clear fires** and the ferry is ready.
- *Ferry:* five solid bodies side by side, centres 13.3 u apart, hanging 0, 3.5, 7, 3.5, 0 u below the level of pos. Each has the outline (5.2, 7.4), (8.5, 3.7), (8.5, -4.5), (5.2, -7.3), (-5.3, -7.4), (-8.5, -4.6), (-8.5, 3.7), (-5.3, 7.4) around its centre (corrected; exact values in 18.3). So it is about 70 u wide.
- *Rider line:* level, 6.2 u above pos, 50 u long, centred. A normal blob whose ring crosses it from above counts as a rider.
- It waits at pos. After a rider has been there for **more than 60 ticks without a break** it sets off: along `path` (points relative to pos) from the first to the last point, in straight lines at **0.7 u per step**.
- If nobody rides for more than 60 ticks it turns round and goes back point by point, then waits again.
- At the last point it fades out within 60 ticks and its solid parts are gone for good.

### 15.15 kocchi (6 stages): "this way" zone
CONFIRMED (T+D)
- Zone as in 7.1: `rotrect` with the R(n) rule. in_on / in_off / startoff as usual.
- A normal blob inside goes over to hopping by itself toward `direction` (an angle counted from up, counter-clockwise: -pi/2 = right, pi/2 = left). This replaces its ordinary behaviour at once, also while the player is steering; tilt keeps acting on the body. It ends when the blob leaves the zone or gets a hard knock (PHYSICS_SPEC 4.7).
- Hops: the rule of PHYSICS_SPEC 4.7 with W = 60, P = 0, h = 5 x (the direction's sideways part, seen with the current tilt, rounded toward 0), r random from 0.417 to 0.583.
- `strength` (0 or 0.6): I found no use of it.

### 15.16 Only pictures or sounds
CONFIRMED (T+D)
- **nyokkieye** (46 nodes): eyes that follow a blob within `range` 150 u. Picture only.
- **sd_nyokki, sd_hoho, sd_togecchi**: sound tables, no behaviour.
- **domingoitem**: see 15.9.

---

## 16. Signals and stage logic, second part
Types that matter for play first. "Stages" and node counts refer to the 40 stages.

### 16.1 stay_area (32 stages, 112 nodes) and mui_area (2, 3, and one in the template of every hidden Mui Mui)
CONFIRMED (T+D)
- Zone: `stay_box`, transformed live by the node and its parent, then its upright enclosing box. A normal blob is inside when its centroid is. in_on / in_off / startoff as usual. On screen only (1.7).
- **No force, but it changes the blob's behaviour state** (PHYSICS_SPEC 4.7) as long as the blob is inside, at once, also while the player steers:
  - normal case (`stand` = 0): the blob **stays in ordinary behaviour and never starts to idle**: no standing hops, wandering or quarrels, however long it rests there. If it was idle it stops.
  - `stand` = 1 (5% of the nodes, and all mui_area): the blob goes over to *fidgeting* at once, on the ground or in the air, as soon as it is in ordinary behaviour or idle (not while gathering or held). It has no rolling assist and takes no stiffness areas, and never hops. Gravity, friction and collisions act as always. What happens then depends on the node (corrected; CONFIRMED (T)):

| | stay_area with `stand` = 1 | **mui_area** |
|---|---|---|
| First step, only if the blob comes from ordinary behaviour, is supported and more than 11.5 degrees off upright | the top points (index below N/4 or above 3N/4) gain once 4.0 u/step along the tilted up | the same |
| Righting push (PHYSICS_SPEC 4.7) in every step | 0.1, and 0.05 more during phase A | **0.1 x s only**, with s = sin of the hair's angle from up (2 - s beyond 90 degrees) |
| Planting | after the wait W (60 ticks if it was idle before, otherwise LIKELY 0), tried in every step; then held | **none at all, at any time** |

  - So under a mui_area the blob is never pinned. On a slope it creeps as friction allows, and it rights itself slowly, because the push shrinks with the angle: 0.02 u/step at 13 degrees, 0.007 at 4. This is what you measured. The difference comes only from mui_area having a point to look at (`mui_pos`): a blob that looks at something is not planted.
  - *End:* after in_off (or when the blob leaves the box) it goes back to ordinary behaviour in the next step, once the voice clip that began with the state has ended. A hard knock (PHYSICS_SPEC 4.7) ends it at once after in_off. While the area is on, nothing of this ends it. A blob under a stay_area then draws a normal idle activity instead.
- `scared` is 0 everywhere.
- Most of them sit on movers and rolling platforms, where an idle hop would be a nuisance.

### 16.2 group_range_change (33 stages, 67 nodes)
CONFIRMED (T+D)
- in_start: join distance = `group_in_range`, leave distance = `group_in_range` + 100. They move there by 1 u per tick, or at once with `immediate`. in_stop: back to 250 and 350.
- Effects: the camera target (SCENERY_SPEC) and **which blobs count as left behind (11.1)**. Values 150 to 3,000, mostly 300 to 1,000. A value below 250 makes it stricter.

### 16.3 pick_area (4 stages: 1-7, 1-8, 4-8, 5-5; 17 nodes): hand that holds a blob
CONFIRMED (T+D)
- Zone: `pick_box`, transformed live by the node and its (usually moving) parent, then its upright enclosing box; mostly 40 x 40 u x scale.
- While on and holding nothing: as soon as a ring point of a normal, free blob is inside the box, the area takes that blob. With several points inside, the one nearest to the middle is used. Only one blob at a time.
- While held: **in every step, before the blobs move, that ring point's current position is set to the middle of the box.** Its previous position is left alone, so the point carries the area's motion as velocity, and the rest of the body hangs from it by its springs, with normal gravity and collisions. The blob cannot jump, idle or be taken by others.
- Release: in_off, or when the blob is replaced (split, merge, growth, damage). It keeps the velocity it has.
- in_on / in_off / startoff. Works on screen only. In 1-7, 1-8 and 4-8 `delay` nodes switch it on and off in time with a moving arm; in 5-5 eight of them are always on.

### 16.4 tutorialmuimui (7 stages, 17 nodes): guide that waits for an action
CONFIRMED (T+D) unless marked
1. in_start: if this stage has been completed before (a best time is stored for it), or in_clear has come earlier, **out_finish fires at once** and nothing else happens.
2. Otherwise it waits `delay` / 30 s (1 to 13 s). Except for condition 0 the time starts again whenever the player already does what is asked.
3. **out_start fires**, the guide appears, 146 ticks long. With condition 0 **all player input is blocked** from here until the end.
4. It then waits for the action, once per text page:

| condition | Action |
|---|---|
| 0 | any button pressed |
| 1 | a tilt button held |
| 2 | both tilt buttons held |
| 3 | no blob of size 2 or more is left (split) |
| 4 | fewer than 2 bodies, or fewer bodies than at out_start (merge) |

5. 20 ticks later **out_finish fires**. in_finish ends it early in the same way.
- Wiring that matters: out_start switches the goal (or a kabenyokki) off, out_finish switches it on again; out_finish also turns on kocchi zones.

### 16.5 hint (33 stages, 57 nodes)
CONFIRMED (T+D)
- `hint_box`: upright enclosing box; a normal blob inside (centroid) becomes **curious** about the node's pos, like one near a berry or a bush (within 50 u). No outputs.
- *Curious* is a behaviour state that replaces ordinary behaviour at once: the blob only looks there, its body moves as before. So it has **no rolling assist, and stiffness areas do not act on it**. When it has been nearly still (60 ticks for a hint without `move`, else 30) it starts the cycle of PHYSICS_SPEC 4.7; toward berries, bushes and hints with `move` = 1 (7 of 101 nodes) it hops, for other hints it stays planted.
- It lasts until something stronger takes the blob (jump release, hard collision states, being held, eating, a split), or until the berry is eaten or the hint switched off. Distance alone does not end it.

### 16.6 Control, variables and the opening scene
CONFIRMED (T+D) unless marked
- **sousa** (39 stages, 73 nodes). in_stop: player control off; in_start: control on. The **first** in_start of a stage does not switch control on: it starts the stage itself (the first blob appears and the clock runs). Control off means exactly:
  - jump charge is cleared, gather and jump are ignored, and a held gather ends;
  - tilt behaves as if the buttons were released: it stays for 60 ticks and then returns to 0 (PHYSICS_SPEC 2). **If a fixed_camera or anim_camera is on at the same time, it returns much faster: 16.8.**
- **varset_b, varclear_b, varset_i**: in_set writes `value` into a named variable. In the 40 stages only `bKaiwa` and `yorokobu` are written, both in the opening scene (16.9). `bKaiwa` is true while any blob is in the talk of 16.9; the game works it out anew in every step, so the written 0 has no lasting effect. Writing n into `yorokobu` (joy) makes every blob do one hop of joy.
- **vartracktrue_b** (5 stages): from in_start to in_stop it compares the variable with `value` every tick. The first comparison fires out_starttrue or out_startfalse, every later change out_true or out_false. Used once per stage: out_false when the conversation ends.
- **vartrue_b** (1-1 only): in_check fires out_true if the stage was cleared before, else out_false. out_false starts the first tutorial guide; out_true goes on without it.
- **Opening scene** in 2-1, 2-6, 3-3, 3-8 and 4-5: see 16.9. For an engine without this scene: do not fire out_demo. (Corrected: it is the *first* blob, the old character, that is deleted at the end, not the second one.)

### 16.7 No influence on play
CONFIRMED (T+D)
- **stageend** (in 5-8; elsewhere inside the goal template): in_start leaves the stage. **stagefailed**: no node of this type exists; failing is built in (11.1).
- **shukuhou** (inside the goal template): five jumping mui-mui; after `delay` seconds each fires out_start, which only plays a sound. out_finish is connected nowhere.
- **fall_symbol** (38 stages), **nyokkieye**, **chaseeye**, **pfx_emitter**, **box_emitter**: pictures.
- **dbgmessage** (37 stages): has only an input. It passes nothing on.
- **frontanim**, **frontplus**: pictures in front of the stage; their out_start / out_finish drive the intro and the fade in 5-8 (11.4).
- **locodata_***: lists of character data, no behaviour.

### 16.8 Fixed cameras pull the tilt back; the scene of a hidden Mui Mui
CONFIRMED (T+D); the curve agrees with the recording.

**Rule.** Gravity always follows the camera's roll exactly, and the roll is the tilt theta. While a fixed_camera or anim_camera has a weight w above 0, the blended roll is **written back into theta itself in every step**:

theta_new = theta + w x (theta_cam - theta)

- theta_cam = minus the world rotation of the camera node; 0 for every fixed_camera in the data.
- w is the blend weight of SCENERY_SPEC 5.5: w = (1 - cos(180 degrees x t / T)) / 2, with T = duration_start / 30 s, t counted from the step of in_start. Duration 0: w = 1 at once, so theta = theta_cam at once.
- Order in a step: buttons move theta by their 1 degree (if control is on), or the hold timer and the return work (if not); then this rule; then gravity is taken from the result.
- Because the rule works on its own result, the tilt falls much faster than w rises. With theta_cam = 0: theta after k steps = theta_0 x product of (1 - w) over these steps. For 30 degrees and T = 60 ticks (DERIVED; your table is the same one step later):

| k | 4 | 6 | 8 | 10 | 12 | 14 | 16 | 18 | 20 | 22 | 24 | 26 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| theta | 29.4 | 28.2 | 26.1 | 23.0 | 19.1 | 14.8 | 10.5 | 6.8 | 4.0 | 2.0 | 0.9 | 0.3 |

- sousa.in_stop and the letterbox play no part in it. The goal and the song events with a fixed camera level the world in the same way.
- *After in_stop* of the camera, w runs back to 0 over duration_stop with the same curve, and the rule goes on as long as w is above 0. So if the player holds a button during this time, each step gives theta = (theta + 1 degree) x (1 - w), and the tilt comes only slowly at first.

**The scene** (the template that holds the area_trigger of a hidden Mui Mui). Steps counted from its start:

| Step | What happens |
|---|---|
| 0 | area_trigger -> switch1kai: sousa.in_stop, mui_area.in_on, muimui.in_finish, fixed_camera.in_start (duration_start 30, so T = 60 ticks) and two sounds |
| same or next step | muimui: out_get fires, the leaving animation "muimui_jump_exit" starts. **Nothing delays it** (its `delay` is 0 everywhere, its first animation is over); only a Mui Mui off screen waits until it is on screen |
| about 157 | muimui.out_finish. The animation is 78 frames long = 156 ticks; by rounding the end is found in the 157th step (DERIVED). At the same moment fixed_camera.in_stop (duration_stop 30 = 60 ticks) and the `delay` of 10 (20 ticks) starts |
| about 177 to 180 | the delay ends: **sousa.in_start (control back) and mui_area.in_off** |

- All 230 Mui Mui use the same leaving animation.
- The tilt is 0 when control comes back, and w is still 0.7. With a button held from before (DERIVED), counted from out_finish:

| Steps after out_finish | 21 | 30 | 35 | 40 | 45 | 50 | 55 | 60 | 65 | 70 | 76 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| theta (degrees) | 0.3 | 0.9 | 1.5 | 2.4 | 3.8 | 6.1 | 9.7 | 14.5 | 19.5 | 24.5 | 30 |

### 16.9 The opening scenes of 2-1, 2-6, 3-3, 3-8 and 4-5
CONFIRMED (T+D) unless marked. All five are copies of one scene; times and places agree except where noted.

**When.** When the stage introduces a character and **has never been completed** (no best time stored in this save). It comes again at every start until the stage has been completed once, also after a failure. Otherwise the normal start runs. New characters: 2-1 pink, 2-6 blue, 3-3 red, 3-8 black, 4-5 green.

**Who.** *A* = the character the player used last, n = 1, created at the `start` marker as in a normal start. *B* = the new character, n = 1, created by petton_create. There is **no merge**: A is deleted at the end, and the player goes on with B alone.

**Places**, relative to the start marker (x, y):

| Thing | Place |
|---|---|
| A | (0, 0); falls about 225 u to the ground, about 93 ticks |
| B | (44.6, -235.6), on the ground; in 2-1 (68.7, -235.6) |
| stay_area (`stand` = 1) | x -167 to 275, y -275 to -167; in 2-1 24 u farther right |
| cball_detect_area | x -92.6 to 7.7, y -118.5 to 330; in 2-1 24 u farther right. It notes A as it falls through; B is never in it |
| kocchi 1, direction left | x 59.6 to 319.4, y -342.6 to -96.8 (plus the R(n) rule); in 2-1 24 u farther right |
| kocchi 2, direction right | x -294.4 to -34.6, same y; in 2-1 24 u farther right |

**Course.** T = the step in which out_demo fires, one step after the start. Ticks.

| Time | What happens |
|---|---|
| T | B appears. The normal START is suppressed (`stageready.in_stop`). stay_area on. Group distance 1,000 u at once. A camera ride starts with a cut: view 134 u wide, from (0, 13) straight down to (0, -214.5) in 96 ticks (2-1: to -241.7 in 108), keeping level with the falling A; then it blends back to the normal camera in 120 ticks |
| about T + 93 | A lands. Both stand still: the stay_area keeps them planted (16.1) |
| T + 120 | stay_area off. **The talk starts** (below): A with its nearest other blob within 100 u |
| T + 150 | from here the end of the talk is watched |
| E = end of the talk | both blobs do **one hop of joy**, straight up: all points + 1.8 u/step, the top points + 5.4, with the voice "ItemGetVG" and face clip 13. It happens once they are planted |
| E + 30 | both kocchi zones on: whoever stands outside the middle strip hops toward it, one hop every 72 ticks (15.15). The guide is started |
| E + 210 | the guide (a Mui Mui with a text) appears, 146 ticks |
| from E + 356 | it waits for **any button** (L, R or one of the four face buttons), without limit. P = the step of the press |
| P + 20 | the guide is done; group distance back to normal |
| P + 40 | the picture starts to fade to black, 60 ticks |
| P + 102 | in the dark **A is deleted** |
| P + 160 | fade in, 60 ticks |
| P + 222 | the START picture (108 ticks) with the voice. **In the same step the stage starts**: the clock runs and the player has control. kocchi zones off (in 2-6 only when the START picture ends) |

- **No button skips anything.** Before P + 222 the stage has not started, and all input except the press for the guide is ignored.
- The talk decides the length. With your talk of about 430 ticks in 2-6 the earliest START is about 1,130 ticks after T.
- The normal start, for comparison: 17.4.

**The talk.** It is the idle activity "quarrel" of PHYSICS_SPEC 4.7, used here on purpose. One blob is the *speaker*, the other the *listener*; both belong to the talk until it ends.
1. *Approach.* A hops toward B until the distance of the centres is below R(A) + R(B) + 5 u (15.4 u for two of n = 1) and A stands upright (within 11.5 degrees) and planted. The cycle is that of PHYSICS_SPEC 4.7 with W = 60 and P = a random 15 to 29, so one hop every 87 to 101 ticks. Each hop adds to all points: sideways toward B (distance in x) / (2N), at most a random 0.7 to 1.3 u/step, and 1.0 u/step up; the top points get 2.0 more upward. Below 10 u of distance in x the sideways part is 2 / (2N) away from B instead. Face clip 6.
2. *Speaking.* The speaker says one "TalkNorm" (one of 10 voices at random, in the character's own voice; samples of this group are 0.2 to 1.1 s long) with face clip 14, looking at the other. The listener stays planted, looks at the speaker, face clip 6. Both have the righting push of 0.1.
3. When the voice is over, the roles change.
4. Each blob counts its turns. When a blob begins its **third** turn, the talk ends instead (in 1 of 100 cases it goes on). So there are normally **four utterances: A, B, A, B**.
5. A hard knock (PHYSICS_SPEC 4.7) or the loss of a partner also ends it.
- If the two are more than 100 u apart at T + 120, no talk begins. Then the end is never reported and the scene does not go on; the places above prevent that.

**Your recordings.** 2-6 (talk between about 130 and 560) fits. In 2-1 the hops with a period of 72 and the standing from 187 to 730 fit the kocchi zones and the talk, but **a blob of size 2 and a count of 4 cannot come from this scene**, which has two units at most. Please check the colours and whether that save had 2-1 completed: without the scene it is a normal start.

---

## 17. Pictures over the stage, and the start of a stage

### 17.1 The three singing Mui Mui (muising)
CONFIRMED (T+D)

**They exist only while the stage's own song plays** (song type "voices" or "band", AUDIO_SPEC). When the *character theme* plays instead, the node is not created, so they never appear in that run. The theme ("col"_thema) plays
- in an opening scene (16.9), and
- in a stage that belongs to the current character, **every second time**, beginning with the first: the save remembers for each stage whether the theme came last time, and it is written when the stage is left.

| Character | Its stages |
|---|---|
| yellow | 1-2, 4-2, 5-2 |
| pink | 1-1, 2-1, 5-1 |
| blue | 2-6, 4-3, 5-5 |
| red | 2-5, 3-3, 4-1 |
| black | 1-8, 2-8, 3-8, 4-8 |
| green | 1-4, 2-4, 3-4, 4-5, 5-4 |

So with yellow in a fresh save 1-2 plays the theme. LIKELY this is why you never saw them there; in 1-8 and 5-8 yellow gets the stage song.

**Clips:** sing_popup 40 ticks, then sing_do in a loop of 144 ticks; sing_popdown 22 ticks, then hidden. sing_no is the hidden picture.

**Two things bring them up and take them down:**
1. *The start of the stage* (wiring, the same in all 40 stages): up 30 ticks after the stage opens (17.4). Down at the first press of any button (L, R, the four face buttons, START), but a press counts only from the moment the first blob has stood planted (17.4), or 260 ticks after the opening, whichever is earlier. Without a press they stay.
2. *The camera's close-up.* They come up when the **target zoom** (SCENERY_SPEC, camera) goes above 1.75, and go down when it is 1.75 or less. In practice this is the idle close-up (2.5 in most stages, 2.05 in 5-8): **181 ticks without a held tilt, L+R or gather button, while the stage runs**. Other buttons do not count.
   - The same counter is set to 0 whenever the camera moves by more than 2.0 u in a step. So they leave when a blob falls or is carried quickly, without any input.
   - Not while a fixed_camera or anim_camera is on, not while a camera zone clamps the view, and not where a camera_offset with `upoff` holds the zoom. If several blobs need a wider view, the target stays below 1.75 and they do not come.
   - Also down when the song's volume reaches 0, and for good when the stage is won or lost.
- **Control being off plays no part.** In the world turns of 5-8 the blob lies still, so the counter runs on; in between it falls, and the camera moves faster than 2 u per step.

**Mouths.** They follow the mouth level on channel 5 of the song (AUDIO_SPEC 3.3, 3.4; the channel that carries only this): level 0 or 1 = closed mouths, 2 to 15 = open mouths, scaled vertically by (level + 1) / 16. "Not singing" leaves the last picture.

**The sound does not change by them.** Nothing in the song depends on whether they are shown.

### 17.2 The black bars
CONFIRMED (T+D)
- Two black, opaque rectangles over the full width: the top 20 and the bottom 20 of the 272 lines (0 to 20 and 252 to 272). They lie over the stage. Whether the START picture is drawn over them was not settled.
- **They do not move. They fade**: opacity changes by 1/15 per tick, so 15 ticks (0.25 s) from nothing to full, in a straight line, and the same back. If the condition changes on the way, the fade turns round from where it is.
- At the opening of a stage they are there at once, at full opacity.
- They are *on*
  - as long as the stage has not started (17.4; so during the whole of an opening scene), and
  - while the stage runs and the player has no control: between sousa.in_stop and in_start, or while a guide with condition 0 blocks the input (16.4).
- In every other case they are *off*, also when the stage is won, lost or paused. The goal takes control away and ends the stage in the same step, so no bars come there.

### 17.3 The unit counter
CONFIRMED (T+D)
- A picture of the character (24 x 24 pixels at (4, 1)) and the number of units, two digits, from (27, 2). Top left.
- Opacity = **A x (1 - opacity of the black bars)**.
- A rises by 1/60 per tick to 1 while the stage runs (or is paused) **and** the idle counter of 17.1 is below 181. Otherwise it falls by 1/60 per tick to 0.
- So: after 181 ticks without tilt, L+R or gather it fades out in 60 ticks, gone at 241. At the next press it comes back in 60 ticks. When control is taken away it goes in the 15 ticks of the bars, and comes back with them. After START it fades in over 60 ticks. When the stage is won or lost it fades out in 60 ticks.
- A camera that moves by more than 2 u per step sets the idle counter to 0, so a falling or fast blob also brings the counter back.
- You saw the fade at 120 to 180 steps after the last input in 1-2; by the rule it is 181 to 241. Not settled. Please check whether a tilt, L+R or gather button was released earlier than the input you counted from.
- *When the number changes.* More units: the old number shrinks in 5 ticks along 1 - sin(18 degrees x t), the new one then bounces with the same curve around its size, the swing dying away by 1/60 per tick. Fewer units: the old number shrinks to nothing in 20 ticks while making 1.5 turns, then the new one grows in 5 ticks.
- The clock (minutes and seconds, top right) is drawn only if the option for it is on. It follows the bars, but not A.

### 17.4 How a stage starts
CONFIRMED (T+D)

*Opening* = the step in which the stage begins to run after loading (`stageopen` fires). The first blob was made at loading and falls from now on. LIKELY the picture fades in from black during the first 30 ticks.

**START** is always the same thing: the picture "start" (108 ticks), the voice 40 ticks later (2 ticks in the five stages with an opening scene), and in the step in which the picture begins `sousa.in_start`, which **starts the stage: from this step on the player has control and the clock runs**. Before it all input is ignored, except by a guide. What triggers START differs:

| Kind | Stages | START comes |
|---|---|---|
| start001 | all that are not named below | when the first blob has come to rest and has stood planted once (`stageready`) |
| start002 | 1-8, 2-8, 4-3, 4-8 | 60 ticks after the opening |
| | 5-4 | 180 ticks after it |
| | 5-2, 5-5, 5-6, 5-8 | 240 ticks after it |
| | 3-4 | 560 ticks after it |
| opening scene | 2-1, 2-6, 3-3, 3-8, 4-5 | 16.9 if the stage was never completed, otherwise as start001 |
| own | 1-1 | if it was completed before: 360 ticks after the opening. If not: **no START picture and no voice**. The first guide comes 180 ticks after the opening; 20 ticks after the button press that ends it (possible from 146 ticks after it appeared) the player has control, and the next guide (tilting) is started |

- *start001, the delay:* 11 ticks nearly still (speed^2 below 0.1) on the ground, then the righting phase of more than 20 ticks until planting succeeds, then 31 ticks planted: **about 63 ticks after coming to rest** (PHYSICS_SPEC 4.7, standing).
- *start002:* where the blob is and whether it has landed plays no part; in 1-8 and the others with 60 ticks it may still be falling.
- *The missing link:* the start template passes its opening out to the level as eout_start. The level wires that to a `delay` (30, 90, 120 or 280, in 1/30 s), and the delay back into the template's ein_start, which starts the picture and the voice. Both ends are in the signal lists of the reference node, not in an ordinary output, which is why nothing seems to start them.
- `stageready` fires in the start002 stages too, when the first blob has stood planted. There it only arms the button for the singing Mui Mui (17.1).

---

## 18. Solid outlines at full precision
CONFIRMED (D) for corners, edges and groups, read from the stage files; (T) for the transforms. The rounded lists in the earlier sections are for reading only.

**How to read it**
- Coordinates are u relative to the object's position, y up, rounded to 4 decimals. All placed copies of these types have scale 1; factors of the character itself are already in the numbers.
- Each type has the same outline in every stage.
- "Edges: 0-1" is the edge from corner 0 to corner 1. Solid is on the right of that direction (PHYSICS_SPEC 5.1). The list is in **file order**.
- **Order of contact:** the edges go into the collision tree in file order, and within one tree node the newest comes first. So edges kept in the same node are handled in the **reverse** of the list, the last one first. Edges in different nodes follow the order of the nodes (PHYSICS_SPEC 5.2.1), which depends on where the object is.
- Every outline here is **one group**: friction = the stage default, not sticky.
- *Factor of the surface velocity in friction* (3.3): 0.9 for bottyoro, kinomi, musukusu, capricho, unfuku and gamumut; 1.0 for kabenyokki, nenyokki, the column of ikarinyokki and the kunakuna balls; 0 for chuppa and domingo. CONFIRMED (T). Not traced for kunamama.

### 18.1 Enemies and berries

**bottyoro**
- Corners: 0 (-8.9460, -5.5257), 1 (-7.7817, 4.9435), 2 (0.0055, -9.2371), 3 (7.7817, 4.9435), 4 (8.9460, -5.5257), 5 (0.0055, 8.5822)
- Edges: 0-1, 2-0, 3-4, 4-2, 1-5, 5-3

*Example:* if all six edges lie in one node, the order is 5-3, 1-5, 4-2, 3-4, 2-0, 0-1. So the right side (3-4) comes before the left side (0-1), and both upper edges come first of all.

**kinomi_a** (then turned by rotZ)
- Corners: 0 (-2.6702, 2.7250), 1 (1.2123, 3.2055), 2 (-4.1660, 0.1671), 3 (3.9726, 1.1871), 4 (3.5825, -1.6977), 5 (0.3683, -2.9620), 6 (-2.8734, -2.3056)
- Edges: 0-1, 2-0, 1-3, 3-4, 4-5, 5-6, 6-2

**kinomi_b** (then turned by rotZ)
- Corners: 0 (-3.4268, 1.8182), 1 (0.1499, 1.1327), 2 (-4.2977, 0.1453), 3 (2.2422, 2.5565), 4 (4.0892, 1.9701), 5 (4.2435, -0.6005), 6 (1.1524, -2.5796), 7 (-2.6846, -2.0737)
- Edges: 0-1, 2-0, 1-3, 3-4, 4-5, 5-6, 6-7, 7-2

**kinomi_c** (then turned by rotZ)
- Corners: 0 (-2.8512, 1.6437), 1 (-0.1905, 3.2388), 2 (-2.8738, -1.6362), 3 (2.9071, 1.5729), 4 (2.6545, -1.6371), 5 (-0.1363, -2.8235)
- Edges: 0-1, 2-0, 1-3, 3-4, 4-5, 5-2

### 18.2 chuppa (and gamechuppa)
Facing right; mirror x when it faces left. The parts are made in the order foot, body, push box. The order between parts in the tree is not settled, because each is put in again when it moves.

**foot**
- Corners: 0 (4.8797, -3.1610), 1 (-8.4789, -3.1610), 2 (-8.4789, 20.1807), 3 (4.8797, 20.1807)
- Edges: 0-1, 1-2, 3-0, 2-3

**body at body angle 0** (turns about (-1.3841, 9.8514))
- Corners: 0 (15.6351, 34.9298), 1 (18.3535, 27.2236), 2 (15.1047, 15.2285), 3 (6.3148, 37.5155), 4 (-4.5823, 33.9395), 5 (-1.3458, 8.0740), 6 (-11.3949, 12.7198), 7 (-14.1735, 20.4260), 8 (8.2677, 9.6468), 9 (-11.9447, 27.6765)
- Edges: 0-1, 1-2, 3-0, 4-3, 5-6, 6-7, 8-5, 9-4, 7-9, 2-8

**push box**
- Corners: 0 (4.3579, -0.3505), 1 (-4.3579, -0.3505), 2 (-4.3579, 17.7717), 3 (4.3579, 17.7717)
- Edges: 0-1, 1-2, 3-0, 2-3

### 18.3 Singers and other characters

**kabenyokki** before it sinks. The left side is at **-27.4535**, not -27.5, which is the 0.046 u measured in 2-4
- Corners: 0 (27.6848, -1.8982), 1 (-27.4535, -1.8982), 2 (-27.4535, 83.3092), 3 (25.9493, 83.3092), 4 (22.0723, 87.0783), 5 (-24.2136, 87.0783)
- Edges: 0-1, 1-2, 3-0, 4-3, 5-4, 2-5

**nenyokki, asleep** (23 corners; the 13 in 15.13 are a shortened list)
- Corners: 0 (18.3132, -4.1627), 1 (-26.0177, 0.2371), 2 (-114.7866, -0.6987), 3 (17.0202, 4.8155), 4 (-114.8766, -0.6309), 5 (-115.0399, 4.3130), 6 (-115.8068, 38.9866), 7 (-113.8870, 42.2595), 8 (-109.8451, 43.4879), 9 (-103.8073, 43.6108), 10 (-26.6493, 44.6912), 11 (-19.3894, 43.9732), 12 (-7.5034, 39.9482), 13 (-0.2135, 35.3196), 14 (-13.4661, 42.4377), 15 (6.0707, 29.5941), 16 (11.8209, 21.5935), 17 (15.1548, 13.1919), 18 (-115.1925, 15.0303), 19 (-114.8853, 21.8128), 20 (-115.1924, 28.1905), 21 (-115.2702, 8.9017), 22 (-116.1139, 34.2140)
- Edges: 0-1, 1-2, 3-0, 4-5, 2-4, 6-7, 7-8, 9-10, 10-11, 12-13, 14-12, 15-16, 16-17, 18-19, 19-20, 21-18, 5-21, 20-22, 22-6, 8-9, 13-15, 17-3, 11-14

**kunakuna, each ball of the ferry** around its own centre. It is **not symmetrical**: the left corners 3 and 7 are at -5.33, not -5.2
- Corners: 0 (5.2332, 7.3520), 1 (8.5280, 3.6760), 2 (8.5280, -4.5950), 3 (-5.3300, 7.3520), 4 (-8.5280, 3.6760), 5 (-8.5280, -4.5950), 6 (5.1762, -7.3520), 7 (-5.3300, -7.3520)
- Edges: 0-1, 1-2, 3-0, 4-3, 5-4, 2-6, 6-7, 7-5

**ikarinyokki, column at rest** (open at the bottom: no edge 8-0). The trigger line runs from (-16.4252, 50.1246) to (16.4252, 50.1246)
- Corners: 0 (-26.5310, -116.2184), 1 (-26.4852, 39.7682), 2 (-24.6908, 46.4483), 3 (-17.9242, 49.4772), 4 (-0.0458, 47.8220), 5 (18.2321, 49.6822), 6 (25.8402, 47.3025), 7 (27.8559, 40.1952), 8 (28.1857, -116.6065)
- Edges: 0-1, 1-2, 2-3, 3-4, 4-5, 5-6, 6-7, 7-8

**kunamama**
- Corners: 0 (15.1624, -13.0715), 1 (-15.1624, -13.0715), 2 (-15.1624, 13.0715), 3 (15.1624, 13.0715)
- Edges: 0-1, 1-2, 3-0, 2-3

**unfuku**
- Corners: 0 (8.6330, -1.0280), 1 (-9.1800, -1.0280), 2 (-5.1374, 17.7714), 3 (4.5903, 17.7714), 4 (3.2582, 19.1263), 5 (-3.8935, 19.1263)
- Edges: 0-1, 1-2, 3-0, 4-3, 5-4, 2-5

**musukusu, side, fully up**
- Corners: 0 (6.3173, -0.3993), 1 (-6.3173, -0.3993), 2 (-6.3173, 11.4793), 3 (6.3173, 11.4793)
- Edges: 0-1, 1-2, 3-0, 2-3

**musukusu, top, fully up**
- Corners: 0 (4.2952, 14.9868), 1 (-4.2952, 14.9868), 2 (-4.2952, 17.0978), 3 (4.2952, 17.0978)
- Edges: 0-1, 1-2, 3-0, 2-3

**gamumut, head** (gamumut: facing left; mirror x when it faces right)
- Corners: 0 (11.3732, 13.2607), 1 (-12.2255, 13.3236), 2 (-11.1561, 16.9827), 3 (10.7441, 16.9827), 4 (-7.0046, 21.1843), 5 (8.6055, 20.6181)
- Edges: 0-1, 1-2, 3-0, 4-5, 2-4, 5-3

**gamumut, legs**
- Corners: 0 (5.8565, 14.8126), 1 (1.7787, 0.5180), 2 (-1.9558, 0.5180), 3 (3.0335, 21.1051), 4 (-7.0751, 13.1636)
- Edges: 0-1, 1-2, 3-0, 2-4, 4-3

**gamumut, weak strip**
- Corners: 0 (8.6186, 20.6376), 1 (-7.0164, 21.3324), 2 (-7.0164, 21.6954), 3 (8.6786, 21.0035)
- Edges: 0-1, 1-2, 3-0, 2-3

**domingo** (facing left; mirror x when it faces right)
- Corners: 0 (5.4924, 3.0613), 1 (1.2116, 1.1291), 2 (5.5916, 19.8216), 3 (-3.2677, 3.0125), 4 (-3.2677, 19.8094), 5 (3.4016, 21.2425), 6 (-1.6004, 21.2425)
- Edges: 0-1, 2-0, 1-3, 3-4, 5-2, 6-5, 4-6

**capricho, right-hand jaw part, shut** (the file calls it "bodyr"; it lies at negative x)
- Corners: 0 (-0.6813, -0.8186), 1 (-12.0961, -0.8186), 2 (-0.6813, 51.2353), 3 (-8.5082, 42.8699), 4 (-1.5359, 51.2353)
- Edges: 0-1, 2-0, 1-3, 3-4, 4-2

**capricho, left-hand jaw part, shut** ("bodyl", at positive x)
- Corners: 0 (12.0961, -0.8186), 1 (0.6004, -0.8186), 2 (0.6004, 51.2353), 3 (8.5082, 42.8699), 4 (1.4639, 51.2353)
- Edges: 0-1, 1-2, 3-0, 4-3, 2-4

capricho has two more solids, "pushr1" and "pushl1", 4.0 u wide each, that move with the jaws. Their course is not given here.

### 18.4 Types without one fixed outline
- **bumper, rolling, rollhana, kenban, drum, crane, moving, moveplus:** each placed object has its own collision mesh in the stage file (PHYSICS_SPEC 6.3). Nothing in the spec is a rounded copy of them: read corners, edges and order from the file.
- **jumpbody (also the launcher of 5-8), softbody, softstage:** likewise from their own mesh record (section 4).
- **trampoline, hanage:** built from the local points given in sections 4 and 6.
- *Not solid:* kojya, moon, sun, konyokki, muimuisleep.
