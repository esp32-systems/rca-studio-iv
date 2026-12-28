# The tests

`python3 source/tests/studio4/run.py` needs `build/studio4`, and nothing else. It runs on the PC, and GitHub runs it too.

**It has a small ROM of its own**, which does what a cartridge needs. It was written from `hardware.md`, and has nothing of RCA's. With it, these are checked :

- What memory can be written, and the colours' copies.
- Every pixel of a picture, and `OUT 4`.
- The tone's pitch and length, also with turbo.
- Every key of both keypads, from the keyboard, a gamepad and `control.py`.
- Good and bad cartridges.
- The menu, the cartridge list, the settings, and the debugger's stop.
- The test cartridge and the games.
- That the sources make the software's files, if `asl` is there.

**If RCA's ROM is in `build/roms/rca-studio-iv`**, its pattern is checked too, and the software with it. Those are the first emulator's checks.

`make -C source/components/cpu1802/test` : the CDP1802, 3.2 million checks.
