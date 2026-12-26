#!/usr/bin/env python3
# *******************************************************************************************
#
#       Name :      makest4.py
#       Purpose :   Makes a .st4 cartridge file (documents/st4format.md) from binary files.
#       Date :      18th December 2026
#       Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
#
#       makest4.py -o game.st4 [-t title] [-a author] file.bin@0800 [data.bin@8000 ...]
#
#       Each file is padded with $FF to a multiple of 4K and becomes one block, loaded at
#       the address after the @ (hexadecimal). The checks the loader makes are made here too.
#
# *******************************************************************************************
import argparse
import sys

UNIT = 4096
RANGES = [(0x0800, 0x1FFF), (0x8000, 0xFFFF)]                   # Where blocks may go.

def fail(message):
    sys.stderr.write("makest4 : %s\n" % message)
    sys.exit(1)

def text(value, field):
    data = value.encode("ascii")
    if len(data) > 32:
        fail("the %s is over 32 characters" % field)
    return data + bytes(32 - len(data))

def main():
    parser = argparse.ArgumentParser(description="Make a .st4 cartridge file from binaries.")
    parser.add_argument("-o", "--output", required=True, help="the .st4 file to write")
    parser.add_argument("-t", "--title", default="", help="title (up to 32 characters)")
    parser.add_argument("-a", "--author", default="", help="author, year, notes (up to 32)")
    parser.add_argument("blocks", nargs="+", help="file.bin@address (hexadecimal)")
    args = parser.parse_args()
    if len(args.blocks) > 16:
        fail("at most 16 blocks")
    table, data, placed = bytearray(), bytearray(), []
    for spec in args.blocks:
        if "@" not in spec:
            fail("%s : give the address, file@address" % spec)
        name, address = spec.rsplit("@", 1)
        start = int(address, 16)
        content = open(name, "rb").read()
        if len(content) == 0:
            fail("%s is empty" % name)
        units = (len(content) + UNIT - 1) // UNIT
        content += b"\xFF" * (units * UNIT - len(content))
        end = start + units * UNIT - 1
        if units > 8 or not any(lo <= start and end <= hi for lo, hi in RANGES):
            fail("%s ($%04X-$%04X) is not inside cartridge space ($0800-$1FFF, $8000-$FFFF)" % (name, start, end))
        for s, e, n in placed:
            if start <= e and s <= end:
                fail("%s overlaps %s" % (name, n))
        placed.append((start, end, name))
        table += bytes([start >> 8, start & 0xFF, units, 0])
        data += content
    header = bytearray(b"RCA4") + bytes([1, len(args.blocks), 0, 0])
    header += text(args.title, "title") + text(args.author, "author")
    header += bytes(0x80 - len(header))
    header += table + bytes(64 - len(table))
    header += bytes(256 - len(header))
    open(args.output, "wb").write(header + data)

if __name__ == "__main__":
    main()
