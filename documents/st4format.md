# The .st4 cartridge format

A .st4 file holds a cartridge : one or more blocks of ROM, each a multiple of 4K, each loaded at any address in the space a cartridge may use ($0800-$1FFF and $8000-$FFFF). The emulator's own format (not RCA's : no Studio IV cartridge was made). Numbers in the header are big endian, as on the 1802.

## Where blocks may go

| Range | Use | Blocks |
| --- | --- | --- |
| $0000-$07FF | Interpreter ROM | Never |
| $0800-$1FFF | Cartridge ROM ($0800 and $1000 are where the ROM looks for one) | Allowed |
| $2000-$27FF | RAM : the display ($2000-$23FF), RAM ($2400-$26FF), the interpreter's RAM ($2700-$27FF) | Never |
| $2800-$2BFF | Colour RAM | Never |
| $2C00-$7FFF | Reserved | Never |
| $8000-$FFFF | Cartridge ROM | Allowed |

A block may start at any address, as long as all of it is inside one allowed range : address + size - 1 must not pass $1FFF (in the first range) or $FFFF (in the second). So a 4K block fits at $0800-$1000 in the first range, and anywhere from $8000 to $F000 in the second ; the second holds up to 32K (8 units). Blocks must not overlap.

## The file

| Offset | Size | Contents |
| --- | --- | --- |
| $00 | 4 | "RCA4" (ASCII) |
| $04 | 1 | Format version : 1 |
| $05 | 1 | Number of blocks, 1-16 |
| $06 | 2 | 0 (reserved) |
| $08 | 32 | Title, ASCII, padded with zeros : shown in the cartridge list (the file name is used when it is empty) |
| $28 | 32 | Author, year, notes, ASCII, padded with zeros |
| $48 | 56 | 0 (reserved) |
| $80 | 64 | The block table : 16 entries of 4 bytes, the first "number of blocks" used, the rest zero |
| $C0 | 64 | 0 (reserved) |
| $100 | ... | The blocks' data, in table order, nothing between them |

A block table entry :

| Offset | Size | Contents |
| --- | --- | --- |
| 0 | 2 | Load address |
| 2 | 1 | Size in 4K units, 1-8 (one block at most fills $8000-$FFFF) |
| 3 | 1 | 0 (reserved) |

The file is exactly 256 + 4096 x (the sum of the sizes) bytes long.

## Loading

The loader refuses a file (and says why) if : the magic or version is wrong, the number of blocks is 0 or over 16, a size is 0 or over 8, a block is not inside one allowed range, two blocks overlap, or the length is wrong. Reserved bytes are not checked.

Loading a cartridge :

1. Removes the cartridge that was there : all cartridge space reads $FF again.
2. Copies each block to its address. Blocks are ROM : the CPU cannot write to them.
3. Resets the machine. The interpreter then finds the cartridge (its first byte $AA, at $1000 then $0800) and runs it from +2.

Cartridge space no block covers, and the reserved space ($2C00-$7FFF), read $FF and ignore writes. $FF is not $AA, so the ROM finds no cartridge there.

## Making one

`source/scripts/makest4.py` makes a .st4 from binary files :

```
python3 source/scripts/makest4.py -o game.st4 -t "Title" -a "Author 2026" game.bin@0800 data.bin@8000
```

Each file is padded with $FF to a multiple of 4K. A 2K cartridge at $0800 therefore makes a 4K block, $0800-$17FF, and $1000 reads $FF : the ROM passes over it and finds the cartridge at $0800.
