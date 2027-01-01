#!/usr/bin/env python3
"""Builds world.bin (borders) and zones.bin (time zones) in ThresholdKit/Sources/ThresholdKit/Resources.

Sources and licences: docs/data.md. Python's standard library only, but it takes about 6 GB of memory and several minutes.
Usage: Tools/build-geo.py [folder for the downloads, default ~/.cache/threshold-geo]

world.bin holds arcs, not polygons: a border shared by two countries is stored once, with the country on its left and the one on
its right. So two neighbours can never gap or overlap, whatever the simplification. Every point carries the coarsest level of
detail that needs it: 0, 1, 2 for the map, 3 for the lookup only.
"""
import io, math, sqlite3, struct, sys, time, urllib.request, zipfile
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "ThresholdKit/Sources/ThresholdKit/Resources"
CACHE = Path(sys.argv[1] if len(sys.argv) > 1 else "~/.cache/threshold-geo").expanduser()
NE = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/10m_cultural/"
SOURCES = {
    "cgaz.gpkg": "https://github.com/wmgeolab/geoBoundaries/raw/main/releaseData/CGAZ/geoBoundariesCGAZ_ADM0.gpkg",
    "lsib.zip": "https://data.geodata.state.gov/LSIB.zip",
    "subunits.shp": NE + "ne_10m_admin_0_map_subunits.shp",
    "subunits.dbf": NE + "ne_10m_admin_0_map_subunits.dbf",
    "places.dbf": NE + "ne_10m_populated_places.dbf",
    "zone.tab": "https://data.iana.org/time-zones/tzdb/zone.tab",
    "backward": "https://data.iana.org/time-zones/tzdb/backward",
}
UNIT = 100_000          # steps per degree: 1.1 m
METRES = 111_195 / UNIT  # metres per step along a meridian
MAP_LEVELS = (12_000, 3_000, 700)  # metres on the Mercator map: whole world, continent, country
LAND, COAST_NEAR, COAST_FAR = 25, 90, 700  # metres: land borders, coasts within some 60 km of another country, other coasts

# Areas the composite keeps apart because they are disputed: the country whose officers are there, as far as one can say.
DISPUTED = {
    "Abyei": "SD", "Aksai Chin": "CN", "CH-IN": "CN", "Demchok": "CN", "Dragonja": "HR", "Dramana-Shakatoe": "CN",
    "Falkland Islands (UK)": "FK", "Gaza Strip": "PS", "West Bank": "PS", "Kalapani": "IN", "Isla Brasilera": "BR",
    "Siachen-Saltoro": "IN", "Koualou": "BJ", "Liancourt Rocks": "KR", "No Man's Land": "IL", "Paracel Is": "CN",
    "Sanafir & Tiran Is.": "SA", "Senkakus": "JP", "Spratly Is": "VN",
}
# Countries whose polygons hold territories with a code of their own: Natural Earth's name for the whole family.
FAMILIES = {"GBR": "GB1", "FRA": "FR1", "NLD": "NL1", "USA": "US1", "AUS": "AU1", "NZL": "NZ1", "NOR": "NOR", "FIN": "FI1", "DNK": "DN1", "CHN": "CH1"}
# Natural Earth units with no ISO code, or with the code of their sovereign although ISO gives them one.
UNITS = {
    "ESB": "CY", "WSB": "CY", "CYN": "CY", "CNM": "CY", "SOL": "SO", "KAB": "KZ", "KNX": "KR", "KNZ": "KP", "SYU": "SY", "USG": "CU",
    "KAS": "IN", "SPI": "AR", "RUC": "UA", "BRT": "EG", "SEM": "ES", "PFA": "CN", "BJN": "CO", "SER": "CO", "PGA": None, "SCR": None,
    "SHT": "SH", "SHS": "SH", "BAC": "SH", "IOD": "IO", "NJM": "SJ", "SGX": "GS", "SGG": "GS",
    "JQI": "UM", "DQI": "UM", "FQI": "UM", "HQI": "UM", "WQI": "UM", "MQI": "UM", "BQI": "UM", "LQI": "UM", "KQI": "UM",
}
# Zones the populated places name in an old or wrong way.
OLD_ZONES = {"Asia/Harbin": "Asia/Shanghai", "Asia/Chongqing": "Asia/Shanghai", "Asia/Kashgar": "Asia/Urumqi"}
started = time.time()


def log(*text):
    print(f"{time.time() - started:6.0f} s", *text, flush=True)


# MARK: Reading

def fetch():
    CACHE.mkdir(parents=True, exist_ok=True)
    for name, url in SOURCES.items():
        if not (CACHE / name).exists():
            log("download", name)
            part = CACHE / (name + ".part")
            with urllib.request.urlopen(url) as r, open(part, "wb") as f:
                while block := r.read(1 << 20):
                    f.write(block)
            part.rename(CACHE / name)


def dbf(data):
    count, head, size = struct.unpack_from("<IHH", data, 4)
    fields, at = [], 32
    while data[at] != 13:
        fields.append((data[at:at + 11].split(b"\0")[0].decode(), data[at + 16]))
        at += 32
    for i in range(count):
        at, row = head + i * size + 1, {}
        for name, width in fields:
            row[name] = data[at:at + width].decode("utf8", "replace").strip(" \0")
            at += width
        yield row


def shp(data):
    """The parts of each record, as lists of (x, y) in degrees."""
    at = 100
    while at < len(data):
        size = struct.unpack_from(">I", data, at + 4)[0] * 2
        parts = []
        if struct.unpack_from("<I", data, at + 8)[0] in (3, 5):
            n, m = struct.unpack_from("<II", data, at + 44)
            starts = [*struct.unpack_from(f"<{n}I", data, at + 52), m]
            xy = struct.unpack_from(f"<{2 * m}d", data, at + 52 + 4 * n)
            parts = [list(zip(xy[2 * a:2 * b:2], xy[2 * a + 1:2 * b:2])) for a, b in zip(starts, starts[1:])]
        yield parts
        at += 8 + size


def pack(x, y):
    return (min(max(round(x * UNIT), -180 * UNIT), 180 * UNIT) + 180 * UNIT) << 26 | round(y * UNIT) + 90 * UNIT


def unpack(p):
    return (p >> 26) - 180 * UNIT, (p & 0x3FFFFFF) - 90 * UNIT


def clean(points):
    """A ring as packed points, closed only in spirit, without repeats or spikes (A, B, A)."""
    ring = []
    for x, y in points:
        p = pack(x, y)
        if ring and ring[-1] == p:
            continue
        if len(ring) > 1 and ring[-2] == p:
            ring.pop()
            continue
        ring.append(p)
    a, b = 0, len(ring) - 1
    while a < b:
        if ring[a] == ring[b]: b -= 1
        elif ring[a + 1] == ring[b]: a += 1
        elif ring[b - 1] == ring[a]: b -= 1
        else: break
    return ring[a:b + 1]


def wkb(blob):
    """The polygons of a GeoPackage geometry, each a list of rings."""
    at = 8 + [0, 32, 48, 48, 64][blob[3] >> 1 & 7]
    kind, = struct.unpack_from("<I", blob, at + 1)
    at, count = at + 5, 1
    if kind % 1000 == 6:
        count, = struct.unpack_from("<I", blob, at)
        at += 4
    for _ in range(count):
        if kind % 1000 == 6:
            at += 5
        rings, = struct.unpack_from("<I", blob, at)
        at, polygon = at + 4, []
        for _ in range(rings):
            n, = struct.unpack_from("<I", blob, at)
            xy = struct.unpack_from(f"<{2 * n}d", blob, at + 4)
            at += 4 + 16 * n
            ring = clean(zip(xy[::2], xy[1::2]))
            if len(ring) > 2:
                polygon.append(ring)
        if polygon:
            yield polygon


# MARK: Plane geometry

def area(ring):
    total, (px, py) = 0, unpack(ring[-1])
    for p in ring:
        x, y = unpack(p)
        total += px * y - x * py
        px, py = x, y
    return total / 2


def crossings(rings, y):
    y += 0.5  # never on a point
    out = []
    for ring in rings:
        px, py = unpack(ring[-1])
        for p in ring:
            x, q = unpack(p)
            if (py > y) != (q > y):
                out.append(px + (y - py) * (x - px) / (q - py))
            px, py = x, q
    return sorted(out)


def inside(rings, x, y):
    return sum(c > x for c in crossings(rings, y)) % 2 == 1


def interior(rings):
    """A point well inside: the middle of the widest span at mid height."""
    ys = [unpack(p)[1] for p in rings[0]]
    y = (min(ys) + max(ys)) // 2
    c = crossings(rings, y)
    if len(c) < 2:
        return unpack(rings[0][0])
    a, b = max(zip(c[::2], c[1::2]), key=lambda s: s[1] - s[0])
    return round((a + b) / 2), y


def squared(ax, ay, bx, by):
    k = math.cos(math.radians((ay + by) / 2 / UNIT))
    dx = (ax - bx + 180 * UNIT) % (360 * UNIT) - 180 * UNIT
    return (dx * k) ** 2 + (ay - by) ** 2


# MARK: Countries

class Unit:
    """A Natural Earth unit: it only tells which territory an island is."""
    def __init__(self, row, parts):
        self.family = row["SOV_A3"]
        code = row["ISO_A2_EH"]
        self.code = UNITS[row["SU_A3"]] if row["SU_A3"] in UNITS else code if len(code) == 2 else None
        if self.code is None and row["SU_A3"] not in UNITS:
            sys.exit(f"no code for {row['SUBUNIT']}")
        self.name = row["SUBUNIT"]
        self.rings = [r for r in map(clean, parts) if len(r) > 2]


def read_countries(units):
    """[(code, rings)] with every area under its ISO code."""
    alpha2 = {}
    for row in dbf((CACHE / "subunits.dbf").read_bytes()):
        for key in ("ADM0_A3", "SU_A3"):
            if len(row["ISO_A2_EH"]) == 2 and row["SU_A3"] not in UNITS:
                alpha2.setdefault(row[key], row["ISO_A2_EH"])
    alpha2 |= {"XKX": "XK", "ESH": "EH", "SSD": "SS", "PSE": "PS", "NOR": "NO", "FRA": "FR", "GBR": "GB", "AUS": "AU", "NLD": "NL", "USA": "US", "FIN": "FI", "DNK": "DK"}
    polygons = []
    for group, name, blob in sqlite3.connect(CACHE / "cgaz.gpkg").execute("select shapeGroup, shapeName, geom from globalADM0"):
        main = DISPUTED[name] if group.isdigit() else alpha2[group]
        found = list(wkb(blob))
        family = [u for u in units if u.family == FAMILIES.get(group) and u.code]
        largest = max(range(len(found)), key=lambda i: abs(area(found[i][0])))
        seen = defaultdict(int)
        for i, rings in enumerate(found):
            code = main
            if family and i != largest:
                x, y = interior(rings)
                unit = next((u for u in family if inside(u.rings, x, y)), None)
                if not unit:
                    unit = min(family, key=lambda u: min(squared(x, y, *unpack(p)) for r in u.rings for p in r[::3]))
                code = unit.code
            seen[code] += 1
            polygons.append((code, rings))
        if len(seen) > 1 or group.isdigit():
            log(name, dict(seen), "near", [round(v / UNIT, 2) for v in interior(found[largest])])
    return polygons


def special_regions():
    """The land borders of Hong Kong and Macau: the composite draws them as China."""
    outer = zipfile.ZipFile(CACHE / "lsib.zip")
    inner = zipfile.ZipFile(io.BytesIO(outer.read(next(n for n in outer.namelist() if n.endswith(".zip")))))
    read = lambda end: inner.read(next(n for n in inner.namelist() if n.endswith(end)))
    lines = defaultdict(list)
    for row, parts in zip(dbf(read(".dbf")), shp(read(".shp"))):
        if {row["CC1"], row["CC2"]} in ({"CN", "HK"}, {"CN", "MO"}):
            lines[(row["CC1"] + row["CC2"]).replace("CN", "")] += [[pack(x, y) for x, y in p] for p in parts]
    return lines


def cut(polygons, code, zone, inner_point):
    """Gives `code` the part of the Chinese mainland inside `zone`, a closed line that also runs through the sea."""
    at = max((i for i, (owner, _) in enumerate(polygons) if owner == "CN"), key=lambda i: len(polygons[i][1][0]))
    ring = polygons[at][1][0]
    zone = zone[:-1]
    xs, ys = zip(*map(unpack, zone))
    # Only the edges of the ring at the zone's latitudes can matter.
    pairs = [(unpack(p), unpack(q)) for p, q in zip(ring, ring[1:] + ring[:1])]
    pairs = [e for e in pairs if max(e[0][1], e[1][1]) >= min(ys) and min(e[0][1], e[1][1]) <= max(ys) + 1]
    dry = [sum((q > y + 0.5) != (v > y + 0.5) and p + (y + 0.5 - q) * (u - p) / (v - q) > x for (p, q), (u, v) in pairs) % 2 == 1 for x, y in zip(xs, ys)]
    # The border on land is what is left of the zone without its longest run at sea.
    n, runs, i = len(zone), [], 0
    first = dry.index(True)
    zone, dry = zone[first:] + zone[:first], dry[first:] + dry[:first]
    while i < n:
        j = i
        while j < n and dry[j] == dry[i]:
            j += 1
        runs.append((j - i, i, j, dry[i]))
        i = j
    _, start, end, _ = max(r for r in runs if not r[3])
    line = zone[end:] + zone[:start]
    a, b = (min(range(len(ring)), key=lambda k: squared(*unpack(e), *unpack(ring[k]))) for e in (line[0], line[-1]))
    log(code, "border:", len(line), "points,", [r[0] for r in runs], "ends", [round(math.sqrt(squared(*unpack(e), *unpack(ring[k]))) * METRES) for e, k in ((line[0], a), (line[-1], b))], "m from the coast")
    turned = ring[a:] + ring[:a]
    b = (b - a) % len(ring)
    line = [p for p in line if p not in (ring[a], turned[b])]
    one, two = turned[:b + 1] + line[::-1], turned[b:] + turned[:1] + line
    x, y = (round(v * UNIT) for v in inner_point)
    if inside([one], x, y):
        one, two = two, one
    if not inside([two], x, y):
        sys.exit(f"{code}: the cut missed {inner_point}")
    polygons[at] = ("CN", [one] + polygons[at][1][1:])
    polygons.append((code, [two]))


def join(parts):
    line = parts.pop(0)
    while parts:
        for i, p in enumerate(parts):
            if p[0] == line[-1]: line = line + p[1:]
            elif p[-1] == line[-1]: line = line + p[-2::-1]
            elif p[-1] == line[0]: line = p[:-1] + line
            elif p[0] == line[0]: line = p[:0:-1] + line
            else: continue
            parts.pop(i)
            break
        else:
            sys.exit("a border in pieces")
    return line


def add_islands(polygons, units):
    """Islands that only Natural Earth draws, more than some 4 km from every other coast."""
    cell = lambda p: tuple(v // 4_000 for v in unpack(p))
    known = {cell(p) for _, rings in polygons for r in rings for p in r}
    added = defaultdict(int)
    boxes = []
    for _, rings in polygons:
        xs, ys = zip(*map(unpack, rings[0]))
        boxes.append(((min(xs), min(ys), max(xs), max(ys)), rings))
    for unit in units:
        for ring in unit.rings if unit.code else []:
            if all((cx + i, cy + j) not in known for cx, cy in map(cell, ring) for i in (-1, 0, 1) for j in (-1, 0, 1)) and unpack(ring[0])[1] > -60 * UNIT:
                x, y = interior([ring])
                if not any(box[0] < x < box[2] and box[1] < y < box[3] and inside(rings, x, y) for box, rings in boxes):
                    polygons.append((unit.code, [ring]))
                    added[unit.code] += 1
    log("islands from Natural Earth", dict(added))


# MARK: Arcs

def make_arcs(polygons, index):
    """Cuts the rings where the neighbour changes. Gives {key: [points, left, right]}."""
    around = {}
    rings = []
    for code, polygon in polygons:
        for k, ring in enumerate(polygon):
            if (area(ring) > 0) != (k == 0):
                ring.reverse()  # the country is always on the left
            rings.append((index[code], ring))
            before, n = ring[-1], len(ring)
            for i, p in enumerate(ring):
                after = ring[i + 1 - n]
                pair = (before, after) if before < after else (after, before)
                if around.setdefault(p, pair) != pair:
                    around[p] = None
                before = p
    log(len(around), "points")
    arcs, clashes = {}, 0
    for country, ring in rings:
        nodes = [i for i, p in enumerate(ring) if around[p] is None]
        if nodes:
            pieces = [ring[a:b + 1] for a, b in zip(nodes, nodes[1:])] + [ring[nodes[-1]:] + ring[:nodes[0] + 1]]
        else:
            low = ring.index(min(ring))
            pieces = [ring[low:] + ring[:low + 1]]
        for points in pieces:
            forward = (points[0], points[1]) <= (points[-1], points[-2])
            if not forward:
                points.reverse()
            arc = arcs.setdefault((points[0], points[1], points[-2], points[-1], len(points)), [points, 0, 0])
            side = 1 if forward else 2
            if arc[side]:
                clashes += 1
                log("two countries on one side near", [v / UNIT for v in unpack(points[0])], len(points))
            arc[side] = country
    log(len(arcs), "arcs,", clashes, "clashes")
    return [a for a in arcs.values() if a[1] != a[2]]


def merge(arcs):
    """Joins arcs that meet two by two with the same countries on their sides, once inner lines are gone."""
    ends = defaultdict(list)
    for i, (points, _, _) in enumerate(arcs):
        ends[points[0]].append(i)
        ends[points[-1]].append(i)
    parent = list(range(len(arcs)))

    def find(i):
        while parent[i] != i:
            i = parent[i]
        return i
    for node, pair in ends.items():
        if len(pair) != 2:
            continue
        a, b = map(find, pair)
        if a == b:
            continue
        A, B = arcs[a], arcs[b]
        if A[0][0] == node:
            A[0].reverse(); A[1], A[2] = A[2], A[1]
        if B[0][-1] == node:
            B[0].reverse(); B[1], B[2] = B[2], B[1]
        if A[0][-1] == node and B[0][0] == node and A[1:] == B[1:]:
            A[0].extend(B[0][1:])
            arcs[b], parent[b] = None, a
    return [a for a in arcs if a]


def near_cells(arcs):
    """Cells of 0.25 degree within some 60 km of a point of another country."""
    owners = defaultdict(set)
    for points, left, right in arcs:
        for p in points[::4]:
            x, y = unpack(p)
            owners[x // 25_000, y // 25_000] |= {left, right} - {0}
    near = set()
    for (cx, cy), here in owners.items():
        reach = min(8, math.ceil(2 / max(0.2, math.cos(math.radians(cy / 4)))))
        if any(owners.get(((cx + 720 + i) % 1440 - 720, cy + j), here) - here for i in range(-reach, reach + 1) for j in (-2, -1, 0, 1, 2)):
            near.add((cx, cy))
    return near


def simplify(points, land, near):
    """Douglas-Peucker once, for all levels: [(point, level)]. A point is never needed by a coarser level than its parent."""
    n = len(points)
    xs, ys = zip(*map(unpack, points))
    if xs[0] == xs[-1] and abs(xs[0]) == 180 * UNIT and set(xs) == {xs[0]} or min(ys) == max(ys) == -90 * UNIT:
        return [(points[0], 0), (points[-1], 0)], True  # the edge of the map, not a border
    close = [0]
    for x, y in zip(xs, ys):
        close.append(close[-1] + ((x // 25_000, y // 25_000) in near))
    need = [0.0] * n
    need[0] = need[-1] = math.inf
    stack = [(0, n - 1, math.inf)]
    while stack:
        a, b, limit = stack.pop()
        if b - a < 2:
            continue
        ax, ay = xs[a], ys[a]
        k = math.cos(math.radians((ay + ys[b]) / 2 / UNIT))
        dx, dy = (xs[b] - ax) * k, ys[b] - ay
        length = dx * dx + dy * dy
        best, at = -1.0, a
        if length:
            for i in range(a + 1, b):
                ux, uy = (xs[i] - ax) * k, ys[i] - ay
                t = (ux * dx + uy * dy) / length
                if t > 0:
                    if t > 1: t = 1
                    ux -= t * dx; uy -= t * dy
                d = ux * ux + uy * uy
                if d > best: best, at = d, i
        else:
            for i in range(a + 1, b):
                d = ((xs[i] - ax) * k) ** 2 + (ys[i] - ay) ** 2
                if d > best: best, at = d, i
        d = min(limit, math.sqrt(best) * METRES)
        if d <= (LAND if land else COAST_NEAR if close[b + 1] > close[a] else COAST_FAR) and (a or b < n - 1 or points[0] != points[-1]):
            continue
        need[at] = d
        stack += [(a, at, d), (at, b, d)]
    out = []
    for i, d in enumerate(need):
        if d:
            stretched = d / max(0.4, math.cos(math.radians(ys[i] / UNIT)))
            out.append((points[i], next((k for k, m in enumerate(MAP_LEVELS) if stretched > m), 3)))
    return out, False


def make_polygons(arcs, count):
    """For each country, its polygons as rings of arcs: i + 1 along the arc, -(i + 1) against it."""
    out, broken = [], 0
    starts = [defaultdict(list) for _ in range(count + 1)]
    for i, (points, left, right) in enumerate(arcs):
        starts[left][points[0]].append(i + 1)
        starts[right][points[-1]].append(-i - 1)
    for country in range(1, count + 1):
        todo, outers, holes = starts[country], [], []
        while todo:
            node = next(iter(todo))
            ring, refs, first = [], [], node
            while True:
                if node not in todo:
                    broken += 1  # an overlap in the source: close the ring here
                    break
                ref = todo[node].pop()
                if not todo[node]:
                    del todo[node]
                points = arcs[abs(ref) - 1][0]
                refs.append(ref)
                ring += points[:-1] if ref > 0 else points[:0:-1]
                node = points[-1] if ref > 0 else points[0]
                if node == first:
                    break
            size = area(ring)
            (outers if size > 0 else holes).append((abs(size), ring, [refs]))
        outers.sort(key=lambda o: o[0])
        for _, ring, refs in holes:
            x, y = unpack(ring[0])
            owner = next((o for o in outers if inside([o[1]], x, y)), outers[-1])
            owner[2].extend(refs)
        out.append([o[2] for o in reversed(outers)])
    log(broken, "open rings")
    return out


# MARK: Writing

def varint(n):
    out = bytearray()
    while n > 127:
        out.append(n & 127 | 128)
        n >>= 7
    out.append(n)
    return out


def zigzag(n):
    return n * 2 if n >= 0 else -n * 2 - 1


def write_world(codes, arcs, seams, polygons):
    out = bytearray(b"THW1") + varint(len(codes)) + "".join(codes).encode()
    out += varint(sum(len(a[0]) for a in arcs)) + varint(len(arcs))
    x = y = 0
    levels = [0] * 4
    for (points, left, right), seam in zip(arcs, seams):
        out += varint(left) + varint(right) + varint(seam) + varint(len(points))
        for p, level in points:
            nx, ny = unpack(p)
            out += varint(zigzag(nx - x) << 2 | level) + varint(zigzag(ny - y))
            x, y = nx, ny
            levels[level] += 1
    for country in polygons:
        out += varint(len(country))
        for rings in country:
            out += varint(len(rings))
            for refs in rings:
                out += varint(len(refs))
                for ref in refs:
                    out += varint(zigzag(ref))
    (OUT / "world.bin").write_bytes(out)
    log("world.bin", len(out), "bytes; points per level", levels)


def write_zones(codes):
    current = {}
    for line in (CACHE / "backward").read_text().splitlines():
        if line.startswith("Link"):
            _, target, old = line.split()[:3]
            current[old] = target
    places, official = defaultdict(list), {}
    for line in (CACHE / "zone.tab").read_text().splitlines():
        if line and line[0] != "#":
            code, at, zone = line.split("\t")[:3]
            cut_at = max(at.rfind("+"), at.rfind("-"))
            degrees = lambda s, d: (-1 if s[0] == "-" else 1) * (int(s[1:1 + d]) + int(s[1 + d:3 + d]) / 60)
            places[code].append((degrees(at[:cut_at], 2), degrees(at[cut_at:], 3), zone))
            official[zone] = code
    places["XK"] = [(42.67, 21.17, "Europe/Belgrade")]  # not in the table: Kosovo has no official ISO code
    skipped = defaultdict(int)
    for row in dbf((CACHE / "places.dbf").read_bytes()):
        zone = OLD_ZONES.get(row["TIMEZONE"], row["TIMEZONE"])
        if zone not in official:
            zone = current.get(zone, zone)
        code = official.get(zone)
        # A town helps only where a country has several zones, and only when its zone is one of them.
        if code and len(places[code]) > 1 and row["ISO_A2"] in (code, "-99"):
            places[code].append((float(row["LATITUDE"]), float(row["LONGITUDE"]), zone))
        elif zone and not code:
            skipped[zone] += 1
    log("zones not in the tz database", dict(skipped))
    log("countries with no zone", [c for c in codes if c not in places])
    zones = sorted({p[2] for v in places.values() for p in v})
    out = bytearray(b"THZ1") + varint(len(zones))
    for zone in zones:
        out += varint(len(zone)) + zone.encode()
    out += varint(len(places))
    for code, list_ in sorted(places.items()):
        out += code.encode() + varint(len(list_))
        for latitude, longitude, zone in list_:
            out += varint(zones.index(zone)) + varint(zigzag(round(latitude * 100))) + varint(zigzag(round(longitude * 100)))
    (OUT / "zones.bin").write_bytes(out)
    log("zones.bin", len(out), "bytes,", sum(map(len, places.values())), "places")


def main():
    fetch()
    units = [Unit(row, parts) for row, parts in zip(dbf((CACHE / "subunits.dbf").read_bytes()), shp((CACHE / "subunits.shp").read_bytes()))]
    polygons = read_countries(units)
    lines = special_regions()
    cut(polygons, "HK", join(lines["HK"]), (114.17, 22.32))
    cut(polygons, "MO", join(lines["MO"]), (113.545, 22.2))
    add_islands(polygons, units)
    codes = sorted({c for c, _ in polygons})
    log(len(codes), "codes", " ".join(codes))
    arcs = merge(make_arcs(polygons, {c: i + 1 for i, c in enumerate(codes)}))
    log(len(arcs), "arcs once merged;", sum(1 for a in arcs if a[1] and a[2]), "between two countries")
    near = near_cells(arcs)
    rings = make_polygons(arcs, len(codes))
    seams = []
    for arc in arcs:
        arc[0], seam = simplify(arc[0], arc[1] and arc[2], near)
        seams.append(int(seam))
    log("simplified;", sum(len(a[0]) for a in arcs if a[1] and a[2]), "points on land borders,", sum(len(a[0]) for a in arcs if not (a[1] and a[2])), "on coasts")
    write_world(codes, arcs, seams, rings)
    write_zones(codes)


main()
