# How the reference material was used

- **Analysis side.** Two agents analysed the original program and its data and wrote `PHYSICS_SPEC.md`,
  `OBJECTS_SPEC.md`, `SCENERY_SPEC.md` and `AUDIO_SPEC.md`: constants, formulas, layouts and behaviour, without code.
  Their working files stay in `D:\blobtilt-analysis\private` and must not be copied here.
- **Questions and answers.** Where a recording disagreed with this engine, the engine side sent the analysts a question
  with measurements only, and they answered by extending the documents.
- **Engine side.** The lead and two other agents wrote this project from those documents, the disc's data files,
  screenshots, and positions read from the running game's memory. None of them opened the disassembly, or used the
  emulator's register, stepping or breakpoint tools.
  To reach later stages and particular spots, blobs were moved by writing their positions into the game's memory.
- `core/` was written before any spec existed. `reference/`, `scenery/` and `sound/` deliberately follow the specs.
- The lead also read the public PettonRecomp scripts, and worked out the archive compression, texture format and
  directory layout from the disc's bytes.
- One slip: an analysis agent looking for an audio decoder ran a file-name search over drive D: that may have passed
  through this folder. It reported opening nothing here.
- All agents were run from one session by the same assistant, which is weaker than two separate teams.
- The result is meant to behave and look like the original, and plays its levels, art and sound from the user's own
  disc. Those files, the characters and the names belong to their rights holders. This is a record of the process, not
  legal advice. Get legal advice before releasing anything, and ship neither `local_assets/` nor the original designs.
