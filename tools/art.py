"""Draw Lowtide's art and pack it into src/sheet.bin, the 16 KiB DMA image bank.

    python tools/art.py             # writes src/sheet.bin and out/sheet.png to look at

The sheet is 256 x 256 pixels in pens 0-3: 16 x 16 pictures in rows of 16 from the top, the
font at y 128, solid strips at y 144, the menu icon (64 x 64) and the logo at y 192.
All of it is drawn here, for this game. main.s names the pictures P_..., and its `blit` callers
hold the places of the font, strips and logo: moving one here means changing it there too.
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
S = [[0] * 256 for _ in range(256)]        # S[y][x]


def rect(x, y, w, h, pen):
    """Fill a rectangle."""
    for j in range(y, y + h):
        for i in range(x, x + w):
            S[j][i] = pen


def box(x, y, w, h, edge, fill):
    """A filled rectangle with a one-pixel edge."""
    rect(x, y, w, h, edge)
    rect(x + 1, y + 1, w - 2, h - 2, fill)


def art(x, y, rows):
    """Rows of characters: a space keeps what is there, 0-3 are pens."""
    for j, row in enumerate(rows):
        for i, c in enumerate(row):
            if c != " ":
                S[y + j][x + i] = int(c)


def at(pic):
    """The top left of picture number `pic`."""
    return pic % 16 * 16, pic // 16 * 16


def floor(x, y):
    """Plain floor, dotted along its right and bottom edges; many pictures stand on it."""
    rect(x, y, 16, 16, 0)
    for i in range(0, 16, 4):
        S[y + 15][x + i] = S[y + i][x + 15] = 1


def water(x, y, base, crest, shift):
    """Three rows of waves, moved `shift` pixels right: a second shift makes a second frame."""
    rect(x, y, 16, 16, base)
    for row, off in ((2, 0), (7, 6), (12, 11)):
        for i in range(6):
            up = 1 if i in (2, 3) else 0
            S[y + row - up][x + (off + shift + i) % 16] = crest


def pictures():
    """The map's tiles: pictures 0-19."""
    x, y = at(0); floor(x, y)
    x, y = at(1)                            # wall: riveted plate
    box(x, y, 16, 16, 3, 2)
    rect(x + 1, y + 1, 14, 1, 1); rect(x + 1, y + 1, 1, 14, 1)
    for i, j in ((3, 3), (12, 3), (3, 12), (12, 12)):
        S[y + j][x + i] = 3
    x, y = at(2)                            # low floor: a grating
    rect(x, y, 16, 16, 0)
    for i in range(1, 16, 4):
        rect(x + i, y + 1, 1, 14, 2)
    rect(x, y, 16, 1, 1)
    for f in (0, 1):
        water(*at(3 + f), 1, 0, f * 4)      # 3, 4 shallow
        water(*at(5 + f), 2, 1, f * 4)      # 5, 6 deep
    x, y = at(7)                            # raft afloat: planks
    rect(x, y, 16, 16, 0)
    for j in range(0, 16, 5):
        rect(x, y + j, 16, 1, 3)
    for i, j in ((2, 2), (13, 2), (2, 7), (13, 7), (2, 12), (13, 12)):
        S[y + j][x + i] = 2
    x, y = at(8)                            # raft sunk: planks under water
    water(x, y, 2, 1, 0)
    for j in range(0, 16, 5):
        for i in range(0, 16, 2):
            S[y + j][x + i] = 3
    x, y = at(9)                            # gate: bars
    rect(x, y, 16, 16, 1)
    for i in range(1, 16, 5):
        rect(x + i, y, 3, 16, 3); rect(x + i + 1, y, 1, 16, 0)
    rect(x, y + 7, 16, 2, 3)
    x, y = at(10); floor(x, y)              # charging point: a bolt on a pad
    box(x + 1, y + 1, 14, 14, 3, 1)
    art(x + 4, y + 3, ["    33", "   33 ", "  33  ", " 3333 ", "   33 ", "  33  ", " 33   ", " 3    "])
    for f in range(3):                      # 11 turbine stopped, 12 and 13 turning
        x, y = at(11 + f)
        box(x, y, 16, 16, 3, 0 if f else 2)
        for j in range(16):
            for i in range(16):
                a, b = i - 7.5, j - 7.5
                r = a * a + b * b
                if 30 < r <= 44 or r < 5:
                    S[y + j][x + i] = 3
                elif r <= 30:
                    blade = (abs(a) < 1.2 or abs(b) < 1.2) if f < 2 else abs(abs(a) - abs(b)) < 1.5
                    S[y + j][x + i] = 3 if blade else 1
    x, y = at(14); floor(x, y)              # valve wheel
    for j in range(16):
        for i in range(16):
            r = (i - 7.5) ** 2 + (j - 7.5) ** 2
            if 22 < r <= 40 or r < 4 or r < 30 and (abs(i - 7.5) < 1 or abs(j - 7.5) < 1):
                S[y + j][x + i] = 3
    x, y = at(15); floor(x, y)              # fuse
    box(x + 2, y + 5, 12, 6, 3, 1); rect(x + 2, y + 5, 3, 6, 3); rect(x + 11, y + 5, 3, 6, 3)
    rect(x + 6, y + 7, 4, 1, 3); rect(x, y + 7, 16, 2, 3); rect(x + 5, y + 7, 6, 2, 2)
    x, y = at(16); floor(x, y)              # crank
    rect(x + 3, y + 3, 2, 9, 3); rect(x + 3, y + 10, 9, 2, 3); rect(x + 10, y + 10, 3, 4, 3)
    rect(x + 2, y + 2, 4, 3, 2)
    x, y = at(17); floor(x, y)              # notice board
    box(x + 1, y + 2, 14, 10, 3, 0)
    for j in (4, 6, 8):
        rect(x + 3, y + j, 10 if j != 8 else 6, 1, 2)
    rect(x + 3, y + 12, 2, 3, 3); rect(x + 11, y + 12, 2, 3, 3)
    x, y = at(18); floor(x, y)              # pipe
    rect(x, y + 4, 16, 8, 3); rect(x, y + 5, 16, 2, 0); rect(x, y + 7, 16, 3, 1); rect(x, y + 10, 16, 1, 2)
    box(x + 6, y + 2, 4, 12, 3, 1)
    x, y = at(19)                           # machine: dials and vents
    box(x, y, 16, 16, 3, 1)
    box(x + 2, y + 2, 6, 6, 3, 0); S[y + 4][x + 5] = S[y + 5][x + 4] = 3
    for j in (10, 12):
        rect(x + 2, y + j, 12, 1, 3)
    rect(x + 10, y + 3, 3, 2, 3); rect(x + 10, y + 6, 3, 1, 2)


# Tock: a squat drum on two treads with one round lamp of an eye. Pen 0 is see-through.
FRONT = ["                ", "       33       ", "       33       ", "    33333333    ",
         "   3111111113   ", "  311133331113  ", "  311311113113  ", "  311312213113  ",
         "  311311113113  ", "  311133331113  ", "  322222222223  ", "   3333333333   ",
         "  333      333  ", "  323      323  ", "  333      333  ", "                "]
BACK = FRONT[:4] + ["   3111111113   ", "  311111111113  ", "  311222222113  ", "  311111111113  ",
                    "  311222222113  ", "  311111111113  "] + FRONT[10:]
SIDE = ["                ", "        33      ", "        33      ", "    33333333    ",
        "   3111111113   ", "  333311111113  ", "  311131111113  ", "  321131122113  ",
        "  311131122113  ", "  333311111113  ", "  322222222223  ", "   3333333333   ",
        "  333333333333  ", "  323323323323  ", "  333333333333  ", "                "]


def tock():
    """Pictures 32-39: down, up, left, right, as `dir` in main.s, two frames each. The second
    is Tock a pixel lower with paler treads."""
    for d, rows in enumerate((FRONT, BACK, SIDE, [r[::-1] for r in SIDE])):
        for f in (0, 1):
            x, y = at(32 + d * 2 + f)
            shown = rows if f == 0 else [rows[-1]] + rows[:11] + [r.replace("2", "1") for r in rows[12:15]] + [rows[-1]]
            art(x, y, shown)


# A 5 x 7 capital font. Each glyph is seven rows of five, written as hex of 5 bits.
GLYPHS = {
    "A": "0E11111F111111", "B": "1E11111E11111E", "C": "0E11101010110E", "D": "1E11111111111E",
    "E": "1F10101E10101F", "F": "1F10101E101010", "G": "0E11101713110F", "H": "1111111F111111",
    "I": "0E04040404040E", "J": "0702020202120C", "K": "11121418141211", "L": "1010101010101F",
    "M": "111B1515111111", "N": "11191513111111", "O": "0E11111111110E", "P": "1E11111E101010",
    "Q": "0E11111115120D", "R": "1E11111E141211", "S": "0F10100E01011E", "T": "1F040404040404",
    "U": "1111111111110E", "V": "11111111110A04", "W": "1111111515150A", "X": "11110A040A1111",
    "Y": "11110A04040404", "Z": "1F01020408101F", "0": "0E11131519110E", "1": "040C040404040E",
    "2": "0E11010204081F", "3": "1F02040201110E", "4": "02060A121F0202", "5": "1F101E0101110E",
    "6": "0608101E11110E", "7": "1F010204080808", "8": "0E11110E11110E", "9": "0E11110F01020C",
    ".": "00000000000C0C", ",": "000000000C0408", "!": "04040404040004", "?": "0E110102040004",
    ":": "000C0C000C0C00", "-": "0000001F000000", "/": "00010204081000", "'": "0C040800000000",
    "+": "0004041F040400", "<": "04040404150E04", ">": "040E1504040404",
}


def font():
    """The glyphs, by character code from the space, 32 to a row and 8 pixels apart."""
    for ch, bits in GLYPHS.items():
        i = ord(ch) - 32
        gx, gy = i % 32 * 8, 128 + i // 32 * 8
        for j in range(7):
            row = int(bits[j * 2:j * 2 + 2], 16)
            for k in range(5):
                if row >> 4 - k & 1:
                    S[gy + j][gx + k] = 3


def big(text, x, y, sx, sy, pen):
    """Text with each of the font's pixels sx by sy. Call font() first."""
    for ch in text:
        i = ord(ch) - 32
        gx, gy = i % 32 * 8, 128 + i // 32 * 8
        for j in range(7):
            for k in range(5):
                if S[gy + j][gx + k]:
                    rect(x + k * sx, y + j * sy, sx, sy, pen)
        x += 6 * sx


def screens():
    """The solid strips, the menu icon and the logo."""
    rect(0, 144, 64, 8, 3); rect(64, 144, 64, 8, 1)     # solid strips; x 128-255 stays blank
    # The icon: Tock, doubled, on a waterline.
    box(0, 192, 64, 64, 3, 0)
    for j, row in enumerate(FRONT):
        for i, c in enumerate(row):
            if c != " ":
                rect(12 + i * 5 // 2, 196 + j * 5 // 2, 3, 3, int(c))
    rect(1, 238, 62, 17, 2)
    for i in range(1, 63):
        S[237 + (i // 4 % 2)][i] = 3
        S[246 - (i // 5 % 2)][i] = 1
    # The logo: letters standing in the sea, darker below the waterline.
    big("LOWTIDE", 66, 194, 4, 5, 3)
    for y in range(216, 232):
        for x in range(64, 236):
            wave = 218 + (1 if x // 6 % 2 else 0)
            if y == wave:
                S[y][x] = 1
            elif y > wave:
                S[y][x] = 1 if S[y][x] == 3 else 2


def main():
    pictures(); tock(); font(); screens()
    # The DMA's layout: column by column, four pixels to a byte, the top one in bits 7-6.
    data = bytearray()
    for x in range(256):
        for y in range(0, 256, 4):
            data.append(S[y][x] << 6 | S[y + 1][x] << 4 | S[y + 2][x] << 2 | S[y + 3][x])
    (ROOT / "src" / "sheet.bin").write_bytes(data)
    (ROOT / "out").mkdir(exist_ok=True)
    im = Image.new("L", (256, 256))
    im.putdata([(255, 170, 85, 0)[p] for row in S for p in row])
    im.resize((768, 768), 0).save(ROOT / "out" / "sheet.png")


if __name__ == "__main__":
    main()
