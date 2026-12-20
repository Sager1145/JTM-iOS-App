"""Complete the bundled TRPK v2.2 Sanyo and Kaohsiung sections from compact rail data.

The upstream station table predates M000001. Append an ordinal without moving
any existing railpack/level ordinals. Retire this step when the source includes
the station and both platform chains.
"""
import ctypes
import json
import math
from pathlib import Path
from struct import iter_unpack, pack, unpack_from
import sys

LINE = "jp-西日本旅客鉄道-山陽線"
CODE = "M000001"
LZFSE = 0x801


def require(condition, what):
    if not condition:
        raise ValueError("Trip pack infill: " + what)


def codec(operation, data, capacity):
    library = ctypes.CDLL("/usr/lib/libcompression.dylib")
    function = getattr(library, "compression_" + operation + "_buffer")
    function.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p,
                         ctypes.c_size_t, ctypes.c_void_p, ctypes.c_int]
    function.restype = ctypes.c_size_t
    out = ctypes.create_string_buffer(capacity)
    size = function(out, capacity, data, len(data), None, LZFSE)
    require(size > 0, operation)
    return out.raw[:size]


def padded(data):
    return data + bytes(-len(data) % 4)


def complete(path, source):
    data = path.read_bytes()
    magic, version, compressed, size = unpack_from("<4sIII", data)
    require((magic, version) == (b"TRPK", 2) and compressed in (0, 1), "unexpected format")
    raw = codec("decode", data[16:], size) if compressed else data[16:]
    require(len(raw) == size, "truncated payload")
    header = list(unpack_from("<18I", raw))
    sections, vertices, station = header[:3]
    extension = size - header[17]
    cursor = extension

    def take(length):
        nonlocal cursor
        cursor += length
        require(cursor <= size, "truncated table")
        return raw[cursor-length:cursor]

    counts = list(unpack_from("<10I", take(40)))
    tables = [take(n * stride) for n, stride in zip(counts, (12, 16, 12, 12, 12, 8, 36, 12, 8))]
    pool = bytearray(take(counts[9]))
    cursor = (cursor + 3) & ~3

    def entries(table):
        return {bytes(pool[o:o+n]).decode(): value for o, n, value in iter_unpack("<IIi", table)}

    def string_table(mapping):
        result = bytearray()
        for key, value in sorted(mapping.items()):
            text = key.encode()
            result.extend(pack("<IIi", len(pool), len(text), value))
            pool.extend(text)
        return result

    stations = entries(tables[2])
    tag, count, pieces = unpack_from("<4sII", take(12))
    require(tag == b"ICH1", "missing interval chains")
    chain_entries = take(count * 12)
    index = entries(chain_entries)
    chunks = take(pieces * 16)
    if source.stem == "tw-2025":
        # The upstream KLRT section ends at C37 but assigns the entire
        # circuit length to it. A single (station, slot, line) platform
        # cannot encode both occurrences of C1. Give the surveyed closing
        # interval a separate slot without moving any existing ordinal.
        route = next(r for r in json.loads(source.read_bytes())["lines"] if r["id"] == "tw-klrt-c")
        ids = [s[0] for s in route["stations"]]
        segments = route["segments"]
        require(route["isLoop"] and len(segments) == len(ids), "KLRT source is not a circuit")

        def interval(a, b):
            return route["id"] + "@" + ":".join(sorted((a, b)))

        key = interval(ids[0], ids[-1])
        offset = index[key] * 16
        slot, line, start, end = unpack_from("<4i", chunks, offset)
        first, n, total = unpack_from("<IIi", raw, 72 + 28*slot)
        if start != 0 or end <= total // 2:
            return  # The input already has a short closing edge.
        require((slot, sections, first+n) == (62, 63, vertices) and end < total
                and ids[0] < ids[-1], "changed KLRT pack layout")
        points = []
        meta = bytearray()
        for i, (_, _, coords) in enumerate(segments):
            if i == len(ids)-1:
                lo, hi = 0, total-end
            else:
                a, b = ids[i:i+2]
                sec, ln, lo, hi = unpack_from("<4i", chunks, 16*index[interval(a, b)])
                if b < a:
                    lo, hi = hi, lo
                require((sec, ln, lo) == (slot, line, points[-1][2] if points else 0),
                        "KLRT intervals out of order")
            xy = [(round((lon+180)/360 * 2**31),
                   round((1-math.asinh(math.tan(math.radians(lat)))/math.pi) * 2**30))
                  for lon, lat in coords]
            require(coords[0] == segments[i-1][2][-1] and hi > lo, "broken KLRT geometry")
            distances = [0]
            for a, b in zip(xy, xy[1:]):
                distances.append(distances[-1] + math.dist(a, b))
            require(distances[-1] > 0, "empty KLRT segment")
            points.extend((x, y, lo+round((hi-lo)*d/distances[-1]))
                          for (x, y), d in zip(xy, distances) if d > 0 or lo == 0)
            if i >= len(ids)-2:
                begin = 0 if i == len(ids)-2 else split
                xs, ys, _ = zip(*points[begin:])
                meta.extend(pack("<IIi4f", first+begin, len(xs), hi, min(xs)/8, min(ys)/8,
                                 max(xs)/8, max(ys)/8))
                split = len(points)

        # 64 slots still fit the existing two-word level bitmaps. The new
        # section draws its own surveyed vertices at every level.
        vertex_base = 72 + 28*sections
        tag_base = vertex_base + 12*vertices
        base = raw[72:72+28*slot] + meta + raw[vertex_base:vertex_base+12*first]
        base += b"".join(pack("<iii", *point) for point in points)
        base += padded(raw[tag_base:tag_base+first] + bytes(len(points)))
        base += raw[tag_base+((vertices+3) & ~3):extension]
        header[:2] = [sections+1, first+len(points)]
        # Reuse the string already indexed by the closing chain.
        intervals = list(iter_unpack("<IIi", tables[0]))
        pos = list(index).index(key)
        off, length, _ = unpack_from("<IIi", chain_entries, 12*pos)
        intervals = [row for row in intervals if pool[row[0]:row[0]+row[1]] != key.encode()]
        intervals.append((off, length, sections))
        intervals.sort(key=lambda row: pool[row[0]:row[0]+row[1]])
        tables[0] = b"".join(pack("<IIi", *row) for row in intervals)
        counts[0] = len(intervals)
        platforms = list(iter_unpack("<4i", tables[1]))
        platforms.extend([(stations[ids[0]], sections, line, total-end), (stations[ids[-1]], sections, line, 0)])
        tables[1] = b"".join(pack("<4i", *row) for row in sorted(platforms))
        counts[1] = len(platforms)
        chunks = chunks[:offset] + pack("<4i", sections, line, total-end, 0) + chunks[offset+16:]
        ext = pack("<10I", *counts) + b"".join(tables) + padded(pool)
        ext += pack("<4sII", tag, count, pieces) + chain_entries + chunks + raw[cursor:]
        header[17] = len(ext)
        result = pack("<18I", *header) + base + ext
        path.write_bytes(pack("<4sIII", magic, version, 1, len(result)) + codec("encode", result, len(result)))
        return

    # The native source graph supplies this interval. Reject stale packs
    # before the Sanyo early return, including packs already processed here.
    require("jp-東日本旅客鉄道-常磐線@001571:001582" in index,
            "missing Joban interval J-Village to Hirono; rebuild japan.trippack from trip-japan")
    # These ranges come from the native graph and must survive the copy.
    for key in ("jp-ハピラインふくい-ハピラインふくい線@002979:M000002",
                "jp-ハピラインふくい-ハピラインふくい線@002918:M000002",
                "jp-北海道旅客鉄道-石北線@000049:000088",
                "jp-東武鉄道-伊勢崎線-2@003479:003526"):
        require(key in index, f"missing {key}, rebuild the Japan pack pair")
    require("M000002" in stations, "missing Shikibu station")
    line = entries(tables[3])[LINE]
    east, west = LINE + "@006509:" + CODE, LINE + "@006573:" + CODE
    if CODE in stations:
        require(east in index and west in index, "incomplete upstream station")
        return

    # Physical identity is the reviewed Sanyo chain, never a spatial search.
    # Project the source station onto its surveyed section only to locate its pin.
    platforms = set(iter_unpack("<4i", tables[1]))
    require((stations["006509"], 8291, line, 19432) in platforms and
            (stations["006573"], 8301, line, 12827) in platforms and counts[5] == station,
            "changed platform identities")
    vertex_base = 72 + sections * 28

    def points(slot, length):
        start, n, cm = unpack_from("<IIi", raw, 72 + slot * 28)
        require(cm == length and n >= 2 and start + n <= vertices, "changed surveyed section")
        return [unpack_from("<iii", raw, vertex_base + 12*i) for i in range(start, start+n)]

    middle = points(8310, 420617)
    require(points(8291, 38864)[-1][:2] == middle[0][:2] and
            points(8301, 25654)[0][:2] == middle[-1][:2], "discontinuous section endpoints")
    stops = next(row["stations"] for row in json.loads(source.read_bytes())["lines"] if row["id"] == LINE)
    pos = next(i for i, stop in enumerate(stops) if stop[0] == CODE)
    require([s[0] for s in stops[pos-1:pos+2]] == ["006509", CODE, "006573"], "changed source order")
    _, name, lon, lat = stops[pos][:4]
    x = (lon+180) / 360 * 2**31
    y = (1-math.asinh(math.tan(math.radians(lat))) / math.pi) * 2**30

    def pin(a, b):
        dx, dy, dc = [q-p for p, q in zip(a, b)]
        t = min(1, max(0, ((x-a[0])*dx + (y-a[1])*dy) / max(1, dx*dx + dy*dy)))
        px, py = a[0] + t*dx, a[1] + t*dy
        return math.hypot(px-x, py-y), round(px), round(py), round(a[2] + t*dc)

    distance, qx, qy, cm = min(pin(a, b) for a, b in zip(middle, middle[1:]))
    require(distance < 1000 and 0 < cm < 420617, "source pin outside reviewed section")
    # Append an empty display-record range, a fallback and a surveyed platform.
    offsets_end = (vertex_base + 13*vertices + 3) & ~3
    offsets_end += (station+1)*4
    base = raw[72:offsets_end] + pack("<I", header[3]) + raw[offsets_end:extension]
    header[2] += 1
    tables[1] += pack("<4i", station, 8310, line, cm)
    tables[5] += pack("<ii", qx, qy)
    for i in (1, 2, 5):
        counts[i] += 1
    stations[CODE] = station
    tables[2] = string_table(stations)
    offsets = list(index.values()) + [pieces]
    chains = {key: chunks[16*start:16*end] for key, start, end in zip(index, offsets, offsets[1:])}
    chains[east] = pack("<8i", 8291, line, 19432, 38864, 8310, line, 0, cm)
    chains[west] = pack("<8i", 8301, line, 12827, 0, 8310, line, 420617, cm)
    chunks = bytearray()
    for key in sorted(chains):
        index[key] = len(chunks)//16
        chunks.extend(chains[key])
    # Old pool offsets remain valid for the unchanged v2 tables.
    chain_table = string_table(index)
    counts[9] = len(pool)
    ext = pack("<10I", *counts) + b"".join(tables) + padded(pool)
    ext += pack("<4sII", tag, len(index), len(chunks)//16) + chain_table + chunks

    old = list(unpack_from("<16I", take(64)))
    require(old[:2] == [0x3154444F, 1], "missing station names")
    prefix = take(sum(n*s for n, s in zip(old[2:10], (64, 12, 8, 4, 12, 40, 20, 52))))
    labels = take(12*old[10]) + pack("<iii", station, old[11], 1)
    names = take(8*old[11]) + pack("<II", old[12], len(name.encode()))
    strings = take(old[12]) + name.encode()
    require((cursor+3) & ~3 == size, "unknown trailing tables")
    old[10:13] = [old[10]+1, old[11]+1, len(strings)]
    ext += pack("<16I", *old) + prefix + labels + names + padded(strings)
    header[17] = len(ext)
    result = pack("<18I", *header) + base + ext
    output = codec("encode", result, len(result))
    path.write_bytes(pack("<4sIII", magic, version, 1, len(result)) + output)


if __name__ == "__main__":
    complete(Path(sys.argv[1]), Path(sys.argv[2]))
