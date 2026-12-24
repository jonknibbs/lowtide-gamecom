"""Write the cart's colour pack for the COMplete emulator, from colour/colours.txt.

    python tools/colour.py          # out/Lowtide (2026) (Homebrew).gcpack

A pack names its cart by CRC, so it fits one build only; check.py writes it after every build.
All the game's drawing is DMA from the art sheet, bar the clear at the start, so the pack is
one region, the whole sheet, and one writer.
"""
import re
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPEC = ROOT / "colour" / "colours.txt"
CART = ROOT / "out" / "Lowtide (2026) (Homebrew).tgc"
INDEX = "123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"     # a pack's ramp names
SIZE, STRIDE = 256, 64          # the sheet is 256 x 256; each column of it is 64 bytes


def offsets(cart):
    """The cart's labels and their places in the file. Bank $20 is its first 8 KiB."""
    found = re.findall(r"^([2-9A-F][0-9A-F]):([0-9A-F]{4}) (\S+)$", cart.with_suffix(".sym").read_text(), re.M)
    return {name: (int(bank, 16) - 0x20) * 0x2000 + (int(a, 16) & 0x1FFF) for bank, a, name in found}


def make(cart):
    """The text of the pack for `cart`, which needs its .sym beside it."""
    data, places = cart.read_bytes(), offsets(cart)
    sheet = places["sheet"]
    pen = lambda x, y: data[sheet + x * STRIDE + y // 4] >> 6 - y % 4 * 2 & 3
    ramps, writers = {}, []
    ramp_at = [[None] * SIZE for _ in range(SIZE)]      # ramp_at[x][y]: columns, as the pack has them
    for n, line in enumerate(SPEC.read_text().splitlines(), 1):
        f = line.split("#")[0].split()
        try:
            if not f:
                continue
            if f[0] == "ramp":
                _, name, *colours = f
                p0, p1, p2, p3 = (",".join(str(b) for b in bytes.fromhex(c)) for c in colours)
                # A pack's five go by LCD level, darkest first; the fourth is one the game never shows.
                ramps[name] = (INDEX[len(ramps)], f"{p3} {p2} {p1} {p1} {p0}")
            elif f[0] == "art":
                x, y, w, h = map(int, f[1:5])
                by_pen = [ramps[f[5]][0]] * 4
                for own in f[6:]:
                    p, name = own.split("=")
                    by_pen[int(p)] = ramps[name][0]
                for i in range(x, x + w):
                    for j in range(y, y + h):
                        ramp_at[i][j] = by_pen[pen(i, j)]
            elif f[0] == "writer":
                writers.append(f"writer cart {places[f[1]]:06X} {ramps[f[2]][0]}")
            else:
                raise ValueError(f[0])
        except (ValueError, KeyError, IndexError) as e:
            sys.exit(f"{SPEC.name} line {n}: can't use {line.strip()!r} ({e})")
    page = ramps["page"][0]
    for x in range(SIZE):
        for y in range(SIZE):
            if ramp_at[x][y] is None:
                if pen(x, y):
                    sys.exit(f"{SPEC.name}: no art line covers what is drawn at {x}, {y} of the sheet")
                ramp_at[x][y] = page
    return "\n".join(["gc-colour-pack 1", f"cart {zlib.crc32(data):08X} {len(data):X}", "name Lowtide",
                      *(f"ramp {i} {name} {five}" for name, (i, five) in ramps.items()),
                      f"region cart {sheet:06X} {STRIDE} {SIZE} {SIZE}",
                      *("".join(column) for column in ramp_at), *writers]) + "\n"


def write(cart=CART):
    """Write the pack beside the cart; returns its path."""
    pack = cart.with_suffix(".gcpack")
    pack.write_text(make(cart), newline="\n")
    return pack


if __name__ == "__main__":
    print(write().name)
