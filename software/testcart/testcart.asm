;
; *******************************************************************************************
; *******************************************************************************************
;
;       Name :      testcart.asm
;       Purpose :   Test cartridge : the keypads, the tone, the colours and the OUT 4 modes.
;       Date :      18th December 2026
;       Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
;
;       Assemble with asl (cpu 1802), and make the .st4 with source/scripts/makest4.py, at $0800 :
;       see the Makefile here.
;
; *******************************************************************************************
; *******************************************************************************************
;
;       WHAT IT DOES
;       ============
;
;       The screen shows the two keypads, 4 x 4 keys each, in the layout of the real ones
;       (1 2 3 C / 4 5 6 D / 7 8 9 E / A 0 B F), left keypad on the left. A key is blue
;       (left keypad) or red (right keypad), and green while it is held down. Under them,
;       a bar of the eight colours, black to white.
;
;       A key held plays a note : left keypad 0-E the ROM's scale (C5 up), right keypad an
;       octave higher. F on either keypad, and right E, are silent. Pressing (not holding) :
;
;           Left F      the next background colour (OUT 4 bits 0-2).
;           Right F     rows of 3 lines / 2 lines (OUT 4 bit 6) : the picture's height.
;           Right E     all foreground colours white (OUT 4 bit 3), on / off.
;
; *******************************************************************************************
;
;       HOW IT RUNS
;       ===========
;
;       The ROM finds $AA at $0800 and runs the pseudo code at $0802, which runs the
;       machine code at $0806 (5X0Y : run machine code at I, with R3 as the program
;       counter). That never returns to the interpreter.
;
;       The ROM's interrupt routine keeps running once a frame. It draws the display
;       ($2000-$23FF, by OUT 5 DMA), counts the tone timer and sounds the tone : this sets
;       VC ($27EC, the pitch) and VD ($27ED, frames left) to make a note.
;
;       The interrupt routine uses R0, R1, R2 (the stack), R8, R9, RA and RB : this uses
;       only R3 (its PC), R6, R7 and RC-RF.
;
;       Some 1802 reminders, for reading the code :
;
;           D is the accumulator ; DF the carry (after a subtract, DF = 1 means no borrow).
;           GLO / GHI Rn read the low / high byte of a register into D ; PLO / PHI write it.
;           LDN Rn loads D from M(Rn) ; LDA Rn does the same and adds 1 to Rn ; STR Rn
;           stores D at M(Rn).
;           The ALU instructions without an immediate (ADD, OR, XOR, AND, SD, SM ...) take
;           their other operand from M(R(X)) : X is set with SEX Rn. Here X is normally
;           R2, the stack, and M(R2) is used as a scratch byte ("STR R2" then "ADD").
;           OUT n sends M(R(X)) to port n and adds 1 to R(X).
;           Short branches (BZ, BNZ, BR ...) only reach the same 256 byte page ; the long
;           ones (LBZ, LBNZ, LBR ...) reach anywhere.
;           B3 / BN3 and B4 / BN4 test the EF3 and EF4 inputs : the keypads.
;
; *******************************************************************************************

        cpu     1802

;
;       Register names.
;
r0      equ     0
r1      equ     1
r2      equ     2
r3      equ     3
r4      equ     4
r5      equ     5
r6      equ     6
r7      equ     7
r8      equ     8
r9      equ     9
ra      equ     10
rb      equ     11
rc      equ     12
rd      equ     13
re      equ     14
rf      equ     15

HI      function x,((x)>>8)&0FFh                ; the high and low bytes of an address
LO      function x,(x)&0FFh

; *******************************************************************************************
;
;                                   Memory and constants
;
; *******************************************************************************************

DISPLAY equ     2000h                           ; 128 x 64, 16 bytes a line
COLOUR  equ     2800h                           ; a colour a cell : column bits 0-3, row 6-9
PREV    equ     2400h                           ; the 32 keys' states last time (RAM)
TONE    equ     27ECh                           ; VC : the tone latch value
TIMER   equ     27EDh                           ; VD : frames of tone left
CONTROL equ     27F4h                           ; the OUT 4 value (the interrupt reads bit 6)
PITCHES equ     0481h                           ; the ROM's notes, 15 of them

KEYROW  equ     3                               ; the keys' first row of cells
BARROW  equ     12                              ; the colour bar's row of cells

; *******************************************************************************************
;
;                                       The cartridge
;
; *******************************************************************************************

;
;       The cartridge : the $AA the ROM looks for, then pseudo code : I = $0806, run it.
;
        org     0800h
        db      0AAh,00h                        ; $AA : a cartridge is here
        db      08h,06h                         ; 0806 : I = $0806
        db      50h,00h                         ; 5000 : run the machine code at I

; *******************************************************************************************
;
;       Set up : the display and colour RAM cleared, the keys drawn, the colour bar.
;
; *******************************************************************************************

Start:  sex     r2                              ; X = 2 : the ALU's memory operand is M(R2)
;
;       Clear the display ($2000-$23FF) and then the key states ($2400-$241F) to 0.
;       RF runs from $2000 : the first loop stops when it reaches $2400 (high byte $24),
;       the second goes on from there and stops at $2420 (low byte 32).
;
        ldi     HI(DISPLAY)                     ; RF = $2000
        phi     rf
        ldi     LO(DISPLAY)
        plo     rf
ClearDisplay:
        ldi     0                               ; M(RF) = 0, RF + 1
        str     rf
        inc     rf
        ghi     rf                              ; until RF.1 = $24
        xri     HI(PREV)
        bnz     ClearDisplay
ClearStates:
        ldi     0                               ; M(RF) = 0, RF + 1
        str     rf
        inc     rf
        glo     rf                              ; until RF.0 = 32 (32 keys)
        xri     32
        bnz     ClearStates
;
;       Colour RAM, $2800-$2BFF : all black (0) to start with.
;
        ldi     HI(COLOUR)                      ; RF = $2800
        phi     rf
        ldi     LO(COLOUR)
        plo     rf
ClearColour:
        ldi     0                               ; M(RF) = 0, RF + 1
        str     rf
        inc     rf
        ghi     rf                              ; until RF reaches $2C00
        xri     HI(COLOUR+400h)
        bnz     ClearColour
;
;       The colour bar : two rows of cells, every pixel set, each colour two cells wide.
;       First the pixels : every byte of the 8 lines from cell row BARROW set to $FF.
;
        ldi     HI(DISPLAY+BARROW*4*16)         ; RF : the bar's first line
        phi     rf
        ldi     LO(DISPLAY+BARROW*4*16)
        plo     rf
BarPixels:
        ldi     0FFh                            ; 8 pixels on
        str     rf
        inc     rf
        glo     rf                              ; until the line 2 cell rows on (both are
        xri     LO(DISPLAY+(BARROW+2)*4*16)     ; in the same page, so the low byte will do)
        bnz     BarPixels
;
;       Then the colours : the cell in column c gets colour c / 2, so 0 (black) at the left
;       to 7 (white) at the right. RF walks the first row of cells ; RE (same high byte)
;       is the cell below it, $40 on.
;
        ldi     HI(COLOUR+BARROW*40h)           ; RF, RE.1 : the bar's colour RAM
        phi     rf
        phi     re
        ldi     LO(COLOUR+BARROW*40h)
        plo     rf
BarColours:
        glo     rf                              ; column / 2 : the colour.
        ani     0Fh                             ; (the column is the low 4 bits)
        shr
        str     rf                              ; this row of cells,
        plo     r7                              ; (R7.0 : keep the colour)
        glo     rf                              ; RE : the cell under, $40 on
        adi     40h
        plo     re
        glo     r7
        str     re                              ; and the one under it.
        inc     rf
        glo     rf                              ; until column 16 (the low 4 bits wrap to 0)
        ani     0Fh
        bnz     BarColours
;
;       The keys : each 2 x 2 cells (16 x 8 pixels), every pixel set but the last column
;       and line, with the key's digit (4 x 5) cleared in it. KeyTable gives each key's
;       display address (and colour RAM address, not used here) : 4 bytes a key.
;
        ldi     HI(KeyTable)                    ; RD : the key table
        phi     rd
        ldi     LO(KeyTable)
        plo     rd
        ldi     0
        plo     re                              ; RE.0 : the key, 0-31 (bit 4 : the right keypad)
DrawKey:
        lda     rd                              ; RF : where the key is on the display.
        phi     rf
        lda     rd
        plo     rf
        inc     rd                              ; (its colour RAM address : not needed here)
        inc     rd
;
;       RC : its digit's font, Font + 5 x (key AND 15). 5 x n is worked out as 4 x n + n :
;       n is put in M(R2), then D = n x 4 (two SHLs), and ADD adds M(R2).
;
        glo     re                              ; RC : its digit, Font + 5 x (key AND 15).
        ani     0Fh
        str     r2                              ; M(R2) = n
        shl                                     ; D = 4n
        shl
        add                                     ; D = 5n
        adi     LO(Font)                        ; + the font's address : low byte, then
        plo     rc
        ldi     HI(Font)                        ; the high byte with the carry
        adci    0
        phi     rc
        ldi     0
        phi     re                              ; RE.1 : the line, 0-7
DrawLine:
;
;       Lines 1-5 have a line of the digit (from the font), the others none. (The line
;       count is RE.1 : 0 is the top line, no digit ; 6 and 7 are under the digit.)
;
        ghi     re                              ; lines 1-5 : the digit, else nothing.
        bz      NoDigit
        smi     6                               ; line >= 6 (no borrow) : under the digit
        bdf     NoDigit
        lda     rc                              ; the next line of the digit (RC + 1)
        br      HaveDigit
NoDigit:
        ldi     0
HaveDigit:
        xri     0FFh                            ; left byte : set, but the digit.
        str     rf
        inc     rf
        ldi     0FEh                            ; right byte : set, but the last column.
        str     rf
        ghi     re                              ; the last line : clear.
        xri     7
        bnz     NotLast
        ldi     0                               ; (line 7 : both bytes 0, a gap under it)
        str     rf
        dec     rf
        str     rf
        inc     rf
NotLast:
        glo     rf                              ; the next line : +16 from the left byte,
        adi     15                              ; so +15 from the right one (16 bit add :
        plo     rf                              ; the carry goes into the high byte)
        ghi     rf
        adci    0
        phi     rf
        ghi     re                              ; line + 1, until 8
        adi     1
        phi     re
        xri     8
        bnz     DrawLine
        inc     re                              ; the next key, until all 32
        glo     re
        xri     32
        bnz     DrawKey
;
;       The display on : $70 = display on (bits 4-5), rows of 3 lines (bit 6), black
;       background (bits 0-2), colours from the colour RAM (bit 3 clear). The ROM's
;       interrupt reads bit 6 from its copy at $27F4, so that is written too. OUT 4
;       sends M(R(X)) : X is set to RF (pointing at the copy) for it, then back to R2.
;
        ldi     HI(CONTROL)
        phi     rf
        ldi     LO(CONTROL)
        plo     rf
        ldi     70h
        str     rf
        sex     rf
        out     4
        sex     r2

; *******************************************************************************************
;
;       The main loop, once a frame (or two) : each key read, its colour set, a new press
;       of a function key acted on, and the note of the last key held played.
;
; *******************************************************************************************

MainLoop:
        idl                                     ; wait for the frame interrupt.
        ldi     HI(KeyTable)                    ; RD : the key table again
        phi     rd
        ldi     LO(KeyTable)
        plo     rd
        ldi     0
        plo     re                              ; RE.0 : the key
        phi     rc                              ; RC.1 : the note to play, 0 none
ReadKey:
;
;       Select the key (OUT 2, the low 4 bits) : the same key on both keypads. OUT 2
;       sends M(R2) and adds 1 to R2, so R2 is put back with DEC.
;
        glo     re                              ; OUT 2 : select it.
        ani     0Fh
        str     r2
        out     2
        dec     r2                              ; (OUT moved R2 on)
;
;       Keys 0-15 are the left keypad (EF3), 16-31 the right (EF4). EFn is asserted
;       while the key is down : B3 / B4 branch then. RC.0 = 1 for down.
;
        ldi     0
        plo     rc                              ; RC.0 : 1 if it is down
        glo     re
        ani     10h
        bnz     RightPad
        bn3     KeyRead                         ; left keypad : EF3
        br      KeyDown
RightPad:
        bn4     KeyRead                         ; right keypad : EF4
KeyDown:
        ldi     1
        plo     rc
KeyRead:
;
;       Compare with last time ($2400 + key) : only a new press works the function keys.
;
        ldi     HI(PREV)                        ; RF : its state last time.
        phi     rf
        glo     re
        plo     rf
        glo     rc
        lbz     SaveState                       ; up : nothing to do.
        ldn     rf
        lbnz    SaveState                       ; down then too : not a new press.
        ldi     HI(CONTROL)                     ; a new press : the function keys.
        phi     r6                              ; R6 -> the OUT 4 value at $27F4
        ldi     LO(CONTROL)
        plo     r6
        glo     re
        xri     0Fh
        lbnz     NotLeftF
;
;       Left F : bits 0-2 of the OUT 4 value (the background colour) + 1, the rest kept :
;       ((value + 1) AND 7) OR (value AND $F8).
;
        ldn     r6                              ; left F : the next background colour.
        adi     1
        ani     07h
        str     r2                              ; M(R2) : the new colour
        ldn     r6
        ani     0F8h
        or                                      ; with the other bits
        str     r6
        lbr      SetControl
NotLeftF:
        glo     re
        xri     1Fh
        lbnz     NotRightF
        ldn     r6                              ; right F : 3 or 2 line rows.
        xri     40h                             ; (bit 6 flipped)
        str     r6
        lbr      SetControl
NotRightF:
        glo     re
        xri     1Eh
        lbnz    SaveState
        ldn     r6                              ; right E : white foreground.
        xri     08h                             ; (bit 3 flipped)
        str     r6
SetControl:
        sex     r6                              ; OUT 4 : the new value, from M(R6)
        out     4
        sex     r2
SaveState:
        glo     rc                              ; remember it for next time
        str     rf
;
;       Its colour : green down, else blue (left) or red (right), in its 4 cells.
;       (D is still the state stored just above : LBZ tests it.)
;
        lbz     KeyUp
        ldi     4                               ; down : green
        lbr     KeyColour
KeyUp:
        glo     re
        ani     10h
        lbz     LeftColour
        ldi     1                               ; right keypad : red
        lbr     KeyColour
LeftColour:
        ldi     2                               ; left keypad : blue
KeyColour:
        plo     r7                              ; R7.0 : the colour
        inc     rd                              ; its colour RAM address (the 2nd word of
        inc     rd                              ; its KeyTable entry : RD + 2 ... + 3)
        lda     rd
        phi     rf
        lda     rd
        plo     rf
        glo     r7                              ; the two cells in this row
        str     rf
        inc     rf
        str     rf
        glo     rf                              ; the row of cells under : +$40.
        adi     3Fh                             ; (+$3F : RF is already one cell on)
        plo     rf
        ghi     rf
        adci    0
        phi     rf
        glo     r7                              ; and the two cells there
        str     rf
        inc     rf
        str     rf
;
;       Its note, if it is down (not F, nor right E) : the ROM's pitch table, an octave up
;       on the right. Pitch values are the tone latch's divider, so half the value is twice
;       the frequency : an octave up is a SHR. The note found goes in RC.1 : the last key
;       down in the scan is the one played.
;
        glo     rc
        lbz     NextKey                         ; up : no note
        glo     re
        ani     0Fh
        xri     0Fh
        lbz     NextKey                         ; F on either keypad : no note
        glo     re
        xri     1Eh
        lbz     NextKey                         ; right E : no note
        glo     re                              ; RF : PITCHES + (key AND 15)
        ani     0Fh
        adi     LO(PITCHES)
        plo     rf
        ldi     HI(PITCHES)
        phi     rf
        ldn     rf
        plo     r7                              ; R7.0 : the pitch
        glo     re
        ani     10h
        lbz     LeftNote
        glo     r7                              ; right keypad : half the value, an
        shr                                     ; octave higher
        plo     r7
LeftNote:
        glo     r7
        phi     rc                              ; RC.1 : the note to play
NextKey:
        inc     re                              ; the next key, until all 32
        glo     re
        xri     32
        lbnz    ReadKey
;
;       The note : VC the pitch, VD 3 frames (so it lasts while it is held). The ROM's
;       interrupt sends VC to the tone latch, and sounds it while VD (counted down each
;       frame) is not 0.
;
        ghi     rc
        lbz     MainLoop                        ; no key with a note held
        ldi     HI(TONE)                        ; RF -> VC
        phi     rf
        ldi     LO(TONE)
        plo     rf
        ghi     rc                              ; VC = the pitch
        str     rf
        inc     rf
        ldi     3                               ; VD = 3 frames
        str     rf
        lbr     MainLoop

; *******************************************************************************************
;
;                                           Tables
;
; *******************************************************************************************

;
;       Each key, 0-F left then 0-F right : its display address and colour RAM address.
;       In the layout of the keypads : row 0 is 1 2 3 C, row 1 4 5 6 D, row 2 7 8 9 E,
;       row 3 A 0 B F. A key is 2 x 2 cells (16 x 8 pixels) : the left keypad is columns
;       0-7 (bytes 0-7), the right 8-15 ; the rows of keys start at cell row KEYROW.
;       A cell row is 4 lines of 16 bytes ($40) on the display, and also $40 in colour
;       RAM (the colour RAM keeps a colour for each line of a cell).
;
KEY     macro   pad,row,col
        dw      DISPLAY+(KEYROW+(row)*2)*4*16+(pad)*8+(col)*2
        dw      COLOUR+(KEYROW+(row)*2)*40h+(pad)*8+(col)*2
        endm

KeyTable:
        irp     pad,0,1
        KEY     pad,3,1                         ; 0
        KEY     pad,0,0                         ; 1
        KEY     pad,0,1                         ; 2
        KEY     pad,0,2                         ; 3
        KEY     pad,1,0                         ; 4
        KEY     pad,1,1                         ; 5
        KEY     pad,1,2                         ; 6
        KEY     pad,2,0                         ; 7
        KEY     pad,2,1                         ; 8
        KEY     pad,2,2                         ; 9
        KEY     pad,3,0                         ; A
        KEY     pad,3,2                         ; B
        KEY     pad,0,3                         ; C
        KEY     pad,1,3                         ; D
        KEY     pad,2,3                         ; E
        KEY     pad,3,3                         ; F
        endm
;
;       The digits 0-F, 4 x 5, in the low 4 bits of each line. (They are XORed out of
;       the key's left byte, so they sit in its right half, with 4 pixels of key to
;       their left.)
;
Font:
        db      0Fh,09h,09h,09h,0Fh             ; 0
        db      02h,06h,02h,02h,07h             ; 1
        db      0Fh,01h,0Fh,08h,0Fh             ; 2
        db      0Fh,01h,0Fh,01h,0Fh             ; 3
        db      09h,09h,0Fh,01h,01h             ; 4
        db      0Fh,08h,0Fh,01h,0Fh             ; 5
        db      0Fh,08h,0Fh,09h,0Fh             ; 6
        db      0Fh,01h,02h,04h,04h             ; 7
        db      0Fh,09h,0Fh,09h,0Fh             ; 8
        db      0Fh,09h,0Fh,01h,0Fh             ; 9
        db      0Fh,09h,0Fh,09h,09h             ; A
        db      0Eh,09h,0Eh,09h,0Eh             ; B
        db      0Fh,08h,08h,08h,0Fh             ; C
        db      0Eh,09h,09h,09h,0Eh             ; D
        db      0Fh,08h,0Fh,08h,0Fh             ; E
        db      0Fh,08h,0Fh,08h,08h             ; F
