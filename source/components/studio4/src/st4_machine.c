// *******************************************************************************************
// *******************************************************************************************
//
//      Name :      st4_machine.c
//      Purpose :   The Studio IV's memory, ports and time
//      Date :      26th December 2026
//      Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
//
// *******************************************************************************************
// *******************************************************************************************
//
//          0000    The interpreter's ROM, 2K
//          0800    Cartridge, to 1FFF
//          2000    RAM, 2K : the picture is usually the first 1K, and the interpreter's own is from 2700
//          2800    Colour RAM, 1K : a colour for each 8 x 4 pixels. Bits 4 and 5 of the address, the line in those 4, aren't used.
//          2C00    Nothing
//          8000    Cartridge, to FFFF
//
//          OUT 1   The tone. Q turns it on
//          OUT 2   Which key EF3 (the left keypad) and EF4 (the right) are to be
//          OUT 4   The background's colour, and so on
//          OUT 5   Send a line of the picture : 16 bytes from R0, by DMA, which takes 16 cycles
//
//      The video chip only asks for an interrupt, once a frame, for two lines at most. The ROM then sends all the lines itself, each
//      28 cycles after the one before. So a line is drawn when it is sent, and what is around them at the end of the frame.
//
//      Everything reads one 64K array : where there is nothing it has FF. Each colour is kept in all four of its places.
//
//      With turbo the CPU has more cycles in the same frame, so there are two times : cpu1802.totalCycles, from the last reset, and the
//      machine's, which goes on for ever at the real rate. (From the first Studio IV emulator's main.c.)
//

#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include "common_module.h"
#include "st4_module.h"
#ifdef CPU_DEBUGGER
#include "cpu_debugger.h"
#endif
#ifndef RUNTIME
#include "esp_heap_caps.h"
#endif

#define RAM             (0x2000)
#define RAM_SIZE        (0x800)
#define COLOURS         (0x2800)
#define COLOURS_SIZE    (0x400)
#define INTERRUPT       (2 * MCH_LINE)                                              // How long it is asked for
#define MOST_LINES      (MCH_ROWS - MCH_TOP)                                        // That can be seen
#define TURBO_MOST      (64)

static uint8_t *memory;
static uint8_t control = 0,tone = 0;                                                // The last OUT 4, and OUT 1
static int lines = 0;                                                               // Sent in this frame
static bool drawing = false,drawAll = false;
static bool isFirst = true;                                                         // No interrupt in the first frame : R1 isn't ready
static uint32_t resets = 0;
static int64_t frameStart = 0;                                                      // The machine's time
static uint64_t cpuStart = 0;                                                       // The CPU's, then
static int rate = 1,turboRate = 1;                                                  // The CPU's cycles in each of the machine's
static bool turbo = false;

int64_t MCHClock(void) { return frameStart; }
int64_t KEEPINRAM(MCHNow)(void) { return frameStart + (int64_t)(cpu1802.totalCycles + cpu1802.elapsed - cpuStart) / rate; }

// *******************************************************************************************
//
//                                          Memory
//
// *******************************************************************************************

static void KEEPINRAM(_WriteColour)(uint16_t a,uint8_t data) {
    a &= ~0x30;
    memory[a] = memory[a + 0x10] = memory[a + 0x20] = memory[a + 0x30] = data & 0x0F;
}

static inline __attribute__((always_inline)) void _Write(uint16_t a,uint8_t data) {
    if ((a & 0xF800) == RAM) memory[a] = data;
    else if ((a & 0xFC00) == COLOURS) _WriteColour(a,data);
}

uint8_t MCHPeek(uint16_t a) { return memory[a]; }
void MCHPoke(uint16_t a,uint8_t data) { if ((a & 0xFC00) == COLOURS) _WriteColour(a,data); else memory[a] = data; }
void MCHClear(uint16_t from,uint16_t to) { memset(memory + from,0xFF,to - from + 1); }

// *******************************************************************************************
//
//                                          The ports
//
// *******************************************************************************************

/**
 * @brief      OUT 5 : a line.
 */
static void KEEPINRAM(_SendLine)(void) {
    uint16_t a = cpu1802.r[0];
    cpu1802.r[0] = a + MCH_BYTES;
    cpu1802.dmaCycles = MCH_BYTES;
    if (lines >= MOST_LINES) return;
    if (drawing) {
        MCHLINE job;
        job.row = MCH_TOP + lines;job.control = control & (VIDEO_BACK | VIDEO_WHITE | VIDEO_ON);job.all = drawAll;
        for (int i = 0;i < MCH_BYTES;i++,a++) {
            job.pixels[i] = memory[a];
            job.colours[i] = memory[COLOURS | (a & (COLOURS_SIZE - 1))] & 7;
        }
        VIDLine(&job);
    }
    lines++;
}

static void KEEPINRAM(_Out)(int port,uint8_t data) {
    switch (port) {
        case 1: tone = data;AUDWrite(SOUND_LATCH,data,MCHNow());break;
        case 2: KEYSelect(data);break;
        case 4: control = data;break;
        case 5: _SendLine();break;
    }
}

// *******************************************************************************************
//
//                                         The CDP1802
//
// *******************************************************************************************

#define CPU_READ(a)         (memory[(uint16_t)(a)])
#define CPU_WRITE(a,d)      _Write(a,d)
#define CPU_INPUT(p)        (0xFF)                                                  // Nothing can be read.
#define CPU_OUTPUT(p,d,a)   _Out(p,d)
#define CPU_SETQ(q)         AUDWrite(SOUND_Q,q,MCHNow())
#include "cpu_execute.h"

#ifdef CPU_DEBUGGER
static void _DebugInfo(int item,const char **name,char *value) {
    static const char *names[] = { "LN","O4","TN","KEY" };
    if (item > 3) return;
    *name = names[item];
    if (item == 0) sprintf(value,"%3d",lines); else sprintf(value,"%02X",(item == 1) ? control : (item == 2) ? tone : KEYSelected());
}
#endif

// *******************************************************************************************
//
//                                    Reset, and a frame
//
// *******************************************************************************************

bool MCHInitialise(void) {
    #ifdef RUNTIME
    memory = malloc(0x10000);
    #else
    memory = heap_caps_malloc(0x10000,MALLOC_CAP_8BIT | MALLOC_CAP_INTERNAL);
    if (memory == NULL) memory = heap_caps_malloc(0x10000,MALLOC_CAP_8BIT | MALLOC_CAP_SPIRAM);
    #endif
    if (memory == NULL) return false;
    MCHClear(0,0xFFFF);
    #ifdef CPU_DEBUGGER
    static const DBGMACHINE machine = { MCHPeek,CPURun,CPUStep,MCHReset,_DebugInfo };
    DBGSetMachine(&machine);
    #endif
    return VIDInitialise();
}

void MCHSetROM(const uint8_t *data) { memcpy(memory,data,ROM_SIZE); }

void MCHReset(void) {
    const int64_t now = MCHNow();                                                   // (It goes on, even if the CPU's starts again.)
    resets++;
    memset(memory + RAM,0,RAM_SIZE + COLOURS_SIZE);
    CPUReset();CPUSetInterrupt(false);
    frameStart = now;cpuStart = 0;
    control = tone = 0;lines = 0;isFirst = true;
    AUDWrite(SOUND_RESET,0,frameStart);
    KEYReset();
    VIDRedraw();
}

void MCHSetTurbo(bool on) { turbo = on;turboRate = 1; }
bool MCHGetTurbo(void) { return turbo; }

/**
 * @brief      After a frame : change turbo's speed for what is left of the time.
 *
 * @param[in]  taken  Microseconds that the frame took
 * @param[in]  most   What it can take
 */
void MCHAdjustTurbo(int taken,int most) {
    if (!turbo || taken <= 0) return;
    int better = turboRate * most / taken;
    if (better > turboRate + 1) better = turboRate + 1;                             // Slowly up, but straight down.
    turboRate = (better < 1) ? 1 : (better > TURBO_MOST) ? TURBO_MOST : better;
}

/**
 * @brief      Run the CPU to a time in the frame. It can take several goes, as the debugger may stop it.
 *
 * @return     false if it was reset on the way, or it is all being closed.
 */
static bool KEEPINRAM(_RunTo)(int cycle) {
    const uint32_t before = resets;
    const uint64_t until = cpuStart + (uint64_t)cycle * rate;
    while (cpu1802.totalCycles < until) {
        #ifdef CPU_DEBUGGER
        DBGExecute(until);
        if (!COMAppRunning()) return false;
        #else
        CPURun(until);
        #endif
        if (resets != before) return false;
    }
    return true;
}

/**
 * @brief      What is around the lines that were sent, and any that aren't sent any more.
 */
static void _DrawRest(void) {
    MCHLINE job;
    memset(&job,0,sizeof(job));
    job.control = control & VIDEO_BACK;job.all = drawAll;
    for (int row = 0;row < MCH_ROWS;row++) {
        if (row == MCH_TOP) row += lines;
        if (row < MCH_ROWS) { job.row = row;VIDLine(&job); }
    }
    VIDEnd();
}

void KEEPINRAM(MCHRunFrame)(bool draw) {
    #ifdef CPU_DEBUGGER
    DBGNewFrame();
    #endif
    const uint64_t before = cpu1802.totalCycles;
    rate = turbo ? turboRate : 1;
    drawing = draw;
    drawAll = draw && VIDStart();
    lines = 0;
    KEYUpdate();
    CPUSetInterrupt(!isFirst);
    isFirst = false;
    if (!_RunTo(INTERRUPT)) return;
    CPUSetInterrupt(false);                                                         // It wasn't wanted
    if (!_RunTo(MCH_FRAME)) return;
    if (draw) _DrawRest();
    frameStart += MCH_FRAME;cpuStart += MCH_FRAME * rate;
    AUDAdvance(frameStart);
    MCHGetStatistics()->cycles += cpu1802.totalCycles - before;
}
