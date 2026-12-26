# What was tried

On the PC, 26th December 2026. Nobody has listened to it, and no real one was there to compare it with.

## The tests

`python3 source/tests/studio4/run.py` : none is wrong. `development/tests.md` says what they check.

## Against the first emulator

This was made from an earlier one, `rca-studio-iv`, that worked. The two were run together.

- **The CDP1802** : 10 million random instructions, each at least 20,000 times. No difference.
- **The machine** : the ROM's pattern, the test cartridge and both games, four times each, for 12,000 frames (over three minutes), three of the four with random keys. The memory, the time of each frame, and each change of the tone were the same.
- **The picture** : the same, but for one thing. When a program changes the background part of the way down, this one changes it there. The first changed all of that frame.

## Programs

| | |
| --- | --- |
| The ROM's pattern, "kaleidoscope" | Runs, beeps, and changes with a key |
| The test cartridge | Every key, colour and note |
| Star Swarm, Planet Patrol | Start, play, score and sound. Keys were held by a script : nobody played them |

No other Studio IV software is known.

## Not tried

- Making the software's files from its sources, as `asl` isn't on this PC. The files are the first emulator's.
