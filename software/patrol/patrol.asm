;
; *******************************************************************************************
; *******************************************************************************************
;
;       Name :      patrol.asm
;       Purpose :   Planet Patrol : a side scrolling shooting game for the RCA Studio IV, in
;                   the style of the early 1980s planet defence arcade games.
;       Date :      18th December 2026
;       Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
;
;       Assemble with asl (cpu 1802) ; terrain.inc is made by maketerrain.py ; the .st4
;       (code at $1000 ; the mountains, tables and sprites at $8000) by source/scripts/makest4.py.
;
; *******************************************************************************************
; *******************************************************************************************
;
;       THE GAME
;       ========
;
;       A planet's surface, 512 pixels round (the screen shows 128 of them), scrolls under
;       your ship. Four humanoids stand on the ground. Landers drop in, hunt them down,
;       hover over one, sink onto it and carry it up into the sky : if they reach the top
;       the humanoid is lost and the lander turns into a mutant, which hunts you. Shoot a
;       lander that is carrying one and the humanoid falls safely back to the ground.
;
;       The strip at the top is the scanner : the whole planet, 8 pixels to a dot, with
;       your ship, the landers and mutants and the humanoids on it. The score is at the
;       left ; at the right, ships left and smart bombs left.
;
;       Your ship flies left and right with momentum, up and down, and fires along the
;       way it faces. A smart bomb destroys every enemy on the screen. Clear a wave's
;       landers for a bonus for each humanoid alive (all four come back if none are), an
;       extra smart bomb, and a bigger wave.
;
;           Lander or mutant 150    Humanoid back on the ground 250    Wave bonus 100 each
;
;       Keys (either keypad, or a gamepad) :
;
;           4 / 6   thrust left / right (and face that way)     Q E   U O   D-pad
;           2 / 8   up / down                                   2 S   8 K   D-pad
;           5       fire (hold for repeat)                      W     I     A
;           0       smart bomb                                  X     ,     B
;
;       After power on and after a game, the planet scrolls by with the landers at work :
;       press fire to start.
;
; *******************************************************************************************
;
;       HOW IT RUNS
;       ===========
;
;       The ROM finds $AA at $1000 and runs the pseudo code at $1002 : I = $1006, then 5000,
;       which runs the machine code at $1006 with R3 as its program counter. It never
;       returns to the interpreter. The ROM's interrupt goes on drawing the display (by
;       OUT 5 DMA from $2000), counting VD, VE, VF down and playing the tone (VC, VD).
;
;       The display is set to 2 line rows (OUT 4 bit 6 clear) : 128 scan lines rather
;       than 192. That gives a flat, wide picture, which suits the game, and nearly twice
;       the time for the program : the interrupt's DMA takes 128 x 28 machine cycles a
;       frame, leaving about 3600 of the 7336. A tick (VE) is 3 frames : 20 a second.
;       (Scrolling redraws the mountains and nearly every mover every tick : measured, a
;       busy tick takes a little over 2 frames, so 2 was not enough.)
;
;       Registers. The interrupt routine uses R0, R1, R2 (the stack), R8, R9, RA and RB.
;       The game :
;
;           R2      the stack : X = 2 nearly always, M(R2) the ALU's scratch byte.
;           R3      the program counter.
;           R4      Draw's program counter (SEP R4 : XOR a sprite onto the display).
;           R5      Random's program counter (SEP R5 : D = a random byte).
;           R6      the variables : R6.1 is always $26.
;           R7      a mover's record : R7.1 is always $25.
;           RC      the program counter of the routines the CALL macro calls.
;           RD-RF   scratch.
;
;       Subroutines are 1802 "SEP" subroutines : the routine runs with its own register
;       as the program counter and returns with SEP R3.
;
;       Some 1802 reminders : D is the accumulator, DF the carry (after a subtract DF = 1
;       means no borrow). LDN / LDA / STR load and store through a register (LDA adds 1
;       to it). ADD, SM, SD, XOR, AND, OR ... take their other operand from M(R(X)).
;       Short branches stay in their 256 byte page ; LBR, LBZ ... go anywhere.
;
; *******************************************************************************************
;
;       THE WORLD
;       =========
;
;       World x is 9 bits, 0-511, kept as two bytes (high byte 0 or 1) and always taken
;       AND 511, so the planet wraps round. CAMHI / CAMLO is the world x at the screen's
;       left edge. A thing at world x shows at screen x = (x - camera) AND 511, if that
;       is 120 or less (sprites are 7 or 8 pixels wide ; past 120 they would wrap into
;       the next line of the display).
;
;       The camera keeps the ship 32 pixels from the left when it faces right and 88 when
;       it faces left, moving at most 6 pixels a tick, so turning round slides the view
;       across and gives room to see ahead.
;
;       Delta works out (a - b) AND 511 as a signed number, -256 to 255 : the way to go
;       round the planet from b to a.
;
; *******************************************************************************************
;
;       DRAWING
;       =======
;
;       Lines 0-7   : the score, the scanner, ships and smart bombs. Stored, not XORed.
;       Lines 8-55  : the sky. Everything here is a "mover", drawn with XOR.
;       Lines 56-63 : the mountains, stored : 16 bytes a line copied from one of 8
;                     pre-shifted copies (terrain.inc, at $8000), when the camera moves.
;
;       Each tick, straight after the frame interrupt has shown the picture : the
;       mountains if the camera moved ; the score if it changed ; the scanner's dots that
;       moved (each XORed off where it was and on where it is) ; then each mover is XORed
;       off where it was drawn and at once on where it is now. As the camera moves most
;       ticks, most movers are redrawn most ticks. Then the game moves everything, and
;       last of all works out where on the screen each mover now is (F_ACT, F_X).
;
; *******************************************************************************************

        cpu     1802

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
;                                   Memory, hardware, constants
;
; *******************************************************************************************

DISPLAY equ     2000h                           ; 128 x 64 pixels, 16 bytes a line
COLOUR  equ     2800h                           ; colour RAM : a colour for each 8 x 4 cell
MOVERS  equ     2500h                           ; 16 movers, 16 bytes each : one page
VARS    equ     2600h                           ; the variables
GROUND  equ     DISPLAY+56*16                   ; the mountains : lines 56-63

TONE    equ     27ECh                           ; VC : the tone (pitch)
TICKTIME equ    27EEh                           ; VE : frames to the next tick
CONTROL equ     27F4h                           ; the ROM's copy of the OUT 4 value

TICKFRAMES equ  3                               ; 3 frames a tick : 20 ticks a second
SKYTOP  equ     8                               ; the highest a thing flies (y)
SKYLOW  equ     48                              ; the lowest the ship and landers fly
HUMANY  equ     52                              ; the humanoids stand here (lines 52-55)
CRUISE  equ     20                              ; the height landers hunt at
MAXX    equ     120                             ; the last screen x a sprite is drawn at

;
;       The movers. Each is a 16 byte record at MOVERS + 16 x number.
;
M_SHIP  equ     0                               ; the player's ship
M_SHOT0 equ     1                               ; two laser shots, 1-2
M_ENEMY0 equ    3                               ; five landers / mutants, 3-7
NENEMIES equ    5
M_HUMAN0 equ    8                               ; four humanoids, 8-11
M_BOMB0 equ     12                              ; three enemy bombs, 12-14
M_BOOM  equ     15                              ; an explosion

F_ACT   equ     0                               ; on the screen this tick (worked out last)
F_X     equ     1                               ; screen x (worked out last)
F_Y     equ     2                               ; y : the top line
F_GFX   equ     3                               ; the graphic, G_xxx
F_DACT  equ     4                               ; drawn last tick, and where and as what :
F_DX    equ     5
F_DY    equ     6
F_DGFX  equ     7
F_LIVE  equ     8                               ; 0 : not in use ; else what it is doing :
                                                ;   enemies : 1 hunting, 2 sinking onto a
                                                ;   humanoid, 3 carrying it up, 4 mutant ;
                                                ;   humanoids : 1 on the ground, 2 carried,
                                                ;   3 falling ; others : 1
F_WXHI  equ     9                               ; world x, high byte (0 or 1)
F_WXLO  equ     10                              ; world x, low byte
F_VX    equ     11                              ; speed across (signed) : shots, bombs
F_VY    equ     12                              ; bombs : speed down (signed) ; landers :
                                                ;   the record (low byte) of their humanoid
F_TIME  equ     13                              ; ticks left : shots, bombs, the explosion
F_SX    equ     14                              ; the scanner dot drawn : x + $80 (0 : none)
F_SY    equ     15                              ;   and its line, 0-5

G_SHIPR equ     0                               ; the graphics : indexes into GfxTable
G_SHIPL equ     1
G_SHOT  equ     2
G_LANDER equ    3
G_MUTANT equ    4
G_HUMAN equ     5
G_BOMB  equ     6
G_BOOM  equ     7

S_PLAY  equ     0                               ; STATE : playing,
S_OVER  equ     1                               ;   no game (the attract mode),
S_DEAD  equ     2                               ;   the ship has been hit

;
;       The variables, at VARS ($2600).
;
CAMHI   equ     VARS+00h                        ; the camera : world x of the screen's left
CAMLO   equ     VARS+01h
DCAMHI  equ     VARS+02h                        ; the camera the mountains were drawn for
DCAMLO  equ     VARS+03h
TICK    equ     VARS+04h                        ; counts ticks
SCORE   equ     VARS+05h                        ; 5 digits, the score / 10, a byte a digit ;
                                                ;   then a 0 (VARS+0Ah), its last digit
SCOREDIRTY equ  VARS+0Bh                        ; non zero : redraw score, ships, smart bombs
LIVES   equ     VARS+0Ch                        ; ships left
SMART   equ     VARS+0Dh                        ; smart bombs left
STATE   equ     VARS+0Eh                        ; S_PLAY, S_OVER, S_DEAD
STATETIME equ   VARS+0Fh                        ; ticks left in S_OVER (ignoring fire), S_DEAD
WAVE    equ     VARS+10h                        ; the wave, 0-9
LEFT    equ     VARS+11h                        ; landers still to come this wave
SPAWNTIME equ   VARS+12h                        ; ticks to the next lander
FACING  equ     VARS+13h                        ; 0 the ship faces right, 1 left
SHIPVX  equ     VARS+14h                        ; the ship's speed, -4 to 4 (signed)
RNDHI   equ     VARS+15h                        ; the random number generator
RNDLO   equ     VARS+16h
SHOTDELAY equ   VARS+17h                        ; ticks until the ship can fire again
SMARTHELD equ   VARS+18h                        ; the smart bomb key, last tick
SHIPHI  equ     VARS+19h                        ; the ship's world x and y, kept here for
SHIPLO  equ     VARS+1Ah                        ;   the enemies to find
SHIPY   equ     VARS+1Bh
PENDING equ     VARS+1Ch                        ; points / 10 to add at the end of the tick
TEMPY   equ     VARS+1Dh                        ; scratch
SAVE7   equ     VARS+1Eh                        ; scratch : a saved R7.0
TEMPB   equ     VARS+1Fh                        ; scratch

; *******************************************************************************************
;
;                                           Macros
;
; *******************************************************************************************

VAR     macro   v                               ; R6 -> the variable v. D is lost.
        ldi     LO(v)
        plo     r6
        endm

MOVER   macro   n                               ; R7 -> mover n's record. D is lost.
        ldi     LO(MOVERS+(n)*16)
        plo     r7
        endm

FIELD   macro   f                               ; R7 -> field f of its record (records are
        glo     r7                              ; 16 byte aligned). D is lost ; DF is kept
        ani     0F0h                            ; (ANI, ORI and PLO do not change it).
        ori     f
        plo     r7
        endm

CALL    macro   routine                         ; call a routine with RC as its program
        ldi     HI(routine)                     ; counter (D is lost : the LDIs) ; it
        phi     rc                              ; returns with SEP R3
        ldi     LO(routine)
        plo     rc
        sep     rc
        endm

SOUND   macro   pitch,frames                    ; a sound effect : VC = pitch, VD = frames.
        ldi     HI(TONE)                        ; RF and D are lost.
        phi     rf
        ldi     LO(TONE)
        plo     rf
        ldi     pitch
        str     rf
        inc     rf
        ldi     frames
        str     rf
        endm

;
;       ADDWX : the mover R7 points at moves RE.0 pixels across (signed, -128 to 127) :
;       world x = (world x + RE.0) AND 511. RF.0 and D are lost.
;
;       The 16 bit add needs RE.0 sign extended for the high byte : $FF if it is negative,
;       else 0. With no branch : SHL puts the sign in DF ; $FF + 0 + DF is $FF (DF 0) or
;       $00 (DF 1) ; XOR $FF turns that round.
;
ADDWX   macro
        glo     re                              ; RF.0 : the sign extension, $FF or $00
        shl
        ldi     0FFh
        adci    0
        xri     0FFh
        plo     rf
        glo     re                              ; low byte + RE.0
        str     r2
        FIELD   F_WXLO                          ; (FIELD keeps DF : it is not needed yet)
        ldn     r7
        add
        str     r7
        dec     r7                              ; high byte + extension + carry, AND 1
        glo     rf
        str     r2
        ldn     r7
        adc
        ani     1
        str     r7
        endm

;
;       FONTLINE op : D = line RD.0 (0-4) of the font for the digit at M(R6), loaded with
;       op (LDA or LDN : R6 moves on, or not). RC is loaded first, then the digit, then
;       SEP RC : so D still holds the digit when FontLine starts. Uses RE, RC.
;
FONTLINE macro  op
        ldi     HI(FontLine)
        phi     rc
        ldi     LO(FontLine)
        plo     rc
        op      r6
        sep     rc
        endm

;
;       WXTO r : load the world x of R7's mover into register r (high and low). D is lost.
;
WXTO    macro   r
        FIELD   F_WXHI
        lda     r7
        phi     r
        ldn     r7
        plo     r
        endm

; *******************************************************************************************
;
;                                       The cartridge
;
; *******************************************************************************************

        org     1000h
        db      0AAh,00h                        ; $AA : a cartridge is here
        db      10h,06h                         ; 1006 : I = $1006
        db      50h,00h                         ; 5000 : run the machine code at I (R3 = PC)

; *******************************************************************************************
;
;                                           Start up
;
; *******************************************************************************************

Start:  sex     r2                              ; X = 2 : the stack
        ldi     HI(Draw)                        ; R4 -> Draw
        phi     r4
        ldi     LO(Draw)
        plo     r4
        ldi     HI(Random)                      ; R5 -> Random
        phi     r5
        ldi     LO(Random)
        plo     r5
        ldi     HI(VARS)                        ; R6.1, R7.1 : the variables', movers' pages
        phi     r6
        ldi     HI(MOVERS)
        phi     r7
;
;       Clear $2000-$26FF : the display, the movers, the variables.
;
        ldi     HI(DISPLAY)
        phi     rf
        ldi     LO(DISPLAY)
        plo     rf
ClearRAM:
        ldi     0
        str     rf
        inc     rf
        ghi     rf
        xri     27h
        bnz     ClearRAM
;
;       The colour RAM : each row of cells the colour in ColourRows (64 bytes a row : the
;       colour RAM keeps one for each line of a cell, so all 4 are written).
;
        ldi     HI(COLOUR)
        phi     rf
        ldi     LO(COLOUR)
        plo     rf
        ldi     HI(ColourRows)
        phi     re
        ldi     LO(ColourRows)
        plo     re
ColourRow:
        lda     re                              ; RC.0 : this row's colour
        plo     rc
        ldi     64                              ; RC.1 : 64 bytes
        phi     rc
ColourByte:
        glo     rc
        str     rf
        inc     rf
        ghi     rc
        smi     1
        phi     rc
        bnz     ColourByte
        ghi     rf                              ; until $2C00
        xri     HI(COLOUR+400h)
        bnz     ColourRow
;
;       The scanner's cells (columns 3-12 of cell rows 0-1, $2800-$287F) : yellow.
;
        ldi     HI(COLOUR)
        phi     rf
        ldi     LO(COLOUR)
        plo     rf
ScannerColour:
        glo     rf                              ; the column : 3-12 ?
        ani     0Fh
        smi     3
        bnf     ScannerNext
        smi     10
        bdf     ScannerNext
        ldi     5                               ; yellow
        str     rf
ScannerNext:
        inc     rf
        glo     rf
        xri     80h
        bnz     ScannerColour
;
;       The scanner's frame : lines 0 and 7 across bytes 4-11 ; a pixel each side (byte 3
;       bit 0, byte 12 bit 7) on lines 0-7. The dots go inside it : bytes 4-11, lines 1-6.
;
        ldi     HI(DISPLAY)
        phi     rf
        ldi     4
        plo     rf
ScannerTop:
        ldi     0FFh                            ; line 0
        str     rf
        glo     rf                              ; line 7 : + $70
        adi     70h
        plo     rf
        ldi     0FFh
        str     rf
        glo     rf
        smi     70h-1
        plo     rf
        xri     12
        bnz     ScannerTop
        ldi     3                               ; the sides, lines 0-7
        plo     rf
ScannerSides:
        ldi     01h
        str     rf
        glo     rf
        adi     9
        plo     rf
        ldi     80h
        str     rf
        glo     rf
        adi     16-9
        plo     rf
        xri     80h+3
        bnz     ScannerSides
;
;       The variables that do not start at 0.
;
        VAR     RNDHI                           ; the random numbers' seed (not 0)
        ldi     0ACh
        str     r6
        inc     r6
        ldi     0E1h
        str     r6
        VAR     DCAMHI                          ; mountains never drawn : draw them
        ldi     0FFh
        str     r6
        VAR     STATE                           ; no game : the attract mode
        ldi     S_OVER
        str     r6
        VAR     SCOREDIRTY
        ldi     1
        str     r6
        VAR     LEFT                            ; landers come anyway, for the show
        ldi     6
        str     r6
        VAR     SPAWNTIME
        ldi     30
        str     r6
        VAR     SHIPY                           ; where the mutants chase without a ship
        ldi     28
        str     r6
        CALL    ResetHumans                     ; the four humanoids
;
;       The display on : OUT 4 $30 = display on (bits 4-5), 2 line rows (bit 6 clear),
;       black background. The interrupt reads bit 6 from the copy at $27F4.
;
        ldi     HI(CONTROL)
        phi     rf
        ldi     LO(CONTROL)
        plo     rf
        ldi     30h
        str     rf
        sex     rf
        out     4
        sex     r2

; *******************************************************************************************
;
;                                   The main loop : a tick
;
; *******************************************************************************************

MainLoop:
        ldi     HI(TICKTIME)                    ; wait for VE to reach 0, then set it again
        phi     rf
        ldi     LO(TICKTIME)
        plo     rf
WaitTick:
        ldn     rf
        bnz     WaitTick
        ldi     TICKFRAMES
        str     rf
        VAR     TICK
        ldn     r6
        adi     1
        str     r6
        sep     r5                              ; stir the random numbers

; -------------------------------------------------------------------------------------------
;
;       1. The mountains, if the camera has moved since they were drawn. Copy s = CAMX AND
;       7 ; 16 bytes a line from byte CAMX / 8 of it, 8 lines, to lines 56-63.
;
; -------------------------------------------------------------------------------------------

        VAR     CAMHI                           ; RD : the camera
        lda     r6
        phi     rd
        ldn     r6
        plo     rd
        VAR     DCAMHI                          ; the same as when drawn ?
        ghi     rd
        str     r2
        ldn     r6
        xor
        bnz     GroundDraw
        inc     r6
        glo     rd
        str     r2
        ldn     r6
        xor
        lbz     GroundDone
GroundDraw:
        VAR     DCAMHI                          ; drawn for this camera now
        ghi     rd
        str     r6
        inc     r6
        glo     rd
        str     r6
        glo     rd                              ; RF : the copy for the shift (TerrainCopies)
        ani     7
        shl
        adi     LO(TerrainCopies)
        plo     rf
        ldi     HI(TerrainCopies)
        phi     rf
        lda     rf
        plo     re
        ldn     rf
        plo     rf
        glo     re
        phi     rf
        glo     rd                              ; + CAMX / 8 : (hi AND 1) x 32 + lo / 8
        shr
        shr
        shr
        str     r2
        ghi     rd
        ani     1
        shl
        shl
        shl
        shl
        shl
        or
        str     r2
        glo     rf
        add
        plo     rf
        ghi     rf
        adci    0
        phi     rf
        ldi     HI(GROUND)                      ; RE : line 56 of the display
        phi     re
        ldi     LO(GROUND)
        plo     re
        ldi     8                               ; RC.0 : 8 lines
        plo     rc
GroundLine:
        rept    16                              ; 16 bytes, unrolled : 3 instructions each
        lda     rf
        str     re
        inc     re
        endm
        glo     rf                              ; the next line of the copy : 80 bytes on,
        adi     80-16                           ; and 16 have been read
        plo     rf
        ghi     rf
        adci    0
        phi     rf
        dec     rc
        glo     rc
        lbnz    GroundLine
GroundDone:

; -------------------------------------------------------------------------------------------
;
;       2. The score (6 digits : SCORE then a 0), ships left (byte 14) and smart bombs
;       (byte 15), if they changed : lines 1-5, 3 x 5 digits, two to a byte.
;
; -------------------------------------------------------------------------------------------

        VAR     SCOREDIRTY
        ldn     r6
        lbz     ScoreDone
        ldi     0
        str     r6
        ldi     HI(DISPLAY+16)                  ; RF : line 1, byte 0
        phi     rf
        ldi     LO(DISPLAY+16)
        plo     rf
        ldi     0
        plo     rd                              ; RD.0 : the font line, 0-4
ScoreLine:
        VAR     SCORE
        ldi     3
        phi     rd                              ; RD.1 : 3 bytes
ScoreByte:
        FONTLINE lda                            ; the left digit's line (LDA R6 : the next
        shl                                     ; digit), in the high nibble, in M(R2)
        shl
        shl
        shl
        str     r2
        FONTLINE lda                            ; the right digit's, in the low nibble
        or
        str     rf
        inc     rf
        ghi     rd
        smi     1
        phi     rd
        bnz     ScoreByte
        glo     rf                              ; to byte 14
        adi     11
        plo     rf
        VAR     LIVES                           ; ships left : byte 14, high nibble
        FONTLINE ldn
        shl
        shl
        shl
        shl
        str     rf
        inc     rf
        VAR     SMART                           ; smart bombs : byte 15, high nibble
        FONTLINE ldn
        shl
        shl
        shl
        shl
        str     rf
        inc     rf                              ; the next line, byte 0
        inc     rd
        glo     rd
        xri     5
        lbnz    ScoreLine
ScoreDone:

; -------------------------------------------------------------------------------------------
;
;       3. The scanner : for the ship, the enemies and the humanoids (movers 0, 3-11), the
;       dot where it is now : x = world x / 8 (0-63), line = (y - 8) / 8 (0-5). If that is
;       not the dot drawn (F_SX, F_SY), XOR the old one off and the new one on.
;
; -------------------------------------------------------------------------------------------

        MOVER   0
DotLoop:
        glo     r7                              ; movers 0 and 3-11 only
        ani     0F0h
        lbz     DotThis
        smi     LO(M_ENEMY0*16)
        lbnf    DotNext
        smi     LO((M_BOMB0-M_ENEMY0)*16)
        lbdf    DotNext
DotThis:
        FIELD   F_LIVE                          ; RD : the dot now, RD.0 = x + $80, RD.1 =
        ldn     r7                              ; the line ; or 0, 0 if not in use
        lbz     DotNone
        FIELD   F_WXHI                          ; x / 8 = (hi AND 1) x 32 + lo / 8
        lda     r7
        ani     1
        shl
        shl
        shl
        shl
        shl
        str     r2
        ldn     r7
        shr
        shr
        shr
        or
        ori     80h                             ; + $80 : a dot
        plo     rd
        FIELD   F_Y                             ; (y - 8) / 8, 0 above line 8
        ldn     r7
        smi     8
        bdf     DotLine
        ldi     0
DotLine:
        shr
        shr
        shr
        phi     rd
        br      DotCompare
DotNone:
        ldi     0
        plo     rd
        phi     rd
DotCompare:
        FIELD   F_SX                            ; the same as drawn ?
        ldn     r7
        str     r2
        glo     rd
        xor
        bnz     DotChange
        FIELD   F_SY
        ldn     r7
        str     r2
        ghi     rd
        xor
        lbz     DotNext
DotChange:
        FIELD   F_SX                            ; the old dot off (if there was one)
        lda     r7
        plo     re
        ldn     r7
        phi     re
        glo     re
        ani     80h
        bz      DotOldGone
        CALL    DotXor
DotOldGone:
        FIELD   F_SX                            ; the new one is the one drawn
        glo     rd
        str     r7
        inc     r7
        ghi     rd
        str     r7
        glo     rd                              ; and on (if there is one)
        ani     80h
        bz      DotNext
        glo     rd
        plo     re
        ghi     rd
        phi     re
        CALL    DotXor
DotNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        lbnz    DotLoop                         ; (after mover 15 the low byte is 0)

; -------------------------------------------------------------------------------------------
;
;       4. The movers : each XORed off where it was drawn and at once on where it is ; one
;       that has not moved on the screen is left alone.
;
; -------------------------------------------------------------------------------------------

        MOVER   0
MoverLoop:
        ldn     r7                              ; F_ACT : on the screen now ?
        bz      MoverErase
        FIELD   F_DACT                          ; and drawn last time ?
        ldn     r7
        bz      MoverErase
        ldi     4                               ; F_X, F_Y, F_GFX the same as F_DX ... ?
        plo     rc                              ; RC.0 counts 3, 2, 1
MoverSame:
        dec     rc
        glo     rc
        bz      MoverNext                       ; all three the same : not moved
        glo     r7                              ; R7 -> field 4 - RC.0
        ani     0F0h
        str     r2
        glo     rc
        sdi     4
        or
        plo     r7
        ldn     r7
        str     r2
        glo     r7                              ; and its drawn copy, 4 on
        adi     4
        plo     r7
        ldn     r7
        xor
        bz      MoverSame
MoverErase:
        FIELD   F_DACT                          ; drawn last time : XOR it off
        lda     r7
        bz      MoverDraw
        lda     r7                              ; RD.0 = x, RD.1 = y, D = the graphic
        plo     rd
        lda     r7
        phi     rd
        ldn     r7
        sep     r4
MoverDraw:
        FIELD   F_ACT                           ; on the screen now : XOR it on, and keep
        ldn     r7                              ; where
        bz      MoverOff
        inc     r7
        lda     r7
        plo     rd
        lda     r7
        phi     rd
        ldn     r7
        plo     re
        inc     r7                              ; F_DACT ... F_DGFX
        ldi     1
        str     r7
        inc     r7
        glo     rd
        str     r7
        inc     r7
        ghi     rd
        str     r7
        inc     r7
        glo     re
        str     r7
        sep     r4
        br      MoverNext
MoverOff:
        FIELD   F_DACT
        ldi     0
        str     r7
MoverNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        bnz     MoverLoop

; *******************************************************************************************
;
;                               The game : first, the state
;
; *******************************************************************************************

        VAR     STATE
        ldn     r6
        lbz     Playing
        xri     S_OVER
        lbz     Attract

; -------------------------------------------------------------------------------------------
;
;       S_DEAD : wait, then a new ship, or the end of the game.
;
; -------------------------------------------------------------------------------------------

        VAR     STATETIME
        ldn     r6
        smi     1
        str     r6
        lbnz    Camera
        VAR     LIVES
        ldn     r6
        lbz     GameOver
        MOVER   M_SHIP                          ; the ship back where it was
        FIELD   F_LIVE
        ldi     1
        str     r7
        VAR     SHIPVX
        ldi     0
        str     r6
        VAR     STATE
        ldi     S_PLAY
        str     r6
        lbr     Camera
GameOver:
        VAR     STATE                           ; the attract mode, ignoring fire 2 seconds
        ldi     S_OVER
        str     r6
        inc     r6
        ldi     60
        str     r6
        lbr     Camera

; -------------------------------------------------------------------------------------------
;
;       S_OVER : the attract mode. The planet scrolls by ; fire starts a game.
;
; -------------------------------------------------------------------------------------------

Attract:
        ldi     1                               ; the camera drifts right a pixel a tick
        plo     re
        CALL    MoveCamera
        VAR     CAMLO                           ; no ship : the mutants chase the middle of
        ldn     r6                              ; the screen instead (camera + 60), so they
        adi     60                              ; stay in view
        plo     re
        dec     r6
        ldn     r6
        adci    0
        ani     1
        phi     re
        VAR     SHIPHI
        ghi     re
        str     r6
        inc     r6
        glo     re
        str     r6
        VAR     STATETIME
        ldn     r6
        lbz     AttractKeys
        smi     1
        str     r6
        lbr     Logic
AttractKeys:
        CALL    ReadKeys
        ani     10h                             ; fire ?
        lbz     Logic
;
;       A new game.
;
        VAR     SCORE                           ; score 0
NewScore:
        ldi     0
        str     r6
        inc     r6
        glo     r6
        xri     LO(SCORE+5)
        bnz     NewScore
        VAR     LIVES                           ; 3 ships, 3 smart bombs
        ldi     3
        str     r6
        inc     r6
        str     r6
        inc     r6                              ; (STATE) playing
        ldi     S_PLAY
        str     r6
        VAR     SCOREDIRTY
        ldi     1
        str     r6
        VAR     WAVE                            ; wave 0 : 6 landers
        ldi     0
        str     r6
        inc     r6
        ldi     6
        str     r6
        inc     r6                              ; (SPAWNTIME)
        ldi     40
        str     r6
        inc     r6                              ; (FACING) right
        ldi     0
        str     r6
        inc     r6                              ; (SHIPVX) still
        str     r6
        MOVER   0                               ; every mover out of use
NewMovers:
        FIELD   F_LIVE
        ldi     0
        str     r7
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        bnz     NewMovers
        CALL    ResetHumans
;
;       The ship : 32 pixels in from the camera's left edge, half way up, facing right.
;
        MOVER   M_SHIP
        FIELD   F_LIVE
        ldi     1
        str     r7
        VAR     CAMLO                           ; world x = camera + 32
        ldn     r6
        adi     32
        plo     re
        dec     r6
        ldn     r6
        adci    0
        ani     1
        phi     re
        FIELD   F_WXHI
        ghi     re
        str     r7
        inc     r7
        glo     re
        str     r7
        FIELD   F_Y
        ldi     28
        str     r7
        lbr     ShipDone

; -------------------------------------------------------------------------------------------
;
;       S_PLAY : the keys fly the ship.
;
; -------------------------------------------------------------------------------------------

Playing:
        CALL    ReadKeys                        ; RD.0 : the keys (see ReadKeys)
        plo     rd
        MOVER   M_SHIP
        FIELD   F_Y                             ; R7 -> the ship's y
;
;       Up and down : 2 lines a tick, between SKYTOP and SKYLOW.
;
        glo     rd
        ani     4
        bz      NotUp
        ldn     r7
        smi     SKYTOP+2                        ; y - 2 >= SKYTOP ?
        bdf     UpOk
        ldi     0
UpOk:   adi     SKYTOP                          ; (y - 2, or SKYTOP)
        str     r7
NotUp:
        glo     rd
        ani     8
        lbz     NotDown
        ldn     r7
        adi     2
        plo     re
        smi     SKYLOW+1                        ; past SKYLOW ?
        bnf     DownOk
        ldi     SKYLOW
        plo     re
DownOk: glo     re
        str     r7
NotDown:
;
;       Left and right : face that way and speed up (every other tick, up to 4 pixels a
;       tick). With neither, slow down (every 4th tick).
;
        glo     rd
        ani     1
        lbz     NotLeft
        VAR     FACING
        ldi     1
        str     r6
        VAR     TICK
        ldn     r6
        ani     1
        lbz     ThrustDone
        VAR     SHIPVX
        ldn     r6
        xri     0FCh                            ; already -4 ?
        lbz     ThrustDone
        ldn     r6
        smi     1
        str     r6
        lbr     ThrustDone
NotLeft:
        glo     rd
        ani     2
        bz      NoThrust
        VAR     FACING
        ldi     0
        str     r6
        VAR     TICK
        ldn     r6
        ani     1
        lbz     ThrustDone
        VAR     SHIPVX
        ldn     r6
        xri     4                               ; already 4 ?
        lbz     ThrustDone
        ldn     r6
        adi     1
        str     r6
        lbr     ThrustDone
NoThrust:
        VAR     TICK                            ; slow down : every 4th tick, a step to 0
        ldn     r6
        ani     3
        lbnz    ThrustDone
        VAR     SHIPVX
        ldn     r6
        lbz     ThrustDone
        ani     80h
        bnz     SlowNegative
        ldn     r6
        smi     1
        str     r6
        br      ThrustDone
SlowNegative:
        ldn     r6
        adi     1
        str     r6
ThrustDone:
;
;       Move by the speed, and the graphic for the way it faces.
;
        VAR     SHIPVX
        ldn     r6
        plo     re
        MOVER   M_SHIP
        ADDWX
        VAR     FACING                          ; G_SHIPR (0) or G_SHIPL (1)
        ldn     r6
        plo     re
        FIELD   F_GFX
        glo     re
        str     r7
;
;       Fire : held down, a shot every 5 ticks while one of the two is free. A shot starts
;       at the ship's nose (8 pixels on facing right, 7 back facing left), on its middle
;       line, and goes 8 pixels a tick the way the ship faces, for 12 ticks.
;
        VAR     SHOTDELAY
        ldn     r6
        bz      CanFire
        smi     1
        str     r6
        lbr     SmartKey
CanFire:
        glo     rd
        ani     10h
        lbz     SmartKey
        MOVER   M_SHOT0                         ; a free shot ?
        FIELD   F_LIVE
        ldn     r7
        bz      GotShot
        MOVER   M_SHOT0+1
        FIELD   F_LIVE
        ldn     r7
        lbnz    SmartKey
GotShot:
        ldi     1                               ; F_LIVE
        str     r7
        VAR     SHOTDELAY
        ldi     5
        str     r6
        ghi     r7                              ; RF -> the ship's world x
        phi     rf
        ldi     LO(MOVERS+M_SHIP*16+F_WXHI)
        plo     rf
        FIELD   F_WXHI                          ; the shot's : the same
        lda     rf
        str     r7
        inc     r7
        ldn     rf
        str     r7
        ldi     LO(MOVERS+M_SHIP*16+F_Y)        ; y : the ship's + 2
        plo     rf
        ldn     rf
        adi     2
        plo     re
        FIELD   F_Y
        glo     re
        str     r7
        inc     r7                              ; (F_GFX)
        ldi     G_SHOT
        str     r7
        FIELD   F_TIME
        ldi     12
        str     r7
        VAR     FACING                          ; RE.0 : where from the ship ; M(R2) : the
        ldn     r6                              ; speed
        bnz     ShotLeft
        ldi     8
        plo     re
        ldi     8
        br      ShotSpeed
ShotLeft:
        ldi     0F9h
        plo     re
        ldi     0F8h
ShotSpeed:
        str     r2
        FIELD   F_VX
        ldn     r2
        str     r7
        ADDWX
        SOUND   18h,2                           ; a high "zap"
;
;       Smart bomb : a new press of 0, if there are any left. Every enemy on the screen
;       is destroyed, and every bomb.
;
SmartKey:
        glo     rd                              ; RE.0 : 0 is held now
        ani     20h
        plo     re
        VAR     SMARTHELD                       ; and was it last tick ?
        ldn     r6
        str     r2
        glo     re
        str     r6
        ldn     r2
        lbnz    ShipDone                        ; held then too : not a new press
        glo     re
        lbz     ShipDone
        VAR     SMART
        ldn     r6
        lbz     ShipDone                        ; none left
        smi     1
        str     r6
        VAR     SCOREDIRTY
        ldi     1
        str     r6
        MOVER   M_ENEMY0
SmartLoop:
        FIELD   F_LIVE
        ldn     r7
        bz      SmartNext
        FIELD   F_ACT                           ; on the screen ?
        ldn     r7
        bz      SmartNext
        CALL    KillEnemy
SmartNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_HUMAN0*16)
        bnz     SmartLoop
        MOVER   M_BOMB0                         ; and the bombs
SmartBombs:
        FIELD   F_LIVE
        ldi     0
        str     r7
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_BOOM*16)
        bnz     SmartBombs
        SOUND   0F0h,20                         ; a long low boom
ShipDone:
;
;       Keep the ship's world x and y where the enemies can find them.
;
        MOVER   M_SHIP
        WXTO    re
        VAR     SHIPHI
        ghi     re
        str     r6
        inc     r6
        glo     re
        str     r6
        inc     r6
        FIELD   F_Y
        ldn     r7
        str     r6

; -------------------------------------------------------------------------------------------
;
;       The camera : towards the ship's x less 32 (facing right) or 88 (facing left), at
;       most 6 pixels a tick.
;
; -------------------------------------------------------------------------------------------

Camera:
        VAR     FACING                          ; M(R2) : 32 or 88
        ldn     r6
        bnz     CameraLeft
        ldi     32
        br      CameraOffset
CameraLeft:
        ldi     88
CameraOffset:
        str     r2
        VAR     SHIPLO                          ; RE : the ship's x less that
        ldn     r6
        sm
        plo     re
        dec     r6
        ldn     r6
        smbi    0
        ani     1
        phi     re
        VAR     CAMHI                           ; RF : the camera
        lda     r6
        phi     rf
        ldn     r6
        plo     rf
        CALL    Delta                           ; RD : how far, signed
        glo     rd                              ; -6 to 6 : all the way
        adi     6
        str     r2
        ghi     rd
        adci    0
        lbnz    CameraFar
        ldn     r2
        smi     13
        bdf     CameraFar
        glo     rd
        br      CameraStep
CameraFar:
        ghi     rd                              ; else 6 pixels, one way or the other
        bz      CameraRight
        ldi     0FAh
        br      CameraStep
CameraRight:
        ldi     6
CameraStep:
        plo     re
        CALL    MoveCamera

; *******************************************************************************************
;
;                               Everything else that moves
;
; *******************************************************************************************

Logic:

; -------------------------------------------------------------------------------------------
;
;       The shots : 8 pixels a tick for 12 ticks. One that reaches an enemy destroys it.
;
; -------------------------------------------------------------------------------------------

        MOVER   M_SHOT0
ShotLoop:
        FIELD   F_LIVE
        ldn     r7
        lbz     ShotNext
        FIELD   F_TIME                          ; worn out ?
        ldn     r7
        smi     1
        str     r7
        lbz     ShotKill
        FIELD   F_VX                            ; move it
        ldn     r7
        plo     re
        ADDWX
        VAR     TEMPY                           ; TEMPY : its y
        FIELD   F_Y
        ldn     r7
        str     r6
        WXTO    rf                              ; RF : its world x
        VAR     SAVE7                           ; R7.0 saved : R7 goes through the enemies
        glo     r7
        str     r6
        MOVER   M_ENEMY0
ShotEnemy:
        FIELD   F_LIVE
        ldn     r7
        lbz     ShotEnemyNext
        WXTO    re                              ; RD = enemy x - shot x : -6 to 6 is a hit
        CALL    Delta                           ; (the shot moves 8 a tick : 13 places
        glo     rd                              ;  is more, so it cannot jump over one)
        adi     6
        str     r2
        ghi     rd
        adci    0
        lbnz    ShotEnemyNext
        ldn     r2
        smi     13
        lbdf    ShotEnemyNext
        VAR     TEMPY                           ; shot y - enemy y : 0 to 3 is a hit
        ldn     r6
        str     r2
        FIELD   F_Y
        ldn     r7
        sd
        lbnf    ShotEnemyNext
        smi     4
        lbdf    ShotEnemyNext
        CALL    KillEnemy                       ; a hit
        VAR     SAVE7                           ; back to the shot : it is used up
        ldn     r6
        plo     r7
        lbr     ShotKill
ShotEnemyNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_HUMAN0*16)
        lbnz    ShotEnemy
        VAR     SAVE7                           ; a miss : back to the shot
        ldn     r6
        plo     r7
        lbr     ShotNext
ShotKill:
        FIELD   F_LIVE
        ldi     0
        str     r7
ShotNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_ENEMY0*16)
        lbnz    ShotLoop

; -------------------------------------------------------------------------------------------
;
;       The enemies.
;
; -------------------------------------------------------------------------------------------

        MOVER   M_ENEMY0
EnemyLoop:
        FIELD   F_LIVE
        ldn     r7
        lbz     EnemyNext
        smi     1
        lbz     Hunting
        smi     1
        lbz     Sinking
        smi     1
        lbz     Carrying
        lbr     Mutant
;
;       Hunting : towards CRUISE height ; along towards its humanoid (picking one first
;       if it has none, or if its one is not on the ground) ; over it, it starts to sink.
;
Hunting:
        FIELD   F_Y                             ; y towards CRUISE
        ldn     r7
        smi     CRUISE
        lbz     HuntHeight
        lbdf    HuntUp
        ldn     r7
        adi     1
        str     r7
        br      HuntHeight
HuntUp:
        ldn     r7
        smi     1
        str     r7
HuntHeight:
        FIELD   F_VY                            ; its humanoid : still on the ground ?
        ldn     r7
        lbz     PickHuman
        ori     F_LIVE
        plo     rf
        ghi     r7
        phi     rf
        ldn     rf
        xri     1
        lbz     HaveHuman
;
;       Pick a humanoid on the ground : start at a random one and try all four. If none
;       is on the ground, it becomes a mutant.
;
PickHuman:
        sep     r5                              ; RF : a random one of the four
        ani     3
        shl
        shl
        shl
        shl
        adi     LO(MOVERS+M_HUMAN0*16+F_LIVE)
        plo     rf
        ghi     r7
        phi     rf
        ldi     4                               ; RD.0 : 4 to try
        plo     rd
PickLoop:
        ldn     rf
        xri     1
        bz      Picked
        glo     rf                              ; the next, round from the last to the first
        adi     16
        plo     rf
        xri     LO(MOVERS+M_BOMB0*16+F_LIVE)
        bnz     PickWrap
        ldi     LO(MOVERS+M_HUMAN0*16+F_LIVE)
        plo     rf
PickWrap:
        dec     rd
        glo     rd
        bnz     PickLoop
        lbr     BecomeMutant
Picked:
        FIELD   F_VY                            ; it is this lander's now
        glo     rf
        ani     0F0h
        str     r7
HaveHuman:
        FIELD   F_VY                            ; RE : its world x
        ldn     r7
        ori     F_WXHI
        plo     rf
        ghi     r7
        phi     rf
        lda     rf
        phi     re
        ldn     rf
        plo     re
        WXTO    rf                              ; RF : the lander's
        CALL    Delta                           ; RD : the way to it
        glo     rd                              ; -1 to 1 : over it
        adi     1
        str     r2
        ghi     rd
        adci    0
        bnz     HuntMove
        ldn     r2
        smi     3
        bdf     HuntMove
        FIELD   F_WXHI                          ; right over it, and start sinking
        ghi     re
        str     r7
        inc     r7
        glo     re
        str     r7
        FIELD   F_LIVE
        ldi     2
        str     r7
        lbr     EnemyFire
HuntMove:
        ghi     rd                              ; a pixel towards it
        bz      HuntRight
        ldi     0FFh
        br      HuntStep
HuntRight:
        ldi     1
HuntStep:
        plo     re
        ADDWX
        lbr     EnemyFire
;
;       Sinking onto its humanoid. If that is no longer on the ground, back to hunting.
;       Reaching it (y 48, just above it), it takes it.
;
Sinking:
        FIELD   F_VY
        ldn     r7
        ori     F_LIVE
        plo     rf
        ghi     r7
        phi     rf
        ldn     rf
        xri     1
        bz      SinkOn
        FIELD   F_LIVE
        ldi     1
        str     r7
        lbr     EnemyNext
SinkOn:
        FIELD   F_Y
        ldn     r7
        adi     1
        str     r7
        smi     SKYLOW
        lbnf    EnemyFire
        ldi     2                               ; the humanoid : carried
        str     rf
        FIELD   F_LIVE                          ; the lander : carrying
        ldi     3
        str     r7
        SOUND   50h,10
        lbr     EnemyNext
;
;       Carrying a humanoid up, a line every other tick ; the humanoid under it. At the
;       top, the humanoid is lost and the lander becomes a mutant.
;
Carrying:
        VAR     TICK
        ldn     r6
        ani     1
        bz      CarryHuman
        FIELD   F_Y
        ldn     r7
        smi     1
        str     r7
        smi     SKYTOP+1
        lbnf    CarryTop
CarryHuman:
        FIELD   F_VY                            ; RF -> the humanoid's world x
        ldn     r7
        ori     F_WXHI
        plo     rf
        ghi     r7
        phi     rf
        FIELD   F_WXHI                          ; = the lander's
        lda     r7
        str     rf
        inc     rf
        ldn     r7
        str     rf
        glo     rf                              ; its y = the lander's + 4
        ani     0F0h
        ori     F_Y
        plo     rf
        FIELD   F_Y
        ldn     r7
        adi     4
        str     rf
        lbr     EnemyFire
CarryTop:
        FIELD   F_VY                            ; the humanoid is lost
        ldn     r7
        ori     F_LIVE
        plo     rf
        ghi     r7
        phi     rf
        ldi     0
        str     rf
        SOUND   0C0h,30
BecomeMutant:
        FIELD   F_LIVE
        ldi     4
        str     r7
        FIELD   F_GFX
        ldi     G_MUTANT
        str     r7
        lbr     EnemyNext
;
;       A mutant : 2 pixels a tick towards the ship, a line towards its height, and a
;       random wobble up or down.
;
Mutant:
        VAR     SHIPHI                          ; RE : the ship
        lda     r6
        phi     re
        ldn     r6
        plo     re
        WXTO    rf                              ; RF : the mutant
        CALL    Delta
        sep     r5                              ; 1 or 2 pixels (at random, so that mutants
        ani     1                               ; chasing the same thing do not all sit on
        adi     1                               ; the same spot, where XOR would hide them)
        plo     re
        ghi     rd                              ; towards the ship
        lbz     MutantRight
        glo     re                              ; left : negative
        sdi     0
        lbr     MutantStep
MutantRight:
        glo     re
MutantStep:
        plo     re
        ADDWX
        VAR     SHIPY                           ; towards the ship's height
        ldn     r6
        str     r2
        FIELD   F_Y
        ldn     r7
        sm                                      ; y - ship's y
        bz      MutantWobble
        bdf     MutantUp
        ldn     r7
        adi     1
        br      MutantY
MutantUp:
        ldn     r7
        smi     1
MutantY:
        str     r7
MutantWobble:
        sep     r5                              ; and a wobble : -1 or +1, or nothing
        ani     3
        lbz     MutantKeep
        ani     1
        shl
        smi     1                               ; (1 or 2 : -1 or +1 ... 3 : +1)
        str     r2
        ldn     r7
        add
        plo     re
        smi     SKYTOP                          ; kept within SKYTOP to SKYLOW
        lbnf    MutantKeep
        glo     re
        smi     SKYLOW+1
        bdf     MutantKeep
        glo     re
        str     r7
MutantKeep:
;
;       Fire ? Only on the screen, and only while the ship is playing : now and then
;       (more often in later waves), a bomb towards the ship, if one is free.
;
EnemyFire:
        VAR     STATE
        ldn     r6
        lbnz    EnemyNext
        FIELD   F_ACT
        ldn     r7
        lbz     EnemyNext
        sep     r5                              ; random AND 63 < wave + 2 ?
        ani     63
        str     r2
        VAR     WAVE
        ldn     r6
        adi     2
        sm
        lbnf    EnemyNext
        lbz     EnemyNext
        ldi     LO(MOVERS+M_BOMB0*16+F_LIVE)    ; RF : a free bomb
        plo     rf
        ghi     r7
        phi     rf
FindBomb:
        ldn     rf
        bz      GotBomb
        glo     rf
        adi     16
        plo     rf
        xri     LO(MOVERS+M_BOOM*16+F_LIVE)
        bnz     FindBomb
        lbr     EnemyNext
GotBomb:
        ldi     1                               ; F_LIVE
        str     rf
        VAR     TEMPB                           ; its record, for later
        glo     rf
        ani     0F0h
        str     r6
        glo     rf                              ; world x : the enemy's
        ani     0F0h
        ori     F_WXHI
        plo     rf
        FIELD   F_WXHI
        lda     r7
        str     rf
        inc     rf
        ldn     r7
        str     rf
        glo     rf                              ; y : the enemy's + 2
        ani     0F0h
        ori     F_Y
        plo     rf
        FIELD   F_Y
        ldn     r7
        adi     2
        str     rf
        inc     rf                              ; graphic (F_GFX is F_Y + 1)
        ldi     G_BOMB
        str     rf
        glo     rf                              ; 40 ticks
        ani     0F0h
        ori     F_TIME
        plo     rf
        ldi     40
        str     rf
        VAR     SHIPHI                          ; which way to the ship ?
        lda     r6
        phi     re
        ldn     r6
        plo     re
        WXTO    rf
        CALL    Delta
        VAR     TEMPB                           ; RF -> the bomb's F_VX
        ldn     r6
        ori     F_VX
        plo     rf
        ghi     r7
        phi     rf
        ghi     rd                              ; 2 pixels a tick that way
        bz      BombRight
        ldi     0FEh
        br      BombVX
BombRight:
        ldi     2
BombVX: str     rf
        inc     rf                              ; F_VY : a line a tick towards the ship's
        VAR     SHIPY                           ; height, or none if level with it
        ldn     r6
        str     r2
        FIELD   F_Y
        ldn     r7
        sd                                      ; ship's y - enemy y
        bz      BombVY
        bdf     BombDown
        ldi     0FFh
        br      BombVY
BombDown:
        ldi     1
BombVY: str     rf
        SOUND   40h,2
EnemyNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_HUMAN0*16)
        lbnz    EnemyLoop

; -------------------------------------------------------------------------------------------
;
;       The humanoids : one falling drops a line a tick ; back on the ground, 250 points.
;
; -------------------------------------------------------------------------------------------

        MOVER   M_HUMAN0
HumanLoop:
        FIELD   F_LIVE
        ldn     r7
        xri     3
        lbnz    HumanNext
        FIELD   F_Y
        ldn     r7
        adi     1
        str     r7
        smi     HUMANY
        lbnf    HumanNext
        ldi     HUMANY
        str     r7
        FIELD   F_LIVE
        ldi     1
        str     r7
        VAR     PENDING
        ldn     r6
        adi     25
        str     r6
        SOUND   30h,8
HumanNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_BOMB0*16)
        lbnz    HumanLoop

; -------------------------------------------------------------------------------------------
;
;       The bombs : move by F_VX, F_VY ; gone after F_TIME ticks or out of the sky.
;
; -------------------------------------------------------------------------------------------

        MOVER   M_BOMB0
BombLoop:
        FIELD   F_LIVE
        ldn     r7
        lbz     BombNext
        FIELD   F_TIME
        ldn     r7
        smi     1
        str     r7
        lbz     BombKill
        FIELD   F_VX
        ldn     r7
        plo     re
        ADDWX
        FIELD   F_VY
        ldn     r7
        str     r2
        FIELD   F_Y
        ldn     r7
        add
        str     r7
        smi     SKYTOP
        lbnf    BombKill
        ldn     r7
        smi     HUMANY
        lbdf    BombKill
        lbr     BombNext
BombKill:
        FIELD   F_LIVE
        ldi     0
        str     r7
BombNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_BOOM*16)
        lbnz    BombLoop
;
;       The explosion : for F_TIME ticks.
;
        MOVER   M_BOOM
        FIELD   F_LIVE
        ldn     r7
        bz      BoomDone
        FIELD   F_TIME
        ldn     r7
        smi     1
        str     r7
        bnz     BoomDone
        FIELD   F_LIVE
        ldi     0
        str     r7
BoomDone:

; -------------------------------------------------------------------------------------------
;
;       Has anything hit the ship ? Enemies and bombs, by their world x and y.
;
; -------------------------------------------------------------------------------------------

        VAR     STATE
        ldn     r6
        lbnz    HitDone
        VAR     SHIPHI                          ; RF : the ship
        lda     r6
        phi     rf
        ldn     r6
        plo     rf
        MOVER   M_ENEMY0
HitLoop:
        glo     r7                              ; after the enemies, the bombs ; then done
        ani     0F0h
        xri     LO(MOVERS+M_HUMAN0*16)
        bnz     HitNotHuman
        MOVER   M_BOMB0
HitNotHuman:
        glo     r7
        ani     0F0h
        xri     LO(MOVERS+M_BOOM*16)
        lbz     HitDone
        FIELD   F_LIVE
        ldn     r7
        lbz     HitNext
        WXTO    re                              ; it - the ship : -6 to 7 across ...
        CALL    Delta
        glo     rd
        adi     6
        str     r2
        ghi     rd
        adci    0
        lbnz    HitNext
        ldn     r2
        smi     14
        lbdf    HitNext
        VAR     SHIPY                           ; ... and -3 to 3 up and down
        ldn     r6
        str     r2
        FIELD   F_Y
        ldn     r7
        sm
        adi     3
        smi     7
        lbdf    HitNext
        glo     r7                              ; a hit : a bomb goes, an enemy dies
        ani     0F0h
        smi     LO(MOVERS+M_BOMB0*16)
        bdf     HitBomb
        CALL    KillEnemy
        lbr     PlayerHit
HitBomb:
        FIELD   F_LIVE
        ldi     0
        str     r7
        lbr     PlayerHit
HitNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        lbr     HitLoop
;
;       PlayerHit : the ship explodes, the bombs go, a ship is lost ; S_DEAD for 2 seconds.
;
PlayerHit:
        MOVER   M_SHIP
        FIELD   F_LIVE
        ldi     0
        str     r7
        WXTO    re
        MOVER   M_BOOM
        FIELD   F_LIVE
        ldi     1
        str     r7
        FIELD   F_WXHI
        ghi     re
        str     r7
        inc     r7
        glo     re
        str     r7
        VAR     SHIPY
        ldn     r6
        plo     re
        FIELD   F_Y
        glo     re
        str     r7
        inc     r7
        ldi     G_BOOM
        str     r7
        FIELD   F_TIME
        ldi     20
        str     r7
        MOVER   M_BOMB0
HitBombs:
        FIELD   F_LIVE
        ldi     0
        str     r7
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_BOOM*16)
        bnz     HitBombs
        VAR     LIVES
        ldn     r6
        smi     1
        str     r6
        VAR     SCOREDIRTY
        ldi     1
        str     r6
        VAR     STATE
        ldi     S_DEAD
        str     r6
        inc     r6
        ldi     60
        str     r6
        SOUND   0FFh,45
HitDone:

; -------------------------------------------------------------------------------------------
;
;       New landers : while some are still to come this wave (LEFT), one every SPAWNTIME
;       ticks into a free enemy record, somewhere off the screen. When all have come and
;       gone, the next wave.
;
; -------------------------------------------------------------------------------------------

        VAR     STATE
        ldn     r6
        xri     S_DEAD
        lbz     SpawnDone
        VAR     LEFT
        ldn     r6
        lbz     WaveCheck
        VAR     SPAWNTIME
        ldn     r6
        bz      TrySpawn
        smi     1
        str     r6
        lbnz    SpawnDone
TrySpawn:
        MOVER   M_ENEMY0                        ; a free record
FindEnemy:
        FIELD   F_LIVE
        ldn     r7
        bz      GotEnemy
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_HUMAN0*16)
        bnz     FindEnemy
        lbr     SpawnDone                       ; none : try again next tick
GotEnemy:
        ldi     1                               ; hunting, no humanoid yet
        str     r7
        FIELD   F_VY
        ldi     0
        str     r7
        FIELD   F_GFX
        ldi     G_LANDER
        str     r7
        sep     r5                              ; y : 8-23
        ani     15
        adi     SKYTOP
        plo     re
        FIELD   F_Y
        glo     re
        str     r7
        VAR     CAMLO                           ; world x : camera + 128 + 0-255, so off
        ldn     r6                              ; the screen
        adi     128
        plo     re
        dec     r6
        ldn     r6
        adci    0
        phi     re
        sep     r5
        str     r2
        glo     re
        add
        plo     re
        ghi     re
        adci    0
        ani     1
        phi     re
        FIELD   F_WXHI
        ghi     re
        str     r7
        inc     r7
        glo     re
        str     r7
        VAR     LEFT
        ldn     r6
        smi     1
        str     r6
        sep     r5                              ; the next in 20-51 ticks
        ani     31
        adi     20
        plo     re
        VAR     SPAWNTIME
        glo     re
        str     r6
        lbr     SpawnDone
;
;       All come : any still alive ?
;
WaveCheck:
        MOVER   M_ENEMY0
WaveEnemies:
        FIELD   F_LIVE
        ldn     r7
        lbnz    SpawnDone
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_HUMAN0*16)
        bnz     WaveEnemies
;
;       The next wave : 100 for each humanoid left (all four back if there are none), a
;       smart bomb (at most 9), 2 more landers (at most 20).
;
        ldi     0                               ; RD.0 : humanoids left
        plo     rd
        MOVER   M_HUMAN0
WaveHumans:
        FIELD   F_LIVE
        ldn     r7
        bz      WaveHumanNext
        inc     rd
        VAR     PENDING
        ldn     r6
        adi     10
        str     r6
WaveHumanNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+M_BOMB0*16)
        bnz     WaveHumans
        glo     rd
        bnz     WaveSome
        CALL    ResetHumans
WaveSome:
        VAR     SMART
        ldn     r6
        xri     9
        bz      WaveSmart
        ldn     r6
        adi     1
        str     r6
WaveSmart:
        VAR     SCOREDIRTY
        ldi     1
        str     r6
        VAR     WAVE                            ; the wave + 1, at most 7
        ldn     r6
        xri     7
        bz      WaveMax
        ldn     r6
        adi     1
        str     r6
WaveMax:
        ldn     r6                              ; LEFT : 6 + 2 x wave
        shl
        adi     6
        inc     r6
        str     r6
        inc     r6                              ; (SPAWNTIME) 2 seconds
        ldi     60
        str     r6
        SOUND   28h,20
SpawnDone:

; -------------------------------------------------------------------------------------------
;
;       Points won this tick go on the score.
;
; -------------------------------------------------------------------------------------------

        VAR     PENDING
        ldn     r6
        bz      NoPoints
        plo     re
        ldi     0
        str     r6
        CALL    AddScore
NoPoints:

; -------------------------------------------------------------------------------------------
;
;       Last : where each mover is on the screen. x = (world x - camera) AND 511 ; on the
;       screen if that is 0 to MAXX. F_ACT, F_X for the next tick's drawing.
;
; -------------------------------------------------------------------------------------------

        MOVER   0
ActLoop:
        FIELD   F_LIVE
        ldn     r7
        lbz     ActOff
        VAR     CAMLO                           ; low bytes : world x - camera
        ldn     r6
        str     r2
        FIELD   F_WXLO
        ldn     r7
        sm
        plo     re
        VAR     CAMHI                           ; high bytes, with the borrow (VAR, FIELD,
        ldn     r6                              ; STR and LDN leave DF alone)
        str     r2
        FIELD   F_WXHI
        ldn     r7
        smb
        ani     1
        lbnz    ActOff                          ; 256 or more : off the screen
        glo     re
        smi     MAXX+1
        lbdf    ActOff
        FIELD   F_X
        glo     re
        str     r7
        FIELD   F_ACT
        ldi     1
        str     r7
        br      ActNext
ActOff:
        FIELD   F_ACT
        ldi     0
        str     r7
ActNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        lbnz    ActLoop
        lbr     MainLoop

; *******************************************************************************************
;
;       KillEnemy : the enemy R7 points at is destroyed. If it was carrying a humanoid,
;       the humanoid falls. An explosion, a sound, 150 points (PENDING). CALL KillEnemy ;
;       returns with SEP R3. Uses RE, RF, R6 ; R7 is kept (but its low nibble).
;
; *******************************************************************************************

KillEnemy:
        FIELD   F_LIVE                          ; carrying ?
        ldn     r7
        xri     3
        bnz     KillAlone
        FIELD   F_VY                            ; its humanoid falls
        ldn     r7
        ori     F_LIVE
        plo     rf
        ghi     r7
        phi     rf
        ldi     3
        str     rf
KillAlone:
        FIELD   F_LIVE
        ldi     0
        str     r7
        ghi     r7                              ; RF -> the explosion
        phi     rf
        ldi     LO(MOVERS+M_BOOM*16+F_LIVE)
        plo     rf
        ldi     1
        str     rf
        inc     rf                              ; F_WXHI, F_WXLO : the enemy's
        FIELD   F_WXHI
        lda     r7
        str     rf
        inc     rf
        ldn     r7
        str     rf
        ldi     LO(MOVERS+M_BOOM*16+F_TIME)     ; 8 ticks
        plo     rf
        ldi     8
        str     rf
        ldi     LO(MOVERS+M_BOOM*16+F_Y)        ; y : the enemy's
        plo     rf
        FIELD   F_Y
        ldn     r7
        str     rf
        inc     rf                              ; F_GFX
        ldi     G_BOOM
        str     rf
        VAR     PENDING                         ; 150
        ldn     r6
        adi     15
        str     r6
        SOUND   90h,8
        sep     r3

; *******************************************************************************************
;
;       MoveCamera : the camera moves RE.0 pixels (signed), wrapping round the world.
;       CALL MoveCamera ; returns with SEP R3. Uses RF.0, R6.
;
; *******************************************************************************************

MoveCamera:
        glo     re                              ; RF.0 : RE.0's sign extension (see ADDWX)
        shl
        ldi     0FFh
        adci    0
        xri     0FFh
        plo     rf
        VAR     CAMLO                           ; low byte + RE.0
        glo     re
        str     r2
        ldn     r6
        add
        str     r6
        dec     r6                              ; high byte + extension + carry, AND 1
        glo     rf
        str     r2
        ldn     r6
        adc
        ani     1
        str     r6
        sep     r3

; *******************************************************************************************
;
;       Delta : RD = (RE - RF) AND 511, as a signed number (-256 to 255) : how far, and
;       which way, round the planet from RF to RE. RE, RF are world x's (high byte 0 or
;       1). CALL Delta ; returns with SEP R3. RD.1 is 0 (0 to 255) or $FF (negative).
;       Uses M(R2) ; RE, RF are kept.
;
; *******************************************************************************************

Delta:
        glo     rf                              ; low bytes : RE.0 - RF.0
        str     r2
        glo     re
        sm
        plo     rd
        ghi     rf                              ; high bytes, with the borrow : bit 0 of
        str     r2                              ; the result is bit 8 of the difference
        ghi     re
        smb
        ani     1
        bz      DeltaPlus
        ldi     0FFh                            ; 256-511 : -256 to -1
DeltaPlus:
        phi     rd
        sep     r3

; *******************************************************************************************
;
;       DotXor : XOR a scanner dot. RE.0 = x (bits 0-5 : 0-63, bit 7 set), RE.1 = its
;       line (0-5). The scanner is bytes 4-11 of display lines 1-6. CALL DotXor ;
;       returns with SEP R3. Uses RE, RF, M(R2).
;
; *******************************************************************************************

DotXor:
        ghi     re                              ; RF : $2000 + (line + 1) x 16 + 4 + x / 8
        adi     1
        shl
        shl
        shl
        shl
        adi     4
        str     r2
        glo     re
        ani     3Fh
        shr
        shr
        shr
        add
        plo     rf
        ldi     HI(DISPLAY)
        phi     rf
        glo     re                              ; the bit : DotBits + (x AND 7)
        ani     7
        adi     LO(DotBits)
        plo     re
        ldi     HI(DotBits)
        phi     re
        ldn     re
        str     r2
        ldn     rf                              ; XOR it in
        xor
        str     rf
        sep     r3

; *******************************************************************************************
;
;       ResetHumans : the four humanoids on the ground, at HumanX. CALL ResetHumans ;
;       returns with SEP R3. Uses RE, RF.
;
; *******************************************************************************************

ResetHumans:
        ldi     HI(MOVERS)
        phi     rf
        ldi     LO(MOVERS+M_HUMAN0*16)
        plo     rf
        ldi     HI(HumanX)
        phi     re
        ldi     LO(HumanX)
        plo     re
ResetHuman:
        glo     rf                              ; on the ground
        ori     F_LIVE
        plo     rf
        ldi     1
        str     rf
        inc     rf                              ; F_WXHI, F_WXLO from the table
        lda     re
        str     rf
        inc     rf
        lda     re
        str     rf
        glo     rf                              ; y, graphic
        ani     0F0h
        ori     F_Y
        plo     rf
        ldi     HUMANY
        str     rf
        inc     rf
        ldi     G_HUMAN
        str     rf
        glo     rf                              ; the next
        ani     0F0h
        adi     16
        plo     rf
        xri     LO(MOVERS+M_BOMB0*16)
        lbnz    ResetHuman
        sep     r3

; *******************************************************************************************
;
;       FontLine : D = line RD.0 (0-4) of digit D's font (3 pixels in bits 3-1). Called by
;       the FONTLINE macro, with RC as its program counter ; returns with SEP R3. Its
;       scratch byte is the one below the stack (R2 - 1), so the caller's M(R2) is kept.
;       Uses RE.
;
; *******************************************************************************************

FontLine:
        plo     re                              ; RE.0 : the digit
        dec     r2                              ; scratch : M(R2 - 1)
        glo     rd                              ; Font + digit x 5 + line
        str     r2
        glo     re
        shl
        shl
        add
        str     r2
        glo     re
        add
        adi     LO(Font)
        plo     re
        ldi     HI(Font)
        adci    0
        phi     re
        ldn     re
        inc     r2                              ; the stack back (INC leaves D alone)
        sep     r3

; *******************************************************************************************
;
;       AddScore : add RE.0 x 10 to the score. CALL AddScore ; returns with SEP R3.
;       The score is decimal digits, a byte each : add 1 to the last, RE.0 times, carrying
;       into the digit before when one passes 9. Uses R6, RF.0.
;
; *******************************************************************************************

AddScore:
        glo     re                              ; RF.0 : how many
        plo     rf
        lbz     AddScoreDone
AddOne:
        VAR     SCORE+4                         ; the last digit (the tens)
AddCarry:
        ldn     r6                              ; this digit + 1
        adi     1
        str     r6
        xri     10                              ; passed 9 ?
        bnz     AddNext
        str     r6                              ; yes : 0 (D is 0 here)
        glo     r6
        xri     LO(SCORE)                       ; the first digit : wrap round
        bz      AddNext
        dec     r6                              ; carry into the digit before
        lbr     AddCarry
AddNext:
        dec     rf
        glo     rf
        lbnz    AddOne
AddScoreDone:
        VAR     SCOREDIRTY
        ldi     1
        str     r6
        sep     r3

; *******************************************************************************************
;
;       Draw : XOR a sprite onto the display. SEP R4 ; returns with SEP R3.
;
;           D       the graphic, G_xxx (an index into GfxTable)
;           RD.0    x, 0-120 ; RD.1 y, 0-63 (the sprite must fit above line 64)
;
;       Uses RC, RE, RF, M(R2) ; RD is kept. A GfxTable entry : 2 x height, height, the
;       address of the 8 shifted copies (copy s : shifted right s pixels, 2 bytes a line).
;       Copy (x AND 7) goes at display byte DISPLAY + y x 16 + x / 8.
;
; *******************************************************************************************

DrawExit:
        sep     r3                              ; return ; R4 is left at Draw
Draw:
        shl                                     ; RE -> GfxTable + 4 x graphic
        shl
        adi     LO(GfxTable)
        plo     re
        ldi     HI(GfxTable)
        adci    0
        phi     re
        lda     re                              ; M(R2) : 2 x height
        str     r2
        lda     re                              ; RC.1 : height
        phi     rc
        lda     re                              ; RE : the copies
        plo     rf
        ldn     re
        plo     re
        glo     rf
        phi     re
        glo     rd                              ; RC.0 : the shift
        ani     7
        plo     rc
DrawShift:                                      ; RE + shift x (2 x height)
        glo     rc
        bz      DrawShifted
        glo     re
        add
        plo     re
        ghi     re
        adci    0
        phi     re
        dec     rc                              ; (RC.0 is not 0 : RC.1 is kept)
        br      DrawShift
DrawShifted:
        ghi     rd                              ; RF : $2000 + y x 16 + x / 8
        shr
        shr
        shr
        shr
        adi     HI(DISPLAY)
        phi     rf
        ghi     rd
        shl
        shl
        shl
        shl
        str     r2
        glo     rd
        shr
        shr
        shr
        or
        plo     rf
        sex     rf                              ; X = F : XOR with the display
DrawLine:
        lda     re                              ; left byte
        xor
        str     rf
        inc     rf
        lda     re                              ; right byte
        xor
        str     rf
        glo     rf                              ; the next line : + 15
        adi     15
        plo     rf
        ghi     rf
        adci    0
        phi     rf
        ghi     rc
        smi     1
        phi     rc
        bnz     DrawLine
        sex     r2
        br      DrawExit

; *******************************************************************************************
;
;       Random : D = the next random byte. SEP R5 ; returns with SEP R3. A 16 bit xorshift
;       (shifts 7, 9, 8 : x ^= x << 7 ; x ^= x >> 9 ; x ^= x << 8) in RNDHI / RNDLO : every
;       bit changes each call. With x as bytes H, L : x << 7 is H = (H AND 1) x 128 + L / 2,
;       L = (L AND 1) x 128 ; x >> 9 is L = H / 2 ; x << 8 is H = L. Uses R6.0.
;
; *******************************************************************************************

RandomExit:
        sex     r2
        sep     r3                              ; return ; R5 is left at Random
Random:
        VAR     RNDHI
        sex     r6                              ; X = 6 : XOR with M(R6)
        ldn     r6                              ; x ^= x << 7
        shr
        inc     r6
        ldn     r6
        rshr
        dec     r6
        xor
        str     r6
        ldi     0
        rshr
        inc     r6
        xor
        str     r6
        dec     r6                              ; x ^= x >> 9
        ldn     r6
        shr
        inc     r6
        xor
        str     r6
        dec     r6                              ; x ^= x << 8 : D (L) XOR H
        xor
        str     r6
        br      RandomExit

; *******************************************************************************************
;
;       ReadKeys : D = the keys held, on either keypad. CALL ReadKeys ; SEP R3 returns.
;
;           bit 0   4 left      bit 1   6 right     bit 2   2 up        bit 3   8 down
;           bit 4   5 fire      bit 5   0 smart bomb
;
;       OUT 2 selects a key (both keypads) ; EF3 / EF4 are the left / right keypad, set
;       while it is down. OUT 2 sends M(R2) and adds 1 to R2 : DEC puts it back. B3 / BN4
;       have no long forms, so this is kept in one page. Uses RF.0.
;
; *******************************************************************************************

KEYTEST macro   key,bit,down,up                 ; RF.0 OR bit, if key is down
        ldi     key
        str     r2
        out     2
        dec     r2
        b3      down
        bn4     up
down:   glo     rf
        ori     bit
        plo     rf
up:
        endm

        if      ($ & 0FFh) > 0A0h
        align   256
        endif
ReadKeys:
        ldi     0
        plo     rf
        KEYTEST 4,01h,KeyL,NoKeyL
        KEYTEST 6,02h,KeyR,NoKeyR
        KEYTEST 2,04h,KeyU,NoKeyU
        KEYTEST 8,08h,KeyD,NoKeyD
        KEYTEST 5,10h,KeyF,NoKeyF
        KEYTEST 0,20h,KeyS,NoKeyS
        glo     rf
        sep     r3

        if      $ > 2000h
        error   "the code is over 4K"
        endif

; *******************************************************************************************
;
;       The second ROM block, at $8000 : the mountains (5120 bytes, made by maketerrain.py),
;       then the tables and the sprites.
;
; *******************************************************************************************

        org     8000h
        include "terrain.inc"

; *******************************************************************************************
;
;                                           Tables
;
;       Looked up by adding to the low byte only : so they start a page, and fit in it.
;
; *******************************************************************************************

        align   256
TablesStart:
;
;       The bit for each x AND 7 of a scanner dot, left pixel first.
;
DotBits:
        db      80h,40h,20h,10h,08h,04h,02h,01h
;
;       Where the humanoids start : world x, high and low.
;
HumanX:
        db      HI(64),LO(64),HI(192),LO(192),HI(320),LO(320),HI(448),LO(448)
;
;       The 8 shifted copies of the mountains (terrain.inc, at $8000) : 640 bytes each.
;
TerrainCopies:
        irp     s,0,1,2,3,4,5,6,7
        db      HI(Terrain+s*640),LO(Terrain+s*640)
        endm
;
;       Each row of colour cells, top to bottom (rows 0-1 : white, then the scanner's
;       columns are made yellow). 0 black 1 red 2 blue 3 magenta 4 green 5 yellow 6 cyan
;       7 white.
;
ColourRows:
        db      7,7                             ; 0-7 : score, scanner
        db      3,3,3                           ; 8-19 : magenta high sky
        db      6,6,6,6                         ; 20-35 : cyan
        db      4,4,4,4                         ; 36-51 : green low sky
        db      5                               ; 52-55 : yellow, the humanoids' line
        db      1,1                             ; 56-63 : red mountains
;
;       The digits 0-9, 3 x 5, in bits 3-1.
;
Font:
        db      0Eh,0Ah,0Ah,0Ah,0Eh             ; 0
        db      04h,0Ch,04h,04h,0Eh             ; 1
        db      0Eh,02h,0Eh,08h,0Eh             ; 2
        db      0Eh,02h,06h,02h,0Eh             ; 3
        db      0Ah,0Ah,0Eh,02h,02h             ; 4
        db      0Eh,08h,0Eh,02h,0Eh             ; 5
        db      0Eh,08h,0Eh,0Ah,0Eh             ; 6
        db      0Eh,02h,02h,04h,04h             ; 7
        db      0Eh,0Ah,0Eh,0Ah,0Eh             ; 8
        db      0Eh,0Ah,0Eh,02h,0Eh             ; 9
;
;       The graphics : 2 x height, height, the shifted copies.
;
GfxTable:
        db      8,4,HI(ShipRGfx),LO(ShipRGfx)   ; G_SHIPR
        db      8,4,HI(ShipLGfx),LO(ShipLGfx)   ; G_SHIPL
        db      2,1,HI(ShotGfx),LO(ShotGfx)     ; G_SHOT
        db      8,4,HI(LanderGfx),LO(LanderGfx) ; G_LANDER
        db      8,4,HI(MutantGfx),LO(MutantGfx) ; G_MUTANT
        db      8,4,HI(HumanGfx),LO(HumanGfx)   ; G_HUMAN
        db      4,2,HI(BombGfx),LO(BombGfx)     ; G_BOMB
        db      8,4,HI(BoomGfx),LO(BoomGfx)     ; G_BOOM

        if      HI(TablesStart) <> HI($-1)
        error   "the tables cross a page"
        endif

; *******************************************************************************************
;
;       The sprites. Each line a byte, the left pixel bit 7 ; at most 7 pixels wide (so
;       a copy shifted 7 still fits in two bytes). The macros make the 8 shifted copies.
;
; *******************************************************************************************

SPRITE1 macro   a
        irp     s,0,1,2,3,4,5,6,7
        db      HI(((a)<<8)>>s),LO(((a)<<8)>>s)
        endm
        endm

SPRITE2 macro   a,b
        irp     s,0,1,2,3,4,5,6,7
        db      HI(((a)<<8)>>s),LO(((a)<<8)>>s),HI(((b)<<8)>>s),LO(((b)<<8)>>s)
        endm
        endm

SPRITE4 macro   a,b,c,d
        irp     s,0,1,2,3,4,5,6,7
        db      HI(((a)<<8)>>s),LO(((a)<<8)>>s),HI(((b)<<8)>>s),LO(((b)<<8)>>s)
        db      HI(((c)<<8)>>s),LO(((c)<<8)>>s),HI(((d)<<8)>>s),LO(((d)<<8)>>s)
        endm
        endm

ShipRGfx:                                       ; the ship, facing right
        SPRITE4 01000000b,11111100b,11111110b,01111000b
ShipLGfx:                                       ; and left
        SPRITE4 00000100b,01111110b,11111110b,00111100b
ShotGfx:                                        ; a laser shot : 7 x 1
        SPRITE1 11111110b
LanderGfx:                                      ; a lander
        SPRITE4 01111100b,10101010b,01111100b,10010010b
MutantGfx:                                      ; a mutant
        SPRITE4 10111010b,01111100b,11010110b,10000010b
HumanGfx:                                       ; a humanoid : 3 x 4
        SPRITE4 01000000b,11100000b,01000000b,10100000b
BombGfx:                                        ; a bomb : 2 x 2
        SPRITE2 11000000b,11000000b
BoomGfx:                                        ; an explosion
        SPRITE4 10010010b,01010100b,00101000b,11000110b


        end
