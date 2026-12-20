"""Convert level scenery and character faces from your own disc image for A/B comparison.

    python tools/import_scenery.py "path/to/game.iso" [block ...]

Follows docs/SCENERY_SPEC.md. Writes local_assets/scenery/, which git ignores: one file per
level block (<block>.lvl), one per character (characters/), and shared textures. A .lvl file is
a zlib-packed Godot Variant, so the engine reads it with one bytes_to_var() call.
Coordinates are converted to y-down; units are unchanged. Standard library only.
"""
import hashlib, math, mmap, multiprocessing, os, struct, sys, zlib
from import_local_assets import SECTOR, garc_names, gprs, iso_find, png, timp

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'local_assets', 'scenery')

# SCENERY_SPEC section 0. Other blocks are not listed there and get white.
CLEAR = {
    (255, 255, 255): (150765568, 151781376, 153944064, 42729472),
    (230, 242, 250): (197165056, 195690496, 194281472),
    (255, 255, 250): (39944192, 45219840, 47710208, 41385984, 46202880),
    (138, 219, 255): (125698048, 127008768, 55541760, 130088960, 127991808, 52363264, 131104768),
    (239, 238, 223): (53805056, 67862528, 66191360),
    (250, 254, 253): (69337088, 72384512, 70680576),
    (120, 50, 68): (95092736, 96665600, 90570752, 93159424),
    (255, 66, 0): (58490880, 60489728, 62488576),
    (102, 167, 255): (175046656, 176521216, 50593792, 173703168),
    (65, 100, 145): (118652928, 121077760, 117112832),
    (123, 201, 251): (200212480,),
}

# Node types drawn from their "mesh" property.
MESHES = {'movingbg', 'moving', 'moveplus', 'rolling', 'rollhana', 'drum', 'bumper', 'kenban', 'crane',
          'kakushi', 'sigemi', 'bganim'}
# Node types drawn from nested bundles: (property, clip at rest or None).
BUNDLES = {
    'toge': [('object', 'run')], 'muimui': [('object', 'muimui_jump_idle')], 'mojya': [('object', 'kyoro')],
    'ojya': [('object', 'kyoro')], 'ojyajya': [('object', 'kyoro')], 'kojya': [('object', 'walk')],
    'kinomi_a': [('object', None)], 'kinomi_b': [('object', None)],
    'kinomi_c': [('object', None)], 'nyokkieye': [('object', None)], 'chaseeye': [('object', None)],
    'musukusu': [('object', 'hide')], 'animplus': [('object', 'waiting')], 'frontanim': [('object', None)], 'tutorialmuimui': [('object', None)], 'muising': [('object', None)], 'shukuhou': [('object', 'waiting')], 'muimui_crane': [('object', 'crane_center')],
    'hakarisw_a': [('dodaiObject', None), ('baneObject', None), ('daiObject', None)],
}
BUNDLES.update({n: [('object', 'idle')] for n in (
    'bottyoro', 'chuppa', 'gamechuppa', 'capricho', 'domingo', 'gamumut', 'kerakera', 'unfuku', 'putoragenyo',
    'ikarinyokki')})
BUNDLES.update({n: [('object', 'sleep')] for n in (
    'sun', 'moon', 'kabenyokki', 'konyokki', 'kunakuna', 'kunamama', 'muimuisleep', 'nenyokki')})
SOFT = {'softbody': 'collisionmesh', 'softstage': 'collisionmesh', 'jumpbody': 'collisionmesh',
        'uneune': 'collisionmesh', 'uneplus': 'collisionmesh', 'cball': 'collisionmesh', 'bane': 'spring'}
# Node types whose picture is built at run time from materials.
RIBBONS = {'hana': ('kuki_mat', 'hana_mat', 'happa_mat'), 'hanage': ('material',), 'trampoline': ('material',),
           'oneway': ('material',), 'seesaw': ('object',), 'rope': ('tsuru_mat', 'sentan_mat'), 'water': ('colmat',)}
COINS = ('coin_', 'kcoin_', 'mcoin_')
CAMERA = {'start', 'cam_area_trigger', 'cam_poly_trigger', 'camera_offset', 'group_range_change', 'fixed_camera',
          'anim_camera'}
# Level-editor pieces, menus and screen overlays: neither drawn nor searched.
SKIP = {'edit_collision', 'editbase', 'frontplus', 'titlemenumap'}
TRACKS = {'pos': 0, 'rotZ': 1, 'scale': 2, 'visibility': 3, 'orthographicWidth': 4}


# --- Godot Variant encoding ---------------------------------------------------------------------

class Packed:
    """A Godot packed array: variant type number, element count and raw little-endian data."""
    def __init__(self, kind, count, data):
        self.kind, self.count, self.data = kind, count, data


def floats(v):
    return Packed(32, len(v), struct.pack('<%df' % len(v), *v))


def ints(v):
    return Packed(30, len(v), struct.pack('<%di' % len(v), *v))


def points(v):
    """PackedVector2Array from a flat list."""
    return Packed(35, len(v) // 2, struct.pack('<%df' % len(v), *v))


def colors(v):
    return Packed(37, len(v), b''.join(struct.pack('<4f', *(c / 255 for c in x)) for x in v))


class Vec2(tuple):
    pass


class Rgba(tuple):
    pass


def variant(v, out):
    pad = lambda n: b'\0' * (-n % 4)
    if v is None:
        out.append(struct.pack('<I', 0))
    elif v is True or v is False:
        out.append(struct.pack('<II', 1, v))
    elif isinstance(v, int):
        out.append(struct.pack('<Iq', 2 | 1 << 16, v))
    elif isinstance(v, float):
        out.append(struct.pack('<Id', 3 | 1 << 16, v))
    elif isinstance(v, str):
        raw = v.encode()
        out.append(struct.pack('<II', 4, len(raw)) + raw + pad(len(raw)))
    elif isinstance(v, Vec2):
        out.append(struct.pack('<Iff', 5, *v))
    elif isinstance(v, Rgba):
        out.append(struct.pack('<I4f', 20, *(c / 255 for c in v)))
    elif isinstance(v, dict):
        out.append(struct.pack('<II', 27, len(v)))
        for k, x in v.items():
            variant(k, out)
            variant(x, out)
    elif isinstance(v, (list, tuple)):
        out.append(struct.pack('<II', 28, len(v)))
        for x in v:
            variant(x, out)
    elif isinstance(v, bytes):
        out.append(struct.pack('<II', 29, len(v)) + v + pad(len(v)))
    elif isinstance(v, Packed):
        out.append(struct.pack('<II', v.kind, v.count) + v.data)
    else:
        raise TypeError(type(v))


def save(path, value):
    """uint32 size of the packed data, then zlib data."""
    out = []
    variant(value, out)
    raw = b''.join(out)
    with open(path, 'wb') as f:
        f.write(struct.pack('<I', len(raw)) + zlib.compress(raw, 6))


# --- Transforms: (a, b, c, d, x, y), columns then origin, y-down --------------------------------

def local(pos, rot, scale):
    c, s = math.cos(rot), math.sin(rot)
    return c * scale[0], s * scale[0], -s * scale[1], c * scale[1], pos[0], pos[1]


def mul(m, n):
    return (m[0] * n[0] + m[2] * n[1], m[1] * n[0] + m[3] * n[1], m[0] * n[2] + m[2] * n[3],
            m[1] * n[2] + m[3] * n[3], m[0] * n[4] + m[2] * n[5] + m[4], m[1] * n[4] + m[3] * n[5] + m[5])


def grow(box, m, into):
    """Adds the corners of `box` moved by `m` to the box `into`."""
    for x in (box[0], box[2]):
        for y in (box[1], box[3]):
            px, py = m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]
            into[0], into[1] = min(into[0], px), min(into[1], py)
            into[2], into[3] = max(into[2], px), max(into[3], py)


EMPTY = (math.inf, math.inf, -math.inf, -math.inf)


# --- Reading a block ----------------------------------------------------------------------------

class Block:
    def __init__(self, b):
        self.b = b
        self.textures, self.texture_at = [], {}
        self.materials, self.material_at = [], {}      # [color, texture, repeats, offset, scale, live]
        self.placements = []                           # Placement record of each material.
        self.meshes, self.mesh_at = [], {}
        self.surfaces = []
        self.bundles, self.bundle_at = [], {}
        self.live = set()                              # Materials and placements with animation.

    def u32(self, o):
        return struct.unpack_from('<I', self.b, o)[0]

    def ptr(self, o):
        v = self.u32(o)
        return v & 0x03FFFFFC if v & 1 and not v & 2 else None

    def text(self, o):
        return self.b[o:self.b.index(0, o)].decode('latin1') if o is not None else ''

    def kids(self, o):
        at = self.ptr(o + 44)
        return [self.ptr(at + i * 4) for i in range(self.u32(o + 40))] if at is not None else []

    def props(self, o):
        """[(name, type, value pointer or None)]"""
        base = self.ptr(o + 28)
        out = []
        for i in range(self.u32(o + 24) if base is not None else 0):
            q = base + i * 16
            kind, count = struct.unpack_from('<hxxI', self.b, q + 4)
            out.append((self.text(self.ptr(q)), kind, self.ptr(q + 12) if count else None))
        return out

    def value(self, kind, o):
        if kind in (9, 45):
            return struct.unpack_from('<f', self.b, o)[0]
        if kind == 16:
            return struct.unpack_from('<3f', self.b, o)
        if kind == 32:
            return struct.unpack_from('<6f', self.b, o)
        if kind in (1, 7, 23):
            return struct.unpack_from('<i', self.b, o)[0]
        return None

    def signals(self, o):
        """Event indices of an output property."""
        out = []
        while len(out) < 256:
            v = struct.unpack_from('<i', self.b, o + len(out) * 4)[0]
            if v < 0:
                break
            out.append(v)
        return out

    # Images and materials.

    def texture(self, o):
        if o is None:
            return -1
        if o in self.texture_at:
            return self.texture_at[o]
        w, h, form = struct.unpack_from('<hhB', self.b, o + 8)
        bits = {1: 4, 3: 4, 4: 8, 7: 32}.get(form & 63)
        pal, levels = self.ptr(o + 16), self.ptr(o + 20)
        index = -1
        if bits and levels is not None and 0 < w <= 1024 and 0 < h <= 1024:
            index = self._decode(w, h, form, bits, pal, self.ptr(levels))
        self.texture_at[o] = index
        return index

    def _decode(self, w, h, form, bits, pal, at):
        b, stride, rows = self.b, max(16, w * bits // 8 + 15 & ~15), h + 7 & ~7
        raw = b[at:at + stride * rows]
        raw += bytes(stride * rows - len(raw))
        if not form & 64:
            flat, src = bytearray(stride * rows), 0
            for ty in range(0, rows, 8):
                for tx in range(0, stride, 16):
                    for y in range(8):
                        p = (ty + y) * stride + tx
                        flat[p:p + 16] = raw[src:src + 16]
                        src += 16
            raw = bytes(flat)
        if bits == 32:     # Not in the spec's list; only a few tiny images use it.
            rgba = b''.join(raw[y * stride:y * stride + w * 4] for y in range(h))
        else:
            if form & 63 == 3:
                lut = []
                for (v,) in struct.iter_unpack('<H', b[pal:pal + 32]):
                    r, g, bl = v & 31, v >> 5 & 63, v >> 11
                    lut.append(bytes((r << 3 | r >> 2, g << 2 | g >> 4, bl << 3 | bl >> 2, 255)))
            else:
                lut = [b[pal + i * 4:pal + i * 4 + 4] for i in range(1 << bits)]
            if bits == 4:
                pairs = [lut[v & 15] + lut[v >> 4] for v in range(256)]
                rgba = b''.join(b''.join(pairs[v] for v in raw[y * stride:y * stride + (w + 1) // 2])[:w * 4]
                                for y in range(h))
            else:
                rgba = b''.join(b''.join(lut[v] for v in raw[y * stride:y * stride + w]) for y in range(h))
        key = hashlib.sha1(struct.pack('<II', w, h) + rgba).hexdigest()[:16]
        if [key, w, h] in self.textures:
            return self.textures.index([key, w, h])
        path = os.path.join(OUT, 'textures', key)
        if not os.path.exists(path):
            part = path + '.%d' % os.getpid()
            with open(part, 'wb') as f:
                f.write(zlib.compress(rgba, 9))
            try:
                os.replace(part, path)
            except PermissionError:      # Another worker is writing the same image.
                os.remove(part)
        self.textures.append([key, w, h])
        return len(self.textures) - 1

    def material(self, o):
        if o in self.material_at:
            return self.material_at[o]
        place = self.ptr(o + 12)
        tex, repeats, offset, scale = -1, True, (0.0, 0.0), (1.0, 1.0)
        if place is not None:
            repeats = self.b[place + 12] & 3 == 0
            v = struct.unpack_from('<4f', self.b, place + 16)
            offset, scale = v[:2], v[2:]
            tex = self.texture(self.ptr(place + 32))
        self.material_at[o] = len(self.materials)
        self.materials.append([Rgba(self.b[o + 8:o + 12]), tex, repeats, Vec2(offset), scale, False])
        self.placements.append(place)
        return self.material_at[o]

    # Meshes are only queued at first: which materials move must be known before they are built.

    def mesh(self, o, indexed=False):
        if o in self.mesh_at:
            return self.mesh_at[o]
        strips = []      # (z, material, [(u, v, x, y, color or None)])
        count = struct.unpack_from('<h', self.b, o + 2)[0]
        parts = self.ptr(o + 8) if count > 0 else None
        shared = None
        if indexed and parts is not None:
            form, n = struct.unpack_from('<HH', self.b, o + 12)
            shared = self._vertices(form, n, self.ptr(o + 16))
        for i in range(count if parts is not None else 0):
            q = parts + i * 20
            mat, n, at = self.ptr(q + 8), self.u32(q + 12), self.ptr(q + 16)
            if mat is None or at is None:
                continue
            m = self.material(mat)
            for k in range(n):
                data = self.ptr(at + k * 8 + 4)
                if data is None:
                    continue
                if indexed:
                    which = struct.unpack_from('<%dH' % self.u32(at + k * 8), self.b, data)
                    strip = [shared[j] + (j,) for j in which]
                else:
                    strip = self._vertices(*struct.unpack_from('<HH', self.b, at + k * 8), data)
                if not strip:
                    continue
                z = strip[0][4]
                if abs(z) < 10000.0:     # A few empty-looking meshes hold garbage.
                    strips.append((round(z, 3), m, strip))
        self.mesh_at[o] = len(self.meshes)
        self.meshes.append(strips)
        return self.mesh_at[o]

    def _vertices(self, form, n, o):
        b = self.b
        if form:
            return [(u, v, x, -y, z, (r, g, bl, a)) for u, v, r, g, bl, a, x, y, z
                    in struct.iter_unpack('<2H4B3f', b[o:o + 20 * n])]
        return [(u, v, x, -y, z, None) for u, v, x, y, z in struct.iter_unpack('<2H3f', b[o:o + 16 * n])]

    def build(self, strips, outline=None):
        """Sorts strips by z and joins neighbours with one material: [[surface, z], ...]."""
        out, i = [], 0
        strips = sorted(strips, key=lambda s: s[0])
        while i < len(strips):
            z, m = strips[i][:2]
            group = []
            while i < len(strips) and strips[i][:2] == (z, m):
                group.append(strips[i][2])
                i += 1
            color, _tex, _rep, off, scale, live = self.materials[m]
            if color[3] == 0 and not live and not any(v[5] for s in group for v in s):
                continue
            off = (0.0, 0.0) if live else off
            xy, uv, tint, tris, links = [], [], [], [], []
            for s in group:
                base = len(xy) // 2
                for v in s:
                    xy += v[2:4]
                    uv += (v[0] / 32768 * scale[0] + off[0], v[1] / 32768 * scale[1] + off[1])
                    tint.append(v[5])
                    if outline:
                        links.append(outline[v[6]])
                for k in range(len(s) - 2):
                    p, q, r = s[k][2:4], s[k + 1][2:4], s[k + 2][2:4]
                    if p != q and q != r and p != r:
                        tris += (base + k, base + k + 1, base + k + 2)
            if not tris:
                continue
            surface = [m, points(xy), points(uv), ints(tris)]
            if any(tint):
                surface.append(colors([t or color for t in tint]))
            elif outline:
                surface.append(None)
            if outline:
                surface.append(ints(links))
            self.surfaces.append(surface)
            out.append([len(self.surfaces) - 1, z])
        return out

    def box(self, strips):
        box = list(EMPTY)
        for _z, _m, s in strips:
            for v in s:
                box[0], box[1] = min(box[0], v[2]), min(box[1], v[3])
                box[2], box[3] = max(box[2], v[2]), max(box[3], v[3])
        return box

    # Animation.

    def curve(self, kind, o, start, flip=True):
        """[flags, lead frames, length, step, samples, z samples or None]; frame = 30 t + lead."""
        begin, _end, length, step = struct.unpack_from('<4f', self.b, o + 4)
        flags, n, data = self.u32(o + 20), self.u32(o + 24), self.ptr(o + 28)
        if data is None or n == 0:
            return None
        depth = None
        if kind in (9, 45):
            base, span = struct.unpack_from('<2f', self.b, o + 32)
            sign = -1.0 if kind == 45 and flip else 1.0
            v = [sign * (base + span * q / 65535 if q else base) for q in struct.unpack_from('<%dH' % n, self.b, data)]
            samples = floats(v)
            still = len(set(v)) == 1
        elif kind == 16:
            lo, span = struct.unpack_from('<3f', self.b, o + 32), struct.unpack_from('<3f', self.b, o + 44)
            q = struct.unpack_from('<%dH' % (n * 3), self.b, data)
            axis = [[lo[a] + (span[a] * s / 65535 if s else 0.0) for s in q[a::3]] for a in range(3)]
            if flip:
                axis[1] = [-y for y in axis[1]]
            samples = points([c for pair in zip(axis[0], axis[1]) for c in pair])
            still = len(set(zip(axis[0], axis[1]))) == 1
            if len(set(axis[2])) > 1:
                depth = floats(axis[2])
        elif kind == 1:
            v = bytes(self.u32(data + (i >> 5) * 4) >> (31 - (i & 31)) & 1 for i in range(n))
            samples, still = v, len(set(v)) == 1
        else:
            return None
        if still and depth is None:
            n = 1
            samples = Packed(samples.kind, 1, samples.data[:len(samples.data) // samples.count]) \
                if isinstance(samples, Packed) else samples[:1]
        return [flags, start - begin, length, step, samples, depth]

    def track_list(self, o, props, start):
        """Reads one node's block: ([[track number, curve], ...], offset after it)."""
        count = self.u32(o)
        out = []
        for i in range(count):
            which, at = self.u32(o + 4 + i * 8), self.ptr(o + 8 + i * 8)
            if at is None or which >= len(props):
                continue
            name, kind, _ = props[which]
            if name in TRACKS:
                c = self.curve(kind, at, start, name != 'scale')
                if c:
                    out.append([TRACKS[name], c])
        return out, o + 4 + count * 8

    def material_tracks(self, record):
        """Texture and colour animation of a clip or node record: [[kind, target record, curve], ...].
        Kinds: 0 image, 1 offset u, 2 offset v, 3 colour."""
        start, out = struct.unpack_from('<f', self.b, record + 4)[0], []
        for first in (20, 28):
            at = self.ptr(record + first + 4)
            for _ in range(self.u32(record + first) if at is not None else 0):
                count = self.u32(at)
                at += 4
                for _ in range(count):
                    channel, c = self.u32(at), self.ptr(at + 4)
                    at += 8
                    if c is None:
                        continue
                    begin, _end, length, step = struct.unpack_from('<4f', self.b, c + 4)
                    flags, n, data = self.u32(c + 20), self.u32(c + 24), self.ptr(c + 28)
                    if data is None:
                        continue
                    if first == 28:
                        target, kind = self.ptr(c + 32), 3
                        samples = colors([self.b[data + i * 4:data + i * 4 + 4] for i in range(n)])
                    elif channel % 5 == 0:
                        target, kind = self.ptr(c + 32), 0
                        samples = ints([self.texture(self.ptr(data + i * 4)) for i in range(n)])
                    elif channel % 5 in (3, 4):
                        target, kind = self.ptr(c + 40), channel % 5 - 2
                        samples = self.curve(9, c, start)[4]
                    else:
                        continue
                    self.live.add(target)
                    out.append([kind, target, [flags, start - begin, length, step, samples, None]])
        return out

    def resolve(self, tracks):
        """Turns target records into material indices."""
        at = {v: k for k, v in self.material_at.items()}
        return [[kind, m, curve] for kind, target, curve in tracks
                for m in range(len(self.materials)) if target in (at[m], self.placements[m])]

    def pose(self, props):
        """Stored pos (with z), rotation and scale, y-down."""
        v = {n: self.value(k, o) for n, k, o in props[:8] if o is not None and n in TRACKS}
        x, y, z = v.get('pos', (0.0, 0.0, 0.0))
        return (x, -y), z, -v.get('rotZ', 0.0), v.get('scale', (1.0, 1.0, 1.0)), bool(v.get('visibility', 1))

    # Nested bundles.

    def bundle(self, o):
        if o in self.bundle_at:
            return self.bundle_at[o]
        self.bundle_at[o] = index = len(self.bundles)
        out = {'names': [], 'parents': [], 'pos': [], 'rot': [], 'scale': [], 'shown': [], 'draws': [], 'clips': [],
               'depth': [], 'props': [], 'spots': []}
        self.bundles.append(out)
        self._bundle_nodes(out, self.ptr(o + 8), -1, (0.0, 1.0))
        mine = len(out['names'])
        table = self.ptr(o + 12)
        for i in range(self.u32(table) if table is not None else 0):
            c = self.ptr(self.ptr(table + 4) + i * 4)
            if c is None:
                continue
            start, end, speed = struct.unpack_from('<3f', self.b, c + 4)
            at, tracks = self.ptr(c + 16), []
            for node in range(mine if at is not None else 0):
                try:
                    found, at = self.track_list(at, out['props'][node], start)
                except struct.error:     # The cameras of the guide and the singers have none in later clips.
                    break
                tracks += [[node] + t for t in found]
            out['clips'].append([self.text(self.ptr(c)), abs(speed) * (end - start), tracks, self.material_tracks(c)])
        # A further bundle hangs from its node and keeps its resting pose.
        for node in range(mine):
            for name, kind, at in out['props'][node]:
                if kind == 20 and at is not None:
                    self._bundle_nodes(out, self.ptr(at + 8), node, out['depth'][node])
        return index

    def _bundle_nodes(self, out, o, parent, depth):
        if o is None:
            return
        props = self.props(o)
        pos, z, rot, scale, shown = self.pose(props)
        z, zs = depth[0] + depth[1] * z, depth[1] * scale[2]
        me = len(out['names'])
        out['names'].append(self.text(self.ptr(o + 4)).rpartition('|')[2])
        if self.text(self.ptr(o)) == 'child_spot':
            out['spots'].append(me)
        out['parents'].append(parent)
        out['pos'] += pos
        out['rot'].append(rot)
        out['scale'] += scale[:2]
        out['shown'].append(int(shown))
        out['depth'].append((z, zs))
        out['props'].append(props)
        order = self.ptr(o + 36)
        for i in range(self.u32(o + 32) if order is not None else 0):
            _name, kind, at = props[self.u32(order + i * 4)]
            if at is not None and kind in (28, 41):
                out['draws'].append([me, self.mesh(at, kind == 41), z, zs])
        for kid in self.kids(o):
            self._bundle_nodes(out, kid, me, (z, zs))

    def finish_bundle(self, out):
        """Sorts the drawings by z and measures everything the clips can reach."""
        draws, box = [], list(EMPTY)
        for node, mesh, z, zs in out['draws']:
            draws += [[node, surface, z + dz * zs] for surface, dz in self.built[mesh]]
        boxes = [(node, self.boxes[mesh]) for node, mesh, _z, _zs in out['draws'] if self.boxes[mesh][0] < math.inf]
        for clip in out['clips'] or [['', 0.0, [], []]]:
            frames = int(clip[1]) + 1
            for f in range(0, frames, max(1, frames // 12)):
                world = self.bundle_pose(out, clip[2], f)
                for node, b in boxes:
                    grow(b, world[node], box)
        draws.sort(key=lambda d: d[2])
        for clip in out['clips']:
            clip[3] = self.resolve(clip[3])
        return {'names': out['names'], 'spots': out['spots'], 'parents': ints(out['parents']), 'pos': points(out['pos']),
                'rot': floats(out['rot']), 'scale': points(out['scale']), 'shown': bytes(out['shown']),
                'draws': draws, 'clips': out['clips'], 'box': floats(box if box[0] < math.inf else (0.0,) * 4)}

    def bundle_pose(self, out, tracks, frame):
        pos = [list(out['pos'][i * 2:i * 2 + 2]) for i in range(len(out['names']))]
        rot, scale = list(out['rot']), [list(out['scale'][i * 2:i * 2 + 2]) for i in range(len(out['names']))]
        for node, which, curve in tracks:
            if which > 2:
                continue
            v = sample(curve, frame)
            if which == 0:
                pos[node] = v
            elif which == 1:
                rot[node] = v[0]
            elif which == 2:
                scale[node] = v
        world = []
        for i, parent in enumerate(out['parents']):
            m = local(pos[i], rot[i], scale[i])
            world.append(m if parent < 0 else mul(world[parent], m))
        return world


def sample(curve, frame):
    """Nearest sample; only used to measure how far things move."""
    _flags, lead, length, step, data, _z = curve
    width = 8 if data.kind == 35 else 4
    i = min(data.count - 1, max(0, int(min(length, frame + lead) / step))) if step else 0
    return struct.unpack_from('<%df' % (width // 4), data.data, i * width)


# --- The scene ----------------------------------------------------------------------------------

class Scene(Block):
    def __init__(self, b):
        super().__init__(b)
        self.nodes, self.global_tracks = [], []
        self.reach = []      # Per node: (local box, its own matrices over time, parent).

    def walk(self, bundle, prefix, parent, shift):
        """Adds a scene or a template. `shift` is the parent's (z, z scale)."""
        table = self.ptr(bundle + 48)
        slots = self.ptr(table + 4) if table is not None else None
        count = self.u32(table) if slots is not None else 0
        starts = [struct.unpack_from('<h', self.b, slots + i * 20 + 10)[0] for i in range(count)]
        clips = self.ptr(bundle + 12)
        if clips is not None and self.u32(clips):
            first = self.ptr(self.ptr(clips + 4))
            if first is not None:
                self.global_tracks += self.material_tracks(first)
        inputs, first_new = {}, len(self.nodes)
        stack = [(self.ptr(bundle + 8), parent, shift)]
        while stack:
            o, parent, shift = stack.pop()
            if o is None:
                continue
            kind = self.text(self.ptr(o))
            if kind in SKIP:
                continue
            props = self.props(o)
            by_name = {n: (k, at) for n, k, at in props if at is not None}
            for name, (k, at) in by_name.items():
                if k == 23:
                    inputs[self.value(23, at)] = [prefix + str(o), name]
            if 'pos' in by_name:
                parent, shift = self.add(o, kind, props, by_name, prefix, parent, shift, starts)
            if kind == 'reference' and 'object' in by_name:
                self.walk(by_name['object'][1], prefix + str(o) + '/', parent, shift)
            stack += [(k, parent, shift) for k in reversed(self.kids(o))]
        # Camera areas are wired to camera offsets through the event table.
        for node in self.nodes[first_new:]:
            for name, v in list(node.get('props', {}).items()):
                if name.startswith('out_') and isinstance(v, list) and node['id'].rpartition('/')[0] == prefix[:-1]:
                    node['props'][name] = [inputs[i] for i in v if i in inputs]

    def add(self, o, kind, props, by_name, prefix, parent, shift, starts):
        pos, z, rot, scale, shown = self.pose(props)
        z, zs = shift[0] + shift[1] * z, shift[1] * scale[2]
        node = {'id': prefix + str(o), 'type': kind, 'parent': parent, 'pos': Vec2(pos), 'z': z, 'rot': rot,
                'scale': Vec2(scale[:2]), 'shown': shown}
        record = self.ptr(o + 48)
        if record is not None:
            start, end, speed = struct.unpack_from('<3f', self.b, record + 4)
            block = self.ptr(record + 16)
            tracks = self.track_list(block, props, start)[0] if block is not None else []
            if tracks:
                node['tracks'] = tracks
                first = tracks[0][1]
                node['frames'] = speed * (end - start)
                node['loops'] = bool(first[0] & 1)
                node['runs'] = kind == 'movingbg' and 'in_start' not in by_name
                if 'in_start' in by_name:
                    slot = self.value(23, by_name['in_start'][1])
                    node['runs'] = 0 <= slot < len(starts) and starts[slot] != 0
                if 'startdelay' in by_name:
                    node['wait'] = self.value(9, by_name['startdelay'][1])
            self.global_tracks += self.material_tracks(record)
        box = None
        if kind in MESHES and by_name.get('mesh', (0,))[0] == 28:
            node['mesh'] = self.mesh(by_name['mesh'][1])
        elif kind in SOFT and SOFT[kind] in by_name:
            node['soft'] = by_name[SOFT[kind]][1]
            self.mesh(node['soft'], True)
        elif kind in BUNDLES or kind.startswith('mi_') or kind.startswith('toge'):
            slots = BUNDLES.get(kind, BUNDLES['toge'])
            if kind.startswith('mi_'):
                slots = [('futabaObject', 'idle'), ('treeObject', 'idle'), ('miObject', None)]
                node['state'] = self.value(7, by_name['currentState'][1])
            node['bundles'] = [[self.bundle(by_name[n][1]), clip] for n, clip in slots if n in by_name]
            starts_hidden = by_name.get('startoff')
            if starts_hidden and kind == 'toge':
                node['shown'] = shown and not self.value(7, starts_hidden[1])
        elif kind in RIBBONS:
            # A seesaw's bundle holds no nodes, only a material.
            node['materials'] = [self.material(self.ptr(self.ptr(at + 20) if k == 20 else at))
                                 for k, at in (by_name[n] for n in RIBBONS[kind] if n in by_name)]
            if 'wave_high' in by_name:
                node['wave'] = self.value(9, by_name['wave_high'][1])
            box = {'hana': (-32, -110, 32, 5), 'hanage': (0, -3, 1.1, 3), 'trampoline': (-42, -8, 42, 8),
                   'oneway': (-42, -8, 42, 8), 'seesaw': (-52, -4, 52, 4), 'rope': (-12, -5, 12, 110), 'water': (-50, -32, 50, 70)}.get(kind)
        elif kind.startswith(COINS) or kind == 'event_item':
            box = (-12, -12, 12, 12)
        if kind == 'kakushi':
            node['fade'] = self.value(9, by_name['toumeitime'][1]) if 'toumeitime' in by_name else 30.0
            node['hidden'] = bool(self.value(7, by_name['startoff'][1])) if 'startoff' in by_name else False
        if kind == 'fall_symbol':
            node['meshes'] = [self.mesh(by_name[n][1]) for n in ('mesh_a', 'mesh_b', 'mesh_c') if n in by_name]
            node['count'] = self.value(7, by_name['fall_num'][1]) if 'fall_num' in by_name else 0
        if kind in CAMERA:
            node['props'] = self.camera(props)
        self.nodes.append(node)
        own = [local(pos, rot, scale)]
        if 'tracks' in node:
            own = []
            for f in range(0, int(node['frames']) + 1, max(1, int(node['frames']) // 60)):
                p, r, s = pos, rot, scale
                for which, curve in node['tracks']:
                    if which == 0:
                        p = sample(curve, f)
                    elif which == 1:
                        r = sample(curve, f)[0]
                    elif which == 2:
                        s = sample(curve, f)
                own.append(local(p, r, s))
        self.reach.append((box, own))
        return len(self.nodes) - 1, (z, zs)

    def camera(self, props):
        out = {}
        for name, kind, at in props:
            if at is None or name in TRACKS and name != 'orthographicWidth':
                continue
            if kind == 24:
                out[name] = self.signals(at)
            elif kind == 32:
                v = self.value(32, at)
                out[name] = floats((min(v[0], v[3]), min(-v[1], -v[4]), max(v[0], v[3]), max(-v[1], -v[4])))
            elif kind == 26:
                out[name] = self.outline(at)
            elif self.value(kind, at) is not None and kind != 23:
                v = self.value(kind, at)
                out[name] = list(v) if isinstance(v, tuple) else v
        return out

    def outline(self, o):
        """The closed outline of a collision mesh record."""
        n = self.u32(o)
        flat = struct.unpack_from('<%df' % (n * 2), self.b, self.ptr(o + 4)) if n else ()
        after = {}
        for g in range(self.u32(o + 8)):
            q = self.ptr(o + 12) + g * 32
            if self.u32(q):
                v = struct.unpack_from('<%dh' % (self.u32(q) * 2), self.b, self.ptr(q + 4))
                after.update(zip(v[::2], v[1::2]))
        out, at = [], next(iter(after), None)
        while at in after:
            out += (flat[at * 2], -flat[at * 2 + 1])
            at = after.pop(at)
        return points(out)

    def convert(self, block):
        root = self.ptr(8)
        scene, bounds = self.ptr(root + 8), self.ptr(root + 16)
        if scene is None or bounds is None:
            return None
        x, y, w, h = struct.unpack_from('<4f', self.b, bounds)
        cols, rows, size = struct.unpack_from('<2If', self.b, bounds + 24)
        cells = self.ptr(bounds + 36)
        tiles = []
        for i in range(cols * rows if cells is not None else 0):
            at = self.ptr(cells + i * 4)
            if at is not None:
                tiles.append(self.mesh(at))
        self.walk(scene, '', -1, (0.0, 1.0))
        for m, place in enumerate(self.placements):
            at = next(k for k, v in self.material_at.items() if v == m)
            self.materials[m][5] = at in self.live or (place is not None and place in self.live)
        soft = {n['soft'] for n in self.nodes if 'soft' in n}
        index_of = {v: k for k, v in self.mesh_at.items()}
        self.boxes = [self.box(m) for m in self.meshes]
        self.built = [None if index_of[i] in soft else self.build(m) for i, m in enumerate(self.meshes)]
        soft_built = {}
        for o in soft:
            links = self.ptr(o + 24)
            n = struct.unpack_from('<H', self.b, o + 14)[0]
            outline = struct.unpack_from('<%dh' % n, self.b, links) if links is not None else (-1,) * n
            shape = self.ptr(o + 20)
            corners = self.u32(shape) if shape is not None else 0
            flat = list(struct.unpack_from('<%df' % (corners * 2), self.b, self.ptr(shape + 4))) if corners else []
            flat[1::2] = [-v for v in flat[1::2]]
            soft_built[o] = [self.build(self.meshes[self.mesh_at[o]], outline), points(flat)]
        bundles = [self.finish_bundle(b) for b in self.bundles]
        # How far each object can move, for culling.
        used = []
        for i, node in enumerate(self.nodes):
            box = list(EMPTY)
            if 'mesh' in node:
                box = self.boxes[node['mesh']]
                node['mesh'] = self.built[node['mesh']]
            elif 'soft' in node:
                box = self.boxes[self.mesh_at[node['soft']]]
                node['soft'] = soft_built[node['soft']]
            elif 'bundles' in node:
                for b, _clip in node['bundles']:
                    q = struct.unpack('<4f', bundles[b]['box'].data)
                    box = [min(box[0], q[0]), min(box[1], q[1]), max(box[2], q[2]), max(box[3], q[3])]
            elif self.reach[i][0]:
                box = self.reach[i][0]
            if 'meshes' in node:
                node['meshes'] = [self.built[m] for m in node['meshes']]
            if box[0] == math.inf:
                continue
            at = i
            while at >= 0:
                into = list(EMPTY)
                for m in self.reach[at][1]:
                    grow(box, m, into)
                box, at = into, self.nodes[at]['parent']
            node['reach'] = floats((box[0], box[1], box[2] - box[0], box[3] - box[1]))
        # Drop logic nodes that neither draw, carry something drawn, nor steer the camera.
        keep = set()
        for i, node in enumerate(self.nodes):
            if 'reach' in node or node['type'] in CAMERA or 'meshes' in node:
                while i >= 0 and i not in keep:
                    keep.add(i)
                    i = self.nodes[i]['parent']
        place = {old: new for new, old in enumerate(sorted(keep))}
        place[-1] = -1
        nodes = [self.nodes[i] for i in sorted(keep)]
        for node in nodes:
            node['parent'] = place[node['parent']]
        tile_boxes = [self.boxes[t] for t in tiles]
        return {'bounds': floats((x, -y - h, w, h)),
                'clear': Rgba(next((c for c, v in CLEAR.items() if block in v), (255, 255, 255)) + (255,)),
                'textures': self.textures, 'materials': [m[:4] + m[5:] for m in self.materials],
                'surfaces': self.surfaces, 'bundles': bundles, 'nodes': nodes,
                'tiles': [self.built[t] for t in tiles],
                'tile_boxes': [floats((b[0], b[1], b[2] - b[0], b[3] - b[1])) for b in tile_boxes],
                'tracks': self.resolve(self.global_tracks)}


def tim2(b, at):
    """(width, height, RGBA bytes) of a 4-bit picture with 16 RGBA colours."""
    colours, size, header = struct.unpack_from('<IIH', b, at + 20)
    w, h = struct.unpack_from('<2H', b, at + 36)
    pixels, pal = at + 16 + header, at + 16 + header + size
    lut = [b[pal + i * 4:pal + i * 4 + 4] for i in range(colours // 4)]
    return w, h, b''.join(lut[v & 15] + lut[v >> 4] for v in b[pixels:pixels + w * h // 2])


def character(b):
    """One petton.blv: the face as a bundle, and its named images."""
    s = Scene(b)
    root = s.ptr(8)
    index = s.bundle(root)
    names, at = {}, s.ptr(root + 28)
    for i in range(s.u32(root + 24)):
        place = s.ptr(at + i * 4)
        names[s.text(s.ptr(place))] = s.texture(s.ptr(place + 32))
    for m in s.materials:
        m[5] = True
    s.boxes = [s.box(m) for m in s.meshes]
    s.built = [s.build(m) for m in s.meshes]
    return {'textures': s.textures, 'materials': [m[:4] + m[5:] for m in s.materials], 'surfaces': s.surfaces,
            'bundles': [s.finish_bundle(s.bundles[index])], 'images': names}


def convert(b, block):
    """Writes the files of one decompressed block and says what it was."""
    if b[:8] == b'\xff\xff\xff\xff\0\0\0\0':
        out = Scene(b).convert(block)
        if out is None:
            return 'other'
        save(os.path.join(OUT, '%09d.lvl' % block), out)
        return 'level'
    names = garc_names(b)
    ends = sorted(names) + [len(b)]
    for at, name in names.items():
        part = b[at:ends[ends.index(at) + 1]]
        if 'yel_locoroco.sgd' in names.values() and name == 'petton.blv':
            name = 'yellow.blv'
        if name[:-4] in ('yellow', 'red', 'pink', 'green', 'blue', 'black') and name.endswith('.blv'):
            save(os.path.join(OUT, 'characters', name[:-4] + '.chr'), character(part))
        elif name.startswith('coin_') and name.endswith('.tip'):
            png(os.path.join(OUT, 'art', name[:-4] + '.png'), *timp(b, at))
        elif name == 'kaminari.tm2':
            png(os.path.join(OUT, 'art', 'lightning.png'), *tim2(b, at))
    return 'archive'


def work(job):
    iso, at, size, block = job
    with open(iso, 'rb') as f:
        f.seek(at)
        return block, convert(gprs(f.read(size)), block)


def main():
    iso = os.path.abspath(sys.argv[1])
    only = {int(a) for a in sys.argv[2:]}
    for folder in ('textures', 'characters', 'art'):
        os.makedirs(os.path.join(OUT, folder), exist_ok=True)
    open(os.path.join(os.path.dirname(OUT), '.gdignore'), 'a').close()
    with open(iso, 'rb') as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m:
        at, size = iso_find(m, 'PSP_GAME/USRDIR/data/DATA.BIN')
        starts = [o for o in range(at, at + size, SECTOR) if m[o:o + 4] == b'GPRS']
    ends = starts[1:] + [at + size]
    jobs = [(iso, s, e - s, s - at) for s, e in zip(starts, ends) if not only or s - at in only]
    levels = 0
    with multiprocessing.Pool(max(1, (os.cpu_count() or 2) - 2)) as pool:
        for n, (_block, kind) in enumerate(pool.imap_unordered(work, jobs), 1):
            levels += kind == 'level'
            print('\r%d/%d archives' % (n, len(jobs)), end='', flush=True)
    total = sum(os.path.getsize(os.path.join(d, f)) for d, _, files in os.walk(OUT) for f in files)
    print('\n%d levels, %.0f MB in %s' % (levels, total / 1e6, OUT))


if __name__ == '__main__':
    main()
