class_name StemSynth
extends RefCounted
## Original placeholder music: five loops of four bars at 112 BPM.

const RATE := 22050
const STEPS := 64              ## Sixteenth notes.
const STEP_TIME := 60.0 / 112.0 / 4.0
const CHORDS := [[0, 4, 7], [5, 9, 12], [-3, 0, 4], [7, 11, 14]]


static func make_all() -> Array[AudioStream]:
	var total := roundi(STEPS * STEP_TIME * RATE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var out: Array[AudioStream] = []
	for layer in 5:
		var buf := PackedFloat32Array()
		buf.resize(total)
		for s in STEPS:
			var chord: Array = CHORDS[s >> 4]
			var beat := s & 15
			match layer:
				0:
					if beat in [0, 6, 8, 14]:
						_note(buf, s, chord[0] + 36 + (7 if beat == 6 else 0), 0.30, 0.5, 2.0)
				1:
					if beat % 8 == 0:
						_thump(buf, s)
					if beat % 4 == 2:
						_noise(buf, s, rng, 0.05, 0.22)
					if beat % 8 == 4:
						_noise(buf, s, rng, 0.12, 0.35)
				2:
					if beat in [2, 5, 10, 13]:
						for k: int in chord:
							_note(buf, s, k + 60, 0.22, 0.16, 3.0)
				3:
					if beat in [0, 3, 4, 7, 10, 12]:
						_note(buf, s, chord[(s * 5 + beat) % 3] + 72, 0.28, 0.32, 1.0)
				4:
					if s % 2 == 0:
						_note(buf, s, chord[(s >> 1) % 3] + 84, 0.12, 0.16, 2.0)
		out.append(_to_wav(buf))
	return out


## Notes wrap past the end of the buffer so that the loop has no seam.
static func _note(buf: PackedFloat32Array, step: int, pitch: int, length: float, gain: float, bright: float) -> void:
	var start := roundi(step * STEP_TIME * RATE)
	var w := TAU * 440.0 * pow(2.0, (pitch - 69) / 12.0) / RATE
	for i in int(length * 3.0 * RATE):
		var t := float(i) / RATE
		var env := minf(1.0, t * 200.0) * exp(-t / length * 2.2)
		var k := (start + i) % buf.size()
		buf[k] += (sin(w * i) + sin(2.0 * w * i) * 0.2 * bright * env) * env * gain


static func _thump(buf: PackedFloat32Array, step: int) -> void:
	var start := roundi(step * STEP_TIME * RATE)
	for i in int(0.2 * RATE):
		var t := float(i) / RATE
		buf[(start + i) % buf.size()] += sin(TAU * (48.0 * t + 4.0 * (1.0 - exp(-t * 30.0)))) * exp(-t * 18.0) * 0.8


static func _noise(buf: PackedFloat32Array, step: int, rng: RandomNumberGenerator, length: float, gain: float) -> void:
	var start := roundi(step * STEP_TIME * RATE)
	for i in int(length * RATE):
		buf[(start + i) % buf.size()] += rng.randf_range(-gain, gain) * exp(-float(i) / RATE / length * 4.0)


static func _to_wav(buf: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i] * 0.6, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = buf.size()
	return wav
