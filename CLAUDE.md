# Lowtide

An original exploration game for the Tiger Game.com, in hand-written SM8521 assembly built with
Game.com Studio's `gcs asm`. Read `docs/plan.md` first: the design, the RAM and what's left.
`docs/how-it-works.md` explains the code, what isn't tested, and where to change things.

**At the end of every milestone** (or a batch of features the user asked for), before its
commit, run two agents, in this order, each given the commit the work started from:

1. `maintainability-review` (`.claude/agents/maintainability-review.md`): checks that a human
   could read and maintain the changed code without AI help. It fixes comments and other
   changes that can't alter behaviour, re-runs the tests, and recommends the rest.
2. `milestone-review` (`.claude/agents/milestone-review.md`): runs the tests, reviews the code
   against the design, and updates `README.md`, `docs/how-it-works.md`, `docs/plan.md` and
   this file.

Pass both reports (bugs and recommendations) on to the user.

## Layout

- `src/game.s`: the release cart's entry file; it sets `TEST_TIDE` and includes `main.s`.
- `src/main.s`: the whole game. Bank `$20` is code (MMU2), `$21` data (MMU3), `$24` the art's
  DMA image bank. RAM is `$F400`-`$F7FF` only; one BIOS save record holds the progress.
- `src/rooms.txt`, `src/text.txt`: the map (its characters are explained at the top) and the
  messages. `tools/world.py` compiles them to `src/world.s` (generated) and refuses a map that
  can't be won, runs the battery flat or hardly needs the tide.
- `tools/art.py`: draws all the art into `src/sheet.bin` (generated).
- `colour/colours.txt`: the emulator's colours; `tools/colour.py` makes the `.gcpack` from it.
- `tools/check.py`: builds the cart and its colour pack, and tests it headless.

## Working

```
python tools/check.py             # build, solve the map, every test (about a minute)
python tools/check.py walk tide   # the named tests, in a few seconds
python tools/check.py --sheet     # also out/win.png, pictures of the winning run
```

- Every mechanic ships with a test of exact RAM values, by label.
- The rules are written twice, in `main.s` (`resolve`, `look`, `idle`) and `world.py`
  (`passable`, `step`, `solve`): change both.
- Tests launch from the open BIOS's menu: A at frame 240, the title up by 640. Timer1 runs at
  1.0092 ticks a video frame, so long tests schedule in ticks.
- Time from Timer1 or vblank, never instruction counts. Routines may change r0-r9; r10-r15 are
  kept unless a comment says so.

## Rules

- Everything in the game is original: no art, text, maps, music or code from another game, and
  nothing of Tiger's.
- No ROMs, BIOS dumps or personal paths in the project's files.

## Sibling repos

- Studio: `../Game.com development tooling` (`gcs asm`, the assembly guide, the open BIOS).
- Emulator: `../Game.com Recomp/emulator` (`gc-cli`, and `gc-desktop` to play).

`tools/check.py` looks in those folders, unless `GC_STUDIO` and `GC_EMULATOR` (the `emulator`
folder itself) name others.
