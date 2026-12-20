# Physics behaviour reference

Facts only: constants, formulas and observed behaviour. No code from the original program.

**Labels**
- **CONFIRMED (T)**: traced in the program's logic. **(D)**: read from shipped tuning data. **(T+D)**: both.
- **LIKELY**: strongly implied, with one link not traced.
- **UNKNOWN**: not established. Do not fill in with a number that looks as though it came from here.
- **DERIVED**: calculated from confirmed rules (arithmetic or a small independent re-simulation). Use these as test targets, not inputs.

**Units**
- Length: world units (u). **Level geometry, object positions and blob radius all use this same unit, with no conversion** (section 6.5).
- At camera zoom 1.0 the 480x272 screen shows 240 x 136 u, so 1 u = 2 px. CONFIRMED (T). The level's start marker stores three zooms: normal, after 181 idle ticks, and minimum. Nearly all levels use 1.0, 2.5 and 0.5. CONFIRMED (T+D)
- Time: one *step* = one rendered frame. One *tick* = one display refresh (about 59.94 Hz). At full speed 1 step = 1 tick.
- Velocity: u/step. Acceleration: u/step^2. Multiply velocity by 59.94 for u/s and acceleration by about 3593 for u/s^2.
- y is up, x is right.
- *Size* n: integer, 1 to 20. This is the number of "units" a body is made of.

---

## 0. Key constants

| Symbol | Meaning | Value | Label |
|---|---|---|---|
| d | velocity retained per step | 0.975 | CONFIRMED (T+D) |
| g | gravity | 0.098 u/step^2 (0.0196 x 5.0), about 352 u/s^2 | CONFIRMED (T+D) |
| S | spring strength parameter | 0.43 for every size | CONFIRMED (T+D) |
| c | radius scale | 2.2938 | CONFIRMED (T+D) |
| J_a | jump limit / contact scale | 1.6289 | CONFIRMED (T+D) |
| J_b | jump velocity multiplier | 2.7278 | CONFIRMED (T+D) |
| mu | default terrain friction | 0.6005 (-0.055 on five icy stages) | CONFIRMED (T+D) |
| mu_b | blob-to-blob friction | 0.6031 | CONFIRMED (T+D) |
| e | share of a contact correction also applied to the previous position | 0.0 | CONFIRMED (T+D) |
| theta_max | maximum tilt | 30 degrees | CONFIRMED (T) |

The tuning table holds 57 entries, one per stage or mode. All the values above are identical in every entry, except friction, which is -0.055 on stages 1-4, 2-4, 3-4, 4-5 and 5-4. CONFIRMED (D)

The table also contains a value of 0.25 that is loaded but that I found nothing using. Meaning UNKNOWN.

---

## 1. Soft body

### 1.1 Structure
- A body is a closed ring of N point masses. There is no centre mass. CONFIRMED (T)
- N depends on size: CONFIRMED (T+D)

| Size n | N |
|---|---|
| 1 | 8 |
| 2 to 13 | 16 |
| 14 to 20 | 32 |

- All points have equal, implicit mass. There is **no mass value anywhere in the solver**: every correction between two points is split 50/50. CONFIRMED (T)
- The centroid C is the plain average of the N points. CONFIRMED (T)

### 1.2 Size, radius, area
- Radius: R(n) = 4 c sqrt(n / pi) = 5.1766 sqrt(n) u. CONFIRMED (T+D)
- Area is therefore proportional to n: pi R^2 = 16 c^2 n = 84.2 n u^2 (DERIVED).

| n | 1 | 2 | 3 | 5 | 8 | 10 | 13 | 14 | 20 |
|---|---|---|---|---|---|---|---|---|---|
| R (u) | 5.18 | 7.32 | 8.97 | 11.58 | 14.64 | 16.37 | 18.66 | 19.37 | 23.15 |

- Normal rest outline: a regular N-gon of radius R. Point i sits at angle 2 pi i / N **clockwise from the top**: offset = R (sin a, cos a). CONFIRMED (T)
- Five alternative rest outlines exist (wide ellipse, square, tall rectangle, rounded triangle, flattened-bottom circle), plus a random-radius circle for stray units. They use the same springs with different rest lengths. Normal play can use the circle only. CONFIRMED (T)

### 1.3 Springs
- **Every point is connected to every other point**: N(N-1)/2 springs (28, 120 or 496). Not just neighbours or a hub. CONFIRMED (T)
- Rest length L_ij = distance between i and j in the rest outline, with a floor of 0.1 u.
- Stiffness: k_ij = min(0.75, 16 S / (N L_ij)) = min(0.75, 6.88 / (N L_ij)). Dimensionless, range 0 to 1. Short springs are stiffer. CONFIRMED (T+D)
- Correction for one spring, with D = P_i - P_j:
  - delta = D (k_ij / 2) (L_ij / |D| - 1)
  - P_i gains delta, P_j loses delta.
- Springs are applied one after another, each seeing the results of earlier ones. Order is all pairs i < j, ascending i then j. **One pass per step.** CONFIRMED (T)
- Coincident points are skipped.

Stiffness for a circular body (DERIVED):

| n | N | neighbour spring | spring across the diameter |
|---|---|---|---|
| 1 | 8 | 0.217 | 0.083 |
| 2 | 16 | 0.151 | 0.029 |
| 10 | 16 | 0.067 | 0.013 |
| 20 | 32 | 0.047 | 0.0046 |

### 1.4 Pressure / area preservation
- **There is no gas-pressure term and no area constraint.** Shape is held by the all-pairs springs plus the two limits below. CONFIRMED (T)
- Both limits run at the end of collision handling, once per step, and only for bodies near the visible screen. They move the current and previous positions equally, so **they add no velocity**. CONFIRMED (T)
  1. *Anti-collapse.* C is the mean of the points after all contacts, worked out once. Go through the ring edges in order, k = 0 to N - 1, from A = P(k) to B = P(k + 1), each seeing the moves made for earlier edges. Let u be the unit direction from A to B, L the length, and s = (C - A) . u. CONFIRMED (T), and by measurement in the running game.

     | Case | Closest point Q | Distance h | Weights of A and B |
     |---|---|---|---|
     | s <= 0 | A | length of C - A, never negative | 1 and 0 |
     | s >= L | B | length of C - B, never negative | 0 and 1 |
     | 0 < s < L | A + s u | **signed**: (C - A)_x u_y - (C - A)_y u_x. Positive when C is on the inner side (right of A to B), negative on the outer side | 1 - s/L and s/L |

     If 0 < h < 0.6 R, each end moves by its weight x (Q - C)(0.6 R / h - 1). So an edge that has C beside it **on its outer side is skipped**, while an edge whose closest point is an end is pushed whichever side C is on. (Corrected: earlier versions left out the sign.) The factor is 0.6 for the circle and 0.3 for the tall rectangle.
  2. *Anti-stretch.* Any point farther than 2.5 R from the centroid is pulled back to 2.5 R. This uses the centroid measured at the start of collision handling. A point pulled back this way also lets go of a sticky surface.
- A third rule swaps points when the ring folds over: see 1.4.1. It runs earlier in the step, not with these two limits.

### 1.4.1 The fold rule
CONFIRMED (T). All positions are current ones, after the spring pass and the events of this step.
- **Axis:** a = P(N/2) - P(0), from the top point to the opposite point. It is worked out once. Points 0 and N/2 themselves are never swapped.
- **Pairs:** i = 1 to N/2 - 1, each with j = N - i, in ascending order, **all in one pass**.
- **Test:** let D = P(i) - P(j). The pair is swapped if a_x D_y - a_y D_x < 0. Exactly 0 does not swap.
- So the test only asks whether i and j are in the wrong **order across the axis**. Where each point lies relative to the axis does not matter: two points on the same side are left alone if their order is right, and swapped if it is wrong. Neither point is compared with the axis line itself.
- For a body that is the right way round, i (clockwise from the top) is on the right and j on the left, and the value is positive.
- **What is swapped:** current position, previous position (so velocity goes with the point), and the two per-point records used for contacts and for clinging to sticky surfaces. Springs, point numbers and the amounts of 1.10 stay with the index.
- **When:** last in the event part of the step (1.9, item 4), after the turn towards a rope, and before behaviour rules and collisions. The two limits of 1.4 come at the end of the collision stage, so the rule always runs **before** them, and sees the result of the limits only in the next step.
- It runs for every body, on screen or not, once per step. It is left out only on a step where the body is replaced (split, merge, growth, damage). The new body does its own check in its first step.

### 1.5 Integration
- Position Verlet. Velocity is implicit: v = P - P_prev.
- P_next = P + d (P - P_prev) + g_vec. CONFIRMED (T)
- d multiplies velocity before gravity is added. It is the only velocity damping. There is no separate spring damping. CONFIRMED (T)

### 1.6 Timestep and substeps
- **One step per rendered frame, no substeps, no delta-time scaling.** CONFIRMED (T)
- The game targets one step per refresh (59.94 per second). If a frame is late, physics slows down; it does not catch up. Input and timers do count missed refreshes, capped at 3 ticks per step. CONFIRMED (T)
- To reproduce it, run physics at a fixed 60 Hz with the numbers as given.

### 1.7 Velocity limits
- There is no general speed cap. CONFIRMED (T)
- Terminal fall speed from damping is g / (1 - d) = 3.92 u/step, about 235 u/s (DERIVED).

### 1.8 Rolling assist (easy to miss)
CONFIRMED (T), active in the body's ordinary behaviour state:
- Let s be the tangential speed of point 0 relative to the centroid (spin), in u/step.
- The assist builds up while the body had friction contact with a positive coefficient, centroid speed^2 > 0.3 and |s| > 0.25.
- After 151 ticks of that, a multiplier m = 1 + 18 (min(|s|, 0.75) - 0.25) applies, ranging 1 to 10:
  - every spring stiffness becomes k_ij(m) = min(0.75, m x 6.88 / (N L_ij)). m is also capped so the shortest spring does not pass 0.75;
  - each step, 4 points spaced N/4 apart are nudged tangentially by 0.02 m u in the direction of spin.
- Without those conditions (airborne, slow, not spinning, or on ground with friction of 0 or less), m returns to 1 on the 17th such tick.

In effect, a blob that has rolled for about 2.5 s becomes rounder, firmer and slightly faster.

**Everything that sets m.** CONFIRMED (T). m is a stored value: it stays as it is until one of these changes it.

| When | m becomes |
|---|---|
| A body is created (stage start, split, merge, growth, damage) | 1 |
| Ordinary behaviour, inside a stiffness area (5.5) | the area's value, at once |
| Ordinary behaviour, outside, rolling count C1 at 151 or more | the assist value above |
| Ordinary behaviour, outside, idle count C2 at 16 or more | 1 |
| Ordinary behaviour ends (body becomes idle, gathers, swims and so on) while outside every area and not clinging to a sticky surface | 1 |
| Held by the sucking character / let go | 20 / 1 |

The two counters, in ticks:
- *C1* goes up while the rolling conditions hold, and is set to 0 when they do not.
- *C2* goes up while they do not hold, and is set to 0 when they do. It is tested before it is raised, hence the 17th tick.
- Both start at 0 when ordinary behaviour starts. **Both are frozen while inside an area**: entering or leaving one does not reset them.

Consequences:
- On leaving an area, m falls to 1 **at once** if C2 was already 16 or more, for example after an earlier flight outside the area. Otherwise it keeps the area's value until C2 gets there, up to 16 ticks longer.
- If the body leaves an area while rolling, m keeps the area's value until the assist takes over or 17 non-rolling ticks have passed.
- Outside ordinary behaviour (idle, gather, swimming), while clinging to a sticky surface, or while held by an object, areas are not applied and m keeps its last value.
- The area is found in the collision stage and used by the behaviour stage of the next step, whose springs have already run. A new body inside an area therefore runs its first two steps with m = 1, as measured.

### 1.9 Order of effects within a step
CONFIRMED (T), except as noted:
1. Integrate, then one spring pass.
2. Pick up the gravity vector to use for the *next* step.
3. Events that replace the body, tested in this order: growth, damage, split, merge. If one happens, the rest of items 3 and 4 is left out for the old body. Bodies born here run items 1 to 4 of their own in the same step (4.3.1).
4. Otherwise, in this order: jump, if released this step (uses contacts recorded in the *previous* step's collision handling); the pull of a kaze wind; clinging to sticky surfaces; turning towards a nearby rope; the fold rule (1.4.1).
5. Behaviour-state effects, such as the rolling assist. A fruit eaten in the previous step starts its animation here.
6. Collision handling: remember the old centroid, compute the new one, clear contact records; then blob against blob for all bodies; then for each body the four passes of 5.2.1: deep water, water surfaces, moving and elastic surfaces together with the other zones (5.5.1), and fixed terrain.
7. The two limits in 1.4.
8. The movement of the top points by the face animation (1.10), while the frame is drawn.

(Corrected: earlier versions of this list put the jump before split, merge, growth and damage. A body that is replaced does not jump in that step.)

Input latency: a button change reaches the physics **2 frames** later. CONFIRMED by measurement in the running game (not traced in code).

### 1.10 The face animation moves the top points
**In short:** what you measured after eating is the "eat" face clip. Every face clip has a movement track, and the game applies it to the top of the ring as well as to the face. It is not a force and not special to eating.

**The rule, once per step.** CONFIRMED (T)
- Let (x, y) be the clip's movement at its current time (table below), in face coordinates: x to the face's right, y from the centre outwards.
- *Direction:* turn it by the angle between "up" and the line from the stored centre to point 0. Both are taken at the end of the step: the stored centre is the one of this step's collision stage (before contacts), point 0 is its position after contacts and limits. Call the result O. So y = -0.83 points from point 0 to the centre whatever way the body is turned. When the face is mirrored (SCENERY_SPEC 4.3), x changes sign first.
- *Share:* the point k places from point 0, on either side, has weight w(k) = 1 - 3.2 k / N, or 0 when that is not positive.
- *Movement:* each point with w > 0 moves by **w O - A**, where A is the total already applied to that point. A is then set to w O. A starts at 0 for a new body.
- **Current and previous positions both move by this amount, so it adds no velocity.** The springs of the next step then see a deformed ring and pull it back, which does create motion.
- *Exception:* if x and y are both exactly 0, no point moves, and A is set to 0. So an offset still in place when a clip without movement starts is **not taken back**; only the springs restore the shape.
- The offset is in u and is the same for every body size.

| N | Weights for k = 0, 1, 2, ... |
|---|---|
| 8 | 1, 0.6, 0.2, 0, 0 |
| 16 | 1, 0.8, 0.6, 0.4, 0.2, 0, ... |
| 32 | 1, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2, 0.1, 0, ... |

Your figures for N = 16 (0.67, 0.5, 0.33, 0.17) fit these weights if they are distances in u: 0.83 x (0.8, 0.6, 0.4, 0.2) = 0.66, 0.50, 0.33, 0.17.

**Place in the step.** CONFIRMED (T)
- Last of all: after collisions and the limits of 1.4, while the frame is drawn. The next step integrates from the moved positions.
- Only for bodies that are on screen and not being removed. A body off screen keeps its A; when it comes back, the whole difference is applied at once.
- The clip time is a whole number of ticks. It goes up at the start of the body's step, so the first value used is the one for tick 1.

**Eating a plant fruit.** CONFIRMED (T+D)
- *Start:* the behaviour part of the step after the fruit is credited starts the "eat" clip and sets the growth timer to 1. The first movement comes one step later.
- *Length:* the growth timer goes up by 1 per tick, and the body is replaced in the event part of the first step that finds it at 90 or more. That gives **89 movements**, at clip ticks 1 to 89. If no body slot is free, growth waits; the clip ends after 90 ticks and "stay" follows, which has no movement.
- *Interruption:* if something starts another clip meanwhile (for example gathering), that clip takes over at once. The growth timer goes on.
- *The track:* x is always 0. y runs through the table and repeats every 36 ticks (tick 37 = tick 1). All six characters have the same values.

| Tick | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| y (u) | (-0.882) | -0.828 | -0.774 | -0.713 | -0.652 | -0.587 | -0.523 | -0.458 | -0.393 | -0.332 | -0.271 | -0.217 | -0.163 |

| Tick | 13 | 14 | 15 | 16 | 17 | 18 | 19 | 20 | 21 | 22 | 23 | 24 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| y (u) | -0.120 | -0.077 | -0.049 | -0.021 | -0.010 | 0 (*) | -0.013 | -0.026 | -0.061 | -0.097 | -0.149 | -0.202 |

| Tick | 25 | 26 | 27 | 28 | 29 | 30 | 31 | 32 | 33 | 34 | 35 | 36 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| y (u) | -0.266 | -0.331 | -0.402 | -0.474 | -0.547 | -0.620 | -0.690 | -0.760 | -0.821 | -0.882 | -0.882 | -0.882 |

(*) Exactly 0, so the exception applies: the last 0.010 u is not taken back, and A becomes 0.

**A second fruit or berry during the gulp.** CONFIRMED (T)

| What is eaten | While | The "eat" clip | Growth timer |
|---|---|---|---|
| plant fruit | a gulp runs | **goes on**, nothing restarts | goes on. The unit joins those pending, and all are added at the one growth |
| berry | a gulp runs | **starts again** at tick 0, for 90 ticks, in the behaviour part of the step after the touch | goes on, so the body is replaced at the old time, which also ends the berry |
| plant fruit | a berry is eaten | **starts again** at tick 0, for 90 ticks | starts at 1. When the berry's 100 ticks are over first, "oh" replaces the clip |
| berry | a berry is eaten | goes on. The second berry is not eaten, only bumped | - |

- *Eating while not in ordinary behaviour:* if the body is idling or swimming (and gather is not held) when the gulp starts, it returns to ordinary behaviour in the same step. That starts "oh", which **replaces "eat" at once**: no movement during this gulp. The growth timer runs as usual. Swimming begins again only with the new body.

**How a clip's movement starts and ends.** CONFIRMED (T)
- A clip that is started in step s is set to tick 0, but the drawing of step s still uses the old clip at its old tick. The first movement of the new clip comes in step s + 1, with its tick 1.
- **Nothing is blended and nothing is taken back by a timer.** In step s + 1 each point moves by (new offset - A), all at once. What that means depends on the new clip:
  - new clip *with* movement: the old offset is exchanged for the new one in that one step;
  - new clip *without* movement ("stay", "oh" and so on): no point moves, A becomes 0, and the old offset stays in the ring. Only the springs take it away.
- "eat" for 90 ticks uses ticks 1 to 90 in 90 steps. In the 91st step "stay" follows at tick 0. Tick 90 is tick 18 of the table, where y is 0, so a gulp that runs its full length leaves only the last 0.010 u. When it is cut off earlier, up to 0.83 u stay in the ring.

**Swimming.** CONFIRMED (T)
- Let s be the step whose collision stage finds the body in the water (surface test, OBJECTS_SPEC 13.4). In the behaviour part of s + 1 it goes over to swimming, with no new clip yet. In s + 2 the clip starts at tick 0, and the righting push begins. **The first movement comes in s + 3, with tick 1.** This agrees with your measurement in 4-8: surface test first true in the collision stage of frame 55, first swimming push in 57, first clip movement in 58.
  - Why two steps: in s + 1 the behaviour part changes the state and does nothing else for this body in that step. The swimming state's own update (righting push, sideways push, clip) first runs in s + 2.
  - One step with the surface test found is enough; nothing needs two in a row.
- This needs a body that is not gulping, jumping, splitting or carried by wind, and gather not held. CONFIRMED (T)
  - *Jumping* means only the step in which a jump release is handed to the physics: in that step the jump value (3 + 4 q^2) / 7 is above 0 (q = charge). While L+R is held the value is 0, and from the step after the release it is 0 again. In water it is the same; the factor 0.3 plays no part here.
  - In that one step the body goes to ordinary behaviour instead. So a release can delay the start of swimming by one step, and only if it falls in step s + 1. Holding L+R does not block it.
- In every later step: tilt above 20 degrees gives "swim", otherwise "swimcenter". If that is not the clip playing, it is started **at tick 0: the tick is not kept**. The next step moves the points by the whole difference between the old offset and tick 1 of the new clip.
- "swim" is one clip for both sides. With gravity pulling to the left, x changes sign; going straight from one side to the other does not restart it.
- Leaving the water: the clip goes on during the 61 ticks of OBJECTS_SPEC 13.4. Then "oh" starts, and the last offset is not taken back.

*Check against the measurements (DERIVED):* the first step gives point 0 a movement of **0.828 u towards the centre** (0.83 measured). After that the table changes by 0 to 0.073 u per tick. As the offset is a vector in the turning face frame, a turn of the body adds up to 0.83 u x the turn in radians, sideways. Together these give the 0.02 to 0.12 u with slowly changing direction.

**Everything else that uses it.** The rule runs all the time; what matters is which clip is playing (SCENERY_SPEC 4.5). Values are for point 0. CONFIRMED (T+D) for the values.

| Clip | When | Repeats after (ticks) | x range (u) | y range (u) | First tick | Largest later change per tick |
|---|---|---|---|---|---|---|
| eat | plant fruit, until growth; **berries** (kinomi), 90 ticks | 36 | 0 | -0.88 to 0 | 0.83 | 0.07 |
| call | **gathering** | 120 | -0.19 to 0.33 | 0 to 0.62 | 0.04 | 0.10 |
| kyoro | idle, looking around | 120 | -0.60 to 0.66 | -0.53 to 0 | 0.08 | 0.19 |
| sigh | idle, lonely | 44 | 0 | -1.36 to 0.33 | 0.04 | 0.22 |
| kusukusu | idle, giggling | 40 | 0 | -1.35 to 0 | 0.23 | 0.23 |
| hanauta | idle, humming | 124 | -3.85 to 3.79 | -1.67 to 2.05 | 0.28 | 0.63 |
| shigemi | **searching a bush** (sigemi), 120 ticks | 44 | -2.00 to 1.98 | -1.33 to -0.78 | 1.54 | 0.51 |
| swimcenter | in water, tilt up to 20 degrees | 48 | 0 | -2.13 to 3.53 | 0.20 | 0.49 |
| swim | in water, tilt above 20 degrees | 48 | 0.36 to 3.37 | -2.37 to 2.71 | 2.87 | 0.39 |
| yurayura | group balancing | 40 | -0.21 to 0.24 | -0.11 to 0 | 0.08 | 0.12 |
| uta | group singing | 124 | as hanauta | as hanauta | 0.28 | 0.63 |
| kakegoe | scripted song scenes | 148 | -3.85 to 3.79 | -1.67 to 2.86 | 0.28 | 0.63 |

"When" is CONFIRMED (T) except the last three rows, which are LIKELY. kyoro plays at 0.5 or 1 times normal speed. "First tick" assumes A was 0; if another clip was playing, the first movement is the difference between the two. **Gathering and swimming matter most in normal play.** The full tracks are in the face file: movement of the first child node of each clip (SCENERY_SPEC 3.2 and 4.4).

| Event | Moves the top points? | Label |
|---|---|---|
| Rolling, falling, jumping; the jump call | no. The clip "oh" has no movement, and the call is only a sound | CONFIRMED (T+D) |
| Voices in general | no, sound only | CONFIRMED (T) |
| Singing with the background music | no. It only changes the mouth picture | CONFIRMED (T) |
| Gazing, blinking | no. They only shift parts of the drawing | CONFIRMED (T) |
| Spikes and other damage | no. The body is replaced, and the new one starts with "oh" | CONFIRMED (T) |
| Splitting, clips waaa, right, stay, laugh, hint, hakken, talkfine, talknorm, sleepstart | no, their movement is 0 | CONFIRMED (D) |
| Bite by a mojya | no clip of its own found. The idle reaction afterwards (talkfine) has no movement | LIKELY |
| Sleeping (sleeploop) | no. The file has a track, but the ring always gets its first value, which is 0 | CONFIRMED (T+D) |

*For drawing:* the origin of the face and hair is point 0 **minus** the amount A already applied to it. The same track then moves the face parts, so the face is not moved twice. CONFIRMED (T)

---

## 2. Tilt

- **Level geometry never moves. The gravity vector rotates and the camera rolls by the same angle**, so the world appears to tilt on screen. CONFIRMED (T)
- Gravity direction: g_vec = -0.098 (sin theta, cos theta), magnitude constant. Positive theta pulls left. CONFIRMED (T)
- theta = player tilt + an optional stage-scripted world rotation (normally 0).
- The camera angle equals the tilt angle directly, with no extra smoothing. CONFIRMED (T)
- Left trigger increases theta, right trigger decreases it.

| Property | Value | Label |
|---|---|---|
| Maximum | +/-30 degrees, hard clamp | CONFIRMED (T) |
| Rate while held | 1.0 degree per tick, constant, no ease-in | CONFIRMED (T) |
| Time from 0 to 30 degrees | 30 ticks (0.5 s) | DERIVED |
| Hold after release | angle stays unchanged for 60 ticks | CONFIRMED (T) |
| Return rate after that | 0.1 w degrees per tick | CONFIRMED (T) |
| w | reset to 1.0 whenever a tilt button is held; rises by 0.1 per tick during return, applied before the move | CONFIRMED (T) |
| Time to return from 30 degrees | about 68 ticks after the 60-tick hold | DERIVED |

- Return stops exactly at 0 with no overshoot. CONFIRMED (T)
- Tilt and its timers are **frozen** while a jump is charging and for the 3 steps starting with the release. CONFIRMED (T)

---

## 3. L+R jump

### 3.1 Charge
- Charging runs while **both** triggers are held. Charge q rises by 0.1 per tick, clamped to 1.0: full after 10 ticks (about 0.17 s). CONFIRMED (T)
- Charge can be held at 1.0 indefinitely. CONFIRMED (T)
- The jump fires when **either** trigger is released, as a single one-step event. Then q = 0. CONFIRMED (T)
- Strength: p = (4 q^2 + 3) / 7. CONFIRMED (T)

| q | 0.1 | 0.5 | 1.0 |
|---|---|---|---|
| p | 0.434 | 0.571 | 1.0 |

- While charging, the view shifts vertically by an amount proportional to q, up to 6 u. The body itself is **not** squashed by the charge. CONFIRMED (T)
- An alternative control setting replaces L+R with one face button, same behaviour. CONFIRMED (T)

### 3.2 Grounded condition
- During collision handling each body sums all its terrain correction vectors (section 5) into K and counts them.
- Contacts with moving surfaces and soft scenery also count. **Contact with another player blob does not.** CONFIRMED (T)
- With n_hat = K / |K| and up_hat = world up, the jump needs J_a (n_hat . up_hat) > 0.001. In practice: at least one contact in the previous step, and its net push is not sideways or downward. CONFIRMED (T)
- **No coyote time and no input buffering.** If not grounded on the release step, the jump is lost for that body. CONFIRMED (T)
- The check is per body, so one release makes every grounded blob jump. CONFIRMED (T)

### 3.3 Impulse
- dv = up_hat x min(J_a, p J_a (n_hat . up_hat)) x J_b. CONFIRMED (T+D)
- It is added to the current position of every point, so it is both an immediate displacement and an equal velocity gain. Existing velocity is kept, not replaced. CONFIRMED (T)
- Two optional multipliers on p start at 1.0. The only change found is 0.3 for one of them inside water. CONFIRMED (T)
- **The impulse does not depend on size.** CONFIRMED (T)
- **Direction is world up, not the tilted up and not the surface normal.** A slope only reduces strength, through n_hat . up_hat. Direction follows scripted world rotation but not player tilt. up_hat = (0, 1) is LIKELY: the logic is traced but the constant's initial value was inferred from how it is used elsewhere.

On flat ground (DERIVED):

| q | dv (u/step) | Centroid rise (u) | Steps to peak |
|---|---|---|---|
| 0.1 | 1.93 | 14 | 15 |
| 1.0 | 4.44 | 58 | 29 |

---

## 4. Split and merge

### 4.1 Limits
- The stage total across all bodies is at most **20 units**. CONFIRMED (T)
- At most 30 bodies exist at once. CONFIRMED (T)
- Maximum size of one body is therefore 20. Merging adds sizes exactly. CONFIRMED (T)

### 4.2 Button meaning (one face button)
CONFIRMED (T)
- Released after fewer than 12 ticks: **split**. Ignored while the previous split's flash effect is still playing.
- Held for 12 ticks or more: **gather**, for as long as it is held.

### 4.3 Split
- Every body with n >= 2 that is allowed to split breaks into n bodies of size 1. Both tap splitting and special stage areas exist; areas can set another piece count, sharing the units as evenly as possible. CONFIRMED (T)
- Wind-up is about 30 ticks. On tick t, all points move toward the centroid by fraction f(t) = 0.01 t + 0.1 sin(0.5 t) (radians). Previous positions move equally, so this adds no velocity. CONFIRMED (T)
- The split is skipped if there are not enough free body slots. CONFIRMED (T)
- Piece placement: pieces take consecutive ring points clockwise from the top (point 0), one piece per point, at C + f x (that point's rest offset from the centre), with f alternating 0.6 and 0.8. (Order and factors also confirmed by measurement in the running game.) Positions blocked by scenery are skipped. If more pieces are needed than points, f rises by 0.4 per lap; if all are blocked, tighter factors (0.4 and 0.6, decreasing by 0.2) are tried. CONFIRMED (T)
- Each piece starts at 40% of its normal scale and springs out to full size. CONFIRMED (T)
- **Velocity: every piece starts with the parent's mean velocity.** There is no explicit separating impulse; the scatter comes from overlap and spring expansion. CONFIRMED (T)
- Some pieces also start with a small turn: see 4.3.1.

### 4.3.1 The small turn of some newborn bodies
**In short:** it is a leftover of the rule that turns a blob towards a nearby rope. For one step, a body in a never-used body slot behaves as if there were a rope at the **world origin (0, 0)**. It is not part of creating the piece, and not random.

**The rope rule.** CONFIRMED (T)
- Each body stores a rope marker (a squared distance, or -1 for "no rope near") and a target point.
- The collision stage of every step first sets the marker to -1. Then, if a rope is within 50 u, it stores the distance and the nearest point of the rope.
- In the next step, if the marker is 0 or more, every point gets a push that turns the body so that point 0 faces the target. The push is **about the stored centre**: the centroid worked out at the start of the last collision stage, before contacts, not the centroid of the points as they are now.

**Why newborn bodies are affected.** CONFIRMED (T)
- There are 30 body slots. They are made when the stage is loaded, with all memory cleared. So a slot that has never been used has marker 0, which counts as "rope near", and target (0, 0).
- A new body takes the lowest-numbered free slot. Nothing resets the marker at birth.
- Bodies born in the event part of the step (1.9, item 3) run their own first step within that same step, **before** their first collision stage. The collision stage then sets the marker to -1, and it stays there unless there is a real rope.
- A slot that held an ordinary body before has marker -1, so its next ordinary body gets no turn.

**Size and sign.** CONFIRMED (T) for the rule, DERIVED for the numbers.
- The centre C is the stored centre. A newborn body has not been through a collision stage, so **C is the mean of its points at creation**, before its first integration and spring pass. CONFIRMED (T), and by measurement: with this centre every point of a newborn piece matches the running game to 0.000 u.
- Let a be the angle at C from point 0 (current position) to the target, clockwise positive, -180 to 180 degrees. Take e = |sin a| if |a| is at most 90 degrees, otherwise e = 2 - |sin a|.
- Every point moves **0.1 e u** at right angles to the line from C to that point, clockwise if a is positive. For the rigid turn this gives: angle = 0.1 e / r, with r the mean ring radius at that moment.
- For a split piece of size 1, r is 3.19 u: it starts at 40% size (2.07 u), and the first spring pass comes before the turn. So the turn is about **0.031 e rad**, from 0 up to 0.063. It is **not a constant 2.5 degrees**: it depends on where the body is in the level.
- It is zero when the slot was used before, or when point 0 already faces the origin.

| Origin as seen from the piece (clockwise from up) | 30 | 60 | 90 | 120 | 135 | 150 | 170 |
|---|---|---|---|---|---|---|---|
| First-step turn (rad, simulated) | 0.018 | 0.028 | 0.031 | 0.037 | 0.042 | 0.049 | 0.060 |

To the left of up the turn is counter-clockwise and a few per cent smaller, because the spring pass has already moved point 0 slightly.

**What it changes, and when.** CONFIRMED (T)
- Only the **current** positions move, so the push is also velocity.
- Order in the body's first step: integration, spring pass, jump and other events, **this turn**, behaviour rules, then blob against blob, then terrain and the limits of 1.4.
- The push happens **once**. The spin it gives goes on as ordinary velocity, fading by damping and slowed as the piece grows. Free in the air, a piece with 0.042 rad in the first step has turned about 0.12 rad after 10 steps and 0.24 rad after 30 (DERIVED).

**Which births are affected**

| Birth | Turn? | Label |
|---|---|---|
| Split (button) | yes, in unused slots | CONFIRMED (T) |
| Merge, growth after eating | yes, in unused slots. Larger r, so a smaller angle: r is 4.09 for a grown body of size 2, 5.84 for size 5 | CONFIRMED (T), angles DERIVED |
| Remaining body after damage | yes, in unused slots | CONFIRMED (T) |
| Strays from damage | yes, and also in slots that last held an ordinary body, because changing a slot between ordinary and stray clears its memory. No turn if the slot last held a stray | CONFIRMED (T) |
| Ordinary body in a slot that last held a stray | yes, for the same reason, if born in the event part | CONFIRMED (T) |
| Pieces shed while idle, strays turning into ordinary bodies | **no**: they are born after the event part, so the collision stage sets the marker before their first step | CONFIRMED (T) |
| First body of the stage | yes | LIKELY |

**Against the measurements**
- *Size 2: 0, +.* A size-2 body that has eaten once sits in slot 1, and slot 0 is free again but used. The first piece takes slot 0 (no turn), the second takes slot 2 (unused, turn). That is LIKELY the case here.
- *Size 5: 0, 0, -, -, -.* Two used slots free, then three unused ones.
- *Size and sign:* in the bowl of stage 1-1, at about (-540, 525), the origin is 134 degrees clockwise from up. The rule gives **+0.042 rad**, against 0.041 to 0.044 measured. I assumed that place; please check it against your positions. A turn of about -0.043 needs a place where the origin is roughly 140 to 145 degrees to the left of up, for example x = 600, y = 800.
- *Tests:* (1) split, merge and split again in the same stage: pieces that get slots used the first time should not turn. (2) Split at a place on the other side of x = 0: the sign should change.

**For a reimplementation:** keep a "used" mark for each of the 30 slots, cleared at stage load and when a slot changes between ordinary and stray. Give bodies the lowest free slot. A replaced body keeps its slot for about 8 ticks.

### 4.4 Merge
All of these must hold: CONFIRMED (T)
- the two bodies touched this step with a total squared correction above 0.025 u^2 (section 4.5);
- both are at least 17 ticks old (age starts at 1 on creation);
- neither is in a scripted state that forbids merging;
- **gather is held**, or the other body is a stray unit (these rejoin on contact without the button).

Result:
- One new body, size n1 + n2, centred on the larger parent, of the larger parent's kind. CONFIRMED (T)
- Its initial ring follows the outer arcs of both parents. The larger parent supplies about N n_large / (n1 + n2) points, with at least 4 from each. Points are resampled along each parent's outline, starting around the two mutually farthest points. Springs use the rest shape of the new size, so it rounds out by itself. CONFIRMED (T)
- **Velocity after a merge is zero.** Parent momentum is discarded and gravity starts it moving again. CONFIRMED (T)

While gather is held, bodies also hop toward the main group: see 4.7.

### 4.5 Blob against blob
CONFIRMED (T+D)
- *Centre push.* With centre distance D, if D < R1 or D < R2, both bodies move directly apart by min(max(R1, R2) - D, 0.85) each. Current positions only, so this adds velocity.
- *Point against edge.* For each body's points against the other's edges: if the line from the body's previous centroid to the point crosses the edge, the point moves **halfway** to the crossing.
- Friction uses the point's own velocity along the edge, with coefficient 0.6031 (same form as 5.3, no clamp).

### 4.6 Growth and damage
- Eating a fruit adds units after a 90-tick delay. The body is replaced by one of the new size, starting at 40% of the new radius, with point velocities kept. Details in 4.6.1. CONFIRMED (T)
- A hazard hit removes max(1, floor(n / 4)) units as size-1 strays. Added velocity is 2.7278 u/step for the remainder and double that for strays. CONFIRMED (T). Direction is away from the hazard: LIKELY.

### 4.6.1 How the new body is made
CONFIRMED (T), except as noted.

**When.** The step that starts the gulp sets the growth timer to 1. The old body is replaced in the event part of the first step that finds it at 90 or more, so 89 steps later. All units pending at that moment are added together, limited so that all bodies together have at most 20 units. If no body slot is free, growth is tried again in every step.

**State of the old body at that moment.** It has done this step's integration and spring pass, and nothing else of the step. Call its current and previous positions now P_old and Q_old, and its point count N_old.

**Centre.** C is the old body's **stored centre**: the mean of its points at the start of the last step's collision stage, before that step's contacts (5.5.1), with any centroid protection. It is not the centroid of the points now.

**The new points.** For i = 0 to N_new - 1:
1. f = i N_old / N_new, k = the whole part of f, r = f - k. The neighbour is (k + 1) mod N_old.
2. p = P_old(k) + r (P_old(k+1) - P_old(k)), and q in the same way from Q_old.
3. Current position = C + 0.4 R(n_new) x (unit vector from C to p). If p = C the vector is 0.
4. Previous position = current position + (q - p).

So point 0 keeps its direction from C, and no turn is worked out. With equal N each point continues the old point of the same number; from 8 to 16 every second new point lies halfway between two old ones. The ring is exactly round about C, but its points are not evenly spaced if the old body was deformed. Each point keeps the old point's velocity unchanged.

**What the new body starts with**

| Item | Value |
|---|---|
| kind (colour) | as the old body |
| stored centre, and the one before it | both C |
| stiffness multiplier m | 1 |
| rolling counters C1, C2 (1.8) and the cycle of 4.7 | 0, in ordinary behaviour |
| age | 1 |
| pending units, growth timer, split timer, merge partner, pending damage | none |
| hold of a kaze or of an object, clinging | none. (The pieces of a split do inherit the kaze; a grown body does not.) |
| face clip | "oh", which has no movement; amounts A of 1.10 all 0. The gulp's last offset stays in the old points and so only affects the directions |
| point boxes (5.2) | made for a full-size ring at first, but made again at this step's collision stage before any use |

**The rest of the same step.** The new body is added to the end of the list of bodies, so it runs a whole step of its own at once:
1. Integration and one spring pass with the springs of the new size, m = 1. The positions made above become its previous positions.
2. Events: in a never-used slot the turn of 4.3.1, about C; then the fold rule.
3. Ordinary behaviour. There is no righting push.
4. Collision stage: C0 = C, new stored centre = mean of the points now; then the other bodies, the four passes, contacts and friction as usual.
5. **The limits of 1.4.** They count here: the ring starts at 0.4 R, and one spring pass does not bring it to the 0.6 R that the anti-collapse limit asks for. So the limit pushes many edges outwards, and it moves **current and previous positions alike**.

Point 5 is why the previous positions you see at the end of that step are no longer an even circle. Friction can add to it.

**The old body** is out of the step from the moment of replacement: no events, no behaviour, no contacts, not drawn. It is not in the collision tree, so it **does not touch the new body** or anything else. It only keeps its slot for 8 ticks, with its points standing where its own integration and springs left them.

*Check (DERIVED, my simulation of births on a flat floor, tilt 0 and 20 degrees):*

| | 1 to 2 | 2 to 3 | 4 to 5 | Your measurements |
|---|---|---|---|---|
| 0.4 R / 0.6 R (u) | 2.93 / 4.39 | 3.59 / 5.38 | 4.63 / 6.95 | |
| radii of the previous positions at the end of the step | 2.9 to 4.0 | 3.7 to 4.5 | 5.3 to 6.0 | 2.8 to 4.3 (n = 2) |
| their mean, against the middle of the old body's last two centroids: up | -0.20 to -0.24 | -0.23 to -0.24 | -0.26 to -0.28 | -0.15 to -0.3 |
| the same, sideways | up to 0.07 | up to 0.03 | up to 0.08 | within 0.1 |
| largest velocity difference to the old point (u/step) | 1.2 to 1.3 | 1.3 | 1.3 | up to 1.2 |

**Do the other births use the same routine?** Only the first part is shared: take the lowest free slot, set the starting values above, and lay a full-size ring round a given centre. The points are then set differently:

| Birth | Centre | Current positions | Previous positions |
|---|---|---|---|
| growth | stored centre | direction of the old ring, 0.4 R | keeps each point's velocity |
| split | the piece's spot (4.3) | the plain rest ring at 0.4 size, point 0 at the top | the same for all: the mean velocity of the parent |
| merge | stored centre of the larger body (4.4) | resampled along both outlines, at full size | equal to the current ones: no velocity |
| damage, the rest of the body | stored centre | point i = halfway from **old point i** to the centre, for i below the new N, **without resampling**. From 16 to 8 points (n = 2 to 1) these are only the old points 0 to 7, one half of the ring | equal to the current ones; then the knock (4.6) is added to the current ones |

Units still pending when a body splits or merges are added to it first, then the split or merge uses the larger number. LIKELY the same for damage.

### 4.7 Standing up, gather hops and idle behaviour
Both gather hops and idle hops come from one per-body cycle, **driven by that body's own tick counter**. It is not tied to music, animation or a global clock. CONFIRMED (T), and the periods agree with the measurements below.

**The cycle.** "Up" is the direction opposite to gravity, so it follows the tilt.

| Phase | What happens each tick | Ends when |
|---|---|---|
| A. Settle | righting push, strength 0.05 | the wait W has passed **and** planting succeeds (tried every tick after that) |
| B. Planted | the planted points are held exactly in place: current and previous positions are both reset, so they have no velocity | P + 1 ticks have passed; then the body hops |
| C. After a hop | righting push, strength 0.1 | 71 ticks have passed **and** planting succeeds (tried every tick after that) |

- After C the cycle returns to B. On flat ground the hop period is therefore **71 + P + 1** ticks.
- *Righting push:* every point moves by strength x s along the tangent (about the stored centre, 5.5.1), in the direction that turns point 0 (the top, where the hair is) towards up by the shorter way. With angle a between point 0 and up, s = sin a up to 90 degrees and 2 - sin a beyond, so it reaches 2 when upside down. Only current positions move, so it adds velocity.
- *Planting:* the candidates are the ring points with index from floor(N/3) + 1 to floor(2N/3), that is, the lower third. Each candidate that was pushed out of a surface this step, in a direction within about 45 degrees of up (cosine at least 0.71), is planted where it is. Planting succeeds if at least one is.
- *Support test:* at least one planted point must still be touching something, with a solid surface between 1 u above and 5 u below its planted position. **Object surfaces count as well as fixed terrain** (corrected): movers, elastic objects such as flowers, and the solid parts of characters; water surfaces do not. CONFIRMED (T), and by measurement: on the flowers of 2-1 a blob holding gather hops with the normal period of 72. If it fails in phase B, the points are released. If it fails at the moment of the hop, there is **no kick**, but phase C starts anyway.

**The hop.** Added once to current positions, so it becomes velocity:
- all points: 0.4 h sideways, and 2.0 r along up;
- the top points, with index below floor(N/4) or above floor(3N/4), get a further 4.0 r along up, so 6.0 r in total.

| Situation | W | P | Period on flat ground | h (positive = right) | r (uniform random) |
|---|---|---|---|---|---|
| Gather held | 60 (*) | 0 | **72** | 5 x sine of the angle from up to the direction of the main group's centre, rounded towards 0. One lone body: 0 | 0.417 to 0.583 |
| Idle: standing | 60 (*) | 30 | **102** | random integer -5 to 4, then +1, or -1 if the group centre is to the left. One lone body: so -4 to 5 | 0.5 to 0.85 |
| Idle: wandering | 60 (*) | 0 | 72 | random 1 to 4, with a direction that is kept between hops | 0.417 to 0.583 |
| Repeated tapping of one tilt button | 60 (*) | 0 | 72 | 5 towards that side | 0.417 to 0.583 |

(*) 20 instead of 60 before the stage has started. For standing, W is 60 if this body was the one that started the stage, or if it came from another idle activity. Otherwise no wait was found, so W = 0 (LIKELY).

**Gather.** CONFIRMED (T)
- It starts once the button has been held 12 ticks, and only while the body is **supported**: the sum of this step's push-outs from fixed terrain points within 45 degrees of up.
- First hop on flat ground: 12 + 61 + 1 = 74 ticks after the press.
- It ends when the button is released, or on a **hard knock**: the sum of all push-outs in one step is longer than 3 u and points more than 45 degrees away from up. With the button still held, it starts again as soon as the body is supported.
- The cycle is **not reset** when gather ends. When gather starts again on the same body:
  - if it stopped in phase C, the body hops at once (if the support test passes);
  - if it stopped in phase B, it re-plants and hops one tick later;
  - if it stopped in phase A, the old count continues.
- A merged or split body is new, so it starts at phase A with a count of 0.
- Buttons count only while the level has control enabled. Stages switch it on with an event after their opening.
- In water there is no hop. Each tick all points move toward the group centre by 0.05 x (the vector to it, shortened to length 1 if longer).

*Check against the measurements:*

| Measured | Reading |
|---|---|
| Size 1: 440, 512, 584, 656 | Period 72, as predicted. Holding from 27 or 127 gives the same result because control was not yet enabled; 440 - 74 puts that at about frame 366 (DERIVED) |
| Size 2 held from 80: first hop 155 | 75 frames, against 74 plus latency |
| Size 2 held from 20: first hop 106 | 11 frames later than that. LIKELY waiting for support in the hollow after eating |
| Merge at 233, hops at 306 and 378 | Period 72. The first is 62 ticks after the new body was supported, LIKELY about 11 ticks after the merge |
| Irregular hops in the hollow | LIKELY hard knocks ending and restarting gather during phase C, each giving an immediate hop |

A direct test: on flat ground, release after a hop and press again within a second. The next hop should come about 12 ticks after the press, not 74.

**Idle activities.** CONFIRMED (T)
- *Start:* the body has been nearly still for 61 ticks in a row (centroid speed^2 below 0.01, so under 0.1 u/step) and is supported. Before the stage has started: 11 ticks with speed^2 below 0.1, and always "standing".
- One activity is then drawn at random, equally likely among a list that depends on the mood (0 to 100). Draws that cannot apply are repeated, on the next tick when starting from rest:

| Mood | List |
|---|---|
| 0 to 30 | standing, wandering, fidgeting, quarrel/self-split, group activity |
| 31 to 89 | standing, wandering, fidgeting, and three group activities |
| 90 to 100 | standing, wandering, fidgeting, and two group activities |

- Each activity lasts a while, then, once planted, another is drawn:
  - *Standing:* 300 to 599 ticks. The cycle above, with neutral face.
  - *Wandering:* 300 to 599 ticks. At first the direction is towards the group centre (right for a lone body). At each hop there is a chance of reversing, with a new size 1 to 4: 0% at first, rising 20 points per hop, and back to 0 after a reversal.
  - *Fidgeting:* stays planted and **never hops**, with an extra righting push of 0.1 every tick. Plays a random expression (SCENERY_SPEC 4.5), lasting 120 to 300 ticks or as long as its voice clip.
  - *Quarrel/self-split:* only after two other activities. With another body within 100 u it faces that body for about 480 ticks. A **lone body of size 2 or more splits by itself**: it sheds a random 1 to floor(n/2) units.
- Mood starts at 0 (LIKELY). Good events raise it, for example eating fruit by 10, and damage lowers it.
- The group activities (songs and games between bodies) are UNKNOWN.

*What ends idling:* a hard knock (as above), gather, a jump release, a split, eating, entering water, or a nearby object that takes control of the body. The body then returns to ordinary behaviour, and stillness is counted again. I found **no test of the tilt buttons** in the idle activities. Whether a tilted idle body keeps hopping should be measured.

*Check against the measurements:* hops at 531 and 633 are 102 apart, as predicted for standing. The righting should start 61 + 31 = 92 ticks before the first hop, at about frame 439, and becomes visible slightly later. Kicks of +1.2 and -0.4 u are h = 3 and -1. The formula gives the top points 3.0 to 5.1 u, against 2.8 and 4.5 measured. The small shortfall is LIKELY gravity and springs within the measured frame.

**Tapping gesture.** Five presses of the same tilt button within 60 ticks, without pressing the other, makes supported bodies hop to that side as in the table, for about 5 s. CONFIRMED (T)

---

## 5. Terrain collision

### 5.1 Representation
- Terrain is **one-sided straight line segments**. No thickness, no polygons, no curves. CONFIRMED (T+D)
- Each segment joins two entries of a shared vertex list. With unit direction t from start to end, the open side is to the left (normal (-t_y, t_x)) and the solid side is to the right. CONFIRMED (T)
- Segments are grouped. Each group carries a friction value and a sticky flag. CONFIRMED (T+D)
- A quadtree narrows the candidates. **It also sets the order in which segments are handled, and that order changes the result** (corrected): see 5.2.1. CONFIRMED (T)

### 5.2 Detection and response
Only ring **points** are tested against terrain, not ring edges. CONFIRMED (T)
- A point hits a segment when the straight line **from the body's previous centroid to the point's current position** crosses it toward the solid side. This prevents tunnelling: a point cannot stay on the far side of a wall from the body.
- Response: the point moves to its perpendicular projection on the segment's line. Full correction, no skin, no slop. CONFIRMED (T)
- The previous position is not moved (e = 0). The correction therefore also becomes velocity, which removes the inward motion. CONFIRMED (T+D)
- **Restitution: none.** There is no bounce coefficient; visible bounce comes from the springs. Special bouncy objects are handled separately. CONFIRMED (T+D)
- Centroid protection, for each segment, just before its point tests. CONFIRMED (T)
  - If the path from the previous centroid to the new centroid C crosses the segment towards the solid side, C is set to the crossing at once. Segments handled later see the shorter path.
  - At the end of the current pass (5.2.1), 1 u along the open-side normal of the last segment crossed is added to C.
  - The point tests of this step use the previous centroid, so they do not change. What changes is C: for later passes and zone tests, for the anti-stretch limit, and as the previous centroid of the next step.

**The exact hit test** for point P, with C0 the previous centroid and a segment from A to B. CONFIRMED (T). All must hold:
1. The point's **stored box** overlaps the segment's box: larger x of the first > smaller x of the second, larger x of the second >= smaller x of the first, and the same for y. The stored box is the upright box around C0 and P, but **it can be out of date** (corrected, see "The stored point box" below).
2. P lies further to the solid side than C0: t_x (P - C0)_y - t_y (P - C0)_x < 0, with t the direction from A to B.
3. C0 and P are on opposite sides of the segment's line, or one of them is on it.
4. A and B are strictly on opposite sides of the line through C0 and P. A line exactly through an end does not count.

Tests 2 to 4 use P as it is now. All tests are in single precision, without tolerances. These four are the only ways a point can be left alone once its segment is visited: there is no limit on contacts, no list of candidates made beforehand, no mark for points already handled, and no special treatment of corners or neighbouring segments. (The limit of N/2 in 5.3 stops friction only, never the correction.) CONFIRMED (T)

**The stored point box.** CONFIRMED (T)
- Each ring point has its own box. It is made at the start of the collision stage, from P after integration and C0.
- It is made again, from the new P and C0, when a contact or a push from another blob moves that point. Only that point's box is renewed.
- **The pushes of `kawa` and `toppu` / `pitching_toppu` do not renew it.** They move the points in pass 3 (OBJECTS_SPEC 7.1, 7.3), so in the rest of pass 3 and in pass 4 test 1 still uses the place **before** the push, while tests 2 to 4 use the place after it. The blob's search box (5.2.1) is not enlarged by these pushes either.
- The point tests of fixed terrain, movers and elastic objects all begin with this same stored box.
- Result: a point that a push carries across a **short** segment is missed in that step if its box from before the push does not reach the segment. If the box is up to date, test 1 can never reject a true crossing. Long segments are hardly affected, because the old box usually overlaps them too.
- The next step makes all boxes afresh, so the point is then corrected, unless a new push carries it across again in the same way.

*Example, stage 5-5 (y up).* CONFIRMED (D) for the data, DERIVED for the result. The slope's foot runs from (-1355.90, -1107.05) to (-1353.16, -1109.84). A `kawa` (speed 1, width 0) runs level from (-1271.0, -1106.4) to (-1345.0, -1106.4), and moves every point below its line 1.0 u to the left while the centre is within R(n) of it (7.32 u for size 2).
- With the kawa acting and C0 right of x = -1353.16, a point is missed if P_x **before** the push was above -1353.16, so if P_x after it is above -1354.16.
- The push alone adds 0.71 u of depth behind this slope. A missed point therefore lies less than about 0.7 u behind it, and was in front of it or on the level floor before the push.

### 5.2.1 Order of the contacts
CONFIRMED (T), except as noted. The order matters because each contact moves its point at once, and the next test sees the moved point.

**Passes.** For each body in order of creation, after blob against blob for all bodies:

| Pass | What is tested |
|---|---|
| 1 | bodies of water. Movers near the blob also bring their surfaces up to date here (see below), without contacts |
| 2 | water surfaces |
| 3 | **all segments of movers, elastic and other solid objects, mixed with the zones** (toppu, kaze, kawa, loco_katasa) |
| 4 | **fixed terrain**, and gravity boxes |

**Loops inside a pass.**
- Outermost: **segments**, in the order given by the tree. For each segment: centroid protection, then the **points 0 to N - 1**. Each hit is handled completely (friction, then position) before the next point is tested. This confirms your measurement.
- A segment is visited once per body and step. A point pushed off one segment by a later one is not tested against the first again.
- **Groups play no part in this.** They only set friction, the sticky flag and event links, and their file order sets the order of insertion. Centroid protection goes by segment, not by group.
- The limit of N/2 friction contacts counts all contacts of the step together, in this order, so moving surfaces come before fixed terrain.

**The tree.** One tree for the whole level, made once at loading, with all nodes present from the start. Each node keeps a separate list for each pass.
- *Root:* centred on (0, 0), with size W x H, where W and H are the width and height in the bounds record (6.2) **plus 0.01 each**.
- *Division:* every node has four equal quarters, all the way down to the same depth D. Nothing is split or limited by the number of segments.
- *Depth:* D is the smallest number for which W / 2^(D+1) and H / 2^(D+1) are both below 20, but at most 7 (the root is depth 0).

| Larger of W and H | 640 to 1279 | 1280 to 2559 | 2560 and more |
|---|---|---|---|
| D | 5 | 6 | 7 |

- *Node box:* centre +/- (W / 2^(d+1) + 0.01) in x at depth d, and the same with H in y. The 0.01 is added once per node, not summed over the levels.

**Which node keeps a segment.** Take the segment's upright box and its centre M. Start at the root and repeat:
1. Choose the quarter by M: right if M_x > node centre x, otherwise left; upper if M_y > node centre y, otherwise lower. Exactly on the border goes left or down.
2. If that quarter's box (with its 0.01) contains the segment's whole box, touching allowed, go down into it. Otherwise stop.

The segment is kept by the node where this stops, or at depth D. It is in **one node only**. A segment that crosses a dividing line by more than the 0.01 stays in the larger node, however short it is.

**Order of insertion.** Fixed terrain goes in at loading, groups in file order and segments in file order. Each new entry goes to the **front** of its node's list.

**Order of a query.**
1. First the node's own list, from the front: **newest first**. For fixed terrain this is descending file order within one node.
2. Then the quarters whose box overlaps the query box, each completely with its own quarters: **lower left, lower right, upper left, upper right**.

So large nodes come first: a segment lying across a main dividing line is handled before all short segments around it. Entries of a node are used only if their own box overlaps the query box. The test is larger x of the query > smaller x of the entry, and larger x of the entry >= smaller x of the query, and the same for y. For quarters the equal signs are the other way round. The root's list is always looked at.

**The query box** is the upright box around:
- all ring points as they are at the start of the collision stage;
- all ring points at the start of the step, before integration;
- the previous centroid.

There is no margin. The box is **live**: when a contact moves a point outside it, it grows at once to include the point (likewise for a corrected centroid), and the rest of the search uses the larger box. It never shrinks within a step. The pushes of kawa and toppu do not enlarge it (5.2, "The stored point box").

**Test data (DERIVED, my own rebuild of the tree from the level file).** Stage 1-1, W x H 3600 x 2800, D = 7, 1,479 fixed segments numbered from 0 in file order through all groups:

| Depth | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| Segments kept | 12 | 12 | 24 | 31 | 71 | 136 | 205 | 988 |

A query with the box x -560 to -520, y 500 to 540 gives, in this order (one group of brackets per node): (1165, 1068), (1158, 1074, 1070), (1157, 1075), (1164, 1163, 1162, 1161, 1160, 1159, 1073, 1072, 1071), (1069), (425, 424, 423, 422), (89).

**Movers and elastic objects.** They use the same tree, the same rule for the node, and the same order of search, in pass 3.
- *At loading* the segments go in object by object: depth first through the object tree, parents before children, in file order. So the last object of the level and its last segment come first **within a node**, as you measured. Across nodes the tree order above applies.
- *Re-insertion:* a segment whose position is updated is taken out and put in again, which can change its node and puts it at the **front** of the list. So surfaces that moved recently come before those that have stayed still, whatever the file order.
- *Movers:* all segments of the object are re-inserted together, in file order, so its last segment is again first. This happens only when the mover moved in this tick or shortly before, and only in pass 1 of the first blob whose box overlaps the mover's box, at most once per tick. If one blob refreshes several movers, the one refreshed last comes first.
- *Elastic objects (softbody, jumpbody):* at each update of the object, every segment with an end that moved is re-inserted, in file order. The others stay where they are.
- The box of a moving segment covers its old and new positions; its centre M is the centre of that box.
- The solid parts of bottyoro and chuppa are tested in the blob-against-blob pass, so before all four passes. Rolling objects, drums and similar: LIKELY the same as movers.

### 5.3 Friction
- v_t = (P - P_prev) . t, measured before the position correction. The previous position moves by t x clamp(mu v_t, -0.75, 0.75). CONFIRMED (T)
- So tangential velocity is multiplied by (1 - mu), about 0.4, per contacting point per step, up to the clamp.
- Only the first N/2 contacts per body per step get friction, in the order of 5.2.1 and counting all passes together. CONFIRMED (T)
- mu is the group's own value, or the stage default when the stored value is -10000 (meaning "use default"). CONFIRMED (T+D)
- Across all 171 level blocks, explicit values run from -0.2 to 0.6, plus a few segments at 2.0. About 60% of segments use the default. **Negative friction occurs widely in the data; it speeds sliding up.** CONFIRMED (D) for the values, (T) for the effect.

### 5.4 Moving surfaces
- Before friction, the point velocity has a surface velocity subtracted. For movers this is rate x (movement of the segment's start point + movement of its end point) per tick, with rate usually 0.9: **about 1.8 times the surface's real speed, not 1.0** (details in SCENERY_SPEC 3.5). CONFIRMED (T)
- The position correction is unaffected by this. Detection covers the area swept by the segment during the step. CONFIRMED (T)

### 5.5 Regions that change the physics
- **Water.** CONFIRMED (T+D)
  - Gravity is replaced by an *upward* pull along the camera's up direction: 0.0196 x buoyancy. Buoyancy is 4.0 in 27 of 28 placements, giving +0.0784 u/step^2 upward (1.0 in the other).
  - Velocity retained per step becomes 0.9.
  - Moving less than 5 u from the surface scales the pull by (distance / 3).
  - The body counts as grounded, with world up as its contact direction, and one jump multiplier is 0.3.
  - *Swimming:* a righting push of 0.1 per tick acts all the time (as in 4.7). While the tilt is above 20 degrees, every point also moves 0.05 u per tick **at right angles to the gravity vector, that is along the screen and so turned by the tilt in world axes**, towards the side gravity pulls to. The direction follows the gravity vector of this step: CONFIRMED (T). The length 0.05 is confirmed by your measurement. I could not see in the code whether the direction vector is made unit length first.
  - *Body deep in the water:* the deep test alone gives the water's pull and damping, but no swimming, so no clip and no push. Swimming needs the surface test, whose box test needs overlap in x **and** y (confirms your measurement).
  - *Jump out:* while the tilt is above 20 degrees and the body touches a solid surface, every point gains 3.8 u/step upward, at most once per 120 ticks. See also OBJECTS_SPEC 13.4.
- **Gravity box.** CONFIRMED (T+D) Gravity magnitude becomes 0.0196 x the box's power, in the normal (tilting) direction. This is the same scale as the stage value of 5.0. Only three placements exist: -3.5, -0.8 and 0.15 (negative pulls upward). A fixed direction is supported but unused.
- **Stiffness areas** (node type loco_katasa). CONFIRMED (T+D) They set the spring multiplier m of section 1.8 to the stored value, with the same cap. Common values: 20, 30, 12 and 100. The first area found counts. **Both** tests must pass:
  1. *Box test:* the blob's upright bounding box overlaps the area's upright bounding box. The blob's box covers all ring points before and after the step. The area's box covers the centre line widened by h to each side, **without round ends and without R(n)**.
  2. *Distance test:* the centroid is within h + R(n) of the centre line, round ends included.

  Beyond the ends of the line, the box test is the one that decides. For an upright or level line the area is therefore a plain rectangle that the blob's box must touch.

  *Check against the measurements* (stage 1-1, value 3). The line is vertical, x = -537, y = 505 to 555, h = 39.99, so the box is x -577 to -497, **y 505 to 555**. The bowl there has a narrow hole at its bottom, about (-541, 515).
  - *Size 1, about 40 u:* the blob drops through the hole, and its top passes y = 505 only about 8 u below the line's end. C2 then needs 17 ticks. A simulation with these rules puts the switch 40.4 to 44.9 u from the line, against 39.7 to 41.7 measured. The 40 u is a coincidence, not the radius.
  - *Size 2, case A:* also through the hole. The simulated full jump lands after 69 ticks, with a push of 3.4 u four ticks later, as measured. It then slips down, its top passes y = 505 about 85 ticks after the jump (87 measured), and m falls at once because C2 was filled in flight. 18 u from the line is y = 487.
  - *Size 2, case B:* above the area. 28 u from the line is y = 583, so the blob's bottom is above 555. Simulated: m = 1 from tick 29 to 51 after the release; measured 35 to 48. The difference is LIKELY the ceiling contact and the starting position. The push-outs themselves do not affect m.
  - *Tilting without a jump:* the blob stays in the bowl, so its box always overlaps and m stays 3.
  - Prediction to test: in case A, m should also be 1 in the upper part of the flight, about frames 69 to 90.

### 5.5.1 Which centre and which distance each zone test uses
**In short:** every zone test uses the **new** centre of this step. The kaze wind looks different only because its pull begins one step after the test, and that pull uses the stored centre.

**The centre C.** CONFIRMED (T)
- At the start of each step's collision stage, C is worked out as the mean of the points at that moment: after integration, springs, events and behaviour rules, and **before any contact of this step**. All zone tests of that stage use it.
- C is not worked out again when contacts, pushes from other blobs or a toppu or kawa then move the points. The one change is the centroid protection of 5.2, which can shift it during the passes.
- The same value stays as the "stored centre" for the event and behaviour parts of the next step.
- So C differs from the mean of the points you read at the end of a step. The contacts alone raise that mean by about 0.1 u for a resting or rolling body of size 2, and by 0.2 to 0.5 u on landing (DERIVED, simulation).

**Two tests, both needed.** CONFIRMED (T)
1. *Box test, for every zone:* the blob's upright box (all ring points before and after the step) must overlap the zone's upright box. For a zone made of a line from A to B with half-width w and unit direction u, that box is x from min(A_x, B_x) - w |u_y| to max(A_x, B_x) + w |u_y|, and y from min(A_y, B_y) - w |u_x| to max(A_y, B_y) + w |u_x|. This is the box around the bare rectangle: **no round ends and no R(n)**.
2. *Centre test*, as in the table.

| Zone | Centre test (distance from C to the line A-B) | Takes effect |
|---|---|---|
| toppu | at most h + R(n), or h alone with detect_center. **No round ends:** C must lie between the two ends, measured along the line | at once: current positions are pushed in the same collision stage |
| kawa | at most w + R(n), round ends included. Every tube counts, the first match only | at once, in the same collision stage |
| kaze | at most w + R(n), round ends included, for **every tube except the last** | noted now; the pull starts in the event part of the next step, using the stored centre for the pull direction and for the test that the tube's end is passed |
| loco_katasa | at most h + R(n), round ends included | in the behaviour part of the next step (1.8) |
| gravity_box | **none: the box test alone decides** | gravity for the next step |
| water, body of water | C inside the four-cornered area. **No radius** | pull and damping for the next step |
| water, surface | see below. **No radius** | as above |

- R(n) is always the nominal radius of 1.2, not the present shape or a growing body's present size.
- Order for one body: the body of water, water surfaces, then kaze, toppu, kawa and loco_katasa mixed with the surfaces of moving and elastic objects, then gravity boxes and fixed terrain (5.2.1). (Corrected: moving surfaces are not a pass of their own.) If water and a gravity box both apply, the pull of the gravity box replaces the water's, while the water's damping stays.

**Kaze.** CONFIRMED (T)
- **The last tube of the path does not catch blobs.** It only carries those already in the wind. (With the direction reversed by its switch, it is the first tube instead.) A wind with only two path points therefore never catches anyone; these occur only in the demo level "trial02". CONFIRMED (T+D)
- To be caught, the body must also be free: not already carried or held by something, not a stray, and not released by the same wind within the last 120 ticks.
- *Your measurement (18.05 to 20.04 u, width 20, size 1):* R(n) is part of the test, so the limit is 25.18 u. But near the start of the path the **box test** decides, because the box has no round end. Example, the wind of stage 1-1: the first tube runs from (287.6, -617.2) to (310.0, -636.9), so its box is x 274.4 to 323.2, y -651.9 to -602.2. A blob falling towards the start is caught when its lowest point passes y = -602.2. Simulated with falls at 1.2 to 2.4 u per step, the centre is then 19.2 to 20.6 u from the path. The pull first shows in the **next** step, about 2 u further on, at roughly 18 u. That fits 20.04 as the last step without wind and 18.05 as the first with it. So the 20 u is a coincidence of this tube's slope, not the width. LIKELY your case; I assumed the place. (The simulated numbers are DERIVED.)
- *Test:* approach the middle of a long straight tube from the side. A size-1 blob should be caught at about 25 u, a size-5 blob at about 31.6 u.

**Kawa.** CONFIRMED (T)
- At width 0 the limit for size 2 is R(2) = 7.32 u, from C **before** contacts. The 7.6 u you saw accepted is LIKELY the centre read at the end of the step, after contacts had moved the points: the difference of 0.28 u is within what contacts do (above).
- At width 0 the zone's box is just the upright box around the line itself, and it must overlap the blob's box.

**Water surface.** CONFIRMED (T). For each piece of the surface line that passes the box test:
- If the straight path of C since the previous collision stage crosses the piece, the body is in the water if it moved to the lower side; a move to the upper side does not count as being in the water.
- Otherwise take the line through C along the water's pull direction, 1000 x the pull long each way (78.4 u at buoyancy 4). The body is in the water if this line crosses the piece and C is on the lower side.
- The "distance from the surface" in the 5 u rule of 5.5 is measured along that line. In the step in which C crosses the surface, the length of C's path in the step is used instead.
- Water is ignored while C is inside one of the two dry boxes a piece of water can have.

**The water tests exactly.** CONFIRMED (T). Coordinates y up; C = the centre of this collision stage (5.5.1), C0 = the stored centre of the step before. Both tests come in the collision stage of each body, before all contacts: first the deep test (pass 1), then the surface test (pass 2), each for every piece found by the search box.

*The line.* For the water's local frame let s_x be its x scale and phi its present turn. Phi is the value of **this** step: it is moved toward minus the tilt and the line is rebuilt in the water's own update, which comes before the collision stage. Point i (0 to N - 1):
- a_i = s_x (100 i / (N - 1) - 50) + offset_x;
- e_i = offset_y + wave_high x h_i for 0 < i < N - 1, and **e = offset_y for the two end points** (their h is not used here);
- world point = pos + (a_i - e_i sin phi, a_i tan phi + e_i cos phi).
- So e acts along the turned axis (cos phi upward, -sin phi sideways), with x of each a_i kept. This is the formula you use; the difference in your case lies in the deep test.
- The pieces of the surface take their end points from this line (refreshed in the deep test of the same step, OBJECTS_SPEC 13.4).

*Deep test.* The area is the four-cornered polygon, in this order:
1. the left end of the line, lowered: a = -50 s_x + offset_x, e = offset_y - 5, turned as above with this step's phi;
2. the right end, lowered in the same way;
3. the bottom right corner;
4. the bottom left corner. Both bottom corners are fixed at load, 100 x scale y below the surface (OBJECTS_SPEC 13.4).
- C is inside if for each edge k (corner k to corner k + 1, the last back to corner 1): (P_k+1 - P_k) x (C - P_k+1) <= 0, with a x b = a_x b_y - a_y b_x. A single positive value means outside.
- **The top of this area is the straight line between the two lowered ends. The wave heights play no part in it.** A body in a wave crest can be above the surface line and still inside this area.
- Inside: the body is in the water. Gravity of the next step = the pull (0.0196 x buoyance along the camera's up, 0.0784 u/step^2), damping = resistance. Unless C is inside a dry box.

*Surface test,* for each surface piece from A to B (A the left point), in the order the tree gives them:
1. *Crossing branch,* only if the upright box around C0 and C overlaps the piece's box (strict on the larger side, as in 5.2). The line C0 to C must cross the piece, both parameters between 0 and 1 inclusive (none if the two lines are parallel within 1.2e-7).
   - If it crosses and (B - A) x (C - C0) < 0, that is a move toward the lower side: in the water, with gravity = pull and damping = resistance, and the body counts as found by the surface test (swimming, 1.10).
   - If it crosses, also the splash (OBJECTS_SPEC 13.4). Then, if |C - C0| < 5, the gravity of the next step is multiplied by |C - C0| / 3, whichever way it crossed. **The piece is then done**; the other branch is not run for it.
2. *Line branch,* when the box does not overlap or there is no crossing. Take the segment from C - 1000 G to C + 1000 G, with G the pull vector (camera up x 0.0784, so 78.4 u each way), and its crossing X with the piece, both parameters between 0 and 1.
   - If there is one and (B - A) x (C - B) < 0 (C on the lower side of the piece's line), it is in the water as above, also counting as found.
   - **"Below" is this side test against the piece's line, not a comparison of heights.**
   - Then, if q = |C - X| < 5, gravity is multiplied by q / 3, whichever side C is on.
- **Nothing in the surface test takes a body out of the water.** A body above the surface keeps what the deep test or an earlier piece set; only the factor q / 3 (or |C - C0| / 3) is applied to it. So in your case: if C is inside the deep area, its gravity is the pull, multiplied by q / 3 = 2.16 / 3 = 0.72. That is upward, as in water.
- *Several pieces:* each one that applies sets gravity anew to the pull, which removes factors applied before. Each factor multiplies what is there at that moment, so two pieces with q < 5 multiply twice. With pieces in tree order, the last piece that sets the pull, and every factor after it, decide.
- The test is skipped entirely while C is inside one of the water's two dry boxes.

### 5.6 Checks for a reimplementation (DERIVED, flat floor)

| n | Rest width x height (u) | Roll speed at 30 degree tilt, no assist (u/step) |
|---|---|---|
| 1 | 11.0 x 8.1 | 0.68 |
| 5 | 24.5 x 17.8 | 0.78 |
| 10 | 34.7 x 25.2 | 0.83 |
| 20 | 49.7 x 36.1 | 0.86 |

With springs at the full 10x rolling multiplier but without the tangential nudge, roll speed becomes 0.87 to 1.04 u/step. These come from my own re-simulation, not from measuring the running game.

---

## 6. Level collision geometry

Applies to the 171 decompressed blocks whose first dword is 0xFFFFFFFF. All 171 parsed with the layout below and no exceptions. Values are little-endian; offsets are in bytes. Archive and texture formats are covered elsewhere.

### 6.1 Pointers
CONFIRMED (T+D)
- Header: dword 0 is 0xFFFFFFFF, dword 1 is 0, dword 2 is the pointer to the **root record**, dword 3 is the pointer to the **relocation list**.
- A stored pointer has flags in its low 2 bits. Bit 0 set: an offset into this block. Bit 1 set: a reference by name to another file (skip these for collision).
- Offset from the start of the block = value AND 0x03FFFFFC. The top 6 bits are a segment number, always 0 here.
- The relocation list is a zero-terminated array of encoded pointers, each giving the position of one pointer field. It can be ignored if you decode pointers as you follow them.

### 6.2 Root record
CONFIRMED (T+D)

| Offset | Content |
|---|---|
| +8 | pointer to the scene record; its own +8 points to the root node of the object tree |
| +12 | pointer to the **fixed collision mesh** |
| +16 | pointer to the bounds record |

Bounds record: floats x, y, width, height at +0 to +12 (lower-left corner first), tile columns at +24, tile rows at +28, tile size as a float at +32. Tiles hold scenery drawing, not collision. Every level is centred on the origin. A body whose centre passes half the width or height from the origin is removed.

### 6.3 Collision mesh record
Used for fixed terrain and for objects. CONFIRMED (T+D)

| Offset | Content |
|---|---|
| +0 | vertex count |
| +4 | pointer to vertices: 2 floats each (x, y) |
| +8 | group count |
| +12 | pointer to groups, 32 bytes each |

| Group offset | Content |
|---|---|
| +0 | segment count |
| +4 | pointer to segments: 2 signed 16-bit vertex indices each (start, end) |
| +8 | friction float; -10000 means "use the stage default" |
| +12 | sticky flag (non-zero = bodies can cling) |
| +16 to +31 | event links; not needed for shape |

- There is no outline record. **Outlines are implied by shared vertex indices**: follow end to start. 99.9% of vertices have exactly one segment in and one out, so nearly everything forms closed loops.
- A loop can span several groups when its friction changes along the way, so join segments across groups, not within one.
- When building outlines, ignore the file order of segments: it is not sequential along an outline. Keep it for collision, where it matters (5.2.1).

### 6.4 Which side is solid
CONFIRMED (T), and checked against data (D)
- Open space is to the **left** of start to end; solid is to the right (y up).
- Floors run left to right. Ceilings run right to left. This held below and above every player start marker where a surface was found.
- A solid island is therefore a **clockwise** loop. A counter-clockwise loop is a hollow enclosing open space. Nearly all loops are clockwise.
- An engine that needs filled polygons should respect this rather than treating every loop as solid.

### 6.5 Units and true scale
CONFIRMED (T+D)
- Fixed-terrain vertices are used **as stored**: no scale, offset or axis flip. They are in the same world units as blob points, radius, gravity and speed. y is up.
- **Import at 1:1 and use R(n) = 5.1766 sqrt(n) u.**

| Reference | u | In size-1 radii |
|---|---|---|
| Size-1 blob diameter | 10.35 | 2 |
| Size-20 blob diameter | 46.3 | 8.9 |
| Screen at zoom 1.0 | 240 x 136 | 46 x 26 |
| Full jump, centroid rise | 58 | 11 |
| Typical stage bounds | 4,000 to 14,000 wide, 1,600 to 6,800 high | about 770 to 2,700 wide |

- Fixed terrain ranges from 17 segments (special rooms) to 15,015; full stages mostly have 1,500 to 9,000. Median segment length in four sampled stages was about 3 to 9 u. That is comparable to blob point spacing (2.9 to 7.3 u), so decimating outlines heavily will change rolling behaviour.
- If you rescale (for example to pixels at k px per u), scale lengths, gravity, J_a x J_b, the friction clamp 0.75, the centre-push cap 0.85, the 1 u centroid offset and S by k. Scale the 0.025 merge threshold by k^2. Ratios, d, mu, angles and tick counts do not change. DERIVED
- Check: running the rules in this document on the real fixed terrain of four levels, a size-1 blob placed at the start marker fell and settled on the ground in three. In the fourth it was still rolling on a slope after 900 steps. DERIVED

### 6.6 Objects that carry collision
- Tree node: name pointer at +0, property count at +24, pointer to properties at +28, child count at +40, pointer to an array of child pointers at +44. CONFIRMED (T+D)
- Property: 16 bytes, with name pointer at +0, 16-bit type at +4 and value pointer at +12. Types: 9 float, 16 three floats, 45 angle in radians, 26 collision mesh record (6.3), 1 and 7 integer. CONFIRMED (D); the meanings match how the program uses them (T).
- Most objects start with the properties "pos", "rotZ" and "scale". Those with a mesh have a property named "collision".
- Object vertices are **local**. World position = pos + Rotate(rotZ, counter-clockwise) (scale x local), then the parent's transform if it has one. CONFIRMED (T)
- About 10% of object meshes have non-uniform scale and a few are mirrored. How mirroring affects the solid side: UNKNOWN.
- Meshes appear on movers, rotating parts, bumpers, keyboard-like platforms, drums and cranes. Some nodes use the same mesh type only as trigger areas (names containing "trigger"): do not make those solid.
- Nodes named "edit_collision" are level-editor pieces and are not built as terrain in normal loading. LIKELY
- Where a mover sits at time 0 may also depend on its animation, which I did not extract: LIKELY that "pos" is the resting place, UNKNOWN for its path.
- Soft scenery (jelly-like bodies and stages) uses a different property, "collisionmesh", of type 48. Layout not documented here.
- The node named "start" gives the player's starting point in "pos". Play begins with one body of size 1 there. CONFIRMED (T+D)

---

## 7. Text setting files

All text and cnf files in the first archive were read. **None holds blob-body, tilt, jump, split or merge values.** Those come only from the stage table (section 0) and from values built into the program.
- The blob colour file contains only RGB colours for the six characters. It is loaded and used as the body colour. CONFIRMED (T+D)
- The short blob text file holds a sight distance and angle. I found no reference to it in the program, so it appears unused. LIKELY
- The others tune enemies and scenery. Their velocity values use the same u/step unit as this document. Three were traced:

| Object | Effect on a blob | Label |
|---|---|---|
| Plant launcher (riding type) | stops the body, then sets it moving at 13.0 u/step straight up (world axis) | CONFIRMED (T+D) |
| Laughing face | adds random 4.0 to 5.0 u/step along the object's up and -1.5 to +1.5 sideways | CONFIRMED (T+D) |
| Sucking character, on touch | adds 7.0 u/step away from it | CONFIRMED (T+D) for size; direction LIKELY |

- The sucking character's file also lists a launch strength of 11.0. The program never looks that name up, so **do not use it**. CONFIRMED (T)
- All other values in those files are untraced. Treat them as UNKNOWN until checked.

---

## 8. Not established
- Idle activities that need several bodies (4.7), and whether tilting alone ends an idle activity in practice.
- Special objects, wind and movers are not covered here: see OBJECTS_SPEC.md and SCENERY_SPEC.md section 3.
- I have not run the game myself. Where the text says "measured", the numbers were supplied to me; everything else comes from analysis and data.
