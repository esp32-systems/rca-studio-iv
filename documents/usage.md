# Using it

It is an RCA Studio IV : a CDP1802 at 3.58MHz, 128 x 64 pixels in 8 colours, a tone and two keypads. It needs a ROM : `roms.md`.

With no cartridge it draws a moving pattern. Holding a key of the right keypad changes it, and beeps.

## On a PC

```
make -C source/studio4 emulator
build/studio4 -cart software/starswarm.st4
```

It needs a C compiler, CMake and SDL3. `build/studio4 --help` lists the options.

| | |
| --- | --- |
| `<file>` | Start this file, from anywhere on the PC. It can be before or after the options |
| `-start <file>` | A cartridge on the storage |
| `-cart <file>` | The same, from anywhere on the PC. `-load` does it too |
| `-load <file>@<address>` | Any file, put in memory at that address, in hexadecimal |
| `-turbo` | The CDP1802 as fast as there is time for |
| `-speed <n>` | Times real speed, 0.25 to 16. 0 is flat out |
| `-mute` | No sound |
| `-hold <key>@<from>-<to>` | Hold a key, from one time to another in milliseconds. `L5` is the left keypad's 5 |
| `-debug` | Start in the debugger |
| `-frames <n>` `-screenshot <file>` `-dump <file>` `-samples <file>` | Run for so long, then save the picture, the memory or the sound |
| `-storage <dir>` `-headless` `-control [port]` | Where the "SD card" is, no window, and `control.py` |

## Starting a game

"Cartridge", in the menu, lists the cartridges, which are `.st4` files, with their titles. RETURN starts one. A letter goes to the next name that starts with it. A file in red isn't a good cartridge, and its title says why. ESC closes the list.

It looks in `/software/rca-studio-iv` first. The last one chosen here is in again the next time, until "Take it out".

`software` has Star Swarm (`starswarm.md`), Planet Patrol (`patrol.md`), and a test cartridge.

## The emulator's own keys

| | |
| --- | --- |
| Ctrl-F11 | The menu |
| Scroll Lock | The debugger |
| Ctrl-F12 | Turbo |
| Ctrl-Escape | Restart, as if it was turned off and on |

## The keypads

The left one is `1234`, `QWER`, `ASDF` and `ZXCV`. The right one is `7890`, `UIOP`, `JKL;` and `M,./`. They go by where the keys are, not what is on them : 5, which fires, is `W` or `I`. `keypad.md` has them all, and what a gamepad does.

## The menu

Arrow keys move and change, and RETURN chooses. The machine stops while it is open. What you choose is kept in `studio4.cfg`, which is in `/software/rca-studio-iv` on the board.

- **CDP1802** : "Turbo" gives it all the time that there is. The picture and the tone keep their speed.
- **Speed** : of everything. It isn't kept.
- **Gamepads** : which keypad the first one is.

## The debugger

It shows the registers, the program and memory.

| | |
| --- | --- |
| F1 | Restart |
| F2 | Go back to where it is |
| F5, Escape, Scroll Lock | Run |
| F7 | One instruction |
| F8 | The same, but all of a routine that it calls |
| F9 | A breakpoint, or none |
| 0-9, A-F | The program's address. With Shift, the memory's |
| Up, Down | The memory, a screenful back or on |
| Tab | The picture, while it is held |

## The test cartridge

It shows both keypads, and a bar of the eight colours. A key that is held is green and plays a note, an octave higher on the right.

| | |
| --- | --- |
| Left F | Another background |
| Right F | Rows of 3 lines, or of 2 |
| Right E | All white |

## Making a cartridge

`st4format.md` has the format, and `development/hardware.md` what the machine has. `software` has the sources, for the assembler `asl` : `make` in each directory.

## Controlling it from the PC

`source/scripts/control.py` controls the emulator from a PC while it runs : the board, over its USB-C cable, or with `-r` the PC version, if that was started with `-control`. In the Windows and Linux downloads it is beside the emulator, as `control.py`, and needs Python 3. It copies files, starts programs, presses keys, takes pictures, reads and changes memory, and measures the speed. [control.md](control.md) has all its commands, as `-h` does.

```
control.py shot   save the display, as shot.png
```

## The launcher

On a board with the launcher, which keeps several systems in its flash, **Shift-Pause goes to the launcher's menu**, and so does Ctrl-Alt-AltGr with Shift. The machine is stopped at once, as when the board is reset. Without the launcher it does nothing.
