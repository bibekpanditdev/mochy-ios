"""Makes Island/reveal.ttf, the font that lets a system timer uncover a line of lyrics (see Reveal in Island/SungLineWidget.swift).

Every character is 5 em wide. The digits 1 to 9 are a solid block and everything else is empty, so the last character
of "0:00" is a hole and that of "0:01" a cover, in the same place. Run: python Scripts/reveal_font.py
"""
import struct
from pathlib import Path

EM, WIDE = 1000, 5000
BLOCK = struct.pack(">hhhhh", 1, 0, 0, WIDE, EM)  # one outline and its box
BLOCK += struct.pack(">HH", 3, 0) + bytes([1] * 4)              # last point, no instructions, four corners on the line
BLOCK += struct.pack(">4h", 0, 0, WIDE, 0) + struct.pack(">4h", 0, EM, 0, -EM)

empty = [0x20, 0x2D, 0x2E, 0x3A, 0x2013, 0x2014, 0x2212]
full = []
for zero in (0x30, 0x660, 0x6F0, 0x966):  # Latin, Arabic, Persian and Devanagari digits
    empty.append(zero)
    full += range(zero + 1, zero + 10)
glyphs = {**dict.fromkeys(empty, 1), **dict.fromkeys(full, 2)}

codes = sorted(glyphs)


def cmap():
    # Format 12 gives a run of characters consecutive glyphs, so every character gets a run of its own.
    groups = b"".join(struct.pack(">III", c, c, glyphs[c]) for c in codes)
    twelve = struct.pack(">HHIII", 12, 0, 16 + len(groups), 0, len(codes)) + groups
    segments = [(c, c, (glyphs[c] - c) % 65536) for c in codes] + [(0xFFFF, 0xFFFF, 1)]
    n, power = len(segments), 1
    while power * 2 <= n:
        power *= 2
    four = struct.pack(">HHHH", n * 2, power * 2, power.bit_length() - 1, n * 2 - power * 2)
    four += b"".join(struct.pack(">H", s[1]) for s in segments) + b"\0\0" + b"".join(struct.pack(">H", s[0]) for s in segments)
    four += b"".join(struct.pack(">H", s[2]) for s in segments) + b"\0\0" * n
    four = struct.pack(">HHH", 4, 6 + len(four), 0) + four
    head = struct.pack(">HH", 0, 2) + struct.pack(">HHI", 3, 1, 20) + struct.pack(">HHI", 3, 10, 20 + len(four))
    return head + four + twelve


def name():
    words = {1: "MochyReveal", 2: "Regular", 3: "MochyReveal 1.0", 4: "MochyReveal", 5: "Version 1.0", 6: "MochyReveal"}
    rows, text = b"", b""
    for key, word in words.items():
        word = word.encode("utf-16-be")
        rows += struct.pack(">6H", 3, 1, 0x409, key, len(word), len(text))
        text += word
    return struct.pack(">HHH", 0, len(words), 6 + len(rows)) + rows + text


tables = {
    b"OS/2": struct.pack(">HhHHH10h", 4, WIDE, 400, 5, 0, 650, 700, 0, 140, 650, 700, 0, 480, 50, 250) + struct.pack(">h", 0) + bytes(10)
    + struct.pack(">4I", 1, 0, 0, 0) + b"MOCH" + struct.pack(">HHHhhhHH", 0x40, codes[0], codes[-1], EM, 0, 0, EM, 0)
    + struct.pack(">II", 1, 0) + struct.pack(">hhHHH", 500, 700, 0, 0x20, 1),
    b"cmap": cmap(),
    b"glyf": BLOCK,
    b"head": struct.pack(">IIIIHHQQhhhhHHhhh", 0x10000, 0x10000, 0, 0x5F0F3CF5, 0x3, EM, 3850000000, 3850000000, 0, 0, WIDE, EM, 0, 8, 2, 1, 0),
    b"hhea": struct.pack(">IhhhHhhhhhh4hhH", 0x10000, EM, 0, 0, WIDE, 0, 0, WIDE, 1, 0, 0, 0, 0, 0, 0, 0, 3),
    b"hmtx": struct.pack(">HhHhHh", WIDE, 0, WIDE, 0, WIDE, 0),
    b"loca": struct.pack(">4I", 0, 0, 0, len(BLOCK)),
    b"maxp": struct.pack(">I14H", 0x10000, 3, 4, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0),
    b"name": name(),
    b"post": struct.pack(">IIhhIIIII", 0x30000, 0, -100, 50, 0, 0, 0, 0, 0),
}


def total(data):
    data += bytes(-len(data) % 4)
    return sum(struct.unpack(f">{len(data) // 4}I", data)) % 2**32


n = len(tables)
head = struct.pack(">IHHHH", 0x10000, n, 128, 3, n * 16 - 128)
place, body = 12 + 16 * n, b""
for tag, data in sorted(tables.items()):
    head += tag + struct.pack(">III", total(data), place + len(body), len(data))
    body += data + bytes(-len(data) % 4)
font = bytearray(head + body)
at = place + body.index(tables[b"head"]) + 8
font[at:at + 4] = struct.pack(">I", (0xB1B0AFBA - total(bytes(font))) % 2**32)
target = Path(__file__).parent.parent / "Island" / "reveal.ttf"
target.write_bytes(font)
print(target, len(font), "bytes")
