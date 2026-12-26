# Sources

| Source | |
| --- | --- |
| RCA's ROM, "V3 final 1/1/78" | How the hardware is used. Read from the tape by Andy Modla, https://github.com/ajavamind/rca-studio2 |
| Andy Modla's notes, there | Some of the times |
| Emma 02 | The memory, the ports and the colours. Facts only : none of its code is used |

`hardware.md` has what they said.

## Code from the owner's other projects

| | |
| --- | --- |
| `studio4` | From the first Studio IV emulator, with the shape of `jupiter-ace`'s `ace` |
| `cpu1802` | From `comx-35`. The DMA is the first emulator's |
| `software`, `scripts/makest4.py` | From the first emulator |
| The others | From `jupiter-ace` |

## Code by others

| | |
| --- | --- |
| `display/src/lt8912b.c`, `esp_lcd_lt8912b.h` | Espressif's HDMI bridge driver, Apache 2.0 |
| `common/src/font.c` | From the Neo6502 firmware, MIT |
| `storage/src/usbkey.c` | By Veselin Sladkov and the owner. It has no licence notice |
| TinyUSB, ESP-IDF, esp_codec_dev | Downloaded when building |

**The licence is MIT** (`LICENSE`), with the parts by others in `NOTICE`.
