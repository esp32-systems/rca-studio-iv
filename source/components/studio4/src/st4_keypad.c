// *******************************************************************************************
// *******************************************************************************************
//
//      Name :      st4_keypad.c
//      Purpose :   The two keypads
//      Date :      26th December 2026
//      Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
//
// *******************************************************************************************
// *******************************************************************************************
//
//      OUT 2 chooses a key, 0 to F. EF3 is then whether that is down on the left keypad, and EF4 on the right.
//
//      Each is a block of the keyboard, by where its keys are and not what is on them, laid out as the real one was :
//
//          Left            Right           Keys
//
//          1 2 3 4         7 8 9 0         1 2 3 C
//          Q W E R         U I O P         4 5 6 D
//          A S D F         J K L ;         7 8 9 E
//          Z X C V         M , . /         A 0 B F
//
//      Gamepads (input.c), control.py and -hold can hold keys as well. (From the first Studio IV emulator's keypad.c.)
//

#include <stdio.h>
#include "common_module.h"
#include "keyboard_module.h"
#include "usb_keycodes.h"
#include "st4_module.h"

#define MOST_HOLDS      (32)

static const uint8_t keyCodes[PADS][16] = {
    { KEY_X,KEY_1,KEY_2,KEY_3,KEY_Q,KEY_W,KEY_E,KEY_A,KEY_S,KEY_D,KEY_Z,KEY_C,KEY_4,KEY_R,KEY_F,KEY_V },
    { KEY_COMMA,KEY_7,KEY_8,KEY_9,KEY_U,KEY_I,KEY_O,KEY_J,KEY_K,KEY_L,KEY_M,KEY_DOT,KEY_0,KEY_P,KEY_SEMICOLON,KEY_SLASH }
};

typedef struct { int pad;uint16_t keys;int64_t from,to; } HOLD;                     // In machine cycles

static HOLD holds[MOST_HOLDS];
static int holdCount = 0;
static int selected = 0;                                                            // The key that OUT 2 chose
static uint16_t down[PADS],held[PADS],gamepad[PADS];                                // Bit 0 is key 0.
static int swap = 0;

static void KEEPINRAM(_SetFlags)(void) {
    CPUSetEF(CPU_EF3,(down[PAD_LEFT] >> selected) & 1);
    CPUSetEF(CPU_EF4,(down[PAD_RIGHT] >> selected) & 1);
}

void KEEPINRAM(KEYSelect)(uint8_t value) { selected = value & 15;_SetFlags(); }
int KEYSelected(void) { return selected; }
void KEYReset(void) { KEYSelect(0); }
void KEYHold(int pad,uint16_t keys) { held[pad] = keys; }
void KEYSetGamepad(int n,uint16_t keys) { gamepad[n] = keys; }
void KEYSetSwap(int on) { swap = on; }
int KEYGetSwap(void) { return swap; }

bool KEYAddHold(const char *spec) {
    char side;
    unsigned key,from,to;
    if (holdCount == MOST_HOLDS || sscanf(spec,"%c%x@%u-%u",&side,&key,&from,&to) != 4) return false;
    side |= 0x20;
    if ((side != 'l' && side != 'r') || key > 15 || to <= from) return false;
    holds[holdCount++] = (HOLD){ (side == 'r') ? PAD_RIGHT : PAD_LEFT,1 << key,(int64_t)from * MCH_CLOCK / MCH_CLOCKS / 1000,(int64_t)to * MCH_CLOCK / MCH_CLOCKS / 1000 };
    return true;
}

void KEYUpdate(void) {
    const int64_t now = MCHClock();
    for (int pad = 0;pad < PADS;pad++) {
        uint16_t keys = held[pad] | gamepad[pad ^ swap];
        for (int i = 0;i < 16;i++) if (KBDIsUSBKeyDown(keyCodes[pad][i])) keys |= 1 << i;
        for (int i = 0;i < holdCount;i++) if (holds[i].pad == pad && now >= holds[i].from && now < holds[i].to) keys |= holds[i].keys;
        down[pad] = keys;
    }
    _SetFlags();
}
