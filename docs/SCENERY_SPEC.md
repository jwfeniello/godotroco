# Scenery, animation, character drawing and camera reference

Facts only: data layouts, constants, formulas and observed behaviour. No code from the original program. Companion to OBJECTS_SPEC.md (object behaviour) and PHYSICS_SPEC.md, which defines the world units, pointers, root record, bounds record, object-tree nodes and property entries used here (sections 6.1, 6.2 and 6.6 there).

**Labels**
- **CONFIRMED (T)**: traced in the program. **(D)**: read or checked in the data. **(T+D)**: both.
- **DERIVED**: worked out from confirmed values.
- **LIKELY**: strongly implied, one link not traced.
- **UNKNOWN**: not established. Do not guess from here.

All values are little-endian. Offsets are in bytes. Lengths are world units (u), y up. "Tick" = one display refresh, about 1/60 s.

**What was checked.** All 171 level blocks were parsed with the layouts below: 8,288 tile meshes, 540,000 tile strips, 312,000 strips on objects and 145,000 animation curves, with no exceptions. The first stage (block 150765568) was drawn by a private renderer that follows only these rules. The result shows the orange ground with lighter and darker circles, blue and lilac round trees and bushes, grass tufts, curled shoots, pale background clouds, swaying background flowers and the purple flowers on dark stems, all meeting the collision outlines. Four other stages were also drawn and look plausible. Soft scenery's vertex-to-outline map was checked on 611 meshes (99% of mapped vertices lie on their collision point at rest, and drawn for stage 1-5, where the pieces join the ground pattern without a seam). The six characters' face files were parsed, and the face was drawn in several expressions and body sizes from section 4. Nothing was compared with the running game.

---

## 0. Stage to block table

CONFIRMED (D). Block = file name in the decompressed set. The clear colour fills the screen behind everything; there is no background gradient. CONFIRMED (T)

| Stage | Block | Clear colour (R, G, B) | Stage | Block | Clear colour |
|---|---|---|---|---|---|
| 1-1 | 150765568 | 255, 255, 255 | 3-5 | 050593792 | 102, 167, 255 |
| 1-2 | 197165056 | 230, 242, 250 | 3-6 | 072384512 | 250, 254, 253 |
| 1-3 | 039944192 | 255, 255, 250 | 3-7 | 041385984 | 255, 255, 250 |
| 1-4 | 125698048 | 138, 219, 255 | 3-8 | 090570752 | 120, 50, 68 |
| 1-5 | 045219840 | 255, 255, 250 | 4-1 | 173703168 | 102, 167, 255 |
| 1-6 | 053805056 | 239, 238, 223 | 4-2 | 195690496 | 230, 242, 250 |
| 1-7 | 069337088 | 250, 254, 253 | 4-3 | 121077760 | 65, 100, 145 |
| 1-8 | 095092736 | 120, 50, 68 | 4-4 | 070680576 | 250, 254, 253 |
| 2-1 | 151781376 | 255, 255, 255 | 4-5 | 127991808 | 138, 219, 255 |
| 2-2 | 058490880 | 255, 66, 0 | 4-6 | 052363264 | 138, 219, 255 |
| 2-3 | 067862528 | 239, 238, 223 | 4-7 | 062488576 | 255, 66, 0 |
| 2-4 | 127008768 | 138, 219, 255 | 4-8 | 093159424 | 120, 50, 68 |
| 2-5 | 175046656 | 102, 167, 255 | 5-1 | 153944064 | 255, 255, 255 |
| 2-6 | 118652928 | 65, 100, 145 | 5-2 | 194281472 | 230, 242, 250 |
| 2-7 | 055541760 | 138, 219, 255 | 5-3 | 042729472 | 255, 255, 255 |
| 2-8 | 096665600 | 120, 50, 68 | 5-4 | 131104768 | 138, 219, 255 |
| 3-1 | 060489728 | 255, 66, 0 | 5-5 | 117112832 | 65, 100, 145 |
| 3-2 | 047710208 | 255, 255, 250 | 5-6 | 046202880 | 255, 255, 250 |
| 3-3 | 176521216 | 102, 167, 255 | 5-7 | 066191360 | 239, 238, 223 |
| 3-4 | 130088960 | 138, 219, 255 | 5-8 | 200212480 | 123, 201, 251 |

Nothing in these stages is drawn with a parallax factor: object types for parallax exist in the program, but none of the 171 blocks contains one. Distant scenery is ordinary geometry at low z. CONFIRMED (T+D)

---

## 1. Static scenery

### 1.1 Tile grid
CONFIRMED (T+D)
- The bounds record (root record +16) holds: x, y, width, height (floats, +0 to +12), lowest and highest z (floats, +16 and +20), columns (+24), rows (+28), cell size as a float (+32), pointer to the cell array (+36).
- The cell array is columns x rows pointers, **row 0 at the bottom**, columns left to right. A zero pointer is an empty cell.
- Cell (column i, row j) covers x from x0 + i s to x0 + (i+1) s, and y likewise from y0, where s is the cell size (400).
- Each non-zero pointer leads to one mesh record (1.2). Geometry is already cut at the cell edges, so draw without edge anti-aliasing between cells, or seams will show.
- **Vertex positions are absolute world coordinates**: no scale, no offset, the same units as collision and the blob.

### 1.2 Mesh record
The same record is used for tiles and for objects. CONFIRMED (T+D)

| Offset | Type | Content |
|---|---|---|
| +0 | u16 | flags; non-zero means a material in it is animated |
| +2 | s16 | number of parts |
| +4 | u32 | 0 in the file |
| +8 | pointer | parts, 20 bytes each |

If the part count is 0, only the first 4 bytes are valid.

| Part offset | Type | Content |
|---|---|---|
| +0 | u32 | flags as above |
| +4 | u32 | 0 |
| +8 | pointer | material (1.4) |
| +12 | u32 | number of strips |
| +16 | pointer | strips, 8 bytes each |

| Strip offset | Type | Content |
|---|---|---|
| +0 | u16 | vertex format: 0 or 1 |
| +2 | u16 | number of vertices |
| +4 | pointer | vertices |

- **Every strip is a triangle strip.** No indices, no other primitive type. Back faces are not removed, so winding can be ignored.

### 1.3 Vertex formats
CONFIRMED (T+D)

| Format 0 (16 bytes) | Format 1 (20 bytes) |
|---|---|
| +0 u16 u, +2 u16 v | +0 u16 u, +2 u16 v |
| +4 float x, +8 float y, +12 float z | +4 R, +5 G, +6 B, +7 A (bytes) |
| | +8 float x, +12 float y, +16 float z |

- Format 1 is rare (1,322 of 539,366 tile strips). Its colours are interpolated smoothly and **replace** the material colour. Format 0 uses the material colour for the whole strip.
- Texture coordinate: U = (u / 32768) x scale_u + offset_u, and the same for V. Scale and offset come from the texture placement record (1.4).
- V = 0 is the first stored row of the image.

### 1.4 Material, texture placement and image
CONFIRMED (T+D)

| Material offset | Content |
|---|---|
| +0 | name pointer |
| +4 | u32 animation flags |
| +8 | colour bytes R, G, B, A |
| +12 | pointer to the texture placement, or 0 for plain colour |

| Placement offset | Content |
|---|---|
| +0 | name pointer |
| +4 | u32 animation flags |
| +12 | u8 wrap flags: bit 0 = clamp U, bit 1 = clamp V, otherwise repeat |
| +16, +20 | float offset_u, offset_v |
| +24, +28 | float scale_u, scale_v |
| +32 | pointer to the image |

| Image offset | Content |
|---|---|
| +0 | name pointer |
| +8, +10 | s16 width, height (both powers of two, except one 160 x 216 size) |
| +12 | u8 format: low 6 bits = pixel format, bit 6 set = not swizzled |
| +13 | u8 number of mip levels |
| +16 | pointer to the palette |
| +20 | pointer to an array of pointers, one per mip level, largest first |

- Textures are **embedded in the level block**. None of these meshes refers to an outside file. CONFIRMED (D)
- Only three pixel formats occur:

| Value | Pixels | Palette | Texture alpha used |
|---|---|---|---|
| 1 | 4-bit, low nibble first | 16 entries of R, G, B, A bytes | yes |
| 3 | 4-bit, low nibble first | 16 entries of 16-bit 5-6-5 (red in the low bits) | no, treated as opaque |
| 4 | 8-bit | 256 entries of R, G, B, A bytes | yes |

- All images are swizzled in the usual PSP way (blocks of 16 bytes x 8 rows).

### 1.5 Pixel state
CONFIRMED (T). The same for tiles and objects:
- Output colour = material colour x texture colour. Output alpha = material alpha x texture alpha.
- Blending: source x alpha + destination x (1 - alpha). Always on.
- Pixels with final alpha 0 are discarded.
- Depth test on: a pixel is drawn if its z is **greater than or equal to** what is already there. Depth is written. Higher z is nearer the viewer.
- Filtering: bilinear, with blending between mip levels. No lighting, no fog.

### 1.6 Draw order
CONFIRMED (T)
- Everything in the stage goes through one list sorted by **z, lowest first**. Tiles and objects are mixed in the same list.
- In a tile, consecutive strips with the same z form one entry with that z. (Less than 0.04% of tile strips have vertices of mixed z; use the first vertex.)
- An object is one entry, keyed by the z of its world position.
- Equal z: whichever was created first is drawn first. Tiles come before objects; objects follow tree order.
- The view accepts z from -200 to 200. The blob itself is at z = 0.03 to 1.48 (section 4).
- In the first stage the main ground is at z = 100, in front of the blob; bushes and plants are at -63 to -71 and background clouds and trees at -140 to -199.

---

## 2. Objects from the tree

### 2.1 Nodes, properties and transforms
CONFIRMED (T+D). Node fields beyond those in PHYSICS_SPEC 6.6:

| Node offset | Content |
|---|---|
| +0 | type name pointer (for example "movingbg") |
| +4 | instance name pointer |
| +12 | u16 flags: bit 0 = node has its own animation clock (3.2); bit 1 = the first four properties are pos, rotZ, scale, visibility |
| +24, +28 | property count, pointer to properties |
| +32, +36 | number of drawable properties, pointer to an array of u32 property indices, in drawing order |
| +40, +44 | child count, pointer to child pointers |
| +48 | pointer to the node's own animation record, or 0 |

- Property entry: +0 name pointer, +4 s16 type, **+8 u32 element count (0 = no value; do not follow the pointer)**, +12 value pointer.
- Local matrix: scale, then rotate by rotZ (radians, counter-clockwise), then translate by pos (3 floats, z included). World matrix = parent's world matrix x local matrix.
- The transform parent is the nearest enclosing node that is itself a positioned object. The tree's root node ("objectBundle") has none.
- "visibility" 0 hides an object. In scene nodes it affects only that node. Inside a nested bundle (2.3) it also hides everything below it. It can be animated.
- There is no tint property: tint is the material colour, which can be animated (3.4).

### 2.2 Objects drawn from a "mesh" property
Property type 28 points to a mesh record (1.2), with vertices **local** to the node. CONFIRMED (T+D)

| Node type | Count in all blocks | Behaviour |
|---|---|---|
| movingbg | 9,509 | background or decoration; optional keyframe animation; no collision |
| moving, moveplus | 1,768 | as above, with collision (section 3.5) |
| movenull | 965 | no drawing; only moves its children |
| rolling, rollhana, drum | 415 | rotate physically about "pos"; draw at the node's transform with the current angle. rotZ is the starting angle |
| bumper, kenban, crane | 746 | draw at the node's transform at rest; their reactions are UNKNOWN |
| kakushi | 950 | cover over a hidden area: drawn opaque, faded out when signalled (2.5) |
| sigemi | 110 | bush; rest pose only, reaction UNKNOWN |
| bganim | 864 | menu decoration, three blocks only |
| edit_collision | 1,224 | level-editor pieces; not created in normal loading |

- Sort key = z of the world position (1.6). Vertex z inside the mesh adds to it for the depth test only.

### 2.3 Nested bundles ("object" properties)
Property type 20 points to a bundle record. CONFIRMED (T+D)

| Offset | Content |
|---|---|
| +8 | pointer to the bundle's own root node |
| +12 | pointer to the clip table: u32 clip count, pointer to an array of clip pointers (3.2) |

- The scene itself is a bundle record of the same form, reached from the root record at +8. Its event table is at +48.
- To draw a bundle: walk its tree depth first from its root. At each node, compute the matrix, draw that node's drawable properties in the order given at +36, then its children in order. The whole bundle is one entry in the global z list, keyed by the owning node's z.
- Drawable property types: 28 (mesh record), 41 (indexed mesh record), 20 (a further bundle).
- Indexed mesh record (types 41, 42, 47 and 48): as the mesh record, except:

| Offset | Content |
|---|---|
| +8 | parts as in 1.2, but each 8-byte strip entry is u32 index count, pointer to u16 indices |
| +12 | u16 vertex format (0 or 1) for all vertices |
| +14 | u16 vertex count |
| +16 | pointer to vertices (1.3) |
| +20 | pointer to a collision mesh record (types 42, 47, 48) |
| +24 | pointer to one s16 per vertex: index of the matching collision vertex, or -1 for an inner vertex (types 42, 47, 48) |

- Soft scenery (softstage, softbody, jumpbody: property "collisionmesh", type 48) is drawn this way. At rest the stored shape is right; when it deforms, outline vertices follow the collision points. CONFIRMED (T) for type 48's use, (D) for the layout.

**"reference" nodes are prefabs.** The referenced bundle's nodes are created as ordinary scene nodes with the reference node as their transform parent. Handle them by recursion with the same rules. CONFIRMED (T)

### 2.4 Fixed-role bundles
CONFIRMED (T), unless marked:
- **toge** (spikes): draws "object", looping its clip "run" (0.53 s). All spikes share one clock, so they move in step.
- **mi_...** (fruit plants): property "currentState" picks the start state. 0 = hidden: draw nothing. 1 = sprout: draw "futabaObject" looping clip "idle". 2 = grown: draw "treeObject" looping clip "idle", with fruit placed on it (positions in OBJECTS_SPEC 10.2). Growing plays clip "grow" once, then "idle".
- Characters (muimui, mojya, chuppa and others) hold named clips such as "idle", "walk" and "start". The names are stored with each clip. When each one plays is UNKNOWN, except that "idle" is the resting one where it exists (LIKELY).

### 2.5 Covers (kakushi)
CONFIRMED (T)
- On one signal the cover fades from alpha 1 to 0, on another back to 1, over "toumeitime" frames at 30 per second (30 = 1 s), linearly. The factor multiplies the material alpha.
- If interrupted, it reverses from the current level. "startoff" non-zero starts it hidden.

### 2.6 The purple flower (hana)
The first stage has eight, 161 exist in all. It has **no mesh**: it is built from three materials (properties "hana_mat", "kuki_mat", "happa_mat", type 43, pointing to a material pointer). Drawn at the node's z. CONFIRMED (T); checked by rendering.

Points in node-local units, transformed once by the node's full matrix:
- Head H0 to H6: x = -30, -20, ... 30 at y = 100.
- Stem S0 to S5: x = 0 at y = 100, 80, 60, 40, 20, 0.

Parts, in drawing order, with s = the node's scale x, lengths after transforming in u:
1. *Stem* ("kuki_mat"): ribbon along S0 to S5, half-width 1 u. U = 1 on one side and 0 on the other; V at point i = 0.3 i x (distance S4 to S5).
2. *Head* ("hana_mat"): ribbon along H0 to H6, half-width 7.5 s. U = 1 - i / 6. V = 1 on the upper side (away from the stem), 0 on the lower.
3. *Leaf* ("happa_mat"): one flat quad at the base S5. Along the head direction it runs from -0.5625 to +0.4375 of 60 s. Along the stem direction it runs from -0.09375 to +0.90625 of 30 s. V = 1 at the top.

- Both ribbons are smoothed as curves when the flower bends. Side offsets at a point use the average direction of its two neighbours.
- The flower is a soft body that bends under the blob, and the head is a line the blob can land on. Its spring stiffness is min(1, 3.8 x "strength" / distance) between all pairs of 16 points, with 0.999 of velocity kept per step. CONFIRMED (T). The full point list and pinned points are in OBJECTS_SPEC 4.4.

### 2.7 Other things with no mesh in the level
- **Coins**: art is not in the level block. It is in the system archive, in images whose names start with "coin_". Coin geometry and spin: UNKNOWN. Bobbing is in OBJECTS_SPEC 10.3.
- **hanage** (hair-like strands), **trampoline**, **oneway**, **rope**, **water**: built by code from a material, as the flower is. How the ribbon or surface is drawn (widths, texture mapping) is UNKNOWN. The simulated points of hanage are in OBJECTS_SPEC 4.5.
- **fall_symbol**: emits drifting leaves or snow using up to three small meshes ("mesh_a" to "mesh_c"); "fall_num" is the number. Motion UNKNOWN.
- Particle emitters refer to separate particle data. UNKNOWN.
- Triggers, sound and logic nodes draw nothing.

---

## 3. Animation

### 3.1 Curves
Every animation in the data is a list of **evenly spaced samples**, not sparse keys. CONFIRMED (T+D) on 145,000 curves.

| Curve offset | Content |
|---|---|
| +0 | u32 kind; 0 in all data |
| +4, +8 | float start frame, end frame |
| +12 | float length = end - start |
| +16 | float frames per sample (step) |
| +20 | u32 flags |
| +24 | u32 sample count = length / step + 1 (or 1 for a constant) |
| +28 | pointer to samples |
| +32 | value range, depending on type |

Sample storage by property type:

| Type | Samples | Value |
|---|---|---|
| 9 (float), 45 (angle) | u16 | base + range x s / 65535; base at +32, range at +36 |
| 16 (three floats) | 3 x u16 | same per axis; bases at +32, +36, +40; ranges at +44, +48, +52 |
| 1 (on/off) | 1 bit, most significant bit of each 32-bit word first | 0 or 1 |
| 7 (integer) | s32 | as stored |

Evaluation, with **30 frames per second**: f = 30 t - start.
- f < 0: if flag 0x10 is set, repeat backwards in time; otherwise use f = 0.
- f > length: if flag 0x01 is set, repeat; otherwise hold the last value.
- With the repeat flags, 0x04 (after) and 0x40 (before) give back-and-forth play. 0x02 and 0x20 add the net change of each cycle; these never occur in the data.
- Sample position = f / step. With flag 0x100 set, interpolate linearly between neighbours; otherwise use the lower sample. Angles go the short way round. On/off values never interpolate.
- Flag combinations found: 0x100 (play once), 0x101 (loop), 0x111 (loop both ways), 0x155 (back and forth), and 24 curves with 0.

### 3.2 Clips and node records
Node record (node +48) and clip record share one layout. CONFIRMED (T+D)

| Offset | Content |
|---|---|
| +0 | name pointer |
| +4, +8 | float start frame, end frame |
| +12 | float speed |
| +16 | pointer to the node track list |
| +20, +24 | texture group count, pointer (3.4) |
| +28, +32 | colour group count, pointer (3.4) |

- A **track list block** for one node is: u32 track count, then that many pairs of (u32 property index, pointer to curve; 0 = none). The curve's value replaces the property.
- For a clip, the list holds one block per node, stored back to back in depth-first order of the bundle's tree. A count of 0 is still present for nodes with no tracks.
- Exception: a node with flag bit 0 (2.1) uses its own record at +48 for itself and its children instead of the clip's list.
- Clip time in seconds: t_curve = t + start / 30. Clip duration = speed x (end - start) / 30.

### 3.3 Nodes with their own animation
movingbg, moving, moveplus and movenull use the node record with one block. CONFIRMED (T+D)
- Tracks found: rotZ, scale, pos and visibility, on their own or together. Swaying plants and flowers in the first stage use rotZ and scale.
- Children follow the parent's animated matrix.

### 3.4 Texture and colour animation
CONFIRMED (T+D)
- A texture or colour group list is: for each group, u32 count, then that many pairs of (u32 channel, pointer to curve).
- Texture channel, taken modulo 5: 0 = image swap, 3 = offset_u, 4 = offset_v.
- *Image swap*: samples are image pointers; the curve's target placement record is the pointer at +32. Never interpolated.
- *Offsets*: float curve as in 3.1; the target placement record is the pointer at +40. This replaces the stored offset and gives scrolling water, streams and light bands.
- *Colour groups*: samples are 4 bytes R, G, B, A, interpolated; the target material is the pointer at +32.
- The **scene's clip 0** holds only these material animations (no node tracks) in every block. It runs from stage start on a clock that counts ticks / 60 and does not stop.
- Texture animation in a bundle's clips applies while that clip plays.

### 3.5 Movers
For movingbg, moving, moveplus and movenull. CONFIRMED (T)
- Each has a clock t in seconds, starting at 0. The pose is the node's tracks evaluated at t + (record start) / 30.
- T = speed x (end - start) / 30 from the node's **first** non-empty track.
- Each step: the pose for the current t is applied, then t advances by ticks / 60 if the mover is running (backwards if reversed).
- **Running at load** depends on its "in_start" property, an index into the event table. The table (scene +48) is a u32 count and a pointer to 20-byte entries; the initial state is the s16 at +10. Non-zero means it runs from the start.
- At load, 1,082 of 1,761 "moving", 9,011 of 9,509 "movingbg" and 660 of 965 "movenull" nodes run. Nearly all of these loop; nearly all that wait for a signal play once.
- Stopping: going forwards, when t reaches T and the first track has no loop flag (0x01), the mover stops there. Going backwards, it stops at 0 unless flag 0x10 is set.

| Signal property | Effect |
|---|---|
| in_restart | t = 0, run forwards |
| in_start | run forwards from the current t |
| in_stop | stop |
| in_backward | run backwards |
| in_reverse | change direction |

- "startdelay" (frames at 30 per second) holds t still at first. "delay" (same unit, 0 for 96% of movers) eases the speed in as a quarter sine after a signal. Reversing and stopping with a delay are described in OBJECTS_SPEC 3.2.
- Signals come from triggers through the event system. An "out_..." property is an array of s32 event indices ending with a negative number; firing it sets each event. Trigger conditions are not documented here.

**Collision on movers.** CONFIRMED (T)
- The collision mesh uses the same matrix as the drawing, every step.
- Each segment's surface velocity for friction = "velocity_rate" x (movement of its start point + movement of its end point) during the step, divided by ticks. This is a **sum, not an average**: with the usual rate of 0.9, friction pulls the blob towards 1.8 times the platform's actual speed.
- "in_collisionoff" and "in_collisionon" switch collision; "collisionstartoff" non-zero starts it off.

*Examples from the first stage, for checking:* the round orange island at (-891.3, 720.5) runs from load and turns clockwise once every 4 s (120 frames, looping). The gate at (-50.6, 73.0) waits for a signal, then turns from 0 to -1.63 rad in 2 s and stays.

---

## 4. Drawing the player blob

### 4.1 Body outline and fill
CONFIRMED (T)
- The body is one flat-coloured, untextured shape with no outline stroke and no shading.
- Control points: the ring points. A size-1 body (8 points) is first resampled to 16: each new point interpolates direction and radius between its neighbours, so a circle stays a circle.
- The drawn edge is the **closed uniform cubic B-spline** with those control points, 4 straight pieces per point. It does not pass through them: opposite point i it is at (P(i-1) + 4 P(i) + P(i+1)) / 6. At rest the drawn radius is therefore 0.975 R with 16 control points and 0.994 R with 32 (DERIVED).
- The inside is filled from the edge to the centroid.
- z = 0.03 + 0.05 x body slot (0 to 29), so each body has its own depth, in front of z = 0 scenery.

| Character | Fill colour (R, G, B) |
|---|---|
| Yellow | 247, 186, 29 |
| Red | 237, 0, 0 |
| Pink | 247, 119, 186 |
| Green | 98, 146, 44 |
| Blue | 2, 116, 193 |
| Black | 0, 0, 0 |

CONFIRMED (T+D), alpha 255.

### 4.2 Where the face art is
CONFIRMED (T+D)
- In the main archive, folder data/petton: one .arc file per character, blk, blu, grn, pin, red or yel + "_locoroco.arc". Each contains "petton.blv", a block in the same format as the levels (about 84 to 106 KB).
- Its scene bundle (section 2.3) has 18 nodes and 23 clips. All six characters have the same nodes, clips, timings and sizes; only the images differ, and the nose sits at y = -4.26 instead of -4.5 for green and black.
- The bundle record's list at +24 (count) and +28 (pointers to placement records) holds 17 named images:

| Index | Name | Use |
|---|---|---|
| 0 | __head00 | hair, size 1 |
| 1 | __head01 | hair, size 2 and up |
| 2 | __head02 | excited hair, size 1 |
| 3 | __head03 | excited hair, size 2 and up |
| 4 to 8 | __mabuta00 to __mabuta04 | eyelids, open to shut |
| 9, 10 | __mouth_close, __mouth_open | mouth while singing |
| 11 to 16 | pe_... | default hair, pupil, eyelid, nose, eye white, mouth |

### 4.3 Placing the face and hair
CONFIRMED (T); checked by drawing all six characters' parts at several sizes.
- **Origin: ring point 0**, the top of the body. Not the centroid.
- **Rotation:** the angle from "up" to the direction centroid -> point 0. The face and hair turn with the body.
- **Scale: always 1.** The face and hair are the same size on every body, 1 to 20, and stay near the top. A big body has a small face high up.
- Mirrored left-right while hopping left in the wandering and tapping behaviours, while swimming left, and while facing someone to the left in a quarrel.

Rest layout in this frame (u, y up):

| Part | Centre | Width x height | Tint |
|---|---|---|---|
| Hair | 0, 2.5 | 10 x 10 | body colour |
| Eye whites | +/-1.5, -3.0 | 2 x 2 | none |
| Pupils | +/-1.5, -3.0 | 2 x 2 | none |
| Eyelids | +/-1.5, -3.0 | 2.32 x 2.32 | body colour |
| Mouth | 0, -6.0 | 8 x 4 | none |
| Nose | 0, -4.5 | 2 x 2 | none |

- The right-hand eye's white, pupil and lid are mirrored images.
- "Tint" multiplies the image colour. Material colours stored in the file are ignored.
- Draw order: body, hair, whites, pupils, eyelids, mouth, nose. Blending is ordinary alpha.
- **Hair is behind the body:** it has z = 0.01, so the body and any other blob cover it.
- **All other parts are clipped to the body:** they lie 0.01 behind the body's z and are drawn only where something at least as near is already on screen. A mouth reaching past the outline is cut off.

### 4.4 Animation of the face
CONFIRMED (T+D)
- The clips follow section 3 (30 frames per second, real time). They move, turn and scale the parts and swap eyelid and mouth images.
- **The clip also moves the body.** The position track of the first child node ("P_pe_all") is applied to the ring: point k steps from point 0 moves by that offset x max(0, 1 - 3.2 k / N), in current and previous positions alike. The whole top of the blob bobs with the face.
- **Blinking**, on top of the clip:
  - the next blink starts 120 to 239 ticks after the last one started;
  - it lasts 15 ticks (one blink) or 30 (a double blink), equally likely;
  - at tick c the lid image is "__mabuta0" + min(4, floor(5 |sin(180 deg x c / 15)|));
  - no blinking in clips sleeploop and sigh.
- **Excited hair** (images 2 and 3) shows while clip hint or hakken plays.
- **Gaze:** in some behaviours the face looks at a target. The vector to the target, shortened to at most 1 u and turned into the face frame, is followed by 25% per step. Whites, lids and nose shift by it, and pupils by 1.4 times it. The mouth moves vertically only, without smoothing. With no target the face returns to rest.
  - Targets: nearest body when standing idle, the group centre when gathering, the direction of travel when wandering.

### 4.5 Which expression when
The clip numbers are positions in the clip table. CONFIRMED (T) for rows marked T.

| No. | Clip | Frames | When | |
|---|---|---|---|---|
| 5 | oh | 20 | **ordinary movement**: rolling, falling, jumping. Loops | T |
| 6 | stay | 30 | standing idle; after most other clips | T |
| 3 | waaa | 6 | for 30 ticks when splitting, then stay | T |
| 1 | eat | 18 | for 90 ticks when eating fruit, then stay | T |
| 0 | call | 60 | while gathering | T |
| 4 | right | 20 | wandering, and the tapping gesture | T |
| 2 | kyoro | 60 | idle: looking around, at 0.5 or 1 x speed, once or twice | T |
| 13, 14 | talkfine, talknorm | 30, 24 | idle chatter | T |
| 7 | laugh | 30 | idle, happy | T |
| 19 | hanauta | 62 | idle: humming, 240 ticks | T |
| 18 | sigh | 22 | idle: lonely, 120 ticks | T |
| 16, 17 | sleepstart, sleeploop | 60, 39 | idle: sleeping, 300 ticks | T |
| 20 | kusukusu | 20 | idle: giggling, 180 ticks | T |
| 12 | hakken | 20 | noticing something, such as the goal or an item | T |
| 8 | hint | 3 | looking at something nearby, up to 120 ticks | LIKELY |
| 9 | swimcenter | 24 | in water, tilt up to 20 degrees | T |
| 10 | swim | 24 | in water, tilt above 20 degrees; mirrored when gravity pulls left | T |
| 22 | uta | 62 | group singing | LIKELY |
| 11 | kakegoe | 74 | scripted song scenes | LIKELY |
| 15 | yurayura | 20 | a group balancing activity | LIKELY |
| 21 | shigemi | 22 | hidden in a bush | LIKELY from the name only |

Clip 17 starts at frame 61 and ends at 100.

Fidgeting (PHYSICS_SPEC 4.7) picks one entry at random, equally likely, by mood. CONFIRMED (T)

| Mood | Entries |
|---|---|
| 0 to 30 | kyoro x 3, talknorm, talkfine, sigh |
| 31 to 89 | kyoro x 3, talknorm, sleep, kusukusu |
| 90 to 100 | kyoro x 3, talkfine, laugh, hanauta, kusukusu |

**Singing.** Bodies are given parts of the background song (AUDIO_SPEC 3.3), and the song file carries the mouth level of each part. While a level is set:
- the mouth image is replaced: closed at level 0, otherwise open, scaled vertically about its centre by (level + 1) / 16, with level 1 to 15;
- this is skipped while clips call, eat, waaa, kakegoe, hakken, talkfine, talknorm, sleeploop, sigh, hanauta or kusukusu play. CONFIRMED (T)

Expressions on being hurt: UNKNOWN.

---

## 5. Camera

Position is in world u. "Per tick" factors are multiplied by the ticks elapsed, at most 3.

### 5.1 View
CONFIRMED (T)
- At zoom Z the screen shows 240 / Z x 136 / Z u, centred on the camera. Parallel projection, z from -200 to 200.
- World to view: subtract the camera position, rotate by the tilt angle theta (plus any scripted world rotation), scale by Z. The sign of theta is as in PHYSICS_SPEC section 2.
- While a jump is charging, the view looks higher: the picture moves down by 6 u x charge (0 to 1), before zoom. There is no extra smoothing.
- The camera starts at the start marker.

### 5.2 Follow
CONFIRMED (T)
1. *Target:* the main group's centre = average of its bodies' centroids, **weighted by size**.
   - A body joins a group when within 250 u of its centre, and leaves beyond 350 u. Units outside every group form their own.
2. *Dead zone:* a box around the camera, half-size 48 / Z x 27.2 / Z (40% of the screen half-size). If the target is outside, the camera moves **at once** by just enough to put it on the box edge.
3. *Drift:* then camera += 0.05 x (target - camera) per tick, also inside the box.

There is no look-ahead and no level-edge limit in the shipped levels. An edge-limiting camera type exists, but no block contains one. CONFIRMED (T+D)

### 5.3 Zoom
CONFIRMED (T)
- The start marker gives three zooms: normal (1.0 in 84 of 85), idle close-up (2.5 in 81), minimum (0.5 in 79).
- *Idle counter:* ticks since any tilt, jump or split/gather button was held. It restarts if the camera moves more than 2 u in one step.
- *Desired zoom:*
  - idle close-up if the idle counter is 181 or more;
  - otherwise normal, plus the zoom part of an active offset (5.4);
  - before the stage has started: (normal + idle) / 2.
- *Group fit:* with two or more bodies in the main group, the target is the zoom that keeps their centroids within 90% of the half-screen: min(108 / dx, 61.2 / dy). dx and dy are the largest horizontal and vertical distances from the camera to the box around the centroids. It is limited to at least the minimum and at most the desired zoom.
- *Approach:* Z += f x (target - Z) per tick, with f = 0.008 if the target is above normal zoom (slow close-up), otherwise 0.05.

### 5.4 Offset areas
CONFIRMED (T+D)

**cam_area_trigger** (1,264) and **cam_poly_trigger** (31):
- They test the **camera's** position (follow position + current offset, before 5.5), not the blob's.
- cam_area_trigger uses its "bounding_box" (maximum x, minimum y, minimum x, maximum y, as in the bounds record) transformed by the node matrix, as an upright rectangle. cam_poly_trigger uses a polygon.
- Entering sends the "out_camerain" signals, leaving sends "out_cameraout". "delay_camerain" and "delay_cameraout" are in frames at 30 per second, 0 almost everywhere.
- Usually one starts and stops a camera_offset that is its child.

**camera_offset** (1,443):
- "offset" = (x, y, zoom). x and y are added to the camera position in **world** axes; the third is added to the normal zoom. Example: (0, 10, -0.1) looks 10 u higher at zoom 0.9.
- On start, the current offset moves to the new one over "duration_start" frames / 30 s. On stop, it returns to 0 over "duration_stop", but only if this offset was the last one started. The last started wins.
- The easing is sine in-out: e(t) = (1 - cos(180 deg x t)) / 2 for t from 0 to 1.
- After 181 idle ticks the position offset also fades out, by 0.03 of the remainder per tick, and the idle close-up takes over. It fades back in the same way after input. **"upoff" non-zero** prevents this: offset and zoom stay.
- **"hikioff" non-zero** switches off the group fit, so the camera does not pull back for a spread-out group.

**group_range_change** (105): sets the join range to "group_in_range" and the leave range to that + 100, moving there by 1 u per tick, or at once if "immediate" is non-zero. Stopping returns to 250 and 350. With a range above 250, the target can become the nearest member (followed by 0.1 per tick) instead of the centre: LIKELY when no member is on screen.

### 5.5 Fixed and animated cameras
CONFIRMED (T)
- **fixed_camera** (145): while on, the view blends to the node's world position, rotation, and zoom 240 / "orthographicWidth".
- The blend weight goes 0 to 1 over "duration_start" / 30 s and back over "duration_stop" / 30 s, with the same easing. 0 = cut.
- **anim_camera** (340): the same, but the node is animated (section 3), starting at time 0 when switched on. "out_finish" is sent once it has played through.
- Positive node rotation turns the camera counter-clockwise, so the picture turns clockwise. This applies to anim_camera; every fixed_camera in the data has rotation 0.

### 5.6 Shake
While gather is held, the drawn position gets a random offset every tick: 2 / Z u x r horizontally and 3 / Z u x r vertically. Each r is roughly bell-shaped, standard deviation 1/6, range -1 to 1. CONFIRMED (T)

---

## 6. Not established
- Comparison with the running game: not done by me. Please check the drawn results against screenshots.
- How hanage, trampolines, oneways, ropes, the water surface, falling leaves and particles are drawn.
- Coin geometry, size and spin.
- Drawn reactions of bumpers, bushes, cranes and key pads, and enemy animation choice.
- Expressions when hurt.
- Effect of the scripted world rotation on gravity (two nodes in one block).
