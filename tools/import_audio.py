"""Convert music and sound effects from your own disc image for A/B comparison.

    python tools/import_audio.py "path/to/game.iso"

Follows docs/AUDIO_SPEC.md. Writes local_assets/audio/, which git ignores. Needs ffmpeg on the
PATH for the ATRAC streams and for Ogg Vorbis; everything else is the standard library.

Sequences and effect scripts are played here, once, so that the engine only has to mix:
  songs/     one .ogg per part (backing, instrument layers, sung parts), all of equal length
             and sample-aligned, and a .json per song with loop point, mouth levels and cues
  sounds/    per bank: .pcm files (16 bit, 44.1 kHz) with several variations of each effect, .ogg
             files for long ones and for those heard from a place, and index.json
  stages/    per level block: its song, volume, banks, and the sound of every sound node
"""
import array, functools, hashlib, json, math, mmap, multiprocessing, os, random, re, shutil, struct, subprocess, sys, time
from import_local_assets import SECTOR, STAGES, Block, garc_names, gprs, iso_find

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'local_assets', 'audio')
TMP = os.path.join(OUT, 'tmp')
RATE = 44100
STREAMS = 'PSP_GAME/USRDIR/data/stream/'

# World and stage -> level block, as in game/main.gd.
CHARACTERS = {'yel': 'yellow', 'red': 'red', 'pin': 'pink', 'grn': 'green', 'blu': 'blue', 'blk': 'black'}

# ATRAC3plus decoders run late by this much, on top of what the file's "fact" chunk says. Every looping
# file on the disc ends exactly 368 samples after its last needed one, and with this the first note of
# the backing tracks falls on the first note of the sequence.
DECODER_DELAY = 368

TAIL = 4 * RATE              # Songs: how long notes may ring across the loop point.
NODES = ('oneshot_se', 'oneshot_voice', 'soundeffect', 'soundpoint', 'soundline', 'amb_change',
         'cball', 'kenban', 'rolling', 'rollhana')
PLACED = ('soundpoint', 'soundline', 'rolling', 'rollhana')     # Louder on one side than the other.
COMMON = ('Sys_Coin1', 'Sys_Coin10', 'Sys_Coin50', 'Sys_Item_Get', 'Sys_Item_Out', 'Sys_Fruit_1', 'Sys_Fruit_2',
          'Sys_Fruit_3', 'Water_In_1', 'Floor_Beta_1', 'Floor_Beta_2', 'Floor_Beta_3', 'earthquake01',
          'Drum_1', 'bumber01', 'seesaw')
STAGE_BANK = ('St_Amb_LP', 'Slide_Ice_LP')
VOICES = ('jump01', 'jump02', 'jump03', 'trampoline01', 'trampoline02', 'Jumpball_1', 'split01', 'split02', 'split03',
          'SelfSplit', 'join', 'join2', 'GrpCall', 'EatFruit', 'EatNuts', 'Toge', 'MojaBite', 'RopeBite_ON', 'RopeBite_OFF',
          'Water', 'Watertouch', 'TalkFine', 'TalkNorm', 'TalkSick', 'Laugh_01', 'Battle_01', 'Happy_01', 'Happy_02',
          'Lonely_01', 'Sleep_01', 'Kyoro', 'FindGoal', 'FindMoon', 'FindSun', 'FindMuimui', 'FindBush', 'ItemGet')


# --- SGXD files (sections 1.2 to 2.4) -----------------------------------------------------------

class Wave:
    def __init__(self, samples, start=-1, end=-1):
        self.samples, self.start, self.end = samples, start, end     # Loop: first and one past the last.


class Bank:
    def __init__(self, b):
        self.b = b
        _tag, name, self.head, size = struct.unpack_from('<4sIII', b, 0)
        self.name, self.size = self.text(name), self.head + (size & 0x7FFFFFFF if size >> 31 else 0)
        self.waves, self.names, self.programs, self.groups, self.decoded = [], {}, [], [], {}
        o = 16
        while o < self.head:
            tag, size = struct.unpack_from('<4sI', b, o)
            for i in range(struct.unpack_from('<I', b, o + 12)[0]):
                if tag == b'WAVE':
                    codec, rate = struct.unpack_from('<B3xI', b, o + 24 + i * 56)
                    self.waves.append((codec, rate, *struct.unpack_from('<5I', b, o + 48 + i * 56)))
                elif tag == b'NAME':
                    target, at = struct.unpack_from('<II', b, o + 16 + i * 8)
                    self.names[self.text(at)] = target
                elif tag == b'RGND':
                    count, at = struct.unpack_from('<II', b, o + 16 + i * 8)
                    self.programs.append([self.region(at + k * 56) for k in range(count)])
                elif tag == b'SEQD':
                    at = struct.unpack_from('<I', b, o + 16 + i * 4)[0]
                    count = struct.unpack_from('<I', b, at + 4)[0] if at else 0
                    self.groups.append([self.sequence(q) for q in struct.unpack_from('<%dI' % count, b, at + 8)])
            o += 8 + size

    def text(self, o):
        return self.b[o:self.b.index(0, o)].decode('latin1') if o else ''

    def region(self, o):
        b = self.b
        low, high, root, fine, _, volume, pan = struct.unpack_from('<2b2xBb3h', b, o + 24)
        e1, e2, wave = struct.unpack_from('<II4xi', b, o + 40)
        return {'noise': b[o] & 4, 'low': low, 'high': high, 'root': root, 'fine': fine, 'volume': volume,
                'pan': pan, 'e1': e1, 'e2': e2, 'wave': wave}

    def sequence(self, o):
        """(format, division, data) or None."""
        if not o:
            return None
        form, division, _, _, size = struct.unpack_from('<4hI', self.b, o + 8)
        return form, division, self.b[o + 20:o + 20 + size]

    def regions(self, program, key):
        return [r for r in self.programs[program] if r['low'] <= key <= r['high']]

    def raw(self, index):
        _codec, _rate, _end, _ls, _le, size, at = self.waves[index]
        return self.b[self.head + at:self.head + at + size]

    def wave(self, index):
        if index not in self.decoded:
            _codec, _rate, end, start, stop, _size, _at = self.waves[index]
            samples = adpcm(self.raw(index), end + 1)
            if start < 1 << 31:
                self.decoded[index] = Wave(samples[:stop + 1] + samples[start:start + 1], start, stop + 1)
            else:
                self.decoded[index] = Wave(samples + array.array('f', [0.0]))
        return self.decoded[index]


def adpcm(b, count):
    """Section 1.3. Samples come out as -1 to 1."""
    out, one, two = [], 0, 0
    for at in range(0, min(len(b), (count + 27) // 28 * 16), 16):
        shift, f = b[at] & 15, b[at] >> 4
        p, q = ((0, 0), (60, 0), (115, -52), (98, -55), (122, -60))[f] if f < 5 else (0, 0)
        for v in b[at + 2:at + 16]:
            for n in (v & 15, v >> 4):
                s = ((n - 16 if n > 7 else n) << 12 >> shift) + (one * p + two * q) // 64
                s = 32767 if s > 32767 else -32768 if s < -32768 else s
                out.append(s)
                one, two = s, one
    return array.array('f', [s / 32768 for s in out[:count]])


@functools.lru_cache(maxsize=70)
def noise(clock):
    """The PlayStation's noise generator, as far as it is public: a shift register read at a set rate."""
    out, reg, timer, hold = [], 1, 0, 0.0
    for _ in range(RATE):
        timer -= 4 + (clock & 3)
        while timer < 0:
            timer += max(1, 0x20000 >> (clock >> 2))
            bit = (reg >> 15 ^ reg >> 12 ^ reg >> 11 ^ reg >> 10 ^ 1) & 1
            reg = (reg << 1 | bit) & 0xFFFF
            hold = (reg - 65536 if reg > 32767 else reg) / 32768
        out.append(hold)
    return Wave(out + [out[0]], 0, RATE)


# --- Playing notes (sections 2.4 and 2.5) -------------------------------------------------------

class Envelope:
    """The PlayStation's envelope. advance() moves it on and returns the level, 0 to 1."""

    def __init__(self, e1, e2):
        self.hold = ((e1 & 15) + 1) * 2048
        self.decay, self.attack, self.attack_bends = e1 >> 4 & 15, e1 >> 8 & 127, e1 >> 15 & 1
        self.release, self.release_bends = e2 & 31, e2 >> 5 & 1
        self.sustain, self.falls, self.sustain_bends = e2 >> 6 & 127, e2 >> 14 & 1, e2 >> 15 & 1
        self.level = 0.0 if self.attack else 32768.0
        self.phase = 0

    @staticmethod
    def per_sample(step, shift):
        return step * 2.0 ** (11 - shift)

    def steady(self):
        return self.phase == 2 and (self.sustain == 127 or (self.level >= 32768 and not self.falls))

    def advance(self, n):
        before = self.level
        while n > 0:
            if self.phase == 0:
                if self.level >= 32768:
                    self.phase = 1
                    continue
                step = self.per_sample(7 - (self.attack & 3), self.attack >> 2)
                if self.attack_bends and self.level > 0x6000:
                    step /= 4
                used = min(n, max(1, math.ceil((32768 - self.level) / step)))
                self.level = min(32768.0, self.level + step * used)
            elif self.phase == 1:
                if self.level <= self.hold:
                    self.phase = 2
                    continue
                used = min(n, 16)
                self.level *= math.exp(-self.per_sample(8, self.decay) * used / 32768)
            elif self.phase == 2:
                used = n
                if self.sustain < 127:
                    step = self.per_sample((8 if self.falls else 7) - (self.sustain & 3), self.sustain >> 2) * n
                    if not self.falls:
                        self.level = min(32768.0, self.level + step)
                    elif self.sustain_bends:
                        self.level *= math.exp(-step / 32768)
                    else:
                        self.level = max(0.0, self.level - step)
            else:
                used = n
                step = self.per_sample(8, self.release) * n
                self.level = self.level * math.exp(-step / 32768) if self.release_bends else self.level - step
                if self.level < 8:
                    self.level = 0.0
            n -= used
        return (before + self.level) / 65536


class Ramp:
    """A value over time, in samples: steps and straight lines."""

    def __init__(self, value):
        self.parts = [(0, value, 0, value)]

    def at(self, t):
        a, v, b, w = next((p for p in reversed(self.parts) if p[0] <= t), self.parts[0])
        return w if t >= b else v + (w - v) * (t - a) / (b - a)

    def to(self, t, value, length=0):
        self.parts.append((t, self.at(t), t + length, value))

    def still(self, t):
        """How long the value stays as it is at `t`."""
        upcoming = 1 << 40
        for a, v, b, w in reversed(self.parts):
            if a <= t:
                return 0 if b > t and v != w else upcoming
            upcoming = a - t
        return upcoming


class Note:
    def __init__(self, start, program, key):
        self.start, self.program, self.key = start, program, key
        self.volume, self.pan, self.pitch = Ramp(1.0), Ramp(0.0), Ramp(0.0)      # Pitch in semitones.
        self.vibrato, self.shape, self.depth, self.period = False, 0, Ramp(0.0), Ramp(1000.0)
        self.release = self.stop = 1 << 40

    def bend(self, t):
        pitch = self.pitch.at(t)
        if self.vibrato:
            p = (t - self.start) * 1000 / RATE / max(1.0, self.period.at(t))
            part, shape = p % 1.0, self.shape
            pitch += self.depth.at(t) * (math.sin(math.tau * p) if shape == 0 else 2 * part - 1 if shape == 1 else
                                         1 - 2 * part if shape == 2 else 1 - 4 * abs((part + 0.25) % 1 - 0.5) if shape == 3 else
                                         (1 if part < 0.5 else -1) if shape == 4 else random.Random(int(p)).uniform(-1, 1))
        return pitch

    def still(self, t):
        if self.vibrato:
            return 0
        return min(self.volume.still(t), self.pan.still(t), self.pitch.still(t))

    def play(self, bank, left, right, limit):
        """Adds the note to the buffers; `right` is None for a sound in the middle. Returns its end."""
        last = self.start
        for r in bank.regions(self.program, self.key):
            last = max(last, self.play_region(bank, r, left, right, limit))
        return last

    def play_region(self, bank, r, left, right, limit):
        if r['noise']:
            w, base = noise(r['root']), 0.0
        else:
            w, base = bank.wave(r['wave']), self.key - r['root'] + r['fine'] / 128
            base += 12 * math.log2(bank.waves[r['wave']][1] / RATE)
        samples, size = w.samples, (w.end if w.start >= 0 else len(w.samples) - 1)
        envelope, pos, t = Envelope(r['e1'], r['e2']), 0.0, self.start
        limit = min(limit, self.stop)
        while t < limit:
            if t >= self.release:
                envelope.phase = 3
            n = 44
            if envelope.steady():
                n = max(44, min(self.still(t), 1 << 16))
            n = min(n, limit - t, self.release - t if t < self.release else n)
            rate = 2.0 ** ((base + self.bend(t)) / 12)
            gain = self.volume.at(t) * r['volume'] / 4096 * envelope.advance(n)
            p = min(1024, max(-1024, r['pan'] + self.pan.at(t)))
            angle = math.pi / 4 * (1 + p / 1024)
            while n > 0:
                part = min(n, max(1, math.ceil((size - pos) / rate)))
                if rate == 1.0:
                    i = int(pos)
                    chunk = samples[i:i + part]
                else:
                    chunk = [samples[i := int(x)] + (samples[i + 1] - samples[i]) * (x - i)
                             for x in [pos + rate * k for k in range(part)]]
                if gain:
                    for buffer, g in ((left, gain * math.cos(angle)), (right, gain * math.sin(angle))):
                        if buffer is not None and g > 1e-6:
                            buffer[t:t + part] = array.array('d', [a + b * g for a, b in zip(buffer[t:t + part], chunk)])
                pos += rate * part
                t += part
                n -= part
                if pos >= size:
                    if w.start < 0:
                        return t
                    pos = w.start + (pos - w.start) % (w.end - w.start)
            if envelope.level <= 0.0 and envelope.phase >= 2:
                break
        return t


def silence(size):
    return array.array('d', bytes(8 * size))


def ogg(path, left, right, quality):
    """Writes a stereo Vorbis file, scaled down if it is too loud. Returns the gain to undo that."""
    peak = max(1.0, *(max(map(abs, side), default=0.0) for side in (left, right)))
    both = array.array('f', bytes(8 * len(left)))
    if peak > 1.0:
        left, right = ([v / peak for v in side] for side in (left, right))
    both[0::2], both[1::2] = array.array('f', left), array.array('f', right)
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'f32le', '-ar', str(RATE), '-ac', '2', '-i', '-',
                    '-c:a', 'libvorbis', '-q:a', str(quality), path], input=both.tobytes(), check=True)
    return peak


# --- ATRAC streams (section 1.4) ----------------------------------------------------------------

def stream(riff):
    """(left, right) with the decoder's lead-in removed."""
    parts, at = {}, 12
    while at + 8 <= len(riff):
        tag, size = struct.unpack_from('<4sI', riff, at)
        parts[tag] = riff[at + 8:at + 8 + size]
        at += 8 + size + (size & 1)
    count, skip = struct.unpack_from('<II', parts[b'fact'])
    if parts[b'fmt '][:2] != b'\xfe\xff':
        raise ValueError('not ATRAC3plus')
    skip += DECODER_DELAY
    name = os.path.join(TMP, '%d.at3' % os.getpid())
    with open(name, 'wb') as f:
        f.write(riff)
    raw = subprocess.run(['ffmpeg', '-v', 'quiet', '-i', name, '-f', 'f32le', '-ac', '2', '-'], stdout=subprocess.PIPE).stdout
    os.remove(name)
    if len(raw) < (count + skip) * 8:
        raise ValueError('stream is too short')
    both = array.array('f', raw[skip * 8:(skip + count) * 8])
    return both[0::2], both[1::2]


def stream_job(path, riff, loop, tail, quality):
    """`loop`: first sample of the loop or -1. The start of the loop is repeated after the end."""
    left, right = stream(riff)
    if loop >= 0:
        left, right = left + left[loop:loop + tail], right + right[loop:loop + tail]
    return path, ogg(path, left, right, quality)


# --- Songs (sections 2 and 3) -------------------------------------------------------------------

def midi(data, division):
    """[(seconds, status, a, b)], with running status and tempo changes worked out."""
    out, p, seconds, tempo, status = [], 0, 0.0, 500000, 0

    def length():
        nonlocal p
        v = 0
        while True:
            c = data[p]
            p += 1
            v = v << 7 | c & 127
            if c < 128:
                return v

    while p < len(data):
        seconds += length() * tempo / 1e6 / division
        if data[p] & 128:
            status = data[p]
            p += 1
        if status == 0xFF:
            kind = data[p]
            p += 1
            n = length()
            if kind == 0x51:
                tempo = int.from_bytes(data[p:p + n], 'big')
            elif kind == 0x2F:
                break
            p += n
        elif status in (0xF0, 0xF7):
            p += length()
        else:
            n = 1 if status >> 4 in (12, 13) else 2
            out.append((seconds, status, data[p], data[p + 1] if n == 2 else 0))
            p += n
    return out


class Channel:
    def __init__(self):
        self.program, self.volume, self.expression, self.pan, self.bend = 0, 128, 128, 64, 0.0
        self.notes, self.sounding = [], {}


def perform(bank, loop, count):
    """Runs a song's sequence through its first pass and TAIL samples of the second.
    Returns {channel: Channel}, note and bar times, and mouth levels, all in samples."""
    _form, division, data = bank.groups[0][0]
    events = midi(data, division)
    start = next(i for i, e in enumerate(events) if e[1] >> 4 == 11 and e[2:] == (99, 20))
    stop = next(i for i, e in enumerate(events) if e[1] >> 4 == 11 and e[2:] == (99, 30))
    if abs(events[start][0] * RATE - loop) > 200 or abs(events[stop][0] * RATE - count) > 200:
        raise ValueError('%s: the loop points do not match' % bank.name)
    timeline = [(round(t * RATE), *e) for t, *e in events[:stop]]
    again = [(round(t * RATE) + count - loop, *e) for t, *e in events[start:stop]]
    timeline += [e for e in again if e[0] < count + TAIL]
    channels, cues, mouths = {}, {}, {}
    for t, status, a, b in timeline:
        kind, c = status >> 4, status & 15
        ch = channels.setdefault(c, Channel())
        if kind in (8, 9) and a in ch.sounding:
            old = ch.sounding[a]
            if kind == 9 and b:
                old.stop = t
            else:
                old.release = min(old.release, t)
        if kind == 9 and b:
            note = Note(t, ch.program, a)
            note.strength = b * 32 / 4096
            note.volume = Ramp(note.strength * ch.volume * ch.expression / 16384)
            note.pan, note.pitch = Ramp(16 * (ch.pan - 64)), Ramp(ch.bend * 12)
            ch.notes.append(note)
            ch.sounding[a] = note
            cues.setdefault(c, []).append(t)
        elif kind == 12:
            ch.program = a
        elif kind == 14:
            ch.bend = (b - 64) / 64
            for note in ch.notes[-8:]:
                note.pitch.to(t, ch.bend * 12)
        elif kind == 11:
            if a in (7, 11, 10):
                name = {7: 'volume', 11: 'expression', 10: 'pan'}[a]
                setattr(ch, name, 128 if b == 127 else b)
                for note in ch.notes[-8:]:
                    note.volume.to(t, note.strength * ch.volume * ch.expression / 16384)
                    note.pan.to(t, 16 * (ch.pan - 64))
            elif a == 110:
                cues.setdefault(c, []).append(t)
            elif a == 119:
                mouths.setdefault(c, []).append((t, b if b < 16 else -1))
            elif a in (120, 123):
                for note in ch.sounding.values():
                    note.release = min(note.release, t)
            elif a not in (6, 99):
                raise ValueError('%s: controller %d' % (bank.name, a))
    return channels, cues, mouths


def part_key(bank, channel, size):
    """The same for parts that sound the same, whatever file they come from."""
    h, waves = hashlib.sha1(str(size).encode()), set()
    for n in channel.notes:
        regions = bank.regions(n.program, n.key)
        h.update(repr((n.start, n.release, n.stop, n.volume.parts, n.pan.parts, n.pitch.parts,
                       [{k: v for k, v in r.items() if k != 'wave'} for r in regions])).encode())
        for r in regions:
            if r['wave'] not in waves:
                h.update(repr(bank.waves[r['wave']][2:5]).encode() + bank.raw(r['wave']))
            waves.add(r['wave'])
    return h.hexdigest()[:12]


def part_job(path, source, loop, count, which):
    bank = load_bank(source)
    channel = perform(bank, loop, count)[0][which]
    size = count + TAIL
    left, right = silence(size), silence(size)
    for n in channel.notes:
        n.play(bank, left, right, size)
    return path, ogg(path, left, right, 5)


# --- Effect scripts (section 4.2) ---------------------------------------------------------------

ARGUMENTS = {0xD0: 4, 0xD1: 2, 0xD2: 2, 0xC0: 6, 0xB0: 4, 0xF1: 1, 0xF3: 1, 0xF4: 0, 0xFA: 2, 0xFF: 0}
ENDLESS = 100                # More repeats than this count as endless.


@functools.lru_cache(maxsize=4000)
def script(data):
    """[(command, arguments)]. An argument is a number, a ('random', a, b, step), a ('choice', pairs) or None."""
    p = 0

    def number():
        nonlocal p
        kind, n = data[p] >> 4, data[p] & 15
        p += 1
        if kind == 2:
            return ('random', number(), number(), number())
        v = int(data[p:p + n].hex() or '0')
        p += n
        if kind == 5:
            return ('choice', tuple((number(), number()) for _ in range(v)))
        return -v if kind == 1 else v

    out = []
    while p < len(data):
        command = data[p]
        p += 1
        out.append((command, [number() if p < len(data) and data[p] < 0xA0 else None for _ in range(ARGUMENTS[command])]))
        if command == 0xFF:
            break
    return out


def options(v):
    """Every value an argument can take."""
    if isinstance(v, tuple):
        return [a for a, _w in v[1]] if v[0] == 'choice' else list(range(v[1], v[2] + 1, max(1, v[3])))
    return [v or 0]


def parts_of(bank, group, index, seen=None):
    """All scripts an effect can run, as {(group, index): script}."""
    seen = {} if seen is None else seen
    if (group, index) not in seen and index < len(bank.groups[group]) and bank.groups[group][index]:
        seen[group, index] = script(bank.groups[group][index][2])
        for command, a in seen[group, index]:
            if command == 0xB0:
                for i in options(a[2]):
                    parts_of(bank, a[1], i, seen)
    return seen


class Effect:
    """One performance of an effect script: its notes, and where it starts to repeat."""

    def __init__(self, bank, group, index, seed, limit):
        self.bank, self.limit, self.random = bank, limit, random.Random(seed)
        self.notes, self.by_id = [], {}
        self.loops, self.settled = set(), 0      # Lengths of endless loops, and when all else has ended.
        self.run(group, index, 0)

    def value(self, v, default=0):
        if v is None:
            return default
        if isinstance(v, tuple):
            if v[0] == 'choice':
                return self.random.choices([a for a, _w in v[1]], [w for _a, w in v[1]])[0]
            return v[1] + self.random.randint(0, (v[2] - v[1]) // v[3]) * v[3] if v[3] else v[1]
        return v

    def run(self, group, index, t):
        """Runs one script from time `t` in samples. Others it starts run alongside."""
        sequences = self.bank.groups[group]
        sequence = sequences[index] if index < len(sequences) else None      # One choice on the disc leads nowhere.
        code, p, loops = script(sequence[2]) if sequence else [], 0, []
        ms, clock = RATE / 1000, t
        while p < len(code) and clock < self.limit:
            command, raw = code[p]
            a = [self.value(v) for v in raw]
            now = round(clock)
            p += 1
            if command == 0xD0:
                note = Note(now, a[1], a[2])
                note.strength = self.value(raw[3], 4096) / 4096
                note.volume = Ramp(note.strength)
                self.notes.append(note)
                self.by_id.setdefault(a[0], []).append(note)
            elif command in (0xD1, 0xD2):
                for note in self.sounding(a[0], a[1], now):
                    name = 'stop' if command == 0xD1 else 'release'
                    setattr(note, name, min(now, getattr(note, name)))
            elif command == 0xC0:
                for note in self.sounding(a[0], a[5], now):
                    self.change(note, now, *a[1:5])
            elif command == 0xB0:
                self.run(a[1], a[2], clock)
            elif command == 0xF1:
                clock += a[0] * ms
            elif command == 0xF3:
                endless = a[0] == 0 or a[0] > ENDLESS
                loops.append([p, a[0], clock, endless])
                if endless:
                    self.settled = max(self.settled, now)
            elif command == 0xF4:
                at, _left, since, endless = loop = loops[-1]
                loop[1] -= 1
                if endless and clock > since:
                    self.loops.add(round(clock - since))
                    loop[2] = clock
                if loop[1] > 0 or (endless and clock > since):
                    p = at
                else:
                    loops.pop()
            elif command == 0xFF:
                break
        if t < RATE and clock < self.limit:
            self.settled = max(self.settled, round(clock))

    def sounding(self, key, every, now):
        notes = [n for n in self.by_id.get(key, []) if n.start <= now]
        return notes if every else notes[-1:]

    @staticmethod
    def change(note, t, parameter, value, length, relative):
        length = round(length * RATE / 1000)
        if parameter == 16:
            note.vibrato = value == 4
        elif parameter == 17:
            note.shape = value
        elif parameter in (0, 1, 7, 19, 21):
            name, scale = {0: ('volume', note.strength / 4096), 1: ('pan', 1), 7: ('pitch', 1 / 128),
                           19: ('depth', 12 / 4096), 21: ('period', 1)}[parameter]
            ramp = getattr(note, name)
            ramp.to(t, value * scale + (ramp.at(t) if relative else 0), length)

    def sustained(self):
        """Wave loops that nobody stops, as lengths in samples."""
        out = []
        for n in self.notes:
            if n.start < 30 * RATE and n.release > self.limit and n.stop > self.limit:
                for r in self.bank.regions(n.program, n.key):
                    e = r['e2'] >> 6
                    if r['volume'] and not (e >> 8 & 1 and e & 127 < 127):      # Not one that fades by itself.
                        w = None if r['noise'] else self.bank.wave(r['wave'])
                        if w is None or w.start >= 0:
                            pitch = 0 if w is None else self.key_shift(n, r)
                            out.append(RATE if w is None else (w.end - w.start) / 2 ** (pitch / 12))
        return out

    def key_shift(self, n, r):
        return n.key - r['root'] + r['fine'] / 128 + n.pitch.at(self.limit)


def play(effect, size):
    """(left, right or None, end) of an effect."""
    middle = not any(p[1] or p[3] for n in effect.notes for p in n.pan.parts) \
        and not any(r['pan'] for n in effect.notes for r in effect.bank.regions(n.program, n.key))
    left, right = silence(size), None if middle else silence(size)
    end = 0
    for n in effect.notes:
        end = max(end, n.play(effect.bank, left, right, size))
    return left, right, end


def sound_job(folder, source, name, placed, plain):
    """Renders one named effect. Returns (bank, name, entry for index.json)."""
    bank = load_bank(source)
    target = bank.names[name]
    file = re.sub(r'\W', '_', name)
    base = os.path.join(OUT, 'sounds', folder, file)
    if target >> 28 == 3:                        # A streamed wave without a script.
        wave = target & 0xFFFF
        _path, gain = stream_job(base + '.ogg', bank.raw(wave), -1, 0, 5)
        return folder, name, {'ogg': file + '.ogg', 'seconds': bank.waves[wave][2] / RATE, 'gain': gain * math.sqrt(0.5)}
    group, index = target >> 16 & 0xFFF, target & 0xFFFF
    if bank.groups[group][index][0] != 0:        # Mouth data for a song event, nothing to hear.
        return folder, name, {}
    scripts = parts_of(bank, group, index)
    commands = [c for s in scripts.values() for c in s]
    varied = any(isinstance(v, tuple) for _c, a in commands for v in a)
    first = Effect(bank, group, index, name, 110 * RATE)
    sustained = first.sustained()
    entry = {}
    # Some effects only end others that are still playing.
    started = {options(a[0])[0] for c, a in commands if c == 0xD0}
    ended = {a[0] for c, a in commands if c in (0xD1, 0xD2)} - started
    ended_scripts = {(a[0], a[1]) for c, a in commands if c == 0xFA}
    if ended or ended_scripts:
        entry['stops'] = sorted(
            other for other, t in bank.names.items() if t >> 28 == 2 and other != name
            and bank.groups[t >> 16 & 0xFFF][t & 0xFFFF] and bank.groups[t >> 16 & 0xFFF][t & 0xFFFF][0] == 0
            and any(k in ended_scripts or any(c == 0xD0 and options(a[0])[0] in ended for c, a in s)
                    for k, s in parts_of(bank, t >> 16 & 0xFFF, t & 0xFFFF).items()))
    heard = [r for n in first.notes for r in bank.regions(n.program, n.key) if r['volume']]
    if not heard:
        return folder, name, entry
    if first.loops or sustained:
        left, right, loop = endless(bank, group, index, name, first, sustained, varied)
        takes = [(left, right if right is not None else left)]
        entry['loop'] = loop / RATE
    else:
        takes, total = [], 0
        while not takes or (varied and len(takes) < 12 and (total < 5 * RATE or len(takes) < 3)):
            left, right, end = play(Effect(bank, group, index, '%s %d' % (name, len(takes)), 30 * RATE), 30 * RATE)
            while end > 1 and abs(left[end - 1]) < 1e-4 and (right is None or abs(right[end - 1]) < 1e-4):
                end -= 1
            takes.append((left[:end], right and right[:end]))
            total += end
    if placed:
        left, right = takes[0][0], takes[0][1] or takes[0][0]
        none = silence(len(left))
        entry['sides'] = [file + '_l.ogg', file + '_r.ogg']
        entry['side_gains'] = [ogg(base + '_l.ogg', left, none, 5), ogg(base + '_r.ogg', none, right, 5)]
        entry['seconds'] = len(left) / RATE
    if not plain:
        return folder, name, entry
    if len(takes[0][0]) > 15 * RATE:
        left, right = takes[0][0], takes[0][1] or takes[0][0]
        entry.update(ogg=file + '.ogg', gain=ogg(base + '.ogg', left, right, 5), seconds=len(left) / RATE)
        return folder, name, entry
    stereo = any(r is not None for _l, r in takes)
    peak = max(1.0, max(max(map(abs, s), default=0.0) for take in takes for s in take if s))
    scale, cuts = 32767 / peak, [0]
    with open(base + '.pcm', 'wb') as f:
        for left, right in takes:
            data = array.array('h', [round(v * scale) for v in left])
            if stereo:
                both = array.array('h', bytes(4 * len(left)))
                both[0::2], both[1::2] = data, array.array('h', [round(v * scale) for v in right or left])
                data = both
            f.write(data.tobytes())
            cuts.append(cuts[-1] + len(left))
    entry.update(pcm=file + '.pcm', stereo=stereo, cuts=cuts, gain=peak)
    return folder, name, entry


def endless(bank, group, index, name, first, sustained, varied):
    """An endless effect as one long recording whose last part leads back into its middle.
    Returns left, right and the sample to continue from."""
    ring = 0
    for n in first.notes:
        for r in bank.regions(n.program, n.key):
            if not r['noise'] and bank.wave(r['wave']).start < 0:
                ring = max(ring, len(bank.wave(r['wave']).samples) / 2 ** (first.key_shift(n, r) / 12))
    loops = sorted(first.loops)
    begin = first.settled + round(ring)
    if len(loops) > 1:
        turn, blend = 90 * RATE, 2 * RATE            # Loops of different lengths never line up.
    elif loops:
        turn, blend = loops[0], RATE // 5
        turn *= math.ceil((40 if varied else 8) * RATE / turn)
    else:
        # Only held notes: cut where the longest wave's own loop comes round.
        length = max(sustained)
        least = math.ceil(4 * RATE / length)
        times = min(range(least, least * 3 + 2), key=lambda k: abs(k * length - round(k * length)))
        turn, blend = round(times * length), RATE // 20
        begin += max(p[2] for n in first.notes for p in n.volume.parts + n.pan.parts + n.pitch.parts)
        begin += 2 * RATE * any(Envelope(r['e1'], r['e2']).attack for n in first.notes for r in bank.regions(n.program, n.key))
    begin = min(begin, 65 * RATE) + blend
    size = begin + turn
    left, right, _end = play(Effect(bank, group, index, name, size), size)
    for side in (left, right):
        if side is not None:
            for i in range(blend):
                f = i / blend
                # Held waves continue in step and add up; different recordings do not.
                a, b = (1 - f, f) if not loops else (math.cos(f * math.pi / 2), math.sin(f * math.pi / 2))
                k = size - blend + i
                side[k] = side[k] * a + side[begin - blend + i] * b
    return left, right, begin


# --- Level blocks and the stage table (sections 2.1 and 4.4) ------------------------------------

class Sounds(Block):
    def walk(self, scene, prefix='', depth=0):
        """Yields (node id, type, sound name); ids are those of tools/import_local_assets.py."""
        stack, seen = [self.ptr(scene + 8)], set()
        while stack:
            n = stack.pop()
            if n is None or n in seen:
                continue
            seen.add(n)
            kind, props = self.text(self.ptr(n)), self.ptr(n + 28)
            for i in range(self.u32(n + 24) if props is not None else 0):
                q = props + i * 16
                at, which = self.ptr(q + 12), struct.unpack_from('<H', self.b, q + 4)[0]
                if at is None:
                    continue
                if which == 14 and kind in NODES and self.text(self.ptr(q)) == 'sound' and self.text(self.ptr(at)):
                    yield prefix + str(n), kind, self.text(self.ptr(at))
                elif which == 20 and kind == 'reference' and self.text(self.ptr(q)) == 'object' and depth <= 3:
                    yield from self.walk(at, prefix + str(n) + '/', depth + 1)
            kids = self.ptr(n + 44)
            if kids is not None:
                stack += [self.ptr(kids + i * 4) for i in range(self.u32(n + 40))]


def stage_table(b):
    """{(world, stage): (song, has voices, stream volume, sequence volume)}"""
    out = {}
    for i in range(struct.unpack_from('<I', b, 8)[0]):
        o = 20 + i * 1256
        song = b[o + 162:b.index(0, o + 162)].decode('latin1')
        out[struct.unpack_from('<2h', b, o + 152)] = (song, b[o + 190] == 3, *struct.unpack_from('<2f', b, o + 192))
    return out


def unpack_job(iso, at, size, block):
    """Decompresses one archive and keeps its sound banks. Returns (block, [bank names], [sound nodes])."""
    with open(iso, 'rb') as f:
        f.seek(at)
        b = gprs(f.read(size))
    names = []
    for x in re.finditer(b'SGXD', b):
        bank = Bank(b[x.start():])
        names.append(bank.name)
        save_bank(bank)
    nodes = []
    if block in STAGES.values():
        r = Sounds(b)
        nodes = list(r.walk(r.ptr(r.ptr(8) + 8)))
    elif 'stage_conf.bin' in garc_names(b).values():
        start = next(o for o, n in garc_names(b).items() if n == 'stage_conf.bin')
        with open(os.path.join(TMP, 'stage_conf.bin'), 'wb') as f:
            f.write(b[start:])
    return block, names, nodes


def save_bank(bank):
    path = os.path.join(TMP, bank.name + '.sgd')
    if not os.path.exists(path):
        with open('%s.%d' % (path, os.getpid()), 'wb') as f:
            f.write(bank.b[:bank.size])
        os.replace(f.name, path)


@functools.lru_cache(maxsize=2)
def load_bank(name):
    with open(os.path.join(TMP, name + '.sgd'), 'rb') as f:
        return Bank(f.read())


def work(job):
    try:
        return job[0](*job[1:])
    except Exception as error:
        raise RuntimeError('%s %s' % (job[0].__name__, [a for a in job[1:] if not isinstance(a, bytes)])) from error


def main():
    began = time.time()
    iso = os.path.abspath(sys.argv[1])
    if not shutil.which('ffmpeg'):
        sys.exit('ffmpeg was not found on the PATH.')
    shutil.rmtree(OUT, ignore_errors=True)
    for folder in ('tmp', 'songs', 'sounds', 'stages'):
        os.makedirs(os.path.join(OUT, folder), exist_ok=True)
    open(os.path.join(os.path.dirname(OUT), '.gdignore'), 'a').close()
    with open(iso, 'rb') as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m, \
            multiprocessing.Pool(max(1, (os.cpu_count() or 2) - 2)) as pool:
        at, size = iso_find(m, 'PSP_GAME/USRDIR/data/DATA.BIN')
        sectors = [(o - at, m[o:o + 4]) for o in range(at, at + size, SECTOR)]
        starts = [o for o, tag in sectors if tag == b'GPRS']
        ends = dict(zip(starts, starts[1:] + [size]))
        # The common archives and the characters come before the first level.
        wanted = [o for o in starts if o in STAGES.values() or o < 10000000]
        stages, banks = {}, {}
        for n, (block, names, nodes) in enumerate(pool.imap_unordered(
                work, [(unpack_job, iso, at + o, ends[o] - o, o) for o in wanted]), 1):
            banks[block], stages[block] = names, nodes
            print('\r%d/%d archives' % (n, len(wanted)), end='', flush=True)
        print()
        with open(os.path.join(TMP, 'stage_conf.bin'), 'rb') as f:
            table = stage_table(f.read())
        songs = {}
        for o, tag in sectors:
            if tag == b'SGXD':
                head, length = struct.unpack_from('<II', m, at + o + 8)
                songs[Bank(m[at + o:at + o + head]).name] = m[at + o:at + o + head + (length & 0x7FFFFFFF)]

        jobs = []
        needed = sorted({(c + '_' if table[k][1] else '') + table[k][0] for k in STAGES
                         for c in (CHARACTERS if table[k][1] else [''])} | {c + '_thema' for c in CHARACTERS})
        song_files, made = {}, set()

        def add(name, *job):
            path = os.path.join(OUT, 'songs', name)
            if name not in made:
                made.add(name)
                jobs.append((job[0], path, *job[1:]))
            return name

        for name in needed:
            bank = Bank(songs[name])
            save_bank(bank)
            _codec, _rate, count, loop, stop, _size, _at = bank.waves[0]
            assert count == stop
            channels, cues, mouths = perform(bank, loop, count)
            riff = bank.raw(0)
            parts = [[-1, add(hashlib.sha1(riff).hexdigest()[:12] + '.ogg', stream_job, riff, loop, TAIL, 6)]]
            for c in (10, 11, 12, 13, 0, 1, 2, 3):
                if c in channels and channels[c].notes:
                    parts.append([c, add(part_key(bank, channels[c], count + TAIL) + '.ogg', part_job, name, loop, count, c)])
            song_files[name] = {
                'loop': (loop + TAIL) / RATE, 'seconds': (count + TAIL) / RATE, 'parts': parts,
                'cues': {c: [round(t / RATE, 4) for t in v] for c, v in cues.items()},
                'mouths': {c: [[round(t / RATE, 4) for t, _v in v], [v for _t, v in v]] for c, v in mouths.items()}}
        jingles = {}
        for name in banks[0]:
            if name not in ('clear_jingle', 'gameover'):
                continue
            _codec, _rate, count, loop, _stop, length, start = load_bank(name).waves[0]
            data, _ = iso_find(m, STREAMS + name + '.sgb')
            loop = loop if loop < 1 << 31 else -1
            riff = m[data + start:data + start + length]
            jingles[name] = {'loop': loop / RATE if loop >= 0 else -1, 'seconds': count / RATE,
                             'ogg': add(hashlib.sha1(riff).hexdigest()[:12] + '.ogg', stream_job, riff, loop, 0, 6)}

        common = 'petton_prototype'
        uses = {}                                # (bank, sound) -> [placed, plain]

        def use(bank, sound, placed):
            uses.setdefault((bank, sound), [False, False])[0 if placed else 1] = True

        missing = set()
        for (world, stage), block in STAGES.items():
            names, nodes = list(dict.fromkeys(banks[block])), {}
            own = next((n for n in names if n.startswith('st_')), None)
            for node, kind, sound in stages[block]:
                if kind == 'oneshot_voice':
                    continue                     # One of VOICES.
                holder = next((n for n in names + [common] if sound in load_names(n)), None)
                if holder is None:
                    missing.add(sound)
                    continue
                nodes[node] = sound
                use(holder, sound, kind in PLACED)
            for node, kind, sound in stages[block]:
                if kind == 'oneshot_voice':
                    nodes[node] = sound
            for n in names:
                for sound in load_names(n):
                    if sound.startswith('em_') or n == own and sound in STAGE_BANK:
                        use(n, sound, False)
            song, voices, stream_volume, part_volume = table[world, stage]
            with open(os.path.join(OUT, 'stages', '%09d.json' % block), 'w') as f:
                json.dump({'song': song, 'voices': voices, 'stream_volume': stream_volume, 'part_volume': part_volume,
                           'banks': names, 'nodes': nodes}, f, indent=1)
        for sound in COMMON:
            use(common, sound, False)
        for short in CHARACTERS:
            bank = short + '_locoroco'
            for sound in VOICES:
                use(bank, short + '_' + sound, False)
        index = {}
        for (bank, sound), (placed, plain) in uses.items():
            if bank not in index:
                index[bank] = {}
                os.makedirs(os.path.join(OUT, 'sounds', bank), exist_ok=True)
            jobs.append((sound_job, bank, bank, sound, placed, plain))
        # Long ones first, so that the last jobs are short.
        jobs.sort(key=lambda j: (j[0] is not part_job, j[0] is not stream_job, '_Amb' not in str(j[3])))
        gains = {}
        for n, result in enumerate(pool.imap_unordered(work, jobs), 1):
            if len(result) == 2:
                gains[os.path.basename(result[0])] = result[1]
            else:
                index[result[0]][result[1]] = result[2]
            print('\r%d/%d recordings' % (n, len(jobs)), end='', flush=True)
    print()
    for name, song in song_files.items():
        song['parts'] = [[c, file, round(gains[file], 5)] for c, file in song['parts']]
        with open(os.path.join(OUT, 'songs', name + '.json'), 'w') as f:
            json.dump(song, f, separators=(',', ':'))
    for jingle in jingles.values():
        jingle['gain'] = gains[jingle['ogg']]
    with open(os.path.join(OUT, 'songs', 'jingles.json'), 'w') as f:
        json.dump(jingles, f, indent=1)
    for bank, entries in index.items():
        with open(os.path.join(OUT, 'sounds', bank, 'index.json'), 'w') as f:
            json.dump(entries, f, indent=1, sort_keys=True)
    shutil.rmtree(TMP, ignore_errors=True)
    total = sum(os.path.getsize(os.path.join(d, f)) for d, _, files in os.walk(OUT) for f in files)
    print('%d songs, %d effects, %.0f MB in %s, %.0f s' % (len(song_files), len(uses), total / 1e6, OUT, time.time() - began))
    if missing:
        print('not on the disc: ' + ', '.join(sorted(missing)))


@functools.lru_cache(maxsize=None)
def load_names(name):
    return frozenset(load_bank(name).names)


if __name__ == '__main__':
    main()
