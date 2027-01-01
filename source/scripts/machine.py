#!/usr/bin/env python3
# *******************************************************************************************
# *******************************************************************************************
#
#       Name :      machine.py
#       Purpose :   What belongs to the Studio IV in control.py.
#       Date :      27th December 2026
#       Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
#
# *******************************************************************************************
# *******************************************************************************************
#
#       control.py is the same in every emulator. The settings, and what they do, are at its start.
#
# *******************************************************************************************
# *******************************************************************************************

import time
from control import *

NAME = "the Studio IV"
GREETING = "STUDIO4CONTROL"
ROMS = "rca-studio-iv"
HAS = "try turbo sound network profile regs load"
REGISTERS = ["R{0:X}".format(i) for i in range(16)] + ["D","DF","P","X","T","IE","Q","EF"]
START_DIRECTORY = "/software/rca-studio-iv"
LOAD_AT = None

def Cartridge(link):
    where,title = [ bytes.fromhex(h).decode("latin-1") for h in (link.Command("CART") + " ").split(" ")[:2] ]
    print("{0} : {1}".format(where,title) if where else "There is none in")

#
#       The keypads' keys : L5 is the left one's 5, and RF the right one's F. Those joined with + go together, and :2 holds them for
#       2 seconds.
#
def PressKeypads(link,text):
    names,_,seconds = text.upper().partition(":")
    pads = [ 0,0 ]
    for name in names.split("+"):
        if len(name) != 2 or name[0] not in "LR" or name[1] not in "0123456789ABCDEF": raise ControlError("pad : L0 to LF, and R0 to RF")
        pads["LR".index(name[0])] |= 1 << int(name[1],16)
    for n in (0,1): link.Command("KEYPAD",n,"{0:X}".format(pads[n]))
    end = time.time() + (float(seconds) if seconds else 0.15)
    while time.time() < end:
        time.sleep(min(5,max(0,end - time.time())))
        link.Command("STATUS")                                                  # (Or the board would think that it had gone.)
    for n in (0,1): link.Command("KEYPAD",n,"0")
    time.sleep(0.1)

@Command("cart [name | -]","what cartridge is in, or change it, and restart","media",(0,1))
def Cart(link,storage,words,args):
    if words:
        link.Command("START",*([] if words[0] in ("-","none") else [ Name(words[0]) ]),timeout = 60)
        time.sleep(0.5)
    Cartridge(link)

@Command("start <file | ->","put in a cartridge that is on the storage (- takes it out), and restart","media",words = (1,1))
def StartCommand(link,storage,words,args):
    link.Command("START",*([ Name(words[0]) ] if words[0] != "-" else []),timeout = 60)
    time.sleep(0.5)
    Cartridge(link)

@Command("pad <keys> ...","press the keypads' keys, one after another : L5 is the left one's 5, RF the right one's F. Those joined with + go together, and L5:2 is 2 seconds","input",words = (1,MANY))
def PadCommand(link,storage,words,args):
    for keys in words: PressKeypads(link,keys)

def SpeedName(n): return "Flat out" if n == 0 else "{0} times real speed".format(n / 100)  # (It is in hundredths here)

@Command("cores [seconds] [speed]","what each core is doing (default : 10 seconds, real speed)",words = (0,2))
def CoresCommand(link,storage,words,args):
    Measure(link,float(words[0]) if words else 10,int(float(words[1]) * 100) if len(words) > 1 else 100,True)

@Command("speed [n]","show or set the speed : 0.25 to 16 times, 0 flat out",words = (0,1))
def SpeedCommand(link,storage,words,args):
    n = int(link.Command("SPEED",*["{0:X}".format(int(float(w) * 100)) for w in words]),16)
    print(SpeedName(n))
