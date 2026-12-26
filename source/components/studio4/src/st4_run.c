// *******************************************************************************************
// *******************************************************************************************
//
//      Name :      st4_run.c
//      Purpose :   Running the Studio IV in real time, or faster.
//      Date :      26th December 2026
//      Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
//
// *******************************************************************************************
// *******************************************************************************************
//
//      It is 61 frames a second, and the display has 60, so about one a second isn't seen. It isn't slowed to fit, as the tone would
//      change with it. (From the Jupiter Ace's ace_run.c.)
//

#include <stdlib.h>
#include "common_module.h"
#include "sound_module.h"
#include "st4_module.h"
#ifdef CPU_DEBUGGER
#include "cpu_debugger.h"
#endif

#define TURBO_PERCENT   (95)                                                        // Of a frame, for turbo. The rest is USB and so on
#define SEEN_US         (16000)                                                     // Faster than real : drawn this often,
#define LATE_US         (40000)                                                     // and when late, this often

static int wanted = MCH_NORMAL;                                                     // Percent
static bool paused = false,drawNext = false;
static uint32_t framesLeft = 0;                                                     // Paused, but run these first
static uint64_t startTime = 0;                                                      // The next is due at the start,
static int64_t startClock = 0;                                                      // and as long after as the machine's clock is after this
static MCHSTATISTICS statistics;

static void _StartAgain(void) { startTime = COMClockMicroseconds();startClock = MCHClock(); }

void MCHSetSpeed(int percent) {
    wanted = (percent <= 0) ? 0 : (percent > MCH_MAX_SPEED) ? MCH_MAX_SPEED : (percent < MCH_MIN_SPEED) ? MCH_MIN_SPEED : percent;
    _StartAgain();
}
int MCHGetSpeed(void) { return wanted; }

void MCHPause(bool on) { paused = on;framesLeft = 0;_StartAgain(); }
bool MCHIsPaused(void) { return paused; }
void MCHRunFrames(uint32_t frames) { MCHPause(true);framesLeft = frames; }
uint32_t MCHFramesLeft(void) { return framesLeft; }
void MCHDrawNextFrame(void) { drawNext = true;VIDRedraw(); }
MCHSTATISTICS *KEEPINRAM(MCHGetStatistics)(void) { return &statistics; }

/**
 * @brief      Run a frame if it is time for one. Call it all the time.
 */
bool MCHUpdate(void) {
    static uint64_t lastDrawn = 0;
    if (paused && framesLeft == 0) return false;
    const uint64_t now = COMClockMicroseconds();
    const uint32_t frameTime = MCH_FRAME_US;
    bool draw = true;
    const int speed = wanted;
    if (speed != 0) {
        uint64_t due = startTime + (MCHClock() - startClock) * MCH_CLOCKS * 1000000 / MCH_CLOCK * 100 / speed;
        if (now < due) return false;
        if (now - due > frameTime * 10) { _StartAgain();due = now; }                // Far too late : start again from here.
        draw = now - due < frameTime * 100 / speed || now - lastDrawn >= LATE_US;
    }
    if (speed == 0 || speed > MCH_NORMAL) draw = now - lastDrawn >= SEEN_US;
    if (!VIDReady()) draw = false;                                                  // The machine never waits for the picture.
    if (drawNext) { drawNext = false;draw = true; }
    #ifdef CPU_DEBUGGER
    static bool wasShowing = false;                                                 // Don't draw over its screen.
    const bool isShowing = DBGIsShowing();
    if (isShowing) draw = false; else if (wasShowing) VIDRedraw();
    wasShowing = isShowing;
    #endif
    if (draw) { lastDrawn = now;statistics.drawn++; }
    MCHRunFrame(draw);
    statistics.frames++;
    const int taken = COMClockMicroseconds() - now;
    statistics.busy += taken;
    if (speed != 0) MCHAdjustTurbo(taken,(int)frameTime * 100 / speed * TURBO_PERCENT / 100);
    if (framesLeft != 0) framesLeft--;
    return true;
}
