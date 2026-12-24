# Lowtide

<p align="center"><img src="docs/images/title.png" width="400" alt="The title screen: LOWTIDE standing in the sea, with Tock the robot under it"></p>

An original exploration game for the Tiger Game.com, in SM8521 assembly. You are Tock, a small
repair robot in an abandoned tidal power station. The tide comes and goes, flooding some ways
and floating rafts across others. Find three tools and restart three turbines.

Built with [GC COMplete Studio](https://github.com/jonknibbs/gc-complete-studio) and tested in
the [COMplete](https://github.com/jonknibbs/COMplete) emulator. It has not yet been tried on a
real console.

## Screenshots

<p>
<img src="docs/images/landing.png" width="48%" alt="The Landing at low tide: Tock wakes near a charging point">
<img src="docs/images/basin.png" width="48%" alt="The Basin at high tide: the rafts float level and make a bridge">
</p>
<p>
<img src="docs/images/culvert.png" width="48%" alt="The Culvert as the tide falls: shallow water Tock can wade around a deep middle">
<img src="docs/images/crane-loft.png" width="48%" alt="The Crane Loft at high tide: Tock has crossed the raft to the hand crank">
</p>

The Landing, the Basin at high tide, the Culvert as the water drops, and the Crane Loft. Tock
can wade the lighter water but not the darker, and rafts only make a bridge at high tide.

## Controls

| Game.com | In the game |
|---|---|
| D-pad | Walk |
| A | Use, take or read what Tock faces |
| B | Close a message |
| Menu | Back to the title |
| Stylus | Walk toward the cell touched; tap something solid beside Tock to use it |

Charging points refill the battery and are where Tock wakes if it runs flat. The game saves
there, and when you take a tool or start a turbine.

## Building and testing

With the studio and the emulator checked out beside this folder and built in release mode, and
Python 3 with Pillow:

```
python tools/check.py            # build the cart, prove the map can be won, run every test
python tools/check.py walk tide  # only the named tests
```

The cart is `out/Lowtide (2026) (Homebrew).tgc`. Rooms are drawn as text in `src/rooms.txt`,
messages are in `src/text.txt`, and `tools/art.py` draws the art.

## Licence

MIT. See [`LICENSE`](LICENSE).
