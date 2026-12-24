"""Compile src/rooms.txt and src/text.txt to src/world.s, and prove the game can be won.

    python tools/world.py           # check the map, solve it, write src/world.s
    python tools/world.py --check   # the same, but only compare src/world.s
"""
import sys
from collections import deque
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent / "src"
# Tile characters (explained in rooms.txt) to codes: C_... in main.s, and its tables `pictures`
# and `blocks`, are in this order.
CODES = {c: i for i, c in enumerate(".#,_=ghC123WFKNpm~")}
W, H, ACROSS = 12, 8, 4         # ROOM_W, ROOM_H, ACROSS in main.s
TIDES = (0, 1, 2, 1)            # by phase, `tide_levels` in main.s: 0 low, 1 mid, 2 high
DIRS = ((0, 1), (0, -1), (-1, 0), (1, 0))   # down, up, left, right: `dir` in main.s
START = (0, 5, 4)               # room, x, y. `new_game` in main.s assumes room 0
BATTERY = 192                   # BATTERY_FULL in main.s


def lines(name):
    """The lines of a file in src/, without blank ones and comments."""
    for line in (SRC / name).read_text().splitlines():
        if line.strip() and not line.startswith(";"):
            yield line


def load():
    """rooms.txt as (rooms, names). A tile is rooms[room][y][x]."""
    rooms, names = [], []
    for line in lines("rooms.txt"):
        if line.startswith("room "):
            _, n, name = line.split(" ", 2)
            assert int(n) == len(rooms), f"room {n} out of order"
            rooms.append([])
            names.append(name)
        else:
            assert len(line) == W, f"room {len(rooms) - 1}: {line!r} is not {W} wide"
            rooms[-1].append(line)
    for i, r in enumerate(rooms):
        assert len(r) == H, f"room {i} has {len(r)} rows"
    return rooms, names


def passable(c, tide, turb):
    """0 dry, 1 shallow, 2 blocked: the same rules as `resolve` in main.s.

    One difference: a tool's tile becomes floor in the cart once it is taken, but stays
    blocked here. That can only make the solver miss a route, not invent one."""
    if c in ".C":
        return 0
    if c == ",":
        return tide
    if c == "_":
        return 1 if tide == 0 else 2
    if c == "=":
        return 0 if tide == 2 else 2
    if c == "g":
        return 0 if turb & 1 else 2
    if c == "h":
        return 0 if turb & 2 else 2
    return 2


def step(rooms, room, x, y, d):
    """The (room, x, y) one tile in direction d, or None off the map: `look` in main.s."""
    x, y = x + DIRS[d][0], y + DIRS[d][1]
    if x < 0 or x >= W:
        if (x < 0 and room % ACROSS == 0) or (x >= W and room % ACROSS == ACROSS - 1):
            return None
        return room + (1 if x >= W else -1), x % W, y
    if y < 0 or y >= H:
        room += ACROSS if y >= H else -ACROSS
        return (room, x, y % H) if 0 <= room < len(rooms) else None
    return room, x, y


def check_edges(rooms):
    """Every opening leads to an opening, and is ground the tide never takes."""
    for n, r in enumerate(rooms):
        for y in range(H):
            for x in range(W):
                if 0 < x < W - 1 and 0 < y < H - 1 or r[y][x] in "#~":
                    continue
                assert r[y][x] in ".gh", f"room {n} edge {x},{y}: {r[y][x]!r} can flood"
                for d in range(4):
                    to = step(rooms, n, x, y, d)
                    if to and to[0] == n:
                        continue
                    if (d < 2) != (y in (0, H - 1)) and (d >= 2) != (x in (0, W - 1)):
                        continue
                    assert to, f"room {n} opens off the map at {x},{y}"
                    assert rooms[to[0]][to[2]][to[1]] in ".gh", \
                        f"room {n} {x},{y} opens onto a wall of room {to[0]}"


def solve(rooms):
    """A short route that runs all three turbines without the battery ever going flat, as a
    list of actions: D U L R steps, "wait" for the tide, "take W", "run 1". Also the number of
    states met. A state is met again only with more charge than before.

    The costs of a step are those of `idle` in main.s, charging is `arrive`, tools and
    turbines are `use`. Being washed back (`afloat`) isn't modelled: the route never is."""
    start = (*START, 0, 0, 0)          # room, x, y, tide phase, tools, turbines
    best, queue = {start: BATTERY}, deque([(start, BATTERY, None)])
    while queue:
        node = queue.popleft()
        s, charge, _ = node
        room, x, y, ph, tools, turb = s
        if turb == 7:
            path = []
            while node[2]:
                node, act = node[2]
                path.append(act)
            return path[::-1], len(best)
        nxt = []
        for d in range(4):
            to = step(rooms, room, x, y, d)
            if not to:
                continue
            c = rooms[to[0]][to[2]][to[1]]
            wet = passable(c, TIDES[ph], turb)
            if wet < 2:
                left = charge - (3 if wet else 1)
                # Only a step within a room ends on the pad and charges, even with nothing left.
                full = c == "C" and to[0] == room
                if left > 0 or full:
                    nxt.append(((*to, ph, tools, turb), BATTERY if full else left, "DULR"[d]))
            elif to[0] == room and c in "WFK":
                nxt.append(((room, x, y, ph, tools | 1 << "WFK".index(c), turb), charge, "take " + c))
            elif to[0] == room and c in "123" and tools >> int(c) - 1 & 1:
                nxt.append(((room, x, y, ph, tools, turb | 1 << int(c) - 1), charge, "run " + c))
        if passable(rooms[room][y][x], TIDES[(ph + 1) % 4], turb) < 2:
            nxt.append(((room, x, y, (ph + 1) % 4, tools, turb), charge, "wait"))
        for t, left, act in nxt:
            if left > best.get(t, 0):
                best[t] = left
                queue.append((t, left, (node, act)))
    return None, len(best)


def text():
    """text.txt as (label, message) pairs, checked to fit the HUD's two lines."""
    out = []
    for line in lines("text.txt"):
        name, msg = line.split(" ", 1)
        parts = msg.split("|")
        assert len(parts) <= 2 and all(len(p) <= 32 for p in parts), f"{name} is too long"
        out.append((name, msg))
    return out


def main():
    rooms, names = load()
    check_edges(rooms)
    path, states = solve(rooms)
    if path is None:
        sys.exit(f"the game cannot be won ({states} states reached)")
    waits = path.count("wait")
    if waits < 4:
        sys.exit(f"the tide hardly matters: only {waits} waits needed")
    msgs = text()
    out = ["; Generated by tools/world.py from rooms.txt and text.txt: do not edit.",
           f"ROOM_COUNT = {len(rooms)}", f"START_X = {START[1]}", f"START_Y = {START[2]}", "rooms:"]
    for r, name in zip(rooms, names):
        out.append(f"        ; {name}")
        out += ["        .db " + ", ".join(str(CODES[c]) for c in row) for row in r]
    out.append("room_names:")
    out += [f"        .dw name_{i}" for i in range(len(names))]
    out += [f'name_{i}: .db "{n}", 0' for i, n in enumerate(names)]
    out.append("notes:")
    out += [f"        .dw n{i}" for i in range(len(names))]
    out += [f'{n}: .db "{m}", 0' for n, m in msgs]
    new = "\n".join(out) + "\n"
    if "--check" in sys.argv:
        if (SRC / "world.s").read_text() != new:
            sys.exit("src/world.s is stale: run tools/world.py")
    else:
        (SRC / "world.s").write_text(new)
    acts = [a for a in path if len(a) > 1]
    print(f"winnable: {sum(len(a) == 1 for a in path)} steps, {acts.count('wait')} tide waits, "
          f"{states} states; order: {', '.join(a for a in acts if a != 'wait')}")


if __name__ == "__main__":
    main()
