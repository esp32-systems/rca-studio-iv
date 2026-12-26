// *******************************************************************************************
// *******************************************************************************************
//
//      Name :      st4_sound.c
//      Purpose :   The tone
//      Date :      26th December 2026
//      Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
//
// *******************************************************************************************
// *******************************************************************************************
//
//      A square wave of 3579545 / (32 x (N + 1)) Hz, where N is what was last sent by OUT 1, while Q is set. So half a wave is
//      16 x (N + 1) clocks. The ROM's table of notes is right with that.
//
//      The machine puts each change in a queue with its time, and the sound's own task does it that much later. Times here are in the
//      crystal's clocks. (The queue is from mz-700's mz_sound.c.)
//

#include <stdlib.h>
#include "common_module.h"
#include "st4_module.h"
#ifndef RUNTIME
#include "esp_heap_caps.h"
#endif

#define EVENTS          (4096)                                                      // A power of 2
#define BEHIND_MS       (36)                                                        // More than a frame and a block
#define MOST_MS         (120)                                                       // Any more, and miss some out
#define LEVEL           (6000.0f)

typedef struct { uint32_t time;uint8_t what,data; } EVENT;

static EVENT *events;
static uint32_t in = 0,out = 0;
static uint32_t machineTime = 0;                                                    // How far the machine has got
static uint32_t playTime = 0;                                                       // How far the sound has
static float playPart = 0.0f;                                                       // and part of a clock
static int rate = 48000;
static volatile bool isOn = true;
static uint32_t half = 16,position = 0;                                             // Half a wave, and how far it is in one
static bool q = false,isHigh = false;

#define GET(v)          __atomic_load_n(&(v),__ATOMIC_ACQUIRE)
#define SET(v,n)        __atomic_store_n(&(v),n,__ATOMIC_RELEASE)

void AUDSetOn(int on) { isOn = on != 0; }
int AUDGetOn(void) { return isOn; }

bool AUDInitialise(int sampleRate) {
    #ifdef RUNTIME
    events = malloc(sizeof(EVENT) * EVENTS);
    #else
    events = heap_caps_malloc(sizeof(EVENT) * EVENTS,MALLOC_CAP_SPIRAM);
    #endif
    rate = sampleRate;
    return events != NULL;
}

void KEEPINRAM(AUDWrite)(int what,uint8_t data,int64_t now) {
    if (events == NULL || in - GET(out) >= EVENTS) return;                          // (Full : it is running flat out.)
    events[in % EVENTS] = (EVENT){ (uint32_t)(now * MCH_CLOCKS),what,data };
    SET(in,in + 1);
}

void KEEPINRAM(AUDAdvance)(int64_t now) { SET(machineTime,(uint32_t)(now * MCH_CLOCKS)); }

static void _Do(const EVENT *e) {
    if (e->what == SOUND_Q) q = e->data;
    else {
        half = 16 * (e->data + 1);
        if (e->what == SOUND_RESET) { q = isHigh = false;position = 0; }
    }
}

/**
 * @brief      Some clocks of it : its level, added up.
 */
static float KEEPINRAM(_Run)(uint32_t clocks) {
    int32_t sum = 0;
    if (!q) return 0.0f;
    while (clocks > 0) {
        if (position >= half) { position = 0;isHigh = !isHigh; }
        const uint32_t n = (half - position < clocks) ? half - position : clocks;
        sum += isHigh ? (int32_t)n : -(int32_t)n;
        position += n;clocks -= n;
    }
    return sum * LEVEL;
}

static float KEEPINRAM(_Sample)(uint32_t until) {
    float sum = 0.0f;
    const uint32_t from = playTime;
    while (out != GET(in)) {
        const EVENT *e = &events[out % EVENTS];
        if ((int32_t)(e->time - until) > 0) break;
        if ((int32_t)(e->time - playTime) > 0) { sum += _Run(e->time - playTime);playTime = e->time; }
        _Do(e);
        SET(out,out + 1);
    }
    if (until != playTime) sum += _Run(until - playTime);
    playTime = until;
    return (until == from) ? 0.0f : sum / (until - from);
}

void AUDFill(int16_t *stereo,int frames) {
    static float average = 0.0f;
    const uint32_t now = GET(machineTime);
    const float usual = (float)MCH_CLOCK * BEHIND_MS / 1000;
    int32_t behind = (int32_t)(now - playTime);
    if (behind > MCH_CLOCK / 1000 * MOST_MS || behind < 0 || average == 0.0f) {     // Faster than real, or restarted
        playTime = now - (uint32_t)usual;
        while (out != GET(in) && (int32_t)(events[out % EVENTS].time - playTime) <= 0) { _Do(&events[out % EVENTS]);SET(out,out + 1); }
        behind = usual;average = usual;
    }
    average += ((float)behind - average) * 0.02f;
    float change = (average - usual) * (0.015f / (usual / 2));
    change = (change > 0.015f) ? 0.015f : (change < -0.015f) ? -0.015f : change;
    const float step = (float)MCH_CLOCK / rate * (1.0f + change);
    for (;frames > 0;frames--) {
        playPart += step;
        const uint32_t clocks = playPart;
        playPart -= clocks;
        const bool isRunning = (int32_t)(now - playTime) > (int32_t)clocks;         // (Stopped, or slower than real : the same goes on.)
        const float y = isRunning ? _Sample(playTime + clocks) : _Run(clocks) / clocks;
        const int16_t v = isOn ? y : 0;
        *stereo++ = v;*stereo++ = v;
    }
}
