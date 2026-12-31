# Lowtide: plan

An original exploration game for the Tiger Game.com, in SM8521 assembly, built with
GC COMplete Studio's `gcs asm` and tested headless in the COMplete emulator.

## The game

You are Tock, a small repair robot, switched on in a tidal power station that was left
empty years ago. Restart its three turbines before your battery runs out.

- **Rooms:** one screen each, 12 x 8 tiles of 16 x 16 pixels (192 x 128), joined by doors.
- **The tide** is the central mechanic. It rises and falls on a clock shown on the HUD.
  Low floor tiles flood at high tide: Tock cannot cross deep water, but floating crates
  become bridges. A route is open at one state of the tide and shut at another.
- **Tools** are found and carried: a valve wheel, a fuse, a crank. Each repairs one turbine.
- **Battery:** walking costs a little charge and flooded tiles cost more. Charging points
  refill it. At zero, Tock restarts at the last charging point used.
- **Winning:** all three turbines running.

## Screen

200 x 160, 4 pens. The room is at (4, 0); rows 128-159 are the HUD: battery, tide gauge,
the tool carried and a message line. Pens: 0 floor, 1 shallow water, 2 deep water and
shade, 3 outlines.

## Controls

D-pad walks a tile at a time; A uses or picks up what Tock faces; B closes a message;
Menu goes back to the title.
A tap on the room walks toward the tapped cell; a tap on Tock acts like A.

## RAM (F400-F7FF only)

Room buffer (96 bytes), Tock, tide clock, flags for tools and turbines. Gates need none: each is
open when its turbine runs. The BIOS's
store at E000 is never touched. Progress goes in one BIOS save record.

## Status

Playable from start to finish in the emulator: 12 rooms, the tide, three tools and turbines,
battery, charging points, saving, touch, sound and a tune.

First milestone reviewed on 24 December 2026: its bugs were fixed, a colour pack for the
emulator was added (`colour/`), and `docs/how-it-works.md` was written. The tests don't cover everything yet: that file lists the gaps.

For 0.1.1, on 31 December 2026, two noises were made softer: the tide turning, which had the same
sudden splash as Tock being washed back, now has a quiet noise that swells and fades, and the
splash itself is quieter. The turbine's rumble is as it was. Checked in the emulator only, not on a console.

To do: the Power button in play (the game takes over the BIOS's tick, so Power does nothing);
a check on a real console; remembering an A pressed during a step; asking before C on the title
starts again.
