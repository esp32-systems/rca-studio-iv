# The keypads

The Studio IV has two keypads, a left one and a right one. Each has 16 keys, 0-F, laid out like a hex keypad:

```
    1  2  3  C
    4  5  6  D
    7  8  9  E
    A  0  B  F
```

The emulator puts each keypad on the PC (or USB) keyboard as a 4 x 4 block of keys. A key's position matches the keypad, not its label. For example, the left keypad's 0 is `X`, below `S` (8), because 0 is below 8 on the keypad.

## Left keypad

```
    Keyboard        Studio IV
    1  2  3  4      1  2  3  C
    Q  W  E  R      4  5  6  D
    A  S  D  F      7  8  9  E
    Z  X  C  V      A  0  B  F
```

## Right keypad

```
    Keyboard        Studio IV
    7  8  9  0      1  2  3  C
    U  I  O  P      4  5  6  D
    J  K  L  ;      7  8  9  E
    M  ,  .  /      A  0  B  F
```

## Full table

| Studio IV key | Left keypad | Right keypad |
|---|---|---|
| 0 | X | , |
| 1 | 1 | 7 |
| 2 | 2 | 8 |
| 3 | 3 | 9 |
| 4 | Q | U |
| 5 | W | I |
| 6 | E | O |
| 7 | A | J |
| 8 | S | K |
| 9 | D | L |
| A | Z | M |
| B | C | . |
| C | 4 | 0 |
| D | R | P |
| E | F | ; |
| F | V | / |

The digits on the keyboard are not the keypad's digits. The keyboard's `1`-`3` and `7`-`9` happen to be 1-3 on the keypads, but `4` is C and `0` is the right keypad's C. Go by position.

## Gamepads

A gamepad that is plugged in works as a keypad: the first is the left keypad, the second the right. It covers the keys games usually use for moving and firing:

| Gamepad | Key |
|---|---|
| D-pad up | 2 |
| D-pad down | 8 |
| D-pad left | 4 |
| D-pad right | 6 |
| A | 5 |
| B | 0 |
| X | 1 |
| Y | 3 |

The keyboard keys still work while a gamepad is plugged in. "Gamepads" in the menu swaps the two pads round. On some pads the four buttons are in other places.

## How the machine reads them (for programmers)

`OUT 2` selects one key, 0-F, with bits 0-3 of the byte sent. The same key is selected on both keypads. EF3 is then asserted while that key is down on the left keypad, and EF4 while it is down on the right one. A program scans the keypads by selecting each key in turn and testing EF3 and EF4 (`B3`/`BN3`, `B4`/`BN4`). Nothing is read with `INP`.

In the ROM's interpreter, `4XFY` reads a key and `4X7Y` / `4X8Y` wait for one (with a beep). VA chooses the keypad: 0 for the left, 1 for the right.

## In the ROM and the cartridges

- **Screen saver (kaleidoscope):** only the right keypad matters. Holding any of its keys switches the picture to a black background with 2-line rows, and it beeps.
- **Test cartridge** (`software/testcart.st4`):
  - It shows both keypads in this layout, the left one blue and the right one red. A key turns green while it is held and plays a note; the right keypad plays an octave higher.
  - Left F (`V`) changes the background colour.
  - Right F (`/`) switches between 3-line and 2-line rows.
  - Right E (`;`) turns the foreground white.
- **Star Swarm** (`software/starswarm.st4`): either keypad works.
  - 4 moves left (`Q` or `U`, D-pad left) and 6 moves right (`E` or `O`, D-pad right).
  - 5 or 0 fires (`W`, `X`, `I` or `,`; gamepad A or B). Fire also starts a game.
- **Planet Patrol** (`software/patrol.st4`): either keypad works.
  - 4 and 6 thrust left and right (`Q`/`E` or `U`/`O`, D-pad left and right). 2 and 8 fly up and down (`2`/`S` or `8`/`K`, D-pad up and down).
  - 5 fires (`W` or `I`, gamepad A) and starts a game. 0 is a smart bomb (`X` or `,`, gamepad B).
