# Planet Patrol

A side-scrolling shooting game for the Studio IV in the style of the early 1980s planet-defence arcade games. It was written for this emulator, after Star Swarm. The source is `software/patrol/patrol.asm`: 1802 assembler for asl, commented throughout. `maketerrain.py` makes the mountains (`terrain.inc`). `make` there builds `software/patrol.st4`, a cartridge of two blocks: the code at $1000 (4K), and the mountains, tables and sprites at $8000 (8K).

```
build/studio4 -cart software/patrol.st4
```

## Playing

A planet's surface, 512 pixels round, scrolls under your ship. The screen shows 128 pixels of it. Four humanoids stand on the ground.

Landers drop in and hunt them. A lander hovers over a humanoid, sinks onto it and carries it up. If it reaches the top of the sky, the humanoid is lost and the lander becomes a mutant, which chases you. Shoot a lander that is carrying a humanoid and the humanoid falls back to the ground safely.

The strip at the top is the scanner: the whole planet, with your ship, the enemies and the humanoids as dots. The score is at the left. At the right are ships left, then smart bombs left.

| Points | |
|---|---|
| Lander or mutant | 150 |
| A humanoid back on the ground | 250 |
| Each humanoid alive at the end of a wave | 100 |

A bomb or an enemy that hits your ship costs a ship. You have three. A smart bomb destroys every enemy on the screen. Clearing a wave gives you a smart bomb (up to 9), and the next wave has two more landers. If every humanoid is lost, all four come back for the next wave.

| Key | Does | Left keypad | Right keypad | Gamepad |
|---|---|---|---|---|
| 4 / 6 | Thrust left / right (and face that way) | `Q` / `E` | `U` / `O` | D-pad left / right |
| 2 / 8 | Up / down | `2` / `S` | `8` / `K` | D-pad up / down |
| 5 | Fire (hold to repeat) | `W` | `I` | A |
| 0 | Smart bomb | `X` | `,` | B |

The ship has momentum: it speeds up while you thrust and slows down when you let go. The view slides ahead of it, so you can see more of where it's going. When there is no game, the planet scrolls by with the landers at work: press fire to start.

## How it works

The source's opening comments explain all of this in detail; this is the outline.

- **2-line rows:** the picture is 128 scan lines rather than 192. That suits a wide, flat view, and it leaves the program about 3600 machine cycles a frame rather than 1800. A tick is 3 frames (20 a second): scrolling redraws nearly everything every tick, and measurement showed that 2 frames wasn't enough.
- **The world:** x is 9 bits, kept as two bytes and always taken AND 511, so the planet wraps round. The camera is the world x at the screen's left edge. A thing is on the screen at (x - camera) AND 511, when that's 120 or less. `Delta` gives the signed distance round the planet from one x to another: enemies use it to find their way, and the game uses it to check for hits.
- **The mountains:** 8 lines at the bottom of the screen, stored rather than XORed. `maketerrain.py` makes 8 copies of the mountains, each shifted a pixel further, so drawing them for any camera position is a straight copy of 16 bytes a line. The copy is unrolled, and it's only done when the camera moves.
- **Movers:** sixteen 16-byte records at $2500: the ship, 2 shots, 5 landers or mutants, 4 humanoids, 3 bombs and an explosion. Each is XORed off where it was drawn and on where it is, straight after the frame is shown, as in Star Swarm. Each record also keeps its scanner dot, which is moved (XORed off and on) only when it changes.
- **Colour:** each row of colour cells has its own colour: magenta high in the sky, cyan, then green, yellow along the humanoids' line, and red mountains. Anything takes the colour of where it flies. The scanner is yellow.
