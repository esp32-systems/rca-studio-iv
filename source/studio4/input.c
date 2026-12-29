// *******************************************************************************************
// *******************************************************************************************
//
//      Name :      input.c
//      Purpose :   Keys for the emulator itself, gamepads, and starting a cartridge
//      Date :      26th December 2026
//      Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
//
// *******************************************************************************************
// *******************************************************************************************
//
//      Ctrl-Esc        Turn it off and on
//      Ctrl-F12        Turbo
//
//      A gamepad is the keys that games use of a keypad : up 2, down 8, left 4, right 6, and its buttons A 5, B 0, X 1 and Y 3.
//

#include "studio4.h"
#include "st4_module.h"
#include "usb_keycodes.h"
#include "input.h"
#include "menu.h"
#ifdef CPU_DEBUGGER
#include "cpu_debugger.h"
#endif

#define CTRL            (0x11)                                                      // Either
#define DEAD            (64)                                                        // A stick this near its middle is there

static volatile bool resetWanted = false,turboWanted = false;
static const char *problem = "";

static void _KeyChanged(uint8_t code,uint8_t modifiers,bool isDown) {               // (This is in the keyboard's task.)
    if (!isDown || MENKey(code)) return;
    #ifdef CPU_DEBUGGER
    DBGKeyPressed(code);
    #endif
    if (code == KEY_ESC && (modifiers & CTRL)) resetWanted = true;
    if (code == KEY_F12 && (modifiers & CTRL)) turboWanted = true;
}

void INPInitialise(void) { KBDSetKeyHandler(_KeyChanged); }
void INPRestart(void) { MCHReset(); }
const char *INPProblem(void) { return problem; }

bool INPStartFile(const char *name) {
    const char *p = CARInsert(name);
    problem = (p == NULL) ? "" : p;
    if (p != NULL) { LOG("%s : %s",name,p);return false; }
    if (name[0] != '\0') LOG("Cartridge : %s",CARTitle());
    INPRestart();
    return true;
}

static uint16_t _Gamepad(const HIDGAMEPAD *p) {
    if (p == NULL || !p->connected) return 0;
    const int x = (p->dx != 0) ? p->dx * 128 : p->lx,y = (p->dy != 0) ? p->dy * 128 : p->ly;
    return ((y < -DEAD) ? 1 << 2 : 0) | ((y > DEAD) ? 1 << 8 : 0) | ((x < -DEAD) ? 1 << 4 : 0) | ((x > DEAD) ? 1 << 6 : 0) |
           (p->a ? 1 << 5 : 0) | (p->b ? 1 << 0 : 0) | (p->x ? 1 << 1 : 0) | (p->y ? 1 << 3 : 0);
}

void INPUpdate(void) {
    for (int i = 0;i < PADS;i++) KEYSetGamepad(i,_Gamepad(HIDReadGamepad(i)));
    if (turboWanted) { turboWanted = false;MCHSetTurbo(!MCHGetTurbo()); }
    if (resetWanted) { resetWanted = false;INPRestart(); }
}
