#!/usr/bin/env python3
# *******************************************************************************************
#
#       Name :      maketerrain.py
#       Purpose :   Makes terrain.inc for Planet Patrol : the mountains along the bottom of
#                   the 512 pixel wide world, as 8 pre-shifted copies, ready to copy straight
#                   to the display.
#       Date :      18th December 2026
#       Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
#
#       python3 maketerrain.py terrain.inc
#
# *******************************************************************************************
#
#       The mountains are 8 lines high : a height (0-7) for each of the 512 columns, drawn
#       as an outline (a pixel at each column's height, joined up and down to the next
#       column's so the line has no gaps).
#
#       The game shows 128 columns from the camera's x, CAMX. Display byte k of a line is
#       world columns CAMX + 8k ... CAMX + 8k + 7. So copy s (s = CAMX AND 7) holds, for
#       each line, 80 bytes : byte j is world columns 8j + s ... 8j + s + 7 (wrapping at
#       512). The game copies 16 of them from byte CAMX / 8. 64 bytes cover the world ;
#       the 16 more (80) save it wrapping in the middle of a copy.
#
#       Layout : copy s, line l starts at Terrain + (s x 8 + l) x 80. 8 x 8 x 80 = 5120
#       bytes.
#
# *******************************************************************************************
import sys

WIDTH = 512
LINES = 8
BYTES = 80

#
#       The heights : a row of peaks and valleys (fixed, so the world is the same every
#       time), straight slopes between them.
#
points = [(0, 1), (30, 6), (52, 2), (70, 4), (96, 0), (120, 5), (140, 7), (160, 3), (190, 1),
          (215, 6), (230, 4), (250, 7), (275, 2), (300, 0), (330, 4), (350, 3), (372, 7),
          (400, 2), (425, 5), (445, 1), (470, 6), (495, 3), (512, 1)]
height = [0] * WIDTH
for (x0, h0), (x1, h1) in zip(points, points[1:]):
    for x in range(x0, x1):
        height[x] = round(h0 + (h1 - h0) * (x - x0) / (x1 - x0))

#
#       The picture : pixel[line][column], line 0 at the top (height 7), line 7 the bottom.
#
pixel = [[0] * WIDTH for _ in range(LINES)]
for x in range(WIDTH):
    here, after = height[x], height[(x + 1) % WIDTH]
    for h in range(min(here, after), max(here, after) + 1) if after != here else [here]:
        if h == here or (h != after):                   # join down / up towards the next
            pixel[7 - h][x] = 1

def byte(line, first):
    value = 0
    for b in range(8):
        value = value * 2 + pixel[line][(first + b) % WIDTH]
    return value

out = open(sys.argv[1], "w")
out.write(";\n;       terrain.inc : made by maketerrain.py. The mountains, 8 shifted copies.\n;\n")
out.write("Terrain:\n")
for s in range(8):
    for line in range(LINES):
        data = [byte(line, 8 * j + s) for j in range(BYTES)]
        out.write(";       copy %d, line %d\n" % (s, line))
        for i in range(0, BYTES, 16):
            out.write("        db      " + ",".join("0%02Xh" % v for v in data[i:i + 16]) + "\n")
out.close()
