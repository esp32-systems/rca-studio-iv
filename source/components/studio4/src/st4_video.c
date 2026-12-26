// *******************************************************************************************
// *******************************************************************************************
//
//      Name :      st4_video.c
//      Purpose :   Turning lines into the picture, on core 1
//      Date :      26th December 2026
//      Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
//
// *******************************************************************************************
// *******************************************************************************************
//
//      The machine queues each line as it is sent, then those around them. A task on core 1 makes the display's lines from them.
//      The PC does it at once. A line the same as it was in the last frame isn't drawn.
//
//      It is 128 pixels in a picture of 160 x 240, the rest of which is background. Each is shown 6 x 3, so it is 960 x 720 in the
//      middle of the display : 4 by 3, as a television was. (The queue is from sam-coupe's sam_video.c.)
//

#include <string.h>
#include <stdlib.h>
#include "common_module.h"
#include "display_module.h"
#include "st4_module.h"
#ifndef RUNTIME
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_heap_caps.h"
#endif

#define SCALE_X         (6)
#define SCALE_Y         (3)
#define SIDE            (16)                                                        // Pixels of background each side
#define WIDTH           ((MCH_BYTES * 8 + SIDE * 2) * SCALE_X)
#define LEFT            ((DSP_WIDTH - WIDTH) / 2 * DSP_BYTES_PER_PIXEL)

static volatile bool redraw = true;                                                 // The next frame, all of it
static MCHLINE *seen;                                                               // What is on the display

typedef struct { uint32_t w[3]; } COLOUR;                                           // Four of the display's pixels
static COLOUR fore[8],back[8];                                                      // The background's are darker.

static void *_Allocate(int size) {
    #ifdef RUNTIME
    return calloc(1,size);
    #else
    return heap_caps_calloc(1,size,MALLOC_CAP_8BIT | MALLOC_CAP_SPIRAM);
    #endif
}

static void _MakeColours(void) {
    static const uint16_t rgb[2][8] = {                                             // Black, red, blue, magenta, green, yellow, cyan, white
        { 0x111,0xF44,0x44F,0xF4F,0x4F4,0xFF4,0x4FF,0xFFF },{ 0x000,0xA00,0x00A,0xA0A,0x0A0,0xDD0,0x0DD,0xFFF }
    };
    for (int i = 0;i < 16;i++) {
        const uint32_t v = rgb[i >> 3][i & 7],c = ((v >> 8) * 17 << 16) | (((v >> 4) & 15) * 17 << 8) | (v & 15) * 17;
        *((i & 8) ? &back[i & 7] : &fore[i]) = (COLOUR){ { c | (c << 24),(c >> 8) | (c << 16),(c >> 16) | (c << 8) } };
    }
}

static inline uint32_t *_Background(uint32_t *to,const COLOUR *c,int pixels) {      // In fours
    for (;pixels > 0;pixels -= 4) { *to++ = c->w[0];*to++ = c->w[1];*to++ = c->w[2]; }
    return to;
}

/**
 * @brief      Draw a line, if it isn't what is there already. Two pixels are 12 of the display's, so 9 words.
 */
static void KEEPINRAM(_Do)(const MCHLINE *l) {
    MCHLINE *was = &seen[l->row];
    const bool same = was->control == l->control && memcmp(was->pixels,l->pixels,sizeof(l->pixels)) == 0 && memcmp(was->colours,l->colours,sizeof(l->colours)) == 0;
    if (same && !l->all) return;
    *was = *l;
    uint8_t *buffer = DSPRowBuffer();
    uint32_t *to = (uint32_t *)(buffer + LEFT);
    const COLOUR *b = &back[l->control & VIDEO_BACK];
    if ((l->control & VIDEO_ON) != VIDEO_ON) _Background(to,b,WIDTH);
    else {
        to = _Background(to,b,SIDE * SCALE_X);
        for (int x = 0;x < MCH_BYTES;x++) {
            const COLOUR *two[2] = { b,&fore[(l->control & VIDEO_WHITE) ? 7 : l->colours[x]] };
            const int bits = l->pixels[x];
            for (int i = 7;i > 0;i -= 2,to += 9) {
                const uint32_t *p = two[(bits >> i) & 1]->w,*q = two[(bits >> (i - 1)) & 1]->w;
                to[0] = p[0];to[1] = p[1];to[2] = p[2];to[3] = p[0];
                to[4] = (p[1] & 0xFFFF) | (q[0] << 16);
                to[5] = q[2];to[6] = q[0];to[7] = q[1];to[8] = q[2];
            }
        }
        _Background(to,b,SIDE * SCALE_X);
    }
    DSPRowOutput(buffer,LEFT,WIDTH * DSP_BYTES_PER_PIXEL,l->row * SCALE_Y,SCALE_Y);
}

// *******************************************************************************************
//
//                                          The queue
//
// *******************************************************************************************

#ifdef RUNTIME

static bool _QueueInitialise(void) { return true; }
void VIDLine(const MCHLINE *l) { _Do(l); }
void VIDEnd(void) { }
bool VIDReady(void) { return true; }
void VIDFlush(void) { }

#else

#define JOBS            (256)                                                       // More than a frame, and a power of 2
#define WAKE_AT         (8)                                                         // Waking the task costs more than queueing.
#define VIDEO_CORE      (1)
#define VIDEO_PRIORITY  (3)                                                         // Below the sound's and USB's

static MCHLINE *jobs;
static uint32_t added = 0,taken = 0;                                                // Ever
static bool sleeping = false;
static TaskHandle_t task = NULL;

#define GET(v)      __atomic_load_n(&(v),__ATOMIC_SEQ_CST)
#define SET(v,n)    __atomic_store_n(&(v),n,__ATOMIC_SEQ_CST)

static void KEEPINRAM(_Task)(void *arg) {
    while (true) {
        while (taken != GET(added)) { _Do(&jobs[taken % JOBS]);SET(taken,taken + 1); }
        SET(sleeping,true);                                                         // None : sleep, unless one came just now
        if (taken == GET(added)) ulTaskNotifyTake(pdTRUE,portMAX_DELAY);
        SET(sleeping,false);
    }
}

static void KEEPINRAM(_Wake)(void) { if (GET(sleeping)) xTaskNotifyGive(task); }

void KEEPINRAM(VIDLine)(const MCHLINE *l) {
    if (added - GET(taken) >= JOBS) { _Wake();while (added - GET(taken) >= JOBS) { } }
    memcpy(&jobs[added % JOBS],l,sizeof(MCHLINE));
    SET(added,added + 1);
    if (added - GET(taken) >= WAKE_AT) _Wake();
}

void VIDEnd(void) { _Wake(); }

bool KEEPINRAM(VIDReady)(void) { return GET(taken) == GET(added); }

/**
 * @brief      Wait until everything queued is drawn, as the frame buffer is wanted.
 */
void VIDFlush(void) {
    if (xTaskGetCurrentTaskHandle() == task) return;                                // (It is the drawing that wants it.)
    _Wake();
    while (!VIDReady()) vTaskDelay(1);
}

static bool _QueueInitialise(void) {
    jobs = _Allocate(JOBS * sizeof(MCHLINE));
    if (jobs == NULL) return false;
    xTaskCreatePinnedToCore(_Task,"video",4096,NULL,VIDEO_PRIORITY,&task,VIDEO_CORE);
    DSPSetWait(VIDFlush);
    return true;
}

#endif

bool VIDInitialise(void) {
    seen = _Allocate(MCH_ROWS * sizeof(MCHLINE));
    _MakeColours();
    return seen != NULL && _QueueInitialise();
}

void VIDRedraw(void) { redraw = true; }
bool VIDStart(void) { const bool all = redraw;if (all) redraw = false; return all; }
