# The hardware

From RCA's ROM, and the notes of Andy Modla and Emma 02. No circuit was seen.

## The hardware, as the ROM uses it

| Item | What the ROM shows |
| --- | --- |
| Clock | 3.579545MHz (the NTSC colour burst crystal) : the tone table gives exact notes with it (below). |
| Reset | R0 = $0000. R4 = $0016 (Decode), R1 = $004F (Interrupt), R2 = $27BF (stack), R5 = $02DC (start up pseudo code). |
| $0000-$07FF | This ROM. |
| $0800, $1000 | Cartridges. One is there when its first byte is $AA ; its pseudo code starts at +2. $1000 is tried first. Empty space must not read $AA. |
| $2000-$23FF | Display : 128 x 64 pixels, 16 bytes a row, bit 7 on the left. Where the display starts is the word at $27F2/$27F3 (set to $2000), so it can be moved (two buffers). |
| $2700-$27FF | The interpreter's RAM : stack below $27BF, $27E0-$27EF V0-VF, $27F0 IDL / $27F1 SEP R3 (wait for the interrupt), $27F2/3 display address, $27F4 the OUT 4 value, $27F5 rows (64), $27F6/7 I, $27F8 the sprite collision flag, $27F9 the interrupt hook (SEP R1 ; a cartridge can put code here). |
| $2800-$2BFF | Colour RAM : one colour (low 3 bits) for each 8 x 4 pixel cell, 16 x 16 cells. The ROM writes the colour for all 4 lines of a cell, at the same offset as the display bytes ($2800 + row x 16 + column). Emma 02 keeps only 256 cells : address bits 0-3 (column) and 6-9 (cell row), the 4 lines of a cell share one. Both read the same for this ROM. |
| OUT 1 | Tone latch : M(R(X)). Frequency = 3579545 / (32 x (N + 1)) Hz. The pitch table ($0481) is $D5, $BD, $A9, $9F... = 523, 587, 657, 698 Hz... (C5, D5, E5, F5...). |
| Q | Tone on / off. The interrupt sets Q while VC (the tone) and VD (its timer, frames) are both non zero. |
| OUT 2 | Keypad select : M(R(X)), bits 0-3 pick one of 16 keys. |
| EF3, EF4 | Left and right keypad : low while the selected key is down. |
| OUT 4 | Video control : M(R(X)). Bits 0-2 background colour, bit 3 all foreground white, bits 4-5 both set = display on, bit 6 set = each row on 3 lines (192 lines), clear = 2 lines (128 lines). The ROM keeps the value at $27F4 and the interrupt reads bit 6 from there. |
| OUT 5 | One line of DMA : the video chip takes 16 bytes from R0 (R0 += 16, 16 machine cycles) and shows them, with their colours, as the next scan line. The data byte M(R(X)) is not used (X = R1, it skips a $00). |
| Interrupt | Once a frame, from the video chip. The routine issues the OUT 5s itself, 28 machine cycles apart (one scan line), 64 rows x 2 or 3. It then counts VD, VE, VF down, sends VC to the tone latch and sets or clears Q. |
| Not used | INP, OUT 3, OUT 6, OUT 7, EF1, EF2. (Emma 02 lists OUT 6 as a colour port and OUT 7 / EF2 as a cassette : nothing here uses them.) |

## Timing

- One scan line is 28 machine cycles (224 clocks) : the gap between the interrupt routine's OUT 5s. A 262 line frame is 7336 machine cycles, 61Hz.
- A frame's first interrupt after a reset is missed, so that the ROM can set its registers.
- The first OUT 5 is 29 machine cycles after the interrupt is taken (Andy Modla's figure ; it agrees with the code).
- 192 lines of display take 5376 cycles of the 7336 : the program has about a quarter of the CPU.
- Emma 02 (its "PAL" Studio IV settings) : 262 lines, the interrupt at line 32, the display on lines 34-225.

## Colours

Foreground colour from the colour RAM, background from OUT 4. The index bits are red (1), blue (2), green (4) : 0 black, 1 red, 2 blue, 3 magenta, 4 green, 5 yellow, 6 cyan, 7 white. Emma 02 draws the backgrounds darker than the foregrounds. The screen saver uses background 2, blue.

## The ROM's own language

The ROM is an interpreter, as CHIP-8 is, with its own instructions.

Instructions are two bytes, OXKK ; X and Y (the low nibble of KK) name variables V0-VF at $27E0-$27EF. I is a 16 bit pointer. The routine for O comes from the tables at $00D0 / $00E0 ; 4XNY, 5XNY and 6XKK have tables by N or X at $00A0, $00B0, $00C0.

| Op | Meaning |
| --- | --- |
| 0MMM-3MMM | I = MMMM |
| 4XNY | Arithmetic, logic and shifts on VX, VY (VB the flag) ; 4X7Y / 4X8Y wait for a key (with a beep) ; 4XFY read a key (VA picks the keypad) ; 4XEN draw a sprite (XOR) ; 4XBX jump to I ; 4XDX stop |
| 5XNY | Copies between V and memory at I, compares and jumps to I, blocks of 8 x 4 cells (pixels or colour) ; 5X0Y runs machine code at I |
| 6XKK | Calls to $10KK, $11KK, $06KK, $07KK, $08KK (66 / 67 : the ROM library), I = I + KK, I to / from RAM, jumps, push / pop I, return, 6DKK play a tune of KK notes from I, 6E / 6F OUT 4 |
| 7XKK | VX = VX + KK |
| 8XMM / 9XMM | Jump in the page when VX is zero / not zero |
| AXKK / BXKK | Jump to I when VX = KK / VX <> KK |
| CXKK | VX = random AND KK |
| DXMM / EXMM | Store VX at $27MM / load VX from $27MM |
| FXKK | VX = KK |

## What a cartridge can use

- It starts `AA 00`, and then has the ROM's own instructions. `1006 5000` at `$1000`, or `0806 5000` at `$0800`, runs machine code straight after it, with R3 the program counter and X = 2.
- The interrupt routine uses R0, R1, R2 (the stack, below `$27BF`), and R8 to RB.
- `$27EC` is the tone, and `$27ED` how many frames of it are left. `$27EE` and `$27EF` count down to 0, one each frame.
- `$27F2` and `$27F3` are where the picture is, and `$27F4` is a copy of what was last sent to `OUT 4`.
