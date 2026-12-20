# Comparison with the running game

Real game in PPSSPP 2.0.1, driven by `tools/emu/`. Distances are world units; a size-1 blob is about 11 wide.
All 40 stages were reached in the real game (a blob was moved to each goal in memory), and a save state was kept
from each. Recordings need the user's own disc and are not part of this project.

## Every stage, half a second at a time (`tests/compare_windows.gd`)
The same input runs in both games. Every 30 frames our blob is put back onto the real one, while objects and counters
run on; the figure is the largest distance within such a window. Long free runs mostly show how small differences
grow, windows show where a rule is wrong.

| Recordings | Windows | Within 0.25 u | Median | 90% below |
|---|---|---|---|---|
| 35 stages, 380 frames each: jump, tilt right, jump while tilted, tilt left | 450 | 376 (84%) | 0.012 | 0.64 |
| 2-6, 3-3, 3-8, 4-5: the same | 48 | 43 (90%) | 0.016 | 0.25 |
| 107 places beside 29 kinds of object, in 35 stages (*) | 494 | 428 (87%) | 0.002 | 0.34 |
| Blobs grabbing, sliding down and swinging on ropes, letting go | 91 | 72 (79%) | 0.037 | 0.47 |

(*) Our blob follows the real one up to frame 54, so that springy objects feel the same pushes first. Totals vary by two
or three windows from run to run, because some objects behave at random.
Left out: windows in which the real blob had rested for a second and may be idling, and those within reach of a flying
biter; both are random.

Causes known for many of the other windows, none of them a wrong rule: objects that had already been moved, eaten,
found or set off before the recording began (the beach ball in 4-1, platforms in 2-8 and 5-2, dented soft ground, the
starting tilt of a rope); random things (hop heights, idling, water ripples); in 3-6, blobs still carried by a wind when
they were moved. **Not explained:** hundredths on the corners of soft ground and grass, trampoline launches up to 3
degrees off, water beyond a few seconds, drums and keys (4-7).

## Characters, step by step (`tests/compare_characters.gd`)
Our blob is put back onto the real one after every step. A step counts if every ring point is within 0.05 u.

| | Steps | | Steps |
|---|---|---|---|
| kunamama, singing wall | 464 of 472 | unfuku (swallows), sizes 1 and 14 | 780 of 794 |
| gamumut blows; stamped on | 528 of 534 | capricho (trap), eaten and escaped | 578 of 592 |
| domingo (penguin) | 229 of 236 | ikarinyokki (column), whole cycle | 696 of 796 |
| Finding a hidden Mui Mui, whole scene | 828 of 880 | kerakera (laughing face), sizes 1 and 2 | 382 of 434 |
| kojya (clings) | 261 of 304 | chuppa (launcher), the throw | 667 of 792 |

The rest cannot be lined up, because the recording began in an unknown state or chance decides: how the launcher swings
(it depends on which point it caught), where musukusu comes up, the tongue, which swings chaotically. For the tongue
whole runs without any correction were compared instead: they follow the same path from the grab to the bite.
The hop zones (kocchi) were switched off in all recordings, so their rule is **not checked**. Songs with enough singers,
the ferry, the big biters and 5-8 were not recorded either.

## Stage 1-1: whole runs, never corrected (`tests/compare_emu.gd`)
| Run | Frames | Average (rms) | Worst |
|---|---|---|---|
| Size 1: rest, tilt right, coast | 300 | 0.06 | 0.18 |
| Size 1: full jump | 150 | 0.03 | 0.13 |
| Size 1: jump while tilted, landing on a flower | 195 | 0.34 | 0.97 |
| Size 2: tilt left, tilt right, coast | 240 | 0.11 | 0.31 |
| Size 2: full jump | 140 | 0.05 | 0.18 |
| Size 5: roll after a jump | 179 | 0.01 | 0.04 |
| Size 5: second jump | 170 | 0.00 | 0.01 |
| Size 2: split in a tight hollow, then falling apart | 174 | 0.48 | about 0.8 (*) |
| Size 5: split into five | 203 | 1.16 | about 2 (*) |
| Two blobs merging, then two gather hops | 192 | 0.55 | about 1 (*) |

(*) Away from the one frame in which the two games list the bodies differently. Started three frames after the split,
the two pieces stay within 0.09 for 150 frames, so what is left comes from the moment of birth.
Hop heights are random in the original (0.417 to 0.583). The merge run uses the two heights the real game rolled,
fitted from the recording: 0.465 and 0.495. With heights of our own it reads 1.1 to 3.3.

Single steps from the exact real state (`tests/onestep.gd`), every ring point within 0.02: rolling 297 of 298, jump 147
of 148, size-2 rolling 237 of 238, size-2 jump 134 of 138, jump onto the flower 179 of 193.

## Settled by measurement
- Ground friction has a default per stage: 0.6005, but -0.055 in the five snow stages.
- The order of contacts changes the result: the game walks a tree of quarters, newest segment first (PHYSICS_SPEC 5.2.1).
- The collapse limit leaves an edge alone if the centre lies beside it on its outer side.
- A ring that folds swaps single pairs of points, often, during ordinary squashes.
- The "eat", "call" and other face clips move the top of the body itself.
- Speed limits of wind, streams and gusts move the previous position: the step taken is not shortened.
- Gusts and streams test where the blob is after its move. A passed wind point pulls once more.
- Elastic surfaces share a push by the distances from where the point ends up.
- A new body in a slot that was never used turns towards the world's origin for one step: a quirk of the original.
- Near a rope, a blob turns its top towards the rope's third point.
- **On a rope the original works on one of its two position buffers only**, so every second step moves the previous
  positions instead of the current ones. Copied, because slides and swings depend on it.
- A foot is planted where it was before its contact, and others join when they touch.
- A tickled blob is squashed anew in every step, by up to 2.0 u whatever its size.
- The tongue lets go only at the fifth jump. Its counter pauses for two steps after each of the first four.
- While a fixed camera is on, gravity is pulled level along with the picture.
- The column's solid top is a shallow V. Characters' solid parts move with their animations, which are read from the disc.
- The goal: win, house 148 steps later, flowers after that, score when the house has grown. All from the level's signals.
- A blob kept 700 u from the others vanished after about 600 frames; one kept 120 u away did not.
- The ground is only solid near the camera.

## Mistakes of the measuring itself
Worth knowing before trusting a difference. Fixed in `tools/emu/recorder.mjs`; `repair.mjs` mends old recordings.
- Which of the two buffers is current does not always alternate (laughing blobs, splits). The next frame's clean copy tells.
- The emulator sometimes stops inside a step, before the contacts.
- A blob moved while a wind carries it stays in that wind's pull.

## Not compared with the running game
- What is listed above as not recorded or not checked, sizes above 14, and the score screen's exact looks.
- Sound. Music was checked by numbers only (mix, loop points, timing); nobody has listened to it.
