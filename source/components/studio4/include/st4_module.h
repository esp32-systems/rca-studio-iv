// *******************************************************************************************
// *******************************************************************************************
//
//      Name :      st4_module.h
//      Purpose :   The RCA Studio IV, interface
//      Date :      26th December 2026
//      Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
//
// *******************************************************************************************
// *******************************************************************************************

#pragma once

#ifndef RUNTIME
#include "sdkconfig.h"
#endif
#include <stdint.h>
#include <stdbool.h>
#include "cpu1802_module.h"

#define MCH_CLOCK       (3579545)                                                   // The crystal
#define MCH_CLOCKS      (8)                                                         // of which a machine cycle has 8
#define MCH_LINE        (28)                                                        // Machine cycles in a line
#define MCH_LINES       (262)                                                       // Lines in a frame
#define MCH_FRAME       (MCH_LINE * MCH_LINES)                                      // 7336 machine cycles : 61Hz
#define MCH_FRAME_US    ((int)((int64_t)MCH_FRAME * MCH_CLOCKS * 1000000 / MCH_CLOCK))
#define MCH_ROWS        (240)                                                       // Lines of the picture, with its borders
#define MCH_TOP         (24)                                                        // of which these are above the first that is sent
#define MCH_BYTES       (16)                                                        // In a line : 128 pixels
#define MCH_NORMAL      (100)                                                       // Speeds are percentages
#define MCH_MAX_SPEED   (1600)
#define MCH_MIN_SPEED   (25)
#define ROM_SIZE        (0x800)
#define ROM_DIRECTORY   "rca-studio-iv"

//
//      A line to be drawn. OUT 4 : bits 0-2 are the background, bit 3 makes the foreground white, and bits 4 and 5 turn it on.
//
#define VIDEO_BACK      (0x07)
#define VIDEO_WHITE     (0x08)
#define VIDEO_ON        (0x30)
#define VIDEO_THREE     (0x40)                                                      // (Only the ROM looks at it : each row is sent 3 times.)
typedef struct {
    uint8_t row;                                                                    // 0-239
    uint8_t control;                                                                // OUT 4's. Without VIDEO_ON it is all background.
    bool all;                                                                       // Draw it even if it is the same
    uint8_t pixels[MCH_BYTES];                                                      // Bit 7 is on the left.
    uint8_t colours[MCH_BYTES];                                                     // Of each byte : bit 0 red, 1 blue, 2 green
} MCHLINE;

typedef struct {
    uint64_t cycles,busy;                                                           // Machine cycles, and microseconds
    uint32_t frames,drawn;
} MCHSTATISTICS;

//      st4_machine.c
bool MCHInitialise(void);                                                           // false if there isn't enough memory
void MCHSetROM(const uint8_t *data);                                                // Before MCHReset()
void MCHReset(void);                                                                // Turn it off, and on
void MCHSetTurbo(bool on);                                                          // The CPU has all the time there is
bool MCHGetTurbo(void);
void MCHAdjustTurbo(int taken,int most);                                            // After a frame, microseconds
void MCHRunFrame(bool draw);
int64_t MCHClock(void);                                                             // Machine cycles since the start, at the frame's start
int64_t MCHNow(void);                                                               // and now
uint8_t MCHPeek(uint16_t address);                                                  // As the CPU sees it
void MCHPoke(uint16_t address,uint8_t data);                                        // Any of it, the ROM too
void MCHClear(uint16_t from,uint16_t to);                                           // Nothing is there
//      st4_run.c
bool MCHUpdate(void);                                                               // Run a frame, if it is time for one
void MCHSetSpeed(int percent);                                                      // 0 is flat out
int MCHGetSpeed(void);
void MCHPause(bool on);
bool MCHIsPaused(void);
void MCHRunFrames(uint32_t frames);                                                 // Then pause
uint32_t MCHFramesLeft(void);
void MCHDrawNextFrame(void);
MCHSTATISTICS *MCHGetStatistics(void);
//      st4_video.c
bool VIDInitialise(void);
bool VIDReady(void);                                                                // The last frame has all been drawn
void VIDFlush(void);                                                                // Wait until it has
void VIDRedraw(void);                                                               // All of the next
bool VIDStart(void);                                                                // A frame : true if all of it is to be drawn
void VIDLine(const MCHLINE *l);
void VIDEnd(void);
//      st4_sound.c
enum { SOUND_LATCH,SOUND_Q,SOUND_RESET };                                           // OUT 1 ; Q ; silence
bool AUDInitialise(int sampleRate);
void AUDWrite(int what,uint8_t data,int64_t now);
void AUDAdvance(int64_t now);
void AUDFill(int16_t *stereo,int frames);
void AUDSetOn(int on);                                                              // The menu's "Sound"
int AUDGetOn(void);
//      st4_cartridge.c
#define CART_HEADER     (256)
#define CART_TITLE      (33)
#define CART_MOST       (CART_HEADER + 16 * 8 * 4096)                               // No file is bigger
const char *CARCheckHeader(const uint8_t *header,int32_t fileSize,char *title);     // NULL, or what is wrong. fileSize -1 : it isn't known
const char *CARInsert(const char *name);                                            // On the storage, "" for none. Then the machine is to be reset
const char *CARInsertData(const char *name,const uint8_t *data,int32_t size);       // Or one that has been read
const char *CARWhere(void);                                                         // Its file, or ""
const char *CARTitle(void);
//      st4_keypad.c
enum { PAD_LEFT = 0,PAD_RIGHT = 1,PADS = 2 };
void KEYReset(void);
void KEYUpdate(void);                                                               // Once a frame
void KEYSelect(uint8_t value);                                                      // OUT 2
int KEYSelected(void);
void KEYHold(int pad,uint16_t keys);                                                // From control.py : bit 0 is key 0
bool KEYAddHold(const char *spec);                                                  // -hold L5@1000-2000 : milliseconds. false if it isn't understood
void KEYSetGamepad(int n,uint16_t keys);                                            // What a gamepad has down
void KEYSetSwap(int on);                                                            // The first gamepad is the right keypad
int KEYGetSwap(void);
