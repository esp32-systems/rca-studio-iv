# Star Swarm

A swarm shooting game for the Studio IV, written for this emulator in the style of the late 1970s arcade swarm games. It is the first real program for the machine apart from the ROM. The source is `software/starswarm/starswarm.asm`: 1802 assembler for asl, commented throughout. `make` there builds `software/starswarm.st4`, a 4K cartridge at $1000.

```
build/studio4 -cart software/starswarm.st4
```

## Playing

Four rows of aliens sway across the top of the screen:

| Row | Colour | Aliens | Points (diving: double) |
|---|---|---|---|
| Flagships | yellow | 2 | 150 |
| Escorts | red | 5 | 80 |
| Drones | magenta | 7 | 30 |
| Drones | cyan | 7 | 30 |

The rows ripple: each one follows the row above a moment later. Every so often an alien leaves the swarm and dives at your ship. It steers towards you and drops bombs. If it reaches the bottom it comes back in at the top and returns to its place. A bomb, or a diving alien, that hits your ship costs a life. You have three. Clearing the swarm brings a new one, and each new swarm dives more often.

Your ship fires one shot at a time. Either keypad works:

| Key | Does | Left keypad | Right keypad | Gamepad |
|---|---|---|---|---|
| 4 | Left | `Q` | `U` | D-pad left |
| 6 | Right | `E` | `O` | D-pad right |
| 5 or 0 | Fire | `W` or `X` | `I` or `,` | A or B |

When there is no game (at power on, and two seconds after a game ends), the swarm carries on swaying and diving by itself: press fire to start. The score is at the top left. The number at the top right is the ships left.

## How it works

The source's opening comments explain all of this in detail; this is the outline.

- **Start:** the ROM finds `$AA` at $1000, runs the pseudo code after it (`I = $1006`, then `5000`: run machine code at I), and the game takes over. It never returns to the interpreter.
- **The ROM keeps working:** its frame interrupt still draws the display by DMA, counts the timers down and plays the tone. The game paces itself with timer VE (a tick every 3 frames, 20 a second) and makes its sounds through VC (pitch) and VD (length).
- **CPU time:** the display takes about three quarters of every frame. A tick's work is measured to fit in 3 frames, with an odd overrun when the score is redrawn.
- **Drawing:** everything that moves is drawn with XOR, from sprites stored pre-shifted (8 copies, one for each pixel offset). Each tick, straight after the frame is shown, each moving thing is XORed off where it was and on where it is. The swarm's rows are redrawn the same way: XORed off as drawn, then on as they are now. All the aliens in a row are 16 pixels apart, so they share one shift, and a row is quick to draw.
- **Colour:** each row of the swarm is exactly one row of colour cells (8 x 4 pixels), so each row has its own colour. A diving alien takes the colour of the cells it flies through: white in the open, green near the ship.
- **Movers:** ten 16-byte records at $2500 hold the ship, its shot, three divers, four bombs and an explosion. Each record keeps where the thing is and where it was drawn. The game's variables are at $2600.
