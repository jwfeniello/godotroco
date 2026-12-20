"""Decode textures and level outlines from your own disc image into local_assets/ for A/B comparison.

    python tools/import_local_assets.py "path/to/game.iso"

The output is git-ignored and holds a .gdignore, so Godot neither imports nor
exports it. Standard library only.
"""
import hashlib, json, math, mmap, multiprocessing, os, re, struct, sys, zlib

SECTOR = 2048
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'local_assets')


def iso_find(m, path):
    lba, size = struct.unpack_from('<I4xI', m, 16 * SECTOR + 156 + 2)
    for part in path.encode().split(b'/'):
        at, end, hit = lba * SECTOR, lba * SECTOR + size, None
        while at < end:
            n = m[at]
            if n == 0:
                at = (at // SECTOR + 1) * SECTOR
                continue
            if m[at + 33:at + 33 + m[at + 32]].split(b';')[0] == part:
                hit = struct.unpack_from('<I4xI', m, at + 2)
            at += n
        if hit is None:
            raise FileNotFoundError(path)
        lba, size = hit
    return lba * SECTOR, size


def gprs(d, p=0):
    """LZ with MSB-first flag bits. 0: literal. 10: near match. 11: far match."""
    size = struct.unpack_from('>I', d, p + 4)[0]
    p += 8
    out, flags, left = bytearray(), 0, 0

    def bit():
        nonlocal flags, left, p
        if not left:
            flags, left, p = d[p], 8, p + 1
        left -= 1
        return flags >> left & 1

    while len(out) < size:
        if not bit():
            out.append(d[p])
            p += 1
            continue
        far = bit()
        back = d[p] - 256
        p += 1
        if far:
            for _ in range(4):
                back = back << 1 | bit()
            back -= 255
        length = 1
        while bit():
            length = length << 1 | bit()
        src = len(out) + back
        if src < 0:
            raise ValueError('match before start of data')
        for i in range(length + 1):
            out.append(out[src + i])
    return bytes(out)


def garc_names(b):
    """{data offset: file name} for a GARC archive."""
    names = {}
    if b[:4] == b'GARC' and b[0x20:0x24] == b'FILE':
        for i in range(struct.unpack_from('<I', b, 0x28)[0]):
            off, name = struct.unpack_from('<II', b, 0x40 + i * 24 + 8)
            names[off] = b[name:b.index(0, name)].decode('latin1')
    return names


def timp(b, at, palette=0):
    """(width, height, RGBA bytes) or None if the header is not understood.
    Some images hold several palettes; timp_palettes() says how many."""
    head, w, h, _n, pal_fmt, pix_fmt, swizzled, mips = struct.unpack_from('<4H4B', b, at + 16)
    pal, pix = struct.unpack_from('<II', b, at + 32)     # Further mip offsets follow.
    if head != 20 + 4 * mips or not (0 < w <= 1024 and 0 < h <= 1024):
        return None
    if pal_fmt == 11 and pix_fmt == 3:                   # No palette, plain RGBA.
        stride, rows, colors = w * 4 + 15 & ~15, h + 7 & ~7, None
    elif pal_fmt == 3 and pix_fmt in (4, 5):
        stride, rows = ((w + 1) // 2 if pix_fmt == 4 else w) + 15 & ~15, h + 7 & ~7
        count = 16 if pix_fmt == 4 else 256
        pal += palette * count * 4
        colors = [b[at + pal + i * 4:at + pal + i * 4 + 4] for i in range(count)]
    else:
        return None
    raw = b[at + pix:at + pix + stride * rows]
    if len(raw) < stride * rows:
        raw += bytes(stride * rows - len(raw))
    if swizzled:     # PSP layout: 16-byte by 8-row tiles.
        flat = bytearray(stride * rows)
        src = 0
        for ty in range(0, rows, 8):
            for tx in range(0, stride, 16):
                for y in range(8):
                    o = (ty + y) * stride + tx
                    flat[o:o + 16] = raw[src:src + 16]
                    src += 16
        raw = bytes(flat)
    out = bytearray()
    for y in range(h):
        row = raw[y * stride:(y + 1) * stride]
        if colors is None:
            out += row[:w * 4]
        elif pix_fmt == 4:
            out += b''.join(colors[row[x >> 1] >> (x & 1) * 4 & 15] for x in range(w))
        else:
            out += b''.join(colors[v] for v in row[:w])
    return w, h, bytes(out)


class Twister:
    """MT19937 with the plain 32-bit seed, as numbers from 0 to 1."""

    def __init__(self, seed):
        self.s, self.i = [seed & 0xffffffff], 624
        for k in range(1, 624):
            self.s.append((1812433253 * (self.s[-1] ^ self.s[-1] >> 30) + k) & 0xffffffff)

    def next(self):
        if self.i == 624:
            for k in range(624):
                y = self.s[k] & 0x80000000 | self.s[(k + 1) % 624] & 0x7fffffff
                self.s[k] = self.s[(k + 397) % 624] ^ y >> 1 ^ (0x9908b0df if y & 1 else 0)
            self.i = 0
        y = self.s[self.i]
        self.i += 1
        y ^= y >> 11
        y ^= y << 7 & 0x9d2c5680
        y ^= y << 15 & 0xefc60000
        return (y ^ y >> 18) / 4294967296


def wave_of(p):
    """Waving ground: [vertex, amplitude, phase] for each moving point (OBJECTS_SPEC 13.7)."""
    flat = p['collisionmesh']['vertices']
    pts = [(flat[i], -flat[i + 1]) for i in range(0, len(flat), 2)]        # y-up, as in the rules.
    x0, y0, x1, y1 = p['une_box'][0], -p['une_box'][3], p['une_box'][2], -p['une_box'][1]
    inside = [i for i, (x, y) in enumerate(pts) if x0 <= x <= x1 and y0 <= y <= y1]
    out = []
    for upper in (True, False):
        mine = [i for i in inside if (pts[i][1] >= 0) == upper]
        if not mine:
            continue
        xs = [pts[i][0] for i in mine] + [pts[inside[0]][0]]
        lo, hi, rng = min(xs), max(xs), Twister(int(p.get('rand_seed', 0)))

        def values(low, high, spacing, shape):
            if low == high:
                return [shape(low)] * len(mine)
            if spacing <= 0:
                return [shape(low + (high - low) * rng.next()) for _ in mine]
            table = [shape(low + (high - low) * rng.next()) for _ in range(math.ceil((hi - lo) / spacing) + 1)]
            res = []
            for i in mine:
                t = (pts[i][0] - lo) / spacing
                k = min(int(t), len(table) - 1)
                res.append(table[k] + (table[min(k + 1, len(table) - 1)] - table[k]) * (t - k))
            return res

        depth = values(p['depth_min'], p['depth_max'], p.get('depth_rand', 0), lambda v: v / 2)
        wave = values(p['cycle_min'], p['cycle_max'], p.get('cycle_rand', 0), lambda v: 2 * math.pi / v if v else 0.0)
        lock = p.get('lock_range', 0)
        for i, a, w in zip(mine, depth, wave):
            x = pts[i][0]
            if lock > 0 and x - lock < lo:
                a *= (x - lo) / lock
            if lock > 0 and x + lock > hi:
                a *= (hi - x) / lock
            out.append([i, round(a, 4), round(w * x, 5)])
    return out


class Block:
    """Reads one level block. Coordinates come out y-down; units are unchanged."""

    def __init__(self, b):
        self.b, self.objects, self.events, self.forward = b, [], [], []

    def u32(self, o):
        return struct.unpack_from('<I', self.b, o)[0]

    def ptr(self, o):
        v = self.u32(o)
        return v & 0x03FFFFFC if v & 1 and not v & 2 else None

    def floats(self, o, n):
        return list(struct.unpack_from('<%df' % n, self.b, o))

    def text(self, o):
        return self.b[o:self.b.index(0, o)].decode('latin1') if o is not None else ''

    def slots(self, o):
        """Event indices, ended by a negative number."""
        out = []
        while o is not None:
            v = struct.unpack_from('<i', self.b, o)[0]
            if v < 0:
                break
            out.append(v)
            o += 4
        return out

    def points(self, o, n):
        return [round(-v if i & 1 else v, 4) for i, v in enumerate(self.floats(o, n * 2))]

    def mesh(self, o):
        count, groups = self.u32(o), []
        for g in range(self.u32(o + 8)):
            q = self.ptr(o + 12) + g * 32
            n = self.u32(q)
            friction, sticky, plain = struct.unpack_from('<fII', self.b, q + 8)
            group = {'friction': friction, 'sticky': sticky, 'plain': plain,
                     'segments': list(struct.unpack_from('<%dh' % (n * 2), self.b, self.ptr(q + 4))) if n else []}
            out = self.slots(self.ptr(q + 28))
            if out:
                group['out'] = out
            groups.append(group)
        return {'vertices': self.points(self.ptr(o + 4), count) if count else [], 'groups': groups}

    def track(self, o, kind):
        """Animation samples at 30 per second, decoded."""
        first, last, _length, step = self.floats(o + 4, 4)
        flags, n, at = self.u32(o + 20), self.u32(o + 24), self.ptr(o + 28)
        if kind == 1:
            data = [self.u32(at + i // 32 * 4) >> (31 - i % 32) & 1 for i in range(n)]
        elif kind == 7:
            data = list(struct.unpack_from('<%di' % n, self.b, at))
        elif kind in (9, 45):
            low, span = self.floats(o + 32, 2)
            sign = -1.0 if kind == 45 else 1.0
            data = [round(sign * (low + span * q / 65535), 5) for q in struct.unpack_from('<%dH' % n, self.b, at)]
        elif kind == 16:
            k = self.floats(o + 32, 6)
            raw = struct.unpack_from('<%dH' % (n * 3), self.b, at)
            data = [[round(k[a] + k[a + 3] * raw[i * 3 + a] / 65535, 4) for a in range(3)] for i in range(n)]
        else:
            return None
        return {'first': first, 'last': last, 'step': step, 'flags': flags, 'data': data}

    def value(self, kind, o, count):
        if kind in (1, 7, 46):
            return struct.unpack_from('<i', self.b, o)[0]
        if kind == 9:
            return self.floats(o, 1)[0]
        if kind == 45:
            return -self.floats(o, 1)[0]             # Clockwise is positive when y points down.
        if kind == 16:
            return self.floats(o, 3)
        if kind == 32:                                # Box, as min x, min y, max x, max y.
            x0, y0, _, x1, y1, _ = self.floats(o, 6)
            return [min(x0, x1), min(-y0, -y1), max(x0, x1), max(-y0, -y1)]
        if kind == 36:                                # Thick line: two ends and a half-width.
            x0, y0, x1, y1, half = self.floats(o, 5)
            return [x0, -y0, x1, -y1, half]
        if kind == 15:
            return self.points(o, count)
        if kind == 44:
            at = self.ptr(o + 12)
            return list(struct.unpack_from('<3h', self.b, at)) if at is not None else None
        if kind in (47, 48):
            at = self.ptr(o + 20)
            if at is None:
                return None
            out, extra = self.mesh(at), self.ptr(o + 28)
            out['springs'] = [list(struct.unpack_from('<hhf', self.b, self.ptr(extra + 4) + i * 8))
                              for i in range(self.u32(extra))] if extra is not None and kind == 48 else []
            return out
        if kind == 42:                                # Spring platform.
            n, pts = self.u32(o + 44), self.ptr(o + 48)
            m, spr = self.u32(o + 52), self.ptr(o + 56)
            k, pins = self.u32(o + 36), self.ptr(o + 40)
            table, shape = self.ptr(o + 28), self.mesh(self.ptr(o + 20))
            return {'points': [c for i in range(n) for c in self.points(pts + i * 16, 1)],
                    'springs': [[struct.unpack_from('<f', self.b, spr + i * 16 + 4)[0],
                                 *struct.unpack_from('<2H', self.b, spr + i * 16 + 12)] for i in range(m)],
                    'pinned': list(struct.unpack_from('<%dh' % k, self.b, pins)) if k else [],
                    'map': [struct.unpack_from('<H', self.b, table + i * 16)[0] for i in range(len(shape['vertices']) // 2)],
                    # Riders name drawing vertices; this leads from those to collision vertices (-1: inner).
                    'riders': list(struct.unpack_from('<%dh' % struct.unpack_from('<H', self.b, o + 14)[0], self.b, self.ptr(o + 24))),
                    'groups': shape['groups']}
        return None

    def named_slots(self, kind, o):
        """Signals of a template: {name: [slots]}."""
        out = {}
        if kind == 37:
            at = self.ptr(o)
            for v in self.slots(at) if at is not None else []:
                out.setdefault(None, []).append(v)
        else:
            while self.u32(o):
                pair = self.ptr(o)
                out[self.text(self.ptr(pair))] = self.slots(self.ptr(pair + 4))
                o += 4
        return out

    def scene(self, o, parent, prefix, depth=0):
        """Adds a scene record's nodes. Template instances are expanded in place."""
        base, first = len(self.events), len(self.objects)
        table = self.ptr(o + 48)
        rows = []
        if table is not None:
            slots = self.ptr(table + 4)
            for i in range(self.u32(table)):
                q = slots + i * 20
                rows.append(self.ptr(q + 16))
                self.events.append({'name': self.text(self.ptr(q)), 'on': struct.unpack_from('<h', self.b, q + 10)[0], 'to': -1})
                self.forward.append([])
        by_offset, junctions, later = {}, [], []
        stack = [(self.ptr(o + 8), parent)]
        while stack:
            n, up = stack.pop()
            if n is None or n in by_offset:
                continue
            index = len(self.objects)
            by_offset[n] = index
            item = {'id': prefix + str(n), 'name': self.text(self.ptr(n)), 'path': self.text(self.ptr(n + 4)), 'parent': up,
                    'pos': None, 'rot': 0.0, 'scale': [1.0, 1.0], 'props': {}, 'in': {}, 'out': {}}
            self.objects.append(item)
            props, kinds, signals = self.ptr(n + 28), [], {}
            for i in range(self.u32(n + 24) if props is not None else 0):
                q = props + i * 16
                kind, name = struct.unpack_from('<H', self.b, q + 4)[0], self.text(self.ptr(q))
                count, at = self.u32(q + 8), self.ptr(q + 12)
                kinds.append((name, kind))
                if at is None:
                    continue
                if kind == 23:
                    v = struct.unpack_from('<i', self.b, at)[0]
                    if v >= 0:
                        item['in'][name] = base + v
                elif kind == 24:
                    v = self.slots(at)
                    if v:
                        item['out'][name] = [base + k for k in v]
                elif kind in (37, 38):
                    signals[name] = self.named_slots(kind, at)
                elif kind == 20:
                    if name == 'object' and item['name'] == 'reference':
                        later.append((index, at, signals))
                elif kind == 26:
                    item['mesh'] = self.mesh(at)
                    for g in item['mesh']['groups']:
                        g['out'] = [base + k for k in g.get('out', [])]
                elif name == 'pos':
                    x, y, z = self.floats(at, 3)
                    item['pos'], item['z'] = [round(x, 4), round(-y, 4)], z
                elif name == 'rotZ':
                    item['rot'] = self.value(45, at, 1)
                elif name == 'scale':
                    item['scale'] = self.floats(at, 3)[:2]
                else:
                    v = self.value(kind, at, count)
                    if v is not None:
                        item['props'][name] = v
                        if kind in (47, 48):
                            for g in v['groups']:
                                g['out'] = [base + k for k in g.get('out', [])]
            if item['name'] in ('uneune', 'uneplus') and 'collisionmesh' in item['props']:
                item['props']['wave'] = wave_of(item['props'])
            record = self.ptr(n + 48)
            lists = self.ptr(record + 16) if record is not None else None
            if lists is not None:
                tracks, order = {}, []
                for i in range(self.u32(lists)):
                    which, at = self.u32(lists + 4 + i * 8), self.ptr(lists + 8 + i * 8)
                    if at is None or which >= len(kinds):
                        continue
                    t = self.track(at, kinds[which][1])
                    if t:
                        name = kinds[which][0]
                        if name == 'pos':
                            t['data'] = [[v[0], round(-v[1], 4)] for v in t['data']]
                        elif name == 'scale':
                            t['data'] = [v[:2] for v in t['data']]
                        tracks[name] = t
                        order.append(name)
                if tracks:
                    item['tracks'], item['lead'] = tracks, order[0]
            if item['name'] == 'junction':
                junctions.append(signals)
            kids = self.ptr(n + 44)
            if kids is not None:
                stack += [(self.ptr(kids + i * 4), index) for i in range(self.u32(n + 40) - 1, -1, -1)]
        for i, target in enumerate(rows):
            self.events[base + i]['to'] = by_offset.get(target, -1)
        # Templates: their nodes hang below the reference, and signals cross by name.
        for index, at, signals in later:
            if depth > 3:
                continue
            inner = len(self.events)
            found = self.scene(at, index, self.objects[index]['id'] + '/', depth + 1)
            outer_in = [base + k for k in (signals.get('in_signals') or {}).get(None, [])]
            outer_out = {k: [base + v for v in vs] for k, vs in (signals.get('out_signals') or {}).items() if k}
            for j in found:
                inner_out = {k: [inner + v for v in vs] for k, vs in (j.get('out_signals') or {}).items() if k}
                for slot in outer_in:
                    self.forward[slot] += inner_out.get('eout_' + self.events[slot]['name'][4:], [])
                for k in (j.get('in_signals') or {}).get(None, []):
                    self.forward[inner + k] += outer_out.get('eout_' + self.events[inner + k]['name'][4:], [])
        return junctions


def level(b):
    """Fixed terrain, objects, event links and bounds of one level block, or None."""
    if len(b) < 16 or b[:8] != b'\xff\xff\xff\xff\0\0\0\0':
        return None
    r = Block(b)
    root = r.ptr(8)
    scene, mesh, box = r.ptr(root + 8), r.ptr(root + 12), r.ptr(root + 16)
    if mesh is None or box is None or scene is None:
        return None
    r.scene(scene, -1, '')
    parents = {o['parent'] for o in r.objects}
    for i, o in enumerate(r.objects):     # Drawing-only animation; tools/import_scenery.py has it.
        if o['name'] == 'movingbg' and i not in parents:
            o.pop('tracks', None)
    x, y, w, h = r.floats(box, 4)
    return {'bounds': [x, -y - h, w, h], 'objects': r.objects, 'events': r.events,
            'forward': {str(i): f for i, f in enumerate(r.forward) if f}, **r.mesh(mesh)}


def timp_palettes(b, at):
    return max(1, struct.unpack_from('<H', b, at + 22)[0])


def png(path, w, h, rgba):
    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    rows = b''.join(b'\0' + rgba[y * w * 4:(y + 1) * w * 4] for y in range(h))
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0))
                + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))


STAGES = dict(zip(((w, s) for w in range(1, 6) for s in range(1, 9)), (
    150765568, 197165056, 39944192, 125698048, 45219840, 53805056, 69337088, 95092736,
    151781376, 58490880, 67862528, 127008768, 175046656, 118652928, 55541760, 96665600,
    60489728, 47710208, 176521216, 130088960, 50593792, 72384512, 41385984, 90570752,
    173703168, 195690496, 121077760, 70680576, 127991808, 52363264, 62488576, 93159424,
    153944064, 194281472, 42729472, 131104768, 117112832, 46202880, 66191360, 200212480)))


def add_settings(path):
    """Writes each stage's ground friction, from the game's stage table, into its level file."""
    with open(path, 'rb') as f:
        b = f.read()
    for i in range(struct.unpack_from('<I', b, 8)[0]):
        at = 20 + i * 1256
        block = STAGES.get(struct.unpack_from('<2h', b, at + 152))
        level_file = os.path.join(OUT, 'levels', '%09d.json' % (block or 0))
        if block and os.path.exists(level_file):
            with open(level_file) as f:
                shape = json.load(f)
            shape['friction'] = round(struct.unpack_from('<f', b, at + 108)[0], 4)
            with open(level_file, 'w') as f:
                json.dump(shape, f, separators=(',', ':'))


def work(job):
    iso, at, size, block = job
    with open(iso, 'rb') as f:
        f.seek(at)
        b = gprs(f.read(size))
    names, found, bad = garc_names(b), [], 0
    if 'stage_conf.bin' in names.values():
        with open(os.path.join(OUT, 'stage_conf.bin'), 'wb') as f:
            f.write(b[next(o for o, n in names.items() if n == 'stage_conf.bin'):])
    shape = level(b)
    if shape and any(g['segments'] for g in shape['groups']):
        with open(os.path.join(OUT, 'levels', '%09d.json' % block), 'w') as f:
            json.dump(shape, f, separators=(',', ':'))
    for x in re.finditer(b'TIMP\x01\x00\x01\x00', b):
        try:
            tex = timp(b, x.start())
        except (struct.error, IndexError):
            tex = None
        if tex is None:
            bad += 1
            continue
        key = hashlib.sha1(struct.pack('<II', *tex[:2]) + tex[2]).hexdigest()[:12]
        path = os.path.join(OUT, 'textures', key + '.png')
        if not os.path.exists(path):
            png(path, *tex)
        for k in range(1, timp_palettes(b, x.start())):
            extra = os.path.join(OUT, 'textures', '%s_p%d.png' % (key, k))
            if not os.path.exists(extra):
                png(extra, *timp(b, x.start(), k))
        found.append({'id': key, 'w': tex[0], 'h': tex[1], 'offset': x.start(), 'name': names.get(x.start(), '')})
    return block, found, bad


def main():
    iso = os.path.abspath(sys.argv[1])
    for folder in ('textures', 'levels'):
        os.makedirs(os.path.join(OUT, folder), exist_ok=True)
    open(os.path.join(OUT, '.gdignore'), 'w').close()
    with open(iso, 'rb') as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m:
        at, size = iso_find(m, 'PSP_GAME/USRDIR/data/DATA.BIN')
        starts = [o for o in range(at, at + size, SECTOR) if m[o:o + 4] == b'GPRS']
    ends = starts[1:] + [at + size]
    jobs = [(iso, s, e - s, s - at) for s, e in zip(starts, ends)]
    index, bad = {}, 0
    with multiprocessing.Pool(max(1, (os.cpu_count() or 2) - 2)) as pool:
        for n, (block, found, errors) in enumerate(pool.imap_unordered(work, jobs), 1):
            index[str(block)] = found
            bad += errors
            print('\r%d/%d archives' % (n, len(jobs)), end='', flush=True)
    add_settings(os.path.join(OUT, 'stage_conf.bin'))
    with open(os.path.join(OUT, 'textures.json'), 'w') as f:
        json.dump(index, f, indent=1, sort_keys=True)
    print('\n%d levels' % len(os.listdir(os.path.join(OUT, 'levels'))))
    print('%d unique textures, %d undecoded' % (len({t['id'] for v in index.values() for t in v}), bad))


if __name__ == '__main__':
    main()
