// *******************************************************************************************
// *******************************************************************************************
//
//      Name :      st4_cartridge.c
//      Purpose :   Cartridges : .st4 files (documents/st4format.md)
//      Date :      26th December 2026
//      Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
//
// *******************************************************************************************
// *******************************************************************************************
//
//      A file is a header of 256 bytes, then up to 16 blocks of 4K or more, each of which goes anywhere that a cartridge can be. The
//      whole of it is checked before the one that is in is taken out. (From the first Studio IV emulator's cartridge.c.)
//

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "common_module.h"
#include "storage_module.h"
#include "st4_module.h"

#define VERSION         (1)
#define COUNT_AT        (5)
#define TITLE_AT        (8)
#define TABLE_AT        (0x80)                                                      // 4 bytes for each : its address, its 4Ks, and 0
#define MOST_BLOCKS     (16)
#define MOST_UNITS      (8)
#define UNIT            (4096)

static char where[FS_MAXFILENAMESIZE+1] = "",title[CART_TITLE] = "";

const char *CARWhere(void) { return where; }
const char *CARTitle(void) { return title; }

static bool _Fits(int start,int end) { return (start >= 0x0800 && end <= 0x1FFF) || (start >= 0x8000 && end <= 0xFFFF); }

const char *CARCheckHeader(const uint8_t *h,int32_t fileSize,char *titleOut) {
    if (memcmp(h,"RCA4",4) != 0) return "not a .st4 file";
    if (h[4] != VERSION) return "unknown .st4 version";
    const int blocks = h[COUNT_AT];
    if (blocks < 1 || blocks > MOST_BLOCKS) return "bad number of blocks";
    int units = 0;
    for (int i = 0;i < blocks;i++) {
        const uint8_t *b = h + TABLE_AT + i * 4;
        const int start = (b[0] << 8) | b[1],end = start + b[2] * UNIT - 1;
        if (b[2] < 1 || b[2] > MOST_UNITS) return "bad block size";
        if (!_Fits(start,end)) return "a block is outside cartridge space";
        for (const uint8_t *o = h + TABLE_AT;o < b;o += 4) {
            const int oStart = (o[0] << 8) | o[1];
            if (start <= oStart + o[2] * UNIT - 1 && oStart <= end) return "blocks overlap";
        }
        units += b[2];
    }
    if (fileSize >= 0 && fileSize != CART_HEADER + units * UNIT) return "the file is the wrong length";
    if (titleOut != NULL) { memcpy(titleOut,h + TITLE_AT,CART_TITLE - 1);titleOut[CART_TITLE - 1] = '\0'; }
    return NULL;
}

static void _Remove(void) { MCHClear(0x0800,0x1FFF);MCHClear(0x8000,0xFFFF);where[0] = title[0] = '\0'; }

const char *CARInsertData(const char *name,const uint8_t *data,int32_t size) {
    char newTitle[CART_TITLE];
    if (size < CART_HEADER) return "the file is too short";
    const char *problem = CARCheckHeader(data,size,newTitle);
    if (problem != NULL) return problem;
    char newWhere[sizeof(where)];                                                   // (name may be where)
    snprintf(newWhere,sizeof(newWhere),"%s",name);
    _Remove();
    const uint8_t *from = data + CART_HEADER;
    for (int i = 0;i < data[COUNT_AT];i++) {
        const uint8_t *b = data + TABLE_AT + i * 4;
        const int start = (b[0] << 8) | b[1];
        for (int n = 0;n < b[2] * UNIT;n++) MCHPoke(start + n,*from++);
    }
    strcpy(where,newWhere);
    const char *last = strrchr(where,'/');
    snprintf(title,sizeof(title),"%.32s",(newTitle[0] != '\0') ? newTitle : (last == NULL) ? where : last + 1);
    return NULL;
}

const char *CARInsert(const char *name) {
    if (name[0] == '\0') { _Remove();return NULL; }
    const int32_t h = STGIsAvailable() ? FSOpenMode((char *)name,FSMODE_READ) : -1;
    if (h < 0) return "can't open the file";
    const int32_t size = FSSize(h);
    const char *problem = (size < CART_HEADER) ? "the file is too short" : (size > CART_MOST) ? "the file is too long" : NULL;
    uint8_t *data = (problem == NULL) ? malloc(size) : NULL;
    if (problem == NULL && data == NULL) problem = "there is no memory for it";
    if (problem == NULL && FSRead(h,data,size) != size) problem = "it can't be read";
    FSClose(h);
    if (problem == NULL) problem = CARInsertData(name,data,size);
    free(data);
    return problem;
}
