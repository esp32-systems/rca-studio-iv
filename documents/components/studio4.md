# components/studio4 : the console

`st4_machine.c` has the memory, the ports and the frame. The CDP1802 is built in it. A 1K page is read through a pointer, and one that can't be written goes to a spare one.

`st4_run.c` keeps it in time : a frame at a time, by the clock, at the speed that was chosen.

## The picture : `st4_video.c`

`OUT 5` sends a line, and takes 16 cycles of the CPU. The line's 16 bytes, its colours and the last `OUT 4` go in a queue to core 1, which makes them pixels, 6 x 3. Where a line goes depends on how many came before it since the interrupt. Lines that a frame doesn't send are drawn as background.

## The sound : `st4_sound.c`

Each change of the tone and of Q goes in a queue to core 1, with its time in clocks.

## The keypads : `st4_keypad.c`

Keys go by where they are on the keyboard. Gamepads, `control.py` and `-hold` press the same 32 keys.

## Cartridges : `st4_cartridge.c`

The file is checked before the old one is taken out. `../st4format.md` has the format.
