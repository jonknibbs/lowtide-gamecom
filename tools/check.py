"""Build Lowtide and test it headless in COMplete, on the emulator's open BIOS.

    python tools/check.py           # every test; prints one line each
    python tools/check.py walk tide # the named tests
    python tools/check.py --sheet   # also save pictures of the winning run to out/win.png

The main test plays the whole game: it takes the solver's route (tools/world.py), works out
from the game's own rules which frame each button must go down on, plays those presses in
one run, and checks Tock's RAM along the way and at the end.

It needs the studio's `gcs` and the emulator's `gc-cli`, built in release mode, from the
folders beside this one, or from those named by GC_STUDIO and GC_EMULATOR.
"""
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import colour
import world

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "out"
EXE = ".exe" if os.name == "nt" else ""
STUDIO = Path(os.environ.get("GC_STUDIO", ROOT.parent / "Game.com development tooling"))
EMULATOR = Path(os.environ.get("GC_EMULATOR", ROOT.parent / "Game.com Recomp" / "emulator"))
GCS = STUDIO / "target" / "release" / f"gcs{EXE}"
CLI = EMULATOR / "target" / "release" / f"gc-cli{EXE}"
CART = OUT / "Lowtide (2026) (Homebrew).tgc"
LAUNCH = ["240:a:3"]            # A on the BIOS's cart menu, up by frame 180
TITLE = 640                     # the title is up by this frame
BUTTON = {"D": "down", "U": "up", "L": "left", "R": "right"}
TICKS = 1.0092                  # game ticks (Timer1) to a video frame, measured
SLOT = 24                       # frames given to each action: a step takes 8 ticks
# The winning run and the test table also use 600, the ticks in a tide stage: TIDE_TICKS in main.s.


def tool(*args):
    """Run a command and return what it prints; stop with its error if it fails."""
    r = subprocess.run([str(a) for a in args], capture_output=True, text=True)
    if r.returncode:
        sys.exit((r.stderr or r.stdout).strip())
    return r.stdout


def symbols():
    """The RAM labels and their addresses, from the cart's .sym file."""
    found = re.findall(r"^--:([0-9A-F]{4}) (\w+)$", CART.with_suffix(".sym").read_text(), re.M)
    return {name: int(a, 16) for a, name in found}


def scenario(name, frames, press=(), tap=(), checks=()):
    """Run one gc-cli scenario: (name, passed, output). `press` are "frame:button:frames held",
    `tap` "frame:x:y:frames held" and `checks` (frame, {label: value})."""
    syms = symbols()
    text = [f'description = "{name}"', f'cart = "{CART.as_posix()}"', "open_bios = true", f"frames = {frames}",
            "press = [" + ", ".join(f'"{p}"' for p in [*LAUNCH, *press]) + "]",
            "tap = [" + ", ".join(f'"{t}"' for t in tap) + "]"]
    for frame, ram in checks:
        want = ", ".join(f'"{syms[k]:04X}={v:02X}"' for k, v in ram.items())
        text += ["[[check]]", f"frame = {frame}", f"ram = [{want}]"]
    folder = OUT / "scenarios" / name
    folder.mkdir(parents=True, exist_ok=True)
    (folder / f"{name}.toml").write_text("\n".join(text) + "\n")
    r = subprocess.run([str(CLI), "check", "--dir", str(folder), "--out", str(OUT / "fail")],
                       capture_output=True, text=True)
    return name, r.returncode == 0, (r.stdout + r.stderr).strip()


def winning_run():
    """The solver's route as presses, with a check after each tool, turbine and room.
    Returns the presses, the checks and the frames to run."""
    rooms, _ = world.load()
    path, _ = world.solve(rooms)
    room, x, y = world.START
    phase, tools, turb = 0, 0, 0
    start = TITLE + 1           # the frame A starts the game, and the tide clock with it
    now, press, checks = start + 30, [f"{TITLE}:a:3"], []
    ticks = lambda f: (f - start) * TICKS
    tide_at = lambda f: int(ticks(f) // 600)
    # The 40 frames let the turn, and any step under way, finish.
    next_tide = lambda f: start + int((tide_at(f) + 1) * 600 / TICKS) + 40
    for act in path:
        if act == "wait":
            now = next_tide(now)
            phase = (phase + 1) % 4
            continue
        # The route never waits by accident: if the tide would turn soon, or has, sit out
        # the whole cycle until the stage the route expects comes round again.
        while tide_at(now) % 4 != phase or ticks(now) % 600 > 600 - 2 * SLOT:
            now = next_tide(now)
        if act in BUTTON:
            press.append(f"{now}:{BUTTON[act]}:3")
            old = room
            room, x, y = world.step(rooms, room, x, y, "DULR".index(act))
            now += SLOT
            if room != old:
                checks.append((now - 4, {"room": room, "tx": x, "ty": y}))
            continue
        # Take or run: turn to face it (it's solid, so Tock stays put), then A.
        kind, what = act.split()
        for d in range(4):
            to = world.step(rooms, room, x, y, d)
            if to and to[0] == room and rooms[room][to[2]][to[1]] == what:
                press += [f"{now}:{BUTTON['DULR'[d]]}:3", f"{now + 8}:a:3"]
        if kind == "take":
            tools |= 1 << "WFK".index(what)
        else:
            turb |= 1 << int(what) - 1
        now += SLOT
        checks.append((now - 4, {"tools": tools, "turbines": turb}))
    checks.append((now + 30, {"state": 2, "turbines": 7}))
    return press, checks, now + 60


def coverage(name, frames, press, pack):
    """Run to a frame with the colour pack on: (name, passed, output). It passes if the pack
    colours every pixel."""
    args = [a for p in [*LAUNCH, *press] for a in ("--press", p)]
    out = tool(CLI, "run", "--roms", EMULATOR / "demo", "--cart", CART, "--frames", frames, *args,
               "--colour-pack", pack, "--tags", OUT / f"{name}.png")
    return name, "colour coverage: 100.0% coloured" in out, out


def win_sheet(press, frames):
    """Save out/win.png, about 20 pictures of the winning run."""
    args = [a for p in [*LAUNCH, *press] for a in ("--press", p)]
    tool(CLI, "run", "--roms", EMULATOR / "demo", "--cart", CART, "--frames", frames, *args,
         "--sheet", OUT / "win.png", "--every", max(1, frames // 19), "--cols", 5)


def main():
    OUT.mkdir(exist_ok=True)
    tool(sys.executable, ROOT / "tools" / "art.py")
    print(tool(sys.executable, ROOT / "tools" / "world.py").strip())
    tool(GCS, "asm", ROOT / "src" / "game.s", "-o", CART)
    print(tool(GCS, "cartinfo", CART).strip())
    pack = colour.write(CART)
    press, checks, frames = winning_run()
    go = f"{TITLE}:a:3"
    # (name, frames, presses, taps, checks). A starts the game at frame 641 in room 0 at (5, 4),
    # world.START, with 192 charge. Rooms are in rooms.txt; a dry step costs 1.
    jobs = [
        # The title waits for A, and A starts a new game when there is no save.
        ("start", TITLE + 20, [go], [], [(TITLE - 1, {"state": 0}), (TITLE + 15, {"state": 1, "battery": 192, "in_x": 5, "in_y": 4})]),
        # One tap of right: one tile, 1 charge.
        ("walk", 760, [go, "670:right:3"], [], [(700, {"state": 1, "room": 0, "tx": 6, "ty": 4, "battery": 191})]),
        # Up held: (5, 3), (5, 2), then the pipe at (5, 1) stops him. Two steps paid for.
        ("wall", 760, [go, "670:up:60"], [], [(750, {"room": 0, "tx": 5, "ty": 2, "battery": 190})]),
        # The stylus at x 150, y 72 is touch column 10, row 4: right of Tock on his own row.
        ("touch", 760, [go], ["670:150:72:3"], [(700, {"tx": 6, "ty": 4})]),
        # 600 ticks are 594.5 frames, so the tide turns near 1236, 1830, 2425 and 3019.
        ("tide", 3060, [go], [], [(1200, {"tide": 0}), (1260, {"tide": 1}), (1860, {"tide": 2}),
                                  (2460, {"tide": 1}), (3050, {"tide": 0})]),
        # The presses are those of "wash", below. The tide's first turn, near 1236, starts the soft
        # noise, which lasts 64 ticks (SWELL_TICKS in main.s): over by 1300. The second, near
        # 1830, washes Tock back, and that splash takes the swell's place.
        ("swell", 1900, [go, "670:right:86"], [], [(1200, {"noise_left": 0}), (1260, {"noise_swell": 1}), (1320, {"noise_left": 0}),
                                                   (1840, {"tide": 2, "noise_swell": 0})]),
        # Right to the Causeway, on to its first low floor tile (3, 4), and left there: at mid
        # tide it is shallow, and high tide carries Tock back to the doorway he came by.
        ("wash", 1900, [go, "670:right:86"], [], [(780, {"room": 1}), (1890, {"room": 1, "tx": 0, "ty": 4, "tide": 2})]),
        # On to the charging point (4, 3), which saves; three steps away; Menu; A goes on there.
        ("save", 960, [go, "670:up:3", "700:left:3", "740:down:40", "800:menu:3", "840:a:3"], [],
         [(730, {"tx": 4, "ty": 3, "has_save": 1}), (795, {"tx": 4, "ty": 6}), (820, {"state": 0}),
          (870, {"state": 1, "room": 0, "tx": 4, "ty": 3, "battery": 192})]),
        # 170 steps to and fro in the Landing, then ten out to the Causeway's low floor, leave
        # 192 - 180 = 12 charge. The next high tide takes exactly 12: he must be left 1, not
        # an unnoticed 0 that the next step would wrap to 255.
        ("wash-low", 4300, [go, "670:right:3:24:85", "682:left:3:24:85", "3060:right:3:24:10"], [],
         [(4100, {"room": 1, "tx": 3, "ty": 4, "battery": 12}), (4290, {"tx": 0, "ty": 4, "battery": 1})]),
        # 190 steps to and fro, then two to the charging point use all 192: it still charges.
        ("last-charge", 3060, [go, "670:right:3:24:95", "682:left:3:24:95", "2960:up:3", "2990:left:3"], [],
         [(2950, {"tx": 5, "ty": 4, "battery": 2}), (3050, {"tx": 4, "ty": 3, "battery": 192, "has_save": 1})]),
        # The stylus held on the right doorway stops there; a new tap on Tock takes him through,
        # and another brings him back.
        ("tap-out", 900, [go], ["670:190:72:100", "800:190:72:3", "850:8:72:3"],
         [(790, {"room": 0, "tx": 11, "ty": 4}), (840, {"room": 1, "tx": 0, "ty": 4}), (890, {"room": 0, "tx": 11})]),
        # The whole game, by the solver's route; then A twice: the title, and a new game.
        ("win", frames + 150, [*press, f"{frames}:a:3", f"{frames + 60}:a:3"], [],
         [*checks, (frames + 40, {"state": 0, "has_save": 0}), (frames + 100, {"state": 1, "turbines": 0, "room": 0})]),
    ]
    names = [a for a in sys.argv[1:] if not a.startswith("-")]
    unknown = set(names) - {j[0] for j in jobs}
    if unknown:
        sys.exit(f"no such test: {', '.join(sorted(unknown))}")
    jobs = [j for j in jobs if not names or j[0] in names]
    with ThreadPoolExecutor(5) as pool:
        sheet = pool.submit(win_sheet, press, frames) if "--sheet" in sys.argv else None
        # The title, the Landing and the Basin in colour: tools/colour.py checks the art itself.
        views = [] if names else [pool.submit(coverage, f"colour-{f}", f, press, pack) for f in (625, 700, 6935)]
        # The longest first, so that the winning run isn't left to finish alone.
        runs = {j[0]: pool.submit(scenario, *j) for j in sorted(jobs, key=lambda j: -j[1])}
        results = [runs[j[0]].result() for j in jobs] + [v.result() for v in views]
        if sheet:
            sheet.result()
    for name, ok, out in results:
        print(("ok    " if ok else "FAIL  ") + name + ("" if ok else "\n" + out[:900]))
    print(f"{sum(ok for _, ok, _ in results)}/{len(results)} passed; the winning run is {frames} frames")
    return 0 if all(ok for _, ok, _ in results) else 1


if __name__ == "__main__":
    sys.exit(main())
