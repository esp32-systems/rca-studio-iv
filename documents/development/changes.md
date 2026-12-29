# Changes

## 29th December 2026 : version 1.2

- **On the SD card, the ROMs go in `/systems/roms/rca-studio-iv`**, which were in `/roms`. **Everything else is in `/rca-studio-iv`**, which was `/studio4`. Move yours, or it won't find them.
- **A quick tap of Scroll Lock always stops it for the debugger**, and quick taps of the debugger's own keys work too. One that was let go before the debugger looked was missed.
- **The lists of files show everything.** What can't be used here is grey, after the rest.
- **`control.py cores` measures at the real speed.** It was a quarter of it, as the speed is in hundredths here.

## 28th December 2026 : version 1.1

- **Shift-Pause goes to the launcher's menu**, and so does Ctrl-Alt-AltGr with Shift, on a board that has the launcher.
- **The debugger shows memory as separate bytes**, not run together.
- **`control.py` is the same in every one of these emulators.** What is only for this one is in `machine.py`, beside it. All the commands are in `documents/control.md`. Some have changed : `run` takes its frames in decimal. It can `try` a file from the PC, and `shot` takes PNG or PPM.
- **The debugger's keys are the same in every one of these emulators.** Up and Down move its memory, and Escape runs it. They are all in `documents/usage.md`.
- **The debugger's cycles are those since the frame began**, in decimal.

## 26th December 2026 : version 1.0

- The menu, the settings, turbo, `control.py`, the debugger's keys, and starting again with the last cartridge.
- A background that is changed part of the way down a frame is changed there.
- The tests need no ROM : they have a small one of their own.
- Gone : `-cartdir`, and building a cartridge into the board's program. The last cartridge starts instead.
