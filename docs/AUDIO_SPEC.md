# Audio reference: files, music, sound effects

Facts only: layouts, constants, formulas and behaviour. No code from the original program. Companion to PHYSICS_SPEC, SCENERY_SPEC and OBJECTS_SPEC.

**Labels:** CONFIRMED (T) traced in the program, (D) read or checked in the data, (T+D) both. DERIVED = worked out from confirmed values. LIKELY = one link not traced. UNKNOWN = not established.

Values are little-endian, offsets in bytes. Loudness is always written as a linear factor.

**What was checked**
- All 129 different SGXD files were parsed: 54 song files, 20 stream headers, the common bank, 6 character banks and 48 different banks inside the level blocks. Every chunk, sequence and instrument reference resolved.
- All 4,497 non-empty ADPCM waves were scanned block by block. In all of them the filter number is 0 to 4, and the length and loop points in the header match the block flags exactly.
- All 80 streamed waves were decoded with a standard ATRAC decoder; every length matches.
- Songs were rendered to notes from this description and laid over the decoded backing track. For 7 songs the note starts line up with the backing within about 10 ms (16 ms at worst). In 10 of 12 songs the pitch fits best with no shift (0 or 0.2 semitone); the other two (jungle, bigtree) gave no clear answer.
- Nothing was compared with the running game.

---

## 1. Files and containers

### 1.1 Where things are
CONFIRMED (T+D)

| File | Place | Content |
|---|---|---|
| "name".sgd, 54 files | DATA.BIN, data/bgm | stage and menu music |
| petton_prototype.sgd | system.arc | common sound effects |
| "col"_locoroco.sgd, 6 files | "col"_locoroco.arc | voices and effects of one character |
| .sgh in system.arc with .sgb in data/stream | | jingles and song events: header and data split |
| banks inside level blocks | nodes of type sounddata, mojya, chuppa, moon and others, in a property of type 18 | stage ambience and enemy sounds |

Character prefixes: blk, blu, grn, pin, red, yel.

### 1.2 SGXD header and chunks
CONFIRMED (T+D)

| Offset | Content |
|---|---|
| +0 | "SGXD" |
| +4 | pointer to the bank's own name, 0 = none |
| +8 | header size H: where the chunks end and wave data begins |
| +12 | low 31 bits: size of the wave data. Top bit 1 = data follows in this file at H; 0 = data is in the separate .sgb |

- All pointers are offsets from the start of the file.
- Chunks start at +16: 4-letter tag, u32 size, then that many bytes; the next chunk follows directly.
- WAVE, RGND, SEQD and NAME all have, after the tag and size, a u32 0 and a u32 **entry count**. Entries start at chunk +16. Other tags exist in the program but not on the disc.

**WAVE**, 56 bytes per entry. CONFIRMED (T+D)

| Offset | Type | Content |
|---|---|---|
| +0 | u32 | flags, 0 everywhere |
| +4 | u32 | name pointer or 0 |
| +8 | u8 | **codec: 3 = PSP ADPCM, 4 = ATRAC in a RIFF file** |
| +9 | u8 | channels |
| +12 | u32 | sample rate |
| +16 | u32 | kbit/s for codec 4, otherwise 0 |
| +20 | u32 | file size for codec 4, otherwise 0 |
| +24, +26 | s16 | volume left, right; 4096 = 1.0 everywhere |
| +28 | s32 | first sample, 0 |
| +32 | s32 | end (see 1.3, 1.4) |
| +36 | s32 | loop start, or -1 for no loop |
| +40 | s32 | loop end |
| +44 | u32 | data size in bytes |
| +48 | u32 | data offset from the start of the wave data |

Found: codec 3 always mono at 44,100 Hz (4,522 entries, 25 of them empty); codec 4 always stereo at 44,100 Hz (80 entries; the header of the unused TGS_demo_stage says 48,000, but its RIFF data says 44,100).

**NAME**, 8 bytes per entry: u32 target, u32 pointer to the name. Sorted by name. CONFIRMED (T+D)

| Top 4 bits of target | Meaning |
|---|---|
| 0 | name of the file |
| 1 | bits 16 to 27 program, bits 0 to 15 key |
| 2 | bits 16 to 27 sequence group, bits 0 to 15 index in the group |
| 3 | bits 0 to 15 wave index |

**The game asks for sounds by name**, and searches all loaded banks. CONFIRMED (T). Order when a name occurs in two loaded banks: UNKNOWN.

### 1.3 ADPCM waves (codec 3)
CONFIRMED (D); the standard PlayStation format, checked on every wave.
- 16-byte blocks, 28 samples each. Byte 0: low 4 bits = shift s, high 4 bits = filter f. Byte 1: flags. Bytes 2 to 15: samples, 4 bits each, signed, **low half first**.
- sample = (nibble x 4096 >> s) + (a x previous + b x one before that) / 64, limited to 16 bits. The history starts at 0.

| f | 0 | 1 | 2 | 3 | 4 |
|---|---|---|---|---|---|
| a | 0 | 60 | 115 | 98 | 122 |
| b | 0 | 0 | -52 | -55 | -60 |

- Flags: 0 and 2 = ordinary; 6 = loop starts with this block; 3 = loop ends with this block, jump back; 1 = last sound block; 7 = terminator after it, do not play.
- The first block is always 28 zero samples.
- "end" in the header is the index of the last sample. For one-shots (4,317) that leaves out the terminator block. For looped waves (180) loop start = first sample of the block flagged 6, and loop end = last sample of the block flagged 3, both inclusive.

### 1.4 Streamed waves (codec 4)
CONFIRMED (D)
- The data is a complete RIFF/WAVE file. Two kinds:
  - **ATRAC3plus** (format tag 0xFFFE), 64 kbit/s, 376-byte frames of 2,048 samples: all music, both jingles, the demo tracks.
  - **ATRAC3, not plus** (format tag 0x0270), 105 kbit/s, 304-byte frames of 1,024 samples: the 18 song-event files.
- The "fact" chunk holds the sample count N and then the **number of samples to skip at the start** of the decoder's output (1,024 to 4,093). Many decoders do not skip them.
- "end" = N. Loop start and loop end in the SGXD header count from after the skip. Play samples 0 to N - 1, then continue at loop start. (The "smpl" chunk has the same loop with the skip added.)

---

## 2. Music

### 2.1 Which song for which stage
CONFIRMED (T+D), from stage_conf.bin. "Type": **voices** = the file is "col"_"song", chosen by the player's character, with sung parts; **band** = the file is the same for all, without sung parts by the blobs.

| Song | Type | Stages | Stream volume v |
|---|---|---|---|
| flower | voices | 1-1, 2-1, 5-1 | 0.85 |
| snow | voices | 1-4, 2-4, 3-4, 4-5, 5-4 | 1.0 |
| jungle | voices | 1-7, 2-3, 3-6, 4-4, 5-7 | 0.85 |
| nightmare | voices | 1-8, 2-8, 3-8, 4-8 | 0.83 |
| island | voices | 2-5, 3-3, 4-1 | 0.87 |
| yama | band | 1-2, 4-2, 5-2 | 0.9 |
| bigtree | band | 1-3, 3-7, 5-3 | 0.95 |
| kinoko | band | 1-5, 3-2, 5-6 | 0.88 |
| tainai | band | 1-6, 2-7, 3-5, 4-6 | 0.88 |
| africa | band | 2-2, 3-1, 4-7 | 0.87 |
| star | band | 2-6, 4-3, 5-5 | 0.9 |
| bombmuch | band | 5-8 | 0.9 |

- The sequenced part has volume 1.0 in all 40 stages.
- Others: "col"_title for the title screen (stream 0.85, sequence 0.8), staffroll for the credits, "col"_thema, muimui_song, crane_bgm, chuppagame_bgm and TGS_demo_stage outside the 40 stages.
- The stage record is 1,256 bytes, the first at +20 of stage_conf.bin: +120 block name, +152 world and +154 stage (s16), +162 song name, +190 type (3 = voices, 4 = band), +192 stream volume, +196 sequence volume (floats).

### 2.2 A song file
CONFIRMED (T+D). Each has two parts, started together and kept in step:
1. **BGM_ATRAC**: wave 0, a streamed stereo backing track.
2. **BGM_MIDI**: a sequence that plays short ADPCM samples: instrument layers and, in "voices" songs, sung phrases.

### 2.3 Sequence data (SEQD)
CONFIRMED (T+D)
- SEQD entries are u32 pointers to groups. Group: +0 u32 id, +4 u32 count, +8 that many pointers to sequences (0 = none).

| Sequence offset | Content |
|---|---|
| +0 | u32 flags, 0 |
| +4 | name pointer |
| +8 | s16 format: **1 = MIDI, 0 = effect script** (4.2) |
| +10 | s16 time division: ticks per quarter note for MIDI |
| +12, +14 | s16 volume left, right; 4096 = 1.0 everywhere |
| +16 | u32 data length |
| +20 | data |

**Format 1** is the body of a standard MIDI track: delta time, event, and so on, with running status and meta events. The division is 9,600 in every song. The starting tempo is 500,000 microseconds per quarter until a tempo event.

| Event | Effect |
|---|---|
| note on, velocity > 0 | starts a note. A note still sounding on the same channel and key is cut first |
| note off, or velocity 0 | releases the note |
| program change | selects the instrument: index into RGND |
| controller 7, 11 | channel volume, expression; value 127 counts as 128 |
| controller 10 | pan, 64 = centre; 127 counts as 128 |
| controller 64 | sustain at 64 or more |
| controller 6 then 99 = 20 | **loop start**; controller 6 gives the number of repeats, 0 = endless |
| controller 99 = 30 | **loop end** |
| controller 110 | marks a bar line for the layers (3.2) |
| controller 119 | mouth level (3.4) |
| controllers 120, 121, 123 | all sound off, reset, all notes off |
| pitch bend | only the high 7 bits count: (value - 64) / 64 x the instrument's bend range |
| meta 0x51, 0x2F | tempo, end |

Aftertouch and other events do nothing. The songs use only a few of these: notes, program, 6, 7, 10, 11, 99, 110, 119, and bend events in the title and thema songs.

**Looping.** CONFIRMED (T+D)
- Loop start and end in the sequence are at the same times as the stream's loop points in all songs, within 3 ms.
- The sequence is the follower: at its loop end it **waits until the stream has wrapped**, then jumps back and corrects its clock. So the two never drift. If you play both from one sample clock, looping both at the stream's loop points is enough.

| Song | Tempo (bpm) | Loop start (s) | Loop end (s) |
|---|---|---|---|
| flower | 123 | 0.029 | 62.468 |
| snow | 80 | 0.029 | 63.029 |
| jungle | 75 | 12.829 | 64.029 |
| nightmare | 82 | 0.029 | 58.566 |
| island | 112 | 0.029 | 51.458 |
| yama | 115 | 1.043 | 62.609 |
| bigtree | 130 | 7.414 | 66.491 |
| kinoko | 95 | 0.029 | 60.661 |
| tainai | 145 | 0.029 | 69.547 |
| africa | 99 | 0.029 | 63.060 |
| star | 140 | 0.029 | 68.601 |
| bombmuch | 130 | 0.029 | 66.491 |

Most files begin with one very short stretch at 255 bpm (0.029 s). Just follow the tempo events.

### 2.4 Instruments (RGND)
CONFIRMED (T+D). RGND entries: u32 region count, pointer to the regions. The entry index is the program number. Regions are 56 bytes:

| Offset | Type | Content |
|---|---|---|
| +0 | u32 | flags: 9, or 13 for a noise region |
| +4 | u32 | name pointer or 0 |
| +8 | u32 | size of this region (56) |
| +12 | s8 | voice priority |
| +24, +25 | s8 | lowest and highest key |
| +28 | u8 | root key |
| +29 | s8 | fine tune, 1/128 semitone |
| +30 | s16 | pitch factor, 4096 = 1.0 everywhere |
| +32 | s16 | volume, 4096 = 1.0 |
| +34 | s16 | pan, -1024 left to +1024 right |
| +36, +38 | s16 | dry 4096, wet (reverb) 0 everywhere |
| +40, +44 | u32 | envelope words (2.5) |
| +48 | u8 | volume curve: 2 = linear everywhere |
| +50, +51 | s8 | bend range down, up: 12 semitones everywhere |
| +52 | s32 | wave index |

- **All** regions whose key range holds the key play together. Many sung parts and layers use two per key: a left and a right half of a stereo recording. A key with no region is silent (this happens for a few notes).
- There is no velocity split.
- Playback rate = wave rate x 2^((key - root + fine / 128) / 12).
  - In sung parts each key has its own wave: the key selects a recorded phrase, it is not a pitch. Root and fine then only correct the speed. Follow the formula and it works out.
- Noise regions (17, all in the common bank) play noise instead of a wave; "root" is then the noise rate number. The exact noise sound is UNKNOWN.

**Loudness of a note** (linear factors). CONFIRMED (T)

amplitude = (velocity x 32 / 4096) x region volume x channel volume / 128 x expression / 128 x layer volume / 128 (3.2) x sequence volume

**Pan.** CONFIRMED (T). p = region pan + 16 x (controller 10 - 64). Angle A = 45 degrees x (1 + p / 1024). Left = cos A, right = sin A. So the centre is 0.707 on each side.

**The stream** uses a different curve: its volume is **squared**. Amplitude = v^2 x 0.707 per side. For flower that is 0.72 x 0.707. CONFIRMED (T) for the squaring; the 0.707 is the same centre pan.

The full mix with every layer on can exceed 16 bits; it did in my test. The PSP clips.

### 2.5 Envelopes
CONFIRMED (T) that the two words go unchanged to the PSP's standard envelope call. The bit meaning below is the published PlayStation format, not traced here: LIKELY.

| First word | Second word |
|---|---|
| bits 0 to 3 sustain level (15 = full) | bits 0 to 4 release rate r |
| bits 4 to 7 decay rate | bit 5 release curve: 0 linear, 1 exponential |
| bits 8 to 14 attack rate (0 = at once) | bits 6 to 12 sustain rate (127 = no change) |
| bit 15 attack curve | bit 14 sustain falls, bit 15 sustain curve |

- In nearly all regions the attack is at once and the sustain is full and constant. Only the release varies.
- Release from full level: linear takes about 2^(r+1) samples (r = 0 nothing, 6: 3 ms, 11: 93 ms, 13: 0.37 s, 15: 1.5 s). Exponential falls by a factor e in the same time.
- Sung parts in the stage songs use r = 0 (flower) or 5 and 6: the note stops at note off, within 3 ms.

---

## 3. How the music follows play

### 3.1 Parts
CONFIRMED (T+D)

| MIDI channel | Role | In |
|---|---|---|
| 0 to 3 | four sung parts of the player's character | voices songs |
| 10 to 13 | four instrument layers | voices and band songs |
| 5 | mouth data only, for the Mui Mui chorus | both |

### 3.2 When a layer is heard
CONFIRMED (T)

| Channel | Sounds when |
|---|---|
| 0, 1, 2, 3 | the number of **singing bodies** is at least 1, 2, 5, 10 |
| 10, 11, 12, 13 | the number of **units in the stage** (sum of sizes) is at least 1, 6, 16, 20 |

- A body can sing if it is alive, is not a stray unit, and is not bitten by a flying biter. There is also an exception during some scripted song activities.
- *Dropping out:* the layer fades to 0 at 128 steps in 0.5 s (4 steps per tick, about 32 ticks).
- *Coming in:* not at once. After the threshold is reached, the layer waits for the **next note or bar mark (controller 110) on its own channel**, then fades to full in about 0.2 s (11 steps per tick, 12 ticks).
- At stage start, layers below their threshold are set to 0 at once, and the others play at full.
- The streamed backing never changes with the number of bodies.

So:
- **Splitting** adds sung parts (more bodies), **merging** removes them. Neither changes the instrument layers.
- **Eating** adds instrument layers, **losing units** removes them.
- **Colour** selects the song file, and with it the voices and the sung parts. For each song the streamed backing and the notes of the instrument layers are identical in all six files; only in snow do some layer samples differ. CONFIRMED (D)
- **Body size and speed do not affect the music**: no pitch, tempo or volume depends on them. I checked every place that sets pitch or speed.

### 3.3 Which body sings which part
CONFIRMED (T)
- Singing bodies are taken in order of creation, oldest first (a body made by merging counts as new): **1 gets part 0, the next 3 part 1, the next 5 part 2, all others part 3**. Parts are numbered as channels.
- This is redone whenever the number of singing bodies changes, and otherwise every 31 ticks.
- A part is one shared sound, not one per body. Bodies only show it.

### 3.4 Mouths
CONFIRMED (T+D)
- Controller 119 on channel c sets the level of part c: 0 to 15, or 16 and above for "not singing". Events come every 17 ms or more while a phrase is sung.
- All bodies with part c use that level for the mouth (SCENERY_SPEC 4.5). It is data in the file, not measured from the sound.
- It is not tied to whether the layer is audible. In band songs there is no data for parts 0 to 3, so nobody's mouth follows the music.

### 3.5 Fades and events

| Event | Effect | Label |
|---|---|---|
| Stage starts (the first body settles on the ground, PHYSICS_SPEC 4.7) | stream and sequence start together, no fade in | CONFIRMED (T) |
| Pause menu | both fade to 0.5 in 0.5 s, and back in about 0.5 s | CONFIRMED (T) |
| Goal complete | music fades out in 1.5 s; clear_jingle starts (12.3 s, then loops from 5.65 s) | CONFIRMED (T+D) |
| Game over | music fades out in 1.5 s; gameover starts (7.7 s, loops from 0.85 s) | CONFIRMED (T+D) |
| Song event with a sleeping character | "col"_SongEvent1 to 3 plays; stage music fades to 0 in 0.5 s and returns in 0.5 s | CONFIRMED (T) |

- During a song event the "SongEvent_MIDI" sequence of the character bank gives the mouth levels. It holds no notes. Parts are then shared out differently: fewer than 10 singing bodies all take part 0; 10 to 14 are split in halves between parts 0 and 1; 15 or more are split in quarters.
- Remember that stream volumes are squared, so a fade to 0.5 sounds like 0.25.

---

## 4. Sound effects

### 4.1 Rules
CONFIRMED (T)
- Effects come from the common bank, from the character's bank (names start with the colour prefix, for example "yel_jump01"), or from a bank in the level block.
- At most 24 effects sound at once, besides 8 places for music. Of these, **at most 5 may be blob voices**: further blob sounds are dropped.
- Blob voices tied to a behaviour (talking, calling) replace that body's previous one. Jump, split, merge and hurt sounds do not.

### 4.2 Effect scripts (sequence format 0)
CONFIRMED (T+D): all 2,111 parse to the end. A byte of 0xA0 or more is a command; its arguments follow as coded numbers. The time unit is **1 ms** (division is always 1000).

*Numbers:* first byte = type in the high half, n in the low half.

| High half | Value |
|---|---|
| 0 | n bytes of packed decimal, two digits each (0 bytes = 0) |
| 1 | the same, negative |
| 2 | random: three numbers follow, A, B, step. Result = A + k x step, k random, up to B |
| 5 | weighted choice: a packed decimal count follows in n bytes, then that many pairs (value, weight) |

If the next byte is 0xA0 or more, a missing argument takes its default (0, or 4096 for velocity).

*Commands found:*

| Byte | Arguments | Effect |
|---|---|---|
| 0xD0 | id, program, key, velocity | start a note; velocity 4096 = full. All matching regions play |
| 0xD1 | id, all | stop the note at once |
| 0xD2 | id, all | release the note |
| 0xC0 | id, parameter, value, time, relative, all | change a parameter of a note over "time" ms, linearly. relative 1 = add to the present value |
| 0xB0 | id, group, index, unused | run another script of the same bank alongside |
| 0xF1 | time | wait |
| 0xF3 | count | loop start, 0 = endless |
| 0xF4 | | loop end |
| 0xFA | group, index | make other running copies of that script leave their loop at the next loop end |
| 0xFF | | end |

Other commands (conditions, jumps, registers) exist in the program but not in the data.

*Parameters found:*

| No. | Meaning |
|---|---|
| 0 | volume, 4096 = 1.0 (usually 3200) |
| 1 | pan, -1024 to 1024, added to the region's |
| 7 | pitch in 1/128 semitone |
| 16 | vibrato target; 4 = pitch bend in every case found |
| 17 | vibrato shape: 0 sine, 1 rising saw, 2 falling saw, 3 triangle, 4 square, 5 random steps |
| 19 | vibrato depth: 4096 = 12 semitones each way |
| 21 | vibrato period in ms (1000 if not set) |

Loudness = velocity x region volume x parameter 0 x volume of the request, all linear.

*Example, the normal jump of yellow:* note with random volume 2560 to 3840 in steps of 320, random pitch +384, 640, ... 1408 (that is +3 to +11 semitones), plus, in 1 case of 10, a voice.

### 4.3 What triggers what
CONFIRMED (T), unless marked. "col_" = character prefix.

| Event | Sound |
|---|---|
| Jump, size 1 to 4 / 5 to 9 / 10 and up | col_jump01 / 02 / 03 (lower for bigger bodies) |
| Launch from a trampoline | col_trampoline01 or 02 |
| Launch from an elastic ball | col_Jumpball_1 |
| **Landing, rolling** | **nothing**: I found no such sound |
| Sliding on ground with friction below 0, faster than 1 u/step | Slide_Ice_LP, looped, volume = speed^2 / 16, at most 1 |
| Split into 2 to 4 / 5 to 9 / 10 and more pieces | col_split01 / 02 / 03 |
| Idle body splits itself | col_SelfSplit |
| Merge | col_join; with a stray unit col_join2 |
| Gather held | earthquake01, rumbling until released (fades 0.5 s); bodies say col_GrpCall |
| Eating fruit | col_EatFruit |
| Eating a berry | col_EatNuts |
| Hit by a spike | col_Toge |
| Coin worth 1 / 10 / 50 | Sys_Coin1 / Sys_Coin10 / Sys_Coin50 |
| Item taken | Sys_Item_Get |
| Plant starts to grow | Sys_Fruit_1 |
| Plant sprouts | Sys_Fruit_2 |
| Each fruit appears on a growing plant | Sys_Fruit_3 |
| Crossing the water surface, if 7 x speed (x n / 5 for n of 6 or more) is at least 9 | Water_In_1 |
| In water | col_Water, col_Watertouch |
| Sticking to a sticky surface / crawling on it / jumping off | Floor_Beta_1 / 2 / 3 |
| Grabbing / leaving a rope | col_RopeBite_ON / OFF |
| Idle talk | col_TalkFine, TalkNorm, TalkSick, Laugh_01, Battle_01, Happy_01 and 02, Lonely_01, Sleep_01, Kyoro, matching the expression in SCENERY_SPEC 4.5 |
| Noticing things | col_FindGoal, FindMoon, FindSun, FindMuimui, ItemGet and similar |
| Goal | no single sound: the goal template plays several through its soundeffect nodes (goal_tree_grow.., hibi01 to 03, seikai01, firecracker01), then the clear jingle |
| Stage start | St_Amb_LP of the stage's own bank, a looping ambience |

Sounds of springs, doors, drums, platforms and so on are started by the nodes below or by the object itself (Drum_1, bumber01, seesaw). Enemy sounds have names beginning with "em_" in the enemy's own bank. Timing for enemies: UNKNOWN.

### 4.4 Sound nodes in levels
CONFIRMED (T+D). Signals and frames (1/30 s) as in SCENERY_SPEC 3.5.

| Node | Count | Behaviour |
|---|---|---|
| oneshot_se | 260 | in_start plays "sound" once, at full volume, no position |
| oneshot_voice | 58 | the same with the character prefix added; only "jump01" occurs |
| soundeffect | 2,060 | in_start waits "delay" frames, then plays "sound" and fires out_start; fires out_finish when it ends. While it waits or plays, a new in_start is ignored ("allowinterrupt" is 0 everywhere). in_stop fades it out over "fadetime" frames (0 in all but 4) |
| soundpoint | 273 | looped sound at a place, volume by distance. Follows its parent |
| soundline | 363 | the same along a path: the nearest point of the path counts. Pitch factor goes from "st_pitch" to "end_pitch" along the path (1.0 in all but 5) |
| amb_change | 43 | in_start fades the present ambience out over "fadetime" frames (always 30) and starts "sound" (St_Amb2_LP or St_Amb3_LP) |

**Volume by distance** (soundpoint and soundline). CONFIRMED (T)
- There are two listening points: the camera centre, moved **50 u** to the left and to the right along the screen's horizontal. Left volume comes from the distance to the left one, right volume from the right one. This gives the stereo effect.
- Of "min_range" and "max_range", the **smaller** is the distance up to which the sound is at full volume, the **larger** the distance where it is silent. Linear in between. (The names are the other way round.)
- When both volumes are 0 the sound stops, and it starts again on approach.
- in_on and in_off switch it; in_on initially 1 means on from the start.

---

## 5. Not established
- Comparison with recordings of the running game.
- Which bank wins when two loaded banks hold the same sound name.
- The exact sound of noise regions, and the hardware's interpolation when it changes pitch.
- Envelope bit meaning: standard format assumed (2.5).
- Timing and choice of enemy sounds; the group singing games between bodies.
- Reverb: no region asks for any (all wet values are 0). I did not check whether something else adds it.
