<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/godotroco-dark.png">
    <img src="docs/godotroco.png" alt="GodotRoco" width="760">
  </picture>
</p>

A 2D soft-body, world-tilt platformer engine for Godot 4.8 in GDScript.

<table>
  <tr>
    <td><img src="docs/screenshots/forest-1-1.jpg" alt="Stage 1-1"></td>
    <td><img src="docs/screenshots/spikes-2-5.jpg" alt="Stage 2-5"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/beach-4-1.jpg" alt="Stage 4-1"></td>
    <td><img src="docs/screenshots/cave-1-3.jpg" alt="Stage 1-3"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/hills-1-2.jpg" alt="Stage 1-2"></td>
    <td><img src="docs/screenshots/mushrooms-3-2.jpg" alt="Stage 3-2"></td>
  </tr>
</table>

<sub>Rendered by this engine, with the game data imported from a disc image (see <a href="#play-from-your-own-disc-image">Play from your own disc image</a>).</sub>

    D:\Godot\Godot_v4.8-stable_win64.exe --path D:\blobtilt
    D:\Godot\Godot_v4.8-stable_win64.exe --path D:\blobtilt -- 2-3 pink

The second form starts a given stage with a given character (yellow, red, pink, green, blue, black).
With local assets (below) this plays the 40 original stages. Without them it opens the project's own demo level.

## Controls
| Key | Pad | Action |
|---|---|---|
| Q / W or arrows | L / R | tilt |
| Space, or Q + W | L + R | hold to charge, let go to jump |
| X or S, tapped | B | split into single blobs |
| X or S, held | B | gather and merge |
| R, [ and ], C, F11 | | restart, change stage, change character, full screen |

## Folders
| Folder | Content |
|---|---|
| `game/` | The playable game: stage scene, HUD, menu keys |
| `reference/` | The main solver (`ReferenceSim`), following `docs/PHYSICS_SPEC.md` |
| `reference/objects/` | Platforms, winds, triggers, events, pickups, enemies, goal (`docs/OBJECTS_SPEC.md`) |
| `scenery/` | Original scenery, blob faces and camera (`docs/SCENERY_SPEC.md`) |
| `sound/` | Music, voices and effects (`docs/AUDIO_SPEC.md`) |
| `core/`, `audio/`, `demo/` | This project's own solver, placeholder music, demo level and the solver A/B scene |
| `tools/` | Importers for local assets; `tools/emu/` drives PPSSPP for comparisons |
| `tests/` | See below |

`ReferenceSim` and `StageObjects` do not use the scene tree, so they can be tested headless or moved to C++.

## Play from your own disc image
Double-click **`Play GodotRoco.bat`**. The first time it asks for your own LocoRoco (USA) disc image (`.iso`, not `.cso`),
reads the game data from it into `local_assets/` (a few minutes), and then starts the game; after that it starts at once.
It needs Python 3, Godot 4 and, for sound, ffmpeg, and offers to install whatever is missing with winget.
`Play GodotRoco.bat -Reimport` reads the disc image again.

## Local assets
    python tools/import_local_assets.py path\to\your.iso
    python tools/import_scenery.py path\to\your.iso
    python tools/import_audio.py path\to\your.iso

These fill `local_assets/`, which git ignores and Godot does not export.
**Do not commit or ship that folder.** The files belong to the game's rights holders.

## Tests
Run with `Godot_console --headless --path . --script res://tests/<name>.gd`. Those marked * open a window.

| Test | Checks |
|---|---|
| `run_tests`, `reference_tests`, `scenery_tests` | Solvers and drawing on their own |
| `stages_smoke` | All 40 stages with every object: errors and step times |
| `escape_test` | 120 runs, every step: no blob goes into or through closed solid ground (open outlines are not covered) |
| `goal_test` | 39 stages can be won at their goal; 5-8 ends differently and was not played through |
| `control_test` | In every stage the player gets control and the world tilts |
| `objects_test` | Ropes, sticky surfaces and water against the figures in OBJECTS_SPEC |
| `characters_test` | Every character that catches, throws, bites or blocks, against its figures in OBJECTS_SPEC 15 |
| `compare_windows -- <folder> [frame]` | All recorded stages against the real game, in half-second windows |
| `compare_characters -- <folder> <run>` | The same for characters and ropes, one step at a time |
| `compare_steps -- <folder> <run> <from> <to>` | The difference at every point, frame by frame |
| `compare_emu -- <block> <run.json>[@frame]...` | Drift against recordings of the real game |
| `onestep -- <block> <run.json>...` | Each recorded step reproduced on its own, per point |
| `side_by_side` * | The whole game next to real screenshots of the same frames |
| `game_shots -- <stage> <frame+frame>` * | Pictures of any stage |
| `place_shots -- <stage> <x> <y> <frame+frame>` * | Pictures of any spot; `lose_shots` shows losing a stage |

## Comparing with the real game
`tools/emu/` runs a separate PPSSPP, steps exact frames, sends buttons, loads save states and records every blob.
Results: `docs/EMULATOR_RESULTS.md`. Never run it beside another PPSSPP; two once crashed together.

    powershell tools/emu/start.ps1 -Iso path\to\your.iso
    node tools/emu/record.mjs state.ppst "30:,90:R,12:LR,60:" run.json 60+120

## Known differences
Search for `ASSUMPTION` in the code for every place where the original's rule is not known. The main ones:
- The five scenes that introduce a new character (2-1, 2-6, 3-3, 3-8, 4-5) are skipped. Help texts and the lettering of
  "START" and of the score are this project's own.
- In songs, single blobs glide to their places instead of hopping there.
- The finale (5-8) has not been played through.
- Apart from the confetti, particles are not drawn (dust, splashes, crumbs), nor is the unit a musukusu holds.
- Menus, save data, the Loco House and mini-games are not part of this project.
