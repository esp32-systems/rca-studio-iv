# The ROM

The Studio IV needs one. It isn't in the repository, or built in.

## Where it goes

**`/systems/roms/rca-studio-iv/Studio IV V3 PAL.bin` on the SD card.** Make the two directories, and put it there.

- If it is missing, or is the wrong size, the display says so. It starts by itself when it is there.
- Or send it from the PC to a board that is running, even one that is waiting for it : put it in `build/roms/rca-studio-iv`, then `python3 source/scripts/control.py roms`.
- **On the PC** the "SD card" is the `-storage` directory, or the one that you are in, so it is `systems/roms/rca-studio-iv/` in that. If it isn't there, `roms/rca-studio-iv/` beside the program is looked in.

## What is needed

| File | Bytes | What it is | SHA-256 |
| --- | --- | --- | --- |
| `Studio IV V3 PAL.bin` | 2048 | The interpreter, "V3 final 1/1/78" | `4684e51222593fee91586db02d830d9aaf8c8acb93e023b06cc84b9f9e4dff74` |

"PAL" is only what Emma 02, another emulator, called it. Nothing in it is for PAL.

There is also a `Studio IV V3 NTSC.bin`, `6ddcc63e6d506dce7fb25be71713410fb380fcc2632a3d44dd2214bc71783f87`. It is a later change, by Emma 02, to two bytes, and isn't RCA's. It isn't used.

## May it be published?

Nothing was found that says so. It was read from a tape in the Sarnoff Collection, at The College of New Jersey, by Andy Modla. The notes that came with it say which tape it is, and nothing about who may copy it. So it isn't here, and neither is any listing of it.
