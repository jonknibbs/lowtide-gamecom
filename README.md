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

## In colour

The game itself has the console's four shades. A colour pack for the COMplete emulator colours it
as it plays:

<p>
<img src="docs/images/title-colour.png" width="48%" alt="The title in colour">
<img src="docs/images/basin-colour.png" width="48%" alt="The Basin in colour: blue water, wooden rafts and an amber Tock">
</p>
<p>
<img src="docs/images/culvert-colour.png" width="48%" alt="The Culvert in colour: pale shallows around deep blue">
<img src="docs/images/crane-loft-colour.png" width="48%" alt="The Crane Loft in colour">
</p>

A pack fits one build of the cart only. Each [release](https://github.com/jonknibbs/lowtide-gamecom/releases)
has the one for its cart, and says where to put it.

## Controls

| Game.com | In the game |
|---|---|
| D-pad | Walk |
| A | Use, take or read what Tock faces |
| B | Close a message |
| C | On the title: start a new game |
| Menu | Back to the title, without saving |
| Stylus | Walk toward the cell touched; tap something solid beside Tock to use it; in a doorway, tap Tock to go through |

Charging points refill the battery and are where Tock wakes if it runs flat. The game saves
there, and when you take a tool or start a turbine. Carrying on from the title puts Tock at the
last charging point he used (or where the game began, if none), with a full battery and the tools
and turbines he had. A new game replaces the old save the first time it saves.

## Building and testing

With the studio and the emulator checked out beside this folder and built in release mode, and
Python 3 with Pillow:

```
python tools/check.py            # build the cart, prove the map can be won, run every test
python tools/check.py walk tide  # only the named tests
```

The cart is `out/Lowtide (2026) (Homebrew).tgc`, with its colour pack beside it. Rooms are drawn as text in `src/rooms.txt`,
messages are in `src/text.txt`, and `tools/art.py` draws the art; its colours are in
`colour/colours.txt`.
[`docs/how-it-works.md`](docs/how-it-works.md) explains the code.

## Licence

MIT. See [`LICENSE`](LICENSE).
