;
; *******************************************************************************************
; *******************************************************************************************
;
;       Name :      starswarm.asm
;       Purpose :   Star Swarm : a swarm shooting game for the RCA Studio IV, in the style of
;                   the late 1970s arcade swarm games (a formation that sways, aliens that
;                   peel off and dive at you).
;       Date :      18th December 2026
;       Author :    Paul Robson (paul@robsons.org.uk) and claude.ai
;
;       Assemble with asl (cpu 1802), and make the .st4 with source/scripts/makest4.py, at $1000 :
;       see the Makefile here.
;
; *******************************************************************************************
; *******************************************************************************************
;
;       THE GAME
;       ========
;
;       Four rows of aliens sway from side to side at the top of the screen : two yellow
;       flagships, five red escorts and two rows of seven drones (magenta and cyan). The
;       rows do not move together : each follows the one above a moment later, so the
;       swarm ripples. Every so often an alien leaves the swarm and dives, steering
;       towards your ship and dropping bombs. One that reaches the bottom comes back in
;       at the top and flies down to its place again.
;
;       Your ship is at the bottom. It fires one shot at a time. Hitting an alien in the
;       swarm scores 30 (drones), 80 (escorts) or 150 (flagships) ; hitting one while it
;       dives scores double. A bomb or a diving alien that hits your ship costs a life :
;       you have three. Clear the swarm and a new one comes, diving more often.
;
;       Keys (either keypad, so the keyboard's left or right block, or a gamepad) :
;
;           4       left                (left keypad : Q, right keypad : U, D-pad left)
;           6       right               (left keypad : E, right keypad : O, D-pad right)
;           5 / 0   fire                (left keypad : W / X, right keypad : I / ,  A / B)
;
;       After power on, and after a game is over, the swarm sways and dives on its own :
;       press fire to start.
;
; *******************************************************************************************
;
;       HOW IT RUNS
;       ===========
;
;       The ROM finds $AA at $1000 and runs the pseudo code at $1002 : I = $1006, then 5000,
;       which runs the machine code at $1006 with R3 as its program counter. That code
;       never returns to the interpreter.
;
;       The ROM's interrupt routine keeps running, once a frame (61 a second). It does the
;       display (OUT 5 DMA from $2000 : 128 x 64 pixels, 16 bytes a line), counts the
;       interpreter's timers VD, VE, VF ($27ED-$27EF) down to zero, sends VC ($27EC) to
;       the tone latch and sounds the tone while VC and VD are both non zero. So :
;
;           VE ($27EE)      paces the game : each "tick" sets it to TICKFRAMES and the next
;                           tick waits for it to reach zero (3 frames : 20 ticks a second).
;                           A busy tick (the ship, its shot, three divers and their bombs)
;                           takes a little over 2 frames, so 3 keeps the speed steady.
;           VC, VD          make the sound effects : VC the pitch, VD how many frames.
;
;       The display takes most of each frame (192 lines of 28 machine cycles), which leaves
;       about 1800 machine cycles (some 800 instructions) a frame for the game.
;
;       Registers. The interrupt routine uses R0, R1, R2 (the stack), R8, R9, RA and RB : the
;       game must not touch those. The game uses :
;
;           R2      the stack (X = 2 nearly always). M(R2) is a scratch byte for the ALU
;                   instructions (ADD, OR, AND, SD ...) : the interrupt only writes below R2.
;           R3      the program counter.
;           R4      the program counter of Draw (XOR a sprite onto the display) : SEP R4.
;           R5      the program counter of Random : SEP R5.
;           R6      points at the game's variables : R6.1 is always $26, R6.0 picks one.
;           R7      points at a mover (a sprite's record) : R7.1 is always $25.
;           RC-RF   scratch. RC is also the program counter of the subroutines called with
;                   the CALL macro (ReadKeys, AddScore, XorRow) : loaded, then SEP RC.
;
;       Subroutines are 1802 "SEP" subroutines : the caller does SEP Rn, the routine runs
;       with Rn as its program counter and ends with SEP R3. The SEP R3 is placed just
;       before the routine's first instruction and the routine ends by branching back to
;       it, so Rn is left pointing at the start again, ready for the next call.
;
; *******************************************************************************************
;
;       DRAWING
;       =======
;
;       The picture is changed first thing in each tick, straight after the frame
;       interrupt has shown it, so that the changes are done (as far as they can be)
;       before it is shown again. Everything that moves is drawn with XOR : drawing a thing
;       twice in the same place takes it off again, and things that overlap do no harm.
;
;       1.  The swarm's rows that changed : each is XORed off as it was drawn and XORed
;           on as it is now.
;       2.  The score and lives, if they changed : these are stored, not XORed (nothing
;           else is ever drawn on lines 1-5).
;       3.  Each mover (ship, shot, divers, bombs, explosion) is XORed off where it was
;           drawn and at once XORed on where it is now : so it is off the screen only for
;           a moment, and if the frame is shown then, it flickers only once.
;       4.  Then the game moves everything and checks for hits, ready for the next tick.
;
;       Erasing everything first and drawing it all again later would be simpler, but
;       the frame interrupt often comes between the two, and then the movers vanish for
;       a frame : they flicker.
;
;       The colour of the picture comes from the colour RAM : one colour for each 8 x 4
;       pixel cell. The swarm's rows are each exactly one row of cells, so each row has its
;       own colour ; an alien that dives takes the colour of the cells it flies through.
;
;       Sprites are pre-shifted : each is stored 8 times, shifted right 0-7 pixels, two
;       bytes a line. Drawing one at any x is then just two XORs a line.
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
;                                       Memory and hardware
;
; *******************************************************************************************

DISPLAY equ     2000h                           ; 128 x 64 pixels, 16 bytes a line, bit 7 left
COLOUR  equ     2800h                           ; colour RAM : the colour of each 8 x 4 cell
MOVERS  equ     2500h                           ; the movers' records (16 bytes each)
VARS    equ     2600h                           ; the game's variables

TONE    equ     27ECh                           ; VC : the tone latch value (the pitch)
TONETIME equ    27EDh                           ; VD : frames of tone left
TICKTIME equ    27EEh                           ; VE : frames left until the next tick
CONTROL equ     27F4h                           ; the ROM's copy of the OUT 4 value

; *******************************************************************************************
;
;                                       Game constants
;
; *******************************************************************************************

TICKFRAMES equ  3                               ; frames a tick : 3 = 20 ticks a second
FORMY   equ     8                               ; the swarm's top row is at y = 8 (cell row 2)
ROWS    equ     4                               ; rows in the swarm
SLOTS   equ     7                               ; aliens a row (at most), 16 pixels apart
SWAYMAX equ     23                              ; a row's offset sways between 0 and this
SHIPY   equ     59                              ; the ship's top line
SHIPX   equ     60                              ; where a new ship starts
MAXX    equ     120                             ; the furthest right a 7 pixel sprite goes
LIVES0  equ     3                               ; ships a game

;
;       The movers : each a 16 byte record at MOVERS + 16 x number.
;
M_SHIP  equ     0                               ; the player's ship
M_SHOT  equ     1                               ; the player's shot
M_DIVE0 equ     2                               ; three diving aliens, 2-4
NDIVERS equ     3
M_BOMB0 equ     5                               ; four bombs, 5-8
NBOMBS  equ     4
M_BOOM  equ     9                               ; an explosion
NMOVERS equ     10

;
;       The fields of a mover's record.
;
F_ACT   equ     0                               ; non zero : active (drawn this tick)
F_X     equ     1                               ; x (0-120), the left edge
F_Y     equ     2                               ; y (0-63), the top line
F_GFX   equ     3                               ; the graphic (G_xxx below)
F_DACT  equ     4                               ; non zero : it was drawn last tick, at :
F_DX    equ     5                               ;   that x,
F_DY    equ     6                               ;   that y,
F_DGFX  equ     7                               ;   with that graphic (so it can be erased)
F_VX    equ     8                               ; divers : the speed across, -2 to +2
F_ROW   equ     9                               ; divers : the row it came from, 0-3
F_SLOT  equ     10                              ; divers : the place in the row, 0-6
F_STATE equ     11                              ; divers : 1 diving, 2 coming back
F_TIME  equ     12                              ; divers : ticks to the next steer ;
                                                ;   explosion : ticks left

;
;       The graphics : the numbers index GfxTable.
;
G_SHIP  equ     0
G_SHOT  equ     1
G_BOMB  equ     2
G_BOOM  equ     3
G_FLAG  equ     4                               ; the three kinds of alien
G_ESCORT equ    5
G_DRONE equ     6

;
;       The game's state (the variable STATE).
;
S_PLAY  equ     0                               ; playing
S_OVER  equ     1                               ; no game : waiting for fire (the attract mode)
S_DEAD  equ     2                               ; the ship was hit : waiting to start again

; *******************************************************************************************
;
;                               The variables (at VARS, $2600)
;
; *******************************************************************************************

OFFS    equ     VARS+00h                        ; 4 : each row's offset, 0-23 (its x)
HOME    equ     VARS+04h                        ; 4 : each row's aliens in place (bit = slot)
ALIVE   equ     VARS+08h                        ; 4 : each row's aliens alive (home or diving)
DIRTY   equ     VARS+0Ch                        ; 4 : non zero when a row must be redrawn
SWAY    equ     VARS+10h                        ; the top row's offset, 0-23
SWAYDIR equ     VARS+11h                        ; +1 or -1 ($FF) : which way the swarm sways
TICK    equ     VARS+12h                        ; counts ticks
SCORE   equ     VARS+14h                        ; 5 : the score / 10, a decimal digit a byte,
                                                ;   the most significant first ; then a 0
                                                ;   (the score's last digit, always 0)
SCOREDIRTY equ  VARS+1Ah                        ; non zero : the score and lives need drawing
LIVES   equ     VARS+1Bh                        ; ships left
STATE   equ     VARS+1Ch                        ; S_PLAY, S_OVER or S_DEAD
STATETIME equ   VARS+1Dh                        ; ticks left in S_OVER or S_DEAD
DIVETIME equ    VARS+1Eh                        ; ticks to the next dive
WAVE    equ     VARS+1Fh                        ; the wave, 0-7 : dives come more often
RNDHI   equ     VARS+20h                        ; the random number generator's 16 bits
RNDLO   equ     VARS+21h
DOFFS   equ     VARS+24h                        ; 4 : each row's offset as it is drawn
DHOME   equ     VARS+28h                        ; 4 : each row's aliens as they are drawn
XMASK   equ     VARS+2Ch                        ; XorRow : the aliens to XOR
ROWNUM  equ     VARS+2Dh                        ; the row being redrawn

; *******************************************************************************************
;
;                                       Macros
;
; *******************************************************************************************

;
;       VAR v : point R6 at the variable v (R6.1 is always $26). D is lost.
;
VAR     macro   v
        ldi     LO(v)
        plo     r6
        endm

;
;       MOVER n : point R7 at mover n's record (R7.1 is always $25). D is lost.
;
MOVER   macro   n
        ldi     LO(MOVERS+(n)*16)
        plo     r7
        endm

;
;       FIELD f : point R7 at field f of the mover it points at (the records are 16 byte
;       aligned, so the low 4 bits of R7 pick the field). D is lost.
;
FIELD   macro   f
        glo     r7
        ani     0F0h
        ori     f
        plo     r7
        endm

;
;       SOUND pitch,frames : start a sound effect. The ROM's interrupt sends VC to the tone
;       latch and sounds it while VD (counted down each frame) is non zero. RF and D lost.
;
SOUND   macro   pitch,frames
        ldi     HI(TONE)
        phi     rf
        ldi     LO(TONE)
        plo     rf
        ldi     pitch                           ; VC : the pitch : 3579545 / (32 (N+1)) Hz
        str     rf
        inc     rf
        ldi     frames                          ; VD : how long, in frames
        str     rf
        endm

;
;       CALL routine : call one of the occasional subroutines, with RC as its program
;       counter. The routine returns with SEP R3.
;
CALL    macro   routine
        ldi     HI(routine)
        phi     rc
        ldi     LO(routine)
        plo     rc
        sep     rc
        endm

; *******************************************************************************************
;
;                                       The cartridge
;
; *******************************************************************************************

        org     1000h
;
;       The header the ROM looks for : $AA, then pseudo code from $1002. (The ROM looks
;       at $1000 first, then $0800 : this cartridge is a 4K block at $1000-$1FFF.)
;
        db      0AAh,00h                        ; $AA : a cartridge is here
        db      10h,06h                         ; 1006 : I = $1006
        db      50h,00h                         ; 5000 : run the machine code at I (R3 = PC)

; *******************************************************************************************
;
;                                       Start up
;
; *******************************************************************************************

Start:  sex     r2                              ; X = 2 : the stack
;
;       The subroutines' program counters, and the high bytes of the two pointers.
;
        ldi     HI(Draw)                        ; R4 -> Draw
        phi     r4
        ldi     LO(Draw)
        plo     r4
        ldi     HI(Random)                      ; R5 -> Random
        phi     r5
        ldi     LO(Random)
        plo     r5
        ldi     HI(VARS)                        ; R6.1 : the variables' page
        phi     r6
        ldi     HI(MOVERS)                      ; R7.1 : the movers' page
        phi     r7
;
;       Clear $2000-$26FF : the display, the movers and the variables. ($2700 up is the
;       interpreter's : the stack and the timers.)
;
        ldi     HI(DISPLAY)
        phi     rf
        ldi     LO(DISPLAY)
        plo     rf
ClearRAM:
        ldi     0
        str     rf
        inc     rf
        ghi     rf                              ; until RF reaches $2700
        xri     27h
        bnz     ClearRAM
;
;       The colour RAM : each row of cells (64 bytes : 4 lines of 16 cells) the colour in
;       ColourRows. The ROM's colour RAM keeps a colour for each line of a cell, so all 4
;       lines are written.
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
        lda     re                              ; RC.0 : this cell row's colour
        plo     rc
        ldi     64                              ; RC.1 : 64 bytes to write
        phi     rc
ColourByte:
        glo     rc
        str     rf
        inc     rf
        ghi     rc
        smi     1
        phi     rc
        bnz     ColourByte
        ghi     rf                              ; until RF reaches $2C00 (16 cell rows)
        xri     HI(COLOUR+400h)
        bnz     ColourRow
;
;       The variables that do not start at zero.
;
        VAR     RNDHI                           ; the random numbers' seed (never 0)
        ldi     0ACh
        str     r6
        inc     r6
        ldi     0E1h
        str     r6
        VAR     SWAY                            ; the swarm starts in the middle, going right
        ldi     11
        str     r6
        inc     r6                              ; (SWAYDIR)
        ldi     1
        str     r6
        VAR     STATE                           ; no game yet : the attract mode
        ldi     S_OVER
        str     r6
        VAR     SCOREDIRTY                      ; draw the score (0) and lives (0)
        ldi     1
        str     r6
;
;       The display on : OUT 4 $70 = display on (bits 4-5), 3 line rows (bit 6, 192 lines),
;       black background (bits 0-2 = 0), colours from the colour RAM (bit 3 = 0). The ROM's
;       interrupt reads bit 6 from its copy at $27F4, so that is set too.
;
        ldi     HI(CONTROL)
        phi     rf
        ldi     LO(CONTROL)
        plo     rf
        ldi     70h
        str     rf
        sex     rf                              ; OUT 4 sends M(R(X)) : X = F for this
        out     4
        sex     r2
;
;       ALIVE is all zero, so the first tick's end finds the swarm "cleared" and makes one.
;
; *******************************************************************************************
;
;                                       The main loop : one tick
;
; *******************************************************************************************

MainLoop:
;
;       Wait for the tick : VE, counted down by the interrupt each frame, reaches zero.
;       Then set it again, so ticks come every TICKFRAMES frames however long the work
;       takes (if a tick's work takes longer, the next one starts at once).
;
        ldi     HI(TICKTIME)
        phi     rf
        ldi     LO(TICKTIME)
        plo     rf
WaitTick:
        ldn     rf
        bnz     WaitTick
        ldi     TICKFRAMES
        str     rf

        VAR     TICK                            ; count the ticks
        ldn     r6
        adi     1
        str     r6
        sep     r5                              ; stir the random numbers, so that when the
                                                ; player presses fire changes the game
; -------------------------------------------------------------------------------------------
;
;       1. The swarm's rows that changed (DIRTY) : the aliens as they were drawn (DOFFS,
;       DHOME) are XORed off, then as they are now (OFFS, HOME) XORed on, and that is
;       kept in DOFFS / DHOME for next time. All XOR : so a mover over a row is not
;       harmed, and nothing need be erased first.
;
; -------------------------------------------------------------------------------------------

        VAR     ROWNUM                          ; ROWNUM : the row, 0-3
        ldi     0
        str     r6
RowLoop:
        VAR     ROWNUM                          ; RD.0 : the row
        ldn     r6
        plo     rd
        adi     LO(DIRTY)                       ; dirty ? (and clear it)
        plo     r6
        ldn     r6
        lbz     RowNext
        ldi     0
        str     r6
;
;       Off : the row as drawn.
;
        glo     rd                              ; RD.1 : the offset it was drawn at
        adi     LO(DOFFS)
        plo     r6
        ldn     r6
        phi     rd
        glo     rd                              ; XMASK : the aliens drawn
        adi     LO(DHOME)
        plo     r6
        ldn     r6
        str     r2
        VAR     XMASK
        ldn     r2
        str     r6
        CALL    XorRow
;
;       On : the row as it is now, which is then what is drawn.
;
        VAR     ROWNUM                          ; RD.0 : the row again
        ldn     r6
        plo     rd
        adi     LO(OFFS)                        ; RD.1 = DOFFS = OFFS
        plo     r6
        ldn     r6
        phi     rd
        glo     rd
        adi     LO(DOFFS)
        plo     r6
        ghi     rd
        str     r6
        glo     rd                              ; XMASK = DHOME = HOME
        adi     LO(HOME)
        plo     r6
        ldn     r6
        str     r2
        glo     rd
        adi     LO(DHOME)
        plo     r6
        ldn     r2
        str     r6
        VAR     XMASK
        ldn     r2
        str     r6
        CALL    XorRow
RowNext:
        VAR     ROWNUM                          ; the next row
        ldn     r6
        adi     1
        str     r6
        xri     ROWS
        lbnz    RowLoop

; -------------------------------------------------------------------------------------------
;
;       2. The score and lives, if they changed : lines 1-5, 3 x 5 digits. The score is 6
;       digits (5 in SCORE, then a 0) : 2 digits a byte, bytes 0-2. Lives : byte 15.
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
        plo     rc                              ; RC.0 : the font line, 0-4
ScoreLine:
        VAR     SCORE
        ldi     3
        phi     rc                              ; RC.1 : 3 bytes (6 digits)
ScoreByte:
        lda     r6                              ; the left digit, in the high nibble
        plo     re
        glo     rc
        str     r2
        glo     re
        shl                                     ; Font + digit x 5 + line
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
        shl
        shl
        shl
        shl
        phi     rd                              ; RD.1 : the left digit's line
        lda     r6                              ; the right digit, in the low nibble
        plo     re
        glo     rc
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
        str     r2
        ghi     rd
        or                                      ; the two together
        str     rf
        inc     rf
        ghi     rc
        smi     1
        phi     rc
        bnz     ScoreByte
        glo     rf                              ; to byte 15 of this line
        adi     12
        plo     rf
        VAR     LIVES                           ; the lives digit, in the high nibble
        ldn     r6
        plo     re
        glo     rc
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
        shl
        shl
        shl
        shl
        str     rf
        inc     rf                              ; the next line, byte 0
        inc     rc
        glo     rc
        xri     5
        lbnz    ScoreLine
ScoreDone:

; -------------------------------------------------------------------------------------------
;
;       3. The movers. Each is erased where it was drawn (drawn again there with XOR) and
;       at once drawn where it is now, so it is off the screen only for a moment. One that
;       has not moved is left alone.
;
; -------------------------------------------------------------------------------------------

        MOVER   0
MoverLoop:
;
;       Not moved ? Drawn last time (F_DACT), active now (F_ACT), and F_X, F_Y, F_GFX the
;       same as F_DX, F_DY, F_DGFX : then nothing to do.
;
        ldn     r7                              ; F_ACT
        bz      MoverErase
        FIELD   F_DACT
        ldn     r7
        bz      MoverErase
        ldi     4                               ; compare the 3 pairs : F_X with F_DX ...
        plo     rc                              ; RC.0 : 3 to go (counted from 4 to 1)
MoverSame:
        dec     rc
        glo     rc
        bz      MoverNext                       ; all the same : not moved
        glo     r7                              ; R7 -> F_X, F_Y or F_GFX (4 - RC.0)
        ani     0F0h
        str     r2
        glo     rc
        sdi     4
        or
        plo     r7
        ldn     r7
        str     r2
        glo     r7                              ; and its F_Dxx, 4 bytes on
        adi     4
        plo     r7
        ldn     r7
        xor
        bz      MoverSame
;
;       Erase it where it was drawn.
;
MoverErase:
        FIELD   F_DACT
        lda     r7                              ; drawn last time ? (R7 -> F_DX)
        bz      MoverDraw
        lda     r7                              ; RD.0 = x, RD.1 = y, D = the graphic
        plo     rd
        lda     r7
        phi     rd
        ldn     r7
        sep     r4                              ; Draw : XOR it off
;
;       Draw it where it is, if it is active, and keep where that was.
;
MoverDraw:
        FIELD   F_ACT
        ldn     r7
        bz      MoverOff
        inc     r7                              ; RD : x, y
        lda     r7
        plo     rd
        lda     r7
        phi     rd
        ldn     r7                              ; RE.0 : the graphic
        plo     re
        inc     r7                              ; F_DACT = 1
        ldi     1
        str     r7
        inc     r7                              ; F_DX, F_DY, F_DGFX
        glo     rd
        str     r7
        inc     r7
        ghi     rd
        str     r7
        inc     r7
        glo     re
        str     r7
        sep     r4                              ; Draw it (D : the graphic)
        br      MoverNext
MoverOff:
        FIELD   F_DACT                          ; not drawn : nothing to erase next time
        ldi     0
        str     r7
MoverNext:
        glo     r7                              ; the next mover
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+NMOVERS*16)
        bnz     MoverLoop

;
;       Then the game. First what the player does, which depends on the state.
;
        VAR     STATE
        ldn     r6
        lbz     Playing                         ; S_PLAY
        xri     S_OVER
        lbz     Attract                         ; S_OVER
                                                ; else S_DEAD
; -------------------------------------------------------------------------------------------
;
;       S_DEAD : the ship was hit. Wait for STATETIME ticks, then a new ship, or the end.
;
; -------------------------------------------------------------------------------------------

        VAR     STATETIME
        ldn     r6
        smi     1
        str     r6
        lbnz    Logic                           ; still waiting
        VAR     LIVES
        ldn     r6
        lbz     GameOver                        ; none left
;
;       A new ship, in the middle.
;
        MOVER   M_SHIP
        ldi     1                               ; F_ACT
        str     r7
        inc     r7
        ldi     SHIPX                           ; F_X
        str     r7
        inc     r7
        ldi     SHIPY                           ; F_Y
        str     r7
        inc     r7
        ldi     G_SHIP                          ; F_GFX
        str     r7
        VAR     STATE                           ; playing again
        ldi     S_PLAY
        str     r6
        lbr     Logic
;
;       No ships left : the attract mode, which ignores fire for 2 seconds (so fire held
;       down at the end of a game does not start another at once).
;
GameOver:
        VAR     STATE
        ldi     S_OVER
        str     r6
        inc     r6                              ; (STATETIME)
        ldi     40
        str     r6
        lbr     Logic

; -------------------------------------------------------------------------------------------
;
;       S_OVER : the attract mode. The swarm carries on ; fire starts a game.
;
; -------------------------------------------------------------------------------------------

Attract:
        VAR     STATETIME                       ; still ignoring fire ?
        ldn     r6
        lbz     AttractKeys
        smi     1
        str     r6
        lbr     Logic
AttractKeys:
        CALL    ReadKeys                        ; D : bit 2 = fire
        ani     4
        lbz     Logic
;
;       A new game : score 0, three ships, wave 0 ; every mover off but the ship ; and
;       the swarm emptied, so the end of this tick makes a new one.
;
NewGame:
        VAR     SCORE                           ; the score's 5 digits : 0
NewScore:
        ldi     0
        str     r6
        inc     r6
        glo     r6
        xri     LO(SCORE+5)
        bnz     NewScore
        VAR     SCOREDIRTY
        ldi     1
        str     r6
        inc     r6                              ; (LIVES)
        ldi     LIVES0
        str     r6
        inc     r6                              ; (STATE)
        ldi     S_PLAY
        str     r6
        VAR     WAVE
        ldi     0
        str     r6
        VAR     ALIVE                           ; the swarm : empty
        ldi     0
        str     r6
        inc     r6
        str     r6
        inc     r6
        str     r6
        inc     r6
        str     r6
        MOVER   0                               ; every mover off. They were all erased at
NewMovers:                                      ; the start of this tick, so this is safe.
        ldi     0
        str     r7
        glo     r7
        adi     16
        plo     r7
        xri     LO(MOVERS+NMOVERS*16)
        bnz     NewMovers
        MOVER   M_SHIP                          ; the ship, in the middle
        ldi     1
        str     r7
        inc     r7
        ldi     SHIPX
        str     r7
        inc     r7
        ldi     SHIPY
        str     r7
        inc     r7
        ldi     G_SHIP
        str     r7
        lbr     Logic

; -------------------------------------------------------------------------------------------
;
;       S_PLAY : the keys move the ship and fire.
;
; -------------------------------------------------------------------------------------------

Playing:
        CALL    ReadKeys                        ; D : bit 0 left, bit 1 right, bit 2 fire
        plo     rd                              ; RD.0 : the keys
        MOVER   M_SHIP
        FIELD   F_X                             ; R7 -> the ship's x
;
;       Left : 3 pixels a tick, stopping at 0.
;
        glo     rd
        ani     1
        bz      NotLeft
        ldn     r7
        smi     3
        bdf     LeftOk                          ; no borrow : still >= 0
        ldi     0
LeftOk: str     r7
NotLeft:
;
;       Right : 3 pixels a tick, stopping at MAXX.
;
        glo     rd
        ani     2
        bz      NotRight
        ldn     r7
        adi     3
        plo     re
        smi     MAXX+1                          ; past MAXX ?
        bnf     RightOk
        ldi     MAXX
        plo     re
RightOk:
        glo     re
        str     r7
NotRight:
;
;       Fire : if no shot is flying, a new one from the ship's nose, and a "pew".
;
        glo     rd
        ani     4
        lbz     Logic
        ldn     r7                              ; RE.0 : the ship's x
        plo     re
        MOVER   M_SHOT
        ldn     r7                              ; one in flight already ?
        lbnz    Logic
        ldi     1                               ; F_ACT
        str     r7
        inc     r7
        glo     re                              ; F_X : the middle of the ship
        adi     3
        str     r7
        inc     r7
        ldi     SHIPY-3                         ; F_Y : just above it
        str     r7
        inc     r7
        ldi     G_SHOT                          ; F_GFX
        str     r7
        SOUND   20h,3                           ; a short high note

; *******************************************************************************************
;
;                       The rest of the game : the same in every state
;
; *******************************************************************************************

Logic:

; -------------------------------------------------------------------------------------------
;
;       The shot : up 4 pixels a tick. Does it hit an alien in the swarm, or a diver ?
;
; -------------------------------------------------------------------------------------------

        MOVER   M_SHOT
        ldn     r7
        lbz     ShotDone                        ; no shot
        FIELD   F_Y
        ldn     r7
        smi     4+6                             ; up 4 : above line 6 it is gone (lines 1-5
        lbnf    ShotOff                         ; are the score, which is not XOR drawn)
        adi     6
        str     r7
;
;       In the swarm ? Its rows are lines 8-23 : row = (y - 8) / 4. (The shot moves 4
;       lines a tick and each row is 4 lines, so its top line lands once in every row.)
;
        smi     FORMY
        lbnf    ShotDivers                      ; above the swarm
        plo     rd
        smi     ROWS*4
        lbdf    ShotDivers                      ; below the swarm
        glo     rd                              ; RD.0 : the row, 0-3
        shr
        shr
        plo     rd
;
;       Which slot ? x - the row's offset : 16 pixels a slot, the alien is the first 7.
;
        FIELD   F_X
        ldn     r7
        str     r2                              ; M(R2) : the shot's x
        glo     rd
        adi     LO(OFFS)
        plo     r6
        ldn     r6                              ; D : the row's offset
        sd                                      ; D = x - offset
        lbnf    ShotDivers                      ; left of the row
        plo     re
        ani     0Fh                             ; the 8 pixels after each alien are a gap
        smi     7
        lbdf    ShotDivers
        glo     re                              ; RE.0 : the slot
        shr
        shr
        shr
        shr
        plo     re
        smi     SLOTS
        lbdf    ShotDivers                      ; right of the row
;
;       Is that alien there (in its HOME bit) ?
;
        glo     re                              ; RE.1 : its bit
        adi     LO(Bits)
        plo     rf
        ldi     HI(Bits)
        phi     rf
        ldn     rf
        phi     re
        str     r2
        glo     rd
        adi     LO(HOME)
        plo     r6
        ldn     r6
        and
        lbz     ShotDivers                      ; no : a gap, or it is away diving
;
;       A hit in the swarm. Take it out of HOME and ALIVE, and redraw its row.
;
        ghi     re                              ; M(R2) : everything but its bit
        xri     0FFh
        str     r2
        ldn     r6                              ; HOME
        and
        str     r6
        glo     rd
        adi     LO(ALIVE)
        plo     r6
        ldn     r6
        and
        str     r6
        glo     rd
        adi     LO(DIRTY)
        plo     r6
        ldi     1
        str     r6
;
;       The explosion goes where the alien was : x = offset + slot x 16, y = 8 + row x 4.
;
        glo     re
        shl
        shl
        shl
        shl
        str     r2
        glo     rd
        adi     LO(OFFS)
        plo     r6
        ldn     r6
        add
        plo     re                              ; RE.0 : x
        glo     rd
        shl
        shl
        adi     FORMY
        phi     re                              ; RE.1 : y
        ldi     0                               ; RD.1 = 0 : it was in the swarm (no bonus)
        phi     rd
        lbr     AlienHit
;
;       Not in the swarm : does the shot hit a diver ? It does if the shot's x is within
;       the alien's 7 pixels, and their lines overlap (shot 3 lines, alien 3 lines : 5
;       places, more than the 4 lines the shot moves, so it cannot jump over one).
;
ShotDivers:
        MOVER   M_SHOT                          ; RF.0 : the shot's x, RF.1 : its y
        inc     r7
        lda     r7
        plo     rf
        ldn     r7
        phi     rf
        MOVER   M_DIVE0
ShotDiver:
        ldn     r7
        lbz     ShotNextDiver                   ; not diving
        FIELD   F_X
        glo     rf
        str     r2
        ldn     r7                              ; D : the diver's x
        sd                                      ; D = shot x - diver x : 0 to 6 is a hit
        lbnf    ShotNextDiver
        smi     7
        lbdf    ShotNextDiver
        FIELD   F_Y
        ghi     rf                              ; shot y + 2 - diver y : 0 to 4 is a hit
        adi     2
        str     r2
        ldn     r7
        sd
        lbnf    ShotNextDiver
        smi     5
        lbdf    ShotNextDiver
;
;       A hit on a diver : it goes, and so does its ALIVE bit (it is not in HOME).
;
        FIELD   F_ACT
        ldi     0
        str     r7
        FIELD   F_SLOT
        ldn     r7
        adi     LO(Bits)
        plo     rf
        ldi     HI(Bits)
        phi     rf
        ldn     rf
        xri     0FFh
        str     r2                              ; M(R2) : everything but its bit
        FIELD   F_ROW
        ldn     r7
        plo     rd                              ; RD.0 : its row
        adi     LO(ALIVE)
        plo     r6
        ldn     r6
        and
        str     r6
        FIELD   F_X                             ; RE : where it was, for the explosion
        lda     r7
        plo     re
        ldn     r7
        phi     re
        ldi     1                               ; RD.1 = 1 : it was diving (double points)
        phi     rd
        lbr     AlienHit
ShotNextDiver:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+(M_DIVE0+NDIVERS)*16)
        lbnz    ShotDiver
        lbr     ShotDone                        ; a miss : the shot flies on

; -------------------------------------------------------------------------------------------
;
;       AlienHit : an alien has been shot. RD.0 = its row, RD.1 = 1 if it was diving,
;       RE.0 / RE.1 = its x / y. An explosion there, a sound, the points ; the shot goes.
;
; -------------------------------------------------------------------------------------------

AlienHit:
        ghi     re                              ; an explosion is 4 lines : keep it above
        smi     61                              ; the bottom (y <= 60)
        bnf     BoomYOk
        ldi     60
        phi     re
BoomYOk:
        MOVER   M_BOOM
        ldi     1                               ; F_ACT
        str     r7
        inc     r7
        glo     re                              ; F_X
        str     r7
        inc     r7
        ghi     re                              ; F_Y
        str     r7
        inc     r7
        ldi     G_BOOM                          ; F_GFX
        str     r7
        FIELD   F_TIME                          ; 6 ticks
        ldi     6
        str     r7
        SOUND   0A0h,6                          ; a low "bang"
;
;       The points : RowPoints for the row, doubled when it was diving.
;
        glo     rd
        adi     LO(RowPoints)
        plo     rf
        ldi     HI(RowPoints)
        phi     rf
        ldn     rf
        plo     re
        ghi     rd
        bz      NoBonus
        glo     re
        shl
        plo     re
NoBonus:
        CALL    AddScore                        ; RE.0 : the points / 10
ShotOff:
        MOVER   M_SHOT                          ; the shot is used up
        ldi     0
        str     r7
ShotDone:

; -------------------------------------------------------------------------------------------
;
;       The divers. F_STATE 1 : diving : down a line a tick, steering towards the ship,
;       now and then a bomb. Off the bottom, it changes to F_STATE 2 : coming back : from
;       the top, down to its place in the swarm (which it follows as the swarm sways).
;
; -------------------------------------------------------------------------------------------

        MOVER   M_DIVE0
DiverLoop:
        ldn     r7
        lbz     DiverNext                       ; not in use
        FIELD   F_STATE
        ldn     r7
        xri     2
        lbz     Returning
;
;       Diving : down one line.
;
        FIELD   F_Y
        ldn     r7
        adi     1
        str     r7
        smi     62                              ; off the bottom (y >= 62) ?
        lbnf    StillDiving
        ldi     6                               ; yes : back in at the top, line 6 (under
        str     r7                              ; the score, lines 1-5)
        FIELD   F_STATE
        ldi     2
        str     r7
        lbr     Returning
StillDiving:
;
;       Every 4 ticks, steer : the speed across (F_VX, -2 to 2) moves one towards the
;       ship (the middle of the screen if there is no ship). This makes the dives curve.
;
        FIELD   F_TIME
        ldn     r7
        smi     1
        str     r7
        lbnz    DiverMove
        ldi     4
        str     r7
        ldi     SHIPX                           ; RE.0 : where it steers for : the
        plo     re                              ; middle, unless there is a ship
        ldi     LO(MOVERS+M_SHIP*16)            ; RF -> the ship's record
        plo     rf
        ldi     HI(MOVERS)
        phi     rf
        ldn     rf                              ; the ship's F_ACT
        bz      NoTarget
        inc     rf
        ldn     rf                              ; the ship's F_X
        plo     re
NoTarget:
        FIELD   F_X
        ldn     r7
        str     r2
        glo     re
        sm                                      ; D = target - x
        lbnf    SteerLeft                       ; target to the left
        smi     2
        lbnf    DiverMove                       ; nearly above it : no change
        FIELD   F_VX                            ; steer right : VX + 1, at most 2
        ldn     r7
        xri     2
        lbz     DiverMove
        ldn     r7
        adi     1
        str     r7
        lbr     DiverMove
SteerLeft:
        FIELD   F_VX                            ; steer left : VX - 1, at least -2
        ldn     r7
        xri     0FEh
        lbz     DiverMove
        ldn     r7
        smi     1
        str     r7
;
;       Move across : x + VX, kept within 0 to MAXX.
;
DiverMove:
        FIELD   F_VX
        ldn     r7
        str     r2
        FIELD   F_X
        ldn     r7
        add                                     ; D = x + VX
        plo     re
        ani     80h                             ; went below 0 (wrapped to $FE / $FF) ?
        bz      NotNegative
        ldi     0
        br      SetDiverX
NotNegative:
        glo     re
        smi     MAXX+1                          ; past MAXX ?
        bnf     DiverXOk
        ldi     MAXX
        br      SetDiverX
DiverXOk:
        glo     re
SetDiverX:
        str     r7
;
;       Does it hit the ship ? Its bottom line (y + 2) reaches the ship's top line, and
;       the ship's x - its x is -6 to 6.
;
        FIELD   F_Y
        ldn     r7
        adi     2
        smi     SHIPY
        lbnf    DiverBomb                       ; not low enough
        ldi     LO(MOVERS+M_SHIP*16)
        plo     rf
        ldi     HI(MOVERS)
        phi     rf
        ldn     rf
        lbz     DiverBomb                       ; no ship
        inc     rf
        ldn     rf                              ; ship x + 6 - diver x : 0 to 12 is a hit
        adi     6
        str     r2
        FIELD   F_X
        ldn     r7
        sd
        smi     13
        lbdf    DiverBomb
;
;       It does : the diver is lost too (no points), and the ship.
;
        FIELD   F_ACT
        ldi     0
        str     r7
        FIELD   F_SLOT
        ldn     r7
        adi     LO(Bits)
        plo     rf
        ldi     HI(Bits)
        phi     rf
        ldn     rf
        xri     0FFh
        str     r2
        FIELD   F_ROW
        ldn     r7
        adi     LO(ALIVE)
        plo     r6
        ldn     r6
        and
        str     r6
        lbr     PlayerHit
;
;       A bomb ? Only between lines 16 and 47, one tick in 16 (more often in later waves),
;       and only if one of the bomb movers is free.
;
DiverBomb:
        FIELD   F_Y
        ldn     r7
        smi     16
        lbnf    DiverNext
        smi     32
        lbdf    DiverNext
        VAR     WAVE                            ; M(R2) : 15 in waves 0-1, 7 after
        ldn     r6
        smi     2
        ldi     15
        bnf     BombOdds
        ldi     7
BombOdds:
        str     r2
        sep     r5                              ; a random number : AND the mask = 0 ?
        and
        lbnz    DiverNext
        ldi     LO(MOVERS+M_BOMB0*16)           ; RF : a free bomb mover
        plo     rf
        ldi     HI(MOVERS)
        phi     rf
FindBomb:
        ldn     rf
        bz      GotBomb
        glo     rf
        adi     16
        plo     rf
        xri     LO(MOVERS+(M_BOMB0+NBOMBS)*16)
        bnz     FindBomb
        lbr     DiverNext                       ; all in use
GotBomb:
        ldi     1                               ; F_ACT
        str     rf
        inc     rf
        FIELD   F_X                             ; F_X : under the alien's middle
        ldn     r7
        adi     3
        str     rf
        inc     rf
        FIELD   F_Y                             ; F_Y : just under it
        ldn     r7
        adi     3
        str     rf
        inc     rf
        ldi     G_BOMB                          ; F_GFX
        str     rf
        lbr     DiverNext
;
;       Coming back : x is its place in the swarm (the row's offset + slot x 16) ; down a
;       line a tick from line 6 ; when it reaches its row it is home : back in HOME, the row redrawn,
;       the mover off.
;
Returning:
        FIELD   F_SLOT
        ldn     r7
        shl
        shl
        shl
        shl
        str     r2                              ; M(R2) : slot x 16
        FIELD   F_ROW
        ldn     r7
        adi     LO(OFFS)
        plo     r6
        ldn     r6
        add
        plo     re
        FIELD   F_X
        glo     re
        str     r7
        FIELD   F_ROW                           ; M(R2) : its row's y, 8 + row x 4
        ldn     r7
        shl
        shl
        adi     FORMY
        str     r2
        FIELD   F_Y
        ldn     r7
        adi     1
        str     r7
        xor                                     ; there yet ?
        lbnz    DiverNext
        FIELD   F_ACT                           ; home : the mover off
        ldi     0
        str     r7
        FIELD   F_SLOT
        ldn     r7
        adi     LO(Bits)
        plo     rf
        ldi     HI(Bits)
        phi     rf
        ldn     rf
        str     r2                              ; M(R2) : its bit
        FIELD   F_ROW
        ldn     r7
        plo     rd
        adi     LO(HOME)                        ; HOME OR its bit
        plo     r6
        ldn     r6
        or
        str     r6
        glo     rd                              ; and its row redrawn
        adi     LO(DIRTY)
        plo     r6
        ldi     1
        str     r6
;
;       The next diver.
;
DiverNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+(M_DIVE0+NDIVERS)*16)
        lbnz    DiverLoop

; -------------------------------------------------------------------------------------------
;
;       The bombs : down 2 lines a tick, gone at the bottom. One that reaches the ship's
;       lines within its 7 pixels hits it.
;
; -------------------------------------------------------------------------------------------

        MOVER   M_BOMB0
BombLoop:
        ldn     r7
        lbz     BombNext
        FIELD   F_Y
        ldn     r7
        adi     2
        str     r7
        smi     63                              ; a bomb is 2 lines : y must be <= 62
        lbnf    BombLive
        FIELD   F_ACT
        ldi     0
        str     r7
        lbr     BombNext
BombLive:
        ldn     r7                              ; its bottom line (y + 1) on the ship's ?
        adi     1
        smi     SHIPY
        lbnf    BombNext
        ldi     LO(MOVERS+M_SHIP*16)
        plo     rf
        ldi     HI(MOVERS)
        phi     rf
        ldn     rf
        lbz     BombNext                        ; no ship
        inc     rf
        ldn     rf                              ; bomb x - ship x : 0 to 6 is a hit
        str     r2
        FIELD   F_X
        ldn     r7
        sm
        lbnf    BombNext
        smi     7
        lbdf    BombNext
        lbr     PlayerHit
BombNext:
        glo     r7
        ani     0F0h
        adi     16
        plo     r7
        xri     LO(MOVERS+(M_BOMB0+NBOMBS)*16)
        lbnz    BombLoop
        lbr     AfterHit

; -------------------------------------------------------------------------------------------
;
;       PlayerHit : a bomb or a diver has hit the ship. The ship explodes ; the bombs go ;
;       a life is lost ; S_DEAD for 2.5 seconds.
;
; -------------------------------------------------------------------------------------------

PlayerHit:
        MOVER   M_SHIP
        ldi     0                               ; the ship off
        str     r7
        inc     r7
        ldn     r7                              ; RE.0 : its x
        plo     re
        MOVER   M_BOOM                          ; an explosion where it was
        ldi     1
        str     r7
        inc     r7
        glo     re
        str     r7
        inc     r7
        ldi     SHIPY
        str     r7
        inc     r7
        ldi     G_BOOM
        str     r7
        FIELD   F_TIME
        ldi     15                              ; (F_TIME : 15 ticks)
        str     r7
        MOVER   M_BOMB0                         ; every bomb off
PlayerBombs:
        ldi     0
        str     r7
        glo     r7
        adi     16
        plo     r7
        xri     LO(MOVERS+(M_BOMB0+NBOMBS)*16)
        bnz     PlayerBombs
        VAR     LIVES                           ; a life lost
        ldn     r6
        smi     1
        str     r6
        VAR     SCOREDIRTY
        ldi     1
        str     r6
        VAR     STATE                           ; S_DEAD, 50 ticks
        ldi     S_DEAD
        str     r6
        inc     r6
        ldi     50
        str     r6
        SOUND   0F0h,40                         ; a long low note
AfterHit:

; -------------------------------------------------------------------------------------------
;
;       The explosion : on for F_TIME ticks.
;
; -------------------------------------------------------------------------------------------

        MOVER   M_BOOM
        ldn     r7
        bz      BoomDone
        FIELD   F_TIME
        ldn     r7
        smi     1
        str     r7
        bnz     BoomDone
        FIELD   F_ACT
        ldi     0
        str     r7
BoomDone:

; -------------------------------------------------------------------------------------------
;
;       Launch a dive ? DIVETIME counts the ticks down ; at zero, a free diver mover and a
;       random alien that is in the swarm (a random row and slot : if there is none there,
;       it tries again next tick). None while the ship is being replaced.
;
; -------------------------------------------------------------------------------------------

        VAR     STATE
        ldn     r6
        xri     S_DEAD
        lbz     LaunchDone
        VAR     DIVETIME
        ldn     r6
        bz      TryLaunch                       ; already zero : trying
        smi     1
        str     r6
        lbnz    LaunchDone
TryLaunch:
        MOVER   M_DIVE0                         ; a free diver mover
FindDiver:
        ldn     r7
        bz      GotDiver
        glo     r7
        adi     16
        plo     r7
        xri     LO(MOVERS+(M_DIVE0+NDIVERS)*16)
        bnz     FindDiver
        lbr     LaunchDone                      ; all three are diving
GotDiver:
        sep     r5                              ; RD.0 : a random row, 0-3
        ani     3
        plo     rd
        sep     r5                              ; RE.0 : a random slot, 0-6 (7 : try again)
        ani     7
        plo     re
        xri     7
        lbz     LaunchDone
        glo     re                              ; RE.1 : its bit
        adi     LO(Bits)
        plo     rf
        ldi     HI(Bits)
        phi     rf
        ldn     rf
        phi     re
        str     r2
        glo     rd                              ; in the swarm ?
        adi     LO(HOME)
        plo     r6
        ldn     r6
        and
        lbz     LaunchDone                      ; no : try again next tick
;
;       Launch it : out of HOME (still in ALIVE), its row redrawn.
;
        ghi     re
        xri     0FFh
        str     r2
        ldn     r6
        and
        str     r6
        glo     rd
        adi     LO(DIRTY)
        plo     r6
        ldi     1
        str     r6
;
;       Its record : where it is now in the swarm, the graphic of its row.
;
        FIELD   F_ROW
        glo     rd
        str     r7
        FIELD   F_SLOT
        glo     re
        str     r7
        FIELD   F_STATE                         ; diving
        ldi     1
        str     r7
        FIELD   F_VX                            ; straight down to start with
        ldi     0
        str     r7
        FIELD   F_TIME                          ; steer on the next tick
        ldi     1
        str     r7
        glo     re                              ; x = the row's offset + slot x 16
        shl
        shl
        shl
        shl
        str     r2
        glo     rd
        adi     LO(OFFS)
        plo     r6
        ldn     r6
        add
        plo     re
        glo     rd                              ; RF : the row's graphic
        adi     LO(RowGfxId)
        plo     rf
        ldi     HI(RowGfxId)
        phi     rf
        FIELD   F_ACT
        ldi     1
        str     r7
        inc     r7                              ; F_X
        glo     re
        str     r7
        inc     r7                              ; F_Y : 8 + row x 4
        glo     rd
        shl
        shl
        adi     FORMY
        str     r7
        inc     r7                              ; F_GFX
        ldn     rf
        str     r7
        SOUND   60h,4                           ; a "whoop" as it goes
;
;       The next dive : DiveWait[wave] ticks, plus up to 31 at random.
;
        VAR     WAVE
        ldn     r6
        adi     LO(DiveWait)
        plo     rf
        ldi     HI(DiveWait)
        phi     rf
        ldn     rf
        str     r2
        sep     r5
        ani     31
        add
        plo     re
        VAR     DIVETIME
        glo     re
        str     r6
LaunchDone:

; -------------------------------------------------------------------------------------------
;
;       The sway. Each tick one row (TICK AND 3) takes the swarm's offset, SWAY, and is
;       redrawn ; on row 0's tick SWAY moves one pixel first, turning at 0 and SWAYMAX.
;       So row 1 moves a tick after row 0, row 2 a tick after that... : a ripple.
;
; -------------------------------------------------------------------------------------------

        VAR     TICK
        ldn     r6
        ani     3
        plo     rd                              ; RD.0 : this tick's row
        bnz     SwayDone
        VAR     SWAYDIR                         ; row 0's tick : SWAY + SWAYDIR
        ldn     r6
        str     r2
        dec     r6                              ; (SWAY)
        ldn     r6
        add
        str     r6
        bz      SwayTurn                        ; at 0, turn
        xri     SWAYMAX
        bnz     SwayDone                        ; not at SWAYMAX : carry on
SwayTurn:
        inc     r6                              ; SWAYDIR = - SWAYDIR
        ldn     r6
        sdi     0
        str     r6
SwayDone:
        VAR     SWAY                            ; OFFS[row] = SWAY
        ldn     r6
        plo     re
        glo     rd
        adi     LO(OFFS)
        plo     r6
        glo     re
        str     r6
        glo     rd                              ; DIRTY[row] = 1
        adi     LO(DIRTY)
        plo     r6
        ldi     1
        str     r6

; -------------------------------------------------------------------------------------------
;
;       Swarm cleared ? (No alien alive, home or diving.) Then a new one.
;
; -------------------------------------------------------------------------------------------

        VAR     ALIVE
        lda     r6
        str     r2
        lda     r6
        or
        str     r2
        lda     r6
        or
        str     r2
        ldn     r6
        or
        lbnz    MainLoop
;
;       NewWave : every alien home and alive (FormMask), every row redrawn, a pause of
;       3 seconds before the dives, and the next wave (at most 7).
;
        ldi     HI(FormMask)
        phi     rf
        ldi     LO(FormMask)
        plo     rf
        ldi     0
        plo     rd
NewWaveRow:
        lda     rf                              ; this row's aliens
        plo     re
        glo     rd
        adi     LO(HOME)
        plo     r6
        glo     re
        str     r6
        glo     rd
        adi     LO(ALIVE)
        plo     r6
        glo     re
        str     r6
        glo     rd
        adi     LO(DIRTY)
        plo     r6
        ldi     1
        str     r6
        inc     rd
        glo     rd
        xri     ROWS
        lbnz    NewWaveRow
        VAR     DIVETIME                        ; 60 ticks
        ldi     60
        str     r6
        VAR     WAVE
        ldn     r6
        xri     7
        lbz     MainLoop
        ldn     r6
        adi     1
        str     r6
        lbr     MainLoop

; *******************************************************************************************
;
;       Draw : XOR a sprite onto the display. Called with SEP R4 ; returns with SEP R3.
;
;           D       the graphic, G_xxx (an index into GfxTable)
;           RD.0    x, 0-120 (the sprite's left edge)
;           RD.1    y, 0-63 (its top line ; it must fit : y + its height <= 64)
;
;       Uses RC, RE, RF and M(R2). RD is kept.
;
;       A GfxTable entry is : 2 x height (the bytes in one shifted copy), the height, and
;       the address of the 8 shifted copies : copy s is the sprite shifted right s
;       pixels, two bytes a line. So the copy wanted is (x AND 7), and the screen byte is
;       (x / 8) on line y : DISPLAY + y x 16 + x / 8.
;
; *******************************************************************************************

DrawExit:
        sep     r3                              ; return ; R4 is left at Draw
Draw:
        shl                                     ; RE -> the entry : GfxTable + 4 x graphic
        shl
        adi     LO(GfxTable)
        plo     re
        ldi     HI(GfxTable)
        adci    0
        phi     re
        lda     re                              ; M(R2) : 2 x height
        str     r2
        lda     re                              ; RC.1 : height (the lines to draw)
        phi     rc
        lda     re                              ; RE : the shifted copies
        plo     rf
        ldn     re
        plo     re
        glo     rf
        phi     re
        glo     rd                              ; RC.0 : the shift, x AND 7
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
        dec     rc                              ; (RC.0 is not 0, so RC.1 is kept)
        br      DrawShift
DrawShifted:
        ghi     rd                              ; RF.1 : $20 + y / 16
        shr
        shr
        shr
        shr
        adi     HI(DISPLAY)
        phi     rf
        ghi     rd                              ; RF.0 : (y x 16) AND $F0 + x / 8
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
        sex     rf                              ; X = F : XOR with the display byte
DrawLine:
        lda     re                              ; the left byte
        xor
        str     rf
        inc     rf
        lda     re                              ; the right byte
        xor
        str     rf
        glo     rf                              ; the next line : + 15
        adi     15
        plo     rf
        ghi     rf
        adci    0
        phi     rf
        ghi     rc                              ; height - 1
        smi     1
        phi     rc
        bnz     DrawLine
        sex     r2                              ; X = 2 again
        lbr     DrawExit

; *******************************************************************************************
;
;       Random : the next random number in D. Called with SEP R5 ; returns with SEP R3.
;       Uses R6.0 and M(R6) ; X is put back to 2.
;
;       A 16 bit xorshift generator (Marsaglia's, shifts 7, 9, 8) in RNDHI / RNDLO : it runs
;       through all 65535 non zero values, and every bit of the result changes from one
;       call to the next. (A plain shift register, one bit a call, is not good enough :
;       two calls in a row give nearly the same number, shifted, so a row and a slot
;       picked by two calls are tied together and some aliens never get picked.)
;
;           x = x XOR (x << 7)
;           x = x XOR (x >> 9)
;           x = x XOR (x << 8)
;
;       With x as two bytes, H and L, each shift is a move between the bytes :
;
;           x << 7 is H : (H AND 1) x 128 + L / 2, and L : (L AND 1) x 128.
;           x >> 9 is L : H / 2 (and H : 0).
;           x << 8 is H : L (and L : 0).
;
; *******************************************************************************************

RandomExit:
        sex     r2                              ; X = 2 again
        sep     r3                              ; return ; R5 is left at Random
Random:
        VAR     RNDHI                           ; R6 -> H (L is the next byte)
        sex     r6                              ; X = 6 : XOR with M(R6)
;
;       x = x XOR (x << 7)
;
        ldn     r6                              ; DF = H AND 1
        shr
        inc     r6                              ; D = DF x 128 + L / 2, DF = L AND 1 : the
        ldn     r6                              ; high byte of x << 7
        rshr
        dec     r6                              ; H = H XOR that (XOR leaves DF alone)
        xor
        str     r6
        ldi     0                               ; D = DF x 128 : the low byte of x << 7
        rshr                                    ; (LDI leaves DF alone too)
        inc     r6                              ; L = L XOR that
        xor
        str     r6
;
;       x = x XOR (x >> 9) : L = L XOR (H / 2)
;
        dec     r6
        ldn     r6
        shr
        inc     r6
        xor
        str     r6
;
;       x = x XOR (x << 8) : H = H XOR L
;
        dec     r6                              ; D is L : XOR with H
        xor
        str     r6                              ; D : the new H, the result
        br      RandomExit

; *******************************************************************************************
;
;       XorRow : XOR a row of the swarm onto the display. CALL XorRow ; returns with SEP R3.
;
;           RD.0    the row, 0-3
;           RD.1    its offset, 0-23 (the x of the aliens in slot 0)
;           XMASK   the aliens to draw : bit n for slot n
;
;       Uses RD, RE, RF, R6, R7.0 and M(R2) ; R7.1 is used as a counter and put back.
;
;       The row's first line is DISPLAY + (8 + 4 x row) x 16 = $2000 + (row + 2) x 64.
;       Its aliens are 16 pixels apart, so all have the same shift (offset AND 7) : the two
;       bytes of a line are found once (RowGfx for the row, + 48 for frame 1, which is
;       bit 2 of the offset, so they flap their wings as they sway, + 6 x the shift).
;       The slot 0 alien's first byte is byte (offset / 8) of the line ; each slot is 2
;       bytes on. Only the aliens in XMASK are XORed ; empty slots are stepped over.
;
; *******************************************************************************************

XorRowExit:
        sex     r2                              ; X = 2 again
        ldi     HI(MOVERS)                      ; R7.1 back to the movers' page
        phi     r7
        sep     r3                              ; return ; RC is left at XorRow
XorRow:
        VAR     XMASK                           ; none to draw : done (R6 stays at XMASK)
        ldn     r6
        bz      XorRowExit
;
;       RE : the line pairs for this row, frame and shift.
;
        glo     rd                              ; RowGfx + 2 x row : the frame 0 copies
        shl
        adi     LO(RowGfx)
        plo     re
        ldi     HI(RowGfx)
        phi     re
        lda     re
        plo     rf
        ldn     re
        plo     re
        glo     rf
        phi     re
        ghi     rd                              ; frame 1 : + 48
        ani     4
        bz      XorFrame0
        glo     re
        adi     48
        plo     re
        ghi     re
        adci    0
        phi     re
XorFrame0:
        ghi     rd                              ; + shift x 6 (2 x shift + 4 x shift)
        ani     7
        shl
        str     r2
        shl
        add
        str     r2
        glo     re
        add
        plo     re
        ghi     re
        adci    0
        phi     re
;
;       RF : the first line's byte for slot 0 : $2000 + (row + 2) x 64 + offset / 8.
;
        glo     rd
        adi     2
        shr
        shr
        adi     HI(DISPLAY)
        phi     rf
        glo     rd                              ; (row + 2) x 64 : the low byte
        adi     2
        shl
        shl
        shl
        shl
        shl
        shl
        str     r2
        ghi     rd                              ; + offset / 8 (0-2 : no carry)
        shr
        shr
        shr
        add
        plo     rf
        ldi     3                               ; R7.1 : 3 lines
        phi     r7
        sex     rf                              ; X = F : XOR with the display bytes
XorLine:
        lda     re                              ; RD : this line's two bytes
        phi     rd
        lda     re
        plo     rd
        ldn     r6                              ; R7.0 : XMASK, with a marker in bit 7 :
        ori     80h                             ; after 7 shifts right only the marker
        plo     r7                              ; (1) is left
XorSlot:
        glo     r7                              ; DF : this slot's bit
        shr
        plo     r7
        bnf     XorEmpty
        ghi     rd                              ; an alien : XOR its two bytes
        xor
        str     rf
        inc     rf
        glo     rd
        xor
        str     rf
        inc     rf
        br      XorSlotNext
XorEmpty:
        inc     rf                              ; none : step over its two bytes
        inc     rf
XorSlotNext:
        glo     r7                              ; 7 done ?
        xri     1
        bnz     XorSlot
        inc     rf                              ; 7 slots are 14 bytes : 2 more is the
        inc     rf                              ; next line's slot 0
        ghi     r7                              ; the next line
        smi     1
        phi     r7
        bnz     XorLine
        br      XorRowExit

; *******************************************************************************************
;
;       ReadKeys : read the keypads. CALL ReadKeys ; returns with SEP R3. D on return :
;
;           bit 0   4 (left) held, on either keypad
;           bit 1   6 (right) held
;           bit 2   5 or 0 (fire) held
;
;       OUT 2 selects one key (on both keypads) ; then EF3 is the left keypad and EF4 the
;       right, asserted while that key is down. OUT 2 sends M(R2) and adds 1 to R2, so R2
;       is put back after it. Uses RF.0.
;
; *******************************************************************************************

;
;       B3 / BN4 have no long forms, so ReadKeys must be all in one page : it is under 64
;       bytes, so if it would start in the last quarter of a page it starts the next one.
;
        if      ($ & 0FFh) > 0C0h
        align   256
        endif
ReadKeys:
        ldi     0                               ; RF.0 : the keys
        plo     rf
        ldi     4                               ; key 4 : left
        str     r2
        out     2
        dec     r2
        b3      KeyLeft
        bn4     NoLeft
KeyLeft:
        ldi     1
        plo     rf
NoLeft:
        ldi     6                               ; key 6 : right
        str     r2
        out     2
        dec     r2
        b3      KeyRight
        bn4     NoRight
KeyRight:
        glo     rf
        ori     2
        plo     rf
NoRight:
        ldi     5                               ; key 5 : fire
        str     r2
        out     2
        dec     r2
        b3      KeyFire
        b4      KeyFire
        ldi     0                               ; key 0 : fire too (a gamepad's B)
        str     r2
        out     2
        dec     r2
        b3      KeyFire
        bn4     NoFire
KeyFire:
        glo     rf
        ori     4
        plo     rf
NoFire:
        glo     rf
        sep     r3

; *******************************************************************************************
;
;       AddScore : add RE.0 x 10 to the score. CALL AddScore ; returns with SEP R3.
;       (Not D : CALL loads RC with LDIs, which change D.)
;
;       The score is kept as decimal digits, a byte each (the 1802 has no decimal
;       arithmetic) : add 1 to the last, RE.0 times, carrying into the digit before when one
;       passes 9. The points are at most 30, so this is quick. Uses R6, RF.0.
;
; *******************************************************************************************

AddScore:
        glo     re                              ; RF.0 : how many to add
        plo     rf
        bz      AddScoreDone
AddOne:
        VAR     SCORE+4                         ; the last digit (the tens)
AddCarry:
        ldn     r6                              ; this digit + 1
        adi     1
        str     r6
        xri     10                              ; passed 9 ?
        bnz     AddNext
        str     r6                              ; yes : it is 0 (D is 0 here)
        glo     r6
        xri     LO(SCORE)                       ; the first digit : just wrap round
        bz      AddNext
        dec     r6                              ; carry into the digit before
        br      AddCarry
AddNext:
        dec     rf
        glo     rf
        bnz     AddOne
AddScoreDone:
        VAR     SCOREDIRTY                      ; draw it
        ldi     1
        str     r6
        sep     r3

; *******************************************************************************************
;
;                                       Tables
;
; *******************************************************************************************

;
;       Everything must fit in the 4K block, $1000-$1FFF.
;
        if      $ > 2000h
        error   "the cartridge is over 4K"
        endif

;
;       The small tables are looked up by adding to the low byte of their address only
;       (no carry into the high byte), so none may cross a page : they start a page, and
;       there are fewer than 256 bytes of them.
;
        align   256
TablesStart:

;
;       Bits : bit n, for slot n.
;
Bits:   db      01h,02h,04h,08h,10h,20h,40h,80h

;
;       The swarm's rows (0 at the top) : which aliens a new wave has (bit = slot), the
;       points / 10 for each, the graphic of a diver from it, and its graphic tables.
;
FormMask:
        db      00010100b                       ; flagships : slots 2 and 4
        db      00111110b                       ; escorts : slots 1-5
        db      01111111b                       ; drones : all 7
        db      01111111b
RowPoints:
        db      15,8,3,3                        ; 150, 80, 30, 30
RowGfxId:
        db      G_FLAG,G_ESCORT,G_DRONE,G_DRONE
RowGfx:
        db      HI(FlagGfx),LO(FlagGfx)
        db      HI(EscortGfx),LO(EscortGfx)
        db      HI(DroneGfx),LO(DroneGfx)
        db      HI(DroneGfx),LO(DroneGfx)

;
;       DiveWait : the shortest wait between dives, by wave (more random ticks are added).
;
DiveWait:
        db      30,24,20,16,12,10,8,6

;
;       ColourRows : the colour of each row of cells (8 x 4 pixels), top to bottom.
;       0 black, 1 red, 2 blue, 3 magenta, 4 green, 5 yellow, 6 cyan, 7 white.
;
ColourRows:
        db      7,7                             ; lines 0-7 : the score, white
        db      5                               ; 8-11 : flagships, yellow
        db      1                               ; 12-15 : escorts, red
        db      3                               ; 16-19 : drones, magenta
        db      6                               ; 20-23 : drones, cyan
        db      7,7,7,7,7,7,7,7                 ; 24-55 : open space, white
        db      4,4                             ; 56-63 : the ship, green

;
;       Font : the digits 0-9, 3 x 5 pixels in bits 3-1 of each byte (bit 0 is the gap
;       between digits), 5 lines each.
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
;       GfxTable : for each graphic, 2 x height, height, and its shifted copies.
;
GfxTable:
        db      8,4,HI(ShipGfx),LO(ShipGfx)     ; G_SHIP
        db      6,3,HI(ShotGfx),LO(ShotGfx)     ; G_SHOT
        db      4,2,HI(BombGfx),LO(BombGfx)     ; G_BOMB
        db      8,4,HI(BoomGfx),LO(BoomGfx)     ; G_BOOM
        db      6,3,HI(FlagGfx),LO(FlagGfx)     ; G_FLAG (frame 0)
        db      6,3,HI(EscortGfx),LO(EscortGfx) ; G_ESCORT
        db      6,3,HI(DroneGfx),LO(DroneGfx)   ; G_DRONE

; *******************************************************************************************
;
;       (The check that the small tables are all in one page.)
;
        if      HI(TablesStart) <> HI($-1)
        error   "the small tables cross a page"
        endif

; *******************************************************************************************
;
;       The graphics. Each line is a byte, the left pixel in bit 7 (7 pixels wide : bit 0
;       is always clear). The macros make the 8 shifted copies : copy s has, for each
;       line, the line shifted right s pixels across two bytes.
;
; *******************************************************************************************

SHIFTED macro   a                               ; the two bytes of line a, shifted s
        db      HI(((a)<<8)>>s),LO(((a)<<8)>>s)
        endm

SPRITE2 macro   a,b                             ; a 2 line sprite
        irp     s,0,1,2,3,4,5,6,7
        db      HI(((a)<<8)>>s),LO(((a)<<8)>>s),HI(((b)<<8)>>s),LO(((b)<<8)>>s)
        endm
        endm

SPRITE3 macro   a,b,c                           ; a 3 line sprite
        irp     s,0,1,2,3,4,5,6,7
        db      HI(((a)<<8)>>s),LO(((a)<<8)>>s),HI(((b)<<8)>>s),LO(((b)<<8)>>s)
        db      HI(((c)<<8)>>s),LO(((c)<<8)>>s)
        endm
        endm

SPRITE4 macro   a,b,c,d                         ; a 4 line sprite
        irp     s,0,1,2,3,4,5,6,7
        db      HI(((a)<<8)>>s),LO(((a)<<8)>>s),HI(((b)<<8)>>s),LO(((b)<<8)>>s)
        db      HI(((c)<<8)>>s),LO(((c)<<8)>>s),HI(((d)<<8)>>s),LO(((d)<<8)>>s)
        endm
        endm

;
;       The ship : 7 x 4.
;
ShipGfx:
        SPRITE4 00010000b,00111000b,10111010b,11111110b
;
;       The shot : 1 x 3. A bomb : 1 x 2.
;
ShotGfx:
        SPRITE3 10000000b,10000000b,10000000b
BombGfx:
        SPRITE2 10000000b,10000000b
;
;       An explosion : 7 x 4.
;
BoomGfx:
        SPRITE4 10010010b,01010100b,00101000b,11000110b
;
;       The aliens : 7 x 3, two frames each (the second 48 bytes on : the rows flap their
;       wings as they sway). A diver uses frame 0.
;
FlagGfx:
        SPRITE3 00111000b,11111110b,10101010b   ; flagship
        SPRITE3 00111000b,11111110b,01010100b
EscortGfx:
        SPRITE3 10111010b,01111100b,01000100b   ; escort
        SPRITE3 01111100b,10111010b,10000010b
DroneGfx:
        SPRITE3 10010010b,01111100b,10101010b   ; drone
        SPRITE3 01010100b,01111100b,01010100b

        end
